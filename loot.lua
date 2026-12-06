-- Reprisal 0.2.0-dev: the loot table of a boss death. Plain Lua: a mistake here leaves the table unread and says so in
-- reprisal.log (the raid and its boss are not affected). Edit, then restart the server.
--
-- Quality follows the BOSS LEVEL, which boss it is only decides the flavour (skill cards, work books).
-- Bracket = the tens of the boss level, 20 to 100 (a level below 20 uses 20, a level above 100 uses 100).
-- Everything goes straight into the player's inventory. Each receiving player gets his OWN rolls, once per boss death.
-- Every item id is checked against the game's item table at start: an unknown id drops its line only (with a log line).
--
-- A bracket holds:
--   always = { { item, min, max }, ... }   every line is given, a count from min to max
--   soul   = { { item, min, max }, ... }   ONE of the options, at equal odds (the Pal Soul)
--   extra  = { { item, min, max, chance }, ... }   each line on its own chance (0..1)
--   book   = chance                         ONE roll per kill: a hit gives one of the boss's books at equal odds
--                                           (doubled by PK on 2026-12-06: 40% at 20 to 80% at 100)
--   card   = { n = 1..3, chance = c }       the boss's n-th skill card on a chance, 1 each
--   lotus  = chance                         ONE roll per kill: a hit gives one of the boss's Lotus (L) at equal odds, 1
--
-- Decided by PK: gold, the sphere numbers (the game's own Pal Expedition numbers), the Pal Soul options, the work book
-- chances, the Dog Coins ("they are good", 2026-11-28), each boss's Lotus (L), the one its hard tower gives in the game
-- (BP_PalBossBattleManager 1.0.5, read 2026-11-28), 5% at bracket 20 rising to 20% at 100 (PK: "Lotus only", "at 5% ... raise
-- ... towards higher level, the 20"; no hat, no schematic). The Training Manual (20-40 per boss, size L up to 40, XL from 50) and the Training
-- Crystal (LvUP_01: 1, at 10% at 50, 20% at 60, every time from 70, as a hard tower does), PK "alright yes", 2026-11-29.
-- Marked PROPOSAL: Claude's, not confirmed by PK (skill cards, Rankup_Arbitrary).
--
-- ALPHA (a raid of Pals led by an alpha, config.alphas): its own smaller table below, the same brackets and the same shape, only
-- always and soul. The alpha also drops what it drops on the map, through the game (its Ancient Civilization Parts and its
-- Precious item): that is not here. Against the tower table of the same bracket, a PROPOSAL of Claude (PK asked for "less than a
-- tower boss"): Money, Dog Coins and Training Manuals at half, the spheres one tier lower (a line at the lowest tier goes), the
-- Pal Soul options at about half (never below 1). No extra (Training Crystal, Rankup), no work book, no Lotus, no skill card.

local brackets = {
  [20] = {
    always = {
      { item = "Money", min = 500, max = 1800 },
      { item = "DogCoin", min = 30, max = 50 },
      { item = "ExpBoost_03", min = 20, max = 40 },
      { item = "PalSphere", min = 5, max = 10 },
      { item = "PalSphere_Mega", min = 3, max = 7 },
    },
    soul = {
      { item = "PalUpgradeStone", min = 3, max = 5 },
    },
    book = 0.40,
    lotus = 0.05,
  },
  [30] = {
    always = {
      { item = "Money", min = 1200, max = 3600 },
      { item = "DogCoin", min = 50, max = 90 },
      { item = "ExpBoost_03", min = 20, max = 40 },
      { item = "PalSphere_Mega", min = 4, max = 8 },
      { item = "PalSphere_Giga", min = 3, max = 6 },
    },
    soul = {
      { item = "PalUpgradeStone", min = 5, max = 7 },
      { item = "PalUpgradeStone2", min = 3, max = 5 },
    },
    book = 0.46,
    lotus = 0.07,
  },
  [40] = {
    always = {
      { item = "Money", min = 2400, max = 6000 },
      { item = "DogCoin", min = 80, max = 140 },
      { item = "ExpBoost_03", min = 20, max = 40 },
      { item = "PalSphere_Tera", min = 4, max = 8 },
    },
    soul = {
      { item = "PalUpgradeStone2", min = 5, max = 7 },
      { item = "PalUpgradeStone3", min = 3, max = 5 },
    },
    book = 0.50,
    lotus = 0.09,
    card = { n = 1, chance = 0.40 },                         -- PROPOSAL
  },
  [50] = {
    always = {
      { item = "Money", min = 4400, max = 10000 },
      { item = "DogCoin", min = 120, max = 200 },
      { item = "ExpBoost_04", min = 20, max = 40 },
      { item = "PalSphere_Tera", min = 5, max = 10 },
      { item = "PalSphere_Master", min = 4, max = 8 },
    },
    soul = {
      { item = "PalUpgradeStone2", min = 5, max = 7 },
      { item = "PalUpgradeStone3", min = 3, max = 5 },
    },
    extra = {
      { item = "LvUP_01", min = 1, max = 1, chance = 0.10 },
    },
    book = 0.56,
    lotus = 0.11,
    card = { n = 1, chance = 0.40 },                         -- PROPOSAL
  },
  [60] = {
    always = {
      { item = "Money", min = 7600, max = 16000 },
      { item = "DogCoin", min = 160, max = 280 },
      { item = "ExpBoost_04", min = 20, max = 40 },
      { item = "PalSphere_Master", min = 5, max = 10 },
      { item = "PalSphere_Legend", min = 4, max = 8 },
    },
    soul = {
      { item = "PalUpgradeStone3", min = 5, max = 7 },
    },
    extra = {
      { item = "LvUP_01", min = 1, max = 1, chance = 0.20 },
    },
    book = 0.60,
    lotus = 0.13,
    card = { n = 2, chance = 0.30 },                         -- PROPOSAL
  },
  [70] = {
    always = {
      { item = "Money", min = 12000, max = 24000 },
      { item = "DogCoin", min = 250, max = 400 },
      { item = "ExpBoost_04", min = 20, max = 40 },
      { item = "PalSphere_Legend", min = 5, max = 10 },
      { item = "PalSphere_Ultimate", min = 4, max = 8 },
    },
    soul = {
      { item = "PalUpgradeStone3", min = 5, max = 7 },
      { item = "PalUpgradeStone4", min = 3, max = 6 },
    },
    extra = {
      { item = "LvUP_01", min = 1, max = 1, chance = 1.00 },
      { item = "Rankup_Arbitrary", min = 1, max = 1, chance = 0.01 }, -- PROPOSAL
    },
    book = 0.66,
    lotus = 0.14,
    card = { n = 2, chance = 0.30 },                         -- PROPOSAL
  },
  [80] = {
    always = {
      { item = "Money", min = 18000, max = 36000 },
      { item = "DogCoin", min = 350, max = 550 },
      { item = "ExpBoost_04", min = 20, max = 40 },
      { item = "PalSphere_Ultimate", min = 5, max = 10 },
      { item = "PalSphere_Exotic", min = 4, max = 8 },
    },
    soul = {
      { item = "PalUpgradeStone4", min = 4, max = 8 },
    },
    extra = {
      { item = "LvUP_01", min = 1, max = 1, chance = 1.00 },
      { item = "Rankup_Arbitrary", min = 1, max = 1, chance = 0.02 }, -- PROPOSAL
    },
    book = 0.70,
    lotus = 0.16,
    card = { n = 3, chance = 0.20 },                         -- PROPOSAL
  },
  [90] = {
    always = {
      { item = "Money", min = 28000, max = 56000 },
      { item = "DogCoin", min = 450, max = 700 },
      { item = "ExpBoost_04", min = 20, max = 40 },
      { item = "PalSphere_Ancient_1", min = 10, max = 20 },
    },
    soul = {
      { item = "PalUpgradeStone4", min = 4, max = 8 },
    },
    extra = {
      { item = "LvUP_01", min = 1, max = 1, chance = 1.00 },
      { item = "Rankup_Arbitrary", min = 1, max = 1, chance = 0.03 }, -- PROPOSAL
    },
    book = 0.76,
    lotus = 0.18,
    card = { n = 3, chance = 0.20 },                         -- PROPOSAL
  },
  [100] = {
    always = {
      { item = "Money", min = 42000, max = 84000 },
      { item = "DogCoin", min = 600, max = 900 },
      { item = "ExpBoost_04", min = 20, max = 40 },
      { item = "PalSphere_Ancient_2", min = 5, max = 10 },
    },
    soul = {
      { item = "PalUpgradeStone4", min = 8, max = 12 },
    },
    extra = {
      { item = "LvUP_01", min = 1, max = 1, chance = 1.00 },
      { item = "Rankup_Arbitrary", min = 1, max = 1, chance = 0.03 }, -- PROPOSAL
    },
    book = 0.80,
    lotus = 0.20,
    card = { n = 3, chance = 0.20 },                         -- PROPOSAL
  },
}

-- The alpha table (see the head of this file): bracket -> always, soul.
local alphaBrackets = {
  [20] = {
    always = {
      { item = "Money", min = 250, max = 900 },
      { item = "DogCoin", min = 15, max = 25 },
      { item = "ExpBoost_03", min = 10, max = 20 },
      { item = "PalSphere", min = 3, max = 7 },
    },
    soul = {
      { item = "PalUpgradeStone", min = 2, max = 3 },
    },
  },
  [30] = {
    always = {
      { item = "Money", min = 600, max = 1800 },
      { item = "DogCoin", min = 25, max = 45 },
      { item = "ExpBoost_03", min = 10, max = 20 },
      { item = "PalSphere", min = 4, max = 8 },
      { item = "PalSphere_Mega", min = 3, max = 6 },
    },
    soul = {
      { item = "PalUpgradeStone", min = 3, max = 4 },
      { item = "PalUpgradeStone2", min = 2, max = 3 },
    },
  },
  [40] = {
    always = {
      { item = "Money", min = 1200, max = 3000 },
      { item = "DogCoin", min = 40, max = 70 },
      { item = "ExpBoost_03", min = 10, max = 20 },
      { item = "PalSphere_Giga", min = 4, max = 8 },
    },
    soul = {
      { item = "PalUpgradeStone2", min = 3, max = 4 },
      { item = "PalUpgradeStone3", min = 2, max = 3 },
    },
  },
  [50] = {
    always = {
      { item = "Money", min = 2200, max = 5000 },
      { item = "DogCoin", min = 60, max = 100 },
      { item = "ExpBoost_04", min = 10, max = 20 },
      { item = "PalSphere_Giga", min = 5, max = 10 },
      { item = "PalSphere_Tera", min = 4, max = 8 },
    },
    soul = {
      { item = "PalUpgradeStone2", min = 3, max = 4 },
      { item = "PalUpgradeStone3", min = 2, max = 3 },
    },
  },
  [60] = {
    always = {
      { item = "Money", min = 3800, max = 8000 },
      { item = "DogCoin", min = 80, max = 140 },
      { item = "ExpBoost_04", min = 10, max = 20 },
      { item = "PalSphere_Tera", min = 5, max = 10 },
      { item = "PalSphere_Master", min = 4, max = 8 },
    },
    soul = {
      { item = "PalUpgradeStone3", min = 3, max = 4 },
    },
  },
  [70] = {
    always = {
      { item = "Money", min = 6000, max = 12000 },
      { item = "DogCoin", min = 125, max = 200 },
      { item = "ExpBoost_04", min = 10, max = 20 },
      { item = "PalSphere_Master", min = 5, max = 10 },
      { item = "PalSphere_Legend", min = 4, max = 8 },
    },
    soul = {
      { item = "PalUpgradeStone3", min = 3, max = 4 },
      { item = "PalUpgradeStone4", min = 2, max = 3 },
    },
  },
  [80] = {
    always = {
      { item = "Money", min = 9000, max = 18000 },
      { item = "DogCoin", min = 175, max = 275 },
      { item = "ExpBoost_04", min = 10, max = 20 },
      { item = "PalSphere_Legend", min = 5, max = 10 },
      { item = "PalSphere_Ultimate", min = 4, max = 8 },
    },
    soul = {
      { item = "PalUpgradeStone4", min = 2, max = 4 },
    },
  },
  [90] = {
    always = {
      { item = "Money", min = 14000, max = 28000 },
      { item = "DogCoin", min = 225, max = 350 },
      { item = "ExpBoost_04", min = 10, max = 20 },
      { item = "PalSphere_Exotic", min = 10, max = 20 },
    },
    soul = {
      { item = "PalUpgradeStone4", min = 2, max = 4 },
    },
  },
  [100] = {
    always = {
      { item = "Money", min = 21000, max = 42000 },
      { item = "DogCoin", min = 300, max = 450 },
      { item = "ExpBoost_04", min = 10, max = 20 },
      { item = "PalSphere_Ancient_1", min = 5, max = 10 },
    },
    soul = {
      { item = "PalUpgradeStone4", min = 4, max = 6 },
    },
  },
}

-- Per boss: the three skill cards (ids SkillCard_<name>, card 1 to 3), the work books (ids WorkSuitability_AddTicket_<name>;
-- a boss with one book gives that one, on the same chance), and its Lotus (L), the one of its hard tower (Saya and Bjorn: the
-- game gives any of the five, so a hit picks one of the five).
return {
  brackets = brackets,
  alpha = alphaBrackets,
  bosses = {
    GYM_ElecPanda         = { cards = { "LineThunder", "ThreeThunder", "LightningStrike" }, books = { "Transport", "GenerateElectricity" },
                              lotus = { "Lotus_workspeed_02" } },
    GYM_LilyQueen         = { cards = { "GrassTornado", "RootAttack", "SolarBeam" },         books = { "Seeding", "ProductMedicine" },
                              lotus = { "Lotus_hp_02" } },
    GYM_ThunderDragonMan  = { cards = { "SpreadPulse", "Thunderbolt", "DragonBreath" },      books = { "GenerateElectricity", "Transport" },
                              lotus = { "Lotus_stamina_02" } },
    GYM_Horus             = { cards = { "FlareArrow", "Inferno", "FireBall" },               books = { "EmitFlame", "Transport" },
                              lotus = { "Lotus_weight_02" } },
    GYM_BlackGriffon      = { cards = { "ShadowBall", "GhostFlame", "DarkLaser" },           books = { "Collection" },
                              lotus = { "Lotus_attack_02" } },
    GYM_MoonQueen         = { cards = { "AirBlade", "PowerBall", "BlastCanon" },             books = { "Handcraft", "ProductMedicine" },
                              lotus = { "Lotus_hp_02", "Lotus_stamina_02", "Lotus_attack_02", "Lotus_workspeed_02", "Lotus_weight_02" } },
    GYM_SnowTigerBeastman = { cards = { "IcicleThrow", "FrostBreath", "BlizzardLance" },     books = { "Mining", "Deforest" },
                              lotus = { "Lotus_hp_02", "Lotus_stamina_02", "Lotus_attack_02", "Lotus_workspeed_02", "Lotus_weight_02" } },
  },
}
