# Reprisal - Tower Boss Raid

**In development, not released yet.** A Palworld mod (UE4SS Lua, game 1.0.5) that runs where the world is hosted: a
dedicated server, or the game of the player who hosts the world. It needs no PalSchema and writes no data table.

Raids on your bases can now bring a boss:

- **Human raids bring a tower boss**: Zoe, Lily, Axel, Marcus, Victor, Saya or Bjorn, with their own clan's men.
- **Raids of Pals bring an alpha**, one of the alphas found on the map. It drops what it drops on the map (Ancient
  Civilization Parts and a Precious item), and Reprisal gives the same drop again.
- **The boss is scaled to you.** Its level follows the players in the base, their strongest Pals and the base level,
  kept between `minLevel` and `maxLevel` (100 by default, above the game's own cap of 80), and its wave is raised to match.
  It never drops during a raid, even when you go out to meet the raiders.
- **Only bosses your guild has beaten.** A tower boss comes only if an online guild member has beaten its tower; an
  alpha only if one has defeated it on the map, and only once your boss level reaches its map level.
- **Loot straight into your inventory** when the boss dies, for your guild's members in the base or near the boss: gold,
  Dog Coins, Training Manuals, spheres, Pal Souls, and a chance at work books, a Lotus, a Training Crystal and skill cards.
  An alpha gives a second copy of its own map drop instead.

## How a boss comes

- Every raid on a guild's bases raises that guild's boss chance by 7% (`chanceStep`). The first raid after a boss is at
  0% (`chanceStart`). The chance is kept across restarts.
- **Regional** by default (`bossChoice = "faction"`): the game picks the raiders from your base's region, and they bring
  that region's boss. **Random** (`bossChoice = "random"`): any boss your guild has beaten can come, anywhere, and the
  whole raid becomes that boss's clan, the raid's title on your screen included (when both raids have the same number of
  waves).
- A tower boss comes in the last wave of the raid. An alpha comes in wave 3 or 4, never 5. The waves are always the game's
  own: Reprisal never adds or cuts one.
- Tower bosses announce themselves with a system message (`announce`). Alphas come as a surprise.

## Also in the mod

- Raiders fight back when you hit them on their way in: the whole wave stops and fights (`fightBack`, on by default). In
  the game as it ships, they ignore your shots until they reach their spot. A raider that fought back marches on to your
  base again once no player has been within 80 m of it for 10 seconds.
- Dead raiders' bodies disappear a few seconds after death (`bodySeconds`, 5 by default; 0 keeps them). Loot bags stay.
- The negotiator's price to call off a boss raid is raised (`bossCancelPercent`, 300% by default, up to 1000%). The game sends him before his raid, so the boss roll of that raid is made when he stands: a hit raises his price, and the raid then uses that roll. Still being tested.
- A negotiator option (`negotiator`: `"on"` by default, or `"off"` to send him away as soon as he stands). The old `"pals off"` is read as `"on"`. Still being tested.
- In a world a player hosts, six values can be set per world in the game's World Settings screen, as rows named
  "Reprisal: ..." under "Enable Raid Events". A dedicated server reads `config.lua`.

## Install

Copy this folder to `Mods/Reprisal/` of the dedicated server, or of the game of the player who hosts the world (keep
`enabled.txt`), and restart. Settings are in `config.lua`; the log is `reprisal.log` in the mod folder. Keep
`world-settings.ini` and `reprisal-state.txt` when updating.

## Feedback

Comments, stories of your raids and bug reports are very welcome: open an issue at
https://github.com/leloraxe/Reprisal/issues. Please include your `reprisal.log` when something goes wrong, so it can be
looked into and patched.

## For developers

- Tests: `tests/run.sh` (runs under `lua5.4` and `lua`), and `python3 -I tests/mutations.py` (deliberate breaks, each
  must be caught by its named test).
- Developer file interface: off unless `dev = true` in `config.lua`. Then `Scripts/cmd.txt` takes one line
  `<id> <verb> [base]` and `Scripts/reply.txt` answers `<id> OK|ERR <text>`. Verbs: `status`, `bases`, `roster <base>`,
  `level <base>`, `beaten <base>`, `raid <base> [clan]`, `announce <text>`. With a clan (`Ninja`, `Police`...), the next raid
  at that base becomes that clan's raid with its tower boss, whatever the game drew (no roll, no gate).

Made by leloraxe, with Codex and Claude. See `LICENSE.txt`.
