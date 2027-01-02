# Release checks

Automated Lua tests passed for farm tracking, saved-variable compatibility, live rates, resize geometry, independent settings and opacity, cutoff boundaries, screen visibility and history caching.

In-game smoke test:
- Open the main window, drag the lower-right handle to a wide/short and tall/narrow size. All contents should scale together below the previous minimum, never enlarge beyond the original font sizes, and remember size/position.
- Open settings using the addon's slash command followed by settings. Select a farm duration; verify short farms are excluded and the setting persists. The settings window stays fully visible while both opacity sliders alter only the main window.
- Verify the live rate falls while idle, and resumes showing updated measurements on reopening a closed window. Tracking must continue even while closed.
- Gold history uses the latest accepted auction scan, new/deleted farms and missing item data. EXP history refreshes on opening then hourly, or on saves/deletes/goal changes.
- Confirm no Lua errors during these checks; in-game testing is pending.
