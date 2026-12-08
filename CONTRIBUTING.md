# Contributing to DayCue

Thanks for helping improve DayCue.

## Development

1. Clone the repo on macOS 13+
2. Install Xcode Command Line Tools (or Xcode)
3. Build and run:

```bash
./build-app.sh --install
```

Swift sources live under `Sources/DayCue/`. Menubar icon assets are in `Resources/MenuBarIcons/`.

## Pull requests

- Keep changes focused; prefer small PRs
- Use conventional commits when practical (`feat:`, `fix:`, `docs:`, `chore:`)
- Update the README if behavior or install steps change
- Bump `CFBundleShortVersionString` / `CFBundleVersion` in `Resources/Info.plist` for user-visible releases

## Code style

- Match existing Swift / AppKit patterns in the repo
- Avoid adding personal names, emails, employer details, or machine-specific paths
- Do not commit secrets, keychains, or local signing certificates

## Testing checklist

- [ ] App launches as a menu bar (LSUIElement) app
- [ ] Calendar Full Access still works after install
- [ ] Today’s meetings list and day strip look correct
- [ ] Cue appears before a meeting and auto-closes after end
- [ ] Join / Start link opens when present; “No Zoom link” when not
