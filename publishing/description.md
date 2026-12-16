![Reprisal - Boss Raids: the crown and the name over Bjorn's raid in motion, the promise, and the seven tower bosses' Pals, each turning to its trainer, with the alpha skull](https://raw.githubusercontent.com/leloraxe/Reprisal/0a64662/assets/showcase/reprisal-banner.webp)

<p align="center"><big>Your base has been raided a hundred times by the same opponents. One day, their boss comes too.</big></p>

## How to install

![How to install Reprisal: five steps on the left, and on the right the Palworld folder down to Pal, Binaries, Win64, ue4ss, Mods, with the Reprisal folder dropped in](https://raw.githubusercontent.com/leloraxe/Reprisal/d3c555f/assets/showcase/install-reprisal.png)

You need **Palworld 1.1 on Steam** and a free mod loader, **UE4SS for Palworld 4.0.0**. It is not in this download.

1. **Close Palworld.**
2. **Open your Palworld folder.** In Steam, right-click Palworld, then **Manage**, then **Browse local files**.
3. **Get UE4SS, once for all your mods.** Mods already work in your game? Skip this step. If not, download **UE4SS-Palworld.zip** from [UE4SS for Palworld 4.0.0](https://github.com/Okaetsu/RE-UE4SS/releases/tag/palworld-4.0.0), open `Pal` › `Binaries` › `Win64`, and unzip it there. You now see `dwmapi.dll` and a `ue4ss` folder.
4. **Drop the `Reprisal` folder into `Pal` › `Binaries` › `Win64` › `ue4ss` › `Mods`.**
5. **Start Palworld.** Open your world's World Settings: the Reprisal rows are there.

**Only ONE UE4SS.** Two loaders crash the game. We test with the UE4SS from step 3. If you use the Steam Workshop UE4SS instead, put the `Reprisal` folder in `Mods` › `NativeMods` › `UE4SS` › `Mods`. We have not tested that one yet.

**Server or friends?** Only where the world lives: your game (alone or hosting) or the server. Joining friends need nothing.

**Updating?** Keep `world-settings.ini` and `reprisal-state.txt`.

**To remove it:** close Palworld and delete the `Reprisal` folder.

**Stuck?** Tell us on Nexus, CurseForge or GitHub: every report helps.

Works in single player, in co-op and on a dedicated server. Tested on Palworld 1.1 (server v1.1.0.106683) with UE4SS Palworld 4.0.0.

[Install details and settings](https://github.com/leloraxe/Reprisal#install-details) · [Known limits](https://github.com/leloraxe/Reprisal#known-limits)

## At a glance

- **Tower bosses raid your base:** Zoe, Lily, Axel, Marcus, Victor, Saya and Bjorn, each with their own clan.
- **No spoilers:** a boss comes only once your guild has beaten its tower.
- **Alphas in raids of Pals:** alphas from the map, and their drop twice.
- **Bigger raids:** half the raids bring more raiders in every wave, every boss raid too.
- **Scaled to your base:** the boss's level follows your players, your Pals and your base.
- **Rare, then it comes:** every raid raises the boss chance.
- **Loot into your inventory:** gold, manuals, spheres, souls and rarer finds.
- **Raiders fight back:** shoot them on their way in and they turn on you.
- **Seventeen settings:** in the game's World Settings, or config.lua on a server.

## Tower bosses come with their clan

Zoe, Lily, Axel, Marcus, Victor, Saya and Bjorn can each lead a raid of their own faction, in the raid's last wave, with the game's own boss bar and a "Tower Boss Raid" message. A boss comes only if an online member of your guild has beaten its tower, so a late boss never spoils a player who has not met it yet. By default the raiders of your base's region bring that region's boss; switch on Random and any boss your guild has beaten can come, anywhere, with the whole raid turned to its clan.

## Raids of Pals bring alphas

Alphas found on the map join a raid of Pals at their own 20% chance per raid. The bigger the raid, the more alphas: one or two at the default sizes, up to four in the biggest raids. Each draws its own wave, so two can share one and they do not all wait for the end. Each drops what it drops on the map, and Reprisal gives that drop a second time.

## Raids come bigger

Half the raids are enhanced: every wave brings more of the game's own raiders, +50% to +100% by default, up to +300% if you want a siege. A boss raid is always enhanced. The tower boss stays one of a kind: only its men, the alphas and the raiding Pals grow.

## The boss is scaled to you

Its level follows the players in the base, the strongest third of their Pals and the base level, from 20 up to 100 by default, above the game's own cap of 80. The men of its wave, and the alphas, come at your level. The level never drops during a raid, even when you go out to meet the raiders.

![The fight against Bjorn's wave at the base, the Pals and a Gatling gun against the Vikings.](https://raw.githubusercontent.com/leloraxe/Reprisal/d21d94447aca/assets/showcase/raid-bjorn-fight.webp)

## Rare at first, then it comes

Every raid on your guild's bases raises the boss chance by 10%, and a tower boss brings it back to 0%; alphas leave it as it is. The chance is kept across restarts.

## Loot straight into your inventory

For your guild's members in the base or near the boss: gold, Dog Coins, Training Manuals, spheres and Pal Souls, with a chance at work books, a Lotus, skill cards, a Training Crystal and a rare Rankup item. The stronger the boss, the better the loot. Each item shows on the left of your screen as it arrives.

## Also in the mod

Each one optional:

- Raiders you shoot on their way in stop and fight back, then march on once nobody is near them.
- Dead raiders' bodies fade out after a few seconds, with the game's own fade, so a big raid leaves no pile behind; loot bags stay.
- The negotiator asks three times as much to call off a raid that rolled a boss: a high price is your warning.

## Seventeen settings

In a world a player hosts, seventeen rows named **Reprisal: ...** sit under **Enable Raid Events** in the game's World Settings: the boss chance and its gain per raid, the highest boss level and a level bonus, only bosses already beaten, the boss raid message, the negotiator's price, Random boss, the alphas' chance and their region, the escort's level, the enhanced raid (its chance, its size, whether it grows with your base, and whether boss raids are always enhanced), raiders fighting back, and a loot bonus. A dedicated server reads `config.lua`.

![The game's World Settings list with Reprisal's rows over a blurred raid: boss chance after a boss raid 0%, chance gained per raid 10%, highest boss level 100, boss level bonus +0%, then more rows fading out.](https://raw.githubusercontent.com/leloraxe/Reprisal/ca1dc37/assets/showcase/reprisal-settings-list.png)

## Inspired by

[Tower Boss Base Raid](https://www.nexusmods.com/palworld/mods/3176) by tedious26 first brought the tower bosses into base raids. Reprisal takes the idea its own way: a Lua mod that runs where the world runs with no PalSchema and no data table written, a boss only once your guild has beaten its tower, a level read from your base and your Pals, the boss leading its own clan in the raid's last wave, loot into your inventory, alphas for raids of Pals, and bigger raids. Go give the original some love too.

## More from LeLorax

- [Growing Grounds · Bigger Bases with Every Upgrade](https://www.curseforge.com/palworld/lua-code-mods/growing-grounds): your base grows with every upgrade.
- [Palished · QoL Fixes (Missed Spheres Return and Ammo Slot)](https://www.curseforge.com/palworld/lua-code-mods/palished): small fixes Palworld should have shipped with.
- [Beryl · LOD Optimization for Performance](https://www.curseforge.com/palworld/lua-code-mods/beryl-lod-optimisation): lighter trees, cliffs and mountains in the distance.

## Share your experience

Tell us about your raids! Which boss came, how the fight went, what you got: leave a comment, share a clip, or report a bug here or on [GitHub](https://github.com/leloraxe/Reprisal/issues), with your reprisal.log if something went wrong, so we can look into it and patch it.

*Made with OpenAI Codex and Claude under LeLorax's direction. Unofficial Palworld mod. Free to use; reuploads, published modifications and reuse require permission.*
