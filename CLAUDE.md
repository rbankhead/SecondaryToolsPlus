# SecondaryToolsPlus

UI addon for WoW Forever (interface 16001). Installed and developed in place at
`/Applications/World of Warcraft/_forever_/Interface/AddOns/SecondaryToolsPlus/`.
One feature per file; `Core.lua` hands each its namespace of `SecondaryToolsPlusDB` via `Addon.InitX(ns)`.

## Client

- Blizzard's UI source for this client is the `forever` branch of Gethe/wow-ui-source. Verify every API, event,
  template and global there (API docs: `Blizzard_APIDocumentationGenerated`) before using it. Forever differs from
  both Classic and retail.
- Settings pages are hand-built canvas pages (`Options.lua`). `Settings.RegisterProxySetting` +
  `Settings.CreateCheckbox` is broken on this client: the checkbox never wrote its saved value.

## Secret values and taint

- Code this addon calls or writes runs tainted. Tainted code can't test, compare or do math on secret values:
  check `issecretvalue` / `canaccessvalue` before any `if`, `==`, `or`. StatusBar values, `SetAlphaFromBoolean`
  and `SetText` accept secrets directly.
- Restrictions grow with context: combat, then battlegrounds (the whole match) and instances. Code that works in
  the open world can still break in a battleground.
- `pcall` is unreliable here: it caught the raid-frame and damage-meter errors, but tooltip `SetWorldCursor`
  errors surfaced through it. Prefer not running Blizzard code that tests secrets at all.
- A `/reload` can happen mid-combat. Login setup that moves or resizes protected or Edit Mode frames waits for
  `PLAYER_REGEN_ENABLED`.
- Configuring Damage Meter windows from addon code taints them for the session; Blizzard rebuilds them clean on the
  next load, hence the one-time reload prompt.
- Don't write into Blizzard tables (e.g. `StaticPopupDialogs`); make an own frame instead.

## Raid-style frames (RaidFrames.lua)

- Built on Blizzard's CompactUnitFrame templates, so Blizzard's update code runs on them tainted. Never call
  `CompactUnitFrame_UpdateHealthColor` on them (`safeColor` replaces it); wrap every other Blizzard step in `pcall`.
- The event wrapper lives in `f.OnEvent`: `CompactUnitFrame_SetUnit` re-applies that field, replacing a plain
  `SetScript`.
- Blizzard mixins copy functions onto each frame at creation; hook the frame's own method, not the shared mixin.
- Settings shared across characters (positions, base size) live in the account-wide saved variables, since each
  character has its own Edit Mode layout.

## Debugging

- BugSack errors: `WTF/Account/<account>/SavedVariables/!BugGrabber.lua`, written only on `/reload` or logout.
- `/console taintLog 1` writes `Logs/taint.log` (in `_forever_`) and resets on reload.
- Nothing can be run outside the game: the user tests in game. `luac -p` is the only local check.

## Style

- Comments: one line, saying why. No history of past bugs, no naming other addons. (Older files break this; trim
  when touching them.)
- Commits: one per task, one-sentence message.
