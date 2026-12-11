# Desktop widget

The Curfew widget shows the time left until curfew as hours and minutes
("7:17"), the curfew time, and a sun over a line. The sun's height is the
share of the waking day that is still left. The waking day runs from the
unlock that began it to curfew, or from midnight when the day before was a day
off. While the Mac is locked the widget says "That's the day." and names the
unlock time, and on a day off it says "No curfew today."

## How the timeline stays current

`CurfewWidgetTimeline` decides every entry and the reload time. It is free of
WidgetKit, so `CurfewWidgetTimelineTests` covers it directly.

The timeline resolves one deadline when WidgetKit asks for it. The app's live
state wins while it is under 90 minutes old, because it carries extensions and
overrides that the schedule cannot know about. Otherwise the mirrored schedule
decides. Every entry up to the unlock counts down to that one deadline, so an
extension holds for the whole timeline rather than only its first entry.

Entries land on every minute where the countdown changes for the next hour.
After that they land on every fifth minute up to curfew, and there is one more
at curfew, at the unlock and at midnight. WidgetKit asks for a new timeline
after an hour. If macOS defers that reload, the widget falls behind by at most
five minutes and still changes to the locked face at curfew.

The app writes its live state before it asks WidgetKit to reload on a phase or
warning change, so the new timeline reads the state that triggered it.

## The 0.0.25 "15:00" bug

Through 0.0.25 the provider wrote one entry for now, entries every 15 minutes
for the next two hours, and entries at the warning stages in the last 30
minutes. It set the reload for 15 minutes after the last of those, which was
after curfew. A timeline built at the 5:00 AM unlock therefore held its 7:00 AM
entry ("15:00") until 9:30 PM. The new timeline has no gap longer than five
minutes before curfew and reloads within the hour.

## Risk and rollback

The change touches only the widget extension, the widget's tests, and the order
of two calls in the app's phase-transition handler. Reloading every hour stays
well inside WidgetKit's daily refresh budget. To roll back, revert the commit.
The App Group files and their formats are unchanged.
