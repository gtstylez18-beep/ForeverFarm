-- ForeverFarmPrices.lua - v0.5.3 price-source control.
-- Sources (panel setting / /ffarm prices <mode>, persisted):
--   auto       whichever of Auctionator vs AHledger has the most
--              recent data (Auctionator age sampled across farm
--              items vs AHledger scan timestamp), else the bundled
--              estimates shipped in the data file.
--   auctionator|ahledger  force one source (falls back to bundled
--              estimates with a stated reason if it has no data).
-- Bundled estimates are a silent internal fallback only, never a
-- selectable source: they age, scan data does not have to.
-- AHledger: SavedVariables AHledgerDB.scans (min unit buyout).
-- Auctionator: public API (its DB is encoded; no timestamp).
-- Reprices farms/routes/loot at runtime from drop data.
ForeverFarmPrices = { source = 'bundled', mode = 'auto', scanTime = nil,
                      count = 0, movers = {} }
local ITEM_ID = {
  ["Arcane Crystal"] = 12363,
  ["Arcane Elixir"] = 9155,
  ["Arthas' Tears"] = 8836,
  ["Basilisk Brain"] = 8394,
  ["Basilisk Heart"] = 11387,
  ["Basilisk Venom"] = 11388,
  ["Bear Flank"] = 11409,
  ["Bear Jaw"] = 11408,
  ["Black Dragonscale"] = 15416,
  ["Black Lotus"] = 13468,
  ["Black Pearl"] = 7971,
  ["Blindweed"] = 8839,
  ["Blood of the Mountain"] = 11382,
  ["Blue Power Crystal"] = 11184,
  ["Breath of Wind"] = 7081,
  ["Briarthorn"] = 2450,
  ["Bruiseweed"] = 2453,
  ["Burning Pitch"] = 4787,
  ["Coal"] = 3857,
  ["Coarse Stone"] = 2836,
  ["Copper Ore"] = 2770,
  ["Core of Earth"] = 7075,
  ["Crisp Spider Meat"] = 1081,
  ["Dark Iron Ore"] = 11370,
  ["Decoded Twilight Text"] = 20541,
  ["Dense Stone"] = 12365,
  ["Devilsaur Leather"] = 15417,
  ["Discombobulator Ray"] = 4388,
  ["Dreamfoil"] = 13463,
  ["Earthroot"] = 2449,
  ["Elemental Air"] = 7069,
  ["Elemental Earth"] = 7067,
  ["Elemental Fire"] = 7068,
  ["Elemental Water"] = 7070,
  ["Elixir of Demonslaying"] = 9224,
  ["Elixir of Detect Undead"] = 9154,
  ["Elixir of Giants"] = 9206,
  ["Elixir of Greater Agility"] = 9187,
  ["Empty Barrel"] = 4558,
  ["Enchanted Water"] = 4791,
  ["Encrypted Twilight Text"] = 20404,
  ["Essence of Air"] = 7082,
  ["Essence of Earth"] = 7076,
  ["Essence of Fire"] = 7078,
  ["Essence of Water"] = 7080,
  ["Ez-Thro Dynamite II"] = 18588,
  ["Faded Photograph"] = 11108,
  ["Fadeleaf"] = 3818,
  ["Fel Crystal"] = 248819,
  ["Fiery Gland"] = 4557,
  ["Firebloom"] = 4625,
  ["Formula: Enchant Weapon - Crusader"] = 16252,
  ["Frost Oil"] = 3829,
  ["Gelatinous Goo"] = 3669,
  ["Ghost Mushroom"] = 8845,
  ["Globe of Water"] = 7079,
  ["Glowing Scorpid Blood"] = 19933,
  ["Goblin Rocket Fuel"] = 9061,
  ["Gold Ore"] = 2776,
  ["Golden Sansam"] = 13464,
  ["Goldthorn"] = 3821,
  ["Gorilla Fang"] = 2799,
  ["Grave Moss"] = 3369,
  ["Green Power Crystal"] = 11185,
  ["Gromsblood"] = 8846,
  ["Heart of Fire"] = 7077,
  ["Heavy Scorpid Scale"] = 15408,
  ["Heavy Stone"] = 2838,
  ["Heavy Thorium Ore"] = 248815,
  ["Huge Venom Sac"] = 19441,
  ["Icecap"] = 13467,
  ["Iron Ore"] = 2772,
  ["Ironweb Spider Silk"] = 14227,
  ["Khadgar's Whisker"] = 3358,
  ["Kingsblood"] = 3356,
  ["Large Scorpid Claw"] = 19934,
  ["Lifeless Stone"] = 4784,
  ["Liferoot"] = 3357,
  ["Living Essence"] = 12803,
  ["Mageroyal"] = 785,
  ["Mithril Ore"] = 3858,
  ["Mountain Silversage"] = 13465,
  ["Mystery Meat"] = 12037,
  ["Oil of Immolation"] = 8956,
  ["Pattern: Frostsaber Gloves"] = 15761,
  ["Pattern: Frostsaber Leggings"] = 15747,
  ["Pattern: Frostsaber Tunic"] = 15779,
  ["Pattern: Runed Stygian Leggings"] = 20546,
  ["Pattern: Volcanic Leggings"] = 15732,
  ["Peacebloom"] = 2447,
  ["Plaguebloom"] = 13466,
  ["Prismatic Basilisk Scale"] = 4092,
  ["Purple Lotus"] = 8831,
  ["Recipe: Elixir of Frost Power"] = 17709,
  ["Recipe: Greater Nature Protection Potion"] = 13496,
  ["Red Dragonscale"] = 15414,
  ["Red Power Crystal"] = 11186,
  ["Rough Stone"] = 2835,
  ["Rugged Armor Kit"] = 15564,
  ["Rugged Hide"] = 8171,
  ["Rugged Leather"] = 8170,
  ["Sandworm Meat"] = 20424,
  ["Savage Bear Claw"] = 11410,
  ["Scorpok Pincer"] = 8393,
  ["Scroll of Agility IV"] = 10309,
  ["Scroll of Stamina IV"] = 10307,
  ["Scroll of Strength III"] = 4426,
  ["Shadow Silk"] = 10285,
  ["Shardtooth E'ko"] = 12432,
  ["Shimmering Basilisk Skin"] = 11389,
  ["Silver Ore"] = 2775,
  ["Silverleaf"] = 765,
  ["Solid Stone"] = 7912,
  ["Spongy Morel"] = 4606,
  ["Sungrass"] = 8838,
  ["Swiftthistle"] = 2452,
  ["Tangy Clam Meat"] = 5504,
  ["Thick Hide"] = 8169,
  ["Thick Leather"] = 4304,
  ["Thick Spider's Silk"] = 4337,
  ["Thorium Bar"] = 12359,
  ["Thorium Ore"] = 10620,
  ["Thorium Shells"] = 15997,
  ["Tin Ore"] = 2771,
  ["Torbernite"] = 248820,
  ["Truesilver Ore"] = 7911,
  ["Tuft of Gorilla Hair"] = 4099,
  ["White Spider Meat"] = 12205,
  ["Wild Steelbloom"] = 3355,
  ["Wildvine Potion"] = 9144,
  ["Winterfall E'ko"] = 12431,
  ["Winterfall Firewater"] = 12820,
  ["Wintersbite"] = 3819,
  ["Yellow Power Crystal"] = 11188,
}
local NODE_YIELD = {
  ["Arthas' Tears"] = {{name="Arthas' Tears",w=1.8}},
  ["Arthas' Tears Vein"] = {{name="Arthas' Tears",w=1.8}},
  ["Black Lotus"] = {{name="Black Lotus",w=1.8}},
  ["Black Lotus Vein"] = {{name="Black Lotus",w=1.8}},
  ["Blindweed"] = {{name="Blindweed",w=1.8}},
  ["Blindweed Vein"] = {{name="Blindweed",w=1.8}},
  ["Briarthorn"] = {{name="Briarthorn",w=1.8}},
  ["Briarthorn Vein"] = {{name="Briarthorn",w=1.8}},
  ["Bruiseweed"] = {{name="Bruiseweed",w=1.8}},
  ["Bruiseweed Vein"] = {{name="Bruiseweed",w=1.8}},
  ["Copper Vein"] = {{name="Copper Ore",w=2.5},{name="Rough Stone",w=1}},
  ["Dark Iron Deposit"] = {{name="Dark Iron Ore",w=2.5},{name="Dense Stone",w=1}},
  ["Dreamfoil"] = {{name="Dreamfoil",w=1.8}},
  ["Dreamfoil Vein"] = {{name="Dreamfoil",w=1.8}},
  ["Earthroot"] = {{name="Earthroot",w=1.8}},
  ["Earthroot Vein"] = {{name="Earthroot",w=1.8}},
  ["Fadeleaf"] = {{name="Fadeleaf",w=1.8}},
  ["Fadeleaf Vein"] = {{name="Fadeleaf",w=1.8}},
  ["Firebloom"] = {{name="Firebloom",w=1.8}},
  ["Firebloom Vein"] = {{name="Firebloom",w=1.8}},
  ["Ghost Mushroom"] = {{name="Ghost Mushroom",w=1.8}},
  ["Ghost Mushroom Vein"] = {{name="Ghost Mushroom",w=1.8}},
  ["Gold Vein"] = {{name="Gold Ore",w=2.5},{name="Heavy Stone",w=1}},
  ["Golden Sansam"] = {{name="Golden Sansam",w=1.8}},
  ["Golden Sansam Vein"] = {{name="Golden Sansam",w=1.8}},
  ["Goldthorn"] = {{name="Goldthorn",w=1.8}},
  ["Goldthorn Vein"] = {{name="Goldthorn",w=1.8}},
  ["Grave Moss"] = {{name="Grave Moss",w=1.8}},
  ["Grave Moss Vein"] = {{name="Grave Moss",w=1.8}},
  ["Gromsblood"] = {{name="Gromsblood",w=1.8}},
  ["Gromsblood Vein"] = {{name="Gromsblood",w=1.8}},
  ["Heavy Thorium Vein"] = {{name="Heavy Thorium Ore",w=2.5},{name="Dense Stone",w=1},{name="Fel Crystal",w=0.02},{name="Torbernite",w=0.1}},
  ["Icecap"] = {{name="Icecap",w=1.8}},
  ["Icecap Vein"] = {{name="Icecap",w=1.8}},
  ["Iron Deposit"] = {{name="Iron Ore",w=2.5},{name="Heavy Stone",w=1}},
  ["Khadgar's Whisker"] = {{name="Khadgar's Whisker",w=1.8}},
  ["Khadgar's Whisker Vein"] = {{name="Khadgar's Whisker",w=1.8}},
  ["Kingsblood"] = {{name="Kingsblood",w=1.8}},
  ["Kingsblood Vein"] = {{name="Kingsblood",w=1.8}},
  ["Liferoot"] = {{name="Liferoot",w=1.8}},
  ["Liferoot Vein"] = {{name="Liferoot",w=1.8}},
  ["Mageroyal"] = {{name="Mageroyal",w=1.8}},
  ["Mageroyal Vein"] = {{name="Mageroyal",w=1.8}},
  ["Mithril Deposit"] = {{name="Mithril Ore",w=2.5},{name="Solid Stone",w=1}},
  ["Mountain Silversage"] = {{name="Mountain Silversage",w=1.8}},
  ["Mountain Silversage Vein"] = {{name="Mountain Silversage",w=1.8}},
  ["Peacebloom"] = {{name="Peacebloom",w=1.8}},
  ["Peacebloom Vein"] = {{name="Peacebloom",w=1.8}},
  ["Plaguebloom"] = {{name="Plaguebloom",w=1.8}},
  ["Plaguebloom Vein"] = {{name="Plaguebloom",w=1.8}},
  ["Purple Lotus"] = {{name="Purple Lotus",w=1.8}},
  ["Purple Lotus Vein"] = {{name="Purple Lotus",w=1.8}},
  ["Rich Thorium Vein"] = {{name="Thorium Ore",w=3.5},{name="Dense Stone",w=1},{name="Arcane Crystal",w=0.03}},
  ["Silver Vein"] = {{name="Silver Ore",w=2.5},{name="Coarse Stone",w=1}},
  ["Silverleaf"] = {{name="Silverleaf",w=1.8}},
  ["Silverleaf Vein"] = {{name="Silverleaf",w=1.8}},
  ["Small Thorium Vein"] = {{name="Thorium Ore",w=2.5},{name="Dense Stone",w=1},{name="Arcane Crystal",w=0.02}},
  ["Sungrass"] = {{name="Sungrass",w=1.8}},
  ["Sungrass Vein"] = {{name="Sungrass",w=1.8}},
  ["Swiftthistle"] = {{name="Swiftthistle",w=1.8}},
  ["Swiftthistle Vein"] = {{name="Swiftthistle",w=1.8}},
  ["Tin Vein"] = {{name="Tin Ore",w=2.5},{name="Coarse Stone",w=1}},
  ["Truesilver Deposit"] = {{name="Truesilver Ore",w=2.5},{name="Solid Stone",w=1}},
  ["Wild Steelbloom"] = {{name="Wild Steelbloom",w=1.8}},
  ["Wild Steelbloom Vein"] = {{name="Wild Steelbloom",w=1.8}},
  ["Wintersbite"] = {{name="Wintersbite",w=1.8}},
  ["Wintersbite Vein"] = {{name="Wintersbite",w=1.8}},
}

local P = ForeverFarmPrices
local bakedByName, currentByName = {}, {}
local currentByID, listedQtyByID, listingsByID = {}, {}, {}
local farmNames = {}
for name in pairs(ITEM_ID) do farmNames[name] = true end
local wantedID = {}
for name, id in pairs(ITEM_ID) do wantedID[id] = name end
-- v0.7.0 professions: AHledger parse also keeps every recipe
-- product/reagent/schematic ID (price + listed qty = frequency proxy).
if ForeverFarmProfessions and ForeverFarmProfessions.items then
  for id, name in pairs(ForeverFarmProfessions.items) do
    if not wantedID[id] then wantedID[id] = name end
    if not ITEM_ID[name] then ITEM_ID[name] = id end
  end
end

local bakedCollected = false
local function CollectBaked()
  if bakedCollected then return end
  bakedCollected = true
  local function add(name, price)
    if name and price and price > 0 and not bakedByName[name] then
      bakedByName[name] = price
    end
  end
  local function scanFarms(list)
    for _, f in ipairs(list or {}) do
      for _, d in ipairs(f.drops or {}) do add(d.name, d.price) end
      if f.skin then
        add(f.skin.leather, f.skin.price)
        add(f.skin.hide, f.skin.hidePrice)
        add(f.skin.extra, f.skin.extraPrice)
      end
    end
  end
  scanFarms(ForeverFarmData and ForeverFarmData.farms)
  scanFarms(ForeverFarmClassFarms and ForeverFarmClassFarms.farms)
  for name, price in pairs((ForeverFarmData and ForeverFarmData.extraPrices) or {}) do
    add(name, price)
  end
end

-- AHledger: AHledgerDB.scans[] = {ts=, data="id:qty:buyout:bid:?;..."}
-- Unit price = min over listings of buyout/qty (copper). Only wanted
-- item IDs are kept, so parsing a 300k-listing scan stays cheap.
local function ReadAHledger()
  local db = _G.AHledgerDB
  if type(db) ~= "table" or type(db.scans) ~= "table" then return nil end
  local best
  for _, s in ipairs(db.scans) do
    if type(s) == "table" and s.ts and s.data
       and (not best or s.ts > best.ts) then best = s end
  end
  if not best then return nil end
  local prices, pricesByID, qtyByID, listByID, total = {}, {}, {}, {}, 0
  for idS, qtyS, buyS in best.data:gmatch("(%d+):(%d+):(%d+):") do
    local id, qty, buy = tonumber(idS), tonumber(qtyS), tonumber(buyS)
    if id and qty and qty > 0 and buy and buy > 0 then
      total = total + 1
      local name = wantedID[id]
      if name then
        local unit = buy / qty
        if not prices[name] or unit < prices[name] then
          prices[name] = unit
        end
        if not pricesByID[id] or unit < pricesByID[id] then
          pricesByID[id] = unit
        end
        qtyByID[id] = (qtyByID[id] or 0) + qty
        listByID[id] = (listByID[id] or 0) + 1
      end
    end
  end
  local n = 0
  for _ in pairs(prices) do n = n + 1 end
  return { ts = best.ts, prices = prices, pricesByID = pricesByID,
           qtyByID = qtyByID, listByID = listByID,
           matched = n, listings = total,
           faction = best.faction, ruleset = best.ruleset }
end

-- Auctionator: price DB is an encoded string; use its public API.
-- v0.5.2: API v1 requires RegisterAddon(callerID) before price calls
-- on current builds; without it calls error and pcall hid that as
-- "not found" (the tester, Auctionator v360). Try registration + several
-- signatures/paths, record every attempt for /ffarm prices debug.
P.auctionatorDebug = {}
local aucRegistered = false
local function AucDebug(msg)
  P.auctionatorDebug[#P.auctionatorDebug + 1] = msg
end
local function ReadAuctionator()
  P.auctionatorDebug = {}
  local A = _G.Auctionator
  if type(A) ~= "table" then
    AucDebug("global Auctionator: " .. type(A))
    if type(_G.Atr_GetAuctionPrice) ~= "function" then
      AucDebug("Atr_GetAuctionPrice: absent")
      return nil
    end
  else
    local keys = {}
    for k in pairs(A) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    AucDebug("Auctionator keys: " .. table.concat(keys, ","))
  end
  local api = A and A.API and A.API.v1
  AucDebug("Auctionator.API.v1: " .. type(api))
  if api then
    local fns = {}
    for k, v in pairs(api) do
      if type(v) == "function" then fns[#fns + 1] = tostring(k) end
    end
    table.sort(fns)
    AucDebug("API.v1 functions: " .. table.concat(fns, ","))
    if api.RegisterAddon and not aucRegistered then
      local ok, err = pcall(api.RegisterAddon, "ForeverFarm")
      AucDebug("RegisterAddon(ForeverFarm): " .. tostring(ok)
               .. (ok and "" or (" - " .. tostring(err))))
      aucRegistered = ok
    end
    if api.RegisterForDBUpdate and not P._aucDbHooked then
      local ok, err = pcall(api.RegisterForDBUpdate, "ForeverFarm",
        function() if P.OnExternalUpdate then P.OnExternalUpdate("Auctionator scan") end end)
      AucDebug("RegisterForDBUpdate: " .. tostring(ok)
               .. (ok and "" or (" - " .. tostring(err))))
      P._aucDbHooked = ok
    end
  end
  -- Candidate price getters, best first. Each returns copper or nil.
  local getters = {}
  if api and api.GetAuctionPriceByItemID then
    getters[#getters + 1] = { name = "API.v1.GetAuctionPriceByItemID(caller,id)",
      fn = function(name, id) return api.GetAuctionPriceByItemID("ForeverFarm", id) end }
    getters[#getters + 1] = { name = "API.v1.GetAuctionPriceByItemID(id)",
      fn = function(name, id) return api.GetAuctionPriceByItemID(id) end }
  end
  if api and api.GetAuctionPriceByItemLink then
    getters[#getters + 1] = { name = "API.v1.GetAuctionPriceByItemLink(caller,link)",
      fn = function(name, id)
        return api.GetAuctionPriceByItemLink("ForeverFarm",
          "|Hitem:" .. id .. "::::::::|h[" .. name .. "]|h")
      end }
  end
  if type(_G.Atr_GetAuctionPrice) == "function" then
    getters[#getters + 1] = { name = "Atr_GetAuctionPrice(name)",
      fn = function(name, id) return _G.Atr_GetAuctionPrice(name) end }
  end
  if A and A.Database and A.Database.GetPrice then
    getters[#getters + 1] = { name = "Auctionator.Database:GetPrice(id)",
      fn = function(name, id) return A.Database:GetPrice(tostring(id)) end }
  end
  -- Probe with Living Essence (12803) + a few staples per getter.
  local probes = { { "Living Essence", 12803 }, { "Runecloth", 14047 },
                   { "Thorium Ore", 10620 }, { "Dreamfoil", 13463 } }
  for _, g in ipairs(getters) do
    local hits, firstErr = 0, nil
    for _, pr in ipairs(probes) do
      local ok, price = pcall(g.fn, pr[1], pr[2])
      if ok and price and price > 0 then hits = hits + 1
      elseif not ok and not firstErr then firstErr = tostring(price) end
    end
    AucDebug(string.format("%s: %d/%d probes priced%s", g.name, hits,
      #probes, firstErr and (" - error: " .. firstErr) or ""))
    if hits > 0 then
      local prices, n = {}, 0
      P._aucGetter = g.fn
      for name, id in pairs(ITEM_ID) do
        if farmNames[name] then
        local ok, price = pcall(g.fn, name, id)
        if ok and price and price > 0 then
          prices[name] = price; n = n + 1
        end
        end
      end
      AucDebug(string.format("  -> %d farm items priced via %s", n, g.name))
      if n >= 10 then
        -- Age: GetAuctionAgeByItemID returns days since the item was
        -- last seen. Sample across priced farm items (deterministic
        -- order, capped) and take the median, so one stale item
        -- doesn't date the whole database. Implied timestamp lets
        -- Auto compare freshness against the AHledger scan time.
        local ageDays, ageSample
        if api and api.GetAuctionAgeByItemID then
          local names = {}
          for name in pairs(prices) do names[#names + 1] = name end
          table.sort(names)
          local ages = {}
          for i = 1, math.min(#names, 40) do
            local id = ITEM_ID[names[i]]
            local ok, age = pcall(api.GetAuctionAgeByItemID,
                                  "ForeverFarm", id)
            if not (ok and type(age) == "number") then
              ok, age = pcall(api.GetAuctionAgeByItemID, id)
            end
            if ok and type(age) == "number" and age >= 0 then
              ages[#ages + 1] = age
            end
          end
          if #ages > 0 then
            table.sort(ages)
            local mid = math.floor(#ages / 2)
            ageDays = (#ages % 2 == 1) and ages[mid + 1]
                      or (ages[mid] + ages[mid + 1]) / 2
            ageSample = #ages
          end
          AucDebug(string.format(
            "GetAuctionAgeByItemID median: %s days over %d items",
            ageDays and string.format("%.3f", ageDays) or "unavailable",
            ageSample or 0))
        end
        return { ts = ageDays and ((time and time()) or 0) - ageDays * 86400 or nil,
                 ageDays = ageDays, ageSample = ageSample,
                 prices = prices, matched = n, via = g.name }
      end
    end
  end
  local pdb = _G.AUCTIONATOR_PRICE_DATABASE
  AucDebug("AUCTIONATOR_PRICE_DATABASE: " .. type(pdb)
    .. (type(pdb) == "table" and (" keys: " .. (function()
        local ks = {} for k in pairs(pdb) do ks[#ks+1] = tostring(k) end
        table.sort(ks) return table.concat(ks, ",") end)()) or ""))
  return nil
end

local function DropGph(farm, priceOf)
  if not farm.kph or farm.kph <= 0 then return 0 end
  local perKill = 0
  for _, d in ipairs(farm.drops or {}) do
    perKill = perKill + (d.chance or 0) / 100 * (priceOf(d.name) or 0)
  end
  return farm.kph * perKill * 0.95 / 10000
end

local function Reprice()
  local function cur(name) return currentByName[name] or bakedByName[name] end
  local function bak(name) return bakedByName[name] end
  local function scanFarms(list)
    for _, f in ipairs(list or {}) do
      if f._bakedGph == nil then f._bakedGph = f.gph end
      if f.kph and f.kph > 0 and f.drops and #f.drops > 0 then
        -- Baked gph may be demand-capped below raw drop value; keep
        -- that cap as a scale factor so repricing preserves it.
        local bakedDrop = DropGph(f, bak)
        local residual = (f._bakedGph or 0) - bakedDrop
        local scale = 1
        if residual < 0 then
          residual = 0
          scale = bakedDrop > 0 and ((f._bakedGph or 0) / bakedDrop) or 1
        end
        f.gph = residual + scale * DropGph(f, cur)
        for _, d in ipairs(f.drops) do
          d.price = currentByName[d.name] or bakedByName[d.name] or d.price
        end
      end
      if f.skin then
        f.skin.price = currentByName[f.skin.leather] or bakedByName[f.skin.leather] or f.skin.price
        f.skin.hidePrice = currentByName[f.skin.hide] or bakedByName[f.skin.hide] or f.skin.hidePrice
        f.skin.extraPrice = currentByName[f.skin.extra] or bakedByName[f.skin.extra] or f.skin.extraPrice
      end
    end
  end
  scanFarms(ForeverFarmData and ForeverFarmData.farms)
  scanFarms(ForeverFarmClassFarms and ForeverFarmClassFarms.farms)
  if ForeverFarmData and ForeverFarmData.extraPrices then
    for name in pairs(ForeverFarmData.extraPrices) do
      ForeverFarmData.extraPrices[name] =
        currentByName[name] or bakedByName[name]
        or ForeverFarmData.extraPrices[name]
    end
  end
  -- Routes: scale by yield-weighted price ratio per node type.
  for _, r in ipairs((ForeverFarmRoutes and ForeverFarmRoutes.routes) or {}) do
    if r._bakedGph == nil then r._bakedGph = r.gph end
    local num, den = 0, 0
    for _, c in ipairs(r.counts or {}) do
      local yields = NODE_YIELD[c.name]
      if yields and c.val and c.val > 0 then
        local ratioNum, ratioDen = 0, 0
        for _, y in ipairs(yields) do
          local b, cu = bakedByName[y.name], cur(y.name)
          if b and cu then
            ratioNum = ratioNum + y.w * cu
            ratioDen = ratioDen + y.w * b
          end
        end
        if ratioDen > 0 then
          local w = (c.count or 1) * c.val
          num = num + w * (ratioNum / ratioDen); den = den + w
        end
      end
    end
    if den > 0 then r.gph = (r._bakedGph or r.gph) * (num / den) end
  end
end

local cache = {}
local function Cached(key, fn)
  if cache[key] == nil then
    local ok, res = pcall(fn)
    cache[key] = (ok and res) or false
  end
  return cache[key] or nil
end

-- Compact age for the Auto button: 30m / 2h / 3d.
local function CompactAge(ts)
  if not ts then return nil end
  local age = math.max(0, ((time and time()) or 0) - ts)
  if age < 3600 then return math.max(1, math.floor(age / 60)) .. "m" end
  if age < 172800 then return math.floor(age / 3600) .. "h" end
  return math.floor(age / 86400) .. "d"
end
P.CompactAge = CompactAge

local MODES = { auto = true, auctionator = true, ahledger = true }
function P.Init(mode)
  CollectBaked()
  -- v0.5.3 migration: removed web/baked modes fall back to auto.
  mode = MODES[mode] and mode or "auto"
  P.mode = mode
  P.fallbackReason = nil
  local ah = Cached("ahledger", ReadAHledger)
  local auc = Cached("auctionator", ReadAuctionator)
  P.ahledgerScan, P.auctionatorData = ah, auc
  -- Frequency proxy (listed qty/listings) only exists in AHledger
  -- scan data; keep it available whichever source prices come from.
  listedQtyByID = ah and ah.qtyByID or {}
  listingsByID = ah and ah.listByID or {}
  local function use(source, data)
    P.source = source
    P.scanTime = data and data.ts or nil
    P.count = data and data.matched or 0
    P.listings = data and data.listings or nil
    currentByName = data and data.prices or {}
    currentByID = data and data.pricesByID or {}
    P._aucCache = {}
  end
  local function bundled(reason)
    P.fallbackReason = reason
    use("bundled", nil)
  end
  if mode == "auctionator" then
    if auc then use("Auctionator", auc)
    else bundled("Auctionator has no farm-item prices (not installed or never scanned)") end
  elseif mode == "ahledger" then
    if ah and ah.matched >= 10 then use("AHledger", ah)
    else bundled("no AHledger scan found") end
  end
  -- What Auto resolves to, computed in every mode so the Auto button
  -- label is truthful even when a manual source is selected/failing:
  -- whichever dataset is most recent. Auctionator's implied ts comes
  -- from sampled item ages; if its age is unavailable it counts as
  -- older than a timestamped AHledger scan (but still beats nothing).
  local ahOk = ah and ah.matched >= 10 and ah or nil
  local autoData, autoName
  if auc and ahOk then
    if auc.ts and ahOk.ts then
      if auc.ts >= ahOk.ts then autoData, autoName = auc, "Auctionator"
      else autoData, autoName = ahOk, "AHledger" end
    elseif ahOk.ts then autoData, autoName = ahOk, "AHledger"
    else autoData, autoName = auc, "Auctionator" end
  elseif auc then autoData, autoName = auc, "Auctionator"
  elseif ahOk then autoData, autoName = ahOk, "AHledger" end
  P.autoSource = autoName or "bundled estimates"
  P.autoAge = autoData and CompactAge(autoData.ts) or nil
  if mode == "auto" then
    if autoData then use(autoName, autoData) else bundled(nil) end
  end
  -- Top movers vs bundled estimates (only meaningful with a live source)
  P.movers = {}
  if P.source ~= "bundled" then
    for name, price in pairs(currentByName) do
      local b = bakedByName[name]
      if b and b >= 500 then  -- ignore sub-5s noise
        local pct = (price - b) / b * 100
        if math.abs(pct) >= 10 then
          P.movers[#P.movers + 1] =
            { name = name, baked = b, now = price, pct = pct }
        end
      end
    end
    table.sort(P.movers, function(a, b)
      return math.abs(a.pct) > math.abs(b.pct) end)
  end
  P.repriceError = nil
  local ok3, err = pcall(Reprice)
  if not ok3 then P.repriceError = tostring(err) end
  return P
end

-- No-reload refresh: drop cached source reads and reprice from
-- whatever the AH addons now hold (call after a scan / AH close).
function P.Refresh(mode)
  cache = {}
  return P.Init(mode or P.mode or "auto")
end

-- Name -> item ID for bundled farm items (icons/quality in UI).
function P.ItemIDByName(name)
  return name and ITEM_ID[name] or nil
end

function P.CurrentByName(name)
  return currentByName[name] or bakedByName[name]
end

function P.Label()
  local modeText = " [source: " .. (P.mode or "auto") .. "]"
  if P.source == "AHledger" and P.scanTime then
    return string.format("Prices: AHledger scan %s · %d items matched%s · chances are estimates",
      (date or os.date)("%Y-%m-%d %H:%M", P.scanTime), P.count, modeText)
  elseif P.source == "Auctionator" then
    local ageText = P.scanTime
      and (" · ~" .. (CompactAge(P.scanTime) or "?") .. " old") or ""
    return string.format("Prices: Auctionator database%s · %d items matched%s · auto-refreshes after AH scan · chances are estimates",
      ageText, P.count, modeText)
  end
  local why = P.fallbackReason and (" · " .. P.fallbackReason) or ""
  return "Prices: no scan data — using bundled estimates, scan AH to update"
         .. modeText .. " · chances are estimates" .. why
end

-- Dataset ages for the panel price-source row. state: fresh (<6h),
-- ok (<24h), stale (>24h), unknown (no timestamp), none (no data).
function P.Ages()
  local now = (time and time()) or 0
  local function ageOf(ts)
    if not ts or ts <= 0 then return nil, "none" end
    local age = math.max(0, now - ts)
    local text
    if age < 3600 then text = math.max(1, math.floor(age / 60)) .. "m ago"
    elseif age < 172800 then text = math.floor(age / 3600) .. "h ago"
    else text = math.floor(age / 86400) .. "d ago" end
    local state = age < 21600 and "fresh"
                  or (age <= 86400 and "ok" or "stale")
    return text, state
  end
  local ahAge, ahState = ageOf(P.ahledgerScan and P.ahledgerScan.ts)
  return {
    { key = "auto", label = "Auto",
      detail = "-> " .. (P.autoSource or P.source or "bundled estimates")
               .. (P.autoAge and (" (" .. P.autoAge .. ")") or ""),
      state = "ok" },
    { key = "auctionator", label = "Auctionator",
      detail = P.auctionatorData
        and ((P.auctionatorData.ts and CompactAge(P.auctionatorData.ts)
              and (CompactAge(P.auctionatorData.ts) .. " ago"))
             or "found, age unknown")
        or "not found",
      state = P.auctionatorData
        and (P.auctionatorData.ageDays
             and (P.auctionatorData.ageDays < 0.25 and "fresh"
                  or (P.auctionatorData.ageDays <= 1 and "ok" or "stale"))
             or "unknown") or "none" },
    { key = "ahledger", label = "AHledger",
      detail = ahAge or "no scan", state = ahState },
  }
end

-- v0.7.0 professions pricing by item ID, from the active source.
-- Auctionator is queried on demand (its DB has no listed-qty data);
-- AHledger prices/qty come from the parsed scan; bundled fallback
-- covers farm items only.
-- Active scan source only (no bundled-estimate fallback). Used
-- where the UI promises a current-price estimate and should say
-- "scan AH for cost" instead of silently using stale bundled data.
function P.ActivePriceByID(id)
  if not id or P.source == "bundled" then return nil end
  if currentByID[id] then return currentByID[id] end
  if P.source == "Auctionator" and P._aucGetter then
    P._aucCache = P._aucCache or {}
    if P._aucCache[id] == nil then
      local name = wantedID[id] or ""
      local ok, price = pcall(P._aucGetter, name, id)
      P._aucCache[id] = (ok and price and price > 0) and price or false
    end
    if P._aucCache[id] then return P._aucCache[id] end
  end
  return nil
end

function P.PriceByID(id)
  if not id then return nil end
  local active = P.ActivePriceByID(id)
  if active then return active end
  local name = wantedID[id]
  return name and bakedByName[name] or nil
end

-- Frequency proxy: units currently listed in the latest AHledger
-- scan. This is supply, not sales: a big number can mean popular
-- OR saturated. nil when no AHledger scan exists.
function P.ListedQty(id)
  return id and listedQtyByID[id] or nil
end
function P.Listings(id)
  return id and listingsByID[id] or nil
end
