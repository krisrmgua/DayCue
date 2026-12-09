# DayCue

macOS menu bar app for today’s calendar meetings.

DayCue reads events from Apple Calendar (including Google calendars synced into Calendar), lists them in a compact menu, and can float a small always-on-top cue before a meeting starts. Click a meeting (or the cue’s join button) to open Zoom / Meet when a link is present. An optional always-on-top day strip shows the workday at a glance — hover a pill for meeting details, click a Zoom pill to join.

<p align="center">
  <img src="docs/screenshots/popover.png" alt="DayCue menu — today’s meetings and day strip" width="406" />
</p>

## Screenshots

| Menu | Floating cue | Preferences |
| --- | --- | --- |
| <img src="docs/screenshots/popover.png" alt="DayCue menu" width="260" /> | <img src="docs/screenshots/cue.png" alt="Floating meeting cue" width="260" /> | <img src="docs/screenshots/preferences.png" alt="DayCue Preferences" width="260" /> |

Day strip in the menu (9 AM–5 PM) with a high-contrast now needle:

<p align="center">
  <img src="docs/screenshots/day-strip.png" alt="Workday timeline strip" width="520" />
</p>

Floating day strip (always on top) with hover card — click a Zoom pill to open the join link:

<p align="center">
  <img src="docs/screenshots/floating-strip.png" alt="Floating day strip with meeting hover card" width="420" />
</p>

Menu bar icon choices (color + white sets):

<p align="center">
  <img src="docs/screenshots/menubar-icons.png" alt="DayCue menubar icon set — all 10 color and white glyphs" width="560" />
</p>

## Features

- **Meeting list** — today’s timed events in a compact menu; hover a row to highlight it in that calendar’s color
- **Day browser** — previous / next day in the header, **Go2 Today** to jump back; reopening the menu always returns to today
- **Day strip** — configurable workday timeline; overlapping meetings stack in lanes; pills use each calendar’s color; optional Zoom styling (blue fill + white camera); full-height white now needle with dark halo
- **Floating day strip** — optional always-on-top compact strip (prefs toggle; drag to move, position remembered); hover shows a meeting card (title, time, calendar); click a Zoom / join pill to open the link
- **Join links** — prefers Zoom **Start** for hosts; falls back to join / Meet / Teams / Webex from the event URL, location, or notes
- **Floating cue** — always-on-top countdown before start, elapsed timer once started; dismissible; position remembered
- **Meeting alert** — optional sound at start (or up to 10 minutes before); repeat count; default sound is Hero
- **Menu bar icons** — 10 glyphs in color or white; optional cue flash (orange → red) while the floating cue is up; optional yellow ↔ green pulse while a meeting is in progress and the cue is closed
- **Calendars** — enable/disable calendars and override day-strip colors; Reset restores Calendar.app’s color
- **Launch at login** — optional

## Requirements

- macOS 13+
- Calendar access (System Settings → Privacy & Security → Calendars) — choose **Full Access**

## Build / install

```bash
./build-app.sh --install
```

Builds a release binary, stamps `CFBundleShortVersionString` from the latest `v*` git tag (auto-bumped when PRs merge to `main`), signs it ad hoc with a stable bundle identifier (`app.daycue`), installs to `~/Applications/DayCue.app`, and launches it. The menu footer shows that version next to Quit.

Build only:

```bash
./build-app.sh
```

Output: `build/DayCue.app`

Open Preferences from the menu footer, right-click the menubar icon, or:

```bash
/path/to/DayCue.app/Contents/MacOS/DayCue --open-preferences
```

## Preferences

Open **Preferences** from the menu footer or right-click the menubar icon.

| Setting | Default |
| --- | --- |
| White menu bar icon | on |
| Flash icon with meeting cue | off (only when white icon is on) |
| Pulse icon during meetings | off (yellow ↔ green when cue is closed; only when white icon is on) |
| Menubar icon | people + clock |
| Floating cue | on, 5 minutes before start |
| Meeting alert | on, at start, Hero, repeat 3× |
| Day strip | on, 9 AM–5 PM |
| Floating day strip | off (always on top; hover card + click-to-join) |
| Zoom icon in pills | on |
| Launch at login | off |

Prefs live in `UserDefaults` for `app.daycue`.

## Privacy

DayCue reads calendar events locally via EventKit. It does not send calendar data to a network service. Join links open in the system default handler (Zoom / browser).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Please report security issues privately as described in [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE)
