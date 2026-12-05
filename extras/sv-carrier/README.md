# Optional SavedVariables Carrier (`extras/sv-carrier`)

> **Note:** Most standard World of Warcraft clients (Retail, Classic Era, MoP/Cata Classic) load and execute addon files normally on every session — **you do not need this folder** unless your custom/private client pins newly installed addons after their first session.

Some custom clients execute a newly installed addon's `.lua` files on its first session and then skip executing them on later sessions, while still executing the addon's `SavedVariables` file (`WoWState.lua`) as a Lua chunk before entering the world.

These scripts wrap `WoWState/WoWState.lua` in a `pcall(function() ... end)` block marked with `-- WOWSTATE_BOOTSTRAP_V1` and re-attach it after the client rewrites `SavedVariables/WoWState.lua`.

## Usage

1. Generate `bootstrap.lua` (for example into `~/.local/share/wow-state/bootstrap.lua`):

```sh
sh extras/sv-carrier/make_bootstrap.sh --out "$HOME/.local/share/wow-state/bootstrap.lua"
```

2. Attach the carrier to your `SavedVariables/WoWState.lua` whenever the client is not running:

```sh
WOW_STATE_SV="/path/to/WTF/Account/<ACCOUNT>/SavedVariables/WoWState.lua" \
WOW_STATE_BOOT="$HOME/.local/share/wow-state/bootstrap.lua" \
  sh extras/sv-carrier/sv_bootstrap.sh
```

Set `WOW_STATE_FORCE=1` to re-arm while the client is sitting at the character select screen (before entering the world).

Both `wow-state` (`reader.py`) and `wow-state-archive` (`archive.py`) automatically strip the `-- WOWSTATE_BOOTSTRAP_V1` block before parsing or hashing.
