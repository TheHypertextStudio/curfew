# Desktop widget

The Curfew widget shows the time left until curfew as hours and minutes
("7:17"), the curfew time, and a sun over a line. The sun's height is the
share of the waking day that is still left. The waking day runs from the
unlock that began it to curfew, or from midnight when the day before was a day
off. While the Mac is locked the widget says "That's the day." and names the
unlock time, and on a day off it says "No curfew today."

## How the timeline stays exact

`CurfewWidgetForecast` says what the widget shows at any moment, and
`CurfewWidgetTimeline` samples it into entries. Both are free of WidgetKit, so
`CurfewWidgetTimelineTests` covers them directly. The Control Center control
reads the same forecast, so it shows the same countdown.

The forecast uses the app's live state until the window it describes ends,
because it carries extensions, overrides and Call it a day, which the schedule
cannot know about. The live state names the exact second the countdown ends,
including the end of an override that locks the Mac again. The forecast never
discards it for its age. A locked state holds until its unlock, and a working
state holds until its deadline. After that the mirrored schedule decides, which
the app writes with the schedule in force, so the widget shows no curfew while
the weekly schedule is off.

The timeline has one entry for every minute the countdown changes over the
next 24 hours, plus one at each curfew, unlock and day-off midnight. That is at
most about 1,450 entries. Each entry carries the whole face, so the countdown
and the sun are exact to the minute for a full day even if macOS never reloads
the widget. WidgetKit asks for a new timeline after six hours, so a reload that
macOS defers by many hours still lands inside the day the old one covers. The
countdown keeps the established "H:MM" look rather than a system timer, which
would add ticking seconds.

## How the app keeps the widget current

`WidgetMirror` in the app owns every write to the App Group files and every
WidgetKit reload. The last step of every tick, armed or not, hands it what the
tick settled: the settings with the schedule in force, the evaluation, the
countdown's deadline, whether Curfew is armed, the day, and the time zone. It
writes `widget-settings.json` and `widget-enforcement.json` and reloads the
widget and the control only when that differs from what it last published. Of
the settings, only the schedule and the warning intervals count, because the
widget reads nothing else. A tick that changes nothing the widget draws writes
nothing.

As a result, a schedule or settings edit, more time, an override or its end,
Call it a day, the lock and the unlock, Sunrise, arming or disarming, a new day
and a time zone change each reach the widget within a second. No feature calls
WidgetKit itself, so none can forget to. The mirror also republishes after the
Mac wakes and after someone sets the clock, since neither changes what the app
sees but either can leave the widget on an old timeline.

Deadlines that differ by less than a minute count as the same. An hours-mode
curfew creeps by seconds as the work total rounds, and the widget shows whole
minutes, so republishing every second would only spend WidgetKit's reload
budget. While someone is idle in hours mode, the deadline moves a minute for
each idle minute, and the widget reloads each time. If WidgetKit throttles
those reloads, the hours-mode countdown can run ahead of the app until the next
reload lands. Time-mode curfews never move on their own, so this does not apply
to them.

## The 0.0.25 "15:00" bug

Through 0.0.25 the provider wrote one entry for now, entries every 15 minutes
for the next two hours, and entries at the warning stages in the last 30
minutes. It set the reload for 15 minutes after the last of those, which was
after curfew. A timeline built at the 5:00 AM unlock therefore held its 7:00 AM
entry ("15:00") until 9:30 PM. 0.0.26 counted down exactly for an hour and every
five minutes after that. The timeline is now exact for every minute of the next
day.

## Risk and rollback

The widget reloads only when what it draws changes, which is a few times on an
ordinary day and stays inside WidgetKit's daily refresh budget. The live-state
file gains an optional `deadline` field. An older widget ignores it, and the
new widget falls back to the old derivation when it is missing, so either side
can roll back alone. To roll back, revert the commit.
