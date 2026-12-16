# Reprisal - Boss Raids

**Beta, 0.4.1-beta.** A Palworld mod (UE4SS Lua) for single player, co-op and dedicated servers. It
runs where the world runs: your own game in single player or in a world you host, or the dedicated server. Players who
join need nothing. It needs no PalSchema and writes
no data table. Tested with Palworld 1.1 (server v1.1.0.106683) and UE4SS Palworld 4.0.0 (Okaetsu/RE-UE4SS); before
it with Palworld 1.0.5 and the Palworld UE4SS build 2281fa31.

## How to install

![How to install Reprisal: five steps on the left, and on the right the Palworld folder down to Pal, Binaries, Win64, ue4ss, Mods, with the Reprisal folder dropped in](assets/showcase/install-reprisal.png)

You need **Palworld 1.1 on Steam** and a free mod loader, **UE4SS for Palworld 4.0.0**. It is not in this download.

1. **Close Palworld.**
2. **Open your Palworld folder.** In Steam, right-click Palworld, then **Manage**, then **Browse local files**.
3. **Get UE4SS, once for all your mods.** Mods already work in your game? Skip this step. If not, download **UE4SS-Palworld.zip** from [UE4SS for Palworld 4.0.0](https://github.com/Okaetsu/RE-UE4SS/releases/tag/palworld-4.0.0), open `Pal` › `Binaries` › `Win64`, and unzip it there. You now see `dwmapi.dll` and a `ue4ss` folder.
4. **Drop the `Reprisal` folder into `Pal` › `Binaries` › `Win64` › `ue4ss` › `Mods`.**
5. **Start Palworld.** Open your world's World Settings: the Reprisal rows are there.

**Only ONE UE4SS.** Two loaders crash the game. We test with the UE4SS from step 3. If you use the Steam Workshop UE4SS instead, put the `Reprisal` folder in `Mods` › `NativeMods` › `UE4SS` › `Mods`. We have not tested that one yet.

**Server or friends?** Only where the world lives: your game (alone or hosting) or the server. Joining friends need nothing.

**To remove it:** close Palworld and delete the `Reprisal` folder.

**Stuck?** Tell us on Nexus, CurseForge or GitHub ([Feedback](#feedback)): every report helps.

A dedicated server, updating, and the files the mod needs: [Install details](#install-details).

Raids on your bases can now bring a boss:

- **Human raids bring a tower boss**: Zoe, Lily, Axel, Marcus, Victor, Saya or Bjorn, with their own clan's men.
- **Raids of Pals bring an alpha** found on the map, of any region by default (`alphasAnyRegion`; false keeps them to your
  base's region; the sea alphas are left out, `alphaExclude`). It drops what it drops on the map (Ancient Civilization Parts and a Precious
  item), and Reprisal gives the same drop again. How many alphas a raid brings follows its size, by chance: a raid
  grown by +70% brings 1 alpha and a 70% chance of a 2nd, one grown by +100% brings exactly 2, up to 4. Each alpha comes in a wave of its own
  draw (from the first wave to the last alpha wave), so two can share a wave and none is forced to the end. A raid of Pals rolls once at the alphas' own fixed chance
  (`alphaChance`, 20% by default), not the rising boss chance, and each alpha drops its own loot.
- **Enhanced raids bring more raiders.** Half the raids (`enhancedChance`, 50% by default) are enhanced: every wave
  brings more of the game's own raiders, by a size rolled once per raid between +50% and `raidSizeMax` (+100% by default,
  up to +300%; at most 40 raiders in a wave). A boss raid is always enhanced (`enhancedBoss`). `raidGrowth` (off by
  default) also grows the waves with the raid's level. The tower boss is never multiplied: only its men, the alphas and
  the raiding Pals.
- **The boss is scaled to you.** Its level follows the players in the base, the strongest third of their Pals and the
  base level, plus the boss level bonus (`levelBonus`, +0% to +100%, +0% by default), kept between `minLevel` (20) and
  `maxLevel` (100 by default, above the game's own cap of 80). The other
  raiders of its wave, and alphas, come at your level: the plain average of the players and their Pals, never lowered. The level never drops during a
  raid, even when you go out to meet the raiders.
- **Only bosses your guild has beaten.** A tower boss comes only if an online guild member has beaten its tower; an
  alpha only if one has defeated it on the map, and only once your boss level reaches its map level.
- **Loot straight into your inventory** when the boss dies, for your guild's members in the base or near the boss: gold,
  Dog Coins, Training Manuals, spheres and Pal Souls, with a chance at work books, a Lotus and a rare Rankup item;
  skill cards from boss level 40, and a Training Crystal that becomes certain from level 70. An alpha gives a second copy
  of its own map drop instead. Each item shows on the left of your screen as it arrives, like an item you pick up; the
  game's own raid reward still comes on its screen at the end of the raid.

## How a boss comes

- A raid needs a player in the base: the game sends none to an empty base.
- Every raid on a guild's bases raises that guild's boss chance by 10% (`chanceStep`). The first raid after a tower boss is at
  0% (`chanceStart`). The chance is kept across restarts.
- **Regional** by default (`bossChoice = "faction"`): the game picks the raiders from your base's region, and they bring
  that region's boss. **Random** (`bossChoice = "random"`): any boss your guild has beaten can come, anywhere, and the
  whole raid becomes that boss's clan. The mod also tries to switch the raid's title (only when the boss is drawn at the
  first wave and both raids have the same number of waves); that switch is not yet confirmed in game. A hosted world
  can switch between the two in World Settings ("Reprisal: Random boss").
- A tower boss comes in the last wave of the raid. Each alpha draws its own wave, from the first
  wave up to wave 4 (or the last wave of a shorter raid), so it can come early; a 5-wave raid still sends its wave 5. The waves are always the game's own: Reprisal never adds or cuts one.
- Tower bosses announce themselves with a system message (`announce`). Alphas come as a surprise.

## Also in the mod

- Raiders fight back when you hit them on their way in: the whole wave stops and fights (`fightBack`, on by default). In
  the game as it ships, they ignore your shots until they reach their spot. A raider that fought back marches on to your
  base again once no player has been within 80 m of it for 10 seconds.
- Dead raiders' bodies fade out and go a few seconds after death (`bodySeconds`, 5 by default; 0 keeps them). Loot bags stay.
- The negotiator's price to call off a boss raid is raised (`bossCancelPercent`, 300% by default, up to 1000%). The game
  sends him before his raid, so the boss roll of that raid is made when he stands: a hit raises his price, and the raid
  then uses that roll. A human raid brings its tower boss; a raid of Pals brings its alphas, whatever their own chance. A
  raised price does not promise a boss: the raid must still have an eligible one. Still being tested.
- `enhancedBoss = false` (the row "Reprisal: Enhanced boss raids") makes a boss raid roll the enhanced chance like any
  raid; a raid of Pals that is not enhanced brings 1 alpha.
- A negotiator option (`negotiator`: `"on"` by default, or `"off"` to send him away as soon as he stands). The old
  `"pals off"` is read as `"on"`. Still being tested.
- In a world a player hosts, seventeen values can be set per world in the game's World Settings screen, as rows named
  "Reprisal: ..." under "Enable Raid Events": the boss chance and its gain per raid, the highest boss level, a boss level
  bonus, beaten bosses only, the boss raid message, the cancel price, random boss, the alphas' own chance, alphas from any region, whether the escort is raised to your level (`raiseGoons`), the enhanced raid (its chance, its size and whether it grows with your base, and `enhancedBoss`: whether a boss raid is always enhanced), raiders fight
  back, and a loot bonus (`lootBonus`, +0% to +200% on every amount). The row "Reprisal: Random boss" chooses between Regional (Off, the
  default of `config.lua`'s `bossChoice`) and Random (On) for that world. A dedicated server reads `config.lua` (or its own section of
  `world-settings.ini`, if one was copied there).

## Install details

1. Save and close the game or server, and back up your world.
2. Install a compatible Palworld UE4SS loader once, on the dedicated server or in the host's game (tested: UE4SS
   Palworld 4.0.0). Only one loader: the Steam Workshop UE4SS and a manual UE4SS install running together crash the
   game. A Linux dedicated server runs the Windows server under Wine or Proton for UE4SS.
3. Copy the `Reprisal` folder into the loader's `Mods` folder, as `Mods/Reprisal/` (for a manual install,
   `Pal/Binaries/Win64/ue4ss/Mods/Reprisal`; use your existing loader's location, never a second loader). The mod needs
   `enabled.txt`, `config.lua`, `loot.lua`, `alphas.lua`, `Scripts/` and `src/`; `assets/reprisal-mark.png` is the
   optional mark before the World Settings rows.
4. Restart. Settings are in `config.lua`; the log is `reprisal.log` in the mod folder.

When updating, keep `world-settings.ini` and `reprisal-state.txt` (the guilds' boss chances), and copy your own edits
into the new `config.lua`. Since 0.4.0, the old keys for the number of alphas are gone and ignored: to keep alphas off on a
server, set `alphas = false` or `alphaChance = 0`.

## Known limits

- Zoe, Saya, Marcus, Axel, Victor and Bjorn have been seen as raiders; Lily not yet. Bjorn's tower key is read from
  the game's text but has never been seen in a player's progress: if it is wrong, Bjorn never comes in a normal raid.
- Reprisal's loot shows as lines on the left of the screen, not on the game's raid reward screen at the end of the raid.
- The boss announcement is a system message; who sees it (everyone or the guild) is not confirmed yet.

## Inspired by

[Tower Boss Base Raid](https://www.nexusmods.com/palworld/mods/3176) by tedious26 first brought the tower bosses into base raids.
Reprisal takes the idea its own way: a Lua mod that runs where the world runs with no PalSchema and no data table written, a boss only once
your guild has beaten its tower, a level read from your base and your Pals, the boss leading its own clan in the raid's
last wave, loot into your inventory, and alphas for raids of Pals.

## Feedback

Comments, stories of your raids and bug reports are very welcome: leave a comment or a bug report on
[Nexus Mods](https://www.nexusmods.com/palworld/mods/6183) or
[CurseForge](https://www.curseforge.com/palworld/lua-code-mods/reprisal-boss-raids), or open an issue at
https://github.com/leloraxe/Reprisal/issues. Please include your
`reprisal.log` when something goes wrong, so it can be looked into and patched.

## For developers

- Tests: `tests/run.sh` (runs every `tests/test_*.lua` under `lua5.4` and `lua`), and `python3 -I tests/mutations.py
  <work folder>` (deliberate breaks, each must be caught by its named test).
- Developer file interface: off unless `dev = true` in `config.lua`. Then `Scripts/cmd.txt` takes one line
  `<id> <verb> [base]` and `Scripts/reply.txt` answers `<id> OK|ERR <text>`. Verbs: `status`, `bases`, `roster <base>`,
  `level <base>`, `beaten <base>`, `raid <base> [clan]`, `announce <text>`, `cards <item> <count> [delay]` (one loot line on
  every player's screen, nothing given). With a clan (`Ninja`, `Police`...), the next raid
  at that base becomes that clan's raid with its tower boss, whatever the game drew (no roll, no gate).

Made with OpenAI Codex and Claude under LeLorax's direction. Unofficial Palworld mod. Free to use; reuploads, published
modifications and reuse require permission. See `LICENSE.txt`.
