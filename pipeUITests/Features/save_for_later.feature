Feature: Save for Later
  As a user
  I want to save videos to a list from wherever I see them
  So that I can watch them later from the Saved tab

  Scenario: Empty saved state
    Given I have saved nothing
    When I open the Saved tab
    Then I should see a "Nothing Saved" empty state

  Scenario: The bookmark on a search result saves the video to the Saved tab
    Given I have searched for "MrBeast"
    When I tap the bookmark on the first result
    Then the bookmark on the first result should show the video as saved
    When I open the Saved tab
    Then the saved video should appear in my Saved list

  Scenario: The bookmark on the detail page saves the video before its details load
    Given I have searched and opened a video
    When I tap the bookmark on the detail page
    And I open the Saved tab
    Then the saved video should appear in my Saved list
