-- ForeverFarm v1.1.0 — ranked farming
-- companion addon for WoW Forever.
-- Dashboard = brain (prices, rankings). This addon = hands + eyes:
--   * character auto-read (class/professions/recipes/stats/gear/gold/bags/rep)
--   * ranked farm panel (expandable list) with Start Farm / Macro / Pins
--   * session HUD: timer, kills, kill time, loot, actual vs projected g/hr
--   * world-map spawn pins, settings, SavedVariables export for dashboard
--
-- ToS posture: official APIs only, one click = one protected action, no
-- automation, no combat-log event access, secret values guarded and skipped,
-- macro/secure-frame changes out of combat only. Free, visible code.
-- Forever notes: no addon network access; data leaves via SavedVariables
-- file upload after logout/reload. Bundled price estimates live in ForeverFarmData.lua
-- from AHledger (credited in panel) and refresh when the addon updates.

local ADDON = "ForeverFarm"
ForeverFarmDB = ForeverFarmDB or {}
-- Guard data-file globals: if a data file failed to load, degrade
-- to empty tables instead of erroring the whole addon.
ForeverFarmData = ForeverFarmData or {}
ForeverFarmRoutes = ForeverFarmRoutes or {}
ForeverFarmClassFarms = ForeverFarmClassFarms or {}
ForeverFarmTravel = ForeverFarmTravel or {}
ForeverFarmProfessions = ForeverFarmProfessions or {}
ForeverFarmDungeonQuests = ForeverFarmDungeonQuests or {}
ForeverFarmReputations = ForeverFarmReputations or {}
ForeverFarmQuestChains = ForeverFarmQuestChains or {}

local db
local session = nil
local pullTimes = {}
local targetButton, panel, hud, minimapBtn
local EnsureMinimapButton  -- forward (Settings checkbox + slash use it)
local pendingMacro = nil      -- mob name queued until out of combat
local selectedFarm = nil
local chainNav = nil  -- v1.1.0 active quest-chain navigation
local expandedName = nil
local filterKind = "all"
local panelTab = "farms"  -- farms|quests|reps|profs|settings (v0.9.0 tabs)
local farmKind = "all"    -- Farms tab type filter
local searchText = ""
local pinFrames = {}
local routeFrames = {}   -- route line segments + waypoint markers + node dots
local HideRouteFrames    -- forward (defined with route drawing)
local pinsEnabledFor = nil
local FarmValue  -- forward (defined with farm panel; StartFarm uses it)
local CharClass  -- forward (defined with class farms; travel planner uses it)

local GOLD = "|cffffd100"
local PARCH = "|cffe8dcc0"
local MUTED = "|cff9d8f6f"

local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage(GOLD .. "ForeverFarm:|r " .. msg)
end

local function Safe(fn, ...)
  if not fn then return nil end
  local ok, a, b, c, d, e, f, g, h = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g, h end
  return nil
end


-- v1.0.0 visual polish: one typography system everywhere.
-- Friz Quadrata (the WoW UI face) for prose/headers, Arial Narrow
-- for right-aligned numeric columns (tabular-looking digits),
-- soft drop shadows so text sits on the stone instead of floating,
-- gold/parchment/muted hierarchy matching the inline color codes.
-- Single table: main chunk is near Lua's 200-local limit.
local FF = {
  FONT = "Fonts\\FRIZQT__.TTF",
  NUM_FONT = "Fonts\\ARIALN.TTF",
  GOLD_RGB = { 1, 0.82, 0 },
  PARCH_RGB = { 0.91, 0.86, 0.75 },
  MUTED_RGB = { 0.62, 0.56, 0.44 },
  GREEN = "|cff1eff00",
}

function FF.StyleText(fs, size, color, numeric)
  if not fs then return fs end
  if fs.SetFont then
    Safe(fs.SetFont, fs, numeric and FF.NUM_FONT or FF.FONT,
         size or 12, "")
  end
  if fs.SetShadowOffset then Safe(fs.SetShadowOffset, fs, 1, -1) end
  if fs.SetShadowColor then Safe(fs.SetShadowColor, fs, 0, 0, 0, 0.85) end
  if fs.SetSpacing then Safe(fs.SetSpacing, fs, 2) end
  if color and fs.SetTextColor then
    fs:SetTextColor(color[1], color[2], color[3], 1)
  end
  return fs
end

function FF.ColorTexture(tex, r, g, b, a)
  if not tex then return tex end
  if tex.SetColorTexture then
    local ok = pcall(tex.SetColorTexture, tex, r, g, b, a)
    if ok then return tex end
  end
  tex:SetTexture("Interface\\Buttons\\WHITE8X8")
  if tex.SetVertexColor then tex:SetVertexColor(r, g, b, a) end
  return tex
end

-- 1px gold hairline divider (visual only, never intercepts clicks).
function FF.Hairline(parent, x, y, w, alpha)
  local tex = parent:CreateTexture(nil, "ARTWORK")
  tex:SetSize(w or 100, 1)
  tex:SetPoint("TOPLEFT", x or 0, y or 0)
  FF.ColorTexture(tex, 1, 0.82, 0, alpha or 0.28)
  return tex
end

function FF.ItemIconTexture(itemID)
  if not itemID then return nil end
  local fn = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
  if fn then
    local icon = Safe(fn, itemID)
    if icon then return icon end
  end
  if GetItemInfo then
    local _, _, _, _, _, _, _, _, _, icon = Safe(GetItemInfo, itemID)
    return icon
  end
  return nil
end

-- RegisterEvent throws on unknown events and, at file scope, one
-- bad name kills the whole module (v0.9.1: TRADE_SKILL_UPDATE on
-- the modern Forever client). Every registration goes through
-- pcall; skipped names are recorded for diagnostics, never fatal.
ForeverFarmSkippedEvents = ForeverFarmSkippedEvents or {}
local function SafeRegisterEvent(frame, event)
  if not frame or not event then return false end
  local ok = pcall(frame.RegisterEvent, frame, event)
  if not ok then
    ForeverFarmSkippedEvents[#ForeverFarmSkippedEvents + 1] = event
  end
  return ok
end

local function IsSecret(v)
  if issecretvalue then
    local ok, r = pcall(issecretvalue, v)
    if ok then return r end
  end
  return false
end

local function EntryFromGUID(guid)
  if not guid or IsSecret(guid) then return nil end
  local kind, _, _, _, _, entry = strsplit("-", guid)
  if kind == "Creature" or kind == "Vehicle" then return tonumber(entry) end
  return nil
end

local function Money(copper)
  copper = math.floor(copper or 0)
  local g = math.floor(copper / 10000)
  local s = math.floor((copper % 10000) / 100)
  local c = copper % 100
  if g > 0 then return string.format("%dg %ds", g, s) end
  if s > 0 then return string.format("%ds %dc", s, c) end
  return c .. "c"
end

----------------------------------------------------------------------
-- Character auto-read
----------------------------------------------------------------------
local function ScanProfessions()
  local profs = {}
  -- Modern API first
  if GetProfessions and GetProfessionInfo then
    local idxs = { Safe(GetProfessions) }
    for _, idx in ipairs(idxs) do
      if idx then
        local name, _, skill, maxSkill = Safe(GetProfessionInfo, idx)
        if name and not IsSecret(name) then
          profs[#profs + 1] = { name = name, skill = skill, maxSkill = maxSkill, recipes = {} }
        end
      end
    end
  end
  -- Known recipes via C_TradeSkillUI when available
  if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs then
    local ids = Safe(C_TradeSkillUI.GetAllRecipeIDs)
    if type(ids) == "table" then
      local known = {}
      for _, rid in ipairs(ids) do
        local info = Safe(C_TradeSkillUI.GetRecipeInfo, rid)
        if type(info) == "table" and info.learned and info.name then
          known[#known + 1] = info.name
        end
      end
      if #known > 0 then profs.knownRecipes = known end
    end
  end
  -- Classic fallback
  if #profs == 0 and GetNumSkillLines then
    local n = Safe(GetNumSkillLines) or 0
    for i = 1, n do
      local name, isHeader, _, skill, _, _, maxSkill = Safe(GetSkillLineInfo, i)
      if name and not isHeader and skill and maxSkill and maxSkill > 1 then
        profs[#profs + 1] = { name = name, skill = skill, maxSkill = maxSkill }
      end
    end
  end
  return profs
end

-- Known flight points. Wiki API: NumTaxiNodes()/TaxiNodeName(i)/
-- TaxiNodeGetType(i) answer only while the taxi map is open;
-- C_TaxiMap.GetAllTaxiNodes(GetTaxiMapID()) is the modern path
-- (Forever exposes C_TaxiMap). Called on TAXIMAP_OPENED + scans.
local function RecordTaxiNodes()
  if not db then return end
  db.knownTaxi = db.knownTaxi or {}
  local numFn = _G.NumTaxiNodes or _G.GetNumTaxiNodes
  if numFn and TaxiNodeName then
    local n = Safe(numFn) or 0
    for i = 1, n do
      local kind = TaxiNodeGetType and Safe(TaxiNodeGetType, i) or nil
      -- REACHABLE/CURRENT are known; UNREACHABLE is not learned yet.
      if kind ~= "UNREACHABLE" then
        local nm = Safe(TaxiNodeName, i)
        if nm and not IsSecret(nm) then db.knownTaxi[nm] = true end
      end
    end
  end
  if C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and GetTaxiMapID then
    local mapID = Safe(GetTaxiMapID)
    local nodes = mapID and Safe(C_TaxiMap.GetAllTaxiNodes, mapID)
    if type(nodes) == "table" then
      for _, node in ipairs(nodes) do
        if node.name and not IsSecret(node.name)
           and node.state ~= 2 then  -- 2 = undiscovered (approx.)
          db.knownTaxi[node.name] = true
        end
      end
    end
  end
end

local function ScanCharacter()
  local c = { scannedAt = time() }
  c.name = Safe(UnitName, "player")
  if UnitFullName then
    local n, realm = Safe(UnitFullName, "player")
    c.fullName = n; c.realm = realm
  end
  -- Surname: Forever-specific; try likely APIs defensively
  if C_PlayerInfo and C_PlayerInfo.GetName then
    c.surname = Safe(C_PlayerInfo.GetName)
  end
  local className, classFile = Safe(UnitClass, "player")
  c.class = className; c.classFile = classFile
  c.race = Safe(UnitRace, "player")
  c.level = Safe(UnitLevel, "player")
  c.faction = Safe(UnitFactionGroup, "player")
  c.guild = Safe(GetGuildInfo, "player")
  c.goldCopper = Safe(GetMoney)
  c.hpMax = Safe(UnitHealthMax, "player")
  c.manaMax = Safe(UnitPowerMax, "player", 0)
  if IsSecret(c.hpMax) then c.hpMax = nil end
  if IsSecret(c.manaMax) then c.manaMax = nil end
  -- Ranged attack power / crit / hit (guard secret values)
  if UnitRangedAttackPower then
    local base, pos, neg = Safe(UnitRangedAttackPower, "player")
    if base and not IsSecret(base) then
      c.rangedAP = base + (pos or 0) + (neg or 0)
    end
  end
  if GetRangedCritChance then
    local v = Safe(GetRangedCritChance)
    if v and not IsSecret(v) then c.rangedCrit = v end
  end
  if GetHitModifier then
    local v = Safe(GetHitModifier)
    if v and not IsSecret(v) then c.hitModifier = v end
  end
  -- Gear
  c.gear = {}
  if GetInventoryItemLink then
    for slot = 1, 19 do
      local link = Safe(GetInventoryItemLink, "player", slot)
      if link and not IsSecret(link) then
        local id = link:match("|Hitem:(%d+)")
        local nm = link:match("|h%[(.-)%]|h")
        c.gear[slot] = { itemId = tonumber(id), name = nm }
      end
    end
  end
  -- Bags summary
  c.bags = {}
  c.bagNames = {}
  local getSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  local getLink = (C_Container and C_Container.GetContainerItemLink) or GetContainerItemLink
  if getSlots and getLink then
    for bag = -2, 4 do  -- -2 = keyring where the client exposes it
      local slots = Safe(getSlots, bag) or 0
      for s = 1, slots do
        local link = Safe(getLink, bag, s)
        if link and not IsSecret(link) then
          local id = tonumber(link:match("|Hitem:(%d+)") or "")
          if id then
            c.bags[id] = (c.bags[id] or 0) + 1
            local nm = link:match("|h%[(.-)%]|h")
            if nm then c.bagNames[id] = nm end
          end
        end
      end
    end
  end
  -- Reputations
  c.reputations = {}
  if GetNumFactions and GetFactionInfo then
    local n = Safe(GetNumFactions) or 0
    for i = 1, n do
      local name, _, standing, _, _, value, _, _, isHeader = Safe(GetFactionInfo, i)
      if name and not isHeader then
        c.reputations[name] = { standing = standing, value = value }
      end
    end
  end
  c.professions = ScanProfessions()
  RecordTaxiNodes()
  c.bindLocation = GetBindLocation and Safe(GetBindLocation) or nil
  db.character = c
  return c
end

----------------------------------------------------------------------
-- Target macro + secure button (out-of-combat changes only)
----------------------------------------------------------------------
local function BuildMacroBody(mobName)
  local o = db.settings
  local lines = { "#showtooltip", "/targetexact " .. mobName }
  if o.marker then lines[#lines + 1] = "/tm 8" end
  if o.mark then lines[#lines + 1] = "/cast Hunter's Mark" end
  if o.pet then lines[#lines + 1] = "/petattack" end
  local body = table.concat(lines, "\n")
  if #body > 255 then body = "#showtooltip\n/targetexact " .. mobName end
  return body
end

local function ApplyMacro(mobName)
  local body = BuildMacroBody(mobName)
  local idx = Safe(GetMacroIndexByName, "ForeverFarm") or 0
  if idx > 0 then
    Safe(EditMacro, idx, "ForeverFarm", "INV_Misc_QuestionMark", body)
  else
    local ok = pcall(CreateMacro, "ForeverFarm", "INV_Misc_QuestionMark", body, true)
    if not ok then Print("Macro creation failed (macro slots full?).") end
  end
  db.currentMob = mobName
  if targetButton and not InCombatLockdown() then
    targetButton:SetAttribute("macrotext", body)
    targetButton.label:SetText("Target: " .. mobName)
  end
  if hud and hud.targetBtn and not InCombatLockdown() then
    hud.targetBtn:SetAttribute("macrotext", body)
    hud.targetBtn.label:SetText("Target " .. mobName)
  end
end

local function CreateTargetMacro(mobName)
  if InCombatLockdown() then
    pendingMacro = mobName
    Print("In combat — macro for " .. mobName .. " queued until combat ends.")
    return
  end
  ApplyMacro(mobName)
  Print("Macro 'ForeverFarm' -> /targetexact " .. mobName .. " (drag from /macro if not on a bar).")
end

local function StyleFrame(f)
  if f.SetBackdrop then
    f:SetBackdrop({
      bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
      edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
      tile = true, tileSize = 64, edgeSize = 28,
      insets = { left = 8, right = 8, top = 8, bottom = 8 },
    })
    if f.SetBackdropColor then f:SetBackdropColor(0.88, 0.80, 0.68, 1) end
    if f.SetBackdropBorderColor then
      f:SetBackdropBorderColor(1, 0.82, 0.35, 0.95)
    end
  end
end

FF.BUTTON_ICONS = {
  ["Start Farm"] = "Interface\Icons\INV_Misc_Coin_01",
  ["Macro"] = "Interface\Icons\INV_Misc_QuestionMark",
  ["Pins"] = "Interface\Icons\INV_Misc_Map_01",
  ["Route"] = "Interface\Icons\INV_Misc_Map_01",
  ["Clear map"] = "Interface\Icons\INV_Misc_Map_01",
  ["Entrance pins"] = "Interface\Icons\INV_Misc_Map_01",
  ["Farm pins"] = "Interface\Icons\INV_Misc_Map_01",
  ["Hub pins"] = "Interface\Icons\INV_Misc_Map_01",
  ["Refresh prices"] = "Interface\Icons\INV_Misc_Coin_02",
  ["Shuffle"] = "Interface\Icons\Ability_Rogue_Sprint",
}
local function GoldButton(parent, text, w, h)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w or 90, h or 22)
  b:SetText(text)
  local fs = b.GetFontString and Safe(b.GetFontString, b)
  if fs then FF.StyleText(fs, 12, FF.PARCH_RGB) end
  local icon = FF.BUTTON_ICONS[text]
  if not icon and text and text:sub(1, 6) == "Pins: " then
    icon = FF.BUTTON_ICONS["Pins"]
  end
  if not icon and text and text:sub(1, 8) == "Show all" then
    icon = "Interface\Icons\INV_Misc_Note_01"
  end
  if icon and (w or 90) >= 70 then
    local tex = b:CreateTexture(nil, "OVERLAY")
    tex:SetSize(14, 14)
    tex:SetPoint("LEFT", 7, 0)
    tex:SetTexture(icon)
    if tex.SetTexCoord then tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    if fs then
      fs:ClearAllPoints()
      fs:SetPoint("LEFT", 24, 0)
      fs:SetPoint("RIGHT", -4, 0)
      fs:SetJustifyH("CENTER")
      if fs.SetJustifyV then Safe(fs.SetJustifyV, fs, "MIDDLE") end
    end
  end
  b:SetScript("OnEnter", function(self)
    local f2 = self.GetFontString and Safe(self.GetFontString, self)
    if f2 and f2.SetTextColor then f2:SetTextColor(1, 0.82, 0, 1) end
  end)
  b:SetScript("OnLeave", function(self)
    local f2 = self.GetFontString and Safe(self.GetFontString, self)
    if f2 then FF.StyleText(f2, 12, FF.PARCH_RGB) end
  end)
  return b
end

-- v0.9.0 custom dropdown (button + simple menu frame). Avoids
-- UIDropDownMenu version/taint differences across Forever builds;
-- pcall-guarded styling, works as a plain button menu everywhere.
local function MakeDropdown(parent, x, y, w, labelFn, optionsFn, onSelect)
  local btn = GoldButton(parent, "", w, 24)
  btn:SetPoint("TOPLEFT", x, y)
  local menu = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  menu:SetWidth(w)
  menu:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -2)
  menu:SetFrameStrata("DIALOG")
  if menu.SetFrameLevel then Safe(menu.SetFrameLevel, menu, 200) end
  StyleFrame(menu)
  menu:Hide()
  menu.optionBtns = {}
  btn.menu = menu
  btn.UpdateLabel = function()
    local ok, txt = pcall(labelFn)
    btn:SetText((ok and txt or "Select") .. "  v")
  end
  btn:SetScript("OnClick", function()
    if menu:IsShown() then menu:Hide(); return end
    for _, b in ipairs(menu.optionBtns or {}) do
      b:Hide(); b:SetParent(nil)
    end
    menu.optionBtns = {}
    local ok, opts = pcall(optionsFn)
    if not ok or type(opts) ~= "table" then opts = {} end
    for i, opt in ipairs(opts) do
      local ob = GoldButton(menu, opt.label, w - 12, 22)
      ob:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 24)
      local value = opt.value
      ob:SetScript("OnClick", function()
        menu:Hide()
        onSelect(value)
        btn.UpdateLabel()
      end)
      menu.optionBtns[#menu.optionBtns + 1] = ob
    end
    menu:SetHeight(12 + #opts * 24)
    menu:Show()
  end)
  btn.UpdateLabel()
  return btn
end

local function CreateTargetButton()
  local b = CreateFrame("Button", "ForeverFarmTargetButton", UIParent,
                        "SecureActionButtonTemplate,BackdropTemplate")
  b:SetSize(200, 30)
  b:SetPoint("CENTER", UIParent, "CENTER", 0, -180)
  b:SetMovable(true); b:EnableMouse(true); b:RegisterForDrag("LeftButton")
  b:SetScript("OnDragStart", function(self) if IsShiftKeyDown() then self:StartMoving() end end)
  b:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  b:SetAttribute("type", "macro")
  b:SetAttribute("macrotext", "/targetenemy")
  StyleFrame(b)
  local label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  FF.StyleText(label, 13, FF.GOLD_RGB)
  label:SetPoint("CENTER"); label:SetText("ForeverFarm: no mob set")
  b.label = label
  b:Hide()
  return b
end

----------------------------------------------------------------------
-- Map pins (static bundled coords on the world map)
-- v0.2.1 robustness: reposition on map open / zone change / canvas
-- resize (map addons like Mapster/Leatrix rescale the canvas after we
-- would otherwise have placed pins once), parent to the real canvas,
-- counter-scale so pins stay visible at any zoom, use a texture that
-- definitely exists, and only show pins on the farm's zone map.
----------------------------------------------------------------------
local pinsFarm = nil        -- farm table pins are armed for
local SetNavTarget, ClearNavTarget  -- forward (navigation arrow below)
local pinsForce = false     -- /ffarm pins force: show on any map
local pinLastKey = nil      -- mapID|canvasW|canvasH at last refresh
-- v0.3.3 navigation state: map addons can reset the viewed map after
-- our synchronous SetMapID (the tester: Route on Burning Steppes left the
-- map on Searing Gorge, route hidden by the zone check). We retry
-- navigation at delays, verify by uiMapID, and announce drawn/failed.
local navGen = 0            -- bumped to cancel stale retries
local navState = nil        -- {farm, mapID, source, attempts, nextRetry,
                            --  done, failed, drawAnnounced}
local lastDraw = nil        -- {farm, kind, n, framesShown, reason}

local MAP_ADDONS = { "Mapster", "Leatrix_Maps", "LeatrixPlus", "ElvUI",
                     "SexyMap", "Atlas", "Questie", "GatherMate2",
                     "HandyNotes", "TomTom" }

local function IsLoaded(name)
  local fn = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
  if not fn then return false end
  local ok, loaded = pcall(fn, name)
  return ok and loaded and true or false
end

local function DetectedMapAddons()
  local found = {}
  for _, name in ipairs(MAP_ADDONS) do
    if IsLoaded(name) then found[#found + 1] = name end
  end
  return found
end

local function GetMapCanvas()
  if not WorldMapFrame then return nil end
  if WorldMapFrame.GetCanvas then
    local c = Safe(WorldMapFrame.GetCanvas, WorldMapFrame)
    if c then return c end
  end
  if WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child then
    return WorldMapFrame.ScrollContainer.Child
  end
  if _G.WorldMapDetailFrame then return _G.WorldMapDetailFrame end
  return WorldMapFrame
end

local function CurrentMapInfo()
  local mapID, mapName = nil, nil
  if WorldMapFrame then
    if WorldMapFrame.GetMapID then
      mapID = Safe(WorldMapFrame.GetMapID, WorldMapFrame)
    end
    if not mapID and type(WorldMapFrame.mapID) == "number" then
      mapID = WorldMapFrame.mapID  -- MapCanvas field on some clients
    end
  end
  if mapID and C_Map and C_Map.GetMapInfo then
    local info = Safe(C_Map.GetMapInfo, mapID)
    if type(info) == "table" then mapName = info.name end
  end
  -- Deliberately NO GetZoneText() fallback: that is the PLAYER's zone,
  -- not the viewed map. Falling back to it made ZoneMatches fail on
  -- the correct map (Burning Steppes viewed from Alterac) and hid
  -- pins/routes. Unknown viewed map -> nil -> ZoneMatches shows.
  return mapID, mapName
end

-- Normalize zone names so "Un'Goro Crater" == "Un'Goro", "Mount Hyjal"
-- == "Hyjal", etc. Data zoneIds are old Classic ids, NOT uiMapIDs, so
-- name matching is the reliable check here.
local function NormZone(z)
  if not z then return "" end
  z = z:lower()
  z = z:gsub("mount ", ""):gsub(" crater", ""):gsub("the ", "")
  z = z:gsub("[^%a]", "")
  return z
end

local function ZoneMatches(farm)
  if pinsForce then return true end
  local mapID, mapName = CurrentMapInfo()
  -- uiMapID match first: name matching breaks for dungeon farms
  -- (farm.zone "Dire Maul North" vs map "Feralas") and any zone the
  -- client names differently. farm._mapID is set when pins are armed.
  local target = farm._mapID or (navState and navState.farm == farm
                                 and navState.mapID) or farm.mapID
  if target and mapID then return mapID == target end
  if not mapName or mapName == "" then return true end  -- unknown: show
  return NormZone(mapName) == NormZone(farm._mapZone or farm.zone)
end

----------------------------------------------------------------------
-- v0.2.2: open the world map TO the farm's zone on Pins / Start Farm.
-- the tester picked a Felwood farm while elsewhere and expected the map to
-- show him where to fly; pins alone (only on the farm's zone map) did
-- not do that. Now Pins/Start Farm navigates the map for him and
-- prints flight guidance.
--
-- Bundled uiMapIDs are Classic Era values (Forever map data appears to
-- keep them, incl. new Mount Hyjal = 2482). They are NOT trusted
-- blindly: each is verified at runtime via C_Map.GetMapInfo name
-- match, and if verification fails we discover the id by scanning
-- C_Map (children of continents, then a bounded id sweep) and cache
-- the result in SavedVariables. Entries marked (?) are best-guess and
-- rely on that runtime discovery if wrong.
----------------------------------------------------------------------
local RefreshPins  -- forward declaration (defined below)
local ZONE_MAP_IDS = {
  -- Kalimdor
  ["Durotar"] = 1411, ["Mulgore"] = 1412, ["The Barrens"] = 1413,
  ["Teldrassil"] = 1438, ["Darkshore"] = 1439, ["Ashenvale"] = 1440,
  ["Thousand Needles"] = 1441, ["Stonetalon Mountains"] = 1442,
  ["Desolace"] = 1443, ["Feralas"] = 1444, ["Dustwallow Marsh"] = 1445,
  ["Tanaris"] = 1446, ["Azshara"] = 1447, ["Felwood"] = 1448,
  ["Un'Goro Crater"] = 1449, ["Moonglade"] = 1450, ["Silithus"] = 1451,
  ["Winterspring"] = 1452, ["Mount Hyjal"] = 2482,
  -- Eastern Kingdoms
  ["Alterac Mountains"] = 1416, ["Arathi Highlands"] = 1417,
  ["Badlands"] = 1418, ["Blasted Lands"] = 1419,
  ["Tirisfal Glades"] = 1420, -- (?) unverified
  ["Silverpine Forest"] = 1421,
  ["Western Plaguelands"] = 1422, -- (?) unverified, paired w/ EPL 1423
  ["Eastern Plaguelands"] = 1423, ["Hillsbrad Foothills"] = 1424,
  ["The Hinterlands"] = 1425, ["Dun Morogh"] = 1426,
  ["Searing Gorge"] = 1427, ["Burning Steppes"] = 1428,
  ["Elwynn Forest"] = 1429, ["Deadwind Pass"] = 1430,
  ["Duskwood"] = 1431, ["Loch Modan"] = 1432,
  ["Redridge Mountains"] = 1433, ["Stranglethorn Vale"] = 1434,
  ["Swamp of Sorrows"] = 1435,
  ["Westfall"] = 1436, -- (?) unverified
  ["Wetlands"] = 1437, -- (?) unverified
  -- Dungeon farms: open the entrance zone's map instead
  ["Dire Maul North"] = 1444, ["Dire Maul East"] = 1444, -- Feralas
  ["Maraudon"] = 1443,                                    -- Desolace
  ["Blackrock Depths"] = 1427,                            -- Searing Gorge
  ["Uldaman"] = 1418,                                     -- Badlands
  ["Zul'Farrak"] = 1446,                                  -- Tanaris
  ["Lower Blackrock Spire"] = 1427,                       -- Searing Gorge
  ["Stratholme"] = 1423,                                  -- EPL
  ["Scholomance"] = 1422,                                 -- WPL (?)
  ["The Stockades"] = 1429,                               -- Elwynn/Stormwind
  ["Sunken Temple"] = 1435,                               -- Swamp of Sorrows
  ["Shadowfang Keep"] = 1421,                             -- Silverpine
  ["Scarlet Monastery"] = 1420,                           -- Tirisfal (?)
}
-- Display zone for dungeon farms (entrance zone) + nearest Alliance
-- flight point. Coords are Classic values, approximate.
local ZONE_GUIDE = {
  ["Felwood"] = { fly = "Talonbranch Glade (Alliance FP)", x = 62.5, y = 24.2 },
  ["Winterspring"] = { fly = "Everlook (neutral FP)", x = 62.3, y = 36.6 },
  ["Un'Goro Crater"] = { fly = "no FP in Un'Goro - fly Gadgetzan, Tanaris, ride SW in", x = 51.4, y = 28.9, flyZone = "Tanaris" },
  ["Silithus"] = { fly = "Cenarion Hold (neutral FP)", x = 50.9, y = 34.4 },
  ["Tanaris"] = { fly = "Gadgetzan (neutral FP)", x = 51.4, y = 28.9 },
  ["Azshara"] = { fly = "Talrendis Point (Alliance FP)", x = 11.9, y = 77.5 },
  ["Mount Hyjal"] = { fly = "new Forever zone - FP unknown, check map" },
  ["Eastern Plaguelands"] = { fly = "Light's Hope Chapel (neutral FP)", x = 81.6, y = 59.0 },
  ["Western Plaguelands"] = { fly = "Chillwind Camp (Alliance FP)", x = 42.9, y = 84.3 },
  ["Burning Steppes"] = { fly = "Morgan's Vigil (Alliance FP)", x = 84.4, y = 68.3 },
  ["Searing Gorge"] = { fly = "Thorium Point (Alliance FP)", x = 37.9, y = 30.4 },
  ["Blasted Lands"] = { fly = "Nethergarde Keep (Alliance FP)", x = 65.6, y = 24.2 },
  ["Dire Maul North"] = { fly = "Feathermoon Stronghold, Feralas (Alliance FP); DM entrance NE Feralas", x = 30.7, y = 43.2, flyZone = "Feralas", mapZone = "Feralas" },
  ["Dire Maul East"] = { fly = "Feathermoon Stronghold, Feralas (Alliance FP); DM entrance NE Feralas", x = 30.7, y = 43.2, flyZone = "Feralas", mapZone = "Feralas" },
  ["Maraudon"] = { fly = "Nijel's Point, Desolace (Alliance FP)", x = 64.7, y = 10.6, flyZone = "Desolace", mapZone = "Desolace" },
  ["Blackrock Depths"] = { fly = "Thorium Point, Searing Gorge (Alliance FP); BRD inside Blackrock Mountain", x = 37.9, y = 30.4, flyZone = "Searing Gorge", mapZone = "Searing Gorge" },
  ["Uldaman"] = { fly = "Thelsamar, Loch Modan (Alliance FP); Uldaman in W Badlands", x = 33.9, y = 50.9, flyZone = "Loch Modan", mapZone = "Badlands" },
  ["Zul'Farrak"] = { fly = "Gadgetzan, Tanaris (neutral FP); ZF NW Tanaris", x = 51.4, y = 28.9, flyZone = "Tanaris", mapZone = "Tanaris" },
  ["Lower Blackrock Spire"] = { fly = "Thorium Point, Searing Gorge (Alliance FP); LBRS inside Blackrock Mountain", x = 37.9, y = 30.4, flyZone = "Searing Gorge", mapZone = "Searing Gorge" },
  ["Stratholme"] = { fly = "Light's Hope Chapel, EPL (neutral FP); Stratholme N EPL", x = 81.6, y = 59.0, flyZone = "Eastern Plaguelands", mapZone = "Eastern Plaguelands" },
  ["Scholomance"] = { fly = "Chillwind Camp, WPL (Alliance FP); Scholomance on Caer Darrow island", x = 42.9, y = 84.3, flyZone = "Western Plaguelands", mapZone = "Western Plaguelands" },
  ["The Stockades"] = { fly = "Stormwind City (Alliance capital); Stockades by the canals", mapZone = "Elwynn Forest" },
  ["Sunken Temple"] = { fly = "Nethergarde Keep, Blasted Lands (Alliance FP) or Stonard; temple in Swamp of Sorrows", x = 65.6, y = 24.2, flyZone = "Blasted Lands", mapZone = "Swamp of Sorrows" },
  ["Shadowfang Keep"] = { fly = "Southshore, Hillsbrad (Alliance FP); SFK in S Silverpine", mapZone = "Silverpine Forest" },
  ["Scarlet Monastery"] = { fly = "Southshore, Hillsbrad (Alliance FP); SM in NE Tirisfal", mapZone = "Tirisfal Glades" },
}

local function MapInfoName(mapID)
  if not mapID or not C_Map or not C_Map.GetMapInfo then return nil end
  local info = Safe(C_Map.GetMapInfo, mapID)
  if type(info) == "table" then return info.name, info.mapType end
  return nil
end

-- Resolve a zone name to a uiMapID we have verified against the
-- client. Returns mapID, source ("cache"|"bundled"|"discovered").
-- v0.3.3: farm (optional) unifies the route path with the farm path -
-- routes carry a bundled mapID (e.g. Burning Steppes 1428) which is
-- verified by name and preferred; a poisoned cache entry (wrong id
-- saved earlier) is no longer trusted when C_Map can check it.
local function ResolveMapID(zone, farm)
  if not zone then return nil end
  local guide = ZONE_GUIDE[zone]
  local mapZone = (guide and guide.mapZone) or zone
  local key = NormZone(mapZone)
  if farm and farm.mapID then
    local name = MapInfoName(farm.mapID)
    if not name and not (C_Map and C_Map.GetMapInfo) then
      return farm.mapID, "route data (unverified)"
    end
    if name and NormZone(name) == key then
      if db then db.mapIDs = db.mapIDs or {}; db.mapIDs[key] = farm.mapID end
      return farm.mapID, "route data (verified)"
    end
    -- route mapID disagrees with client: fall through to zone lookup
  end
  if db and db.mapIDs and db.mapIDs[key] then
    local name = MapInfoName(db.mapIDs[key])
    if name and NormZone(name) == key then
      return db.mapIDs[key], "cache (verified)"
    end
    if not name and not (C_Map and C_Map.GetMapInfo) then
      return db.mapIDs[key], "cache (unverified)"
    end
    db.mapIDs[key] = nil  -- poisoned/wrong cache entry: drop it
  end
  local bundled = ZONE_MAP_IDS[zone] or ZONE_MAP_IDS[mapZone]
  if bundled then
    local name = MapInfoName(bundled)
    if not name then return bundled, "bundled (unverified)" end
    if NormZone(name) == key then
      if db then db.mapIDs = db.mapIDs or {}; db.mapIDs[key] = bundled end
      return bundled, "bundled (verified)"
    end
    -- bundled id is wrong on this client: fall through to discovery
  end
  if C_Map and C_Map.GetMapInfo then
    local found = nil
    -- 1) children of known continent/world maps (cheap, authoritative)
    if C_Map.GetMapChildrenInfo then
      for _, parent in ipairs({ 1414, 1415, 947, 1464, 1463 }) do
        local kids = Safe(C_Map.GetMapChildrenInfo, parent, nil, true)
        if type(kids) == "table" then
          for _, k in ipairs(kids) do
            if type(k) == "table" and k.mapID and k.name
               and NormZone(k.name) == key then found = k.mapID break end
          end
        end
        if found then break end
      end
    end
    -- 2) bounded sweep as last resort (zone maps are mapType 3)
    if not found then
      for id = 1, 3000 do
        local name, mapType = MapInfoName(id)
        if name and NormZone(name) == key and (mapType == 3 or mapType == nil) then
          found = id break
        end
      end
    end
    if found then
      if db then db.mapIDs = db.mapIDs or {}; db.mapIDs[key] = found end
      return found, "discovered via C_Map"
    end
  end
  return bundled, bundled and "bundled (name mismatch!)" or nil
end

-- Open the world map and navigate it to mapID. pcall chain, most
-- modern first. Returns true if the map ended up on the target.
local function OpenMapTo(mapID)
  if not WorldMapFrame then return false end
  local function OnTarget()
    if not WorldMapFrame:IsShown() then return false end
    if not mapID then return true end
    local cur = CurrentMapInfo()
    return cur == mapID or cur == nil  -- nil: id unreadable on client
  end
  if mapID and C_Map and C_Map.OpenWorldMap then
    Safe(C_Map.OpenWorldMap, mapID)
    if OnTarget() then return true end
  end
  if not WorldMapFrame:IsShown() then
    if ShowUIPanel then Safe(ShowUIPanel, WorldMapFrame) end
    if not WorldMapFrame:IsShown() and ToggleWorldMap then Safe(ToggleWorldMap) end
    if not WorldMapFrame:IsShown() and WorldMapFrame.Show then
      Safe(WorldMapFrame.Show, WorldMapFrame)
    end
  end
  if mapID then
    if WorldMapFrame.SetMapID then Safe(WorldMapFrame.SetMapID, WorldMapFrame, mapID) end
    if not OnTarget() and _G.SetMapByID then Safe(_G.SetMapByID, mapID) end
  end
  return OnTarget()
end

local function SpawnCenter(farm)
  if not farm.coords or #farm.coords == 0 then return nil end
  local sx, sy = 0, 0
  for _, c in ipairs(farm.coords) do sx = sx + c[1]; sy = sy + c[2] end
  return sx / #farm.coords, sy / #farm.coords
end

-- Chat guidance: where the farm is, /way line, nearest Alliance FP.

----------------------------------------------------------------------
-- v0.4.0 travel planner: fastest route to an armed farm in another
-- zone over the Alliance graph (ForeverFarmTravel.lua): gryphons, boats
-- (avg wait+ride), Deeprun Tram, plus dynamic hearthstone edge
-- (bind location + cooldown) and mage portals. Estimates labeled.
-- Zeppelins are Horde-only and not routed. Display/recommendation
-- only - no movement automation.
----------------------------------------------------------------------
local function HearthInfo()
  local bind = GetBindLocation and Safe(GetBindLocation) or nil
  local node = bind and ForeverFarmTravel and ForeverFarmTravel.bindNodes[bind]
  local ready, cdLeft = true, 0
  local cdFn = (C_Item and C_Item.GetItemCooldown) or GetItemCooldown
  if cdFn then
    local start, duration = Safe(cdFn, 6948)
    if start and duration and duration > 0 and start > 0 then
      cdLeft = start + duration - (GetTime and GetTime() or 0)
      if cdLeft > 0 then ready = false else cdLeft = 0 end
    end
  end
  return bind, node, ready, cdLeft
end

local function TravelPlan(farm, allowInstant)
  if not ForeverFarmTravel or not farm then return nil end
  local destNode = ForeverFarmTravel.destByZone[farm.zone]
  if not destNode then return nil end
  local curZone = (GetRealZoneText and Safe(GetRealZoneText))
                  or (GetZoneText and Safe(GetZoneText))
  if not curZone or curZone == farm.zone then return nil end
  local destInfo = ForeverFarmTravel.nodes[destNode]
  if destInfo and destInfo.zone == curZone then return nil end
  -- adjacency
  local adj = {}
  local function addEdge(a, b, mins, mode)
    adj[a] = adj[a] or {}; adj[b] = adj[b] or {}
    adj[a][#adj[a] + 1] = { to = b, mins = mins, mode = mode }
    adj[b][#adj[b] + 1] = { to = a, mins = mins, mode = mode }
  end
  for _, e in ipairs(ForeverFarmTravel.edges) do addEdge(e[1], e[2], e[3], e[4]) end
  -- start costs: ride to nodes in current zone
  local dist, prev, startLeg = {}, {}, {}
  local playerMapID = C_Map and C_Map.GetBestMapForUnit
                      and Safe(C_Map.GetBestMapForUnit, "player")
  local px, py = nil, nil
  if playerMapID and C_Map.GetPlayerMapPosition then
    local pos = Safe(C_Map.GetPlayerMapPosition, playerMapID, "player")
    -- Returns Vector2DMixin (wiki): prefer GetXY(), fall back to .x/.y.
    if pos and pos.GetXY then
      local gx, gy = Safe(pos.GetXY, pos)
      if gx and not IsSecret(gx) then px, py = gx, gy end
    elseif type(pos) == "table" and pos.x and not IsSecret(pos.x) then
      px, py = pos.x, pos.y
    end
  end
  local function seed(node, cost, leg)
    if not dist[node] or cost < dist[node] then
      dist[node] = cost; startLeg[node] = leg; prev[node] = nil
    end
  end
  local seeded = false
  for name, info in pairs(ForeverFarmTravel.nodes) do
    if info.zone == curZone then
      local mins = 3
      if px then
        local dx, dy = (info.x / 100 - px) * 3000, (info.y / 100 - py) * 2000
        mins = math.max(0.5, math.sqrt(dx * dx + dy * dy) / 12 / 60)
      end
      seed(name, mins, { mode = "ride", to = name, mins = mins })
      seeded = true
    end
  end
  if not seeded then
    local near = ForeverFarmTravel.destByZone[curZone]
    if near then seed(near, 5, { mode = "ride", to = near, mins = 5 }) end
  end
  local bind, bindNode, hearthReady, cdLeft = HearthInfo()
  if allowInstant and bindNode and hearthReady then
    seed(bindNode, 0.2, { mode = "hearth", to = bindNode, mins = 0.2,
                          bind = bind })
  end
  if allowInstant and CharClass() == "MAGE" then
    for _, city in ipairs({ "Stormwind", "Ironforge", "Darnassus", "Theramore" }) do
      seed(city, 0.5, { mode = "portal", to = city, mins = 0.5 })
    end
  end
  -- Dijkstra (small graph)
  local done = {}
  while true do
    local u, best = nil, nil
    for node, d in pairs(dist) do
      if not done[node] and (not best or d < best) then u, best = node, d end
    end
    if not u then break end
    done[u] = true
    if u == destNode then break end
    for _, e in ipairs(adj[u] or {}) do
      local nd = best + e.mins
      if not dist[e.to] or nd < dist[e.to] then
        dist[e.to] = nd
        prev[e.to] = { from = u, mode = e.mode, mins = e.mins }
      end
    end
  end
  if not dist[destNode] then return nil end
  local legs, node = {}, destNode
  while prev[node] do
    table.insert(legs, 1, { mode = prev[node].mode, from = prev[node].from,
                             to = node, mins = prev[node].mins })
    node = prev[node].from
  end
  if startLeg[node] then table.insert(legs, 1, startLeg[node]) end
  return { legs = legs, totalMin = dist[destNode], destNode = destNode,
           bind = bind, hearthReady = hearthReady, cdLeft = cdLeft,
           curZone = curZone }
end

local function TravelPlanText(farm)
  local best = TravelPlan(farm, true)
  if not best then return nil end
  local function describe(plan)
    local parts = {}
    for _, leg in ipairs(plan.legs) do
      if leg.mode == "hearth" then
        parts[#parts + 1] = "Hearth to " .. leg.to .. " (ready)"
      elseif leg.mode == "portal" then
        parts[#parts + 1] = "Portal to " .. leg.to
      elseif leg.mode == "ride" then
        parts[#parts + 1] = "Ride to " .. leg.to
      elseif leg.mode == "boat" then
        parts[#parts + 1] = "boat to " .. leg.to
      elseif leg.mode == "Deeprun Tram" then
        parts[#parts + 1] = "Deeprun Tram to " .. leg.to
      else
        parts[#parts + 1] = "gryphon to " .. leg.to
      end
    end
    -- compress consecutive gryphons
    return table.concat(parts, " -> ") ..
           string.format(" ~%.0f min", plan.totalMin)
  end
  local lines = { "Travel (est): " .. describe(best) }
  local alt = TravelPlan(farm, false)
  if alt and alt.totalMin > best.totalMin + 1 then
    lines[#lines + 1] = "  Without hearth/portal: " .. describe(alt)
  elseif not best.hearthReady and best.bind then
    lines[#lines + 1] = string.format(
      "  Hearthstone to %s on cooldown (~%.0f min left)",
      best.bind, best.cdLeft / 60)
  end
  if db and db.knownTaxi and next(db.knownTaxi)
     and not db.knownTaxi[best.destNode] then
    lines[#lines + 1] = "  Note: " .. best.destNode ..
      " flight point not in known list - you may need to discover it."
  end
  return lines, best
end

local function PrintFarmGuidance(farm)
  if farm.waypoints and #farm.waypoints > 0 then
    local wp = farm.waypoints[1]
    Print(farm.name .. " (" .. farm.nodes .. " spawn points, ~" ..
          farm.loopMin .. " min loop, ~" .. farm.expHarvests ..
          " expected harvests/pass, est. " .. farm.gph .. "g/hr).")
    Print(string.format("  Loop start (waypoint 1): /way %s %.1f %.1f %s",
      farm.zone, wp[1], wp[2], farm.name))
    if farm.fp then Print("  Fly: " .. farm.fp) end
    local travelLines = TravelPlanText(farm)
    if travelLines then
      for _, l in ipairs(travelLines) do Print("  " .. l) end
    end
    return
  end
  local guide = ZONE_GUIDE[farm.zone]
  local cx, cy = SpawnCenter(farm)
  local where = farm.zone
  if guide and guide.mapZone then where = farm.zone .. " (entrance: " .. guide.mapZone .. ")" end
  Print(farm.name .. " is in " .. where .. ".")
  if cx then
    Print(string.format("  Spawn cluster center ~%.1f, %.1f  ->  /way %s %.1f %.1f %s",
      cx, cy, farm.zone, cx, cy, farm.name))
  end
  local travelLines = TravelPlanText(farm)
  if travelLines then
    for _, l in ipairs(travelLines) do Print("  " .. l) end
  end
  if guide and guide.fly then
    local line = "  Fly: " .. guide.fly
    if guide.x then
      line = line .. string.format(" (%.1f, %.1f%s)", guide.x, guide.y,
        guide.flyZone and (" in " .. guide.flyZone) or "")
    end
    Print(line)
  end
end

-- Open map to the farm's zone + guidance. Used by Pins and Start Farm.
-- v0.3.3: navigation is retried at 0.1/0.3/0.6/1.2s and verified by
-- uiMapID, because a map addon (or the client itself) can reset the
-- viewed map right after our synchronous SetMapID - that left the tester
-- staring at Searing Gorge with the Burning Steppes route hidden by
-- the zone check and no explanation. Success/failure is announced in
-- chat; if navigation ultimately fails, pins/route stay armed and
-- draw automatically when he opens the right zone manually.
local NAV_DELAYS = { 0.1, 0.3, 0.6, 1.2 }

local function NavOnTarget(mapID)
  if not WorldMapFrame or not WorldMapFrame:IsShown() then return false end
  if not mapID then return true end
  local cur = CurrentMapInfo()
  return cur == mapID or cur == nil  -- nil: id unreadable on client
end

local function TryNavigate(gen, final)
  local st = navState
  if not st or gen ~= navGen or st.done then return end
  st.attempts = st.attempts + 1
  OpenMapTo(st.mapID)
  if NavOnTarget(st.mapID) then
    st.done = true
    pinLastKey = nil
    RefreshPins(true)  -- announces "Route drawn: ..." once
    return
  end
  if final then
    st.done = true
    st.failed = true
    local curID, curName = CurrentMapInfo()
    -- Chat-spam fix (the tester): zone warnings are silent by default.
    -- One hint the first time EVER, then info lives in pins debug.
    -- Traveling/browsing other zone maps must not re-print this.
    if db and not db.pinHintSeen then
      db.pinHintSeen = true
      local what = (st.farm.waypoints and "Route" or "Pins")
      Print(what .. " armed for " .. st.farm.zone ..
            " - open that zone's map and they appear automatically" ..
            " (this hint prints once; /ffarm pins debug for details).")
    end
    RefreshPins(false)
  end
end

local function OpenMapToFarm(farm)
  local mapID, source = ResolveMapID(farm.zone, farm)
  farm._mapID, farm._mapSource = mapID, source
  local guide = ZONE_GUIDE[farm.zone]
  farm._mapZone = (guide and guide.mapZone) or farm.zone
  navGen = navGen + 1
  local gen = navGen
  navState = { farm = farm, mapID = mapID, source = source,
               attempts = 0, done = false, failed = false,
               drawAnnounced = false, nextRetry = nil }
  PrintFarmGuidance(farm)
  if not mapID then
    navState.done = true
    OpenMapTo(nil)
    Print("  No uiMapID known for " .. farm.zone ..
          " - map opened, navigate there manually; pins will appear.")
    RefreshPins(false)
    return false
  end
  TryNavigate(gen, false)
  if navState.done then return true end
  if C_Timer and C_Timer.After then
    for i, d in ipairs(NAV_DELAYS) do
      local final = (i == #NAV_DELAYS)
      Safe(C_Timer.After, d, function() TryNavigate(gen, final) end)
    end
  elseif GetTime then
    -- No C_Timer: the pin watcher drives retries off nextRetry.
    navState.nextRetry = GetTime() + NAV_DELAYS[1]
    navState.retryIdx = 1
  else
    TryNavigate(gen, true)
  end
  return false
end

local function GetHBDPins()
  if not LibStub then return nil end
  local ok, lib = pcall(LibStub, "HereBeDragons-Pins-2.0", true)
  if ok then return lib end
  return nil
end

-- v0.3.2 pin sizes (the tester: 16px skulls too big/bothersome; Questie-like
-- small clean dots). Setting: db.settings.pinSize small|medium|large,
-- default small. Returns mob pin, waypoint marker, node dot diameters.
local function PinSizes()
  local v = db and db.settings and db.settings.pinSize
  if v == "medium" then return 11, 15, 5 end
  if v == "large" then return 14, 17, 6 end
  return 8, 13, 4  -- small (default): dots stay dots, not blocks
end

-- v0.3.4 icons: true round dots from a bundled grayscale TGA
-- (Media/dot.tga: white fill, dark outline ring, soft alpha edge).
-- Vertex color tints it softer gold (mob/waypoint) or green (nodes).
-- Replaces the bright yellow WHITE8X8 squares the tester disliked, and
-- avoids circle masks (TempPortraitAlphaMask may not exist on
-- Forever; a missing mask texture can render dots invisible).
local DOT_TEX = "Interface\\AddOns\\ForeverFarm\\Media\\dot"
local PIN_R, PIN_G, PIN_B, PIN_A = 0.92, 0.72, 0.28, 0.92  -- softer gold

local function MakePin(i)
  local size = PinSizes()
  local p = pinFrames[i]
  if p then p:SetSize(size, size); return p end
  p = CreateFrame("Frame", nil, UIParent)
  p:SetSize(size, size)
  local dot = p:CreateTexture(nil, "ARTWORK")
  dot:SetAllPoints()
  dot:SetTexture(DOT_TEX)
  dot:SetVertexColor(PIN_R, PIN_G, PIN_B, PIN_A)
  p.dot = dot
  pinFrames[i] = p
  return p
end

local function HideAllPins()
  local hbd = GetHBDPins()
  if hbd and hbd.RemoveAllWorldMapIcons then
    Safe(hbd.RemoveAllWorldMapIcons, hbd, ADDON)
  end
  for _, p in ipairs(pinFrames) do p:Hide() end
  HideRouteFrames()
end

local clearMapBtn = nil  -- small "Clear map" button on the world map
local UpdateClearMapButton  -- forward

local function ClearPins()
  chainNav = nil  -- manual clear stops chain auto-advance
  if ClearNavTarget then ClearNavTarget() end
  navGen = navGen + 1
  navState = nil
  HideAllPins()
  pinsEnabledFor = nil
  pinsFarm = nil
  pinsForce = false
  pinLastKey = nil
  if UpdateClearMapButton then UpdateClearMapButton() end
end

-- v0.3.4 (the tester): one obvious way to wipe everything ForeverFarm drew.
-- Clears mob pins, route line/markers and node dots and disarms the
-- farm/route display. A running session is NOT touched.
local function ClearMap()
  if pinsFarm or navState or chainNav then
    ClearPins()  -- also stops quest-chain auto-advance
    Print("Map cleared - pins/route removed." ..
          (session and " Session still running." or ""))
  else
    HideAllPins()
    Print("Nothing on the map to clear.")
  end
  if UpdateClearMapButton then UpdateClearMapButton() end
end

UpdateClearMapButton = function()
  if not WorldMapFrame then return end
  if not clearMapBtn then
    clearMapBtn = GoldButton(WorldMapFrame, "Clear map", 96, 22)
    clearMapBtn:SetPoint("TOPRIGHT", WorldMapFrame, "TOPRIGHT", -140, -8)
    clearMapBtn:SetFrameStrata("DIALOG")
    clearMapBtn:SetFrameLevel(200)
    clearMapBtn:SetScript("OnClick", function() ClearMap() end)
    clearMapBtn:Hide()
  end
  if pinsFarm then clearMapBtn:Show() else clearMapBtn:Hide() end
end


----------------------------------------------------------------------
-- v0.3.0 gathering routes: line + numbered waypoints on the map.
-- Individual node dots are a settings toggle, DEFAULT OFF (the tester:
-- they'd flood the map and hide actual nodes).
----------------------------------------------------------------------
local function MakeRouteFrame(i)
  local f = routeFrames[i]
  if f then return f end
  f = CreateFrame("Frame", nil, UIParent)
  f:SetSize(13, 13)
  -- Round dot for waypoints/node dots...
  local dot = f:CreateTexture(nil, "ARTWORK")
  dot:SetAllPoints()
  dot:SetTexture(DOT_TEX)
  dot:SetVertexColor(PIN_R, PIN_G, PIN_B, PIN_A)
  f.dot = dot
  -- ...and a plain bar texture for route segments (a stretched
  -- circle would render as an ellipse, so segments use WHITE8X8).
  local bar = f:CreateTexture(nil, "ARTWORK")
  bar:SetAllPoints()
  bar:SetTexture("Interface\\Buttons\\WHITE8X8")
  bar:SetVertexColor(PIN_R, PIN_G, PIN_B, 0.8)
  bar:Hide()
  f.bar = bar
  local arrow = f:CreateTexture(nil, "OVERLAY")
  arrow:SetAllPoints()
  arrow:SetTexture("Interface\\AddOns\\ForeverFarm\\Media\\arrow")
  arrow:SetVertexColor(PIN_R, PIN_G, PIN_B, 0.95)
  arrow:Hide()
  f.arrow = arrow
  local label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  label:SetPoint("CENTER")
  f.label = label
  -- line segment (modern Line widget when available)
  if f.CreateLine then
    local ln = f:CreateLine(nil, "ARTWORK")
    if ln then
      ln:SetThickness(2.5)
      if ln.SetColorTexture then ln:SetColorTexture(PIN_R, PIN_G, PIN_B, 0.8) end
      f.line = ln
    end
  end
  routeFrames[i] = f
  return f
end

HideRouteFrames = function()
  for _, f in ipairs(routeFrames) do
    f:Hide()
    if f.line then f.line:Hide() end
  end
end

-- Draw route for farm on canvas. Returns waypoint count drawn.
local function DrawRoute(farm, canvas, w, h, level, scale)
  local _, wpSize, nodeSize = PinSizes()
  local wps = farm.waypoints or {}
  local idx = 0
  local function place(x, y, size, text, r, g, b, a, levelOff)
    idx = idx + 1
    local f = MakeRouteFrame(idx)
    f:SetParent(canvas)
    f:SetFrameStrata("HIGH")
    f:SetFrameLevel(level + (levelOff or 0))
    f:SetScale(scale)
    f:SetSize(size, size)
    f:ClearAllPoints()
    f:SetPoint("CENTER", canvas, "TOPLEFT", (x / 100) * w, -(y / 100) * h)
    f.dot:ClearAllPoints()
    f.dot:SetAllPoints()
    if f.dot.SetRotation then Safe(f.dot.SetRotation, f.dot, 0) end
    f.dot:SetVertexColor(r, g, b, a)
    f.dot:Show()
    if f.bar then f.bar:Hide() end
    if f.arrow then f.arrow:Hide() end
    f.label:SetText(text or "")
    if text and f.label.GetFont and f.label.SetFont then
      local fontPath = f.label:GetFont()
      if fontPath then
        Safe(f.label.SetFont, f.label, fontPath,
          size >= 16 and 10 or 8, "OUTLINE")
      end
    end
    if f.line then f.line:Hide() end
    f:Show()
    return f
  end
  -- node dots first (under line), only if toggle on
  if db and db.settings and db.settings.routeNodes then
    for _, c in ipairs(farm.coords or {}) do
      place(c[1], c[2], nodeSize, nil, 0.45, 0.8, 0.45, 0.6, 0)
    end
  end
  -- Line segments connecting waypoints in order (closed loop).
  -- v0.3.3 double-draw: modern Line widget AND a rotated texture bar
  -- per segment. the tester's route rendered nothing on the correct map;
  -- if either path is broken/subpixel on Forever, the other shows.
  -- (Old fallback also called Frame:SetRotation, which does not
  -- exist - rotation is a Texture method.)
  local atan2 = math.atan2 or math.atan
  -- v0.5.4: draw the terrain-followable path polyline (node-density
  -- corridors), not straight waypoint-to-waypoint lines.
  local segs = (farm.path and #farm.path > 1) and farm.path or wps
  for i, wp in ipairs(segs) do
    local nxt = segs[(i % #segs) + 1]
    if #segs > 1 and nxt then
      local thick = 2.5 * scale  -- constant on-screen width
      if thick < 1.5 then thick = 1.5 elseif thick > 8 then thick = 8 end
      -- (a) Line widget on a canvas-sized frame
      idx = idx + 1
      local f = MakeRouteFrame(idx)
      f:SetParent(canvas)
      f:SetFrameStrata("HIGH")
      f:SetFrameLevel(level + 1)  -- lines above node dots, below markers
      f:SetScale(1)
      f:ClearAllPoints()
      f:SetPoint("TOPLEFT", canvas, "TOPLEFT", 0, 0)
      f:SetSize(math.max(w, 1), math.max(h, 1))
      f.dot:Hide()
      if f.bar then f.bar:Hide() end
      if f.arrow then f.arrow:Hide() end
      f.label:SetText("")
      if f.line and f.line.SetStartPoint and f.line.SetEndPoint then
        -- Line points are relative to the line's parent frame (f = canvas-sized)
        Safe(f.line.SetStartPoint, f.line, "TOPLEFT", (wp[1] / 100) * w, -(wp[2] / 100) * h)
        Safe(f.line.SetEndPoint, f.line, "TOPLEFT", (nxt[1] / 100) * w, -(nxt[2] / 100) * h)
        if f.line.SetThickness then Safe(f.line.SetThickness, f.line, thick) end
        if f.line.SetColorTexture then
          Safe(f.line.SetColorTexture, f.line, PIN_R, PIN_G, PIN_B, 0.85)
        end
        f.line:Show()
      end
      f:Show()
      -- (b) Rotated texture bar between the same two waypoints
      idx = idx + 1
      local g = MakeRouteFrame(idx)
      g:SetParent(canvas)
      g:SetFrameStrata("HIGH")
      g:SetFrameLevel(level + 1)
      g:SetScale(1)
      local dx = ((nxt[1] - wp[1]) / 100) * w
      local dy = -((nxt[2] - wp[2]) / 100) * h  -- screen-space (y down)
      local len = math.sqrt(dx * dx + dy * dy)
      g:SetSize(math.max(len, 1), thick)
      g:ClearAllPoints()
      g:SetPoint("CENTER", canvas, "TOPLEFT",
        ((wp[1] + nxt[1]) / 200) * w, -((wp[2] + nxt[2]) / 200) * h)
      g.dot:Hide()
      if g.arrow then g.arrow:Hide() end
      if g.bar then
        g.bar:ClearAllPoints()
        g.bar:SetAllPoints()
        g.bar:SetVertexColor(PIN_R, PIN_G, PIN_B, 0.8)
        if g.bar.SetRotation and atan2 then
          -- Texture rotation is counter-clockwise in y-up space;
          -- dy here is y-down, hence atan2(-dy, dx).
          Safe(g.bar.SetRotation, g.bar, atan2(-dy, dx))
        end
        g.bar:Show()
      end
      g.label:SetText("")
      if g.line then g.line:Hide() end
      g:Show()
    end
  end
  -- direction arrows along the path (every ~1/14 of loop length)
  if farm.path and #farm.path > 2 and atan2 then
    local total, acc, nextAt = 0, 0, 0
    for i, wp in ipairs(segs) do
      local nxt = segs[(i % #segs) + 1]
      total = total + math.sqrt((nxt[1]-wp[1])^2 + (nxt[2]-wp[2])^2)
    end
    nextAt = total / 28
    for i, wp in ipairs(segs) do
      local nxt = segs[(i % #segs) + 1]
      local dx, dy = nxt[1]-wp[1], nxt[2]-wp[2]
      local len = math.sqrt(dx*dx + dy*dy)
      acc = acc + len
      if acc >= nextAt and len > 0.5 then
        nextAt = acc + total / 14
        idx = idx + 1
        local f = MakeRouteFrame(idx)
        f:SetParent(canvas); f:SetFrameStrata("HIGH")
        f:SetFrameLevel(level + 1); f:SetScale(scale)
        f:SetSize(14, 14); f:ClearAllPoints()
        f:SetPoint("CENTER", canvas, "TOPLEFT",
          (((wp[1]+nxt[1])/2) / 100) * w, -(((wp[2]+nxt[2])/2) / 100) * h)
        f.dot:Hide(); if f.bar then f.bar:Hide() end
        if f.line then f.line:Hide() end
        f.label:SetText("")
        if f.arrow then
          f.arrow:ClearAllPoints(); f.arrow:SetAllPoints()
          -- arrow.tga points up; rotate to segment direction
          if f.arrow.SetRotation then
            Safe(f.arrow.SetRotation, f.arrow, atan2(-dx, -dy))
          end
          f.arrow:Show()
        end
        f:Show()
      end
    end
  end
  -- numbered waypoint markers on top
  for i, wp in ipairs(wps) do
    place(wp[1], wp[2], wpSize, "|cff1a1206" .. i .. "|r", PIN_R, PIN_G, PIN_B, PIN_A, 2)
  end
  for i = idx + 1, #routeFrames do
    routeFrames[i]:Hide()
    if routeFrames[i].line then routeFrames[i].line:Hide() end
  end
  return #wps
end

-- (Re)position pins for pinsFarm against the CURRENT map state.
-- Safe to call repeatedly; called on map open, zone change, resize.
RefreshPins = function(announce)
  if not pinsFarm then return end
  local farm = pinsFarm
  local canvas = GetMapCanvas()
  if not canvas then
    if announce then Print("World map not available yet — open the map once, then /ffarm pins.") end
    return
  end
  local mapID, mapName = CurrentMapInfo()
  local w, h = canvas:GetWidth() or 0, canvas:GetHeight() or 0
  pinLastKey = tostring(mapID) .. "|" .. math.floor(w) .. "x" .. math.floor(h)

  if not ZoneMatches(farm) then
    HideAllPins()
    lastDraw = { farm = farm.name, kind = farm.waypoints and "route" or "pins",
                 n = 0, framesShown = 0,
                 reason = "wrong map: viewing " .. tostring(mapName) ..
                          " (id " .. tostring(mapID) .. "), target " ..
                          tostring(farm._mapZone or farm.zone) ..
                          " (id " .. tostring(farm._mapID or farm.mapID) .. ")" }
    -- While navigation retries are pending, stay quiet: TryNavigate
    -- announces success or the explicit failure reason itself.
    -- Silent while traveling/browsing other maps (the tester flagged
    -- repeats per zone change). One hint first time EVER only;
    -- lastDraw above carries the detail for /ffarm pins debug.
    local navPending = navState and navState.farm == farm
                       and not navState.done
    if not navPending and db and not db.pinHintSeen then
      db.pinHintSeen = true
      Print("Pins armed for " .. farm.name .. " in " .. farm.zone ..
            " - open that zone's map and pins appear automatically" ..
            " (this hint prints once; /ffarm pins force to show here).")
    end
    return
  end
  -- NOTE: do not reset the once-ever hint here; resetting on the
  -- correct zone made the warning re-print on every later zone change.

  -- Gathering route: line + numbered waypoints (node dots toggle, off
  -- by default). Manual canvas so line/markers align; map addons that
  -- rescale the canvas are handled by the watcher repositioning.
  if farm.waypoints and #farm.waypoints > 0 then
    HideAllPins()
    local level = (canvas.GetFrameLevel and canvas:GetFrameLevel() or 1) + 100
    local scale = 1
    if canvas.GetEffectiveScale and WorldMapFrame.GetEffectiveScale then
      local cs, ws = canvas:GetEffectiveScale(), WorldMapFrame:GetEffectiveScale()
      if cs and ws and cs > 0 then scale = ws / cs end
      if scale < 0.4 then scale = 0.4 elseif scale > 4 then scale = 4 end
    end
    local n = DrawRoute(farm, canvas, w, h, level, scale)
    local shownN = 0
    for _, f in ipairs(routeFrames) do if f:IsShown() then shownN = shownN + 1 end end
    lastDraw = { farm = farm.name, kind = "route", n = n,
                 framesShown = shownN,
                 reason = shownN > 0 and "drawn" or "DrawRoute ran but 0 frames shown" }
    local nav = navState and navState.farm == farm and navState or nil
    if announce or (nav and nav.failed and not nav.drawAnnounced) then
      if shownN > 0 then
        Print("Route drawn: " .. farm.zone .. ", " .. n .. " waypoints" ..
              ((db.settings.routeNodes) and " (node dots on)" or "") ..
              " - follow the numbers. /ffarm pins off to clear.")
      else
        Print("Route NOT drawn: " .. farm.name ..
              " produced no visible frames on the " .. farm.zone ..
              " map. /ffarm pins debug for details.")
      end
      if nav then nav.drawAnnounced = true end
    end
    return
  end

  -- Prefer HereBeDragons-Pins when another addon provides it: it
  -- handles canvas parenting, zoom counter-scaling and map addons.
  local hbd = GetHBDPins()
  if hbd and hbd.AddWorldMapIconMap and mapID then
    HideAllPins()
    local showFlag = _G.HBD_PINS_WORLDMAP_SHOW_WORLD or 1
    for i, c in ipairs(farm.coords) do
      local p = MakePin(i)
      Safe(hbd.AddWorldMapIconMap, hbd, ADDON, p, mapID, c[1] / 100, c[2] / 100, showFlag)
    end
    lastDraw = { farm = farm.name, kind = "pins", n = #farm.coords,
                 framesShown = #farm.coords, reason = "drawn via HereBeDragons" }
    local nav = navState and navState.farm == farm and navState or nil
    if announce or (nav and nav.failed and not nav.drawAnnounced) then
      Print("Pins drawn: " .. #farm.coords .. " spawn pins for " ..
            farm.name .. " (" .. farm.zone ..
            ") via HereBeDragons. /ffarm pins off to clear.")
      if nav then nav.drawAnnounced = true end
    end
    return
  end

  -- Manual canvas pins.
  local level = (canvas.GetFrameLevel and canvas:GetFrameLevel() or 1) + 100
  -- Counter-scale: canvas is zoom-scaled by the map (and map addons);
  -- keep pins a constant on-screen size.
  local scale = 1
  if canvas.GetEffectiveScale and WorldMapFrame.GetEffectiveScale then
    local cs, ws = canvas:GetEffectiveScale(), WorldMapFrame:GetEffectiveScale()
    if cs and ws and cs > 0 then scale = ws / cs end
    if scale < 0.4 then scale = 0.4 elseif scale > 4 then scale = 4 end
  end
  for i, c in ipairs(farm.coords) do
    local p = MakePin(i)
    p:SetParent(canvas)
    p:SetFrameStrata("HIGH")
    p:SetFrameLevel(level)
    p:SetScale(scale)
    p:ClearAllPoints()
    p:SetPoint("CENTER", canvas, "TOPLEFT", (c[1] / 100) * w, -(c[2] / 100) * h)
    p:Show()
  end
  for i = #farm.coords + 1, #pinFrames do pinFrames[i]:Hide() end
  local shownN = 0
  for _, pf in ipairs(pinFrames) do if pf:IsShown() then shownN = shownN + 1 end end
  lastDraw = { farm = farm.name, kind = "pins", n = #farm.coords,
               framesShown = shownN,
               reason = shownN > 0 and "drawn" or "0 pin frames shown" }
  local nav = navState and navState.farm == farm and navState or nil
  if announce or (nav and nav.failed and not nav.drawAnnounced) then
    if shownN > 0 then
      Print("Pins drawn: " .. #farm.coords .. " spawn pins for " ..
            farm.name .. " (" .. farm.zone ..
            "). /ffarm pins off to clear.")
    else
      Print("Pins NOT drawn for " .. farm.name ..
            " - no visible frames. /ffarm pins debug for details.")
    end
    if nav then nav.drawAnnounced = true end
  end
end

-- force=true: show pins on the current map, do not navigate.
-- Otherwise (Pins button, Start Farm, /ffarm pins): open the world
-- map directly to the farm's zone so the tester can see where to fly,
-- wherever he currently is.
local function ShowPins(farm, force)
  if not farm then return end
  selectedFarm = farm
  if not farm.coords or #farm.coords == 0 then
    ClearPins()  -- don't leave a previous farm's pins armed
    Print("No spawn coords bundled for " .. farm.name ..
          (farm.kind == "dungeon" and " (dungeon farm — no open-world pins)." or "."))
    if SetNavTarget then SetNavTarget(farm) end
    if not force then OpenMapToFarm(farm) end
    return
  end
  pinsFarm = farm
  pinsEnabledFor = farm.name
  if SetNavTarget then SetNavTarget(farm) end
  if UpdateClearMapButton then UpdateClearMapButton() end
  pinsForce = force and true or false
  pinLastKey = nil
  if force then
    RefreshPins(true)
  else
    -- OpenMapToFarm navigates (with retries) and announces drawn/failed.
    if panel and panel:IsShown() then panel:Hide() end
    OpenMapToFarm(farm)
  end
end


----------------------------------------------------------------------
-- v0.4.0 navigation arrow (TomTom/Zygor-style, display only - no
-- movement automation, ToS-safe). Movable frame: direction arrow +
-- distance (approx yards) + destination + ETA at current speed.
-- Targets: farm spawn-cluster center, route waypoints in sequence
-- (auto-advance within ~30yd, loops), dungeon entrance/flight point.
-- Cross-zone: world-pos bearing when C_Map provides it, else grey
-- arrow + "fly to X" text. Optional TomTom handoff via setting.
----------------------------------------------------------------------
local navArrow, navDest = nil, nil
local tomtomUid = nil

local function NavTargetFor(farm)
  local guide = ZONE_GUIDE[farm.zone]
  local mapZone = (guide and guide.mapZone) or farm.zone
  local mapID = farm._mapID or ResolveMapID(farm.zone, farm)
  if farm.waypoints and #farm.waypoints > 0 then
    return { farm = farm, zone = farm.zone, mapID = mapID,
             waypoints = farm.waypoints, index = 1,
             action = farm.name,
             sub = "Waypoint 1/" .. #farm.waypoints .. " \194\183 " .. farm.zone,
             name = farm.name .. " waypoint 1/" .. #farm.waypoints }
  end
  local cx, cy = SpawnCenter(farm)
  if cx then
    return { farm = farm, zone = farm.zone, mapID = mapID,
             x = cx / 100, y = cy / 100, name = farm.name,
             action = farm.name, sub = farm.zone }
  end
  -- Dungeon/no-coords: point at entrance-zone flight point if known
  if guide and guide.x then
    local flyMapID = ResolveMapID(guide.flyZone or mapZone, nil)
    return { farm = farm, zone = guide.flyZone or mapZone,
             mapID = flyMapID or mapID, x = guide.x / 100, y = guide.y / 100,
             name = farm.name .. " (fly: " .. guide.fly .. ")",
             action = farm.name, sub = "Fly to " .. guide.fly,
             flyText = guide.fly }
  end
  return { farm = farm, zone = mapZone, mapID = mapID,
           x = 0.5, y = 0.5, name = farm.name .. " (" .. mapZone .. ")",
           action = farm.name, sub = mapZone }
end

local function TomTomSend(dest)
  if not (db and db.settings and db.settings.useTomTom) then return false end
  local tt = _G.TomTom
  if not tt or not tt.AddWaypoint or not dest.mapID then return false end
  if tomtomUid and tt.RemoveWaypoint then Safe(tt.RemoveWaypoint, tt, tomtomUid) end
  local x, y = dest.x, dest.y
  if dest.waypoints then
    local wp = dest.waypoints[dest.index or 1]
    x, y = wp[1] / 100, wp[2] / 100
  end
  tomtomUid = Safe(tt.AddWaypoint, tt, dest.mapID, x, y,
                   { title = "ForeverFarm: " .. dest.name })
  return tomtomUid ~= nil
end

SetNavTarget = function(farm)
  if not farm then return end
  navDest = NavTargetFor(farm)
  -- Travel planner: cross-zone, arrow targets the NEXT leg
  -- (ride to FP/dock, hearth prompt, boat dock), not the farm.
  local _, plan = TravelPlanText(farm)
  if plan and plan.legs and plan.legs[1] then
    local leg = plan.legs[1]
    local node = ForeverFarmTravel.nodes[leg.to]
    if node then
      local farmDest = navDest
      local leg2 = plan.legs[2]
      local action, sub
      if leg.mode == "hearth" then
        action = "Hearthstone to " .. leg.to
        sub = leg2 and ("Then " .. (leg2.mode == "gryphon"
                and ("fly to " .. leg2.to) or ("go to " .. leg2.to)))
              or farm.name
      elseif leg.mode == "portal" then
        action = "Portal to " .. leg.to
        sub = farm.name
      elseif leg.mode == "gryphon" then
        action = "Fly to " .. leg.to
        sub = farm.name .. " \194\183 " .. farm.zone
      elseif leg.mode == "boat" then
        action = "Take the boat to " .. leg.to
        sub = farm.name .. " \194\183 " .. farm.zone
      elseif leg2 and leg2.mode == "gryphon" then
        action = "Go to " .. leg.to
        sub = "Fly to " .. leg2.to
      elseif leg2 and leg2.mode == "boat" then
        action = "Go to " .. leg.to
        sub = "Boat to " .. leg2.to
      else
        action = "Go to " .. leg.to
        sub = farm.name .. " \194\183 " .. farm.zone
      end
      navDest = {
        farm = farm, farmDest = farmDest, isLeg = true, plan = plan,
        zone = node.zone,
        mapID = ResolveMapID(node.zone, nil),
        x = node.x / 100, y = node.y / 100,
        action = action, sub = sub,
        name = action .. " -> " .. farm.name,
      }
      if leg.mode == "hearth" or leg.mode == "portal" then
        navDest.zone = plan.curZone  -- prompt here, arrow grey
        navDest.mapID = nil
      end
    end
  end
  if TomTomSend(navDest) then
    if navArrow then navArrow:Hide() end
    return
  end
  if db and db.settings and db.settings.navArrow == false then
    if navArrow then navArrow:Hide() end
    return
  end
  if navArrow then navArrow:Show() end
end

ClearNavTarget = function()
  navDest = nil
  if tomtomUid and _G.TomTom and _G.TomTom.RemoveWaypoint then
    Safe(_G.TomTom.RemoveWaypoint, _G.TomTom, tomtomUid)
  end
  tomtomUid = nil
  if navArrow then navArrow:Hide() end
end

-- Player position on a map: returns x, y (0-1) or nil. Secret-guarded.
local function PlayerMapPos(mapID)
  if not mapID or not C_Map or not C_Map.GetPlayerMapPosition then return nil end
  local pos = Safe(C_Map.GetPlayerMapPosition, mapID, "player")
  if not pos then return nil end
  local x, y
  if pos.GetXY then x, y = Safe(pos.GetXY, pos) end  -- Vector2DMixin
  if not x and type(pos) == "table" then x, y = pos.x, pos.y end
  if not x or not y or IsSecret(x) or IsSecret(y) then return nil end
  if x == 0 and y == 0 then return nil end
  return x, y
end

local function MapSizeYards(mapID)
  if C_Map and C_Map.GetMapWorldSize then
    local w, h = Safe(C_Map.GetMapWorldSize, mapID)
    if w and h and w > 100 and h > 100 then return w, h end
  end
  -- Fallback: derive from GetWorldPosFromMapPos corners (wiki:
  -- returns continentID, Vector2DMixin; x decreases southward).
  if C_Map and C_Map.GetWorldPosFromMapPos then
    local _, a = Safe(C_Map.GetWorldPosFromMapPos, mapID, { x = 0, y = 0 })
    local _, b = Safe(C_Map.GetWorldPosFromMapPos, mapID, { x = 1, y = 1 })
    if a and b and a.x and b.x and a.y and b.y
       and not IsSecret(a.x) then
      local w, h = math.abs(a.y - b.y), math.abs(a.x - b.x)
      if w > 100 and h > 100 then return w, h end
    end
  end
  return 3000, 2000  -- typical Classic zone, approximate
end

local function WorldPos(mapID, x, y)
  if not C_Map or not C_Map.GetWorldPosFromMapPos then return nil end
  local vec = nil
  if CreateVector2D then vec = Safe(CreateVector2D, x, y) end
  if not vec then vec = { x = x, y = y } end
  local continent, world = Safe(C_Map.GetWorldPosFromMapPos, mapID, vec)
  if type(world) == "table" and world.x and world.y
     and not IsSecret(world.x) then
    return world.x, world.y, continent
  end
  return nil
end

local function UpdateNavArrow()
  if not navArrow or not navDest then return end
  if db and db.settings and db.settings.navArrow == false then
    navArrow:Hide(); return
  end
  local dest = navDest
  -- Arrived in farm zone / changed zone mid-plan: retarget.
  local curZone = (GetRealZoneText and Safe(GetRealZoneText))
                  or (GetZoneText and Safe(GetZoneText))
  if dest.isLeg and curZone and curZone ~= dest._lastZone then
    dest._lastZone = curZone
    if curZone == dest.farm.zone then
      SetNavTarget(dest.farm); return
    elseif dest._armedZone and curZone ~= dest._armedZone then
      SetNavTarget(dest.farm); return  -- next leg from new zone
    end
    dest._armedZone = dest._armedZone or curZone
  end
  local tx, ty = dest.x, dest.y
  if dest.waypoints then
    local wp = dest.waypoints[dest.index or 1]
    tx, ty = wp[1] / 100, wp[2] / 100
    dest.name = dest.farm.name .. " waypoint " ..
                (dest.index or 1) .. "/" .. #dest.waypoints
    dest.action = dest.farm.name
    dest.sub = "Waypoint " .. (dest.index or 1) .. "/" ..
               #dest.waypoints .. " \194\183 " .. dest.zone
  end
  local playerMapID = nil
  if C_Map and C_Map.GetBestMapForUnit then
    playerMapID = Safe(C_Map.GetBestMapForUnit, "player")
  end
  local px, py = PlayerMapPos(playerMapID)
  local facing = GetPlayerFacing and Safe(GetPlayerFacing) or nil
  if facing and IsSecret(facing) then facing = nil end
  local dist, bearingCW, crossZone = nil, nil, false
  if px and playerMapID == dest.mapID then
    local mw, mh = MapSizeYards(dest.mapID)
    local dx, dy = (tx - px) * mw, (ty - py) * mh  -- dy: south positive
    dist = math.sqrt(dx * dx + dy * dy)
    bearingCW = (math.atan2 or math.atan)(dx, -dy)  -- clockwise from north
    -- Route auto-advance within ~30yd (silent; arrow text updates)
    if dest.waypoints and dist < 30 then
      dest.index = (dest.index or 1) % #dest.waypoints + 1
      if TomTomSend(dest) then return end
      return UpdateNavArrow()
    end
  elseif px and playerMapID and dest.mapID then
    crossZone = true
    local wx1, wy1, c1 = WorldPos(playerMapID, px, py)
    local wx2, wy2, c2 = WorldPos(dest.mapID, tx, ty)
    if wx1 and wx2 and c1 == c2 then  -- different continent: no bearing
      -- World coords: x north-ish, y west-ish in WoW; bearing approx.
      local dn, de = wx2 - wx1, -(wy2 - wy1)
      dist = math.sqrt(dn * dn + de * de)
      bearingCW = (math.atan2 or math.atan)(de, dn)
    end
  end
  -- Arrived at a non-route target: flash "Arrived", then hide.
  if dist and not dest.waypoints and not dest.isLeg and dist < 25
     and not crossZone then
    if not dest._arrivedAt then dest._arrivedAt = GetTime and GetTime() or 0 end
    navArrow.arrow:SetVertexColor(0.25, 1, 0.3, 1)
    navArrow.line1:SetText(dest.action or dest.name)
    navArrow.line2:SetText("Arrived")
    navArrow.line3:SetText("")
    if (GetTime and GetTime() or 0) - dest._arrivedAt > 3 then
      ClearNavTarget()
    end
    return
  end
  -- Arrow rotation (smoothed in OnUpdate via _targetAngle) and
  -- Zygor-style color: green facing it, yellow turning, red away.
  if bearingCW and facing then
    -- GetPlayerFacing: 0=north, counterclockwise positive, so
    -- clockwise facing = -facing. Texture rotation is CCW positive;
    -- arrow texture points up, so rotation = -(relative CW angle).
    local relCW = bearingCW - (-facing)
    navArrow._targetAngle = -relCW
    local err = math.abs((relCW + math.pi) % (2 * math.pi) - math.pi)
    if err < 0.45 then
      navArrow.arrow:SetVertexColor(0.25, 1, 0.3, 1)      -- green
    elseif err < 1.25 then
      navArrow.arrow:SetVertexColor(1, 0.85, 0.2, 1)      -- yellow
    else
      navArrow.arrow:SetVertexColor(1, 0.3, 0.2, 1)       -- red
    end
  else
    navArrow._targetAngle = 0
    -- Hearth/portal prompt or cross-continent: no bearing, stay
    -- green-up; the text carries the instruction.
    navArrow.arrow:SetVertexColor(0.25, 1, 0.3, 1)
  end
  local speed = GetUnitSpeed and Safe(GetUnitSpeed, "player") or nil
  if speed and IsSecret(speed) then speed = nil end
  if speed and speed > 1 then navArrow._lastSpeed = speed end
  local etaSpeed = (speed and speed > 1) and speed
                   or navArrow._lastSpeed or 7  -- assume mount pace
  local function EtaText(secs)
    secs = math.floor(secs + 0.5)
    return string.format("%d:%02d", math.floor(secs / 60), secs % 60)
  end
  navArrow.line1:SetText(dest.action or dest.name)
  navArrow.line2:SetText(dest.sub or dest.zone or "")
  if dist then
    local dc = dist < 150 and "|cffffffff"
               or dist < 600 and "|cffff9d2e" or "|cffff5040"
    navArrow.line3:SetText(dc .. string.format("%d yd", math.floor(dist + 0.5))
      .. "|r |cffffd100" .. EtaText(dist / etaSpeed) .. "|r")
  elseif dest.plan and dest.plan.totalMin then
    -- Cross-zone, no honest yardage: show travel-plan estimate.
    navArrow.line3:SetText("|cffffd100~" ..
      string.format("%.0f", dest.plan.totalMin) .. " min travel|r")
  else
    navArrow.line3:SetText("|cffffd100" .. (dest.zone or "") .. "|r")
  end
  navDest._dist, navDest._bearing = dist, bearingCW
end

local function CreateNavArrow()
  -- Zygor/RestedXP style: no panel, just a big green arrow with
  -- centered outlined text under it. Drag to move (unless locked
  -- in settings), position/scale persisted.
  local f = CreateFrame("Frame", "ForeverFarmNavArrow", UIParent)
  f:SetSize(260, 170)
  f:SetFrameStrata("HIGH")
  local pos = db and db.navPos
  if pos and pos.point then
    f:SetPoint(pos.point, UIParent, pos.point, pos.x or 0, pos.y or 220)
  else
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 220)
  end
  if db and db.settings and db.settings.navScale then
    f:SetScale(db.settings.navScale)
  end
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self)
    if db and db.settings and db.settings.navLock then return end
    self:StartMoving()
  end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if db then
      local point, _, _, x, y = self:GetPoint()
      db.navPos = { point = point, x = x, y = y }
    end
  end)
  local arrow = f:CreateTexture(nil, "ARTWORK")
  arrow:SetSize(76, 76)
  arrow:SetPoint("TOP", 0, 0)
  arrow:SetTexture("Interface\\AddOns\\ForeverFarm\\Media\\navarrow")
  arrow:SetVertexColor(0.25, 1, 0.3, 1)
  f.arrow = arrow
  local function NavText(size, yOff, r, g, b)
    local t = f:CreateFontString(nil, "OVERLAY")
    local font = GameFontNormal and GameFontNormal:GetFont()
                 or "Fonts\\FRIZQT__.TTF"
    t:SetFont(font, size, "OUTLINE")
    t:SetPoint("TOP", 0, yOff)
    t:SetWidth(260)
    t:SetJustifyH("CENTER")
    t:SetTextColor(r, g, b, 1)
    t:SetShadowOffset(1, -1)
    t:SetShadowColor(0, 0, 0, 0.9)
    return t
  end
  f.line1 = NavText(16, -80, 1, 1, 1)
  f.line2 = NavText(14, -100, 1, 1, 1)
  f.line3 = NavText(15, -120, 1, 1, 1)
  f._angle, f._targetAngle = 0, 0
  f:SetScript("OnUpdate", function(self, elapsed)
    -- Smooth rotation toward target bearing (shortest arc).
    local diff = ((self._targetAngle or 0) - (self._angle or 0)
                  + math.pi) % (2 * math.pi) - math.pi
    self._angle = (self._angle or 0) + diff * math.min(1, elapsed * 10)
    if self.arrow.SetRotation then
      Safe(self.arrow.SetRotation, self.arrow, self._angle)
    end
    self._t = (self._t or 0) + elapsed
    if self._t > 0.05 then self._t = 0; UpdateNavArrow() end
  end)
  f:Hide()
  return f
end

local function PinsDebug()
  local mapID, mapName = CurrentMapInfo()
  local canvas = GetMapCanvas()
  local shown = 0
  for _, p in ipairs(pinFrames) do if p:IsShown() then shown = shown + 1 end end
  Print("--- pins debug ---")
  Print("selected farm: " .. (selectedFarm and selectedFarm.name or "none") ..
        " | pins armed for: " .. (pinsFarm and pinsFarm.name or "none") ..
        " | force: " .. tostring(pinsForce))
  if pinsFarm then
    Print("farm zone: " .. pinsFarm.zone .. " (data zoneId " ..
          tostring(pinsFarm.zoneId) .. ", Classic id not uiMapID) | coords: " ..
          #(pinsFarm.coords or {}))
  end
  Print("current map: id=" .. tostring(mapID) .. " name=" .. tostring(mapName) ..
        " | zone match: " .. tostring(pinsFarm and ZoneMatches(pinsFarm) or false))
  if canvas then
    Print("canvas: " .. tostring(canvas:GetName() or "(unnamed)") ..
          " " .. math.floor(canvas:GetWidth() or 0) .. "x" ..
          math.floor(canvas:GetHeight() or 0) ..
          " strata=" .. tostring(canvas.GetFrameStrata and canvas:GetFrameStrata()) ..
          " level=" .. tostring(canvas.GetFrameLevel and canvas:GetFrameLevel()) ..
          " effScale=" .. string.format("%.2f", canvas:GetEffectiveScale() or 0))
  else
    Print("canvas: NONE (WorldMapFrame missing?)")
  end
  local routeShown = 0
  for _, f in ipairs(routeFrames) do if f:IsShown() then routeShown = routeShown + 1 end end
  Print("route frames created: " .. #routeFrames .. " | shown: " .. routeShown ..
        " | node dots: " .. tostring(db.settings.routeNodes))
  local mobPx, wpPx = PinSizes()
  Print("zone hint seen (once-ever): " .. tostring(db.pinHintSeen or false) ..
        " | wrong-map state is in 'last draw' above, chat stays silent")
  Print("pin size: " .. tostring(db.settings.pinSize or "small") ..
        " (mob " .. mobPx .. "px, waypoint " .. wpPx .. "px)")
  Print("pin frames created: " .. #pinFrames .. " | shown: " .. shown ..
        " | HereBeDragons-Pins: " .. (GetHBDPins() and "available" or "not found"))
  local addons = DetectedMapAddons()
  Print("map addons detected: " .. (#addons > 0 and table.concat(addons, ", ") or "none"))
  Print("map shown: " .. tostring(WorldMapFrame and WorldMapFrame:IsShown() or false))
  local dbgFarm = pinsFarm or selectedFarm
  if dbgFarm then
    -- Prefer the resolution stored when pins were armed; re-resolving
    -- here could trigger a discovery sweep and mask what actually ran.
    local mid, src = dbgFarm._mapID, dbgFarm._mapSource
    if not mid then mid, src = ResolveMapID(dbgFarm.zone, dbgFarm) end
    Print("route/farm zone: " .. dbgFarm.zone ..
          " | bundled mapID: " .. tostring(dbgFarm.mapID) ..
          " | resolved uiMapID: " .. tostring(mid) ..
          " (" .. tostring(src) .. ") | current mapID: " ..
          tostring(mapID) .. " | match: " ..
          tostring(mid ~= nil and mapID == mid))
    Print("C_Map.OpenWorldMap: " ..
          tostring(C_Map and C_Map.OpenWorldMap ~= nil) ..
          " | WorldMapFrame.SetMapID: " ..
          tostring(WorldMapFrame and WorldMapFrame.SetMapID ~= nil) ..
          " | C_Timer.After: " ..
          tostring(C_Timer and C_Timer.After ~= nil))
  end
  if navState then
    Print("nav: farm=" .. navState.farm.name ..
          " target=" .. tostring(navState.mapID) ..
          " attempts=" .. navState.attempts ..
          " done=" .. tostring(navState.done) ..
          " failed=" .. tostring(navState.failed) ..
          " drawAnnounced=" .. tostring(navState.drawAnnounced))
  else
    Print("nav: none")
  end
  if lastDraw then
    Print("last draw: " .. lastDraw.kind .. " for " .. lastDraw.farm ..
          " | waypoints/pins: " .. lastDraw.n ..
          " | frames shown: " .. lastDraw.framesShown ..
          " | " .. lastDraw.reason)
  else
    Print("last draw: none yet")
  end
  local lineShown = 0
  for _, f in ipairs(routeFrames) do
    if f.line and f.line:IsShown() then lineShown = lineShown + 1 end
  end
  Print("route line segments shown: " .. lineShown)
end

-- Watcher: while pins are armed and the map is open, reposition when
-- the viewed map or canvas size changes (zone clicks, map-addon
-- rescale/zoom). Cheap: 4 checks/sec, only while map is shown.
local pinWatcher = Safe(CreateFrame, "Frame")
if pinWatcher then pinWatcher:SetScript("OnUpdate", function(self, elapsed)
  -- Navigation retries (fallback when C_Timer is unavailable): run
  -- even while the map is hidden, since opening it is the point.
  if navState and not navState.done and navState.nextRetry
     and GetTime and GetTime() >= navState.nextRetry then
    local idx = navState.retryIdx or 1
    local final = idx >= #NAV_DELAYS
    navState.retryIdx = idx + 1
    navState.nextRetry = GetTime() + (NAV_DELAYS[idx + 1] or 1.2)
    TryNavigate(navGen, final)
  end
  if not pinsFarm then return end
  if not WorldMapFrame or not WorldMapFrame:IsShown() then return end
  self._t = (self._t or 0) + elapsed
  if self._t < 0.25 then return end
  self._t = 0
  local canvas = GetMapCanvas()
  if not canvas then return end
  local mapID = CurrentMapInfo()
  local key = tostring(mapID) .. "|" .. math.floor(canvas:GetWidth() or 0) ..
              "x" .. math.floor(canvas:GetHeight() or 0)
  if key ~= pinLastKey then RefreshPins(false) end
end) end -- pinWatcher exists

----------------------------------------------------------------------
-- Session tracking + HUD
----------------------------------------------------------------------
----------------------------------------------------------------------
-- v0.3.4 session loot valuation: every looted item valued at vendor
-- price (GetItemInfo sellPrice) and AH price (bundled AHledger prices
-- by item name, after 5% AH cut). Items with no bundled AH price are
-- vendor-only and counted as unknown; total value uses AH where
-- known, vendor otherwise. Ledger saves into the session record.
----------------------------------------------------------------------
local ahPriceByName = nil
local function AHPriceByName()
  if ahPriceByName then return ahPriceByName end
  ahPriceByName = {}
  if ForeverFarmPrices and ForeverFarmPrices.CurrentByName then
    -- seed from price engine (live scan prices win over bundled)
    local mt = { __index = function(_, name)
      return ForeverFarmPrices.CurrentByName(name) end }
    setmetatable(ahPriceByName, mt)
  end
  local function add(name, price)
    if name and price and price > 0 and not ahPriceByName[name] then
      ahPriceByName[name] = price
    end
  end
  for _, f in ipairs((ForeverFarmData and ForeverFarmData.farms) or {}) do
    for _, d in ipairs(f.drops or {}) do add(d.name, d.price) end
    if f.skin then
      add(f.skin.leather, f.skin.price)
      add(f.skin.hide, f.skin.hidePrice)
      add(f.skin.extra, f.skin.extraPrice)
    end
  end
  for name, price in pairs((ForeverFarmData and ForeverFarmData.extraPrices) or {}) do
    add(name, price)
  end
  return ahPriceByName
end

local function ItemNameSellPrice(itemID)
  if not GetItemInfo then return nil, nil end
  local ok, name, _, _, _, _, _, _, _, _, _, sellPrice =
    pcall(GetItemInfo, itemID)
  if not ok then return nil, nil end
  return name, sellPrice
end

-- Builds the loot ledger for a session; also stamps totals + ledger
-- onto the session record so SavedVariables carries it for import.
local function LootLedger(sess)
  local prices = AHPriceByName()
  local ledger, vendorTotal, ahTotal, valueTotal, unknown = {}, 0, 0, 0, 0
  for id, count in pairs(sess.loot or {}) do
    local name, sellPrice = ItemNameSellPrice(id)
    name = name or (sess.lootNames and sess.lootNames[id]) or ("Item " .. id)
    local vendor = (sellPrice or 0) * count
    local ahUnit = prices[name]
    local ah = ahUnit and math.floor(ahUnit * 0.95) * count or nil
    vendorTotal = vendorTotal + vendor
    if ah then ahTotal = ahTotal + ah else unknown = unknown + 1 end
    valueTotal = valueTotal + (ah or vendor)
    ledger[#ledger + 1] = {
      itemId = id, name = name, count = count,
      vendorCopper = vendor,
      ahUnitCopper = ahUnit,           -- nil = no bundled AH price
      ahCopper = ah,                   -- after 5% cut, nil if unknown
    }
  end
  table.sort(ledger, function(a, b)
    return (a.ahCopper or a.vendorCopper) > (b.ahCopper or b.vendorCopper)
  end)
  sess.lootLedger = ledger
  sess.lootVendorCopper = vendorTotal
  sess.lootAhCopper = ahTotal
  sess.lootValueCopper = valueTotal
  sess.lootUnknownAh = unknown
  return ledger, vendorTotal, ahTotal, valueTotal, unknown
end

local function SessionStats()
  if not session then return nil end
  local secs = math.max(1, time() - session.startedAt)
  local kills, ttkSum, ttkN = 0, 0, 0
  for _, k in pairs(session.kills) do
    kills = kills + k.count; ttkSum = ttkSum + k.totalTTK; ttkN = ttkN + k.ttkSamples
  end
  local goldDelta = ((Safe(GetMoney) or session.startGold) - session.startGold) / 10000
  local ledger, vendorC, ahC, valueC, unknown = LootLedger(session)
  local goldLooted = (session.goldLootedCopper or 0) / 10000
  local lootValue = valueC / 10000
  return {
    secs = secs, kills = kills,
    avgTTK = ttkN > 0 and (ttkSum / ttkN) or nil,
    goldDelta = goldDelta,
    gph = goldDelta / (secs / 3600),
    goldLooted = goldLooted,
    lootVendor = vendorC / 10000,
    lootAh = ahC / 10000,
    lootValue = lootValue,
    lootUnknown = unknown,
    ledger = ledger,
    totalGph = (goldLooted + lootValue) / (secs / 3600),
  }
end

local function UpdateHUD()
  if not hud then return end
  if not session then
    if db.settings.hudSessionOnly then hud:Hide() end
    return
  end
  hud:Show()
  local s = SessionStats()
  local mm = math.floor(s.secs / 60); local ss = s.secs % 60
  local lines = {}
  lines[#lines + 1] = GOLD .. (session.farm or "Farm") .. "|r  " ..
    string.format("%02d:%02d", mm, ss)
  lines[#lines + 1] = PARCH .. "Kills " .. s.kills ..
    (s.avgTTK and string.format("  ·  kill time %.1fs", s.avgTTK) or "") .. "|r"
  lines[#lines + 1] = PARCH .. "Gold looted " .. Money(s.goldLooted * 10000) .. "|r"
  lines[#lines + 1] = string.format("%sLoot vendor %s · AH %s|r%s%s|r",
    PARCH, Money(s.lootVendor * 10000), Money(s.lootAh * 10000), MUTED,
    s.lootUnknown > 0 and (" (" .. s.lootUnknown .. " vendor-only)") or "")
  if hud.lootExpanded then
    for i = 1, math.min(6, #s.ledger) do
      local e = s.ledger[i]
      lines[#lines + 1] = string.format("%s%s x%d|r %svend %s · AH %s|r",
        PARCH, e.name, e.count, MUTED, Money(e.vendorCopper),
        e.ahCopper and Money(e.ahCopper) or "-")
    end
    if #s.ledger == 0 then
      lines[#lines + 1] = MUTED .. "No loot yet.|r"
    end
  end
  lines[#lines + 1] = string.format("%s%.1fg/hr actual|r%s (gold+loot, proj. %s)|r",
    GOLD, s.totalGph, MUTED, session.projectedGph and string.format("%.1fg", session.projectedGph) or "?")
  hud.text:SetText(table.concat(lines, "\n"))
  hud:SetHeight(math.max(170, 96 + #lines * 14))
end

local function CreateHUD()
  local f = CreateFrame("Frame", "ForeverFarmHUD", UIParent, "BackdropTemplate")
  f:SetSize(270, 170)
  if db and db.settings and db.settings.hudScale then
    Safe(f.SetScale, f, db.settings.hudScale)
  end
  f:SetPoint("CENTER", UIParent, "CENTER", 320, 120)
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  StyleFrame(f)
  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  FF.StyleText(title, 14, FF.GOLD_RGB)
  title:SetPoint("TOPLEFT", 12, -10); title:SetText(GOLD .. "ForeverFarm Session|r")
  local text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  FF.StyleText(text, 12, FF.PARCH_RGB)
  text:SetPoint("TOPLEFT", 12, -30); text:SetPoint("TOPRIGHT", -12, -30)
  text:SetJustifyH("LEFT"); text:SetWordWrap(true)
  if text.SetSpacing then Safe(text.SetSpacing, text, 2) end
  f.text = text
  local tb = CreateFrame("Button", nil, f, "SecureActionButtonTemplate,UIPanelButtonTemplate")
  tb:SetSize(230, 24); tb:SetPoint("BOTTOM", 0, 12)
  tb:SetAttribute("type", "macro"); tb:SetAttribute("macrotext", "/targetenemy")
  local tl = tb:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  FF.StyleText(tl, 12, FF.PARCH_RGB)
  tl:SetPoint("CENTER"); tl:SetText("Target")
  tb.label = tl
  f.targetBtn = tb
  local stop = GoldButton(f, "Stop", 60, 20)
  stop:SetPoint("TOPRIGHT", -10, -8)
  stop:SetScript("OnClick", function() SlashCmdList["FOREVERFARM"]("stop") end)
  local lootBtn = GoldButton(f, "Loot ▸", 64, 18)
  lootBtn:SetPoint("TOPRIGHT", -10, -32)
  lootBtn:SetScript("OnClick", function()
    f.lootExpanded = not f.lootExpanded
    lootBtn:SetText(f.lootExpanded and "Loot ▾" or "Loot ▸")
    UpdateHUD()
  end)
  f.lootBtn = lootBtn
  -- Drag bottom-right corner to scale the HUD (persisted).
  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(18, 18); grip:SetPoint("BOTTOMRIGHT", -2, 2)
  grip:SetFrameLevel((f:GetFrameLevel() or 0) + 10)
  local gripTex = grip:CreateTexture(nil, "OVERLAY")
  gripTex:SetAllPoints()
  gripTex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetScript("OnMouseDown", function()
    f._hudSizing = true
    if f.SetResizable then Safe(f.SetResizable, f, true) end
    Safe(f.StartSizing, f, "BOTTOMRIGHT")
  end)
  grip:SetScript("OnMouseUp", function()
    if not f._hudSizing then return end
    f._hudSizing = false
    Safe(f.StopMovingOrSizing, f)
    local scale = math.max(0.75, math.min(1.6, (f:GetWidth() or 270) / 270))
    f:SetSize(270, math.max(170, f:GetHeight() or 170))
    Safe(f.SetScale, f, scale)
    if db and db.settings then db.settings.hudScale = scale end
    UpdateHUD()
  end)
  f.hudGrip = grip
  f:SetScript("OnUpdate", function(self, elapsed)
    self._t = (self._t or 0) + elapsed
    if self._t > 1 then self._t = 0; UpdateHUD() end
  end)
  f:Hide()
  return f
end

local function StartSession(farm)
  if session then
    Print("Session already running (" .. (session.farm or "?") .. "). /ffarm stop first.")
    return
  end
  local farmName = type(farm) == "table" and farm.name or farm or db.currentMob or "unspecified"
  session = {
    farm = farmName,
    zone = Safe(GetRealZoneText),
    startedAt = time(),
    startGold = Safe(GetMoney) or 0,
    projectedGph = type(farm) == "table" and (farm._value or farm.gph) or nil,
    kills = {}, loot = {}, lootNames = {}, goldLootedCopper = 0,
  }
  db.sessions[#db.sessions + 1] = session
  if db.settings.combatLog and LoggingCombat then
    Safe(LoggingCombat, true)
    Print("Combat logging ON (WoWCombatLog.txt).")
  end
  Print("Session started: " .. farmName .. ". /ffarm stop to end.")
  UpdateHUD()
end

local function StopSession()
  if not session then Print("No session running.") return end
  local s = SessionStats()
  session.endedAt = time()
  session.endGold = Safe(GetMoney)
  if db.settings.combatLog and LoggingCombat then Safe(LoggingCombat, false) end
  Print(string.format("Session ended: %s, %.0f min, %d kills, %+.2fg gold change.",
    session.farm, s.secs / 60, s.kills, s.goldDelta))
  Print(string.format("  Gold looted %s · loot vendor %s · loot AH %s%s (after 5%% cut).",
    Money(s.goldLooted * 10000), Money(s.lootVendor * 10000),
    Money(s.lootAh * 10000),
    s.lootUnknown > 0 and (" (" .. s.lootUnknown .. " item types vendor-only, no AH price)") or ""))
  Print(string.format("  Total %.1fg/hr actual (gold looted + loot value%s).",
    s.totalGph,
    session.projectedGph and string.format(" vs %.1fg projected", session.projectedGph) or ""))
  session = nil
  pullTimes = {}
  UpdateHUD()
end

local function RecordKill(guid)
  if not session then return end
  local entry = EntryFromGUID(guid)
  if not entry then return end
  local k = session.kills[entry]
  if not k then
    k = { name = db.mobNames[entry] or ("NPC " .. entry), count = 0, totalTTK = 0, ttkSamples = 0 }
    session.kills[entry] = k
  end
  k.count = k.count + 1
  local pulled = pullTimes[guid]
  if pulled then
    local ttk = GetTime() - pulled
    if ttk > 0 and ttk < 300 then
      k.totalTTK = k.totalTTK + ttk; k.ttkSamples = k.ttkSamples + 1
    end
    pullTimes[guid] = nil
  end
end

local function StartFarm(farm)
  selectedFarm = farm
  if farm.kind == "open" then CreateTargetMacro(farm.name) end
  if db.settings.pins then ShowPins(farm) end
  if session then StopSession() end
  StartSession(farm)
  if panel then panel:Hide() end
  farm._value = FarmValue(farm)
  Print("Farming " .. farm.name .. " (" .. farm.zone .. ", ~" ..
        string.format("%.1f", farm._value) .. "g/hr projected, stacked).")
end

----------------------------------------------------------------------
-- Farm panel: ranked expandable list
----------------------------------------------------------------------
local RARITY = { [0] = "ff9d9d9d", [1] = "ffffffff", [2] = "ff1eff00",
                 [3] = "ff0070dd", [4] = "ffa335ee", [5] = "ffff8000" }


----------------------------------------------------------------------
-- v0.3.1 total-value stacking (the tester's ranking principle):
-- a farm's value = mob drops (incl. cloth/vendor in base gph)
--   + skinning yield (only if character knows Skinning)
--   + opportunistic nearby gathering nodes (only if character knows
--     Mining/Herbalism and a route exists in the same zone).
-- Skinning costs ~2.5s/skin, so effective kills/hr drops accordingly;
-- base drop value is rescaled to the slower kill rate, not double
-- counted. Node stack = 15% of that zone's route g/hr (nodes on the
-- farm path, no dedicated loop time) - an estimate, toggleable.
----------------------------------------------------------------------
local function KnowsProfession(name)
  local profs = db and db.character and db.character.professions
  if type(profs) ~= "table" then return false end
  for _, p in ipairs(profs) do
    if type(p) == "table" and p.name == name then return true end
  end
  return false
end


----------------------------------------------------------------------
-- v0.4.0 class-aware farms: every entry tagged with suitable
-- classes + requirements; ranking personalizes by scanned class.
-- Unsuitable class farms are hidden unless "Other classes" is on.
----------------------------------------------------------------------
local CLASS_NAMES = {
  WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter",
  ROGUE = "Rogue", PRIEST = "Priest", SHAMAN = "Shaman",
  MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid",
}
CharClass = function()
  local c = db and db.character
  if c and c.classFile and CLASS_NAMES[c.classFile] then return c.classFile end
  if c and c.class then
    for file, name in pairs(CLASS_NAMES) do
      if name == c.class then return file end
    end
  end
  return nil
end
local function FarmTag(farm)
  if farm.classes or farm.reqs or farm.classGph then return farm end
  local ov = ForeverFarmClassFarms and ForeverFarmClassFarms.overlay
             and ForeverFarmClassFarms.overlay[farm.name]
  if ov then return ov end
  return nil
end
local function FarmClasses(farm)
  local tag = FarmTag(farm)
  if tag and tag.classes then return tag.classes end
  return { "all" }  -- open-world farms + gathering routes: any class
end
local function FarmReqs(farm)
  local tag = FarmTag(farm)
  if tag and tag.reqs then return tag.reqs end
  if farm.waypoints and farm.prof then
    return { { kind = "prof", name = farm.prof,
               label = farm.prof .. " (gathering route)" } }
  end
  return {}
end
local function ClassSuitable(farm)
  local classes = FarmClasses(farm)
  local mine = CharClass()
  for _, cl in ipairs(classes) do
    if cl == "all" then return true, classes end
    if mine and cl == mine then return true, classes end
  end
  return false, classes
end
local function ClassBadge(farm)
  local classes = FarmClasses(farm)
  if #classes == 1 and classes[1] == "all" then return nil end
  local names = {}
  for _, cl in ipairs(classes) do names[#names + 1] = CLASS_NAMES[cl] or cl end
  local suitable = ClassSuitable(farm)
  local badge = table.concat(names, "/")
  if not suitable then badge = badge .. " - other class" end
  return badge
end
-- Requirement checklist vs character scan: true / false / nil(unknown)
local function ReqMet(req)
  local c = db and db.character
  if req.kind == "prof" then
    if not c then return nil end
    return KnowsProfession(req.name)
  elseif req.kind == "faction" then
    if not c or not c.faction then return nil end
    return c.faction == req.name
  elseif req.kind == "item" then
    if not c or not c.bagNames then return nil end
    for _, nm in pairs(c.bagNames) do
      if nm == req.name then return true end
    end
    return false  -- not in bags/keyring at last scan
  end
  return nil  -- spec/kit: reminder only, talents not readable
end
-- Measured kill time for this mob from past sessions (>=5 samples)
local function MeasuredTTK(farm)
  local sum, n = 0, 0
  for _, sess in ipairs((db and db.sessions) or {}) do
    for _, k in pairs(sess.kills or {}) do
      if k.name == farm.name and (k.ttkSamples or 0) > 0 then
        sum = sum + (k.totalTTK or 0); n = n + k.ttkSamples
      end
    end
  end
  if n >= 5 then return sum / n, n end
  return nil, n
end

local function SkinValuePerKill(farm)
  local sk = farm.skin
  if not sk then return 0 end
  local v = (sk.qty or 0) * (sk.price or 0)
    + (sk.hideChance or 0) / 100 * (sk.hidePrice or 0)
    + (sk.extraChance or 0) / 100 * (sk.extraPrice or 0)
  return v * 0.95 / 10000  -- gold, after 5% AH cut
end

local function NodeStackGph(farm)
  if farm.kind ~= "open" then return 0, nil end
  if not (db and db.settings and db.settings.stackNodes) then return 0, nil end
  local best, bestProf = 0, nil
  for _, prof in ipairs({ "Mining", "Herbalism" }) do
    if KnowsProfession(prof) then
      for _, r in ipairs((ForeverFarmRoutes and ForeverFarmRoutes.routes) or {}) do
        if r.prof == prof and r.zone == farm.zone and (r.gph or 0) * 0.15 > best then
          best = r.gph * 0.15; bestProf = prof
        end
      end
    end
  end
  return best, bestProf
end

-- Returns total gph, breakdown {drops, skin, skinPotential, nodes,
-- nodeProf, effKph}. skinPotential = skinning gph if not counted
-- (unknown profession or toggle off), shown greyed, never in total.
FarmValue = function(farm)
  local tag = FarmTag(farm)
  local mine = CharClass()
  local drops = farm.gph or 0
  local classBase = nil
  if tag and tag.classGph and mine and tag.classGph[mine] then
    drops = tag.classGph[mine]; classBase = drops
  end
  local profMissing = nil
  if farm.gphNoProf then
    for _, req in ipairs(FarmReqs(farm)) do
      if req.kind == "prof" and not KnowsProfession(req.name) then
        if farm.gphNoProf < drops then drops = farm.gphNoProf end
        profMissing = req.name
        break
      end
    end
  end
  -- Open-world pace: hunter-paced base kph, class factor, and
  -- measured session kill time overriding the factor when known.
  local paceFactor, paceNote, measuredTTK, measuredN = nil, nil, nil, 0
  if farm.kind == "open" and farm.kph and farm.kph > 0 then
    local pace = ForeverFarmClassFarms and ForeverFarmClassFarms.openPace
                 and mine and ForeverFarmClassFarms.openPace[mine]
    measuredTTK, measuredN = MeasuredTTK(farm)
    if measuredTTK then
      -- Assumed cycle = 3600/kph with ~10s kill portion; swap in
      -- the measured kill time, clamp the swing.
      local cycle = 3600 / farm.kph
      local newCycle = math.max(6, cycle - 10 + measuredTTK)
      paceFactor = math.max(0.6, math.min(1.3, cycle / newCycle))
      paceNote = string.format("measured kill time %.1fs (%d kills)",
                               measuredTTK, measuredN)
    elseif pace then
      paceFactor = pace.factor
      paceNote = pace.note
    end
    if paceFactor then drops = drops * paceFactor end
  end
  local skin, skinPotential, effKph = 0, 0, farm.kph or 0
  if farm.skin and farm.kph and farm.kph > 0 then
    effKph = 3600 / (3600 / farm.kph + 2.5)
    local skinGph = SkinValuePerKill(farm) * effKph
    if KnowsProfession("Skinning") and db.settings.skinning then
      skin = skinGph
      drops = drops * effKph / farm.kph  -- slower kills while skinning
    else
      skinPotential = skinGph
    end
  end
  local nodes, nodeProf = NodeStackGph(farm)
  return drops + skin + nodes,
    { drops = drops, skin = skin, skinPotential = skinPotential,
      nodes = nodes, nodeProf = nodeProf, effKph = effKph,
      classBase = classBase, profMissing = profMissing,
      paceFactor = paceFactor, paceNote = paceNote,
      measuredTTK = measuredTTK, measuredN = measuredN }
end


-- v0.4.0 session-length ranking (the tester): effective value for the
-- chosen session = farm g/hr x farm minutes after travel+setup;
-- effective g/hr spreads that over the whole session incl. travel.
local travelMinCache = {}
local function TravelMinutes(farm)
  local curZone = (GetRealZoneText and Safe(GetRealZoneText))
                  or (GetZoneText and Safe(GetZoneText)) or "?"
  local _, _, hearthReady = HearthInfo()
  local key = farm.zone .. "|" .. curZone .. "|" .. tostring(hearthReady)
  if travelMinCache[key] ~= nil then return travelMinCache[key] end
  local plan = TravelPlan(farm, true)
  local mins = plan and plan.totalMin or 0
  travelMinCache[key] = mins
  return mins
end
local function EffectiveValue(farm)
  local value = FarmValue(farm)
  local sessionMin = (db and db.settings and db.settings.sessionMinutes) or 60
  local travel = TravelMinutes(farm)
  local setup = farm.kind == "dungeon" and 3 or 2
  local farmMin = math.max(0, sessionMin - travel - setup)
  local netGold = value * farmMin / 60
  local effGph = sessionMin > 0 and netGold / (sessionMin / 60) or 0
  return effGph, {
    value = value, sessionMin = sessionMin, travelMin = travel,
    setupMin = setup, farmMin = farmMin, netGold = netGold,
    travelHeavy = sessionMin > 0 and (travel / sessionMin) > 0.4,
  }
end

local function FilteredFarms()
  local out = {}
  local data = {}
  for _, f in ipairs((ForeverFarmData and ForeverFarmData.farms) or {}) do
    -- old modeled mining entries superseded by computed routes,
    -- except Mount Hyjal (no node data in reference set)
    if not (f.kind == "mining" and f.zone ~= "Mount Hyjal"
            and ForeverFarmRoutes) then
      data[#data + 1] = f
    end
  end
  for _, r in ipairs((ForeverFarmRoutes and ForeverFarmRoutes.routes) or {}) do
    data[#data + 1] = r
  end
  for _, f in ipairs((ForeverFarmClassFarms and ForeverFarmClassFarms.farms) or {}) do
    data[#data + 1] = f
  end
  for _, f in ipairs(data) do
    local kindOk = filterKind == "all" or filterKind == "rotation"
      or f.kind == filterKind
      or (filterKind == "skinning" and f.skin ~= nil)
    local searchOk = searchText == "" or
      f.name:lower():find(searchText, 1, true) or
      f.zone:lower():find(searchText, 1, true)
    if not searchOk then
      for _, d in ipairs(f.drops or {}) do
        if d.name:lower():find(searchText, 1, true) then searchOk = true break end
      end
    end
    if not searchOk and f.skin and
       (f.skin.leather:lower():find(searchText, 1, true) or
        (f.skin.extra and f.skin.extra:lower():find(searchText, 1, true))) then
      searchOk = true
    end
    if not searchOk then
      local badge = ClassBadge(f)
      if badge and badge:lower():find(searchText, 1, true) then searchOk = true end
    end
    if not searchOk then
      for _, req in ipairs(FarmReqs(f)) do
        if req.label and req.label:lower():find(searchText, 1, true) then
          searchOk = true break
        end
      end
    end
    if not searchOk and f.counts then
      for _, d in ipairs(f.counts) do
        if d.name:lower():find(searchText, 1, true) then searchOk = true break end
      end
    end
    local tag = FarmTag(f)
    local superseded = tag and tag.supersededFor and CharClass()
                       and tag.supersededFor[CharClass()]
    local classOk = (ClassSuitable(f)
      or (db and db.settings and db.settings.showOtherClasses))
      and not superseded
    if kindOk and searchOk and classOk then out[#out + 1] = f end
  end
  travelMinCache = {}
  for _, f in ipairs(out) do
    f._value, f._eff = EffectiveValue(f)
  end
  table.sort(out, function(a, b) return (a._value or 0) > (b._value or 0) end)
  if filterKind == "rotation" and #out > 0 then
    -- Rotation trio: 3 varied farms (different zone + type) within
    -- ~15% of top stacked g/hr, shuffled by seed so sessions vary.
    local top = out[1]._value
    local pool, rest = {}, {}
    for _, f in ipairs(out) do
      if f._value >= top * 0.85 then pool[#pool + 1] = f
      else rest[#rest + 1] = f end
    end
    local seed = (db and db.rotationSeed) or 1
    local function shuffled(t)
      local c = {}
      for i, v in ipairs(t) do c[i] = v end
      local s = seed * 1103515245 + 12345
      for i = #c, 2, -1 do
        s = (s * 1103515245 + 12345) % 2147483648
        local j = (s % i) + 1
        c[i], c[j] = c[j], c[i]
      end
      return c
    end
    local trio, usedZone, usedKind = {}, {}, {}
    local function tryPick(list)
      for _, f in ipairs(list) do
        if #trio >= 3 then return end
        if not usedZone[f.zone] and not usedKind[f.kind] then
          trio[#trio + 1] = f; usedZone[f.zone] = true; usedKind[f.kind] = true
        end
      end
    end
    tryPick(shuffled(pool))
    if #trio < 3 then tryPick(shuffled(rest)) end  -- widen if pool too thin
    if #trio < 3 then
      for _, f in ipairs(out) do
        if #trio >= 3 then break end
        local dup = false
        for _, t in ipairs(trio) do if t == f then dup = true end end
        if not dup then trio[#trio + 1] = f end
      end
    end
    table.sort(trio, function(a, b) return a._value > b._value end)
    return trio
  end
  return out
end

local RefreshPanel  -- forward

-- v0.9.0 tab state: panelTab is the visible tab; filterKind stays
-- the list kind the row builders expect (farm type on Farms tab).
local function SetPanelTab(tab)
  local valid = { farms = true, quests = true, reps = true,
                  profs = true, settings = true }
  if not valid[tab] then tab = "farms" end
  panelTab = tab
  if db and db.settings then db.settings.panelTab = tab end
  if tab == "farms" then filterKind = farmKind
  elseif tab == "settings" then filterKind = "settings"
  else filterKind = tab end
  if panel and panel:IsShown() then RefreshPanel() end
end


----------------------------------------------------------------------
-- v0.9.3 readable expanded rows + resizable panel.
-- Expanded detail is built as sections / bullets / table rows
-- (left label, right-aligned value) instead of one wall of text.
-- Headers 13 gold, body 12 parchment, secondary 11 muted, zebra
-- bands on table rows, long lists capped with Show all.
----------------------------------------------------------------------
local showAllDetails = {}

local function PanelContentWidth()
  if panel and panel.GetWidth then
    local w = panel:GetWidth() or 560
    return math.max(440, math.floor(w - 60))
  end
  return 500
end

local function DetailFont(fs, size)
  return FF.StyleText(fs, size or 12,
                   (size or 12) <= 11 and FF.MUTED_RGB or FF.PARCH_RGB)
end

local function DetailEstHeight(text, width, size)
  local plain = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local chars = math.max(18, math.floor(width / (size * 0.52)))
  local lines = 0
  for part in (plain .. "\n"):gmatch("(.-)\n") do
    lines = lines + math.max(1, math.ceil(#part / chars))
  end
  return lines * (size + 5)
end


-- v0.9.5: row header owns expand/collapse. Toggle reads CURRENT
-- expandedName at click time (not a captured flag, which went stale
-- if a rebuild was interrupted -> row could swap but never collapse),
-- and the header sits above all detail frames so nothing covers it.
-- v1.0.0 row chrome: warm stone rows, gold border + left accent
-- bar when expanded, hover lift on the header strip.
FF.StyleRow = function(row, expanded, featured)
  if row.SetBackdrop then
    row:SetBackdrop({ bgFile = "Interface\Tooltips\UI-Tooltip-Background",
                      edgeFile = "Interface\Tooltips\UI-Tooltip-Border",
                      edgeSize = 12,
                      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  local base = expanded and { 0.17, 0.13, 0.05, 0.96 }
    or featured and { 0.11, 0.10, 0.04, 0.95 }
    or { 0.06, 0.05, 0.035, 0.88 }
  local hover = expanded and { 0.21, 0.16, 0.06, 0.98 }
    or { 0.11, 0.085, 0.04, 0.94 }
  row._ffBase, row._ffHover = base, hover
  if row.SetBackdropColor then
    row:SetBackdropColor(base[1], base[2], base[3], base[4])
  end
  if row.SetBackdropBorderColor then
    if expanded then row:SetBackdropBorderColor(1, 0.82, 0, 0.55)
    else row:SetBackdropBorderColor(0.62, 0.56, 0.44, 0.28) end
  end
  if expanded then
    local accent = row:CreateTexture(nil, "OVERLAY")
    accent:SetWidth(3)
    accent:SetPoint("TOPLEFT", 1, -2)
    accent:SetPoint("BOTTOMLEFT", 1, 2)
    FF.ColorTexture(accent, 1, 0.82, 0, 0.9)
  end
  return row
end

local function MakeRowHeader(row, key)
  local headerBtn = CreateFrame("Button", nil, row)
  headerBtn:SetPoint("TOPLEFT", 0, 0)
  headerBtn:SetPoint("TOPRIGHT", 0, 0)
  headerBtn:SetHeight(26)
  if headerBtn.EnableMouse then headerBtn:EnableMouse(true) end
  if headerBtn.RegisterForClicks then
    Safe(headerBtn.RegisterForClicks, headerBtn, "AnyUp")
  end
  if headerBtn.SetFrameLevel and row.GetFrameLevel then
    Safe(headerBtn.SetFrameLevel, headerBtn, (row:GetFrameLevel() or 1) + 50)
  end
  headerBtn:SetScript("OnClick", function()
    if expandedName == key then expandedName = nil
    else expandedName = key end
    RefreshPanel()
  end)
  headerBtn:SetScript("OnEnter", function()
    local c = row._ffHover
    if c and row.SetBackdropColor then
      row:SetBackdropColor(c[1], c[2], c[3], c[4])
    end
  end)
  headerBtn:SetScript("OnLeave", function()
    local c = row._ffBase
    if c and row.SetBackdropColor then
      row:SetBackdropColor(c[1], c[2], c[3], c[4])
    end
  end)
  return headerBtn
end

local function NewDetail(row, key)
  local width = (row.GetWidth and row:GetWidth()) or PanelContentWidth()
  local d = { row = row, key = key, width = width, inner = width - 20,
              y = -34, zebra = false }
  function d:Section(title)
    if self.y < -34 then self.y = self.y - 8 end
    local band = CreateFrame("Frame", nil, self.row, "BackdropTemplate")
    if band.EnableMouse then band:EnableMouse(false) end
    band:SetSize(self.inner, 24)
    band:SetPoint("TOPLEFT", 10, self.y)
    if band.SetBackdrop then
      band:SetBackdrop({ bgFile = "Interface\Tooltips\UI-Tooltip-Background",
                         edgeFile = "Interface\Tooltips\UI-Tooltip-Border",
                         edgeSize = 8,
                         insets = { left = 2, right = 2, top = 2, bottom = 2 } })
      band:SetBackdropColor(0.20, 0.14, 0.04, 0.92)
      if band.SetBackdropBorderColor then
        band:SetBackdropBorderColor(1, 0.82, 0, 0.35)
      end
    end
    local tick = band:CreateTexture(nil, "OVERLAY")
    tick:SetSize(3, 16)
    tick:SetPoint("LEFT", 4, 0)
    FF.ColorTexture(tick, 1, 0.82, 0, 0.95)
    local fs = band:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    FF.StyleText(fs, 13, FF.GOLD_RGB)
    fs:SetPoint("LEFT", 13, 0)
    fs:SetPoint("RIGHT", -8, 0)
    fs:SetJustifyH("LEFT"); fs:SetWordWrap(false)
    if fs.SetMaxLines then Safe(fs.SetMaxLines, fs, 1) end
    fs:SetText(GOLD .. "» " .. title:upper() .. "|r")
    self.y = self.y - 29
    self.zebra = false
  end
  function d:Bullet(text, size)
    size = size or 12
    local h = math.max(19, DetailEstHeight(text, self.inner - 20, size) + 4)
    local dot = self.row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    DetailFont(dot, size)
    dot:SetPoint("TOPLEFT", 14, self.y - 2)
    dot:SetText(GOLD .. "•|r")
    local fs = self.row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    DetailFont(fs, size)
    fs:SetPoint("TOPLEFT", 28, self.y - 2)
    fs:SetWidth(self.inner - 24)
    fs:SetJustifyH("LEFT"); fs:SetWordWrap(true)
    fs:SetText(text)
    if fs.GetStringHeight then
      local sh = Safe(fs.GetStringHeight, fs)
      if sh and sh + 6 > h then h = sh + 6 end
    end
    self.y = self.y - h - 2
  end
  function d:Note(text) self:Bullet(text, 11) end
  function d:Table(left, right, rightWidth, iconID)
    rightWidth = rightWidth or 132
    local leftWidth = math.max(160, self.inner - rightWidth - 24)
    local icon = FF.ItemIconTexture(iconID)
    local h = math.max(icon and 23 or 20,
      DetailEstHeight(left, leftWidth - (icon and 22 or 0), 12) + 6,
      DetailEstHeight(right, rightWidth, 12) + 6)
    if self.zebra then
      local band = CreateFrame("Frame", nil, self.row, "BackdropTemplate")
    if band.EnableMouse then band:EnableMouse(false) end
      band:SetSize(self.inner, h)
      band:SetPoint("TOPLEFT", 10, self.y)
      if band.SetBackdrop then
        band:SetBackdrop({ bgFile = "Interface\Tooltips\UI-Tooltip-Background" })
        band:SetBackdropColor(1, 0.9, 0.6, 0.045)
      end
    end
    self.zebra = not self.zebra
    FF.Hairline(self.row, 12, self.y - h, self.inner - 4, 0.10)
    if icon then
      local tex = self.row:CreateTexture(nil, "OVERLAY")
      tex:SetSize(18, 18)
      tex:SetPoint("TOPLEFT", 14, self.y - 2)
      tex:SetTexture(icon)
      if tex.SetTexCoord then tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    end
    local lfs = self.row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    DetailFont(lfs, 12)
    lfs:SetPoint("TOPLEFT", icon and 38 or 16, self.y - 3)
    lfs:SetWidth(leftWidth - (icon and 22 or 0))
    lfs:SetJustifyH("LEFT"); lfs:SetWordWrap(true)
    lfs:SetText(left)
    local rfs = self.row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    FF.StyleText(rfs, 13, FF.GOLD_RGB, true)
    rfs:SetPoint("TOPRIGHT", -16, self.y - 3)
    rfs:SetWidth(rightWidth)
    rfs:SetJustifyH("RIGHT"); rfs:SetWordWrap(true)
    rfs:SetText(right or "")
    if lfs.GetStringHeight then
      local sh = Safe(lfs.GetStringHeight, lfs)
      if sh and sh + 7 > h then h = sh + 7 end
    end
    if rfs.GetStringHeight then
      local sh = Safe(rfs.GetStringHeight, rfs)
      if sh and sh + 7 > h then h = sh + 7 end
    end
    self.y = self.y - h - 1
  end
  -- v1.1.0 quest chain UI: prominent navigate button + chain
  -- toggle on one row under a quest entry.
  function d:QuestActions(navLabel, onNav, chainLabel, onChain)
    local chainW = chainLabel and 196 or 0
    local navW = self.inner - chainW - (chainLabel and 6 or 0)
    local nav = GoldButton(self.row, navLabel, navW, 24)
    nav:SetPoint("TOPLEFT", 10, self.y - 2)
    if nav.SetFrameLevel and self.row.GetFrameLevel then
      Safe(nav.SetFrameLevel, nav, (self.row:GetFrameLevel() or 1) + 20)
    end
    nav:SetScript("OnClick", onNav)
    if chainLabel then
      local btn = GoldButton(self.row, chainLabel, chainW, 24)
      btn:SetPoint("TOPLEFT", 16 + navW, self.y - 2)
      if btn.SetFrameLevel and self.row.GetFrameLevel then
        Safe(btn.SetFrameLevel, btn, (self.row:GetFrameLevel() or 1) + 20)
      end
      btn:SetScript("OnClick", onChain)
    end
    self.y = self.y - 29
  end
  -- Table row with a small Pins button at the right edge.
  function d:StepRow(left, right, onPins)
    local rightWidth = 104
    local pinW = onPins and 56 or 0
    local leftWidth = math.max(160, self.inner - rightWidth - pinW - 24)
    local h = math.max(20,
      DetailEstHeight(left, leftWidth, 12) + 6,
      DetailEstHeight(right, rightWidth, 12) + 6)
    if self.zebra then
      local band = CreateFrame("Frame", nil, self.row, "BackdropTemplate")
      if band.EnableMouse then band:EnableMouse(false) end
      band:SetSize(self.inner, h)
      band:SetPoint("TOPLEFT", 10, self.y)
      if band.SetBackdrop then
        band:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background" })
        band:SetBackdropColor(1, 0.9, 0.6, 0.045)
      end
    end
    self.zebra = not self.zebra
    FF.Hairline(self.row, 12, self.y - h, self.inner - 4, 0.10)
    local lfs = self.row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    DetailFont(lfs, 12)
    lfs:SetPoint("TOPLEFT", 16, self.y - 3)
    lfs:SetWidth(leftWidth)
    lfs:SetJustifyH("LEFT"); lfs:SetWordWrap(true)
    lfs:SetText(left)
    local rfs = self.row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    FF.StyleText(rfs, 13, FF.GOLD_RGB, true)
    rfs:SetPoint("TOPRIGHT", -(16 + pinW), self.y - 3)
    rfs:SetWidth(rightWidth)
    rfs:SetJustifyH("RIGHT"); rfs:SetWordWrap(true)
    rfs:SetText(right or "")
    if lfs.GetStringHeight then
      local sh = Safe(lfs.GetStringHeight, lfs)
      if sh and sh + 7 > h then h = sh + 7 end
    end
    if onPins then
      local btn = GoldButton(self.row, "Pins", 52, 20)
      btn:SetPoint("TOPRIGHT", -12, self.y - 2)
      if btn.SetFrameLevel and self.row.GetFrameLevel then
        Safe(btn.SetFrameLevel, btn, (self.row:GetFrameLevel() or 1) + 20)
      end
      btn:SetScript("OnClick", onPins)
    end
    self.y = self.y - h - 1
  end
  function d:ShowAll(total, shown, label, stateKey)
    if not total or total <= shown then return end
    stateKey = stateKey or self.key
    local btn = GoldButton(self.row,
      showAllDetails[stateKey] and "Show fewer"
        or ("Show all " .. total .. (label and (" " .. label) or "")),
      150, 20)
    btn:SetPoint("TOPLEFT", 12, self.y - 2)
    btn:SetScript("OnClick", function()
      showAllDetails[stateKey] = not showAllDetails[stateKey]
      RefreshPanel()
    end)
    self.y = self.y - 27
  end
  function d:Finish(footerHeight)
    return -self.y + (footerHeight or 12)
  end
  return d
end

local function DetailLimit(key, total, cap)
  if showAllDetails[key] then return total end
  return math.min(total, cap or 10)
end

local function BuildRow(parent, farm, rank, y)
  local expanded = expandedName == farm.name
  local row = CreateFrame("Button", nil, parent, "BackdropTemplate")
  row:SetSize(PanelContentWidth(), expanded and 0 or 26)  -- height set below when expanded
  row:SetPoint("TOPLEFT", 0, y)
  FF.StyleRow(row, expanded)
  -- v0.3.4: explicit header strip owns the expand/collapse click.
  -- (Whole-row OnClick proved unreliable once expanded - child
  -- buttons/body covered it and stale rows could linger on top.)
  local headerBtn = MakeRowHeader(row, farm.name)
  local head = headerBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  FF.StyleText(head, 13, FF.PARCH_RGB)
  head:SetPoint("TOPLEFT", 10, -6)
  -- Reserve a fixed right column for the g/hr value so long titles
  -- truncate (ellipsis) instead of running underneath it.
  head:SetPoint("TOPRIGHT", -92, -6)
  head:SetJustifyH("LEFT")
  head:SetWordWrap(false)
  if head.SetMaxLines then Safe(head.SetMaxLines, head, 1) end
  local effValue, eff = EffectiveValue(farm)
  if farm.waypoints then
    local top = {}
    for i = 1, math.min(2, #(farm.counts or {})) do
      top[#top + 1] = farm.counts[i].name
    end
    head:SetText(string.format("%s%s #%d|r %s%s|r %s· %s · %d spawns|r",
      GOLD, expanded and "▾" or "▸", rank, PARCH, farm.name, MUTED,
      table.concat(top, ", "), farm.nodes or 0))
  else
    local badge = ClassBadge(farm)
    head:SetText(string.format("%s%s #%d|r %s%s|r %s· %s · lvl %d%s|r",
      GOLD, expanded and "▾" or "▸", rank, PARCH, farm.name, MUTED, farm.zone, farm.level or 0,
      (badge and (" · [" .. badge .. "]") or "") ..
      (eff.travelHeavy and (" · travel-heavy for " .. eff.sessionMin .. "m") or "")))
  end
  local gph = headerBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  FF.StyleText(gph, 13, FF.GOLD_RGB, true)
  gph:SetPoint("TOPRIGHT", -10, -6)
  gph:SetWidth(78)
  gph:SetJustifyH("RIGHT")
  gph:SetWordWrap(false)
  local totalValue, stack = FarmValue(farm)
  farm._value, farm._eff = effValue, eff
  gph:SetText(string.format("%s%.1fg|r%s/hr|r", GOLD, effValue, MUTED))
  local height = 26
  if expanded then
    local d = NewDetail(row, "farm:" .. farm.name)
    d:Section("Summary")
    if farm.note and farm.note ~= "" then
      d:Bullet(MUTED .. farm.note .. "|r")
    end
    do
      local badge = ClassBadge(farm)
      local mine = CharClass()
      if badge then
        d:Table(PARCH .. "Class|r",
          PARCH .. badge .. "|r" .. MUTED ..
          (mine and (" (you: " .. (CLASS_NAMES[mine] or mine) .. ")") or "") .. "|r", 190)
      elseif farm.kind == "open" and mine then
        local pace = ForeverFarmClassFarms and ForeverFarmClassFarms.openPace
                     and ForeverFarmClassFarms.openPace[mine]
        if pace then
          d:Bullet(MUTED .. (CLASS_NAMES[mine] or mine) ..
            " pace: " .. pace.note .. "|r")
        end
      end
      local tag = FarmTag(farm)
      if tag and tag.classNote then d:Note(MUTED .. tag.classNote .. "|r") end
      for _, req in ipairs(FarmReqs(farm)) do
        local met = ReqMet(req)
        local mark = met == true and "|cff1eff00[ok]|r"
                  or met == false and "|cffff4040[missing]|r"
                  or MUTED .. "[check]|r"
        d:Table(PARCH .. req.label .. "|r", mark, 90)
      end
      if stack.classBase then
        d:Table(PARCH .. "Class-specific base|r",
          GOLD .. string.format("%.1fg/hr|r", stack.classBase))
      end
      if stack.profMissing then
        d:Note(MUTED .. "Value reduced: no " .. stack.profMissing ..
          " (top end needs it)|r")
      end
      if stack.paceFactor then
        d:Table(PARCH .. "Pace|r", string.format("%sx%.2f|r %s%s|r",
          GOLD, stack.paceFactor, MUTED, stack.paceNote or "class pace"))
      end
    end
    d:Table(PARCH .. "Session " .. eff.sessionMin .. " min|r",
      string.format("%snet ~%.1fg|r %s(%.1fg/hr eff.)|r",
        GOLD, eff.netGold, MUTED, effValue), 190)
    d:Bullet(string.format(
      "%sTravel ~%.0fm + setup %dm -> %.0fm farming%s|r",
      eff.travelHeavy and "|cffff4040" or MUTED, eff.travelMin,
      eff.setupMin, eff.farmMin,
      eff.travelHeavy and (" - travel-heavy for " .. eff.sessionMin .. "m") or ""), 11)
    if farm.drops and #farm.drops > 0 then
      d:Section("Drops")
      local limit = DetailLimit(d.key, #farm.drops, 10)
      for i = 1, limit do
        local drop = farm.drops[i]
        local dropID = drop.id or (ForeverFarmPrices
          and ForeverFarmPrices.ItemIDByName
          and ForeverFarmPrices.ItemIDByName(drop.name))
        local quality = nil
        if dropID then
          local qfn = C_Item and C_Item.GetItemQualityByID
          if qfn then quality = Safe(qfn, dropID) end
          if not quality and GetItemInfo then
            local _, _, q = Safe(GetItemInfo, dropID)
            quality = q
          end
        end
        if not quality then
          quality = 1
          if drop.price and drop.price >= 100000 then quality = 4
          elseif drop.price and drop.price >= 20000 then quality = 3
          elseif drop.price and drop.price >= 5000 then quality = 2 end
        end
        d:Table(string.format("|c%s%s|r",
            RARITY[quality] or RARITY[1], drop.name),
          string.format("%s%.2g%%|r %s·|r %s%s|r",
            PARCH, drop.chance or 0, MUTED, GOLD, Money(drop.price)),
          150, dropID)
      end
      d:ShowAll(#farm.drops, limit, "drops")
    end
    if farm.waypoints then
      d:Section("Node spawns")
      local counts = farm.counts or {}
      local limit = DetailLimit(d.key .. ":nodes", #counts, 10)
      for i = 1, limit do
        local c = counts[i]
        d:Table(PARCH .. c.name .. "|r",
          string.format("%s%d pts|r %s· ~%s/node|r",
            PARCH, c.count, MUTED, Money(c.val)), 170,
          ForeverFarmPrices and ForeverFarmPrices.ItemIDByName
            and ForeverFarmPrices.ItemIDByName(c.name))
      end
      d:ShowAll(#counts, limit, "node types", d.key .. ":nodes")
      d:Section("Route")
      d:Table(PARCH .. "Loop|r", string.format("%s~%s min|r %s· ~%s harvests/pass|r",
        GOLD, tostring(farm.loopMin), MUTED, tostring(farm.expHarvests)), 190)
      d:Table(PARCH .. "Value per pass|r",
        GOLD .. "~" .. tostring(farm.loopVal) .. "g|r" ..
        MUTED .. " after competition haircut|r", 190)
      d:Note(MUTED .. "Full-map, terrain-followable loop. Estimate: ~12 min node respawn, 35% competition.|r")
      d:Table(PARCH .. "Fly to|r", PARCH .. (farm.fp or "?") .. "|r", 190)
    end
    local travelLines = TravelPlanText(farm)
    if travelLines and #travelLines > 0 then
      d:Section("Travel")
      for _, l in ipairs(travelLines) do d:Bullet(GOLD .. l .. "|r") end
    end
    if farm.skin then
      local sk = farm.skin
      d:Section("Skinning")
      d:Table(PARCH .. sk.leather .. " ~" .. string.format("%.1f", sk.qty) .. "|r",
        GOLD .. Money(sk.price) .. "|r", 130,
        ForeverFarmPrices and ForeverFarmPrices.ItemIDByName
          and ForeverFarmPrices.ItemIDByName(sk.leather))
      d:Bullet(MUTED .. sk.hide .. " " .. sk.hideChance .. "%" ..
        (sk.extra and (" · " .. sk.extra .. " " .. sk.extraChance .. "%") or "") .. "|r", 11)
    end
    d:Section("Value stack")
    d:Table(PARCH .. "Drops / cloth / vendor|r",
      GOLD .. string.format("%.1fg/hr|r", stack.drops))
    if stack.skin > 0 then
      d:Table(PARCH .. "Skinning|r " .. MUTED .. "(~" ..
          math.floor(stack.effKph + 0.5) .. " kills/hr incl. skin time)|r",
        FF.GREEN .. string.format("+%.1fg/hr|r", stack.skin))
    elseif stack.skinPotential > 0 then
      d:Table(MUTED .. "Skinning potential (" ..
          (KnowsProfession("Skinning") and "toggle off"
           or "requires Skinning") .. ")|r",
        MUTED .. string.format("+%.1fg/hr|r", stack.skinPotential))
    end
    if stack.nodes > 0 then
      d:Table(PARCH .. "Nearby " .. (stack.nodeProf or "") ..
          " nodes|r " .. MUTED .. "(opportunistic, est.)|r",
        FF.GREEN .. string.format("+%.1fg/hr|r", stack.nodes))
    end
    d:Table(GOLD .. "Total at farm|r",
      GOLD .. string.format("%.1fg/hr|r", totalValue))
    if farm.kph and farm.kph > 0 then
      d:Note(MUTED .. "~" .. farm.kph ..
        " kills/hr assumed · drop chances are estimates|r")
    end
    height = d:Finish(38)
    local start = GoldButton(row, "Start Farm", 100, 22)
    start:SetPoint("BOTTOMLEFT", 10, 8)
    start:SetScript("OnClick", function() StartFarm(farm) end)
    local anchor = start
    if farm.kind == "open" then
      local macro = GoldButton(row, "Macro", 80, 22)
      macro:SetPoint("LEFT", start, "RIGHT", 6, 0)
      macro:SetScript("OnClick", function() CreateTargetMacro(farm.name) end)
      anchor = macro
    end
    local pins = GoldButton(row, farm.waypoints and "Route" or "Pins", 70, 22)
    pins:SetPoint("LEFT", anchor, "RIGHT", 6, 0)
    pins:SetScript("OnClick", function() ShowPins(farm) end)
  end
  row:SetHeight(height)
  return row, height
end

----------------------------------------------------------------------
-- v0.6.0 dungeon quest tracker. ALL dungeons with uncompleted
-- quests listed by default (the tester: at 50+ Deadmines still shows
-- if quests not done), sorted by XP still available at your level.
-- XP scaling is Forever's observed table: full to questLevel+5,
-- 80% at +6, 60% at +7, 50% floor at +8 or more. At level 60 XP
-- converts to gold (RewMoneyMaxLevel), shown instead.
----------------------------------------------------------------------
local function QuestDone(id)
  local fn = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted)
             or _G.IsQuestFlaggedCompleted
  if not fn then return false end
  local ok, r = pcall(fn, id)
  return ok and r and true or false
end

----------------------------------------------------------------------
-- v1.1.0 prerequisite chains + next-quest navigation.
-- Data: ForeverFarmQuestChains (tools/gen-quest-chains.py):
-- ordered prereqs for every dungeon/rep quest, kind 1 steps are
-- alternatives (complete ONE per group; usually class/faction
-- variants of the same step, filtered to this character below).
-- Completed steps are skipped via IsQuestFlaggedCompleted.
-- "Navigate to next quest" arms pins + nav arrow + travel plan to
-- the FIRST uncompleted step's pickup (or the target quest when
-- the chain is clear); turning that quest in auto-advances nav
-- to the following step with a chat announcement.
----------------------------------------------------------------------
FF.CLASS_BITS = { WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8,
  PRIEST = 16, SHAMAN = 64, MAGE = 128, WARLOCK = 256, DRUID = 1024 }
FF.RACE_IDS = { Human = 1, Orc = 2, Dwarf = 3, NightElf = 4,
  Scourge = 5, Tauren = 6, Gnome = 7, Troll = 8, Goblin = 9,
  BloodElf = 10, Draenei = 11 }

FF.QuestInfo = function(id)
  local data = ForeverFarmQuestChains
  local t = data and data.quests and data.quests[id]
  if not t then return nil end
  return { id = id, name = t[1], questLevel = t[2], minLevel = t[3],
           pickup = t[4], pickupZone = t[5], pickupX = t[6],
           pickupY = t[7], turnin = t[8], turninZone = t[9],
           turninX = t[10], turninY = t[11], gold60 = t[12],
           xp = t[13], repString = t[14], classMask = t[15] or 0,
           raceMask = t[16] or 0 }
end

FF.QuestRepFor = function(info, factionId)
  if not info or not factionId or not info.repString
     or info.repString == "" then return 0 end
  for fid, val in info.repString:gmatch("(%d+):(%-?%d+)") do
    if tonumber(fid) == factionId then return tonumber(val) or 0 end
  end
  return 0
end

-- Does this quest variant apply to the current character?
FF.QuestVariantOk = function(info)
  if info.classMask and info.classMask > 0 then
    local bit = FF.CLASS_BITS[CharClass() or ""]
    if bit and math.floor(info.classMask / bit) % 2 == 0 then
      return false
    end
  end
  if info.raceMask and info.raceMask > 0 then
    local _, raceFile = Safe(UnitRace, "player")
    local rid = raceFile and FF.RACE_IDS[raceFile]
    if rid then
      -- raceMask may carry faction bits above 2^32; test low bits
      local low = info.raceMask % 4294967296
      if low > 0 and math.floor(low / 2 ^ (rid - 1)) % 2 == 0 then
        return false
      end
    end
  end
  return true
end

-- Ordered prereq steps for a target quest, filtered to this
-- character, each with done/groupDone flags. Alternatives in the
-- same group: completing ANY one satisfies the group.
FF.ChainSteps = function(targetId)
  local data = ForeverFarmQuestChains
  local raw = data and data.chains and data.chains[targetId]
  if not raw then return {} end
  local steps, groupDone, groupSize, seenGroupName = {}, {}, {}, {}
  for _, s in ipairs(raw) do
    local info = FF.QuestInfo(s[1])
    if info and FF.QuestVariantOk(info) then
      local key = s[3] .. ":" .. info.name
      if s[2] == 1 and seenGroupName[key] then
        -- same-name variant in same group: keep first only
      else
        seenGroupName[key] = true
        local done = QuestDone(s[1])
        steps[#steps + 1] = { id = s[1], kind = s[2], group = s[3],
                              info = info, done = done }
        if s[2] == 1 then
          groupSize[s[3]] = (groupSize[s[3]] or 0) + 1
          if done then groupDone[s[3]] = true end
        end
      end
    end
  end
  for _, st in ipairs(steps) do
    st.groupSize = st.kind == 1 and (groupSize[st.group] or 1) or 1
    st.groupDone = st.kind == 1 and groupDone[st.group] or st.done
    st.remaining = not st.done and not st.groupDone
  end
  return steps
end

-- First uncompleted prereq step, or nil when the chain is clear.
FF.NextQuestStep = function(targetId)
  for _, st in ipairs(FF.ChainSteps(targetId)) do
    if st.remaining then return st end
  end
  return nil
end

-- Arm pins + nav arrow + travel plan to a quest pickup.
-- pickup: {name, zone, x, y} (x/y -1 or nil = no exact coords).
FF.NavigateToPickup = function(questName, pickup, force)
  pickup = pickup or {}
  local coords = nil
  if pickup.x and pickup.y and pickup.x > 0 and pickup.y > 0 then
    coords = { { pickup.x, pickup.y } }
  end
  if not pickup.zone or pickup.zone == "" then
    Print("Next quest: " .. questName ..
          (pickup.name and pickup.name ~= ""
           and (" - pickup: " .. pickup.name) or "") ..
          " (no map coords bundled; nav will auto-advance on turn-in).")
    return
  end
  ShowPins({ name = questName, zone = pickup.zone, kind = "open",
             coords = coords }, force)
end

-- Navigate to the next quest in a chain: first uncompleted
-- prereq, else the target quest itself. Remembers the chain so
-- turn-in auto-advances (see FF.ChainNavAdvance).
FF.ArmChainNav = function(targetId, targetName, targetPickup, force)
  local step = FF.NextQuestStep(targetId)
  local steps = FF.ChainSteps(targetId)
  local remaining = 0
  for _, st in ipairs(steps) do
    if st.remaining then remaining = remaining + 1 end
  end
  if step then
    Print(string.format(
      "Navigate to next quest: %s (lvl %d) - %d step%s before %s. " ..
      "Pickup: %s%s. Nav auto-advances on turn-in; /ffarm clear stops it.",
      step.info.name, step.info.questLevel or 0, remaining,
      remaining == 1 and "" or "s", targetName,
      step.info.pickup ~= "" and step.info.pickup or "?",
      step.info.pickupZone ~= ""
        and (" · " .. step.info.pickupZone ..
             (step.info.pickupX > 0
              and (" " .. step.info.pickupX .. ", " .. step.info.pickupY)
              or "")) or ""))
    FF.NavigateToPickup(step.info.name,
      { name = step.info.pickup, zone = step.info.pickupZone,
        x = step.info.pickupX, y = step.info.pickupY }, force)
    chainNav = { targetId = targetId, targetName = targetName,
                 targetPickup = targetPickup, currentId = step.id }
  else
    Print("Prerequisite chain clear - navigate to: " .. targetName ..
          ". Nav auto-advances on turn-in; /ffarm clear stops it.")
    FF.NavigateToPickup(targetName, targetPickup, force)
    chainNav = { targetId = targetId, targetName = targetName,
                 targetPickup = targetPickup, currentId = targetId }
  end
end

-- Auto-advance: called on QUEST_TURNED_IN / QUEST_LOG_UPDATE.
-- If the quest we are navigating to is now complete, re-arm nav
-- to the following step (pins forced, map does NOT pop open) and
-- announce in chat. Chain finished -> announce + clear.
FF.ChainNavAdvance = function(turnedId)
  if not chainNav then return end
  local nav = chainNav
  if turnedId and turnedId ~= nav.currentId
     and not QuestDone(nav.currentId) then
    return
  end
  local function advance()
    if chainNav ~= nav then return end  -- cleared/replaced meanwhile
    if QuestDone(nav.targetId) then
      chainNav = nil
      ClearPins()
      Print("Quest chain complete: " .. nav.targetName ..
            " done. Navigation cleared.")
      if panel and panel:IsShown() then RefreshPanel() end
      return
    end
    local step = FF.NextQuestStep(nav.targetId)
    local nextId = step and step.id or nav.targetId
    if nextId == nav.currentId and not QuestDone(nav.currentId) then
      return  -- completion flag not set yet; next event retries
    end
    Print("Quest complete - next: " ..
          (step and step.info.name or nav.targetName) ..
          (step and (" (toward " .. nav.targetName .. ")")
           or " (chain clear)"))
    FF.ArmChainNav(nav.targetId, nav.targetName, nav.targetPickup, true)
    if panel and panel:IsShown() then RefreshPanel() end
  end
  -- IsQuestFlaggedCompleted can lag the turn-in event slightly.
  if C_Timer and C_Timer.After then C_Timer.After(1, advance)
  else advance() end
end

-- Render navigate button + prerequisite chain under a quest entry.
-- q: quest table with id/name (+ pickup fields as target fallback).
-- opts: { factionId, valueKind = "gold"|"rep", targetGold,
--         targetRep, charLevel }
FF.RenderQuestChain = function(det, q, opts)
  opts = opts or {}
  local steps = FF.ChainSteps(q.id)
  local remaining, seenGroup = {}, {}
  for _, st in ipairs(steps) do
    if st.remaining and not seenGroup[st.group] then
      seenGroup[st.group] = true
      remaining[#remaining + 1] = st
    end
  end
  local targetInfo = FF.QuestInfo(q.id)
  local targetPickup = {
    name = (targetInfo and targetInfo.pickup ~= "" and targetInfo.pickup)
           or q.pickup,
    zone = (targetInfo and targetInfo.pickupZone ~= ""
            and targetInfo.pickupZone) or q.pickupZone,
    x = (targetInfo and targetInfo.pickupX and targetInfo.pickupX > 0
         and targetInfo.pickupX) or q.pickupX,
    y = (targetInfo and targetInfo.pickupY and targetInfo.pickupY > 0
         and targetInfo.pickupY) or q.pickupY,
  }
  local nextStep = remaining[1]
  local navLabel = nextStep
    and ("▶ Navigate to next quest: " .. nextStep.info.name)
    or ("▶ Navigate to: " .. q.name)
  local stateKey = "chain:" .. q.id
  local open = showAllDetails[stateKey] and true or false
  local chainLabel = nil
  if #steps > 0 then
    chainLabel = (open and "▾" or "▸") .. " Prerequisite chain ("
      .. #remaining .. " step" .. (#remaining == 1 and "" or "s") .. ")"
  end
  det:QuestActions(navLabel, function()
    FF.ArmChainNav(q.id, q.name, targetPickup, false)
  end, chainLabel, function()
    showAllDetails[stateKey] = not showAllDetails[stateKey]
    RefreshPanel()
  end)
  if not open or #steps == 0 then return end
  -- Chain totals: remaining steps (alt group counted once) + target.
  local totalGold, totalRep = opts.targetGold or 0, opts.targetRep or 0
  for _, st in ipairs(remaining) do
    totalGold = totalGold + (st.info.gold60 or 0)
    totalRep = totalRep + FF.QuestRepFor(st.info, opts.factionId)
  end
  local totalText = opts.valueKind == "rep"
    and ("+" .. totalRep .. " rep · ~" .. Money(totalGold) .. " gold")
    or ("~" .. Money(totalGold) .. " gold")
  det:Note(GOLD .. "Prerequisite chain (" .. #remaining ..
           " steps left · total " .. totalText .. " incl. target)|r")
  local function stepValue(info)
    if opts.valueKind == "rep" then
      local rep = FF.QuestRepFor(info, opts.factionId)
      if rep ~= 0 then return GOLD .. "+" .. rep .. " rep|r" end
    end
    return GOLD .. Money(info.gold60) .. "|r"
  end
  local function stepLeft(prefix, info, done, highlight)
    local left = string.format("%s %s%s|r %s(lvl %d)|r", prefix,
      done and MUTED or (highlight and GOLD or PARCH), info.name,
      MUTED, info.questLevel or 0)
    if info.pickup and info.pickup ~= "" then
      left = left .. string.format("\n%sPickup: %s%s|r", MUTED,
        info.pickup,
        info.pickupZone ~= "" and (" · " .. info.pickupZone ..
          (info.pickupX > 0
           and (" " .. info.pickupX .. ", " .. info.pickupY) or ""))
        or "")
    end
    if info.turnin and info.turnin ~= ""
       and info.turnin ~= info.pickup then
      left = left .. string.format("\n%sTurn-in: %s%s|r", MUTED,
        info.turnin,
        info.turninZone ~= "" and (" · " .. info.turninZone) or "")
    end
    return left
  end
  local num, altLetter, lastGroup = 0, 0, nil
  for _, st in ipairs(steps) do
    local isAlt = st.kind == 1 and st.groupSize > 1
    local prefix
    if isAlt then
      if st.group ~= lastGroup then
        num = num + 1
        altLetter = 0
        det:Note(MUTED .. num .. ". Complete ONE of:|r")
      end
      altLetter = altLetter + 1
      prefix = GOLD .. "  " .. string.char(96 + altLetter) .. ".|r"
    else
      num = num + 1
      prefix = GOLD .. num .. ".|r"
    end
    lastGroup = st.group
    local mark = st.done and " |cff1eff00[done]|r"
                 or (st.groupDone and " " .. MUTED .. "[skipped]|r" or "")
    local info = st.info
    det:StepRow(stepLeft(prefix, info, st.done or st.groupDone) .. mark,
      stepValue(info),
      (info.pickupX and info.pickupX > 0) and function()
        FF.NavigateToPickup(info.name,
          { name = info.pickup, zone = info.pickupZone,
            x = info.pickupX, y = info.pickupY }, false)
      end or nil)
  end
  -- Target quest last, highlighted.
  num = num + 1
  local tInfo = targetInfo or { name = q.name,
    questLevel = q.questLevel, pickup = targetPickup.name or "",
    pickupZone = targetPickup.zone or "",
    pickupX = targetPickup.x or -1, pickupY = targetPickup.y or -1,
    turnin = "", turninZone = "", gold60 = opts.targetGold or 0 }
  det:StepRow(stepLeft(GOLD .. num .. ".|r", tInfo, false, true) ..
    " " .. GOLD .. "(target quest)|r",
    opts.valueKind == "rep"
      and GOLD .. "+" .. (opts.targetRep or 0) .. " rep|r"
      or GOLD .. Money(opts.targetGold or tInfo.gold60) .. "|r",
    (targetPickup.x and targetPickup.x > 0) and function()
      FF.NavigateToPickup(q.name, targetPickup, false)
    end or nil)
end

-- Debug/testing handle (also handy in-game via /dump).
ForeverFarmDebug = { chainSteps = FF.ChainSteps,
                     nextQuestStep = FF.NextQuestStep,
                     armChainNav = FF.ArmChainNav,
                     renderQuestChain = FF.RenderQuestChain }

local function QuestXPAt(q, charLevel)
  local diff = charLevel - (q.questLevel or 0)
  local pct = 1
  if diff == 6 then pct = 0.8
  elseif diff == 7 then pct = 0.6
  elseif diff >= 8 then pct = 0.5 end
  return math.floor((q.xp or 0) * pct / 5 + 0.5) * 5, pct
end

local function DungeonQuestRows()
  local rows = {}
  if not ForeverFarmDungeonQuests then return rows end
  local charLevel = Safe(UnitLevel, "player") or
    (db and db.character and db.character.level) or 60
  local faction = Safe(UnitFactionGroup, "player") or
    (db and db.character and db.character.faction)
  local class = CharClass()
  for _, d in ipairs(ForeverFarmDungeonQuests) do
    local total, remaining, xpLeft, goldLeft = 0, 0, 0, 0
    local quests = {}
    for _, q in ipairs(d.quests or {}) do
      local okF = not q.faction or not faction or q.faction == faction
      local okC = true
      if q.classes and class then
        okC = false
        for _, c in ipairs(q.classes) do if c == class then okC = true end end
      end
      if okF and okC then
        total = total + 1
        local done = QuestDone(q.id)
        local xp = QuestXPAt(q, charLevel)
        if not done then
          remaining = remaining + 1
          xpLeft = xpLeft + xp
          goldLeft = goldLeft + (q.gold60 or 0)
        end
        quests[#quests + 1] = { q = q, done = done, xpNow = xp }
      end
    end
    local searchOk = searchText == "" or
      d.name:lower():find(searchText, 1, true) or
      d.zone:lower():find(searchText, 1, true)
    local levelOk = true
    if db and db.settings and db.settings.questMyLevel then
      levelOk = charLevel >= d.minLevel - 2 and charLevel <= d.maxLevel + 5
    end
    local hideDone = db and db.settings and db.settings.questHideDone
    if total > 0 and searchOk and levelOk
       and not (hideDone and remaining == 0) then
      rows[#rows + 1] = { dungeon = d, total = total,
        remaining = remaining, xpLeft = xpLeft, goldLeft = goldLeft,
        quests = quests, charLevel = charLevel }
    end
  end
  table.sort(rows, function(a, b)
    local av = a.charLevel >= 60 and a.goldLeft or a.xpLeft
    local bv = b.charLevel >= 60 and b.goldLeft or b.xpLeft
    if av ~= bv then return av > bv end
    return a.dungeon.minLevel < b.dungeon.minLevel
  end)
  return rows
end

local function BuildQuestRow(parent, rowData, rank, y)
  local d = rowData.dungeon
  local expanded = expandedName == ("quests:" .. d.name)
  local row = CreateFrame("Button", nil, parent, "BackdropTemplate")
  row:SetSize(PanelContentWidth(), 26)
  row:SetPoint("TOPLEFT", 0, y)
  FF.StyleRow(row, expanded)
  local headerBtn = MakeRowHeader(row, "quests:" .. d.name)
  local head = headerBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  FF.StyleText(head, 13, FF.PARCH_RGB)
  head:SetPoint("TOPLEFT", 10, -6)
  head:SetPoint("TOPRIGHT", -112, -6)
  head:SetJustifyH("LEFT")
  head:SetWordWrap(false)
  if head.SetMaxLines then Safe(head.SetMaxLines, head, 1) end
  head:SetText(string.format("%s%s #%d|r %s%s|r %s· lvl %d-%d · %d/%d quests left|r",
    GOLD, expanded and "▾" or "▸", rank, PARCH, d.name, MUTED,
    d.minLevel, d.maxLevel, rowData.remaining, rowData.total))
  local val = headerBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  FF.StyleText(val, 13, FF.GOLD_RGB, true)
  val:SetPoint("TOPRIGHT", -10, -6)
  val:SetWidth(98)
  val:SetJustifyH("RIGHT")
  val:SetWordWrap(false)
  if rowData.charLevel >= 60 then
    val:SetText(string.format("%s%s|r%s gold|r", GOLD,
      Money(rowData.goldLeft), MUTED))
  else
    val:SetText(string.format("%s%s|r%s XP|r", GOLD,
      tostring(rowData.xpLeft), MUTED))
  end
  local height = 26
  if expanded then
    local det = NewDetail(row, "quests:" .. d.name)
    det:Section("Summary")
    det:Table(PARCH .. "Entrance|r",
      PARCH .. d.zone .. " " .. d.x .. ", " .. d.y .. "|r", 190)
    det:Note(MUTED .. "XP at your level (Forever scaling: full to +5, 80% +6, 60% +7, 50% floor +8).|r")
    if rowData.charLevel >= 60 then
      det:Note(MUTED .. "At 60 quest XP converts to gold; values show gold instead.|r")
    end
    local sortedQuests = {}
    for _, e in ipairs(rowData.quests) do sortedQuests[#sortedQuests + 1] = e end
    local dqSort = (db.settings and db.settings.repQuestSort) or "rep"
    table.sort(sortedQuests, function(a, b)
      if a.done ~= b.done then return not a.done end
      if dqSort == "level" then
        return (a.q.questLevel or 0) < (b.q.questLevel or 0)
      elseif dqSort == "zone" then
        return (a.q.pickupZone or "") < (b.q.pickupZone or "")
      end
      return (a.xpNow or 0) > (b.xpNow or 0)
    end)
    det:Section("Quests (" .. rowData.remaining .. " left of " ..
      rowData.total .. ")")
    local limit = DetailLimit(det.key, #sortedQuests, 10)
    for i = 1, limit do
      local entry = sortedQuests[i]
      local q = entry.q
      local mark = entry.done and "|cff1eff00[done]|r" or GOLD .. "[ ]|r"
      local value = rowData.charLevel >= 60
        and Money(q.gold60) or ((q.xpEst and "~" or "") .. entry.xpNow .. " XP")
      local left = string.format("%s %s%s|r %s(lvl %d, req %d)|r",
        mark, entry.done and MUTED or PARCH, q.name, MUTED,
        q.questLevel, q.minLevel)
      if q.pickup then
        left = left .. string.format("\n%sPickup: %s%s|r", MUTED, q.pickup,
          q.pickupZone and (" · " .. q.pickupZone ..
            (q.pickupX and q.pickupX >= 0
             and (" " .. q.pickupX .. ", " .. q.pickupY) or "")) or "")
      end
      det:Table(left, GOLD .. value .. "|r", 110)
      if not entry.done then
        -- v1.1.0: full prerequisite chain + navigate-to-next-quest
        -- (replaces the old "Chain: finish quest #### first" note).
        FF.RenderQuestChain(det, q, {
          valueKind = rowData.charLevel >= 60 and "gold" or "gold",
          targetGold = q.gold60 or 0,
          charLevel = rowData.charLevel })
      end
    end
    det:ShowAll(#sortedQuests, limit, "quests")
    height = det:Finish(38)
    local pins = GoldButton(row, "Entrance pins", 110, 22)
    pins:SetPoint("BOTTOMLEFT", 10, 8)
    pins:SetScript("OnClick", function()
      ShowPins({ name = d.name .. " entrance", zone = d.zone,
                 kind = "dungeon", coords = { { d.x, d.y } } })
    end)
  end
  row:SetHeight(height)
  return row, height
end

----------------------------------------------------------------------
-- v0.7.0 professions module.
--  Get recipes: unlearned recipes for your professions ranked by
--    profit/craft (output after 5% AH cut - mat cost) x frequency,
--    with acquisition sources (AH/vendor/rep/quest/drop/trainer).
--    Frequency = units listed in latest AHledger scan (supply
--    proxy, NOT sales: high can mean popular or saturated).
--  Craft with my mats: known recipes only, recursive base mats
--    (Dense Stone + Thorium Ore -> powder + bar -> Thorium
--    Shells), craft value vs selling the consumed mats raw.
-- Prices from active source (Auctionator/AHledger Auto).
----------------------------------------------------------------------
local profView = "craft"  -- "craft" | "buy" (Get recipes)
local FactionStanding, STANDING_NAMES  -- defined with Reps below

local function ProfData()
  return ForeverFarmProfessions
end

local function ItemName(id)
  local d = ProfData()
  return (d and d.items and d.items[id]) or ("item " .. tostring(id))
end


----------------------------------------------------------------------
-- v0.9.8 recipe acquisition sources (ForeverFarmRecipeSources):
-- AH schematic / vendor / reputation vendor / quest / mob drop /
-- trainer, so Get recipes is useful even when nothing is worth
-- buying on the AH (or no scan prices exist yet).
----------------------------------------------------------------------
local SOURCE_FILTERS = {
  { value = "all", label = "All sources" },
  { value = "ah", label = "AH schematic" },
  { value = "vendor", label = "Vendor" },
  { value = "rep", label = "Reputation" },
  { value = "quest", label = "Quest" },
  { value = "drop", label = "Drop farm" },
  { value = "trainer", label = "Trainer" },
}

local function RecipeSources(rec)
  local out = {}
  local data = ForeverFarmRecipeSources
  local raw = data and data.byRecipe and data.byRecipe[rec.id]
  if raw then
    for _, t in ipairs(raw) do
      out[#out + 1] = { kind = t[1], name = t[2], zone = t[3],
                        x = t[4], y = t[5], e1 = t[6], e2 = t[7],
                        side = t[8] }
    end
  end
  return out
end

local function SourceKindSet(rec, sources)
  local set = {}
  if rec.schematic then set.ah = true end
  for _, src in ipairs(sources) do set[src.kind] = true end
  return set
end

local function RepSourceInfo(src)
  -- Returns factionName, standingName, met (true/false/nil unknown)
  local fid = math.floor((src.e2 or 0) / 10)
  local need = (src.e2 or 0) % 10
  local data = ForeverFarmRecipeSources
  local fname = (data and data.factions and data.factions[fid])
                or ("Faction " .. fid)
  local sname = (STANDING_NAMES and STANDING_NAMES[need]) or "?"
  local met = nil
  if FactionStanding then
    local sid = FactionStanding(fid, fname)
    if sid then met = sid >= need end
  end
  return fname, sname, met, need
end

local function SourceLine(src)
  local where = src.zone ~= "" and (" · " .. src.zone) or ""
  local side = src.side == "H" and " (Horde)" or ""
  if src.kind == "vendor" then
    return "Vendor: " .. src.name .. where
      .. (src.e1 > 0 and (" · " .. Money(src.e1)) or "") .. side
  elseif src.kind == "rep" then
    local fname, sname, met = RepSourceInfo(src)
    return fname .. " " .. sname
      .. (met == true and " (met)" or met == false and " (not met)" or "")
      .. ": " .. src.name .. where
      .. (src.e1 > 0 and (" · " .. Money(src.e1)) or "") .. side
  elseif src.kind == "quest" then
    return "Quest: " .. src.name .. where .. side
  elseif src.kind == "drop" then
    local chance = src.e1 > 0
      and string.format("%.2f%%", src.e1 / 100) or "drop"
    return "Farm: " .. src.name .. where .. " · " .. chance
      .. (src.e2 > 0 and (" · lvl " .. src.e2) or "") .. side
  elseif src.kind == "trainer" then
    return "Trainer: " .. src.name .. where
      .. (src.e1 > 0 and (" · " .. Money(src.e1)) or "") .. side
  end
  return src.name .. where
end

-- Best acquisition to headline a row: the filtered kind if one is
-- selected, else met-rep/vendor/trainer/quest/drop/unmet-rep, else AH.
local function HeadlineSource(rowData)
  local filter = (db.settings and db.settings.profSource) or "all"
  if filter ~= "all" and filter ~= "ah" then
    for _, src in ipairs(rowData.sources) do
      if src.kind == filter then return src end
    end
  end
  local rank = { vendor = 2, trainer = 3, quest = 4, drop = 5 }
  local best, bestRank = nil, 99
  for _, src in ipairs(rowData.sources) do
    local r = rank[src.kind] or 6
    if src.kind == "rep" then
      local _, _, met = RepSourceInfo(src)
      r = met == false and 7 or 1
    end
    if src.side == "H" then r = r + 10 end
    if r < bestRank then best, bestRank = src, r end
  end
  return best
end

local function VendorPrice(id)
  if not GetItemInfo then return nil end
  local _, _, _, _, _, _, _, _, _, _, sell = Safe(GetItemInfo, id)
  if sell and sell > 0 then return sell end
  return nil
end

-- Net unit value if sold: AH after 5% cut, else vendor, else nil.
local function SellValue(id)
  local ah = ForeverFarmPrices and ForeverFarmPrices.PriceByID
             and ForeverFarmPrices.PriceByID(id)
  local vendor = VendorPrice(id)
  local ahNet = ah and ah * 0.95 or nil
  if ahNet and vendor then return math.max(ahNet, vendor), ah, vendor end
  return ahNet or vendor, ah, vendor
end

-- Buy cost of a mat at AH (no cut for buyer), vendor fallback x1.25
-- is unknown, so vendor-only mats cost their vendor price (floor).
local function MatCost(id)
  local ah = ForeverFarmPrices and ForeverFarmPrices.PriceByID
             and ForeverFarmPrices.PriceByID(id)
  if ah then return ah end
  return VendorPrice(id)
end

local function CharProfessions()
  -- name -> skill, live first, scan fallback
  local out = {}
  if GetProfessions and GetProfessionInfo then
    local idxs = { Safe(GetProfessions) }
    for _, idx in ipairs(idxs) do
      if idx then
        local name, _, skill = Safe(GetProfessionInfo, idx)
        if name and not IsSecret(name) then out[name] = skill or 0 end
      end
    end
  end
  if not next(out) then
    local profs = db and db.character and db.character.professions
    if type(profs) == "table" then
      for _, p in ipairs(profs) do
        if type(p) == "table" and p.name then out[p.name] = p.skill or 0 end
      end
    end
  end
  return out
end

-- v0.9.7 known-recipe sync. Bug fixed: the old code trusted the
-- live C_TradeSkillUI.GetRecipeInfo sweep and, if ANY recipe
-- answered, ignored persisted known names -- so a known Mining
-- smelt (whose recipeID the sweep did not report learned) was
-- recommended for buying. Now every source is UNIONED, matching
-- is by recipe ID, product item ID, and normalized name (so
-- "Smelt Thorium" / "Thorium Bar" style variants still match),
-- and a positive spellbook check (IsPlayerSpell) also excludes.
local knownCache, knownCacheAt = nil, 0

local function NormalizeRecipeName(name)
  if type(name) ~= "string" or IsSecret(name) then return nil end
  local n = name:lower():gsub("[^%a%d]", "")
  if n == "" then return nil end
  return n
end

-- Name variants: full name plus the name with a leading craft
-- verb stripped ("smeltthorium" -> "thorium"), so a captured
-- product-style name can match a verb-style recipe name and
-- vice versa. Product-name matching below covers the rest.
local function AddKnownName(set, name)
  local n = NormalizeRecipeName(name)
  if not n then return end
  set["name:" .. n] = true
  for _, verb in ipairs({ "smelt", "create", "transmute" }) do
    if n:sub(1, #verb) == verb and #n > #verb then
      set["name:" .. n:sub(#verb + 1)] = true
    end
  end
end

local function KnownStore()
  -- Persisted per-profession known set in SavedVariables:
  -- db.knownRecipes = { ids={}, names={}, products={},
  --   byProfession={ [prof]={ids,names,products,syncedAt,count} } }
  if not db then return nil end
  db.knownRecipes = db.knownRecipes or {}
  local k = db.knownRecipes
  k.ids = k.ids or {}; k.names = k.names or {}
  k.products = k.products or {}; k.byProfession = k.byProfession or {}
  return k
end

local function CurrentProfessionName()
  if C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo then
    local info = Safe(C_TradeSkillUI.GetBaseProfessionInfo)
    if type(info) == "table" then
      local nm = info.professionName or info.parentProfessionName
      if nm and not IsSecret(nm) then return nm end
    end
  end
  if GetTradeSkillLine then
    local nm = Safe(GetTradeSkillLine)
    if nm and not IsSecret(nm) then return nm end
  end
  if C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillLine then
    local nm = Safe(C_TradeSkillUI.GetTradeSkillLine)
    if nm and not IsSecret(nm) then return nm end
  end
  return nil
end

local function LinkItemID(link)
  if type(link) ~= "string" or IsSecret(link) then return nil end
  return tonumber(link:match("|Hitem:(%d+)") or "")
end

-- Capture known recipes from the open profession window (modern
-- C_TradeSkillUI first, legacy trade-skill APIs second). Called
-- on TRADE_SKILL_* / SKILL_LINES_CHANGED events. Mining smelts
-- come through the same window, so they sync like any recipe.
local function CaptureKnownRecipes()
  local store = KnownStore()
  if not store then return 0 end
  local profName = CurrentProfessionName()
  local bucket = nil
  if profName then
    store.byProfession[profName] = store.byProfession[profName] or
      { ids = {}, names = {}, products = {} }
    bucket = store.byProfession[profName]
    bucket.ids = bucket.ids or {}; bucket.names = bucket.names or {}
    bucket.products = bucket.products or {}
  end
  local captured = 0
  local function record(rid, name, productID)
    if rid then
      store.ids[rid] = true
      if bucket then bucket.ids[rid] = true end
    end
    local n = NormalizeRecipeName(name)
    if n then
      store.names[n] = true
      if bucket then bucket.names[n] = true end
      -- legacy flat name set kept for older builds / exports
      db.knownRecipeNames = db.knownRecipeNames or {}
      db.knownRecipeNames[name] = true
    end
    if productID then
      store.products[productID] = true
      if bucket then bucket.products[productID] = true end
    end
    if rid or n or productID then captured = captured + 1 end
  end
  if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs
     and C_TradeSkillUI.GetRecipeInfo then
    for _, rid in ipairs(Safe(C_TradeSkillUI.GetAllRecipeIDs) or {}) do
      local info = Safe(C_TradeSkillUI.GetRecipeInfo, rid)
      if type(info) == "table" and info.learned then
        local productID = info.itemID
        if not productID and C_TradeSkillUI.GetRecipeItemLink then
          productID = LinkItemID(
            Safe(C_TradeSkillUI.GetRecipeItemLink, rid))
        end
        record(rid, info.name, productID)
      end
    end
  end
  if GetNumTradeSkills and GetTradeSkillInfo then
    local n = Safe(GetNumTradeSkills) or 0
    for i = 1, n do
      local name, kind = Safe(GetTradeSkillInfo, i)
      if name and kind ~= "header" and not IsSecret(name) then
        local rid = nil
        if GetTradeSkillRecipeLink then
          local link = Safe(GetTradeSkillRecipeLink, i)
          if type(link) == "string" and not IsSecret(link) then
            rid = tonumber(link:match("|Henchant:(%d+)") or "")
               or tonumber(link:match("|Hspell:(%d+)") or "")
          end
        end
        local productID = GetTradeSkillItemLink
          and LinkItemID(Safe(GetTradeSkillItemLink, i)) or nil
        record(rid, name, productID)
      end
    end
  end
  if bucket and captured > 0 then
    bucket.syncedAt = (time and time()) or 0
    bucket.count = captured
  end
  if captured > 0 then knownCache = nil end
  return captured
end

local function KnownRecipes()
  -- Flat set: [recipeID], ["name:<normalized>"], ["prod:<itemID>"].
  -- ALL sources unioned; no source suppresses another.
  local now = (time and time()) or 0
  if knownCache and now - knownCacheAt < 30 then return knownCache end
  local known, anyLive, count = {}, false, 0
  local function addID(id)
    if id and not known[id] then known[id] = true; count = count + 1 end
  end
  -- Persisted capture (per-profession store + legacy name set)
  local store = db and db.knownRecipes
  if type(store) == "table" then
    for id in pairs(store.ids or {}) do addID(id) end
    for n in pairs(store.names or {}) do
      known["name:" .. n] = true; count = count + 1
    end
    for pid in pairs(store.products or {}) do
      known["prod:" .. pid] = true
    end
  end
  if db and db.knownRecipeNames then
    for n in pairs(db.knownRecipeNames) do
      AddKnownName(known, n); count = count + 1
    end
  end
  local profs = db and db.character and db.character.professions
  local scanNames = profs and profs.knownRecipes
  if type(scanNames) == "table" then
    for _, n in ipairs(scanNames) do
      AddKnownName(known, n); count = count + 1
    end
  end
  -- Live sweep over the catalog: GetRecipeInfo learned flag plus
  -- a positive spellbook check. Positive-only: a recipe the
  -- client does not report never erases a persisted known.
  local d = ProfData()
  if d then
    local spellKnown = IsPlayerSpell or IsSpellKnown
    for _, r in ipairs(d.recipes) do
      local learned = false
      if C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
        local info = Safe(C_TradeSkillUI.GetRecipeInfo, r[1])
        if type(info) == "table" and info.learned ~= nil then
          anyLive = true
          learned = info.learned and true or false
        end
      end
      if not learned and spellKnown then
        learned = Safe(spellKnown, r[1]) and true or false
      end
      if learned then
        addID(r[1]); AddKnownName(known, r[7])
        if r[3] then known["prod:" .. r[3]] = true end
      end
    end
  end
  known._live = anyLive
  known._empty = count == 0
  known._synced = {}
  if type(store) == "table" and type(store.byProfession) == "table" then
    for prof, b in pairs(store.byProfession) do
      if type(b) == "table" and (b.count or 0) > 0 then
        known._synced[prof] = true
      end
    end
  end
  knownCache, knownCacheAt = known, now
  return known
end

local function IsKnownRecipe(known, rec)
  if known[rec.id] then return true end
  if rec.product and known["prod:" .. rec.product] then return true end
  local n = NormalizeRecipeName(rec.name)
  if n and known["name:" .. n] then return true end
  -- product item name vs captured recipe name (and verb variants)
  local pn = NormalizeRecipeName(ItemName(rec.product))
  if pn and known["name:" .. pn] then return true end
  if n then
    for _, verb in ipairs({ "smelt", "create", "transmute" }) do
      if n:sub(1, #verb) == verb and known["name:" .. n:sub(#verb + 1)] then
        return true
      end
    end
  end
  return false
end

local function ScanInventory()
  -- bags 0-4 (+keyring -2) live; bank from cache (scanned when open)
  local inv, bankUsed = {}, false
  local getSlots = (C_Container and C_Container.GetContainerNumSlots)
                   or GetContainerNumSlots
  local getInfo = C_Container and C_Container.GetContainerItemInfo
  local getLink = (C_Container and C_Container.GetContainerItemLink)
                  or GetContainerItemLink
  local getCount = GetContainerItemInfo
  if getSlots then
    for bag = -2, 4 do
      local slots = Safe(getSlots, bag) or 0
      for s = 1, slots do
        local id, count
        if getInfo then
          local info = Safe(getInfo, bag, s)
          if type(info) == "table" then
            id, count = info.itemID, info.stackCount
          end
        end
        if not id and getLink then
          local link = Safe(getLink, bag, s)
          if link and not IsSecret(link) then
            id = tonumber(link:match("|Hitem:(%d+)") or "")
            if getCount then
              local _, c = Safe(getCount, bag, s)
              count = c
            end
          end
        end
        if id then inv[id] = (inv[id] or 0) + (count or 1) end
      end
    end
  end
  if db and type(db.bankInventory) == "table" then
    for id, n in pairs(db.bankInventory) do
      inv[id] = (inv[id] or 0) + n
      bankUsed = true
    end
  end
  return inv, bankUsed
end

local function ScanBank()
  if not db then return end
  local getSlots = (C_Container and C_Container.GetContainerNumSlots)
                   or GetContainerNumSlots
  local getInfo = C_Container and C_Container.GetContainerItemInfo
  if not getSlots then return end
  local bank = {}
  for _, bag in ipairs({ -1, 5, 6, 7, 8, 9, 10, 11 }) do
    local slots = Safe(getSlots, bag) or 0
    for s = 1, slots do
      local info = getInfo and Safe(getInfo, bag, s)
      if type(info) == "table" and info.itemID then
        bank[info.itemID] = (bank[info.itemID] or 0)
                            + (info.stackCount or 1)
      end
    end
  end
  if next(bank) then
    db.bankInventory = bank
    db.bankScannedAt = (time and time()) or 0
  end
end

-- Recipe indexes, built once.
local profIndex = nil
local function ProfIndex()
  if profIndex then return profIndex end
  local d = ProfData()
  if not d then return nil end
  local byProduct, recipes = {}, {}
  for _, r in ipairs(d.recipes) do
    local rec = { id = r[1], prof = d.professions[r[2]],
                  product = r[3], qty = r[4], skill = r[5],
                  schematic = r[6] > 0 and r[6] or nil,
                  name = r[7], reagents = r[8] }
    recipes[#recipes + 1] = rec
    byProduct[rec.product] = byProduct[rec.product] or {}
    table.insert(byProduct[rec.product], rec)
  end
  profIndex = { recipes = recipes, byProduct = byProduct }
  return profIndex
end

-- Profit per craft at current prices; nil if any price unknown.
local function CraftProfit(rec)
  local outVal = SellValue(rec.product)
  if not outVal then return nil end
  local matCost, breakdown = 0, {}
  for _, rg in ipairs(rec.reagents) do
    local c = MatCost(rg[1])
    if not c then return nil end
    matCost = matCost + c * rg[2]
    breakdown[#breakdown + 1] = { id = rg[1], qty = rg[2], unit = c }
  end
  return outVal * rec.qty - matCost, outVal * rec.qty, matCost, breakdown
end

local function Frequency(id)
  if ForeverFarmPrices and ForeverFarmPrices.ListedQty then
    return ForeverFarmPrices.ListedQty(id)
  end
  return nil
end

local FREQ_STEPS = { 0, 10, 100, 1000 }
local function GetRecipeRows()
  local rows, idx = {}, ProfIndex()
  if not idx then return rows end
  local profs, known = CharProfessions(), KnownRecipes()
  local freqMin = (db.settings and db.settings.profFreqMin) or 0
  local profFilter = db.settings and db.settings.profFilter or "All"
  local sourceFilter = (db.settings and db.settings.profSource) or "all"
  for _, rec in ipairs(idx.recipes) do
    local skill = profs[rec.prof]
    if skill and not IsKnownRecipe(known, rec)
       and (profFilter == "All" or profFilter == rec.prof) then
      local sources = RecipeSources(rec)
      local kinds = SourceKindSet(rec, sources)
      local sourceOk = sourceFilter == "all" or kinds[sourceFilter]
      if sourceOk and (kinds.ah or #sources > 0) then
        local profit, outVal, matCost, breakdown = CraftProfit(rec)
        -- Profitable recipes rank first; recipes whose profit is
        -- unknown (no scan prices yet) still show when they have a
        -- real acquisition source, so the list is never empty just
        -- because the AH has not been scanned. Known losers hide.
        if not profit or profit > 0 then
          local freq = Frequency(rec.product)
          if freqMin == 0 or not freq or freq >= freqMin then
            local searchOk = searchText == ""
              or rec.name:lower():find(searchText, 1, true)
              or ItemName(rec.product):lower():find(searchText, 1, true)
            if searchOk then
              -- Recipe price from the ACTIVE scan source only
              -- (Auctionator/AHledger); no bundled/vendor guess.
              local schematicPrice = rec.schematic
                and ForeverFarmPrices
                and ForeverFarmPrices.ActivePriceByID
                and ForeverFarmPrices.ActivePriceByID(rec.schematic)
                or nil
              rows[#rows + 1] = {
                rec = rec, profit = profit, outVal = outVal,
                matCost = matCost, breakdown = breakdown, freq = freq,
                sources = sources, kinds = kinds,
                skillGap = rec.skill > skill and (rec.skill - skill) or nil,
                -- score: profit scaled by log frequency so a 10k-listed
                -- staple beats a 1-listed lottery at equal profit
                score = profit
                  and profit * (freq and (math.log(1 + freq) / math.log(10)) or 0.5)
                  or -1,
                schematicPrice = schematicPrice,
                payback = schematicPrice and profit and profit > 0
                  and math.ceil(schematicPrice / profit) or nil,
              }
            end
          end
        end
      end
    end
  end
  -- Ranking within the selected source: profit x frequency first,
  -- unknown-profit rows below by skill required (high first).
  table.sort(rows, function(a, b)
    local ap, bp = a.profit ~= nil, b.profit ~= nil
    if ap ~= bp then return ap end
    if a.score ~= b.score then return a.score > b.score end
    return a.rec.skill > b.rec.skill
  end)
  return rows
end
local BuyRecipeRows = GetRecipeRows  -- legacy name

-- Recursive consume: use inventory first, craft intermediates from
-- KNOWN recipes when short. consumed[] records base items taken
-- from inventory (what selling raw would have earned).
local function Consume(id, qty, inv, consumed, known, idx, depth)
  if qty <= 0 then return true end
  if depth > 6 then return false end
  local have = inv[id] or 0
  local take = math.min(have, qty)
  if take > 0 then
    inv[id] = have - take
    consumed[id] = (consumed[id] or 0) + take
    qty = qty - take
  end
  if qty == 0 then return true end
  local makers = idx.byProduct[id]
  if not makers then return false end
  for _, maker in ipairs(makers) do
    if IsKnownRecipe(known, maker) then
      local batches = math.ceil(qty / maker.qty)
      local invCopy, consCopy = {}, {}
      for k, v in pairs(inv) do invCopy[k] = v end
      for k, v in pairs(consumed) do consCopy[k] = v end
      local ok = true
      for _, rg in ipairs(maker.reagents) do
        if not Consume(rg[1], rg[2] * batches, invCopy, consCopy,
                       known, idx, depth + 1) then
          ok = false; break
        end
      end
      if ok then
        for k in pairs(inv) do inv[k] = nil end
        for k, v in pairs(invCopy) do inv[k] = v end
        for k in pairs(consumed) do consumed[k] = nil end
        for k, v in pairs(consCopy) do consumed[k] = v end
        local leftover = batches * maker.qty - qty
        if leftover > 0 then inv[id] = (inv[id] or 0) + leftover end
        return true
      end
    end
  end
  return false
end

local function CraftWithMatsRows()
  local rows, idx = {}, ProfIndex()
  if not idx then return rows end
  local profs, known = CharProfessions(), KnownRecipes()
  local profFilter = db.settings and db.settings.profFilter or "All"
  local inventory, bankUsed = ScanInventory()
  for _, rec in ipairs(idx.recipes) do
    if profs[rec.prof] and IsKnownRecipe(known, rec)
       and (profFilter == "All" or profFilter == rec.prof) then
      -- max craftable via incremental simulation (cap 100 crafts)
      local inv, consumed, crafts = {}, {}, 0
      for k, v in pairs(inventory) do inv[k] = v end
      while crafts < 100 do
        local invTry, consTry = {}, {}
        for k, v in pairs(inv) do invTry[k] = v end
        for k, v in pairs(consumed) do consTry[k] = v end
        local ok = true
        for _, rg in ipairs(rec.reagents) do
          if not Consume(rg[1], rg[2], invTry, consTry,
                         known, idx, 0) then
            ok = false; break
          end
        end
        if not ok then break end
        inv, consumed, crafts = invTry, consTry, crafts + 1
      end
      if crafts > 0 then
        local outUnit = SellValue(rec.product)
        local matRawValue, breakdown, priceKnown = 0, {}, true
        for id, n in pairs(consumed) do
          local v = SellValue(id)
          if not v then priceKnown = false; v = 0 end
          matRawValue = matRawValue + v * n
          breakdown[#breakdown + 1] = { id = id, qty = n, unit = v }
        end
        table.sort(breakdown, function(a, b)
          return a.unit * a.qty > b.unit * b.qty end)
        local outTotal = outUnit and outUnit * rec.qty * crafts or nil
        local profit = outTotal and (outTotal - matRawValue) or nil
        local freq = Frequency(rec.product)
        -- demand cap: don't dump more than ~10% of listed supply
        local capCrafts = crafts
        if freq and freq > 0 then
          capCrafts = math.max(1, math.min(crafts,
            math.floor(freq * 0.1 / rec.qty)))
        end
        local verdict
        if not profit or not priceKnown then verdict = "Hold"
        elseif profit > 0 then verdict = "Craft"
        else verdict = "Sell raw" end
        local searchOk = searchText == ""
          or rec.name:lower():find(searchText, 1, true)
          or ItemName(rec.product):lower():find(searchText, 1, true)
        if searchOk then
          rows[#rows + 1] = {
            rec = rec, crafts = crafts, capCrafts = capCrafts,
            consumed = consumed, breakdown = breakdown,
            matRawValue = matRawValue, outTotal = outTotal,
            profit = profit, profitPerCraft = profit
              and profit / crafts or nil,
            freq = freq, verdict = verdict, bankUsed = bankUsed,
            saturated = freq ~= nil and rec.qty * crafts > freq,
          }
        end
      end
    end
  end
  table.sort(rows, function(a, b)
    return (a.profit or -1e18) > (b.profit or -1e18) end)
  return rows
end

local function BuildProfRow(parent, rowData, rank, y)
  local rec = rowData.rec
  local key = "prof:" .. profView .. ":" .. rec.id
  local expanded = expandedName == key
  local row = CreateFrame("Button", nil, parent, "BackdropTemplate")
  row:SetSize(PanelContentWidth(), 26)
  row:SetPoint("TOPLEFT", 0, y)
  FF.StyleRow(row, expanded)
  local headerBtn = MakeRowHeader(row, key)
  local head = headerBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  FF.StyleText(head, 13, FF.PARCH_RGB)
  head:SetPoint("TOPLEFT", 10, -6)
  head:SetPoint("TOPRIGHT", -112, -6)
  head:SetJustifyH("LEFT")
  head:SetWordWrap(false)
  if head.SetMaxLines then Safe(head.SetMaxLines, head, 1) end
  local sub
  if profView == "buy" then
    local headline = HeadlineSource(rowData)
    local acq = headline and SourceLine(headline)
      or (rowData.schematicPrice
        and ("AH schematic ~" .. Money(rowData.schematicPrice)
             .. (rowData.payback
                 and (", pays back in " .. rowData.payback .. " crafts")
                 or ""))
        or "AH schematic (scan AH for price)")
    sub = string.format("%s · skill %d%s · %s listed · %s",
      rec.prof, rec.skill,
      rowData.skillGap and (" (+" .. rowData.skillGap .. " to learn)") or "",
      rowData.freq and tostring(rowData.freq) or "?",
      acq)
  else
    sub = string.format("%s · %s x%d · %s listed",
      rowData.verdict, ItemName(rec.product),
      rec.qty * rowData.capCrafts,
      rowData.freq and tostring(rowData.freq) or "?")
  end
  head:SetText(string.format("%s%s #%d|r %s%s|r %s· %s|r",
    GOLD, expanded and "▾" or "▸", rank, PARCH, rec.name, MUTED, sub))
  local val = headerBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  FF.StyleText(val, 13, FF.GOLD_RGB, true)
  val:SetPoint("TOPRIGHT", -10, -6)
  val:SetWidth(98)
  val:SetJustifyH("RIGHT")
  val:SetWordWrap(false)
  if profView == "buy" then
    val:SetText(rowData.profit
      and (GOLD .. "+" .. Money(rowData.profit) .. "|r"
           .. MUTED .. "/craft|r")
      or (MUTED .. "profit ?|r"))
  else
    val:SetText((rowData.profit and rowData.profit > 0 and GOLD
                 or "|cffff8000")
                .. (rowData.profit and ((rowData.profit > 0 and "+" or "")
                    .. Money(rowData.profit)) or "?") .. "|r")
  end
  local height = 26
  if expanded then
    local d = NewDetail(row, key)
    if profView == "buy" then
      d:Section("Summary")
      d:Table(PARCH .. "Makes|r",
        PARCH .. ItemName(rec.product) .. " x" .. rec.qty .. "|r", 190,
        rec.product)
      if rowData.profit then
        d:Table(PARCH .. "Sells after cut|r", GOLD .. Money(rowData.outVal) .. "|r")
        d:Table(PARCH .. "Mat cost|r", PARCH .. Money(rowData.matCost) .. "|r")
        d:Table(GOLD .. "Profit per craft|r", GOLD .. Money(rowData.profit) .. "|r")
      else
        d:Note(MUTED .. "Profit unknown - scan the AH (Auctionator/AHledger) to price mats and output.|r")
      end
      d:Section("Materials")
      local limit = DetailLimit(d.key, #(rowData.breakdown or {}), 10)
      for i = 1, limit do
        local b = rowData.breakdown[i]
        d:Table(PARCH .. ItemName(b.id) .. " x" .. b.qty .. "|r",
          PARCH .. Money(b.unit) .. "|r " .. MUTED .. "each|r", 150, b.id)
      end
      d:ShowAll(#(rowData.breakdown or {}), limit, "materials")
      if not rowData.breakdown then
        for _, rg in ipairs(rec.reagents) do
          d:Table(PARCH .. ItemName(rg[1]) .. " x" .. rg[2] .. "|r",
            MUTED .. "price ?|r", 150, rg[1])
        end
      end
      d:Section("Frequency")
      d:Bullet(MUTED .. (rowData.freq and (rowData.freq ..
        " units listed in latest AHledger scan (supply proxy, not sales)")
        or "Unknown (no AHledger scan; Auctionator has no listed-qty data)") .. "|r")
      d:Section("How to get it")
      if rec.schematic then
        d:Table(PARCH .. "AH schematic|r",
          PARCH .. ItemName(rec.schematic) .. "|r", 220, rec.schematic)
        if rowData.schematicPrice then
          d:Table(PARCH .. "Recipe price (active scan)|r",
            GOLD .. "~" .. Money(rowData.schematicPrice) .. "|r"
            .. (rowData.payback
                and (MUTED .. " · pays back in " .. rowData.payback
                     .. " crafts|r") or ""))
        else
          d:Note(MUTED .. "Schematic price unknown in active scan - scan the AH to price it.|r")
        end
      end
      for _, src in ipairs(rowData.sources or {}) do
        local line = SourceLine(src)
        if src.kind == "rep" then
          local fname, sname, met = RepSourceInfo(src)
          line = line .. (met == false
            and " - grind " .. fname .. " to " .. sname .. " first"
            or "")
        end
        d:Bullet(PARCH .. line .. "|r")
        if src.zone ~= "" and src.x and src.x > 0 then
          local btn = GoldButton(row, "Pins: " .. src.name, 220, 20)
          btn:SetPoint("TOPLEFT", 28, d.y - 2)
          local pinName, pinZone, pinX, pinY =
            src.name, src.zone, src.x, src.y
          btn:SetScript("OnClick", function()
            ShowPins({ name = pinName, zone = pinZone, kind = "open",
                       coords = { { pinX, pinY } } })
          end)
          d.y = d.y - 25
        end
      end
      if not rec.schematic and #(rowData.sources or {}) == 0 then
        d:Note(MUTED .. "No acquisition source in bundled data (classic baseline; Forever may differ).|r")
      end
      d:Note(MUTED .. "Vendor prices / drop chances are classic-db baseline; Forever may retune.|r")
    else
      d:Section("Summary")
      d:Table((rowData.verdict == "Craft" and GOLD or PARCH) ..
          "Verdict: " .. rowData.verdict .. "|r",
        GOLD .. (rowData.profit and Money(rowData.profit) or "?") .. "|r", 130)
      d:Table(PARCH .. "Craft now|r",
        PARCH .. rowData.capCrafts .. "|r " .. MUTED .. "(max " ..
          rowData.crafts .. " from bags" ..
          (rowData.bankUsed and "+bank" or "") .. ")|r", 190)
      d:Table(PARCH .. "Output|r",
        PARCH .. ItemName(rec.product) .. " x" ..
          (rec.qty * rowData.crafts) .. "|r", 190, rec.product)
      d:Table(PARCH .. "Output value|r",
        GOLD .. (rowData.outTotal and Money(rowData.outTotal) or "?") .. "|r")
      d:Table(PARCH .. "Mats sell raw|r", PARCH .. Money(rowData.matRawValue) .. "|r")
      d:Section("Base mats consumed")
      local limit = DetailLimit(d.key, #rowData.breakdown, 10)
      for i = 1, limit do
        local b = rowData.breakdown[i]
        d:Table(PARCH .. ItemName(b.id) .. " x" .. b.qty .. "|r",
          PARCH .. Money(b.unit) .. "|r " .. MUTED .. "raw each|r", 150, b.id)
      end
      d:ShowAll(#rowData.breakdown, limit, "materials")
      d:Section("Demand")
      if rowData.saturated then
        d:Bullet("|cffff8000Saturated: crafting all " .. rowData.crafts ..
          " makes more than currently listed (" .. tostring(rowData.freq) ..
          "). Cap shown is ~10% of listed supply.|r")
      elseif rowData.freq then
        d:Bullet(MUTED .. rowData.freq ..
          " listed; recommended cap ~10% of listed supply.|r")
      else
        d:Bullet(MUTED .. "Demand unknown (no AHledger scan) - craft small batches.|r")
      end
      if rowData.verdict == "Hold" then
        d:Note(MUTED .. "Hold: missing AH/vendor price for output or a mat.|r")
      end
    end
    height = d:Finish(12)
  end
  row:SetHeight(height)
  return row, height
end

-- (Profs controls live in CreatePanel tab controls, v0.9.0)

----------------------------------------------------------------------
-- v0.8.0 reputation guide: which mobs to farm / quests to do /
-- turn-ins to buy per faction, current standing, fastest path to
-- next standing. Darnassus featured (concise summary: quest rep
-- left, runecloth stacks from current rep, cloth turn-in NPC).
-- Rep values are classic-db baseline; Forever may retune.
----------------------------------------------------------------------
STANDING_NAMES = { "Hated", "Hostile", "Unfriendly", "Neutral",
                         "Friendly", "Honored", "Revered", "Exalted" }
-- barMin/barMax per standingId (1=Hated .. 8=Exalted)
local STANDING_RANGE = {
  { -42000, -6000 }, { -6000, -3000 }, { -3000, 0 }, { 0, 3000 },
  { 3000, 9000 }, { 9000, 21000 }, { 21000, 42000 }, { 42000, 43000 },
}

FactionStanding = function(factionId, factionName)
  -- Returns standingId, barValue, barMin, barMax or nil.
  if C_Reputation and C_Reputation.GetFactionDataByID then
    local d = Safe(C_Reputation.GetFactionDataByID, factionId)
    if type(d) == "table" and d.reaction then
      local sid = d.reaction
      local range = STANDING_RANGE[sid] or { 0, 3000 }
      local val = d.currentStanding or range[1]
      return sid, val, d.currentReactionThreshold or range[1],
             d.nextReactionThreshold or range[2]
    end
  end
  local getInfo = GetFactionInfo
  local getNum = GetNumFactions
  if getInfo and getNum then
    local n = Safe(getNum) or 0
    for i = 1, n do
      local name, _, sid, barMin, barMax, barValue = Safe(getInfo, i)
      if name and not IsSecret(name) and name == factionName and sid then
        return sid, barValue or barMin or 0, barMin or 0, barMax or 0
      end
    end
  end
  return nil
end

local function RepKph(mob, charLevel)
  -- Kills/hr model: overlap farm kph wins; else level-based solo
  -- estimate, elites/bosses much slower. Estimate, labeled in UI.
  local farms = ForeverFarmData and ForeverFarmData.farms
  if farms then
    for _, f in ipairs(farms) do
      if f.name == mob.name and f.kph and f.kph > 0 then
        return f.kph, f
      end
    end
  end
  local kph
  if mob.hi >= 58 then kph = 90
  elseif mob.hi >= 50 then kph = 120
  elseif mob.hi >= 40 then kph = 150
  else kph = 180 end
  if mob.rank and mob.rank >= 3 then kph = 6        -- boss: per-run
  elseif mob.rank and mob.rank >= 1 then kph = math.floor(kph / 3) end
  if charLevel and mob.hi and charLevel - mob.hi >= 10 then
    kph = kph * 1.5  -- grey mobs die fast (rep may be reduced)
  end
  return kph, nil
end

local function TurninCost(q)
  -- Copper cost of required items at current AH prices; nil if
  -- any price unknown or no items.
  if not q.items or #q.items == 0 then return nil end
  local total = 0
  for _, it in ipairs(q.items) do
    local p = ForeverFarmPrices and ForeverFarmPrices.PriceByID
              and ForeverFarmPrices.PriceByID(it.id)
    if not p then return nil end
    total = total + p * it.count
  end
  return total
end

local function RepRows()
  local rows = {}
  if not ForeverFarmReputations then return rows end
  local charLevel = Safe(UnitLevel, "player") or
    (db and db.character and db.character.level) or 60
  local playerFaction = Safe(UnitFactionGroup, "player") or
    (db and db.character and db.character.faction)
  for _, fac in ipairs(ForeverFarmReputations) do
    local sid, val, barMin, barMax = FactionStanding(fac.id, fac.name)
    local remaining = nil
    if sid and sid < 8 then remaining = math.max(0, (barMax or 0) - (val or 0)) end
    local toExalted = nil
    if sid then toExalted = math.max(0, 42000 - (val or 0)) end
    -- quests remaining (faction-filtered, not done)
    local questsLeft, questRepLeft = {}, 0
    for _, q in ipairs(fac.quests or {}) do
      local okF = not q.faction or not playerFaction
                  or q.faction == playerFaction
      if okF and not QuestDone(q.id) then
        questsLeft[#questsLeft + 1] = q
        questRepLeft = questRepLeft + (q.rep or 0)
      end
    end
    -- best mob farm by rep/hr (respecting standing cap)
    local curRank = sid and (sid - 1) or 3  -- 0 Hated .. 7 Exalted
    local bestMob, bestRepHr = nil, 0
    for _, m in ipairs(fac.mobs or {}) do
      if curRank < (m.cap or 7) then
        local kph = RepKph(m, charLevel)
        local rhr = (m.rep or 0) * kph
        if rhr > bestRepHr then bestRepHr = rhr; bestMob = m end
      end
    end
    local searchOk = searchText == "" or
      fac.name:lower():find(searchText, 1, true)
    if searchOk then
      rows[#rows + 1] = { fac = fac, sid = sid, val = val,
        barMin = barMin, barMax = barMax, remaining = remaining,
        toExalted = toExalted, questsLeft = questsLeft,
        questRepLeft = questRepLeft, bestMob = bestMob,
        bestRepHr = bestRepHr, charLevel = charLevel }
    end
  end
  local sortMode = (db.settings and db.settings.repSort) or "closest"
  table.sort(rows, function(a, b)
    if a.fac.featured ~= b.fac.featured then return a.fac.featured end
    if sortMode == "name" then return a.fac.name < b.fac.name end
    local av = a.remaining or 999999
    local bv = b.remaining or 999999
    if av ~= bv then return av < bv end
    return a.fac.name < b.fac.name
  end)
  return rows
end

local function SortRepQuests(quests)
  local mode = (db.settings and db.settings.repQuestSort) or "rep"
  local out = {}
  for _, q in ipairs(quests) do out[#out + 1] = q end
  table.sort(out, function(a, b)
    if mode == "level" then
      if a.questLevel ~= b.questLevel then
        return (a.questLevel or 0) < (b.questLevel or 0) end
      return (a.rep or 0) > (b.rep or 0)
    elseif mode == "zone" then
      local az, bz = a.zone or a.pickupZone or "", b.zone or b.pickupZone or ""
      if az ~= bz then return az < bz end
      return (a.rep or 0) > (b.rep or 0)
    end
    -- rep descending (default)
    if (a.rep or 0) ~= (b.rep or 0) then return (a.rep or 0) > (b.rep or 0) end
    return (a.questLevel or 0) < (b.questLevel or 0)
  end)
  return out
end

local function BuildRepRow(parent, rowData, rank, y)
  local fac = rowData.fac
  local expanded = expandedName == ("reps:" .. fac.name)
  local row = CreateFrame("Button", nil, parent, "BackdropTemplate")
  row:SetSize(PanelContentWidth(), 26)
  row:SetPoint("TOPLEFT", 0, y)
  FF.StyleRow(row, expanded, fac.featured)
  local headerBtn = MakeRowHeader(row, "reps:" .. fac.name)
  local standingText = "standing unknown"
  if rowData.sid then
    standingText = STANDING_NAMES[rowData.sid] or "?"
    if rowData.sid < 8 and rowData.barMax and rowData.barMin then
      standingText = standingText .. " " ..
        tostring((rowData.val or 0) - rowData.barMin) .. "/" ..
        tostring(rowData.barMax - rowData.barMin)
    end
  end
  local head = headerBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  FF.StyleText(head, 13, FF.PARCH_RGB)
  head:SetPoint("TOPLEFT", 10, -6)
  head:SetPoint("TOPRIGHT", -132, -6)
  head:SetJustifyH("LEFT")
  head:SetWordWrap(false)
  if head.SetMaxLines then Safe(head.SetMaxLines, head, 1) end
  head:SetText(string.format("%s%s #%d|r %s%s%s|r %s· %s|r",
    GOLD, expanded and "▾" or "▸", rank, PARCH, fac.name,
    fac.featured and " ★" or "", MUTED, standingText))
  local val = headerBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  FF.StyleText(val, 13, FF.GOLD_RGB, true)
  val:SetPoint("TOPRIGHT", -10, -6)
  val:SetWidth(118)
  val:SetJustifyH("RIGHT")
  val:SetWordWrap(false)
  if rowData.sid and rowData.sid >= 8 then
    val:SetText("|cff1eff00Exalted|r")
  elseif rowData.remaining then
    val:SetText(string.format("%s%d|r%s to %s|r", GOLD, rowData.remaining,
      MUTED, STANDING_NAMES[(rowData.sid or 4) + 1] or "next"))
  else
    val:SetText(MUTED .. "open rep pane|r")
  end
  local height = 26
  if expanded then
    local d = NewDetail(row, "reps:" .. fac.name)
    -- v0.9.5 trimmed summary: standing, rep to Exalted, quest rep
    -- left; Darnassus adds runecloth-to-Exalted + turn-in NPC.
    -- Rewards/notes/mount pricing removed; detail lives in the
    -- Mob farms / Quests left / Repeatable turn-ins sections below.
    d:Section("Summary")
    if rowData.sid then
      local right = GOLD .. standingText .. "|r"
      if rowData.remaining then
        right = right .. MUTED .. " · " .. rowData.remaining ..
          " to " .. (STANDING_NAMES[rowData.sid + 1] or "next") .. "|r"
      end
      d:Table(PARCH .. "Standing|r", right, 220)
    else
      d:Table(PARCH .. "Standing|r",
        MUTED .. "unknown (open rep pane)|r", 220)
    end
    if rowData.toExalted and rowData.toExalted > 0 then
      d:Table(PARCH .. "Rep to Exalted|r",
        GOLD .. rowData.toExalted .. "|r", 110)
    end
    d:Table(PARCH .. "Quest rep left|r",
      GOLD .. rowData.questRepLeft .. " rep|r " .. MUTED ..
      "(" .. #rowData.questsLeft .. " quests)|r", 170)
    -- Darnassus runecloth estimate: ONE figure from CURRENT rep
    -- only (quest rep left is shown separately above and does not
    -- reduce this), priced from the ACTIVE scan source only
    -- (Auctionator or
    -- AHledger; bundled estimates deliberately do not count here).
    local runeclothStacks, runeclothUnit
    if fac.featured then
      runeclothUnit = ForeverFarmPrices
        and ForeverFarmPrices.ActivePriceByID
        and ForeverFarmPrices.ActivePriceByID(14047) or nil
      if rowData.toExalted then
        runeclothStacks = math.ceil(
          math.max(0, rowData.toExalted) / 50)
      end
    end
    if fac.featured and rowData.toExalted and rowData.toExalted > 0 then
      local clothRight
      if runeclothUnit then
        clothRight = string.format(
          "%s%d stacks|r %s(~%s at current price)|r",
          GOLD, runeclothStacks, MUTED,
          Money(runeclothUnit * 20 * runeclothStacks))
      else
        clothRight = GOLD .. runeclothStacks .. " stacks|r " ..
          MUTED .. "(scan AH for cost)|r"
      end
      d:Table(PARCH .. "Runecloth to Exalted|r", clothRight, 300)
      d:Table(PARCH .. "Cloth turn-in|r",
        PARCH .. "Raedon Duskstriker|r " .. MUTED .. "· Darnassus|r", 220)
    end
    if fac.mobs and #fac.mobs > 0 then
      d:Section("Mob farms")
      local curRank = rowData.sid and (rowData.sid - 1) or 3
      local limit = DetailLimit(d.key .. ":mobs", #fac.mobs, 6)
      for i = 1, limit do
        local m = fac.mobs[i]
        local kph, overlap = RepKph(m, rowData.charLevel)
        local capped = curRank >= (m.cap or 7)
        local goldNote = ""
        if db.settings and db.settings.repGold and overlap then
          local gph = FarmValue and FarmValue(overlap) or overlap.gph
          goldNote = string.format(" · ~%.0fg/hr", gph or 0)
        end
        local left = string.format("%s%s|r %s(lvl %d-%d, %s%s)|r\n%s+%d rep/kill to %s%s|r",
          capped and MUTED or PARCH, m.name, MUTED, m.lo, m.hi, m.zone,
          m.dungeon and ", dungeon" or "", MUTED, m.rep,
          STANDING_NAMES[(m.cap or 7) + 1] or "Exalted",
          capped and " [capped out]" or "")
        d:Table(left, string.format("%s~%d rep/hr|r%s%s|r",
          capped and MUTED or GOLD, m.rep * kph, MUTED, goldNote), 150)
      end
      d:ShowAll(#fac.mobs, limit, "mob farms", d.key .. ":mobs")
    end
    if #rowData.questsLeft > 0 then
      local qsort = (db.settings and db.settings.repQuestSort) or "rep"
      d:Section("Quests left (" .. #rowData.questsLeft .. ", " ..
        rowData.questRepLeft .. " rep · sorted by " .. qsort .. ")")
      local sorted = SortRepQuests(rowData.questsLeft)
      local limit = DetailLimit(d.key, #sorted, 10)
      for i = 1, limit do
        local q = sorted[i]
        local left = string.format("%s%s|r %s(lvl %d%s%s)|r",
          PARCH, q.name, MUTED, q.questLevel or 0,
          q.zone and (", " .. q.zone) or "",
          q.cloth and (", one-time cloth") or "")
        if q.pickup then
          left = left .. string.format("\n%sPickup: %s%s|r", MUTED,
            q.pickup, q.pickupZone and (" · " .. q.pickupZone) or "")
        end
        d:Table(left, GOLD .. "+" .. (q.rep or 0) .. " rep|r", 100)
        -- v1.1.0: prerequisite chain + navigate-to-next-quest.
        FF.RenderQuestChain(d, q, {
          valueKind = "rep", factionId = fac.id,
          targetRep = q.rep or 0,
          targetGold = (FF.QuestInfo(q.id) or {}).gold60 or 0,
          charLevel = rowData.charLevel })
      end
      d:ShowAll(#sorted, limit, "quests")
    end
    if fac.turnins and #fac.turnins > 0 then
      d:Section("Repeatable turn-ins")
      local limit = DetailLimit(d.key .. ":turnins", #fac.turnins, 8)
      for i = 1, limit do
        local q = fac.turnins[i]
        local itemsText = ""
        if q.items then
          local parts = {}
          for _, it in ipairs(q.items) do
            parts[#parts + 1] = it.count .. "x " .. it.name
          end
          itemsText = table.concat(parts, " + ")
        end
        local cost = TurninCost(q)
        local right = GOLD .. "+" .. (q.rep or 0) .. " rep|r"
        if fac.featured and q.id == 7801 then
          -- Additional Runecloth: per-stack price + total for the
          -- stacks needed from current rep, same active-source
          -- unit price as the Summary estimate above.
          if runeclothUnit then
            local perStack = runeclothUnit * 20
            right = right .. string.format("\n%s%s/stack|r",
              PARCH, Money(perStack))
            if runeclothStacks then
              right = right .. string.format(
                "\n%s~%s total|r %s(%d stacks)|r",
                GOLD, Money(perStack * runeclothStacks), MUTED,
                runeclothStacks)
            end
          else
            right = right .. "\n" .. MUTED .. "scan AH for cost|r"
          end
        elseif cost and q.rep and q.rep > 0 then
          right = right .. string.format("\n%s%s/turn-in|r\n%s%s/100 rep|r",
            PARCH, Money(cost), MUTED, Money(cost / q.rep * 100))
        elseif q.items and #q.items > 0 then
          right = right .. "\n" .. MUTED .. "price unknown (scan AH)|r"
        end
        d:Table(PARCH .. q.name .. "|r" ..
          (itemsText ~= "" and ("\n" .. MUTED .. itemsText .. "|r") or ""),
          right, 150)
      end
      d:ShowAll(#fac.turnins, limit, "turn-ins", d.key .. ":turnins")
    end
    d:Note(MUTED .. "Rep values classic-baseline estimates; Forever may retune.|r")
    height = d:Finish(38)
    local anchor = nil
    if rowData.bestMob and rowData.bestMob.coords
       and #rowData.bestMob.coords > 0 then
      local pins = GoldButton(row, "Farm pins", 90, 22)
      pins:SetPoint("BOTTOMLEFT", 10, 8)
      local m = rowData.bestMob
      pins:SetScript("OnClick", function()
        ShowPins({ name = m.name, zone = m.zone, kind = "open",
                   coords = m.coords })
      end)
      anchor = pins
    end
    local hub = GoldButton(row, "Hub pins", 80, 22)
    if anchor then hub:SetPoint("LEFT", anchor, "RIGHT", 6, 0)
    else hub:SetPoint("BOTTOMLEFT", 10, 8) end
    hub:SetScript("OnClick", function()
      ShowPins({ name = fac.name .. " hub", zone = fac.hub,
                 kind = "open", coords = { { fac.hubX, fac.hubY } } })
    end)
  end
  row:SetHeight(height)
  return row, height
end


-- v0.9.0 Settings tab content (built into the scroll list):
-- character summary, grouped checkboxes, price ages, help.
local function SettingCheck(parent, x, y, key, label)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(22, 22)
  cb:SetPoint("TOPLEFT", x, y)
  cb:SetChecked(db.settings[key] and true or false)
  cb:SetScript("OnClick", function(self)
    db.settings[key] = self:GetChecked() and true or false
    if key == "routeNodes" then RefreshPins(false) end
    if key == "minimapButton" and EnsureMinimapButton then
      EnsureMinimapButton()
    end
    if key == "skinning" or key == "stackNodes"
       or key == "showOtherClasses" or key == "questMyLevel"
       or key == "questHideDone" then RefreshPanel() end
    if (key == "navArrow" or key == "useTomTom")
       and navDest and navDest.farm then SetNavTarget(navDest.farm) end
    if panel and panel.fixedChecks then
      for _, e in ipairs(panel.fixedChecks) do
        if e.key == key then e.cb:SetChecked(db.settings[key]) end
      end
    end
  end)
  local lbl = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  FF.StyleText(lbl, 12, FF.PARCH_RGB)
  lbl:SetPoint("LEFT", cb, "RIGHT", 0, 0)
  lbl:SetText(PARCH .. label .. "|r")
  return cb
end

local function SettingsTextBlock(parent, y, title, lines)
  local row = CreateFrame("Frame", nil, parent)
  local width = PanelContentWidth()
  row:SetSize(width, 10)
  row:SetPoint("TOPLEFT", 0, y)
  local head = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  DetailFont(head, 13)
  head:SetPoint("TOPLEFT", 10, -4)
  head:SetText(GOLD .. title .. "|r")
  local body = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  DetailFont(body, 12)
  body:SetPoint("TOPLEFT", 10, -26)
  body:SetWidth(width - 20)
  body:SetJustifyH("LEFT")
  body:SetWordWrap(true)
  body:SetText(table.concat(lines, "\n"))
  local h = 30 + #lines * 17
  if body.GetStringHeight then
    local sh = Safe(body.GetStringHeight, body)
    if sh and sh + 30 > h then h = sh + 30 end
  end
  row:SetHeight(h)
  return row, h
end

local function BuildSettingsRows(child)
  local rows, y = {}, 0
  local c = (db and db.character) or {}
  local gold = Safe(GetMoney) or c.goldCopper or 0
  local profs = {}
  for _, p in ipairs(c.professions or {}) do
    if p.name then
      profs[#profs + 1] = p.name ..
        (p.skill and (" " .. p.skill) or "")
    end
  end
  local mountPct = math.min(100, math.floor(gold / 9000000 * 100))
  local charLines = {
    PARCH .. (c.name or Safe(UnitName, "player") or "?") .. "|r" ..
      MUTED .. " · lvl " .. (c.level or Safe(UnitLevel, "player") or "?") ..
      " " .. (c.race or "") .. " " .. (c.class or "") ..
      (c.guild and (" · <" .. c.guild .. ">") or "") .. "|r",
    MUTED .. "Professions: |r" .. PARCH ..
      (#profs > 0 and table.concat(profs, ", ") or "none scanned") .. "|r",
    MUTED .. "Gold: |r" .. GOLD .. Money(gold) .. "|r" ..
      MUTED .. " · epic riding fund " .. mountPct ..
      "% of 900g" .. (gold >= 9000000 and " (affordable)" or
      " (" .. Money(9000000 - gold) .. " to go)") .. "|r",
    MUTED .. "Hearth: " .. (c.bindLocation or "unknown") ..
      " · scan: /ffarm scan|r",
  }
  local r, h = SettingsTextBlock(child, y, "Character", charLines)
  rows[#rows + 1] = r; y = y - h - 6

  local groups = {
    { "Farming & macro", {
      { "marker", "Skull marker" }, { "pet", "Pet attack" },
      { "mark", "Hunter's Mark" }, { "skinning", "Skinning value" },
      { "stackNodes", "Stack nodes" },
      { "showOtherClasses", "Other classes" } } },
    { "Map & navigation", {
      { "pins", "Map pins" }, { "routeNodes", "Node dots" },
      { "navArrow", "Nav arrow" }, { "useTomTom", "Use TomTom" },
      { "navLock", "Lock arrow" } } },
    { "Session & display", {
      { "hudSessionOnly", "HUD only in session" },
      { "combatLog", "Combat log" },
      { "minimapButton", "Minimap button" } } },
  }
  for _, g in ipairs(groups) do
    local row = CreateFrame("Frame", nil, child)
    local gh = 30 + math.ceil(#g[2] / 2) * 26
    local width = PanelContentWidth()
    row:SetSize(width, gh)
    row:SetPoint("TOPLEFT", 0, y)
    local head = row:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    FF.StyleText(head, 13, FF.GOLD_RGB)
    head:SetPoint("TOPLEFT", 10, -4)
    head:SetText(GOLD .. g[1] .. "|r")
    for i, sd in ipairs(g[2]) do
      local col = (i - 1) % 2
      local line = math.floor((i - 1) / 2)
      SettingCheck(row, 10 + col * math.floor((width - 20) / 2), -30 - line * 26, sd[1], sd[2])
    end
    rows[#rows + 1] = row; y = y - gh - 6
  end

  local priceLines = {}
  if ForeverFarmPrices and ForeverFarmPrices.Label then
    priceLines[#priceLines + 1] = PARCH .. ForeverFarmPrices.Label() .. "|r"
  end
  if ForeverFarmPrices and ForeverFarmPrices.Ages then
    for _, info in ipairs(ForeverFarmPrices.Ages()) do
      priceLines[#priceLines + 1] = MUTED .. "  " .. info.label ..
        ": " .. info.detail .. "|r"
    end
  end
  priceLines[#priceLines + 1] = MUTED ..
    "Scan at the AH with Auctionator/AHledger, close the AH, " ..
    "prices reprice automatically. Auto = most recent scan.|r"
  r, h = SettingsTextBlock(child, y, "Prices & data", priceLines)
  rows[#rows + 1] = r; y = y - h - 6

  local version = "1.1.0"
  if GetAddOnMetadata then
    version = Safe(GetAddOnMetadata, ADDON, "Version") or version
  end
  local helpLines = {
    MUTED .. "/ffarm|r" .. PARCH .. " panel (last tab) · " ..
      MUTED .. "/ffarm farms|quests|reps|profs|settings|r" ..
      PARCH .. " open tab|r",
    MUTED .. "/ffarm scan|r" .. PARCH .. " re-read character · " ..
      MUTED .. "/ffarm macro <mob>|r" .. PARCH .. " target macro|r",
    MUTED .. "/ffarm start|stop|status|r" .. PARCH ..
      " session · " .. MUTED .. "/ffarm clear|r" .. PARCH ..
      " clear map pins/route|r",
    MUTED .. "/ffarm pins [off|force|debug|size]|r" .. PARCH ..
      " · " .. MUTED .. "/ffarm nav [off|lock|scale]|r",
    MUTED .. "/ffarm minimap [show|hide|reset]|r" .. PARCH ..
      " minimap button · " .. MUTED .. "/ffarm size reset|r" ..
      PARCH .. " panel size (drag corner)|r",
    MUTED .. "/ffarm prices [auto|auctionator|ahledger|debug]|r" ..
      PARCH .. " · " .. MUTED .. "/ffarm opts marker|mark|pet|r",
    MUTED .. "ForeverFarm v" .. version ..
      " · free, visible code, official APIs only, no automation.|r",
  }
  r, h = SettingsTextBlock(child, y, "Help & commands", helpLines)
  rows[#rows + 1] = r; y = y - h - 6
  return rows, y
end

RefreshPanel = function()
  if not panel then return end
  -- Tab bar + per-tab control rows
  if panel.tabBtns then
    for tab, b in pairs(panel.tabBtns) do
      local label = tab:sub(1, 1):upper() .. tab:sub(2)
      b:SetText(label)
      local fs = b:GetFontString()
      if fs then
        FF.StyleText(fs, 13, panelTab == tab and FF.GOLD_RGB or FF.MUTED_RGB)
      end
      if b.accent then
        if panelTab == tab then b.accent:Show() else b.accent:Hide() end
      end
      if panelTab == tab then
        if b.LockHighlight then Safe(b.LockHighlight, b) end
      elseif b.UnlockHighlight then Safe(b.UnlockHighlight, b) end
    end
  end
  if panel.controlFrames then
    for tab, fr in pairs(panel.controlFrames) do
      if tab == panelTab then fr:Show() else fr:Hide() end
    end
  end
  if panel.search then
    if panelTab == "settings" then panel.search:Hide()
    else panel.search:Show() end
  end
  for _, dd in ipairs(panel.dropdowns or {}) do dd.UpdateLabel() end
  for _, e in ipairs(panel.fixedChecks or {}) do
    e.cb:SetChecked(db.settings[e.key] and true or false)
  end

  local child = panel.scrollChild
  if child then child:SetWidth(PanelContentWidth()) end
  for _, r in ipairs(panel.rows or {}) do r:Hide(); r:SetParent(nil) end
  panel.rows = {}
  local farms = {}
  local y = 0
  if panelTab == "settings" then
    local srows
    srows, y = BuildSettingsRows(child)
    panel.rows = srows
  elseif panelTab == "profs" then
    farms = profView == "buy" and BuyRecipeRows() or CraftWithMatsRows()
    -- Known set empty / none of your professions synced yet:
    -- buy list cannot exclude known recipes reliably.
    local knownNow = KnownRecipes()
    local anySynced = false
    for prof in pairs(CharProfessions()) do
      if knownNow._synced and knownNow._synced[prof] then
        anySynced = true
      end
    end
    if knownNow._empty or not anySynced then
      local banner = CreateFrame("Frame", nil, child, "BackdropTemplate")
      banner:SetSize(PanelContentWidth(), 36)
      banner:SetPoint("TOPLEFT", 0, y)
      if banner.SetBackdrop then
        banner:SetBackdrop({ bgFile = "Interface\Tooltips\UI-Tooltip-Background",
          edgeFile = "Interface\Tooltips\UI-Tooltip-Border",
          edgeSize = 10, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        banner:SetBackdropColor(0.16, 0.10, 0.02, 0.95)
      end
      local bt = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      FF.StyleText(bt, 12, FF.PARCH_RGB)
      bt:SetPoint("TOPLEFT", 10, -6)
      bt:SetPoint("TOPRIGHT", -10, -6)
      bt:SetJustifyH("LEFT")
      bt:SetText(GOLD .. "Known recipes not synced|r" .. PARCH ..
        " - open each profession window once (incl. Mining) so " ..
        "known recipes are excluded from Get recipes.|r")
      panel.rows[#panel.rows + 1] = banner
      y = y - 40
    end
    for i, r in ipairs(farms) do
      if i > 60 then break end
      local rowFrame, h = BuildProfRow(child, r, i, y)
      panel.rows[#panel.rows + 1] = rowFrame
      y = y - h - 4
    end
  elseif panelTab == "reps" then
    farms = RepRows()
    for i, r in ipairs(farms) do
      local rowFrame, h = BuildRepRow(child, r, i, y)
      panel.rows[#panel.rows + 1] = rowFrame
      y = y - h - 4
    end
  elseif panelTab == "quests" then
    farms = DungeonQuestRows()
    for i, r in ipairs(farms) do
      local rowFrame, h = BuildQuestRow(child, r, i, y)
      panel.rows[#panel.rows + 1] = rowFrame
      y = y - h - 4
    end
  else
    farms = FilteredFarms()
    for i, f in ipairs(farms) do
      local rowFrame, h = BuildRow(child, f, i, y)
      panel.rows[#panel.rows + 1] = rowFrame
      y = y - h - 4
    end
  end
  child:SetHeight(math.max(1, -y))
  if panel.priceSub and ForeverFarmPrices and ForeverFarmPrices.Label then
    panel.priceSub:SetText(MUTED .. ForeverFarmPrices.Label() .. "|r")
  end
  local mine = CharClass()
  panel.count:SetText(panelTab == "settings"
    and "Settings · character, prices, help"
    or panelTab == "profs"
    and (#farms .. (profView == "buy"
      and " unlearned recipes to get · AH/vendor/rep/quest/drop/trainer · profit x frequency"
      or " known recipes craftable from your mats · craft vs sell raw"))
    or panelTab == "reps"
    and (#farms .. " factions · Darnassus featured (Nightsaber)")
    or panelTab == "quests"
    and (#farms .. " dungeons with quests left · sorted by XP still available · all levels shown")
    or filterKind == "rotation"
    and ("Rotation trio - varied zone+type within ~15% of top; Shuffle for another")
    or (#farms .. " farms · ranked by stacked total value" ..
        (mine and (" · for " .. (CLASS_NAMES[mine] or mine)) or "") ..
        ((db.settings and db.settings.showOtherClasses)
          and " · other classes shown" or "")))
end

local function CreatePanel()
  local f = CreateFrame("Frame", "ForeverFarmPanel", UIParent, "BackdropTemplate")
  local savedW = db and db.settings and db.settings.panelWidth or 560
  local savedH = db and db.settings and db.settings.panelHeight or 560
  savedW = math.max(540, math.min(900, savedW))
  savedH = math.max(420, math.min(900, savedH))
  f:SetSize(savedW, savedH)
  if f.SetResizable then Safe(f.SetResizable, f, true) end
  if f.SetResizeBounds then Safe(f.SetResizeBounds, f, 540, 420, 900, 900)
  elseif f.SetMinResize then
    Safe(f.SetMinResize, f, 540, 420)
    if f.SetMaxResize then Safe(f.SetMaxResize, f, 900, 900) end
  end
  f:SetPoint("CENTER")
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  f:SetFrameStrata("DIALOG")
  StyleFrame(f)
  local headerBand = f:CreateTexture(nil, "ARTWORK")
  headerBand:SetPoint("TOPLEFT", 10, -10)
  headerBand:SetPoint("TOPRIGHT", -10, -10)
  headerBand:SetHeight(42)
  FF.ColorTexture(headerBand, 0.10, 0.07, 0.02, 0.55)
  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  FF.StyleText(title, 16, FF.GOLD_RGB)
  title:SetPoint("TOPLEFT", 16, -14)
  title:SetText(GOLD .. "ForeverFarm — Best farms for you|r")
  local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  FF.StyleText(sub, 11, FF.MUTED_RGB)
  sub:SetPoint("TOPLEFT", 16, -36)
  sub:SetPoint("TOPRIGHT", -16, -36)
  sub:SetJustifyH("LEFT")
  sub:SetWordWrap(false)
  if sub.SetMaxLines then Safe(sub.SetMaxLines, sub, 1) end
  local priceLabel = (ForeverFarmPrices and ForeverFarmPrices.Label
                      and ForeverFarmPrices.Label())
                     or "Prices: no scan data — using bundled estimates, scan AH to update"
  sub:SetText(MUTED .. priceLabel .. "|r")
  f.priceSub = sub
  local headLine = FF.Hairline(f, 16, -52, 100, 0.35)
  headLine:ClearAllPoints()
  headLine:SetPoint("TOPLEFT", 16, -52)
  headLine:SetPoint("TOPRIGHT", -16, -52)
  headLine:SetHeight(1)
  local listLine = FF.Hairline(f, 16, -164, 100, 0.22)
  listLine:ClearAllPoints()
  listLine:SetPoint("TOPLEFT", 16, -164)
  listLine:SetPoint("TOPRIGHT", -16, -164)
  listLine:SetHeight(1)

  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -6, -6)
  local clearBtn = GoldButton(f, "Clear map", 96, 22)
  clearBtn:SetPoint("TOPRIGHT", -42, -12)
  clearBtn:SetScript("OnClick", function() ClearMap() end)

  -- v0.9.0 tab bar: Farms | Quests | Reps | Profs | Settings.
  -- Each tab owns one control row; dropdowns replace the old
  -- crowded filter-button rows, checkboxes only for on/off.
  local tabs = { "farms", "quests", "reps", "profs", "settings" }
  f.tabBtns = {}
  local tx = 16
  for _, tab in ipairs(tabs) do
    local w = tab == "settings" and 112 or 100
    local b = GoldButton(f, tab, w, 24)
    b:SetPoint("TOPLEFT", tx, -56)
    local t = tab
    local accent = b:CreateTexture(nil, "OVERLAY")
    accent:SetHeight(3)
    accent:SetPoint("BOTTOMLEFT", 6, 2)
    accent:SetPoint("BOTTOMRIGHT", -6, 2)
    FF.ColorTexture(accent, 1, 0.82, 0, 0.95)
    accent:Hide()
    b.accent = accent
    b:SetScript("OnClick", function() SetPanelTab(t) end)
    f.tabBtns[tab] = b
    tx = tx + w + 4
  end

  f.dropdowns = {}
  f.fixedChecks = {}
  f.controlFrames = {}
  f.rows = {}
  local function Dropdown(parent, x, y, w, labelFn, optionsFn, onSelect)
    local dd = MakeDropdown(parent, x, y, w, labelFn, optionsFn, onSelect)
    f.dropdowns[#f.dropdowns + 1] = dd
    return dd
  end
  local function Check(parent, x, y, key, label)
    local cb = SettingCheck(parent, x, y, key, label)
    f.fixedChecks[#f.fixedChecks + 1] = { key = key, cb = cb }
    return cb
  end
  local function ControlFrame(tab)
    local fr = CreateFrame("Frame", nil, f)
    fr:SetSize(math.max(508, (f:GetWidth() or 560) - 32), 58)
    fr:SetPoint("TOPLEFT", 16, -86)
    f.controlFrames[tab] = fr
    return fr
  end
  local function Hint(parent, text)
    local lbl = parent:CreateFontString(nil, "OVERLAY",
                                        "GameFontHighlightSmall")
    FF.StyleText(lbl, 11, FF.MUTED_RGB)
    lbl:SetPoint("TOPLEFT", 2, -36)
    lbl:SetText(MUTED .. text .. "|r")
    return lbl
  end

  -- Farms tab controls
  local farmsCtl = ControlFrame("farms")
  local farmTypes = {
    { value = "all", label = "Best for me" },
    { value = "open", label = "Open world" },
    { value = "dungeon", label = "Dungeon" },
    { value = "mining", label = "Mining" },
    { value = "herbalism", label = "Herbalism" },
    { value = "skinning", label = "Skinning" },
    { value = "rotation", label = "Rotation" },
  }
  Dropdown(farmsCtl, 0, 0, 210,
    function()
      for _, o in ipairs(farmTypes) do
        if o.value == farmKind then return "Type: " .. o.label end
      end
      return "Type: Best for me"
    end,
    function() return farmTypes end,
    function(v)
      farmKind = v; filterKind = v
      db.settings.farmKind = v
      RefreshPanel()
    end)
  local shuffle = GoldButton(farmsCtl, "Shuffle", 76, 24)
  shuffle:SetPoint("TOPLEFT", 216, 0)
  shuffle:SetScript("OnClick", function()
    db.rotationSeed = (db.rotationSeed or 1) + 1
    farmKind = "rotation"; filterKind = "rotation"
    db.settings.farmKind = "rotation"
    RefreshPanel()
  end)
  Dropdown(farmsCtl, 0, -30, 210,
    function()
      return "Session: " ..
        ((db.settings and db.settings.sessionMinutes) or 60) .. " min"
    end,
    function()
      local opts = {}
      for _, m in ipairs({ 15, 30, 60, 120 }) do
        opts[#opts + 1] = { value = m, label = m .. " minutes" }
      end
      return opts
    end,
    function(v) db.settings.sessionMinutes = v; RefreshPanel() end)
  Check(farmsCtl, 216, -30, "showOtherClasses", "Other classes")
  Hint(farmsCtl, "")
  -- (session note moved into count line; keep layout clean)

  -- Quests tab controls
  local questsCtl = ControlFrame("quests")
  Dropdown(questsCtl, 0, 0, 220,
    function()
      local v = (db.settings and db.settings.repQuestSort) or "rep"
      return "Quest sort: " ..
        (v == "level" and "Level" or v == "zone" and "Pickup zone"
         or "XP rewarded")
    end,
    function()
      return {
        { value = "rep", label = "XP rewarded (high first)" },
        { value = "level", label = "Quest level" },
        { value = "zone", label = "Pickup zone" },
      }
    end,
    function(v) db.settings.repQuestSort = v; RefreshPanel() end)
  Check(questsCtl, 228, 0, "questMyLevel", "My lvl only")
  Check(questsCtl, 352, 0, "questHideDone", "Hide done")
  Hint(questsCtl, "All dungeons with quests left, any level")

  -- Reps tab controls
  local repsCtl = ControlFrame("reps")
  Dropdown(repsCtl, 0, 0, 190,
    function()
      return "Sort: " ..
        (((db.settings and db.settings.repSort) or "closest") == "name"
         and "Name" or "Closest to next")
    end,
    function()
      return {
        { value = "closest", label = "Closest to next standing" },
        { value = "name", label = "Faction name" },
      }
    end,
    function(v) db.settings.repSort = v; RefreshPanel() end)
  Dropdown(repsCtl, 196, 0, 210,
    function()
      local v = (db.settings and db.settings.repQuestSort) or "rep"
      return "Quest sort: " ..
        (v == "level" and "Level" or v == "zone" and "Zone" or "Rep")
    end,
    function()
      return {
        { value = "rep", label = "Rep rewarded (high first)" },
        { value = "level", label = "Quest level" },
        { value = "zone", label = "Zone" },
      }
    end,
    function(v) db.settings.repQuestSort = v; RefreshPanel() end)
  Check(repsCtl, 412, 0, "repGold", "Gold+Rep")
  Hint(repsCtl, "Mobs, quests and turn-ins per faction")

  -- Profs tab controls
  local profsCtl = ControlFrame("profs")
  Dropdown(profsCtl, 0, 0, 200,
    function()
      return "List: " ..
        (profView == "buy" and "Get recipes" or "Craft with my mats")
    end,
    function()
      return {
        { value = "craft", label = "Craft with my mats" },
        { value = "buy", label = "Get recipes" },
      }
    end,
    function(v) profView = v; RefreshPanel() end)
  Dropdown(profsCtl, 206, 0, 160,
    function()
      local v = (db.settings and db.settings.profFreqMin) or 0
      return "Freq: " .. (v == 0 and "Any" or (v .. "+ listed"))
    end,
    function()
      local opts = {}
      for _, v in ipairs(FREQ_STEPS) do
        opts[#opts + 1] = { value = v,
          label = v == 0 and "Any frequency" or (v .. "+ listed") }
      end
      return opts
    end,
    function(v) db.settings.profFreqMin = v; RefreshPanel() end)
  Dropdown(profsCtl, 372, 0, 156,
    function()
      return "Prof: " .. ((db.settings and db.settings.profFilter) or "All")
    end,
    function()
      local opts = { { value = "All", label = "All professions" } }
      local names = {}
      for name in pairs(CharProfessions()) do names[#names + 1] = name end
      table.sort(names)
      for _, n in ipairs(names) do
        opts[#opts + 1] = { value = n, label = n }
      end
      return opts
    end,
    function(v) db.settings.profFilter = v; RefreshPanel() end)
  Dropdown(profsCtl, 0, -30, 190,
    function()
      local v = (db.settings and db.settings.profSource) or "all"
      for _, o in ipairs(SOURCE_FILTERS) do
        if o.value == v then return "Source: " .. o.label end
      end
      return "Source: All sources"
    end,
    function() return SOURCE_FILTERS end,
    function(v) db.settings.profSource = v; RefreshPanel() end)
  local profHint = profsCtl:CreateFontString(nil, "OVERLAY",
                                             "GameFontHighlight")
  FF.StyleText(profHint, 11, FF.MUTED_RGB)
  profHint:SetPoint("TOPLEFT", 196, -36)
  profHint:SetText(MUTED .. "Get recipes: unknown only, by source; frequency = listed qty|r")

  -- Settings tab controls (price source + pin size; the rest of
  -- Settings scrolls below)
  local settingsCtl = ControlFrame("settings")
  Dropdown(settingsCtl, 0, 0, 360,
    function()
      local mode = (db.settings and db.settings.priceSource) or "auto"
      if ForeverFarmPrices and ForeverFarmPrices.Ages then
        for _, info in ipairs(ForeverFarmPrices.Ages()) do
          if info.key == mode then
            return "Prices: " .. info.label .. " - " .. info.detail
          end
        end
      end
      return "Prices: " .. mode
    end,
    function()
      local opts = {}
      if ForeverFarmPrices and ForeverFarmPrices.Ages then
        for _, info in ipairs(ForeverFarmPrices.Ages()) do
          opts[#opts + 1] = { value = info.key,
            label = info.label .. " - " .. info.detail }
        end
      end
      if #opts == 0 then
        opts = { { value = "auto", label = "Auto" },
                 { value = "auctionator", label = "Auctionator" },
                 { value = "ahledger", label = "AHledger" } }
      end
      return opts
    end,
    function(v)
      db.settings.priceSource = v
      if ForeverFarmPrices and ForeverFarmPrices.Init then
        pcall(ForeverFarmPrices.Init, v)
        Print(ForeverFarmPrices.Label())
      end
      RefreshPanel()
    end)
  local refreshBtn = GoldButton(settingsCtl, "Refresh prices", 150, 24)
  refreshBtn:SetPoint("TOPLEFT", 366, 0)
  refreshBtn:SetScript("OnClick", function()
    if ForeverFarmPrices and ForeverFarmPrices.Refresh then
      pcall(ForeverFarmPrices.Refresh, db.settings.priceSource)
      Print(ForeverFarmPrices.Label())
    end
    RefreshPanel()
  end)
  Dropdown(settingsCtl, 0, -30, 210,
    function()
      local v = (db.settings and db.settings.pinSize) or "small"
      return "Pin size: " .. v:sub(1, 1):upper() .. v:sub(2)
    end,
    function()
      return {
        { value = "small", label = "Small" },
        { value = "medium", label = "Medium" },
        { value = "large", label = "Large" },
      }
    end,
    function(v) db.settings.pinSize = v; RefreshPins(false) end)
  Hint(settingsCtl, "")
  local pinHint = settingsCtl:CreateFontString(nil, "OVERLAY",
                                               "GameFontHighlight")
  FF.StyleText(pinHint, 11, FF.MUTED_RGB)
  pinHint:SetPoint("TOPLEFT", 216, -36)
  pinHint:SetText(MUTED .. "map pin / waypoint marker size|r")

  -- Search (Farms/Quests/Reps/Profs lists)
  local search = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
  search:SetSize(180, 22)
  search:SetPoint("TOPRIGHT", -16, -116)
  search:SetAutoFocus(false)
  search:SetScript("OnTextChanged", function(self)
    searchText = (self:GetText() or ""):lower()
    RefreshPanel()
  end)
  search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  f.search = search

  local count = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  FF.StyleText(count, 11, FF.MUTED_RGB)
  count:SetPoint("TOPLEFT", 16, -150)
  count:SetPoint("TOPRIGHT", -16, -150)
  count:SetJustifyH("LEFT")
  count:SetWordWrap(false)
  if count.SetMaxLines then Safe(count.SetMaxLines, count, 1) end
  f.count = count

  local scroll = CreateFrame("ScrollFrame", "ForeverFarmScroll", f, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 16, -168)
  scroll:SetPoint("BOTTOMRIGHT", -36, 16)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(PanelContentWidth(), 400)
  scroll:SetScrollChild(child)
  f.scrollChild = child
  f.scroll = scroll

  -- v0.9.3 resizable panel: drag bottom-right corner; size is
  -- persisted and the list/controls reflow to the new width.
  local function LayoutPanel()
    local w = f:GetWidth() or 560
    local tabW = math.floor((w - 32 - 16) / 5)
    local x = 16
    for _, tab in ipairs(tabs) do
      local b = f.tabBtns[tab]
      if b then
        b:SetWidth(tabW)
        b:ClearAllPoints(); b:SetPoint("TOPLEFT", x, -56)
      end
      x = x + tabW + 4
    end
    for _, fr in pairs(f.controlFrames or {}) do
      fr:SetWidth(math.max(508, w - 32))
    end
    if f.scrollChild then f.scrollChild:SetWidth(PanelContentWidth()) end
    if f.search then
      f.search:SetWidth(math.max(140, math.min(240, w * 0.32)))
    end
  end
  f.LayoutPanel = LayoutPanel
  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(20, 20); grip:SetPoint("BOTTOMRIGHT", -3, 3)
  grip:SetFrameStrata("DIALOG")
  if grip.SetFrameLevel then
    Safe(grip.SetFrameLevel, grip, (f:GetFrameLevel() or 0) + 20)
  end
  local gripTex = grip:CreateTexture(nil, "OVERLAY")
  gripTex:SetAllPoints()
  gripTex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetScript("OnEnter", function(self)
    if GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine(GOLD .. "Drag to resize|r")
      GameTooltip:AddLine("/ffarm size reset restores 560x560", 0.9, 0.86, 0.75)
      GameTooltip:Show()
    end
  end)
  grip:SetScript("OnLeave", function()
    if GameTooltip then GameTooltip:Hide() end
  end)
  grip:SetScript("OnMouseDown", function()
    f._sizing = true
    Safe(f.StartSizing, f, "BOTTOMRIGHT")
  end)
  grip:SetScript("OnMouseUp", function()
    if not f._sizing then return end
    f._sizing = false
    Safe(f.StopMovingOrSizing, f)
    if db and db.settings then
      db.settings.panelWidth = math.floor(f:GetWidth() or 560)
      db.settings.panelHeight = math.floor(f:GetHeight() or 560)
    end
    LayoutPanel()
    RefreshPanel()
  end)
  f.resizeGrip = grip
  f:SetScript("OnSizeChanged", function(self, w, h)
    LayoutPanel()
    local now = (GetTime and GetTime()) or 0
    if self:IsShown() and now - (self._resizeRefreshAt or 0) > 0.15 then
      self._resizeRefreshAt = now
      RefreshPanel()
    end
    if C_Timer and C_Timer.After then
      self._resizeToken = (self._resizeToken or 0) + 1
      local token = self._resizeToken
      C_Timer.After(0.25, function()
        if f._resizeToken == token and f:IsShown() then RefreshPanel() end
      end)
    end
  end)
  LayoutPanel()

  f:Hide()
  return f
end

local function TogglePanel()
  if not panel then panel = CreatePanel() end
  if panel:IsShown() then panel:Hide()
  else panel:Show(); RefreshPanel() end
end

local function OpenPanelTab(tab)
  if not panel then panel = CreatePanel() end
  panel:Show(); SetPanelTab(tab); RefreshPanel()
end

----------------------------------------------------------------------
-- Minimap button (v0.9.1 robust restore)
-- v0.9.0 created it once at ADDON_LOADED, TOPLEFT of Minimap at
-- MEDIUM strata: minimap addons loading later (SexyMap-style square
-- minimaps, button collectors) could bury/reparent/hide it, other
-- buttons/clock covered the corner, and an error in HUD/target
-- creation before it meant it never existed. Now: created first,
-- re-ensured on PLAYER_LOGIN and on short delays, HIGH strata,
-- positioned by persisted angle on the minimap rim, draggable.
----------------------------------------------------------------------
local MINIMAP_DEFAULT_ANGLE = 215  -- degrees, lower-left rim

local function PositionMinimapButton()
  if not minimapBtn then return end
  local angle = (db and db.settings and db.settings.minimapAngle)
                or MINIMAP_DEFAULT_ANGLE
  local rad = math.rad(angle)
  minimapBtn:ClearAllPoints()
  if Minimap then
    local w = Minimap:GetWidth() or 140
    local h = Minimap:GetHeight() or 140
    local rx, ry = w / 2 + 2, h / 2 + 2
    minimapBtn:SetPoint("CENTER", Minimap, "CENTER",
                        math.cos(rad) * rx, math.sin(rad) * ry)
  else
    minimapBtn:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -120, -120)
  end
end

EnsureMinimapButton = function()
  if ForeverFarmCore and ForeverFarmCore.EnsureMinimap then
    minimapBtn = ForeverFarmCore.EnsureMinimap()
    return minimapBtn
  end
  if not minimapBtn then
    local parent = Minimap or UIParent
    local b = CreateFrame("Button", "ForeverFarmMinimapButton", parent)
    b:SetSize(32, 32)
    local icon = b:CreateTexture(nil, "BACKGROUND")
    icon:SetSize(20, 20); icon:SetPoint("CENTER")
    icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(52, 52); border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function(self)
      self._dragging = true; self._dragMoved = false
    end)
    b:SetScript("OnDragStop", function(self)
      self._dragging = false
    end)
    b:SetScript("OnUpdate", function(self)
      if not self._dragging or not Minimap then return end
      local cx, cy = Minimap:GetCenter()
      if not cx then return end
      local scale = UIParent and UIParent:GetEffectiveScale() or 1
      local mx, my = GetCursorPosition()
      mx, my = mx / scale, my / scale
      local angle = math.deg(math.atan2(my - cy, mx - cx))
      if db and db.settings then db.settings.minimapAngle = angle end
      self._dragMoved = true
      PositionMinimapButton()
    end)
    b:SetScript("OnClick", function(self, btn)
      if self._dragMoved then self._dragMoved = false; return end
      if btn == "RightButton" then
        if IsShiftKeyDown and IsShiftKeyDown() then
          if session then StopSession()
          else Print("No session running.") end
        else OpenPanelTab("settings") end
      else TogglePanel() end
    end)
    b:SetScript("OnEnter", function(self)
      if GameTooltip then
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(GOLD .. "ForeverFarm|r")
        GameTooltip:AddLine("Left-click: panel (last tab)", 0.9, 0.86, 0.75)
        GameTooltip:AddLine("Right-click: Settings tab", 0.9, 0.86, 0.75)
        GameTooltip:AddLine("Drag: move around minimap · Shift+right-click: stop session",
                            0.62, 0.56, 0.44)
        GameTooltip:Show()
      end
    end)
    b:SetScript("OnLeave", function()
      if GameTooltip then GameTooltip:Hide() end
    end)
    minimapBtn = b
  end
  -- Re-assert parent/strata/visibility every ensure: a minimap addon
  -- that loaded after us may have reparented, restacked or hidden it.
  if Minimap and minimapBtn:GetParent() ~= Minimap then
    minimapBtn:SetParent(Minimap)
  end
  minimapBtn:SetFrameStrata("HIGH")
  if Minimap and Minimap.GetFrameLevel then
    minimapBtn:SetFrameLevel((Minimap:GetFrameLevel() or 0) + 10)
  end
  PositionMinimapButton()
  local show = not (db and db.settings)
               or db.settings.minimapButton ~= false
  if show then minimapBtn:Show() else minimapBtn:Hide() end
  return minimapBtn
end

----------------------------------------------------------------------
-- Events
----------------------------------------------------------------------
local frame = Safe(CreateFrame, "Frame")
-- Old + modern event names registered side by side via pcall:
-- whichever the client knows will fire, unknown names are skipped.
-- TRADE_SKILL_UPDATE/TRADE_SKILL_SHOW are legacy (unknown on the
-- modern client); TRADE_SKILL_LIST_UPDATE / SKILL_LINES_CHANGED
-- are their replacements. BANKFRAME_OPENED/AUCTION_HOUSE_CLOSED
-- may be superseded by PLAYER_INTERACTION_MANAGER_FRAME_*.
for _, ev in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN",
                      "PLAYER_ENTERING_WORLD", "PLAYER_TARGET_CHANGED",
                      "UNIT_COMBAT", "PARTY_KILL", "CHAT_MSG_LOOT",
                      "CHAT_MSG_MONEY",
                      "PLAYER_REGEN_ENABLED", "PLAYER_LOGOUT",
                      "TAXIMAP_OPENED",
                      "AUCTION_HOUSE_CLOSED", "BANKFRAME_OPENED",
                      "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE",
                      "TRADE_SKILL_LIST_UPDATE",
                      "TRADE_SKILL_DATA_SOURCE_CHANGED",
                      "SKILL_LINES_CHANGED",
                      "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
                      "QUEST_TURNED_IN", "QUEST_LOG_UPDATE" }) do
  SafeRegisterEvent(frame, ev)
end

local function OnEventHandler(_, event, ...)
  if event == "ADDON_LOADED" then
    if (...) ~= ADDON then return end
    -- v0.4.1 rename migration: adopt settings/sessions from the old
    -- ForeverFarm SavedVariables (declared in the .toc so it still loads
    -- after the old folder is deleted) the first time ForeverFarmDB is empty.
    if (not ForeverFarmDB or not next(ForeverFarmDB)) and type(ForeverFarm) == "table"
       and next(ForeverFarm) then
      ForeverFarmDB = ForeverFarm
      Print("Settings migrated from the old ForeverFarm addon.")
    end
    db = ForeverFarmDB
    db.sessions = db.sessions or {}
    db.mobNames = db.mobNames or {}
    db.settings = db.settings or {}
    local defaults = { marker = true, pet = true, mark = false,
                       combatLog = false, pins = true, routeNodes = false,
                       hudSessionOnly = true, skinning = true,
                       stackNodes = true, pinSize = "small",
                       showOtherClasses = false, navArrow = true,
                       sessionMinutes = 60, priceSource = "auto",
                       useTomTom = false, navLock = false,
                       navScale = 1, questMyLevel = false,
                       questHideDone = true, profFreqMin = 0, profFilter = "All", profSource = "all",
                       repSort = "closest", repQuestSort = "rep", repGold = true,
                       panelTab = "farms", farmKind = "all",
                       minimapButton = true, minimapAngle = 215,
                       panelWidth = 560, panelHeight = 560, hudScale = 1 }
    for k, v in pairs(defaults) do
      if db.settings[k] == nil then db.settings[k] = v end
    end
    -- v0.5.3: Web/Baked sources removed; migrate saved choice.
    if db.settings.priceSource == "web"
       or db.settings.priceSource == "baked" then
      db.settings.priceSource = "auto"
    end
    db.macroOpts = db.settings  -- v0.1 compat alias
    panelTab = db.settings.panelTab or "farms"
    farmKind = db.settings.farmKind or "all"
    SetPanelTab(panelTab)
    -- Addon-first prices: Auctionator/AHledger scan data, bundled
    -- estimates only as silent fallback; reprices ranking/routes/loot.
    if ForeverFarmPrices then
      ForeverFarmPrices.OnExternalUpdate = function(why)
        pcall(ForeverFarmPrices.Refresh, db.settings.priceSource)
        Print("Prices updated (" .. tostring(why) .. "): "
              .. ForeverFarmPrices.Label())
        if panel and panel:IsShown() then RefreshPanel() end
      end
    end
    if ForeverFarmPrices and ForeverFarmPrices.Init then
      local okP = pcall(ForeverFarmPrices.Init, db.settings.priceSource)
      if okP and ForeverFarmPrices.source ~= "bundled" then
        Print(ForeverFarmPrices.Label())
      end
    end
    -- Minimap button first + pcall-guarded siblings, so a failure
    -- elsewhere can never leave the user without an entry point.
    pcall(EnsureMinimapButton)
    local okT, tb = pcall(CreateTargetButton); if okT then targetButton = tb end
    local okH, hf = pcall(CreateHUD); if okH then hud = hf end
    local okN, nf = pcall(CreateNavArrow); if okN then navArrow = nf end
    if C_Timer and C_Timer.After then
      C_Timer.After(2, function() pcall(EnsureMinimapButton) end)
      C_Timer.After(6, function() pcall(EnsureMinimapButton) end)
    end
    if WorldMapFrame and WorldMapFrame.HookScript then
      pcall(WorldMapFrame.HookScript, WorldMapFrame, "OnShow",
            function() pcall(RefreshPins, false) end)
    end
    if db.currentMob then pcall(ApplyMacro, db.currentMob) end
    Print("v1.1.0 loaded. /ffarm for the panel (Farms/Quests/Reps/Profs/Settings), /ffarm help for commands.")

  elseif event == "BANKFRAME_OPENED" then
    pcall(ScanBank)
    if panel and panel:IsShown() and filterKind == "profs" then
      RefreshPanel()
    end

  elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_UPDATE"
      or event == "TRADE_SKILL_LIST_UPDATE"
      or event == "TRADE_SKILL_DATA_SOURCE_CHANGED"
      or event == "SKILL_LINES_CHANGED" then
    -- Capture known recipes (IDs/names/products, per profession)
    -- from the open profession window; Mining smelts included.
    if db then
      local okCap, captured = pcall(CaptureKnownRecipes)
      if okCap and captured and captured > 0
         and panel and panel:IsShown() and panelTab == "profs" then
        RefreshPanel()
      end
    end

  elseif event == "TAXIMAP_OPENED" then
    pcall(RecordTaxiNodes)

  elseif event == "AUCTION_HOUSE_CLOSED"
      or event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
    -- Scan finished / AH closed -> reprice without /reload.
    -- Interaction-hide fires for many frames; only act if prices
    -- actually change source or matched count.
    if ForeverFarmPrices and ForeverFarmPrices.Refresh then
      local before = ForeverFarmPrices.source .. ":"
                     .. tostring(ForeverFarmPrices.count)
      pcall(ForeverFarmPrices.Refresh, db and db.settings
            and db.settings.priceSource or "auto")
      local after = ForeverFarmPrices.source .. ":"
                    .. tostring(ForeverFarmPrices.count)
      if after ~= before then
        Print("Prices updated: " .. ForeverFarmPrices.Label())
      end
      if panel and panel:IsShown() then RefreshPanel() end
    end

  elseif event == "PLAYER_LOGIN" then
    pcall(EnsureMinimapButton)
    local c = ScanCharacter()
    Print("Character scanned: " .. (c.name or "?") .. " lvl " .. (c.level or "?") ..
          " " .. (c.class or "") .. ", " .. Money(c.goldCopper) ..
          ". Saved for dashboard import on logout/reload.")

  elseif event == "QUEST_TURNED_IN" then
    -- v1.1.0 chain navigation auto-advance.
    local turnedId = ...
    pcall(FF.ChainNavAdvance, turnedId)
    if panel and panel:IsShown()
       and (panelTab == "quests" or panelTab == "reps") then
      RefreshPanel()
    end

  elseif event == "QUEST_LOG_UPDATE" then
    -- Fallback if QUEST_TURNED_IN is unknown on this client:
    -- advance only when the navigated quest now reads complete.
    if chainNav and QuestDone(chainNav.currentId) then
      pcall(FF.ChainNavAdvance, chainNav.currentId)
    end

  elseif event == "PLAYER_REGEN_ENABLED" then
    if pendingMacro then
      local m = pendingMacro; pendingMacro = nil
      ApplyMacro(m)
      Print("Macro updated -> /targetexact " .. m)
    end

  elseif event == "PLAYER_TARGET_CHANGED" then
    if UnitExists("target") and Safe(UnitCanAttack, "player", "target") then
      local guid = Safe(UnitGUID, "target")
      local entry = EntryFromGUID(guid)
      if entry then
        local nm = Safe(UnitName, "target")
        if nm and not IsSecret(nm) then db.mobNames[entry] = nm end
        if Safe(UnitAffectingCombat, "target") and not pullTimes[guid] then
          pullTimes[guid] = GetTime()
        end
      end
    end

  elseif event == "UNIT_COMBAT" then
    local unit = ...
    if unit == "target" and UnitExists("target") then
      local guid = Safe(UnitGUID, "target")
      if guid and not IsSecret(guid) and not pullTimes[guid] then
        pullTimes[guid] = GetTime()
      end
    end

  elseif event == "PARTY_KILL" then
    local _, targetGUID = ...
    if not IsSecret(targetGUID) then RecordKill(targetGUID) end

  elseif event == "CHAT_MSG_LOOT" then
    if not session then return end
    local msg = ...
    if msg and not IsSecret(msg) then
      -- Own loot only: "You receive loot/item: ..." Party members'
      -- loot and crafted items ("You create:") are not farm income.
      if msg:match("^You receive") or msg:match("^You loot") then
        local itemID = msg:match("|Hitem:(%d+)")
        if itemID then
          itemID = tonumber(itemID)
          local count = tonumber(msg:match("x(%d+)%.?$")) or 1
          session.loot[itemID] = (session.loot[itemID] or 0) + count
          local nm = msg:match("|h%[(.-)%]|h")
          if nm then
            session.lootNames = session.lootNames or {}
            session.lootNames[itemID] = nm
          end
        end
      end
    end

  elseif event == "CHAT_MSG_MONEY" then
    if not session then return end
    local msg = ...
    if msg and not IsSecret(msg) and msg:match("^You") then
      local g = tonumber(msg:match("(%d+) Gold")) or 0
      local sv = tonumber(msg:match("(%d+) Silver")) or 0
      local cp = tonumber(msg:match("(%d+) Copper")) or 0
      session.goldLootedCopper = (session.goldLootedCopper or 0)
        + g * 10000 + sv * 100 + cp
    end

  elseif event == "PLAYER_LOGOUT" then
    if session then
      session.endedAt = time()
      session.endGold = Safe(GetMoney)
    end
    Safe(ScanCharacter)
  end
end

if frame then frame:SetScript("OnEvent", function(_, event, ...)
  local ok, err = pcall(OnEventHandler, _, event, ...)
  if not ok then
    Print("error on " .. tostring(event) .. ": " .. tostring(err)
          .. " — please screenshot this for a fix.")
  end
end) end -- frame exists

----------------------------------------------------------------------
-- Slash commands (v0.1 commands preserved)
----------------------------------------------------------------------
SLASH_FOREVERFARM1 = "/ffarm"
SLASH_FOREVERFARM2 = "/foreverfarm"
-- Core (loaded first) already registered the slash command and
-- minimap button; install the real handler into it. Fall back to
-- direct registration if core is somehow missing.
local function ForeverFarmSlashHandler(input)
  local cmd, rest = (input or ""):match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if cmd == "profs" or cmd == "professions" then
    if rest:lower():match("^buy") or rest:lower():match("^get")
       then profView = "buy"
    elseif rest:lower():match("^craft") then profView = "craft" end
    if not panel then panel = CreatePanel() end
    panel:Show(); SetPanelTab("profs"); RefreshPanel()
  elseif cmd == "reps" or cmd == "rep" or cmd == "reputations" then
    if not panel then panel = CreatePanel() end
    panel:Show(); SetPanelTab("reps"); RefreshPanel()
  elseif cmd == "quests" then
    if not panel then panel = CreatePanel() end
    panel:Show(); SetPanelTab("quests"); RefreshPanel()
  elseif cmd == "settings" or cmd == "options" or cmd == "config" then
    if not panel then panel = CreatePanel() end
    panel:Show(); SetPanelTab("settings"); RefreshPanel()
  elseif cmd == "farms" then
    if not panel then panel = CreatePanel() end
    panel:Show(); SetPanelTab("farms"); RefreshPanel()
  elseif cmd == "" or cmd == "panel" then
    TogglePanel()
  elseif cmd == "scan" then
    local c = ScanCharacter()
    Print("Scanned " .. (c.name or "?") .. ": lvl " .. (c.level or "?") .. " " ..
          (c.class or "") .. ", " .. Money(c.goldCopper) .. ", " ..
          #(c.professions or {}) .. " professions. /reload to flush SavedVariables.")
  elseif cmd == "macro" and rest ~= "" then
    CreateTargetMacro(rest)
  elseif cmd == "target" then
    if UnitExists("target") then CreateTargetMacro(UnitName("target"))
    else Print("Target a mob first, or /ffarm macro <mob name>.") end
  elseif cmd == "button" then
    if targetButton:IsShown() then targetButton:Hide() else targetButton:Show() end
    Print("Target button " .. (targetButton:IsShown() and "shown" or "hidden") .. " (Shift-drag to move).")
  elseif cmd == "hud" then
    if hud:IsShown() then hud:Hide() else hud:Show(); UpdateHUD() end
  elseif cmd == "pins" then
    local sub = rest:lower()
    local sizeArg = sub:match("^size%s+(%a+)$")
    if sizeArg and (sizeArg == "small" or sizeArg == "medium" or sizeArg == "large") then
      db.settings.pinSize = sizeArg
      RefreshPins(false)
      Print("Pin size = " .. sizeArg .. " (also in panel settings).")
    elseif sub == "off" then ClearPins(); Print("Pins cleared.")
    elseif sub == "debug" then PinsDebug()
    elseif sub == "force" then
      if pinsFarm or selectedFarm then ShowPins(pinsFarm or selectedFarm, true)
      else Print("Pick a farm in the panel first (/ffarm).") end
    elseif pinsFarm then ShowPins(pinsFarm)
    elseif selectedFarm then ShowPins(selectedFarm)
    else Print("Pick a farm in the panel first (/ffarm).") end
  elseif cmd == "classdebug" then
    local mine = CharClass()
    Print("Class: " .. tostring(mine) .. " (" ..
          tostring(db.character and db.character.class) .. "/" ..
          tostring(db.character and db.character.classFile) ..
          "), other classes shown: " ..
          tostring(db.settings.showOtherClasses))
    local counts, suitable = {}, 0
    for _, f in ipairs((ForeverFarmClassFarms and ForeverFarmClassFarms.farms) or {}) do
      for _, cl in ipairs(FarmClasses(f)) do
        counts[cl] = (counts[cl] or 0) + 1
      end
      if ClassSuitable(f) then suitable = suitable + 1 end
    end
    local parts = {}
    for cl in pairs(CLASS_NAMES) do
      parts[#parts + 1] = cl .. "=" .. (counts[cl] or 0)
    end
    table.sort(parts)
    Print("Class dungeon farms per class: " .. table.concat(parts, " ") ..
          " · suitable for you: " .. suitable)
  elseif cmd == "nav" then
    local navArg = rest:lower()
    if navArg == "lock" or navArg == "unlock" then
      db.settings.navLock = (navArg == "lock")
      Print("Navigation arrow " .. navArg .. "ed.")
    elseif navArg:match("^scale") then
      local sc = tonumber(navArg:match("([%d%.]+)"))
      if sc and sc >= 0.5 and sc <= 2 then
        db.settings.navScale = sc
        if navArrow then navArrow:SetScale(sc) end
        Print("Navigation arrow scale " .. sc .. ".")
      else
        Print("Usage: /ffarm nav scale 0.5-2 (e.g. 1.3)")
      end
    elseif navArg == "off" then
      ClearNavTarget(); Print("Navigation arrow off (re-arm with Pins/Start Farm).")
    elseif navDest then
      Print("Nav target: " .. navDest.name .. " in " .. navDest.zone ..
            " (mapID " .. tostring(navDest.mapID) .. "), dist " ..
            (navDest._dist and string.format("%d yd", navDest._dist) or "cross-zone") ..
            ", TomTom: " .. tostring(db.settings.useTomTom and _G.TomTom ~= nil))
    else
      Print("No nav target. Pick a farm and hit Pins/Start Farm.")
    end
  elseif cmd == "prices" then
    local P = ForeverFarmPrices
    if not P then Print("Price engine not loaded.")
    else
      local modeArg = rest:lower():gsub("%s+", "")
      if modeArg == "debug" then
        pcall(P.Refresh, db.settings.priceSource)
        Print("Price debug (mode=" .. tostring(P.mode)
              .. ", source=" .. tostring(P.source)
              .. ", auto->" .. tostring(P.autoSource) .. "):")
        for _, line in ipairs(P.auctionatorDebug or {}) do
          Print("  " .. line)
        end
        if panel and panel:IsShown() then RefreshPanel() end
        modeArg = ""
      end
      if modeArg ~= "" then
        local valid = { auto = true, auctionator = true,
                        ahledger = true }
        if valid[modeArg] then
          db.settings.priceSource = modeArg
          pcall(P.Init, modeArg)
          if panel and panel:IsShown() then RefreshPanel() end
        else
          Print("Usage: /ffarm prices [auto|auctionator|ahledger|debug]")
        end
      end
      Print(P.Label())
      if P.ahledgerScan then
        Print(string.format("  AHledger latest scan: %s (%s %s, %d listings, %d farm items matched)%s",
          (date or os.date)("%Y-%m-%d %H:%M", P.ahledgerScan.ts or 0),
          tostring(P.ahledgerScan.ruleset), tostring(P.ahledgerScan.faction),
          P.ahledgerScan.listings or 0, P.ahledgerScan.matched or 0,
          (P.source == "AHledger") and " - in use"
            or " - not in use"))
      else
        Print("  No AHledger scan found. Scan at the AH (auto-refreshes on close).")
      end
      if P.auctionatorData then
        Print(string.format("  Auctionator: %d farm items priced%s",
          P.auctionatorData.matched or 0,
          (P.source == "Auctionator") and " - in use" or ""))
      end
      if P.movers and #P.movers > 0 then
        Print("  Top movers vs bundled estimates:")
        for i = 1, math.min(8, #P.movers) do
          local m = P.movers[i]
          Print(string.format("    %s: %s -> %s (%+.0f%%)", m.name,
            Money(m.baked), Money(m.now), m.pct))
        end
      end
      if P.repriceError then Print("  Reprice error: " .. P.repriceError) end
    end
  elseif cmd == "minimap" then
    local sub = rest:lower():gsub("%s+", "")
    if sub == "hide" then
      db.settings.minimapButton = false; EnsureMinimapButton()
      Print("Minimap button hidden. /ffarm minimap show to restore.")
    elseif sub == "reset" then
      db.settings.minimapButton = true
      db.settings.minimapAngle = 215
      EnsureMinimapButton()
      Print("Minimap button reset to lower-left of the minimap.")
    elseif sub == "show" or sub == "" then
      db.settings.minimapButton = true; EnsureMinimapButton()
      Print("Minimap button shown (drag to move, right-click = Settings).")
    else
      Print("Usage: /ffarm minimap [show|hide|reset]")
    end
  elseif cmd == "size" then
    local sub = rest:lower():gsub("%s+", "")
    if not panel then panel = CreatePanel() end
    if sub == "reset" or sub == "" and false then
      db.settings.panelWidth, db.settings.panelHeight = 560, 560
      db.settings.hudScale = 1
      panel:SetSize(560, 560)
      if panel.LayoutPanel then panel.LayoutPanel() end
      if hud then Safe(hud.SetScale, hud, 1) end
      panel:Show(); RefreshPanel()
      Print("Panel size reset to 560x560, HUD scale reset.")
    else
      local w, h = sub:match("^(%d+)x(%d+)$")
      if w then
        w = math.max(540, math.min(900, tonumber(w)))
        h = math.max(420, math.min(900, tonumber(h)))
        db.settings.panelWidth, db.settings.panelHeight = w, h
        panel:SetSize(w, h)
        if panel.LayoutPanel then panel.LayoutPanel() end
        panel:Show(); RefreshPanel()
        Print("Panel size set to " .. w .. "x" .. h .. ".")
      else
        Print("Panel is " .. math.floor(panel:GetWidth() or 560) .. "x" ..
          math.floor(panel:GetHeight() or 560) ..
          ". Drag bottom-right corner, /ffarm size reset, or /ffarm size 700x650.")
      end
    end
  elseif cmd == "clear" then
    ClearMap()
  elseif cmd == "start" then
    StartSession(rest ~= "" and rest or nil)
  elseif cmd == "stop" then
    StopSession()
  elseif cmd == "opts" then
    local key = rest:lower()
    local map = { marker = "marker", mark = "mark", pet = "pet" }
    if map[key] then
      db.settings[map[key]] = not db.settings[map[key]]
      Print("Option '" .. key .. "' = " .. tostring(db.settings[map[key]]) ..
            ". Re-run /ffarm macro to apply.")
    else
      Print("Options: marker, mark, pet. Current: marker=" .. tostring(db.settings.marker) ..
            " mark=" .. tostring(db.settings.mark) .. " pet=" .. tostring(db.settings.pet))
    end
  elseif cmd == "status" then
    if session then
      local s = SessionStats()
      Print(string.format("Session: %s, %.0f min, %d kills, %.1fg/hr actual.",
        session.farm, s.secs / 60, s.kills, s.gph))
    else
      Print("No session running. Current mob: " .. (db.currentMob or "none") .. ".")
    end
  else
    Print("Commands:")
    Print("  /ffarm — panel, last tab (Farms/Quests/Reps/Profs/Settings)")
    Print("  /ffarm farms|quests|reps|profs|settings — open that tab")
    Print("  /ffarm scan — re-read character info")
    Print("  /ffarm profs [get|craft] — recipes to get (AH/vendor/rep/quest/drop/trainer) / craft vs sell raw")
    Print("  /ffarm reps — reputation guide (mobs/quests/turn-ins per faction)")
    Print("  /ffarm macro <mob> / target / button / hud / clear / classdebug / pins [off|force|debug|size small|medium|large]")
    Print("  /ffarm start [name] / stop / status / prices [auto|auctionator|ahledger] / opts marker|mark|pet")
    Print("  /ffarm minimap [show|hide|reset] — minimap button (drag to move)")
    Print("  /ffarm size [reset|700x650] — resizable panel (drag bottom-right corner)")
    Print("Data saves to SavedVariables on logout/reload for dashboard import.")
  end
end

if ForeverFarmCore then
  ForeverFarmCore.handler = ForeverFarmSlashHandler
else
  SlashCmdList["FOREVERFARM"] = ForeverFarmSlashHandler
end
