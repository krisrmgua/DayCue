# DayCue

macOS menu bar app for today's calendar meetings.

- Lists today's events from Apple Calendar (including Google calendars synced into Calendar)
- Click a meeting to open its Zoom link when one is in the event URL, location, or notes
- Configurable cue window (minutes before start) that floats under the menu bar with the meeting name and countdown; draggable, position remembered

## Requirements

- macOS 13+
- Calendar access (System Settings → Privacy & Security → Calendars)

## Build / install

```bash
./build-app.sh --install
```

Installs to `~/Applications/DayCue.app` and launches it.

## Prefs

Stored in `UserDefaults` for `com.kris.daycue`:

- Cue minutes before start (default 5)
- Floating panel position
- Launch at login
