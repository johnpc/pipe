Feature: Audio language
  As a listener
  I want dubbed videos to play in my language
  So that I hear English by default and can switch to another track when I want

  Scenario: Audio language defaults to English
    Given I am on the Settings tab
    Then the audio language setting should be "English"

  Scenario: A dubbed video starts in English
    Given a video is playing
    And I open the full player
    Then the audio language menu should show "English"

  Scenario: The language pill names the language, not the region
    Given a video is playing
    And I open the full player
    Then the audio language menu should read exactly "English"

  Scenario: Switching a dubbed video to another language
    Given a video is playing
    And I open the full player
    When I choose "Spanish" from the audio language menu
    Then the audio language menu should show "Spanish"

  Scenario: Switching language while watching the video
    Given a video is playing
    And I open the full player
    And I enable "Show Video"
    Then the video surface should be shown (PiP-capable)
    And the audio language menu should show "English"
    When I choose "Spanish" from the audio language menu
    Then the audio language menu should show "Spanish"
