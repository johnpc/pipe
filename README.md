![pipe — audio-first player for Piped](docs/banner.png)

# pipe

A native **iOS audio/video player for [Piped](https://github.com/TeamPiped/Piped)**
(a privacy-friendly YouTube frontend). pipe is **audio-first**: it treats YouTube
like a podcast/music library — background audio, a mini player, a queue, followed
channels, a chronological feed, and watch history — while still handling full
video and Picture-in-Picture when you want it.

No account. No ads. No tracking by default.

## 📲 Download the beta

**TestFlight:** https://testflight.apple.com/join/Z8HcBR1K

Requires iOS 26 or later.

## Features

### Playback
- **Background audio** — keeps playing when the app is backgrounded or the screen locks.
- **Mini player + full player** — a persistent mini bar with a tap-to-expand full-screen player (artwork, scrubber, speed, chapters, info, comments).
- **Queue** — add to queue, play next, reorder, and remove; the queue is persisted across launches.
- **Lock screen & Control Center** — play/pause, skip ±10s, next/previous track, and scrubbing via the system now-playing controls.
- **Playback speed** — remembered across items (podcast-style).
- **Audio / video toggle** — play the audio-only stream to save data, or switch to full video.
- **Picture-in-Picture** — floats into PiP automatically when you background a playing video.
- **Resume where you left off** — playback position is remembered per video.
- **SponsorBlock** — auto-skips sponsor/self-promo/intro/outro segments (toggle in the player); on by default.
- **Chapters** — jump between chapters; the now-playing label tracks the current chapter.
- **Sleep timer** — sleep after N minutes, or "stop at end of episode".

### Discovery & library
- **Search** with search-as-you-type suggestions and search history.
- **Trending** and a chronological **feed** of your followed channels (with sort + "hide watched").
- **Followed channels** and channel browsing (videos, subscriber counts).
- **Playlists** — browse, play all, and save.
- **Comments** rendered as rich text; video descriptions rendered as HTML.
- **Save for later** — a bookmark on every video row and detail page; the **Saved** tab lists them. **Watch history (Recents)** sits behind the clock in the Feed toolbar.
- **Downloads & Offline Mode** — download for offline playback and hide network-dependent tabs.

## How it works

pipe is a **SwiftUI** app (iOS 26+, Swift 5) that talks directly to a Piped API
instance over HTTPS. There's no backend of our own for content — the app is a
thin, native client over Piped.

- **Playback** is built on **AVFoundation (`AVPlayer`)**. A `PlayerState` store
  owns playback + the queue; audio-session, now-playing, SponsorBlock, chapters,
  and stall/end-of-item recovery are layered on as focused extensions.
- **Networking** goes through a single `PipedAPI` layer (pure URL builders +
  decoding), so it's fully unit-testable.
- **Architecture:** views only render; logic lives in pure `*Logic` helpers and
  `ObservableObject` stores with injected dependencies. Every feature ships as a
  thin vertical slice with a Gherkin acceptance scenario (`.feature` files run by
  a native Swift runner) plus colocated unit tests.

### Choosing a Piped instance

pipe is an instance-agnostic client and **ships with no server**. On first launch
the Feed and Search tabs ask you for the address of the Piped API instance you use
(for example your own self-hosted one); nothing is fetched until you enter one. You
can change it any time in **Settings → Piped Instance**, or clear it to return to
the setup screen. The setup screen also offers **pipe's demo library**
(`https://d2554qyjuoitlv.cloudfront.net`), a handful of labelled sample clips served
from a static host with no streaming service behind them, for trying the app.
Installs from before this rule existed keep the instance they were already using.

### Diagnostics & telemetry (opt-in)

pipe keeps a **structured, on-device diagnostic log** of playback events
(item start, play/pause, end-of-item, stalls, SponsorBlock skips, audio
interruptions, stream errors). You can **share or clear** this log any time from
**Settings → Diagnostics** — nothing leaves your device unless you choose to.

There is also an **opt-in cloud upload** (Settings → Diagnostics → *Upload
Diagnostics*, **off by default**). When enabled, batched structured records are
sent to a small serverless backend so playback issues can be root-caused from
real-device data. Uploads are attributed by a random, anonymous per-install id —
no account, no personal data.

- **Backend:** API Gateway → Lambda → S3 (infra lives in the private
  [`johnpc/pipe-logs`](https://github.com/johnpc/pipe-logs) repo).
- **Region:** `us-west-2`.
- **Storage layout:** one newline-delimited JSON (NDJSON) record per event, keyed
  `device/<deviceId>/<YYYY-MM-DD>/<receivedAt>-<sessionId>.json`, auto-expiring
  after 90 days.

Each record carries `deviceId`, `sessionId`, `appVersion`, `receivedAt`, `ts`,
`category`, `message`, and typed `fields` — for example an end-of-item event:

```json
{ "deviceId": "…", "sessionId": "…", "appVersion": "1.0(1)",
  "receivedAt": "2026-07-01T18:00:00.000Z", "ts": "2026-07-01T17:59:00.000Z",
  "category": "end", "message": "fired",
  "fields": { "reached": "1800", "expected": "3600", "outcome": "recover" } }
```

**Reading the logs** (maintainers, AWS profile `personal`, region `us-west-2`):

```bash
export AWS_PROFILE=personal AWS_REGION=us-west-2
B=pipelogsstack-logsbucket9c4d8843-gqkprfvgfll6

# Which devices have reported?
aws s3 ls s3://$B/device/

# Everything a device sent, then read a day's events
aws s3 ls s3://$B/device/<deviceId>/ --recursive
aws s3 cp s3://$B/device/<deviceId>/2026-07-01/ ./logs/ --recursive
cat ./logs/*.json | jq -c 'select(.category=="end")'

# Query one object in place, without downloading (S3 Select)
aws s3api select-object-content --bucket $B --key '<key>' \
  --expression "SELECT * FROM S3Object[*] s WHERE s.category='end'" \
  --expression-type SQL \
  --input-serialization '{"JSON":{"Type":"LINES"}}' \
  --output-serialization '{"JSON":{}}' /dev/stdout
```

## Testing philosophy: no flaky tests

Every test in CI runs exactly once and must pass every time. There are no retries,
no re-runs, no skips, and no quarantine list. A test that only passes sometimes is
a failing test: find the root cause (a race, a missing wait, shared state, a real
bug), fix it, and keep the assertion strict. Acceptance scenarios never touch the
live Piped instance — they run against in-process fixtures (`--uitest-mock`) or the
bundled fake backend (`scripts/fake_piped`, see below), both fully under our control.

### The fake Piped backend

`scripts/fake_piped/server.py` is a dependency-free Python server that speaks the
subset of the Piped API the app uses, answers from the same fixtures the UI tests
use (per video id), and serves a synthetic 30-second clip as HLS, MP4, and M4A.
It is how:

- **CI** proves playback end to end (scenarios tagged `@fake-server` play real
  audio and assert the position advances) without YouTube or the network.
- **App Store review** gets a working app with no YouTube content anywhere:
  `--export-static` writes the whole API as static files with a labelled demo
  catalogue (`--catalog demo`: "Demo Clip N", "Demo Channel X", comments off), and
  `scripts/fake_piped/deploy.sh` hosts it (private S3 behind CloudFront). The review
  notes tell the reviewer to tap "Try the demo library" on the setup screen.
- **Local development** gets a backend that never changes.

```bash
python3 -I scripts/fake_piped/server.py --port 8765          # 127.0.0.1 only
python3 -I scripts/fake_piped/server.py --export-static out/ --base-url https://demo.example/pipe
```

## Building from source

```bash
# Requires Xcode 26+ and an iOS 26 simulator.
xcodebuild build -scheme pipe \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'

# Full local quality gate (line limits, tests + coverage, CRAP, build):
bash scripts/quality.sh
```

Diagnostics upload is optional for local builds; the ingest API key is injected
at build time from a gitignored `pipe/Secrets.xcconfig` (see `CLAUDE.md` for how
to fetch it from AWS). Builds work fine without it — upload simply no-ops.

## Tech stack

- **SwiftUI**, iOS 26+, Swift 5
- **AVFoundation** (`AVPlayer`) for playback
- **Swift Testing** + XCTest (unit, view-render, and Gherkin acceptance tests)
- Talks to a **Piped** API instance over HTTPS (no auth)

## License

See the repository for license details.
