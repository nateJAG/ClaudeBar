# ClaudeBar — Project Context

macOS menu bar app (Swift/AppKit, SPM executable, no Xcode project) showing
Claude usage. Built via chat on claude.ai; not yet compiled on a real Mac —
expect possible minor build fixes on first `swift build`.

## What it does
- Menu bar title: `5h 42% · 7d 18%`
- Dropdown: 5-hr session %, weekly % (all models + per-model), reset times,
  extra-usage spend, and month-to-date API spend.

## Data sources (important)
1. **Plan limits** — `GET https://api.anthropic.com/api/oauth/usage`
   (UNDOCUMENTED endpoint, same one Claude Code's `/usage` uses).
   - Headers: `Authorization: Bearer <token>`, `anthropic-beta: oauth-2025-04-20`,
     `User-Agent: claude-code/2.1.0` — the claude-code UA is REQUIRED or the
     endpoint returns persistent 429s.
   - Token comes from Claude Code's own credentials: macOS Keychain generic
     password, service `"Claude Code-credentials"` (JSON with
     `claudeAiOauth.accessToken`, `expiresAt` in epoch ms), fallback
     `~/.claude/.credentials.json`. App NEVER refreshes the token itself
     (would risk invalidating Claude Code's session) — on 401/expiry it tells
     the user to run `claude` once.
   - Response fields (`five_hour`, `seven_day`, `seven_day_opus`,
     `seven_day_sonnet`, `extra_usage`) can be null/absent per plan tier or
     during outages — decode defensively, never hard-fail on a missing window.
2. **API spend** — official Admin API
   `GET /v1/organizations/cost_report?starting_at=<month start UTC>&ending_at=now&bucket_width=1d&limit=31`
   with `x-api-key: sk-ant-admin-…`, `anthropic-version: 2023-06-01`.
   Sums `data[].results[].amount` (handle string OR number). Follows
   `has_more`/`next_page` pagination. Note: Anthropic exposes spend only,
   not remaining credit balance.

## Architecture
- `Sources/ClaudeBar/main.swift` — AppDelegate, NSStatusItem, menu, timers
  (plan every 120 s, cost every 30 min — keep gentle, the OAuth endpoint
  rate-limits hard), Admin-key dialog (NSAlert + NSSecureTextField).
  ONE persistent NSMenu rebuilt via NSMenuDelegate.menuNeedsUpdate — never
  reassign `statusItem.menu` after launch (replacing it while open orphans
  the visible menu and every item goes dead; this bug shipped once already).
- `Sources/ClaudeBar/Fetchers.swift` — URLSession calls, error enum. On 401
  it calls `Credentials.invalidateOAuthCache()`.
- `Sources/ClaudeBar/Credentials.swift` — Keychain reads with an in-memory
  OAuth-token cache (Keychain touched only on first read, cache expiry, or
  after a 401 — not every poll). Admin key stored in user's Keychain under
  service `ClaudeBar-AdminAPIKey`.
- `Sources/ClaudeBar/Models.swift` — defensive Codable models; custom ISO8601
  parsing because the API returns 6-digit fractional seconds.
- `make-app.sh` — builds release binary, wraps into ClaudeBar.app
  (LSUIElement=true, no dock icon, Resources/AppIcon.icns), ad-hoc codesigns.
- `scripts/gen-icon.sh` + `gen-icon.swift` — regenerate Resources/AppIcon.icns
  (terra-cotta gauge, drawn in code).

## Keychain-prompt behavior (user-facing)
- Ad-hoc signing means every rebuild is a "new" app to macOS → one fresh
  "Always Allow" prompt per rebuild for the "Claude Code-credentials" item.
  Expected; document, don't fight it (a real Developer ID would fix it).
- Claude Code's CLI token expires ~8 h after last CLI use; the desktop app
  authenticates separately and does NOT refresh the Keychain item. On
  tokenExpired the app auto-runs `claude -p ok --model haiku` itself
  (checks ~/.local/bin, /opt/homebrew/bin, /usr/local/bin, then `zsh -lc`;
  10-min cooldown, 120 s watchdog) and re-polls. Manual `claude` in a
  terminal is only the fallback if that fails (e.g. CLI logged out).

## Conventions / constraints
- Stay lightweight: AppKit only, no dependencies, no Electron/SwiftUI-heavy
  additions. Target ~10 MB RAM.
- All UI updates on main thread; fetch callbacks dispatch to main.
- Never write the Admin key to disk in plain text — Keychain only.

## Status (2026-07-01)
Built, installed to /Applications, verified working (plan limits populate;
Admin key optional). Future ideas discussed: color the title when a limit
passes ~80%, notification on threshold.
