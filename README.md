# DayCue

macOS menu bar app for today’s calendar meetings.

DayCue reads events from Apple Calendar (including Google calendars synced into Calendar), lists them in a compact menu, and can float a small always-on-top cue before a meeting starts. Click a meeting (or the cue’s join button) to open Zoom / Meet when a link is present.

<p align="center">
  <img src="docs/screenshots/popover.png" alt="DayCue menu — today’s meetings and day strip" width="406" />
</p>

## Screenshots

| Menu | Floating cue | Preferences |
| --- | --- | --- |
| <img src="docs/screenshots/popover.png" alt="DayCue menu" width="260" /> | <img src="docs/screenshots/cue.png" alt="Floating meeting cue" width="260" /> | <img src="docs/screenshots/preferences.png" alt="DayCue Preferences" width="260" /> |

Day strip (9 AM–5 PM) at a glance:

<p align="center">
  <img src="docs/screenshots/day-strip.png" alt="Workday timeline strip" width="520" />
</p>

Menu bar icon choices (color + white sets):

<p align="center">
  <img src="docs/screenshots/menubar-icons.png" alt="DayCue menubar icon set — all 10 color and white glyphs" width="560" />
</p>

## Features

- Today’s timed meetings in a MeetingBar-style list, with a configurable workday timeline strip
- Prefers Zoom **Start** links for hosts; falls back to join / Meet / Teams / Webex when found in the event URL, location, or notes
- Floating cue under the menu bar: countdown before start, elapsed timer once started, dismissible, position remembered
- Preferences for cue timing, day strip hours, launch at login, and menubar icon

## Requirements

- macOS 13+
- Calendar access (System Settings → Privacy & Security → Calendars) — choose **Full Access**

## Build / install

```bash
./build-app.sh --install
```

Builds a release binary, signs it ad hoc with a stable bundle identifier (`app.daycue`), installs to `~/Applications/DayCue.app`, and launches it.

Build only:

```bash
./build-app.sh
```

Output: `build/DayCue.app`

## Preferences

Open **Preferences** from the menu footer or right-click the menubar icon.

| Setting | Default |
| --- | --- |
| Floating cue | on, 5 minutes before start |
| Day strip | on, 9 AM–5 PM |
| Zoom icon in pills | on |
| Launch at login | off |
| Menubar icon | people + clock, white |

Prefs live in `UserDefaults` for `app.daycue`.

## Privacy

DayCue reads calendar events locally via EventKit. It does not send calendar data to a network service. Join links open in the system default handler (Zoom / browser).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Please report security issues privately as described in [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE)
