@fake-server
Feature: Moving on to the next queued video
  As a listener with a queue playing in my pocket
  I want the next video to start when the current one ends
  So that the queue never stops while the app is in the background

  # Stream URLs die before they are old: the instance's cached answer is itself
  # up to an hour old, YouTube culls URLs early, and they are bound to the
  # network they were minted on. Discovering that at the hand-off, in the
  # background, costs the whole queue — iOS suspends the silent app before the
  # retry finishes. So shortly before the end the app asks the server whether
  # the next item's stored URL still answers and, if not, mints a fresh one
  # while audio is still playing. The fake backend's /expire prefix hands out
  # URLs that answer 403 until the app asks for a fresh one (?refresh=1).
  @expired-urls
  Scenario: A queued video whose stream URL has expired still starts when its turn comes
    Given I have searched for "anything"
    When I tap the play button on the first result
    Then the player should report "Playing"
    When I tap the queue button on the second result
    Then the queue should contain 2 items
    And the mini player should move on to the next video within 60 seconds
    And the playback position should pass 0:02
