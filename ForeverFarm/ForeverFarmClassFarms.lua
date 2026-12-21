-- ForeverFarmClassFarms.lua - v0.4.0 class-aware dungeon/solo farms.
-- the tester's rogue friend should get rogue farms, not hunter farms:
-- every entry is tagged with suitable classes + requirements, and the
-- panel personalizes ranking by the scanned character's class.
--
-- Estimates are MODELED, anchored to WoW Forever reports checked
-- 2026-12-20 (creator-timed runs and class guides; ranges in notes).
-- They assume lvl 60, 5 instance entries/hour cap (since Nov 20),
-- pace runs at 11-12 min so the cap does not idle you, vendor +
-- AH-after-5%-cut loot. Gear/spec move actuals a lot; fresh 60s
-- should expect the low end. Forever nerfs farms often (ZF graveyard
-- zombie loot was killed Nov 12 - that is why there is NO mage ZF
-- graveyard entry; ZF here means boss clears). AoE in Forever is
-- weaker than Classic (Blizzard slow/Cone of Cold trimmed, AoE
-- coefficient falloff past ~4 targets, Volley 30s CD, Consecration
-- bonus only first 4) - AoE entries are modeled below Classic rates.
--
-- classes: list of classFile tokens, or {"all"}.
-- reqs: {kind="prof"|"item"|"faction"|"spec"|"kit", name=, label=}
--   prof/item/faction are checked against the character scan;
--   spec/kit are shown as reminders (addon cannot read talents).
-- gphNoProf: value if the named profession is NOT known.
-- classGph: per-class value where it differs materially.

ForeverFarmClassFarms = {
  farms = {
    ----------------------------------------------------------------
    -- ROGUE
    ----------------------------------------------------------------
    { name = "BRD pickpocket + coffers", zone = "Blackrock Depths",
      level = 60, gph = 62, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "ROGUE" },
      reqs = {
        { kind = "kit", label = "Stealth + Pick Pocket (Subtlety: Master of Deception)" },
        { kind = "kit", label = "Lockpicking 250+ for coffers/doors (optional, keyless route exists)" },
        { kind = "prof", name = "Enchanting", label = "Enchanting (optional: DE boss blues, top end)" },
      },
      gphNoProf = 55,
      note = "Modeled 50-77g/hr fresh-60 pickpocket+coffers; geared boss variants timed 88-112g/hr not modeled. 11-12m resets, 5/hr cap. Raw coin + Heavy Junkboxes + Runecloth; vendor in Grim Guzzler.",
      coords = {}, drops = { { name = "Pickpocket coin / junkboxes / coffers", chance = 100, price = 124000, sales = 0 } } },
    { name = "LBRS pickpocket + gem chests", zone = "Lower Blackrock Spire",
      level = 60, gph = 55, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "ROGUE" },
      reqs = {
        { kind = "kit", label = "Stealth + Pick Pocket (Subtlety stealth talents)" },
        { kind = "kit", label = "Lockpicking for gem chests" },
      },
      note = "Modeled from 44-67g/hr Forever reports. Higher junkbox density than BRD; Ravenholdt buyers + Major potions. 5/hr cap pace.",
      coords = {}, drops = { { name = "Junkboxes / gem chest loot", chance = 100, price = 110000, sales = 0 } } },
    { name = "DM East stealth chests + books", zone = "Dire Maul East",
      level = 60, gph = 55, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "ROGUE" },
      reqs = {
        { kind = "kit", label = "Stealth (chest/book route, minimal combat)" },
        { kind = "kit", label = "Reset partner/alt helps (reported ~70g/hr with one)" },
      },
      note = "Modeled 55g/hr solo-paced; ~70g/hr reported over 6h with a reset alt. 4 chests + 3 book spawns; book luck swings it.",
      coords = {}, drops = { { name = "Chest loot / class books", chance = 100, price = 110000, sales = 0 } } },
    { name = "Zul'Farrak bosses (Rogue)", zone = "Zul'Farrak",
      level = 60, gph = 68, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "ROGUE" },
      reqs = {
        { kind = "kit", label = "Near pre-raid gear; Mallet of Zul'Farrak for Gahz'rilla" },
        { kind = "prof", name = "Enchanting", label = "Enchanting (DE boss blues; value assumes it)" },
      },
      gphNoProf = 52,
      note = "Modeled below the ~89g/hr timed report (Enchanting + pyramid). Bosses + Gahz'rilla, NOT the nerfed graveyard zombies.",
      coords = {}, drops = { { name = "Boss blues / shards / vendor", chance = 100, price = 136000, sales = 0 } } },

    ----------------------------------------------------------------
    -- MAGE (AoE nerfed vs Classic; ZF graveyard loot is dead)
    ----------------------------------------------------------------
    { name = "DM East lashers + herbs (Mage)", zone = "Dire Maul East",
      level = 60, gph = 62, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "MAGE" },
      reqs = {
        { kind = "spec", label = "Frost AoE spec; ~5.2k+ mana" },
        { kind = "prof", name = "Herbalism", label = "Herbalism 300 (Dreamfoil/Gromsblood = top half)" },
      },
      gphNoProf = 42,
      note = "Modeled 54-78g/hr with Herbalism, ~42 without. Lasher packs + herbs, 10-12m pace. Forever AoE is weaker (slow/Cone trimmed) - smaller pulls than Classic.",
      coords = {}, drops = { { name = "Lasher loot + herbs", chance = 100, price = 124000, sales = 0 } } },
    { name = "Maraudon AoE pull (Mage)", zone = "Maraudon",
      level = 60, gph = 55, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "MAGE" },
      reqs = {
        { kind = "spec", label = "Frost AoE spec; ~5.8k+ mana, epic mount helps" },
        { kind = "item", name = "Scepter of Celebras", label = "Scepter of Celebras (inner portal)" },
      },
      note = "Modeled 47-71g/hr (purple+orange 1-pull, vendor greens + Elemental Earth + Ghost Mushroom). 12-14m runs.",
      coords = {}, drops = { { name = "Vendor greens / Elemental Earth", chance = 100, price = 110000, sales = 0 } } },
    { name = "Sunken Temple ledge AoE (Mage)", zone = "Sunken Temple",
      level = 60, gph = 50, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "MAGE" },
      reqs = {
        { kind = "spec", label = "Frost AoE spec (ledge pull)" },
        { kind = "prof", name = "Skinning", label = "Skinning (optional: dragonkin, reported 60-80g/hr with it)" },
      },
      gphNoProf = 46,
      note = "Modeled 40-50g/hr raw, higher with Skinning. One creator report Nov 16; verify post-nerf pace with a timed session.",
      coords = {}, drops = { { name = "Dragonkin loot / vendor", chance = 100, price = 100000, sales = 0 } } },

    ----------------------------------------------------------------
    -- PALADIN (Protection AoE; Consecration bonus caps at 4 targets)
    ----------------------------------------------------------------
    { name = "Stockades AoE (Prot Paladin)", zone = "The Stockades",
      level = 60, gph = 50, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "PALADIN" },
      reqs = {
        { kind = "faction", name = "Alliance", label = "Alliance only (Stormwind)" },
        { kind = "spec", label = "Protection + block/reflect set" },
      },
      note = "Modeled 50g/hr real-hour: runs timed 60-70g/hr but 5/hr cap idles part of the hour (one guide puts real hour 40-45). Rotate with a second dungeon.",
      coords = {}, drops = { { name = "Greens / BoEs / vendor", chance = 100, price = 100000, sales = 0 } } },
    { name = "Zul'Farrak bosses (Paladin)", zone = "Zul'Farrak",
      level = 60, gph = 58, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "PALADIN" },
      reqs = {
        { kind = "spec", label = "Protection/Retribution, geared; Mallet for Gahz'rilla" },
      },
      note = "Modeled from 55-65g/hr reports (best hour 82.8). Boss clears, not graveyard zombies (loot nerfed).",
      coords = {}, drops = { { name = "Boss loot / vendor", chance = 100, price = 116000, sales = 0 } } },
    { name = "Stratholme undead packs (Prot Paladin)", zone = "Stratholme",
      level = 60, gph = 36, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "PALADIN" },
      reqs = {
        { kind = "spec", label = "Protection, block-value set; Exorcism/Holy Wrath vs undead" },
        { kind = "item", name = "Key to the City", label = "Key to the City (undead side access)" },
      },
      note = "Conservative model: guides quote 45-70g/hr, loot-table models ~16-36. No timed Forever hour found - verify with a session before relying.",
      coords = {}, drops = { { name = "Runecloth / Dark Runes / vendor", chance = 100, price = 72000, sales = 0 } } },
    { name = "Scholomance undead packs (Prot Paladin)", zone = "Scholomance",
      level = 60, gph = 28, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "PALADIN" },
      reqs = {
        { kind = "spec", label = "Protection, block set (UNTESTED model)" },
        { kind = "item", name = "Skeleton Key", label = "Skeleton Key (Scholomance door)" },
      },
      note = "Untested model, labeled as such: no Forever timed report found. Included as a rotation option, not a headline farm.",
      coords = {}, drops = { { name = "Runecloth / vendor (modeled)", chance = 100, price = 56000, sales = 0 } } },

    ----------------------------------------------------------------
    -- DRUID
    ----------------------------------------------------------------
    { name = "BRD feral bosses (Druid)", zone = "Blackrock Depths",
      level = 60, gph = 62, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "DRUID" },
      reqs = {
        { kind = "spec", label = "Feral (stealth skips + bear self-heal)" },
      },
      note = "Modeled below reports: 7 bosses ~86g/hr by math (21m run), 4-boss 60-80. Gear-dependent; fresh feral expect low end.",
      coords = {}, drops = { { name = "Boss blues / shards / vendor", chance = 100, price = 124000, sales = 0 } } },
    { name = "Maraudon stealth bosses (Druid)", zone = "Maraudon",
      level = 60, gph = 50, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "DRUID" },
      reqs = {
        { kind = "spec", label = "Feral / Heart of the Wild (Prowl skips)" },
        { kind = "item", name = "Scepter of Celebras", label = "Scepter of Celebras" },
      },
      note = "Modeled 42-59g/hr: Tinkerer + Princess + Rotgrip, vendor blues + Elemental Earth + Ghost Mushroom. 12m pace.",
      coords = {}, drops = { { name = "Boss blues / vendor", chance = 100, price = 100000, sales = 0 } } },
    { name = "DM East lashers + herbs (Druid)", zone = "Dire Maul East",
      level = 60, gph = 44, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "DRUID" },
      reqs = {
        { kind = "spec", label = "Balance/Resto (Hurricane + Barkskin)" },
        { kind = "prof", name = "Herbalism", label = "Herbalism 300 (top end)" },
      },
      gphNoProf = 30,
      note = "Modeled 36-51g/hr with Herbalism. Pure stealth herb sweeps lock out early - add lasher packs to fill 10-12m.",
      coords = {}, drops = { { name = "Lasher loot + herbs", chance = 100, price = 88000, sales = 0 } } },

    ----------------------------------------------------------------
    -- WARLOCK
    ----------------------------------------------------------------
    { name = "DM East jump run (Warlock)", zone = "Dire Maul East",
      level = 60, gph = 56, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "WARLOCK" },
      reqs = {
        { kind = "kit", label = "Pet + DoT kiting (SM/Ruin or DS/Ruin); Soulstone up" },
        { kind = "prof", name = "Mining", label = "Mining/Herbalism (optional: Rich Thorium + herbs, top end)" },
      },
      gphNoProf = 48,
      note = "Modeled from 54-59g/hr timed (herbs incl.) and 46-77 guide range. Hydrospawn/Zevrim/Alzzin; books swing it.",
      coords = {}, drops = { { name = "Boss loot / books / thorium", chance = 100, price = 112000, sales = 0 } } },
    { name = "Maraudon Princess (Warlock)", zone = "Maraudon",
      level = 60, gph = 47, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "WARLOCK" },
      reqs = {
        { kind = "item", name = "Scepter of Celebras", label = "Scepter of Celebras" },
        { kind = "kit", label = "Voidwalker/Felhunter sacrifice; boot speed" },
      },
      note = "Modeled 44-61g/hr guides, 40-50 counted runs. Vendor-safe floor, fresh-60 friendly.",
      coords = {}, drops = { { name = "Boss blues / vendor", chance = 100, price = 94000, sales = 0 } } },
    { name = "Zul'Farrak bosses (Warlock)", zone = "Zul'Farrak",
      level = 60, gph = 42, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "WARLOCK" },
      reqs = {
        { kind = "kit", label = "Pet tank + DoTs (modeled, no timed Forever report)" },
      },
      note = "Modeled option for rotation; warlock dungeon ceiling is DM East/Maraudon, this is the honest third.",
      coords = {}, drops = { { name = "Boss loot / vendor (modeled)", chance = 100, price = 84000, sales = 0 } } },

    ----------------------------------------------------------------
    -- PRIEST
    ----------------------------------------------------------------
    { name = "DM East shadow bosses + books (Priest)", zone = "Dire Maul East",
      level = 60, gph = 68, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "PRIEST" },
      reqs = {
        { kind = "spec", label = "Shadow; pre-raid gear, anti-venom + mana food" },
        { kind = "prof", name = "Herbalism", label = "Herbalism/Enchanting (optional, top end)" },
      },
      gphNoProf = 60,
      note = "Modeled below 60-90g/hr reports (tracker ~90, books/Ace luck). Hydrospawn/Zevrim/Lethtendris + book spots, 15-20m runs.",
      coords = {}, drops = { { name = "Boss loot / books / chests", chance = 100, price = 136000, sales = 0 } } },
    { name = "Maraudon shadow bosses (Priest)", zone = "Maraudon",
      level = 60, gph = 45, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "PRIEST" },
      reqs = {
        { kind = "item", name = "Scepter of Celebras", label = "Scepter of Celebras" },
        { kind = "spec", label = "Shadow (kite Princess wide)" },
      },
      note = "Modeled ~45g/hr (50 with Mining). Steadiest priest dungeon floor.",
      coords = {}, drops = { { name = "Boss blues / vendor", chance = 100, price = 90000, sales = 0 } } },
    { name = "DM East lashers Holy Nova (Priest)", zone = "Dire Maul East",
      level = 60, gph = 36, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "PRIEST" },
      reqs = {
        { kind = "spec", label = "Holy/Discipline, mana gear (UNTESTED model)" },
        { kind = "prof", name = "Herbalism", label = "Herbalism (optional)" },
      },
      gphNoProf = 28,
      note = "Untested model: Holy Nova AoE under Forever coefficient falloff. Verify with a timed session; shadow DM East is the proven priest farm.",
      coords = {}, drops = { { name = "Lasher loot (modeled)", chance = 100, price = 72000, sales = 0 } } },

    ----------------------------------------------------------------
    -- HUNTER (existing Tribute/Maraudon/DM East entries also tagged;
    -- this adds a third/fourth rotation option)
    ----------------------------------------------------------------
    { name = "Zul'Farrak bosses (Hunter)", zone = "Zul'Farrak",
      level = 60, gph = 50, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "HUNTER" },
      reqs = {
        { kind = "kit", label = "Pet tank; Volley is 30s CD post-nerf - single-target pace" },
      },
      note = "Modeled rotation option below Tribute. Bosses only; graveyard zombie loot nerfed Nov 12.",
      coords = {}, drops = { { name = "Boss loot / vendor (modeled)", chance = 100, price = 100000, sales = 0 } } },

    ----------------------------------------------------------------
    -- WARRIOR (no stealth/AoE kit: boss clears + lower dungeons,
    -- labeled honestly rather than invented parity)
    ----------------------------------------------------------------
    { name = "Zul'Farrak bosses + DE (Warrior)", zone = "Zul'Farrak",
      level = 60, gph = 68, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "WARRIOR" },
      reqs = {
        { kind = "spec", label = "Dual-wield Fury; cheap elixirs" },
        { kind = "prof", name = "Enchanting", label = "Enchanting lvl 1+ (DE boss blues; value assumes it)" },
      },
      gphNoProf = 54,
      note = "Modeled below 85g/hr 8-hour average (DE-dependent: pays while Large Radiant Shard is 1-2g). Mix boss + pyramid runs for the 5/hr cap.",
      coords = {}, drops = { { name = "Boss blues / shards / vendor", chance = 100, price = 136000, sales = 0 } } },
    { name = "Maraudon bosses (Warrior)", zone = "Maraudon",
      level = 60, gph = 50, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "WARRIOR" },
      reqs = {
        { kind = "item", name = "Scepter of Celebras", label = "Scepter of Celebras" },
        { kind = "spec", label = "Fury/Protection; shield swap for Princess" },
      },
      note = "Modeled ~50g/hr avg over 5.5h reported (55 focused). Landslide/Princess/Rotgrip.",
      coords = {}, drops = { { name = "Boss blues / vendor", chance = 100, price = 100000, sales = 0 } } },
    { name = "Shadowfang Keep clear (Warrior)", zone = "Shadowfang Keep",
      level = 60, gph = 27, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "WARRIOR" },
      reqs = {
        { kind = "spec", label = "Fury/Protection (lower-level dungeon, labeled as such)" },
      },
      note = "Lower-level clear, honest filler: 25-30g/hr reported. Warrior solo options are thin below ZF/Maraudon - no invented parity.",
      coords = {}, drops = { { name = "Vendor loot / greens", chance = 100, price = 54000, sales = 0 } } },

    ----------------------------------------------------------------
    -- SHAMAN (thinnest solo dungeon kit; best available, labeled)
    ----------------------------------------------------------------
    { name = "Maraudon inner bosses (Shaman)", zone = "Maraudon",
      level = 60, gph = 44, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "SHAMAN" },
      reqs = {
        { kind = "item", name = "Scepter of Celebras", label = "Scepter of Celebras" },
        { kind = "spec", label = "Enhancement/Elemental hybrid, geared" },
      },
      note = "Modeled: inner Maraudon route reported (Gizlock/Princess/Rotgrip), no timed g/hr found. Shaman dungeon options are thin - this is the best available.",
      coords = {}, drops = { { name = "Boss blues / vendor (modeled)", chance = 100, price = 88000, sales = 0 } } },
    { name = "Zul'Farrak bosses (Shaman)", zone = "Zul'Farrak",
      level = 60, gph = 38, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "SHAMAN" },
      reqs = {
        { kind = "spec", label = "Geared hybrid (modeled, no timed report)" },
      },
      note = "Modeled rotation option. Bosses only; expect slower than warrior/paladin clears - no self-sustain parity claimed.",
      coords = {}, drops = { { name = "Boss loot / vendor (modeled)", chance = 100, price = 76000, sales = 0 } } },
    { name = "Scarlet Monastery clear (Shaman)", zone = "Scarlet Monastery",
      level = 60, gph = 24, kph = 0, kind = "dungeon", spawns = 0,
      classes = { "SHAMAN" },
      reqs = {
        { kind = "spec", label = "Any spec at 60 (lower-level dungeon, labeled as such)" },
      },
      note = "Lower-level clear filler (Cathedral/Armory vendor + cloth). Honest third option; open-world elemental farms usually beat it.",
      coords = {}, drops = { { name = "Cloth / vendor (modeled)", chance = 100, price = 48000, sales = 0 } } },
  },

  -- Tags for pre-existing bundled entries (ForeverFarmData.lua).
  -- Open-world farms and gathering routes default to {"all"} in code.
  overlay = {
    ["Tribute run"] = {
      classes = { "HUNTER" },
      reqs = {
        { kind = "kit", label = "Pet + ranged kiting (Hunter-modeled)" },
        { kind = "item", name = "Crescent Key", label = "Crescent Key (DM North door)" },
        { kind = "prof", name = "Engineering", label = "Engineering (Large Seaforium Charge for inner door)" },
      },
      classNote = "Hunter tribute route; other classes cannot replicate the skip/tank setup at this rate.",
    },
    ["Maraudon bosses"] = {
      classes = { "HUNTER", "WARLOCK", "PRIEST", "DRUID", "WARRIOR", "PALADIN", "SHAMAN" },
      reqs = {
        { kind = "item", name = "Scepter of Celebras", label = "Scepter of Celebras" },
      },
      classGph = { DRUID = 50, WARRIOR = 50, WARLOCK = 47, PRIEST = 45,
                   PALADIN = 45, HUNTER = 45, SHAMAN = 44 },
      classNote = "Generic Maraudon boss value; class-specific entries above model each kit.",
      supersededFor = { DRUID = true, WARRIOR = true, WARLOCK = true,
                        PRIEST = true, SHAMAN = true },
    },
    ["DM East jump run"] = {
      classes = { "HUNTER", "WARLOCK", "MAGE", "DRUID", "PRIEST" },
      reqs = {
        { kind = "kit", label = "Jump/ledge skips; pet or ranged kiting" },
      },
      classGph = { WARLOCK = 56, PRIEST = 60, MAGE = 50, DRUID = 44, HUNTER = 40 },
      classNote = "Herbs excluded in base value; Herbalism/Mining raise it (see class entries).",
      supersededFor = { WARLOCK = true, PRIEST = true, MAGE = true,
                        DRUID = true },
    },
    ["BRD Dark Iron (partial)"] = {
      classes = { "all" },
      reqs = {
        { kind = "prof", name = "Mining", label = "Mining 300 (Dark Iron veins)" },
        { kind = "kit", label = "Stealth (Rogue/Druid) or partial clear" },
      },
      classNote = "Any miner can run it; stealth classes skip more trash.",
    },
    ["Zul'Farrak"] = {
      classes = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE" },
      reqs = {
        { kind = "kit", label = "Boss clears (graveyard zombie loot nerfed Nov 12)" },
      },
      classGph = { WARRIOR = 68, ROGUE = 68, PALADIN = 58, HUNTER = 50 },
      classNote = "Generic ZF entry; class entries model DE/spec differences.",
      supersededFor = { WARRIOR = true, ROGUE = true, PALADIN = true,
                        HUNTER = true },
    },
    ["Uldaman"] = {
      classes = { "WARRIOR", "PALADIN", "DRUID", "HUNTER" },
      reqs = {
        { kind = "kit", label = "Stale post-nerf model - verify before relying" },
      },
      classNote = "Lower-level dungeon; boss-blue value was pulled/nerfed at times in Forever.",
    },
  },

  -- Open-world pace notes: base kph is hunter-paced. Factors are
  -- modeled kill/travel pace vs hunter; measured session kill time
  -- overrides the factor for that mob (see FarmValue in ForeverFarm.lua).
  openPace = {
    HUNTER  = { factor = 1.00, note = "Pet tanks, no drink downtime: base pace." },
    ROGUE   = { factor = 0.97, note = "Stealth skips + fast single-target; bandage/food downtime." },
    MAGE    = { factor = 0.94, note = "AoE packs help, drink downtime hurts; single-target pace modeled." },
    WARLOCK = { factor = 0.96, note = "DoT multi-pull + pet; Life Tap instead of drinking." },
    PRIEST  = { factor = 0.88, note = "Shadow single-target is steady but mana-bound." },
    PALADIN = { factor = 0.84, note = "Melee travel between mobs; AoE only where packs cluster." },
    WARRIOR = { factor = 0.92, note = "Fast kills, food/bandage downtime, melee travel." },
    SHAMAN  = { factor = 0.87, note = "Hybrid pace; mana downtime between pulls." },
    DRUID   = { factor = 0.93, note = "Travel Form + stealth skips offset slower kills." },
  },
}
