@fake-server
Feature: Resuming after a long pause
  As a listener who paused a while ago (or whose headphones disconnected)
  I want Play, in the app or on the lock screen, to bring the sound back
  So that a connection that died while I was paused never leaves me in silence

  # Stream URLs are time-limited, and the connection behind a paused player
  # dies once iOS suspends the app. Play therefore rebuilds the item from a
  # fresh URL at the same position when the pause was long (or the URL aged).
  # The threshold is minutes in the app; @short-resume makes every pause count
  # as long so the scenario is deterministic. The position must carry over: a
  # reload that restarted from 0:00 would be a regression.
  @short-resume
  Scenario: Play after a long pause reloads the stream and continues where it stopped
    Given a video is playing
    And the playback position should pass 0:02
    When I tap pause
    Then playback should be paused
    When I tap play
    Then the playback position should continue from 0:02

  # The fake backend's /stall prefix serves media that answers but never sends
  # a byte — what a dead connection looks like to AVPlayer, which waits without
  # error. The watchdog reloads on the load-failure budget and then reports,
  # instead of buffering forever.
  @stalled-media
  Scenario: A stream that stops sending data is reloaded and then reported, never buffered forever
    Given I have searched for "anything"
    When I tap the play button on the first result
    Then the player should report "Buffering"
    And the player should report "Failed" within 100 seconds
    And the mini player status should say "Couldn't play. Tap play to retry."
