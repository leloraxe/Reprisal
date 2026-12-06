# Reprisal - Tower Boss Raid - DRAFT, NOT RELEASED

A Palworld mod (UE4SS Lua, game 1.0.5) that runs where the world is hosted. It puts one of the game's tower bosses into the last wave
of a human faction raid, scales it to the base, and gives loot straight into the inventory of the players in the
base when it dies. It needs no PalSchema and writes no data table.

Status: running on the owner's own server only. What is proven there and what is not is in `STATUS.txt`; how a
raid runs and why each rule is what it is, in `../REPRISAL.md`. So far only Saya has come as a raid boss.

What it does
- Only human faction raids take a boss. Pal raids and the negotiator visit are never written to.
- The faction picks the boss: Hunter Zoe, Believer Lily, FireCult Axel, Police Marcus, Labman Victor, Ninja Saya,
  Viking Bjorn. All seven are on (`bosses` in `config.lua`). Sorajima and the two new 1.0 bosses have none.
- A raid is ELIGIBLE when its faction has a boss, the boss level reaches that boss's minimum (`minBossLevel`), and
  an online member of the clan that owns the base has beaten that tower boss (`requireBeaten`). Otherwise the
  raid stays a normal one.
- An eligible raid gets its boss on a chance that starts at 5% and rises by 5 points at EVERY raid of the clan's
  bases without a boss, Pal raids included; back to 5% when a boss comes. Only an eligible raid rolls. One counter
  per clan, kept in `reprisal-state.txt` across restarts. `reprisal.log` shows each count and each roll with the
  number drawn.
- In a world a player hosts, five values are set per world in the game's World Settings screen, as rows named
  "Reprisal: ..." at the end of the custom settings: boss chance at the first raid, chance gained per raid, highest
  boss level, only bosses you have beaten, boss raid message. They are kept in `world-settings.ini` beside
  `config.lua`. A world with none of its own, and a dedicated server (it has no such screen), follow `config.lua`.
  Seen working in the game on 2026-12-03 (the rows, a change, a save, the values shown again); the values reaching a
  raid of a hosted world, and a new world, are not tried yet.
- In the last wave, member 1 becomes the boss; the other members stay the game's own, raised to boss level - 15
  when they are lower (`raiseGoons`).
- Boss level = average of the players in the base and the base's 10 strongest Pals, plus the base level as a
  percentage, between `minLevel` and `maxLevel` (100 by default, above the game's own cap of 80).
- When the boss dies, each member of the raided clan standing in the base (`playerRadiusCm`) gets his own rolls
  of `loot.lua`: gold, spheres and Pal Souls by boss level (brackets 20 to 100), skill cards and work books by boss.
- Only players who are really connected count: an old character left by a game that dropped is ignored.
- A message (`announce`, on by default): "Tower Boss Raid: <boss name> leads the <faction> raid", sent
  through the game's `UPalUtility.SendSystemAnnounce` when the boss wave starts. The game's raid banner is drawn by
  each player's game and cannot be renamed from the server.

Install where the world is hosted: copy this folder to `Mods/Reprisal/` of the dedicated server, or of the game of the
player who hosts the world (keep `enabled.txt`), and restart. Settings are in `config.lua`, and per world in the World
Settings screen. The log is `reprisal.log` in the mod folder. Keep `world-settings.ini` and `reprisal-state.txt`
when updating.

Developer file interface: off unless `dev = true` in `config.lua`. Then `Scripts/cmd.txt` takes one line
`<id> <verb> [base]` and `Scripts/reply.txt` answers `<id> OK|ERR <text>`. Verbs: `status`, `bases`, `roster <base>`,
`level <base>`, `beaten <base>`, `raid <base>`, `announce <text>`.

Tests: `tests/run.sh` (both `lua5.4` and `lua`), `python3 -I tests/mutations.py` (deliberate breaks, each must be caught).
