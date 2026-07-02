# ClaudeBar

A lightweight macOS menu bar app that shows your **Claude usage limits at a glance** — the same numbers as Claude Code's `/usage` command, without opening a terminal.

```
5h 14% · 7d 2%        ← lives in your menu bar
```

Click it for the details:

```
ClaudeBar
─────────────────────────────────────
Session (5 hr): 14%  (resets 9:50 PM)
Week — all models: 2%  (resets Sat 1:00 AM)
Week — Sonnet: 6%  (resets Tue 3:00 AM)
─────────────────────────────────────
API spend (month-to-date): $12.87
─────────────────────────────────────
Updated 5:22 PM
Refresh Now                       ⌘R
Set Admin API Key…
Quit ClaudeBar                    ⌘Q
```

Native Swift/AppKit. No Electron, no dock icon, no dependencies, ~10 MB of RAM.

## Features

- **Session & weekly limits** — 5-hour session % and 7-day % (all models, plus per-model windows and extra-usage spend when your plan reports them), with reset times.
- **Self-healing token** — when your Claude Code login token goes stale, ClaudeBar quietly runs the CLI once in the background to refresh it. No manual steps.
- **API spend (optional)** — month-to-date organization spend from the official Admin Usage & Cost API, if you also use the pay-as-you-go API.
- **Respectful polling** — plan limits every 2 minutes, spend every 30 minutes.

## Requirements

- macOS 13+ (Apple Silicon; see [Intel Macs](#faq) below)
- [Claude Code](https://claude.com/claude-code) installed and logged in — ClaudeBar reads its login token; it has no login flow of its own
- Xcode Command Line Tools, for building: `xcode-select --install`
- Optional: an Anthropic **Admin API key** (`sk-ant-admin-…`) for the API spend line

## Install

Build from source (takes ~2 minutes, avoids all Gatekeeper warnings):

```bash
git clone https://github.com/<you>/ClaudeBar.git
cd ClaudeBar
./make-app.sh
mv ClaudeBar.app /Applications/
open /Applications/ClaudeBar.app
```

**First launch:** macOS asks permission for ClaudeBar to read the *"Claude Code-credentials"* Keychain item. Enter your password and click **Always Allow** — otherwise it will ask again on every refresh.

**Launch at login:** System Settings → General → Login Items → **+** → ClaudeBar.app.

## How it works

### Plan limits

Claude Code stores its OAuth login token in your macOS Keychain. ClaudeBar reads that token (never a password, never your account credentials) and calls the same usage endpoint Claude Code's `/usage` command uses:

```
GET https://api.anthropic.com/api/oauth/usage
```

⚠️ **This endpoint is undocumented.** It's what Claude Code itself uses, but Anthropic could change or remove it at any time. If the plan-limits section suddenly breaks, that's the likely reason.

### Token refresh

The CLI's token expires roughly 8 hours after its last use, and only the Claude Code CLI can refresh it (ClaudeBar deliberately never touches the OAuth refresh flow, so it can't invalidate your Claude Code session). When ClaudeBar sees an expired token it runs

```
claude -p ok --model haiku
```

once in the background — a one-token call with negligible usage cost — which makes the CLI refresh and re-store its token. A 10-minute cooldown and a 120-second watchdog keep this from ever looping or hanging.

### API spend (optional)

If you set an Admin API key, ClaudeBar also calls the official [Usage & Cost Admin API](https://docs.anthropic.com/en/api/administration-api):

```
GET https://api.anthropic.com/v1/organizations/cost_report
```

and sums the month-to-date total. Note that Anthropic exposes *spend*, not remaining credit balance. Skip this entirely if you only use Claude through a subscription plan — the limits section works without it.

### Security model

- The OAuth token is read from your Keychain and sent **only** to `api.anthropic.com`. Nothing else, nowhere else.
- The token is cached in memory and the Keychain is re-read only when the token expires or the server rejects it — not on every poll.
- Your Admin key (if set) is stored in your Keychain under `ClaudeBar-AdminAPIKey`, never written to disk in plain text.
- The app makes no network calls other than the two endpoints above.

Don't take the README's word for it — the entire app is four small Swift files under [`Sources/ClaudeBar/`](Sources/ClaudeBar/).

## FAQ

**The menu says "Token expired — refreshing automatically…"**
That's normal — wait a few seconds and it heals itself. If it lands on *"auto-refresh failed"*, the CLI is probably logged out: run `claude` in a terminal and log in.

**macOS asks for Keychain permission again after I rebuild.**
Expected. The app is ad-hoc signed, so every rebuild looks like a new app to macOS. Click **Always Allow** once per rebuild. (A paid Apple Developer ID would give the app a stable identity, but that's overkill for a personal tool.)

**Everything shows "Rate limited".**
The usage endpoint rate-limits hard. ClaudeBar already sends the required `claude-code/…` User-Agent and polls gently; if Anthropic tightens things further, bump `planInterval` in [`main.swift`](Sources/ClaudeBar/main.swift).

**Intel Macs?**
`make-app.sh` builds for the machine it runs on. For a universal binary, change the build line to `swift build -c release --arch arm64 --arch x86_64`.

**Can I share the built .app with someone?**
Yes, but since it isn't notarized, their Mac will warn *"from an unidentified developer"* — they'd need **System Settings → Privacy & Security → Open Anyway**. Having them build from source (the install steps above) avoids all of that.

## Project layout

```
Sources/ClaudeBar/
  main.swift         AppDelegate, status item, menu, timers, token auto-refresh
  Fetchers.swift     URLSession calls to the two endpoints
  Credentials.swift  Keychain reads + in-memory token cache
  Models.swift       Defensive Codable models for both APIs
make-app.sh          Builds ClaudeBar.app (LSUIElement, ad-hoc signed)
scripts/gen-icon.sh  Regenerates the app icon (drawn in code)
```

## Disclaimer

ClaudeBar is an unofficial personal tool, not affiliated with or endorsed by Anthropic. It relies on an undocumented endpoint that may change without notice. Use at your own risk.
