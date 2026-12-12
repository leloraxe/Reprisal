![Reprisal - Boss Raids: the crown and the name over Bjorn's raid in motion, the promise, and the seven tower bosses' Pals with the alpha skull](https://raw.githubusercontent.com/leloraxe/Reprisal/13c70fe/assets/showcase/reprisal-banner.webp)

Your base has been raided a hundred times by the same opponents. Now, one day, their boss comes too. Reprisal lets a raid on your base bring a tower boss with its own clan's men, or an alpha in a raid of Pals, at a level that matches your base, and puts the loot straight into your inventory when it falls.

![Bjorn & Bastigor, Jarl of Feybreak, lead the fourth and last wave of a Viking raid on a Sakurajima base: the game's own boss bar and WAVE 4/4.](https://raw.githubusercontent.com/leloraxe/Reprisal/d21d94447aca/assets/showcase/raid-bjorn-arrives.webp)

**Tower bosses come with their clan.** Zoe, Lily, Axel, Marcus, Victor, Saya and Bjorn can each lead a raid of their own faction, in the raid's last wave, with the game's own boss bar and a "Tower Boss Raid" message. A boss comes only if an online member of your guild has beaten its tower, so a late boss never spoils a player who has not met it yet. By default the raiders of your base's region bring that region's boss; switch on Random and any boss your guild has beaten can come, anywhere, with the whole raid turned to its clan.

**Raids of Pals bring alphas** found on the map, in wave 4: one by default, up to four if you like, at their own 15% chance per raid. Each drops what it drops on the map, and Reprisal gives that drop a second time.

**The boss is scaled to you.** Its level follows the players in the base, the strongest third of their Pals and the base level, from 20 up to 100 by default, above the game's own cap of 80. The men of its wave, and the alphas, come at your level. The level never drops during a raid, even when you go out to meet the raiders.

![The fight against Bjorn's wave at the base, the Pals and a Gatling gun against the Vikings.](https://raw.githubusercontent.com/leloraxe/Reprisal/d21d94447aca/assets/showcase/raid-bjorn-fight.webp)

**A boss is rare at first, then it comes.** Every raid on your guild's bases raises the boss chance by 10%, and a boss brings it back to 0%. The chance is kept across restarts.

**Loot straight into your inventory** for your guild's members in the base or near the boss: gold, Dog Coins, Training Manuals, spheres and Pal Souls, with a chance at work books, a Lotus, skill cards, a Training Crystal and a rare Rankup item. The stronger the boss, the better the loot. Each item shows on the left of your screen as it arrives.

**Also in the mod**, each one optional:
- Raiders you shoot on their way in stop and fight back, then march on once nobody is near them.
- Dead raiders' bodies fade after a few seconds; loot bags stay.
- The negotiator asks three times as much to call off a boss raid, and when he does, a boss is coming.

![The first eight World Settings rows with their defaults: boss chance after a boss raid 0%, chance gained per raid 10%, highest boss level 100, boss level bonus +0%, only bosses you have beaten On, boss raid message On, boss raid cancel price 300%, random boss Off.](https://raw.githubusercontent.com/leloraxe/Reprisal/aae5982/assets/showcase/reprisal-settings.png)

![The other seven rows: alpha chance per raid of Pals 15%, alphas per raid 1, up to that many alphas On, alphas from any region On, escort at your level On, raiders fight back On, loot bonus +0%.](https://raw.githubusercontent.com/leloraxe/Reprisal/aae5982/assets/showcase/reprisal-settings-raids.png)

In a world a player hosts, fifteen rows named "Reprisal: ..." sit under "Enable Raid Events" in the game's World Settings: the boss chance and its gain per raid, the highest boss level and a level bonus, only bosses already beaten, the boss raid message, the negotiator's price, Random boss, the alphas' chance, how many come and from where, the escort's level, raiders fighting back, and a loot bonus. A dedicated server reads `config.lua`.

**Inspired by** [Tower Boss Base Raid](https://www.nexusmods.com/palworld/mods/3176) by tedious26, which first brought the tower bosses into base raids. Reprisal takes the idea its own way: a Lua mod that runs where the world runs with no PalSchema and no data table written, a boss only once your guild has beaten its tower, a level read from your base and your Pals, the boss leading its own clan in the raid's last wave, loot into your inventory, and alphas for raids of Pals. Go give the original some love too.

## Getting started

Works in single player, in co-op and on a dedicated server: install it where the world runs, in your own game for single player or a world you host, or on the dedicated server, with a compatible Palworld UE4SS loader (tested with the Palworld build 2281fa31). Players who join need nothing. Copy the `Reprisal` folder into the loader's `Mods` folder and restart. When updating, keep `world-settings.ini` and `reprisal-state.txt`. Made for Palworld 1.0.5.

[Installation and settings](https://github.com/leloraxe/Reprisal#install) · [Known limits](https://github.com/leloraxe/Reprisal#known-limits)

## Share your experience

Tell us about your raids! Which boss came, how the fight went, what you got: leave a comment, share a clip, or report a bug on the Bugs tab or on [GitHub](https://github.com/leloraxe/Reprisal/issues), with your `reprisal.log` if something went wrong, so we can look into it and patch it.

Made with OpenAI Codex and Claude under LeLorax's direction. Unofficial Palworld mod. Free to use; reuploads, published modifications and reuse require permission.
