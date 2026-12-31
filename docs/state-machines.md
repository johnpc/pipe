# State machines in pipe

Every multi-step behavior in the app is listed here with the type that makes it
explicit, or a note that it is still implicit. The rule (CLAUDE.md →
Architecture): a state machine is an `enum` plus a tested transition function,
never a set of booleans that views and tests have to reassemble. Update this
file when you add or change one.

## 1. Item playback lifecycle — `PlaybackLifecycle` / `PlaybackPhase` (explicit)

The core of the app. `PlayerState` feeds events into the pure reducer
`PlaybackLifecycle.apply(_:)` and performs the returned effects
(`PlayerState+Lifecycle.swift`); it makes no playback decisions of its own.
The reducer owns the **whole load loop**: the phase, the load **generation**
(async results from an older load are ignored), the **start position** for the
next player, whether the load targets a **TV receiver**, and both retry
budgets. `isPlaying` and `isBuffering` are derived from the phase; nothing
assigns them.

```
idle ─load(refresh)─▶ resolving ─resolved / resolveFailed─▶ loading ─playerStarted─▶ buffering ─status(.playing)─▶ playing
  ▲                      ▲                                                                                      │   ▲
  │                      │  ended(premature, budget left) / loadFailed(budget left) / stalled(budget left)     │   │
  │                      │      : resolve(item, gen+1)                                                          │   │
  │                      └────────────────────────────────────────────────────────────────────────────────────┘   │
  │   loadFailed(budget spent) / unplayable ──▶ failed ──resume (PlayerState: load(force refresh)) …               │
  │   status(.paused) / pause / receiver(.paused) ──▶ paused ──resume─────────────────────────────────────────────┘
  │   restored (queue restored at launch) ──▶ paused
  └── stop (queue empty, "stop after this episode", user clear)        ended(finished | budget spent) ──▶ advance
```

| Event | From | To | Effects |
|---|---|---|---|
| `load(item, refresh:true, casting)` | any | `resolving` | gen+1; `beginHold`, `resolve(item, gen)`; a new id resets both retry budgets |
| `load(item, refresh:false, casting:false)` | any | `loading` | gen+1; `beginHold`, `build(item, gen)` |
| `load(item, refresh:false, casting:true)` | any | `playing` | gen+1; `releaseHold("casting")`, `cast(item)` |
| `resolved(item, gen)` | resolving | `loading` / `playing` | ignored unless `gen` is current; `store(item)` then `build` or (casting) `cast` |
| `resolveFailed(item, gen)` | resolving | `loading` / `playing` | ignored unless current; `build`/`cast` with the stored URLs |
| `startAt(t)` | any | same | the next `build` seeks to `t`; consumed by `playerStarted`, dropped on failure |
| `unplayable(title)` | any | `failed(msg)` | `surfaceError`, `releaseHold("bad url")` |
| `playerStarted` | loading | `buffering` | clears `startAt` |
| `status(.playing)` | any | `playing` | `releaseHold("playing")` (its `ms` field is the start latency) |
| `status(.paused)` | loading/buffering/playing | `paused` | — (an external pause is adopted, never fought) |
| `status(.waiting)` | intends to play | `buffering` | `beginHold` — a stream that dies in the background goes quiet before anything reports it, and iOS suspends the silent app within seconds; the hold buys the watchdog its reload (while paused: ignored) |
| `receiver(state)` | casting, not idle/failed | `playing` / `paused` / `buffering` | — (`idle` is not mirrored; the finish arrives as `ended`) |
| `ready` | any | same | clears the load-failure budget |
| `pause` | not idle | `paused` | `releaseHold("pause")` |
| `resume` | paused | `playing` | — (`PlayerState.resume` handles `failed` → force refresh, `player == nil` → load, and a long pause or aged URL → `startAt(currentTime)` + load(force refresh): `StreamFreshness.shouldRefreshOnResume`) |
| `ended(item, reached, expected)` | playing | same / `resolving` | `EndOfItemPolicy`: finished or budget spent → `advance`; premature → `startAt = reached`, gen+1, `beginHold`, `resolve(item, gen)` |
| `loadFailed(item, reason, isLocal)` | any | `resolving` / `failed(msg)` | `ItemFailurePolicy`: retry → gen+1, `beginHold`, `resolve(item, gen)`; give up → `surfaceError`, `releaseHold("gave up")` |
| `stalled(item, at, isLocal)` | intends to play | `resolving` / `failed(msg)` | the watchdog's event (`PlayerState+Watchdog`, `StallWatchdogPolicy`): same `ItemFailurePolicy` budget as `loadFailed`, but `startAt = at` so the reload resumes where the stream went quiet; give up → `surfaceError("… the stream stopped responding")`, `releaseHold("stalled")`. Ignored while paused/idle/failed |
| `restored` | idle | `paused` | — |
| `stop` | any | `idle` | gen+1 (in-flight work is dropped); `releaseHold("stop")`; forgets the item, budgets, start position |

Effects are performed by `PlayerState`: `resolve` → `resolveAndPlay` (the
injectable `StreamResolving`, answering with `resolved`/`resolveFailed`);
`build` → `buildPlayer(for:generation:)` (local file / native HLS / composed /
single stream; its async completions check `lifecycle.isCurrent(generation)`);
`cast` → `castItem`; `store` → `updateQueueItem`; `advance` →
`advanceAfterFinish`; holds → `ItemTransition`.

What the user sees (`PlaybackPhase.statusText`, mini player second line, and the
play button's accessibility value = `phase.label`): *Loading…* during
`resolving`/`loading`, *Buffering…*, nothing while playing/paused, and
*Couldn't play. Tap play to retry.* in red when failed — where play really does
retry with a fresh URL.

Leaf policies it composes (each pure and unit-tested on its own):
`StreamFreshness` + `RefreshMode` (is a URL stale; `.ifStale` / `.force` /
`.never` — replaces the old `resolvedAt = nil` trick; `shouldRefreshOnResume`
adds "paused ≥ 10 min", since the paused player's connection dies when iOS
suspends the app), `EndOfItemPolicy` (premature end vs genuine finish),
`ItemFailurePolicy` (retry budget + user copy), `NextItemPrefetchPolicy` (when
to refresh the next item's URL), `StallWatchdogPolicy` (a player that intends
to play but has had no progress — playhead or buffered range — for 20 s while
the engine says it is buffering, or 5 s while it is not, is reloaded via
`stalled`; at once when the item's error log shows the server refusing its URL
since the wait began — 403/404/410, `StallObservation.urlDead` — because
nothing more will arrive and the budget would only spend the background time
the reload needs; `PlayerState+Watchdog` samples every 5 s while the phase
intends to play and stops as soon as the engine reports playing).

Still outside the reducer, on purpose: `ItemTransition` (the UIKit background
task the `beginHold` / `releaseHold` effects drive) and `castLoadedVideoId`
(a receiver-side dedupe, not a phase).

## 2. Queue item resolution — `QueueItem.resolution` (explicit)

`StreamResolution`: **pending** (queued from a list row, no URLs yet),
**resolving** (a background fetch or liveness probe is in flight),
**resolved(Date)** (stale once older than `StreamFreshness.maxAge`), or
**failed** (a background fetch failed; the play path's own refresh is the last
resort). Derived from the persisted `resolvedAt` plus the in-memory
`resolveAttempt` (`none` / `inFlight` / `failed(attempts:)` / `verified`), which
`Playback.resolvePending` (instant "Add to queue") and the next-item prefetch
both record. `NextItemPrefetchPolicy.action` reads `resolveAttempt` directly in
the last two minutes of the current item: a stale URL → **resolve**; a
fresh-looking one → **verify** (`StreamProbe` asks the server whether it still
answers — a URL can be dead long before it is old; refused → resolve, and the
result is marked `verified` so the tick leaves it alone); `inFlight` /
`verified` → nothing; `failed(1)` → one more resolve halfway through the lead
time, `failed(2)` → nothing. `isBusy` (resolving or failed) is what the queue
UI consults. `RefreshMode` (`.ifStale` / `.force` / `.never`) is how `playItem`
treats the stored URLs.

## 3. Cast session — `CastConnectionState` + `CastPlaybackState` (explicit)

Connection: `disconnected → connecting → connected`, mirrored from the SDK by
`CastStore`. Playback: `idle / buffering / playing / paused`, read from the
receiver's media status and mirrored onto the phone's `PlaybackPhase` by the
lifecycle's `receiver` event, so the phone shows what the TV is doing. On the
transition into `connected`, `PlayerState+Cast` runs the current item through
`playItem(casting: true)`, so a stale URL is refreshed before the hand-off.
`castLoadedVideoId` prevents reloading the item already on the TV.

## 4. Async content — `LoadState<Value>` (explicit)

`loading / loaded(value) / failed`, used by `NowPlayingDetail`, `TranscriptStore`,
and the list views, so "still loading", "empty", and "failed, offer Retry" are
distinct.

### 4a. Video detail page — `DetailState` (explicit)

`loading / loaded(stream) / upcoming(start?, message?) / unavailable(message) /
failed`. `DetailLoadLogic.state(result, preview:)` decides: a success is
`loaded`; a failure on a row the list already knew was an unaired premiere
(`DetailPreview.status == .upcoming`) is `upcoming` with its start; otherwise
the instance's message is read (`DetailLoadLogic.reason`): "live event will
begin…" → `upcoming` (Check again), "unavailable / private / country / age /
members-only" → `unavailable` (no Retry, YouTube link), anything else →
`failed` (Retry). `DetailPreview` carries the row's title/uploader/thumbnail so
those two pages are not blank.

## 5. Transcript summary — `SummaryState` (explicit)

`idle / summarizing(partial) / done(text) / failed(message)` on
`TranscriptStore.summaryState`; `summary` and `isSummarizing` are views onto it.

## 6. Downloads — `DownloadState` (explicit)

`DownloadStore.state(for:)` answers `none / downloading(progress) /
downloaded(item)` from the persisted `items` plus the live `downloading`
dictionary, so a row asks one question.

## 7. Toast — `ToastState` (explicit)

`hidden / loading(msg) / success(msg) / error(msg)` on `ToastManager.state`;
`message`, `isLoading`, `isError` are derived.

## 8. Listed stream status — `StreamStatus` (explicit, decided per row)

`StreamStatus.of(duration:uploadedDate:now:)` classifies a feed/search/channel
row as `.video`, `.live`, or `.upcoming(Date)` from Piped's indirect signals
(`duration == -1` and no date → live; a UTC `yyyy-MM-dd HH:mm` date in the
future → upcoming). Rows render from it: LIVE badge and "Live now" caption,
"Premieres Today at 3pm ET" with **no play/queue/context menu** for an unaired
premiere (`isPlayable == false`), the duration pill and upload date otherwise.
Related: `FeedPublication` + `PublicReleaseStore` move a members-early video's
sort date to when it first became visible to this viewer; `FeedLogic.sections`
splits the feed into Live now / Upcoming (soonest first) / uploads so live rows
(`uploaded == -1`) and future premieres do not sink or pin in the main list.
`QueueItem.isLive` (from `StreamResponse.livestream`) drives `RecentsPolicy`:
live items are never remembered, resumed, completed, or offered for download.

## 9. Mock stream behaviour — `FixtureURLProtocol.StreamMode` (explicit)

`normal / networkFailure / pipedError / instanceDown`, chosen from the launch
flags by `StreamMode.from(arguments:)`. Test-only.

## 10. Sleep — implicit (`sleepMinutesRemaining` + `stopAfterCurrentEpisode`)

Two independent "stop later" modes: a countdown and an end-of-episode flag. They
are genuinely independent (both can be armed), so two values is the honest model.

## 11. Audio session — `wasPlayingBeforeInterruption` + `AudioSessionPolicy`

Interruption began/ended and route changes are decided by the pure
`AudioSessionPolicy`; the one remembered bit is whether to resume. Every event
is logged with its reason by name (`interruptionReasonName`,
`routeChangeReasonName`): a Bluetooth drop arrives as an interruption with
reason `routeDisconnected` that never gets its `.ended`, so nothing waits for
one — `.began` pauses at once and the user's next Play resumes (or, after a
long pause, rebuilds). A media-services reset drops the dead `AVPlayer` and
moves to `paused`, so the next Play takes the "no player" path and rebuilds.
Remote commands (`PlayerState+RemoteCommands`) are logged on receipt under
`remote` with the phase they found.

## Test backends (not app state, but state the tests rely on)

`MockMode`: `--uitest-mock` (in-process fixtures, `/streams/<id>` personalized
by `FixtureCatalog`) or `--uitest-instance <url>` (the fake Piped backend,
`scripts/fake_piped`). Both wipe persisted state and keep the Cast SDK inert.

## Instance choice — `SettingsLogic.initialInstance` (explicit, decided once)

stored value (including an explicit clear, "") → that; else prior app *content*
present → `legacyInstance` (upgrade keeps what the user had); else `noInstance`
(a fresh install ships with no server). Persisted on first launch so the decision
is never re-evaluated. `isConfigured` drives `OfflineLogic.screen`: Feed/Search
show `InstanceSetupView` (enter a URL, or "Try the demo library") until set.

## Instance failover — `InstanceRoute` (explicit)

`InstanceRouter.shared` holds the route; `PipedAPI.fetch` reads it once per request
and writes it after a success (pure decisions in `InstanceFailover`).

```
primary ─request succeeds on the fallback (primary unreachable)─▶ fallback(until: now+5m)
fallback(until) ─request succeeds on the primary─▶ primary
fallback(until) ─now ≥ until─▶ (order is primary-first again; route unchanged until the next success)
```

| Route at request time | Order tried | Moves to the next when |
|---|---|---|
| `primary`, or `fallback(until)` with `now ≥ until` | primary, fallback | `RetryPolicy.isTransient(error)` after the retry budget |
| `fallback(until)` with `now < until` | fallback, primary | same |

No fallback configured (or equal to the primary), or a URL not built on the
primary base (absolute media/caption URLs): only the URL as given.

