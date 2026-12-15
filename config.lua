-- Reprisal 0.4.1-beta: settings. Edit, then restart the server.
-- This file is plain Lua: a mistake here (a missing comma) leaves the mod idle and says so in reprisal.log.
-- THE WORLD SETTINGS PAGE: in a world a player hosts, seventeen of these values can be set per world in the game's World Settings
-- screen, as rows named "Reprisal: ...": chanceStart, chanceStep, maxLevel, levelBonus (the row "Boss level bonus"), requireBeaten, announce, bossCancelPercent, bossChoice (the row "Random boss"), alphaChance (the row "Alpha chance per raid of Pals"), alphasAnyRegion, raiseGoons (the row "Escort at your level"), enhancedChance (the row "Enhanced raid chance"), raidSizeMax (the row "Enhanced raid size, up to"), raidGrowth (the row "Enhanced raid grows with your base"), enhancedBoss (the row "Enhanced boss raids"), fightBack and lootBonus. They are kept in
-- world-settings.ini beside this file and win over the lines below for that world; a world with none of its own follows this
-- file. A dedicated server has no such screen: it reads this file, unless world-settings.ini holds a section for its world.
-- Keep world-settings.ini and reprisal-state.txt when updating the mod.
return {
  -- Developer file interface (Scripts/cmd.txt in, Scripts/reply.txt out). false: no command file is ever
  -- opened and no timer polls for one.
  dev = false,

  -- THE RISING CHANCE (PK: "it start at 5% chance of occurence, then jump to 10, 15, 20, 25.. and if it pops into a raid, it goes
  -- back to 5"; 2026-12-03: "each raid increase it by 5%, if its too much we will do 4%"; 2026-12-05: "after beating a boss,
  -- the next raid is at 0%, not 7%" and "i'd increase the jump to 7% per raid"; 2026-12-07: "upgrade it to 10%"). EVERY raid of a clan's bases counts,
  -- a raid of Pals too: each one raises the clan's chance by chanceStep (never above 1), once. Only an ELIGIBLE raid can roll:
  -- the faction has a switched-on boss (bossChoice "random": any switched-on boss will do), the boss level reaches that boss's
  -- minimum (minBossLevel below) and the beaten-boss gate says yes. It is rolled once, at the chance the clan had before this raid; when a boss is placed the chance goes back to
  -- chanceStart. There is ONE counter per CLAN (the guild that owns the raided base), not per base. A negotiator's visit is not
  -- a raid. The counters are kept in reprisal-state.txt in the mod folder, so a server restart does not reset them. When the
  -- clan cannot be read, one shared counter ("unknown clan") is used and the log says so.
  chanceStart = 0.0,
  chanceStep = 0.10,

  -- THE GATE (PK's rule): a raid takes its boss only when an online member of the raided clan has beaten that tower boss.
  -- "Clan" = the guild that owns the raided base. "Online member" = a connected player of that guild, wherever he stands.
  -- When no online member has beaten the raiders' boss, the raid stays a NORMAL one (bossChoice "faction": never another faction's
  -- boss; "random": the gate is asked for each boss, and only the bosses it passes can be drawn).
  -- The answer is worked out once per raid, from a queued task, never inside a hook frame: at the raid's OnInitialized (about ten
  -- seconds before its first wave, for every switched-on boss) or, when that hook did not fire, at its first wave. A raid with no
  -- answer by its last wave gets no boss (a one-wave raid is only answered in time through the early hook).
  -- true: the gate is on. false: it is switched off and every other eligible raid goes to the chance roll.
  requireBeaten = true,
  -- What to do when the gate cannot be read at all (a step of the record or clan lookup fails): "no boss" or "boss".
  gateUnreadable = "no boss",
  -- Proved on the real server (2026-11-28): the clan path and the flag path read. The game keys a beaten tower in a player's
  -- TowerBossDefeatFlag as BOSS_BATTLE_NAME_<name>: for a player who had beaten five towers the keys were BOSS_BATTLE_NAME_GrassBoss,
  -- BOSS_BATTLE_NAME_ForestBoss, BOSS_BATTLE_NAME_ElectricBoss, BOSS_BATTLE_NAME_DesertBoss and BOSS_BATTLE_NAME_SnowBoss. A key is
  -- accepted with or without the BOSS_BATTLE_NAME_ prefix, in any case. The boss id itself is always accepted too.
  -- KNOWN: Zoe, Lily, Axel, Marcus, Victor (the five lines below that name them). Saya (SakurajimaBoss, Moonflower Tower) and Bjorn
  -- (VikingBoss, Feybreak Tower): READ in the 1.0.5 game text (DT_UI_Common_Text rows BOSS_BATTLE_NAME_<key>) and tied to their boss
  -- ids by the game's boss table (BP_PalBossBattleManager), but never seen in a player's flag yet: nobody on the server has beaten
  -- those towers. The game's expedition table also names DefeatDarkIslandBoss, DefeatSkyIslandBoss and DefeatWorldTreeBoss. A key in a
  -- player's flags that the mod does not know (DarkIslandBoss is one on purpose) makes the answer "unreadable" for a boss it does not
  -- name, never a silent "no". The developer verb `beaten <base>` lists the tower names found in the flags of the online clan members.
  towerKeys = {
    GYM_ElecPanda         = { "BOSS_BATTLE_NAME_GrassBoss" },       -- Zoe: known
    GYM_LilyQueen         = { "BOSS_BATTLE_NAME_ForestBoss" },      -- Lily: known
    GYM_ThunderDragonMan  = { "BOSS_BATTLE_NAME_ElectricBoss" },    -- Axel: known
    GYM_Horus             = { "BOSS_BATTLE_NAME_DesertBoss" },      -- Marcus: known
    GYM_BlackGriffon      = { "BOSS_BATTLE_NAME_SnowBoss" },        -- Victor: known
    GYM_MoonQueen         = { "BOSS_BATTLE_NAME_SakurajimaBoss" },  -- Saya: game text, not seen in a flag yet
    GYM_SnowTigerBeastman = { "BOSS_BATTLE_NAME_VikingBoss" },      -- Bjorn: game text, not seen in a flag yet
  },

  -- Boss level: average of the players in the base and of the strongest share (palShare, below) of the Pals of those players,
  -- plus the base level as a percentage (level 22 = +22%), rounded, then clamped to these two numbers. It is read at the raid's
  -- start and again at each wave; a later reading never lowers it (players who leave the base to fight keep their weight).
  -- minLevel 20 is Claude's PROPOSAL, not confirmed by PK.
  minLevel = 20,
  -- The ceiling (PK: bosses may go "up to 100"). A number above 0 is honoured as it is, ABOVE the game's own level cap too (the
  -- cap reads 80 on a server). 0 = the game's own cap, read at run time from PalGameSetting.CharacterMaxLevel.
  -- Seen: a boss up to level 57 as a raider (Saya, real server, 2026-11-28); a boss of level 58 to 100 is a first test.
  maxLevel = 100,
  -- THE BOSS LEVEL BONUS (PK, 2026-12-07: the difficulty slider raises the boss level, "abstract +0% to +100%"). The level above,
  -- before the clamp, gets this much more: 0 to 100 (percent), 0 = as computed, 20 = a level-50 boss comes at 60. The goons of
  -- the boss wave and the loot bracket follow the boss level, so they follow it too; the minimum per boss (minBossLevel below)
  -- is checked on the raised level.
  levelBonus = 0,
  -- THE PALS THE BOSS LEVEL COUNTS (PK, 2026-12-05: "the 10 wasnt doing any better ... most players lag at 30+ pals on base ... take 1/3
  -- of all the palbox of the player rather than a fixed 10"). For each player in the base, his Palbox and his party are read (not the
  -- Dimensional Pal Storage, and not the base's worker Pals), pooled across those players, and the strongest palShare percent are
  -- averaged in with the players' own levels: floor(count * palShare / 100), at least 1 Pal. A whole number from 1 to 100; 33 is
  -- "a third". At most 960 slots are read per player. When no Pal of any player can be read, the 10 strongest worker Pals of the
  -- base are used instead (the old rule) and the log says so.
  palShare = 33,
  -- Used only when maxLevel is 0 and the game's cap cannot be read.
  fallbackMaxLevel = 65,

  -- A MINIMUM LEVEL PER BOSS (hard gate, PK: "thats their minimum appearence, if the level reach 59, too bad, no Bjorn & Bastigor").
  -- A boss comes only when the boss level, AFTER the clamp above, is at or above its minimum; otherwise the raid stays normal (it
  -- still raises the clan's chance, like every raid). The numbers are the tower levels READ in the 1.0.5 game (BP_PalBossBattleManager, BossInfoMap,
  -- normal difficulty; proof .local/core-20261128/results/tower-data-1.0.5/). A boss with no line here has no minimum.
  minBossLevel = {
    GYM_ElecPanda         = 20,   -- Zoe (her tower is 10; minLevel and the lowest loot bracket are 20, so 20 changes nothing)
    GYM_LilyQueen         = 20,   -- Lily
    GYM_ThunderDragonMan  = 30,   -- Axel
    GYM_Horus             = 40,   -- Marcus
    GYM_BlackGriffon      = 50,   -- Victor
    GYM_MoonQueen         = 55,   -- Saya
    GYM_SnowTigerBeastman = 60,   -- Bjorn
  },

  -- A "player in the base" stands within this distance of the base centre (centimetres, horizontal). A player who gets the
  -- loot stands within it of the base centre OR of the place the boss died (raiders fight where they are hit, fightBack).
  -- A base grows with its level: keep it above your largest base radius.
  playerRadiusCm = 7000,

  -- THE ESCORT: the other members of a boss's or an alpha's wave (goons) are raised to your level, the plain average of the players
  -- and their strongest Pals (no base percentage, no bonus; PK, 2026-12-07: "they do not have a gap like this"). A goon is never
  -- lowered. raiseGoons = false: the goons keep the game's level (the row "Reprisal: Escort at your level").
  raiseGoons = true,

  -- A raid's wave count starts again when its incident shows no wave for this long (seconds).
  raidIdleResetSeconds = 1800,

  -- reprisal.log becomes reprisal.log.1 (and a new file starts) when it would grow past this many KB (16..102400).
  logMaxKB = 512,

  -- WHICH BOSS LEADS A RAID. "faction" (the default; PK, 2026-12-05: "the default is regional, thats perfect, the game
  -- litterally did it for us"): the game picks the raiders from the base's region, and they bring their own boss.
  -- "random" (PK, 2026-12-05: any tower boss can lead a raid, anywhere on the map): EVERY raid of a human faction can roll, the Sorajima and the Police included. The eligible bosses are
  -- all the switched-on bosses of the table below whose minimum level (minBossLevel) the raid reaches and whose tower an online
  -- clan member has beaten (requireBeaten); none eligible = the raid is counted, no roll. When the roll hits, one eligible boss is
  -- drawn at random, and from that wave on the WHOLE raid becomes that boss's clan ("you can't have goons from another boss
  -- clan"): at each wave every member takes the kind of raider the boss's faction sends in the same wave of the same grade (levels
  -- stay as the game set them, the number of members too), the boss takes slot 1 in the last wave, and the announcement names the
  -- boss's faction. "faction": a raid can bring only its own faction's boss (Ninja: Saya) and its goons stay its own;
  -- a raid of a faction with no boss in the table below is only counted.
  -- A world a player hosts can switch it in World Settings ("Reprisal: Random boss", On = "random"); this line is the value of a world
  -- that has no settings of its own, and the default the row shows.
  bossChoice = "faction",

  -- Faction -> boss character id (a row of the monster character table; a missing one is dropped at load).
  -- ALL SEVEN ARE ON (PK, 2026-11-28: let the mod operate naturally): with bossChoice "faction" the raid's faction picks the
  -- boss; with "random" every boss here can come to any raid. The beaten-boss rule, the minimum level and the chance decide. Only GYM_MoonQueen has been SEEN as a raid member so far (levels
  -- 30, 39 and 57 on the real server); the first raid of each of the six others is a first.
  -- Sorajima and the two new 1.0 bosses (GYM_BlueSkyDragon, GYM_WorldTreeDragon) are left unmapped on purpose.
  bosses = {
    Ninja    = "GYM_MoonQueen",          -- Saya
    Hunter   = "GYM_ElecPanda",          -- Zoe
    Believer = "GYM_LilyQueen",          -- Lily
    FireCult = "GYM_ThunderDragonMan",   -- Axel
    Police   = "GYM_Horus",              -- Marcus
    Labman   = "GYM_BlackGriffon",       -- Victor
    Viking   = "GYM_SnowTigerBeastman",  -- Bjorn
  },

  -- ALPHA RAIDS (PK, 2026-12-05: "we need the pals raids to also be a alpha pal raid boss"). A raid of PALS can bring an alpha Pal,
  -- "the one found on the map"; a raid of a human faction keeps its tower boss, never mixed (the game's own pick of a Pal raid or a
  -- human raid decides which). The alphas are listed in alphas.lua (generated: tools/gen_alphas.py), each with its map level and
  -- its spawner. The chance is the alphas' own and fixed (alphaChance below); every raid still counts on the clan's rising boss
  -- chance (chanceStart, chanceStep), which only a tower boss puts back to chanceStart. An alpha is eligible when its map level is at or below the
  -- raid's boss level (the same level rule as the towers) and, with requireBeaten on, an online member of the raided clan has
  -- beaten it (the key of the player's NormalBossDefeatFlag is the alpha's spawner name; a spawner that holds two alphas unlocks
  -- both); when that flag cannot be read, gateUnreadable decides, as for a tower. No alpha eligible: the raid is counted, no roll.
  -- On a hit, alphas are drawn at random among the eligible (any region by default, alphasAnyRegion below) and placed in the
  -- first members of the waves they drew (SEVERAL ALPHAS below: each alpha draws its wave up to wave 4, or up to the last wave
  -- when the group has fewer than 4; "3 to 4 waves, not 5": a 5-wave group still sends its wave 5); the goons of those waves are
  -- raised as for a tower boss and the Pals of the raid stay their own. The alpha drops what it drops on the map (through the game), and
  -- Reprisal gives a second copy of that drop (read from the game's DT_PalDropItem), not the tower boss loot. An alpha raid is a SURPRISE (PK, 2026-12-05): it is never
  -- announced, whatever announce says.
  -- bossChoice only concerns human raids (and, with alphasAnyRegion false, lets every region's alphas come). true (default): on.
  -- false: a raid of Pals is only counted, as before.
  alphas = true,
  -- SEVERAL ALPHAS (PK, 2026-12-07; 2026-12-13: the count follows the raid's size, by chance). A raid of Pals that gets alphas is a
  -- boss raid, so it is an enhanced raid (always, unless enhancedBoss is false: see below). With m the size multiplier it rolled (1.5 to 4) and g the growth with
  -- your base (1 unless raidGrowth is on), x = m * g: the whole part of x is sure and one more alpha comes with the chance of the
  -- rest, 1 to 4 in all. m 1.5 brings 1 alpha and a 50% chance of a 2nd; m 1.7, 1 and a 70% chance; m 2.0 exactly 2; m 4.0, 4.
  -- Each alpha draws its own wave, anywhere from the first wave to the last alpha wave (wave 4, or the last of a short group):
  -- two alphas can share a wave and none is forced to the end. An alpha comes at your level (as the escort), never below its map
  -- level. One roll per raid; each alpha drops its own loot. The old keys alphaCount and alphaUpTo are gone: one note, ignored.
  -- THE ALPHAS' OWN CHANCE (PK, 2026-12-07: "the alpha basically become your fixed chance, per crazy pals raids", "15%"). Each raid of
  -- Pals rolls once at this chance (0 to 1; 0 = no alphas at all), whatever the clan's rising boss chance is; the raid still raises that one, and a
  -- placed alpha does not put it back to chanceStart. A raid of Pals uses the negotiator's early roll only when it said boss: its
  -- alphas then come whatever this chance says; a miss leaves the raid its own alpha roll.
  alphaChance = 0.20,
  -- ALPHAS OF ANY REGION (PK, 2026-12-07: "id like if its random region. It can be the two same boss, if the odds bring it to be").
  -- true (the default): a raid of Pals can bring any alpha of the map the guild has beaten, each alpha drawn on its own (the same
  -- one can come twice). false: only alphas of the raided base's region (the region of the game's raid-of-Pals group, set by the
  -- base's biome), unless bossChoice is "random".
  alphasAnyRegion = true,
  -- Alphas that never come, by CharacterID. The swimmers are left out until one is seen walking on land: Whalaska
  -- (BOSS_IceNarwhal), Whalaska Ignis (BOSS_IceNarwhal_Fire), Neptilius (BOSS_PoseidonOrca), Jormuntide (BOSS_Umihebi).
  -- An empty list { } excludes none; a line you take out is an alpha that can come.
  alphaExclude = { "BOSS_IceNarwhal", "BOSS_IceNarwhal_Fire", "BOSS_PoseidonOrca", "BOSS_Umihebi" },

  -- THE ENHANCED RAID (PK, 2026-12-13): a raid with more raiders in every wave, on each raid. enhancedChance: its own fixed
  -- chance, 0 to 1, rolled once per raid at its first wave (0 = never by chance); the raid's boss rolls do not move it. A boss
  -- raid, tower boss or alphas, is always enhanced (enhancedBoss true, below), with no chance roll, from the wave where the boss roll is known (waves already
  -- sent stay as they were). raidSizeMax: how far it may grow, +50 to +300 (percent), whole numbers (the World Settings row moves in
  -- steps of 10); 0, here only, means no raid is enhanced, in every world whatever its row says. An enhanced raid rolls ONCE how much it grows, uniform from +50% up to this, and keeps it for all its waves:
  -- the multiplier m is 1 + that/100 (1.5 to 2 by default). raidGrowth: false (the default); true also grows the wave with the
  -- raid's level, which the game draws from your base: x(1 + (L - 20) / 30), between x1 and x3, L being the average level of the
  -- game's members of that wave (level 20 or less: x1, 35: x1.5, 50: x2, 80 or more: x3). A wave holds round(the game's count x m
  -- x that factor) raiders, never fewer than the game's, never more than 40. Each added raider copies one of the game's own
  -- members of the wave (same Pal, level and partner, in turn from the first). The boss, the alphas and the escort's raise come
  -- after, on the grown wave. A negotiator's visit is never touched. In a hosted world these are the rows "Reprisal: Enhanced raid
  -- chance", "Reprisal: Enhanced raid size, up to", "Reprisal: Enhanced raid grows with your base" and "Reprisal: Enhanced boss raids".
  enhancedChance = 0.50,
  raidSizeMax = 100,
  raidGrowth = false,
  -- enhancedBoss (PK, 2026-12-13): true (the default), a boss raid is always enhanced, as written above. false: a boss raid is not
  -- forced: it rolls enhancedChance once like any other raid (one roll per raid, kept in the log as "enhanced raid: roll ...").
  -- The alphas follow the size, so a raid of Pals that is not enhanced counts as x1 and brings 1 alpha (raidGrowth only counts for an enhanced raid).
  -- The tower boss itself is never multiplied, enhanced or not.
  enhancedBoss = true,

  -- RAIDERS FIGHT BACK (PK, 2026-12-05: "they are just dummies, they rush and keep rushing despite being shot"). In the game as it
  -- ships, a raider marching to its goal spot ignores being hit: it only fights once it arrives. true (the default): the first hit
  -- on a marching raider of a RAID (a negotiator's visit is not one) stops the whole wave: every raider of that incident still
  -- marching stops and starts to fight, once each, the way the game does it on arrival (the game's own arrival call is not made).
  -- A raider woken this way marches to the base again once no player has stood within 80 m of it for 10 s (PK, 2026-12-06).
  -- The mod only reacts to a hit, from a queued task; it changes nothing else. false: the game's own behaviour, no hook is set.
  fightBack = true,

  -- Loot of a boss death: the table is in loot.lua beside this file (brackets of the boss level, every line checked at start,
  -- an unknown item id drops its line only). Each receiving player gets his own rolls, once per boss death. Straight into
  -- the inventory, never on the floor.
  -- "clan in base": connected members of the raided base's clan standing within playerRadiusCm of the base or of the place
  -- the boss died (when the clan cannot be read, anyone there gets it, and the log says so).
  -- "anyone in base": every connected player within playerRadiusCm of the base or of the boss, clan or not.
  lootTo = "clan in base",

  -- THE ANNOUNCEMENT of a TOWER boss raid (an alpha raid never has one) (PK: the raid should be named "Boss Raid" / "Tower Boss Raid"). The game draws its own raid banner on each
  -- player's game; the mod writes no text into it (a random-mode raid may take its new clan's title, see bossChoice). What it can do is send one system message to the players when the boss
  -- wave starts: "Tower Boss Raid: <boss name> leads the <faction> raid", through the game's own UPalUtility.SendSystemAnnounce
  -- (a Blueprint-callable function with a text argument; by its name and a third-party mod's description it shows to every connected
  -- player, not only to the raided clan). The call
  -- runs from a queued timer, never inside a hook frame, and only when the boss was really written into the wave.
  -- true (the default; PK, 2026-12-03: "Yes, default On"): the message is sent. false: no call is made at all. The developer
  -- verb `announce <text>` tries the call with dev = true whatever this says. In a hosted world this is the row "Reprisal: Boss
  -- raid message" of the World Settings screen.
  announce = true,

  -- RAID BODIES (PK, 2026-12-05: "in raids, their dead body should fade out and unload on death"). Seconds a dead raider's
  -- body stays before the game removes it, for every raid of human factions and of Pals, boss included: 0 to 600; 0 = the
  -- game's own behaviour (bodies stay). The drop on the ground is a separate object and stays. The removal is the engine's
  -- (the actor's life span), sent to every player. Over its last second the body fades out with the game's own fade
  -- (FadeOut, the one the game plays on a character), sent to every player too (PK, 2026-12-13: "Oui il fade out!").
  bodySeconds = 5,

  -- THE LOOT BONUS (PK, 2026-12-07). Every amount of the loot Reprisal gives at a boss's or an alpha's death grows by this percent,
  -- rounded, never below what was rolled: 0 to 200, 0 = the table of loot.lua as it is. The chance of each line stays the same.
  lootBonus = 0,

  -- THE NEGOTIATOR (PK, 2026-12-05). Before a raid the game sends a negotiator who sells its cancellation. "on" (the default; PK:
  -- "by default, on for the nego"): the game's own negotiator, and Reprisal rolls the boss chance of the raid that follows when he
  -- stands (see the price below). "off": no negotiator at all, he is sent away as soon as he stands, through the game's own end of
  -- his visit (Finish on his incident), and his body is removed, from a queued task. The game sends him before his raid and the
  -- raid's kind (humans or Pals) is not known while he stands, so there is no setting for Pals only: "pals off", the old value, is
  -- read as "on" with a note. Whether the raid still comes after he leaves is seen on a server, not proved. Config line only (no page row).
  negotiator = "on",

  -- THE CANCEL PRICE OF A BOSS RAID (PK: "300% of the price, up to 1000%"). With negotiator = "on", when the negotiator stands and his
  -- price is set, Reprisal rolls the clan's boss chance for the raid that follows (the same chance and counter as the raid's own roll):
  -- a hit raises his price (PalNegotiatorComponent.InvaderCancelCost) to this percent of the game's price, written once: floor(price *
  -- percent / 100); the raid then uses that roll instead of a new draw. 100 = the game's price, 1000 = ten times. A whole number from
  -- 100 to 1000. In a hosted world this is the row "Reprisal: Boss raid cancel price" of the World Settings screen (steps of 10). A
  -- hit does not promise a boss: the raid must still have an eligible boss of its kind (a raid of Pals needs alphas switched on).
  bossCancelPercent = 300,

  -- The boss's display name in the announcement, by boss id (1 to 40 letters, digits, spaces, dots, dashes, apostrophes). A boss
  -- with no line here is named by its character id.
  bossNames = {
    GYM_ElecPanda         = "Zoe",
    GYM_LilyQueen         = "Lily",
    GYM_ThunderDragonMan  = "Axel",
    GYM_Horus             = "Marcus",
    GYM_BlackGriffon      = "Victor",
    GYM_MoonQueen         = "Saya",
    GYM_SnowTigerBeastman = "Bjorn",
  },
}
