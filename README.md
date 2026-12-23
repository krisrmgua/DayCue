# DayCue

macOS menu bar app for today’s calendar meetings — and optionally your Jira tickets.

DayCue reads events from Apple Calendar (including Google calendars synced into Calendar), lists them in a compact menu, and can float a small always-on-top cue before a meeting starts. Hover a meeting for time, calendar, location, and notes; click to open Zoom / Meet when a link is present. Turn on Jira in Preferences to show tickets under the meeting list (active sprint, assigned, in progress, watching, or custom JQL) — hover a ticket for summary / description / comments, click to open in Jira, right-click to change status.

<p align="center">
  <img src="docs/screenshots/popover.png" alt="DayCue menu — daily agenda spine and Jira ticket list" width="406" />
</p>

## Screenshots

| Menu | Meeting hover | Jira hover |
| --- | --- | --- |
| <img src="docs/screenshots/popover.png" alt="DayCue menu with daily agenda and Jira tickets" width="260" /> | <img src="docs/screenshots/meeting-tooltip.png" alt="Meeting speech-bubble tooltip" width="260" /> | <img src="docs/screenshots/jira-tooltip.png" alt="Jira ticket speech-bubble tooltip" width="260" /> |

| Floating cue | Preferences |
| --- | --- |
| <img src="docs/screenshots/cue.png" alt="Floating meeting cue" width="260" /> | <img src="docs/screenshots/preferences.png" alt="DayCue Preferences — popover appearance themes" width="260" /> |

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

- **Daily agenda** — timed meetings on a vertical time spine with calendar-colored bubbles (and optional Zoom camera); past rows fade; hover highlights the row and opens a speech-bubble card (title, time range, calendar, Zoom/join, expandable location + notes)
- **Day browser** — previous / next day in the header, **Go2 Today** to jump back; reopening the menu always returns to today
- **Day strip** — configurable workday timeline above the agenda; overlapping meetings stack in lanes; pills use each calendar’s color; optional Zoom styling (blue fill + white camera); full-height white now needle with dark halo
- **Floating day strip** — optional always-on-top compact strip (prefs toggle; drag to move, position remembered); hover shows a meeting card (title, time, calendar); click a Zoom / join pill to open the link
- **Join links** — prefers Zoom **Start** for hosts; falls back to join / Meet / Teams / Webex from the event URL, location, or notes
- **Floating cue** — always-on-top countdown before start, elapsed timer once started; dismissible; position remembered
- **Meeting alert** — optional sound at start (or up to 10 minutes before); repeat count; default sound is Hero
- **Jira ticket list** (optional) — choose how tickets load: active sprint (Scrum default), assigned to me, in progress, watching, or custom JQL; sortable Key / Status / Summary headers; status colors and story points; hover for formatted description / comments; click opens the ticket; right-click changes status (Parent-required workflows are called out clearly)
- **Popover appearance** — eight themes (Native macOS default, plus Midnight Glass, Warm Graphite, Ocean Blue, Teal Terminal, Soft Light, Violet Night, Copper Dark) for the menu, floating strip, and hover cards
- **Menu bar icons** — 10 glyphs in color or white; optional cue flash (orange → red) while the floating cue is up; optional yellow ↔ green pulse while a meeting is in progress and the cue is closed
- **Calendars** — enable/disable calendars and override day-strip colors; Reset restores Calendar.app’s color
- **Outside click dismiss** — clicking the desktop closes the menu and any hover card
- **Launch at login** — optional

## Requirements

- macOS 13+
- Calendar access (System Settings → Privacy & Security → Calendars) — choose **Full Access**
- Optional: Jira Cloud site + Atlassian API token (Preferences → Jira)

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

Regenerate README screenshots (writes into `docs/screenshots/`, then quits):

```bash
/path/to/DayCue.app/Contents/MacOS/DayCue --capture-docs "$(pwd)/docs/screenshots"
```

## Preferences

Open **Preferences** from the menu footer or right-click the menubar icon. Settings use a sidebar (Appearance, Meetings, Day strip, Calendars, Jira, General).

| Setting | Default |
| --- | --- |
| Popover appearance | Native macOS |
| White menu bar icon | on |
| Dark menu-bar background | off (soft black capsule behind the glyph, like Repoes Sweep) |
| Flash icon with meeting cue | off (when white icon or dark background is on) |
| Pulse icon during meetings | off (yellow ↔ green when cue is closed; when white icon or dark background is on) |
| Menubar icon | people + clock |
| Floating cue | on, 5 minutes before start |
| Meeting alert | on, at start, Hero, repeat 3× |
| Day strip | on, 9 AM–5 PM |
| Floating day strip | off (always on top; hover card + click-to-join) |
| Zoom icon in pills | on |
| Jira ticket list | off — site URL, Atlassian email, API token; ticket source Active sprint (or Assigned / In progress / Watching / Custom JQL); assigned-to-me (sprint only); max issues |
| Launch at login | off |

Prefs live in `UserDefaults` for `app.daycue`. The Jira API token is stored under `~/Library/Application Support/DayCue/` (mode `0600`), not Keychain, so ad-hoc rebuilds do not re-prompt.

## Privacy

DayCue reads calendar events locally via EventKit. It does not send calendar data to a network service. Join links open in the system default handler (Zoom / browser).

Optional Jira support talks only to your configured Atlassian site (`/rest/api/3/...`) with the API token you paste in Preferences. The token stays on disk in Application Support; ticket data for your chosen source is fetched to display in the menu and is not uploaded elsewhere.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Please report security issues privately as described in [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE)
