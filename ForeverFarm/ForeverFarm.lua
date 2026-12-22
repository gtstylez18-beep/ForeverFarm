-- ForeverFarm v1.2.21 — ranked farming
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
local panelTab = "farms"  -- farms|favorites|dungeons|reps|profs|settings
local dungeonView = "quests"  -- dungeons sub-tab: quests|gold (v1.2.0-dev)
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

-- Shared appearance (panel + HUD): font family, size offset and
-- body text color from Settings. Panel delta clamped so fixed
-- row heights never overlap at large HUD sizes; rows rebuild
-- (RefreshPanel) on change so text reflows.
FF.Appearance = function()
  local st = (db and db.settings) or {}
  return st.hudFont or "friz", st.hudFontSize or 12,
         st.hudTextColor or "parchment"
end
function FF.StyleText(fs, size, color, numeric)
  if not fs then return fs end
  local fam, baseSize, colorName = FF.Appearance()
  local delta = math.max(-2, math.min(3, baseSize - 12))
  local fonts = { friz = FF.FONT, arial = FF.NUM_FONT,
    morpheus = "Fonts\\MORPHEUS.TTF", skurri = "Fonts\\skurri.TTF" }
  local font = fonts[fam] or FF.FONT
  if numeric and fam == "friz" then font = FF.NUM_FONT end
  if fs.SetFont then
    Safe(fs.SetFont, fs, font, (size or 12) + delta, "")
  end
  if color == FF.PARCH_RGB then
    local cols = { parchment = FF.PARCH_RGB,
      gold = { 1, 0.82, 0 }, white = { 1, 1, 1 },
      cyan = { 0.45, 0.85, 1 }, green = { 0.45, 1, 0.55 } }
    color = cols[colorName] or color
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
  ["Free Farm"] = "Interface\Icons\INV_Misc_Coin_01",
}
-- UI pass v1.2.0: hover tooltips for buttons/tabs (discoverability).
FF.BUTTON_TIPS = {
  farms = { "Farms", "Gold farms ranked for your class, professions and session length. Click a row to expand." },
  favorites = { "Favorites", "Farms you starred, ranked with live prices." },
  dungeons = { "Dungeons", "Gold per run estimates and dungeon quests you have not done, with prerequisite chains." },
  reps = { "Reputations", "Faction guide: quests, mob farms and turn-ins still available to you." },
  profs = { "Professions", "Craft vs sell from your mats, and unknown recipes worth getting." },
  settings = { "Settings", "Price source, pin size, toggles, character summary and help." },
  ["Clear map"] = { "Clear map", "Remove pins, route line and navigation arrow. A running session is not stopped." },
  Shuffle = { "Shuffle rotation", "Pick another varied trio of farms near the top value." },
  ["Start Farm"] = { "Start Farm", "Arm target macro, map pins/route, navigation and the session HUD." },
  Macro = { "Target macro", "Create/update the quick-target macro for this mob." },
  Pins = { "Pins", "Show spawn pins / route on the world map and arm the navigation arrow." },
  Route = { "Route", "Draw the gathering route on the map and navigate to the nearest point on it." },
  Entrance = { "Entrance pins", "Pin the dungeon entrance and navigate there." },
  Stop = { "Stop session", "End the session AND stop navigation (arrow, minimap route, pins cleared)." },
  ["Route to map"] = { "Route to map", "Redraw pins/route and open the world map to the farm zone. Session keeps running." },
  ["Edit waypoints"] = { "Edit waypoints", "Open the world map in waypoint-edit mode for the active route. Drag dots, click the line to add, right-click a dot to delete; Save updates map, minimap and navigation immediately." },
  ["Add waypoint"] = { "Add waypoint here", "Insert a waypoint at your current position into the active route, ordered by the nearest route segment. Saved immediately; map, minimap and navigation update." },
  ["Free Farm"] = { "Free Farm", "Start a free-roam session: no selected farm, route or navigation. HUD tracks timer, kills, loot value and actual g/hr while you do your own thing. /ffarm free" },
  ["Refresh prices"] = { "Refresh prices", "Re-read Auctionator/AHledger scan data and re-rank. Scan the AH first for fresh prices." },
}
FF.ShowTip = function(owner, tip)
  if not GameTooltip or not tip then return end
  GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
  GameTooltip:AddLine(GOLD .. tip[1] .. "|r")
  if tip[2] then GameTooltip:AddLine(tip[2], 0.9, 0.86, 0.75, true) end
  GameTooltip:Show()
end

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
  b._tip = FF.BUTTON_TIPS[text]
  if not b._tip and text and text:sub(1, 6) == "Pins: " then
    b._tip = FF.BUTTON_TIPS["Pins"]
  end
  if not b._tip and text and text:sub(1, 9) == "Navigate " then
    b._tip = { "Navigate", "Arm pins, arrow and travel plan to the next unfinished step. Auto-advances on turn-in." }
  end
  if not b._tip and text and text:sub(1, 8) == "Show all" then
    b._tip = { "Show all", "Expand the full list." }
  end
  b:SetScript("OnEnter", function(self)
    local f2 = self.GetFontString and Safe(self.GetFontString, self)
    if f2 and f2.SetTextColor then f2:SetTextColor(1, 0.82, 0, 1) end
    FF.ShowTip(self, self._tip)
  end)
  b:SetScript("OnLeave", function(self)
    local f2 = self.GetFontString and Safe(self.GetFontString, self)
    if f2 then FF.StyleText(f2, 12, FF.PARCH_RGB) end
    if GameTooltip then GameTooltip:Hide() end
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
  btn._tip = { "Choose", "Click to pick an option." }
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

-- v1.2.4 segmented buttons: pick-one filters as a button row
-- (active = gold + locked highlight, inactive = muted/recessed)
-- instead of dropdowns, where the option set is small and fixed.
FF.MakeSegmented = function(parent, x, y, options, getValue, onSelect, btnW)
  local frame = CreateFrame("Frame", nil, parent)
  local gap = 2
  local totalW = 0
  for _, o in ipairs(options) do totalW = totalW + (o.width or btnW or 64) + gap end
  frame:SetSize(math.max(1, totalW - gap), 24)
  frame:SetPoint("TOPLEFT", x, y)
  frame.buttons = {}
  local bx = 0
  for _, opt in ipairs(options) do
    local w = opt.width or btnW or 64
    local b = GoldButton(frame, opt.label, w, 24)
    b:SetPoint("TOPLEFT", bx, 0)
    b._value = opt.value
    b._opt = opt
    b._tip = opt.tip or { opt.label, "Select " .. opt.label .. "." }
    local value = opt.value
    b:SetScript("OnClick", function()
      onSelect(value)
      if frame.Update then frame.Update() end
    end)
    b:SetScript("OnLeave", function()
      if GameTooltip then GameTooltip:Hide() end
      if frame.Update then frame.Update() end
    end)
    frame.buttons[#frame.buttons + 1] = b
    bx = bx + w + gap
  end
  frame.Update = function()
    local ok, cur = pcall(getValue)
    if not ok then cur = nil end
    for _, b in ipairs(frame.buttons) do
      if b._opt and b._opt.labelFn then
        local okLabel, label = pcall(b._opt.labelFn)
        if okLabel and label then b:SetText(label) end
      end
      local active = b._value == cur
      local fs = b.GetFontString and Safe(b.GetFontString, b)
      if fs then
        FF.StyleText(fs, 12, active and FF.GOLD_RGB or FF.MUTED_RGB)
      end
      if b.SetAlpha then b:SetAlpha(active and 1 or 0.72) end
      if active then
        if b.LockHighlight then Safe(b.LockHighlight, b) end
      elseif b.UnlockHighlight then Safe(b.UnlockHighlight, b) end
    end
  end
  frame.Update()
  return frame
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
-- our synchronous SetMapID (tester: Route on Burning Steppes left the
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
-- tester picked a Felwood farm while elsewhere and expected the map to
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
  -- Capitals (best-guess Classic Era ids; runtime discovery fixes)
  ["Stormwind City"] = 1453, ["Ironforge"] = 1455,
  ["Darnassus"] = 1457, ["Orgrimmar"] = 1454,
  ["Thunder Bluff"] = 1456, ["Undercity"] = 1458,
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
  ["Mount Hyjal"] = { fly = "Tainted Foothills FP (55.1, 82.5) south / Summit of Eternity FP (68.6, 44.1) north; enter via Darkwhisper Gorge from Everlook", x = 55.1, y = 82.5 },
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
  ["Blackrock Mountain"] = { fly = "Thorium Point, Searing Gorge (Alliance FP)", x = 37.9, y = 30.4, flyZone = "Searing Gorge", mapZone = "Searing Gorge" },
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

-- Canonical zone for planner comparisons: capitals report as
-- their own zone ("Stormwind City") while graph nodes sit in the
-- surrounding zone ("Elwynn Forest"). Without this, starting a
-- farm in Stormwind seeded no start node, produced no plan, and
-- the arrow told the player to walk 3000+ yd to the farm.
FF.CanonZone = function(z)
  if not z then return nil end
  local a = ForeverFarmTravel and ForeverFarmTravel.zoneAliases
  return (a and a[z]) or z
end

FF.KnownTaxi = function(node)
  local known = db and db.knownTaxi
  if not known or not next(known) then return true end
  if known[node] then return true end
  for name in pairs(known) do
    if name:sub(1, #node + 1) == node .. ","
        or name:sub(1, #node + 3) == node .. " - " then
      return true
    end
  end
  return false
end

local function TravelPlan(farm, allowInstant)
  if not ForeverFarmTravel or not farm then return nil end
  local farmZone = FF.CanonZone(farm.zone)
  local destNode = ForeverFarmTravel.destByZone[farm.zone]
                   or ForeverFarmTravel.destByZone[farmZone]
  if not destNode then return nil end
  local curZoneRaw = (GetRealZoneText and Safe(GetRealZoneText))
                  or (GetZoneText and Safe(GetZoneText))
  local curZone = FF.CanonZone(curZoneRaw)
  if not curZone or curZone == farmZone then return nil end
  local destInfo = ForeverFarmTravel.nodes[destNode]
  if destInfo and FF.CanonZone(destInfo.zone) == curZone then
    -- Already at the arrival flight point's zone, farm is in the
    -- next zone over (Un'Goro via Gadgetzan, DM via Feathermoon):
    -- one final ride leg into the farm zone.
    return { legs = { { mode = "ride", from = destNode,
                        to = farm.zone, mins = 4, final = true } },
             totalMin = 4, destNode = destNode, curZone = curZoneRaw }
  end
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
    if FF.CanonZone(info.zone) == curZone or info.mapZone == curZoneRaw then
      local mins = 3
      -- Node coords are on info.mapZone's map for capitals; only
      -- use player coords when they share that map, else flat 2.
      local sameMap = (info.mapZone or info.zone) == curZoneRaw
                      or (not info.mapZone and info.zone == curZone)
      if px and sameMap then
        local dx, dy = (info.x / 100 - px) * 3000, (info.y / 100 - py) * 2000
        mins = math.max(0.5, math.sqrt(dx * dx + dy * dy) / 12 / 60)
      elseif info.mapZone then
        mins = 2
      end
      seed(name, mins, { mode = "ride", to = name, mins = mins })
      seeded = true
    end
  end
  if not seeded then
    local near = ForeverFarmTravel.destByZone[curZoneRaw]
                 or ForeverFarmTravel.destByZone[curZone]
    if near then seed(near, 5, { mode = "ride", to = near, mins = 5 }) end
  end
  local bind, bindNode, hearthReady, cdLeft = HearthInfo()
  if allowInstant and bindNode and hearthReady then
    local bi = ForeverFarmTravel.nodes[bindNode]
    if not bi or FF.CanonZone(bi.zone) ~= curZone then
      seed(bindNode, 0.2, { mode = "hearth", to = bindNode, mins = 0.2,
                            bind = bind })
    end
  end
  if allowInstant and CharClass() == "MAGE" then
    for _, city in ipairs({ "Stormwind", "Ironforge", "Darnassus", "Theramore" }) do
      local ci = ForeverFarmTravel.nodes[city]
      if not ci or FF.CanonZone(ci.zone) ~= curZone then
        seed(city, 0.5, { mode = "portal", to = city, mins = 0.5 })
      end
    end
  end
  -- Dijkstra (small graph). Fastest AVAILABLE route: hearth
  -- only when off cooldown (seeded above), gryphon legs only
  -- into flight points recorded as known (when taxi data has
  -- been seen), boats/tram always available.
  local seedDist = {}
  for node, d in pairs(dist) do seedDist[node] = d end
  local function runDijkstra(ignoreKnown)
    local d2, p2, done = {}, {}, {}
    for node, d in pairs(seedDist) do d2[node] = d end
    while true do
      local u, best = nil, nil
      for node, d in pairs(d2) do
        if not done[node] and (not best or d < best) then u, best = node, d end
      end
      if not u then break end
      done[u] = true
      if u == destNode then break end
      for _, e in ipairs(adj[u] or {}) do
        local blocked = e.mode == "gryphon" and not ignoreKnown
          and not FF.KnownTaxi(e.to)
        if not blocked then
          local nd = best + e.mins
          if not d2[e.to] or nd < d2[e.to] then
            d2[e.to] = nd
            p2[e.to] = { from = u, mode = e.mode, mins = e.mins }
          end
        end
      end
    end
    return d2, p2
  end
  local fpUnknown = false
  dist, prev = runDijkstra(false)
  if not dist[destNode] then
    -- No route using known flight points (arrival FP likely
    -- undiscovered): fall back to the unrestricted estimate,
    -- flagged, rather than pretending travel is free.
    if db and db.knownTaxi and next(db.knownTaxi) then
      dist, prev = runDijkstra(true)
      fpUnknown = dist[destNode] ~= nil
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
  local totalMin = dist[destNode]
  if destInfo and FF.CanonZone(destInfo.zone) ~= farmZone then
    legs[#legs + 1] = { mode = "ride", from = destNode,
                        to = farm.zone, mins = 4, final = true }
    totalMin = totalMin + 4
  end
  return { legs = legs, totalMin = totalMin, destNode = destNode,
           bind = bind, hearthReady = hearthReady, cdLeft = cdLeft,
           curZone = curZoneRaw, fpUnknown = fpUnknown,
           destKnown = FF.KnownTaxi(destNode) }
end

local function TravelPlanText(farm)
  local best = TravelPlan(farm, true)
  if not best then return nil end
  local function describe(plan)
    local parts = {}
    local i = 1
    while i <= #plan.legs do
      local leg = plan.legs[i]
      if leg.mode == "gryphon" then
        -- One taxi ride covers consecutive gryphon hops.
        local from, to = leg.from, leg.to
        while plan.legs[i + 1] and plan.legs[i + 1].mode == "gryphon" do
          i = i + 1; to = plan.legs[i].to
        end
        parts[#parts + 1] = "Fly: " .. tostring(from) .. " -> " .. to
      elseif leg.mode == "hearth" then
        parts[#parts + 1] = "Hearth to " .. leg.to .. " (ready)"
      elseif leg.mode == "portal" then
        parts[#parts + 1] = "Portal to " .. leg.to
      elseif leg.mode == "boat" then
        parts[#parts + 1] = "Boat: " .. tostring(leg.from) .. " -> " .. leg.to
      elseif leg.mode == "Deeprun Tram" then
        parts[#parts + 1] = "Deeprun Tram: " .. tostring(leg.from)
                            .. " -> " .. leg.to
      elseif leg.final then
        parts[#parts + 1] = "ride into " .. leg.to
      else
        parts[#parts + 1] = "Ride to " .. leg.to
      end
      i = i + 1
    end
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
     and not FF.KnownTaxi(best.destNode) then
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
    if farm.custom then
      Print("  Custom route (" ..
        (FF.CUSTOM_KINDS[farm.customKind] or farm.customKind or "?") ..
        (farm.author and farm.author ~= ""
          and (", by " .. farm.author) or "") .. ")"
        .. (farm.laps and farm.laps > 1
          and (" - optimized from " .. farm.laps .. " recorded laps") or "")
        .. ". Export shares it; friends import with /ffarm import.")
      for _, m in ipairs(farm.markers or {}) do
        if FF.MarkerInstruction then
          Print(string.format("  Marker %.1f, %.1f: %s",
            m.x or 0, m.y or 0, FF.MarkerInstruction(m)))
        end
      end
    end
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
-- viewed map right after our synchronous SetMapID - that left tester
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
    -- Chat-spam fix (tester): zone warnings are silent by default.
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

-- v0.3.2 pin sizes (tester: 16px skulls too big/bothersome; Questie-like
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
-- Replaces the bright yellow WHITE8X8 squares tester disliked, and
-- avoids circle masks (TempPortraitAlphaMask may not exist on
-- Forever; a missing mask texture can render dots invisible).
local DOT_TEX = "Interface\\AddOns\\ForeverFarm\\Media\\dot"
local PIN_R, PIN_G, PIN_B, PIN_A = 0.92, 0.72, 0.28, 0.92  -- softer gold

-- v1.2.19 route colors: default is the white route line a tester
-- linked from Zygor, with a dark outline so it stays readable on
-- parchment and minimap alike. The bright orange ant-trail remains
-- available as the Zygor preset. Presets in Settings > Route
-- color; applies to world-map line,
-- waypoint dots, direction arrows, minimap line and next-point
-- marker (built-in, sub-area and custom routes all share DrawRoute
-- / UpdateMinimapRoute). Mob pins stay gold, travel pin sky blue,
-- step markers keep their type colors.
FF.ROUTE_COLORS = {
  white   = { core = { 1, 1, 1 },          outline = { 0.08, 0.08, 0.08 } },
  zygor   = { core = { 1, 0.36, 0.02 },    outline = { 0.16, 0.03, 0 } },
  green   = { core = { 0.35, 1, 0.10 },    outline = { 0.02, 0.18, 0 } },
  gold    = { core = { 1, 0.82, 0 },       outline = { 0.20, 0.12, 0 } },
  cyan    = { core = { 0, 0.90, 1 },       outline = { 0, 0.12, 0.20 } },
  magenta = { core = { 1, 0.25, 0.95 },    outline = { 0.20, 0, 0.18 } },
}
-- v1.2.20 route line appearance: preset or custom color-wheel RGB,
-- thickness 1-8px, opacity 10-100% (solid to see-through). Every
-- route surface (world-map line/dots/arrows, minimap line/next
-- marker, refine preview, waypoint-edit overlay) reads this one
-- style, so Settings changes apply live everywhere.
FF.ClampRouteValue = function(v, lo, hi, fallback)
  v = tonumber(v)
  if not v or v ~= v then return fallback end
  if v < lo then return lo elseif v > hi then return hi end
  return v
end
FF.RouteStyle = function()
  local st = (db and db.settings) or {}
  local key = st.routeColor or "white"
  local core, outline
  local custom = st.routeCustomColor
  if key == "custom" and type(custom) == "table" then
    local r = FF.ClampRouteValue(custom.r or custom[1], 0, 1, nil)
    local g = FF.ClampRouteValue(custom.g or custom[2], 0, 1, nil)
    local b = FF.ClampRouteValue(custom.b or custom[3], 0, 1, nil)
    if r and g and b then
      core = { r, g, b }
      -- Outline flips with luminance so dark custom colors still
      -- read on parchment and bright ones keep a dark edge.
      local lum = 0.299 * r + 0.587 * g + 0.114 * b
      if lum > 0.35 then
        outline = { r * 0.16, g * 0.16, b * 0.16 }
      else
        outline = { 0.92, 0.90, 0.84 }
      end
    end
  end
  if not core then
    local c = FF.ROUTE_COLORS[key] or FF.ROUTE_COLORS.white
    core, outline = c.core, c.outline
  end
  local thickness = FF.ClampRouteValue(st.routeThickness, 1, 8, 3.2)
  local opacity = FF.ClampRouteValue(st.routeOpacity, 0.1, 1, 0.95)
  return core, outline, thickness, opacity
end
FF.RouteColorRGB = function()
  local core, outline = FF.RouteStyle()
  return core, outline
end
-- Live-apply a style change: redraw armed route/preview/edit
-- overlay on the map and the minimap line. Settings preview
-- registers FF._routePreviewUpdate while the tab is built.
FF.ApplyRouteStyle = function()
  if RefreshPins then Safe(RefreshPins, false) end
  if FF.UpdateMinimapRoute then Safe(FF.UpdateMinimapRoute) end
  if FF._routePreviewUpdate then Safe(FF._routePreviewUpdate) end
end
-- Blizzard color wheel for a custom route color. Modern
-- SetupColorPickerAndShow when present, classic
-- SetColorRGB/func/cancelFunc otherwise. Live-updates while
-- dragging; Cancel restores the previous preset/custom color.
FF.OpenRouteColorPicker = function()
  if not db or not db.settings then return end
  if not ColorPickerFrame then
    Print("Color picker not available on this client - "
          .. "route color presets still work in Settings.")
    return
  end
  local prevKey = db.settings.routeColor or "white"
  local prevCustom = db.settings.routeCustomColor
  if type(prevCustom) == "table" then
    prevCustom = { r = prevCustom.r or prevCustom[1],
                   g = prevCustom.g or prevCustom[2],
                   b = prevCustom.b or prevCustom[3] }
  else
    prevCustom = nil
  end
  local core = FF.RouteStyle()
  local function apply(r, g, b)
    r = FF.ClampRouteValue(r, 0, 1, nil)
    g = FF.ClampRouteValue(g, 0, 1, nil)
    b = FF.ClampRouteValue(b, 0, 1, nil)
    if not (r and g and b) then return end
    db.settings.routeCustomColor = { r = r, g = g, b = b }
    db.settings.routeColor = "custom"
    db.settings.routeColorChosen = true
    FF.ApplyRouteStyle()
  end
  local function cancel()
    db.settings.routeColor = prevKey
    db.settings.routeCustomColor = prevCustom
    FF.ApplyRouteStyle()
  end
  local function currentRGB()
    if ColorPickerFrame.GetColorRGB then
      return Safe(ColorPickerFrame.GetColorRGB, ColorPickerFrame)
    end
    return nil
  end
  if ColorPickerFrame.SetupColorPickerAndShow then
    local info = {
      r = core[1], g = core[2], b = core[3],
      opacity = 1, hasOpacity = false,
      swatchFunc = function() apply(currentRGB()) end,
      cancelFunc = cancel,
    }
    local ok = pcall(ColorPickerFrame.SetupColorPickerAndShow,
                     ColorPickerFrame, info)
    if ok then return end
    -- Setup errored: fall through to the classic API.
  end
  ColorPickerFrame.hasOpacity = false
  ColorPickerFrame.previousValues =
    { core[1], core[2], core[3] }
  ColorPickerFrame.func = function() apply(currentRGB()) end
  ColorPickerFrame.cancelFunc = cancel
  if ColorPickerFrame.SetColorRGB then
    Safe(ColorPickerFrame.SetColorRGB, ColorPickerFrame,
         core[1], core[2], core[3])
  end
  if ShowUIPanel then Safe(ShowUIPanel, ColorPickerFrame) end
  if ColorPickerFrame.Show then
    Safe(ColorPickerFrame.Show, ColorPickerFrame)
  end
end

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
  if FF.HideTravelPin then FF.HideTravelPin() end
end

local clearMapBtn = nil  -- small "Clear map" button on the world map
local UpdateClearMapButton  -- forward

local function ClearPins()
  if FF.CancelCorpseRun then FF.CancelCorpseRun() end
  if FF.HideRefinePreview then FF.HideRefinePreview() end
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

-- v0.3.4 (tester): one obvious way to wipe everything ForeverFarm drew.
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
-- Individual node dots are a settings toggle, DEFAULT OFF (tester:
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
  local barOutline = f:CreateTexture(nil, "BACKGROUND")
  barOutline:SetAllPoints()
  barOutline:SetTexture("Interface\\Buttons\\WHITE8X8")
  barOutline:Hide()
  f.barOutline = barOutline
  local bar = f:CreateTexture(nil, "ARTWORK")
  bar:SetAllPoints()
  bar:SetTexture("Interface\\Buttons\\WHITE8X8")
  bar:Hide()
  f.bar = bar
  local arrow = f:CreateTexture(nil, "OVERLAY")
  arrow:SetAllPoints()
  arrow:SetTexture("Interface\\AddOns\\ForeverFarm\\Media\\arrow")
  local rc0, _, _, rop0 = FF.RouteStyle()
  arrow:SetVertexColor(rc0[1], rc0[2], rc0[3], rop0)
  arrow:Hide()
  f.arrow = arrow
  local label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  label:SetPoint("CENTER")
  f.label = label
  -- line segment (modern Line widget when available)
  if f.CreateLine then
    local lo = f:CreateLine(nil, "BACKGROUND")
    if lo then lo:SetThickness(5); f.lineOutline = lo end
    local ln = f:CreateLine(nil, "ARTWORK")
    if ln then
      ln:SetThickness(3)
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
    if f.lineOutline then f.lineOutline:Hide() end
  end
end

-- Draw route for farm on canvas. Returns waypoint count drawn.
local function DrawRoute(farm, canvas, w, h, level, scale)
  local rc, ro, routeThick, routeOpacity = FF.RouteStyle()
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
    if f.barOutline then f.barOutline:Hide() end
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
    if f.lineOutline then f.lineOutline:Hide() end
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
  -- per segment. tester's route rendered nothing on the correct map;
  -- if either path is broken/subpixel on Forever, the other shows.
  -- (Old fallback also called Frame:SetRotation, which does not
  -- exist - rotation is a Texture method.)
  local atan2 = math.atan2 or math.atan
  -- v0.5.4: draw the terrain-followable path polyline (node-density
  -- corridors), not straight waypoint-to-waypoint lines.
  local segs = (farm.path and #farm.path > 1) and farm.path or wps
  for i, wp in ipairs(segs) do
    local nxt = segs[(i % #segs) + 1]
    if farm.open and i == #segs then nxt = nil end
    if #segs > 1 and nxt then
      -- User thickness (1-8px), counter-scaled like before so it
      -- stays constant on screen across map zooms/addons.
      local thick = routeThick * scale
      if thick < 1 then thick = 1 elseif thick > 14 then thick = 14 end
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
      if f.barOutline then f.barOutline:Hide() end
      if f.arrow then f.arrow:Hide() end
      f.label:SetText("")
      if f.line and f.line.SetStartPoint and f.line.SetEndPoint then
        -- Line points are relative to the line's parent frame (f = canvas-sized)
        -- Dark outline underlay first, colored core on top.
        if f.lineOutline and f.lineOutline.SetStartPoint then
          Safe(f.lineOutline.SetStartPoint, f.lineOutline, "TOPLEFT", (wp[1] / 100) * w, -(wp[2] / 100) * h)
          Safe(f.lineOutline.SetEndPoint, f.lineOutline, "TOPLEFT", (nxt[1] / 100) * w, -(nxt[2] / 100) * h)
          if f.lineOutline.SetThickness then
            Safe(f.lineOutline.SetThickness, f.lineOutline, thick + 2.5 * scale)
          end
          if f.lineOutline.SetColorTexture then
            Safe(f.lineOutline.SetColorTexture, f.lineOutline, ro[1], ro[2], ro[3], routeOpacity * 0.95)
          end
          f.lineOutline:Show()
        end
        Safe(f.line.SetStartPoint, f.line, "TOPLEFT", (wp[1] / 100) * w, -(wp[2] / 100) * h)
        Safe(f.line.SetEndPoint, f.line, "TOPLEFT", (nxt[1] / 100) * w, -(nxt[2] / 100) * h)
        if f.line.SetThickness then Safe(f.line.SetThickness, f.line, thick) end
        if f.line.SetColorTexture then
          Safe(f.line.SetColorTexture, f.line, rc[1], rc[2], rc[3], routeOpacity)
        end
        f.line:Show()
      end
      f:Show()
      -- v1.2.11: rotated-bar double-draw REMOVED. Its rotation
      -- mirrored segments vertically, drawing X crosses over the
      -- correct Line widget on every route (tester screenshot).
      -- Line widget alone renders on Forever (arrows/minimap prove it).
    end
  end
  -- direction arrows along the path (every ~1/14 of loop length)
  if #segs > 2 and atan2 then
    local total, acc, nextAt = 0, 0, 0
    for i, wp in ipairs(segs) do
      local nxt = segs[(i % #segs) + 1]
      if not (farm.open and i == #segs) then
        total = total + math.sqrt((nxt[1]-wp[1])^2 + (nxt[2]-wp[2])^2)
      end
    end
    nextAt = total / 28
    for i, wp in ipairs(segs) do
      local nxt = segs[(i % #segs) + 1]
      if farm.open and i == #segs then nxt = wp end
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
        if f.barOutline then f.barOutline:Hide() end
        if f.line then f.line:Hide() end
        if f.lineOutline then f.lineOutline:Hide() end
        f.label:SetText("")
        if f.arrow then
          f.arrow:ClearAllPoints(); f.arrow:SetAllPoints()
          f.arrow:SetVertexColor(rc[1], rc[2], rc[3], routeOpacity)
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
    place(wp[1], wp[2], wpSize, "|cff1a1206" .. i .. "|r", rc[1], rc[2], rc[3], math.min(1, routeOpacity + 0.02), 2)
  end
  -- v1.2.8 custom-route step markers (NPC/slow fall/flight/portal/
  -- note): bigger, type-colored, lettered, above waypoints.
  for _, m in ipairs(farm.markers or {}) do
    local mt = FF.MARKER_TYPES and FF.MARKER_TYPES[m.type]
    if mt and m.x and m.y then
      place(m.x, m.y, math.max(wpSize + 5, 17),
        "|cff1a1206" .. mt.letter .. "|r",
        mt.r, mt.g, mt.b, 0.97, 3)
    end
  end
  for i = idx + 1, #routeFrames do
    routeFrames[i]:Hide()
    if routeFrames[i].line then routeFrames[i].line:Hide() end
    if routeFrames[i].lineOutline then routeFrames[i].lineOutline:Hide() end
  end
  return #wps
end

-- (Re)position pins for pinsFarm against the CURRENT map state.
-- Safe to call repeatedly; called on map open, zone change, resize.
RefreshPins = function(announce)
  if not pinsFarm then
    -- Travel leg (flight master/dock) pin can still show.
    local canvas0 = GetMapCanvas()
    if canvas0 and FF.DrawTravelPin then
      local mid0, mname0 = CurrentMapInfo()
      FF.DrawTravelPin(canvas0, canvas0:GetWidth() or 0,
                       canvas0:GetHeight() or 0, mid0, mname0)
    end
    return
  end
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
    -- Silent while traveling/browsing other maps (tester flagged
    -- repeats per zone change). One hint first time EVER only;
    -- lastDraw above carries the detail for /ffarm pins debug.
    local navPending = navState and navState.farm == farm
                       and not navState.done
    if FF.DrawTravelPin then
      FF.DrawTravelPin(canvas, w, h, mapID, mapName)
    end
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
    local n
    if FF.editState and FF.editState.farm == farm then
      HideAllPins()
      n = #FF.editState.points
      if FF.DrawEditOverlay then FF.DrawEditOverlay(canvas, w, h) end
    else
      n = DrawRoute(farm, canvas, w, h, level, scale)
      if FF.DrawRefinePreview then FF.DrawRefinePreview(canvas, w, h) end
    end
    local shownN = 0
    for _, f in ipairs(routeFrames) do if f:IsShown() then shownN = shownN + 1 end end
    lastDraw = { farm = farm.name, kind = "route", n = n,
                 framesShown = shownN,
                 reason = shownN > 0 and "drawn" or "DrawRoute ran but 0 frames shown" }
    if FF.DrawTravelPin then
      FF.DrawTravelPin(canvas, w, h, mapID, mapName)
    end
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
    for i, c in ipairs(farm.coords or {}) do
      local p = MakePin(i)
      Safe(hbd.AddWorldMapIconMap, hbd, ADDON, p, mapID, c[1] / 100, c[2] / 100, showFlag)
    end
    lastDraw = { farm = farm.name, kind = "pins", n = #(farm.coords or {}),
                 framesShown = #(farm.coords or {}), reason = "drawn via HereBeDragons" }
    local nav = navState and navState.farm == farm and navState or nil
    if announce or (nav and nav.failed and not nav.drawAnnounced) then
      Print("Pins drawn: " .. #(farm.coords or {}) .. " spawn pins for " ..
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
  for i, c in ipairs(farm.coords or {}) do
    local p = MakePin(i)
    p:SetParent(canvas)
    p:SetFrameStrata("HIGH")
    p:SetFrameLevel(level)
    p:SetScale(scale)
    p:ClearAllPoints()
    p:SetPoint("CENTER", canvas, "TOPLEFT", (c[1] / 100) * w, -(c[2] / 100) * h)
    p:Show()
  end
  for i = #(farm.coords or {}) + 1, #pinFrames do pinFrames[i]:Hide() end
  local shownN = 0
  for _, pf in ipairs(pinFrames) do if pf:IsShown() then shownN = shownN + 1 end end
  lastDraw = { farm = farm.name, kind = "pins", n = #(farm.coords or {}),
               framesShown = shownN,
               reason = shownN > 0 and "drawn" or "0 pin frames shown" }
  local nav = navState and navState.farm == farm and navState or nil
  if announce or (nav and nav.failed and not nav.drawAnnounced) then
    if shownN > 0 then
      Print("Pins drawn: " .. #(farm.coords or {}) .. " spawn pins for " ..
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
-- map directly to the farm's zone so tester can see where to fly,
-- wherever he currently is.
local function ShowPins(farm, force)
  if not farm then return end
  selectedFarm = farm
  if not farm.coords or #farm.coords == 0 then
    ClearPins()  -- don't leave a previous farm's pins armed
    pinsFarm = farm
    pinsEnabledFor = farm.name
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
    -- v1.2.0-dev: follow the route PATH segment by segment and join
    -- at the nearest point (snapped in UpdateNavArrow once the
    -- player position in-zone is known), never a fixed start point.
    return { farm = farm, zone = farm.zone, mapID = mapID,
             waypoints = farm.waypoints, index = 1,
             path = (farm.path and #farm.path > 1) and farm.path
                    or farm.waypoints,
             pathIndex = 1, joined = false, open = farm.open,
             markers = farm.markers,
             action = farm.name,
             sub = farm.zone .. " route",
             name = farm.name }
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
  if dest.path then
    local wp = dest.path[dest.pathIndex or 1]
    x, y = wp[1] / 100, wp[2] / 100
  end
  tomtomUid = Safe(tt.AddWaypoint, tt, dest.mapID, x, y,
                   { title = "ForeverFarm: " .. dest.name })
  return tomtomUid ~= nil
end

-- v1.2.2 travel-leg navigation: starting a farm/route/quest in
-- another zone arms the travel plan leg by leg - ride to the
-- flight master/dock, Fly: A -> B (one taxi ride, hops compressed),
-- boat/tram/hearth/portal, final ride into the farm zone, then the
-- route joins at its nearest point. Legs advance on arrival at the
-- flight master, on landing (taxi end in the arrival zone), or on
-- entering the arrival/farm zone; flyover zones never replan.
FF.NavLegs = function(plan)
  local legs, i = {}, 1
  while plan and plan.legs and i <= #plan.legs do
    local leg = plan.legs[i]
    if leg.mode == "gryphon" then
      local from, to, mins = leg.from, leg.to, leg.mins or 0
      while plan.legs[i + 1] and plan.legs[i + 1].mode == "gryphon" do
        i = i + 1; to = plan.legs[i].to; mins = mins + (plan.legs[i].mins or 0)
      end
      legs[#legs + 1] = { mode = "gryphon", from = from, to = to, mins = mins }
    else
      legs[#legs + 1] = leg
    end
    i = i + 1
  end
  return legs
end

FF.ShowNavArrow = function()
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

-- Arm one travel leg as the nav destination. Departure-targeted
-- for fly/boat/tram (arrow points at the flight master/dock you
-- must talk to/board at, text says where it takes you).
FF.ArmTravelLeg = function(travel, announce)
  local farm = travel.farm
  local leg = travel.legs[travel.index]
  if not leg then
    -- Travel done: farm/route target, joins route at nearest point.
    navDest = travel.farmDest
    if FF.CheckSessionArrival then FF.CheckSessionArrival() end
    if announce then
      Print("Arrived in " .. farm.zone .. " - " .. farm.name .. ".")
    end
    FF.ShowNavArrow()
    return
  end
  local nextLeg = travel.legs[travel.index + 1]
  local function thenText()
    if nextLeg then
      if nextLeg.mode == "gryphon" then
        return "Then fly: " .. tostring(nextLeg.from) .. " -> " .. nextLeg.to
      elseif nextLeg.mode == "boat" then
        return "Then boat to " .. nextLeg.to
      elseif nextLeg.mode == "Deeprun Tram" then
        return "Then Deeprun Tram to " .. nextLeg.to
      elseif nextLeg.final then
        return "Then ride into " .. nextLeg.to
      end
      return "Then go to " .. nextLeg.to
    end
    return "Then " .. farm.name .. " \194\183 " .. farm.zone
  end
  local dest = { farm = farm, farmDest = travel.farmDest,
                 travel = travel, isLeg = true, leg = leg,
                 plan = travel.plan,
                 _armedZone = FF.CanonZone((GetRealZoneText
                   and Safe(GetRealZoneText))
                   or (GetZoneText and Safe(GetZoneText))) }
  local function nodeTarget(nodeName)
    local node = ForeverFarmTravel.nodes[nodeName]
    if not node then return false end
    dest.zone = node.mapZone or node.zone
    dest.mapID = ResolveMapID(dest.zone, nil)
    dest.x, dest.y = node.x / 100, node.y / 100
    dest.nodeName = nodeName
    return true
  end
  if leg.mode == "gryphon" then
    if not nodeTarget(leg.from) then nodeTarget(leg.to) end
    dest.action = "Fly: " .. tostring(leg.from) .. " -> " .. leg.to
    dest.sub = "Talk to the flight master at " .. tostring(leg.from)
               .. " \194\183 " .. thenText()
  elseif leg.mode == "boat" then
    if not nodeTarget(leg.from) then nodeTarget(leg.to) end
    dest.action = "Boat: " .. tostring(leg.from) .. " -> " .. leg.to
    dest.sub = "Board at the " .. tostring(leg.from) .. " dock"
               .. " \194\183 " .. thenText()
  elseif leg.mode == "Deeprun Tram" then
    if not nodeTarget(leg.from) then nodeTarget(leg.to) end
    local tn = ForeverFarmTravel.nodes[leg.from]
    if tn and tn.tramX then dest.x, dest.y = tn.tramX / 100, tn.tramY / 100 end
    dest.action = "Deeprun Tram: " .. tostring(leg.from) .. " -> " .. leg.to
    dest.sub = "Board in " .. tostring(leg.from)
               .. " \194\183 " .. thenText()
  elseif leg.mode == "hearth" then
    dest.action = "Hearthstone to " .. leg.to
    dest.sub = thenText()
    dest.zone = travel.plan and travel.plan.curZone or farm.zone
    dest.mapID, dest.x, dest.y = nil, nil, nil
  elseif leg.mode == "portal" then
    dest.action = "Portal to " .. leg.to
    dest.sub = thenText()
    dest.zone = travel.plan and travel.plan.curZone or farm.zone
    dest.mapID, dest.x, dest.y = nil, nil, nil
  elseif leg.final then
    local fd = travel.farmDest
    dest.zone = farm.zone
    dest.mapID = fd and fd.mapID or ResolveMapID(farm.zone, farm)
    if fd and fd.path and fd.path[1] then
      dest.x, dest.y = fd.path[1][1] / 100, fd.path[1][2] / 100
    elseif fd then
      dest.x, dest.y = fd.x, fd.y
    end
    dest.action = "Ride to " .. farm.zone
    dest.sub = farm.name
    dest.noYardage = true  -- cross-zone: no "walk N yd" readout
  else  -- ride to a flight point / dock / city node
    nodeTarget(leg.to)
    if nextLeg and nextLeg.mode == "Deeprun Tram" then
      local tn = ForeverFarmTravel.nodes[leg.to]
      if tn and tn.tramX then dest.x, dest.y = tn.tramX / 100, tn.tramY / 100 end
    end
    if nextLeg and nextLeg.mode == "gryphon" then
      dest.action = "Go to " .. leg.to .. " flight master"
    elseif nextLeg and nextLeg.mode == "boat" then
      dest.action = "Go to " .. leg.to .. " dock"
    elseif nextLeg and nextLeg.mode == "Deeprun Tram" then
      dest.action = "Go to " .. leg.to .. " tram"
    else
      dest.action = "Go to " .. leg.to
    end
    dest.sub = thenText()
  end
  dest.name = dest.action .. " -> " .. farm.name
  navDest = dest
  if announce then Print("Travel: " .. dest.action .. " (" .. dest.sub .. ")") end
  FF.ShowNavArrow()
end

SetNavTarget = function(farm, noTravel)
  if not farm then return end
  if FF.corpseRun and not FF._resumingCorpse
     and FF.CancelCorpseRun then FF.CancelCorpseRun() end
  navDest = NavTargetFor(farm)
  if not noTravel then
    local plan = TravelPlan(farm, true)
    if plan and plan.legs and plan.legs[1] then
      FF.ArmTravelLeg({ farm = farm, farmDest = navDest, plan = plan,
                        legs = FF.NavLegs(plan), index = 1 }, false)
      return
    end
    -- Cross-zone but no plan (unknown start/dest zone): never tell
    -- the player to walk thousands of yards - name the trip and
    -- the arrival flight point instead.
    local curCanon = FF.CanonZone((GetRealZoneText
      and Safe(GetRealZoneText)) or (GetZoneText and Safe(GetZoneText)))
    if curCanon and curCanon ~= FF.CanonZone(farm.zone) then
      local destNode = ForeverFarmTravel
        and (ForeverFarmTravel.destByZone[farm.zone]
             or ForeverFarmTravel.destByZone[FF.CanonZone(farm.zone)])
      navDest.noYardage = true
      navDest.action = "Travel to " .. farm.zone
      navDest.sub = destNode and ("Fly to " .. destNode
                      .. " \194\183 " .. farm.name)
                    or farm.name
    end
  end
  FF.ShowNavArrow()
end

ClearNavTarget = function()
  navDest = nil
  if FF.HideMinimapRoute then FF.HideMinimapRoute() end
  if FF.HideTravelPin then FF.HideTravelPin() end
  if tomtomUid and _G.TomTom and _G.TomTom.RemoveWaypoint then
    Safe(_G.TomTom.RemoveWaypoint, _G.TomTom, tomtomUid)
  end
  tomtomUid = nil
  if navArrow then navArrow:Hide() end
end

-- Flight-master/dock pin for the active travel leg, drawn when the
-- viewed map is the leg target's map (departure FP for fly/boat/
-- tram, arrival FP on the destination-zone map, etc.).
FF.HideTravelPin = function()
  if FF.travelPin then FF.travelPin:Hide() end
end
FF.DrawTravelPin = function(canvas, w, h, mapID, mapName)
  local dest = navDest
  if not dest or not (dest.isLeg or dest.isCorpse) or not dest.x or not canvas
     or not w or w <= 0 then
    FF.HideTravelPin(); return
  end
  local match = (mapID and dest.mapID and mapID == dest.mapID)
    or (mapName and dest.zone
        and NormZone(mapName) == NormZone(dest.zone))
  if not match then FF.HideTravelPin(); return end
  local pin = FF.travelPin
  if not pin then
    pin = CreateFrame("Frame", nil, UIParent)
    pin:SetSize(18, 18)
    local dot = pin:CreateTexture(nil, "OVERLAY")
    dot:SetAllPoints()
    dot:SetTexture(DOT_TEX)
    dot:SetVertexColor(0.3, 0.85, 1, 0.95)  -- sky blue: travel
    pin.dot = dot
    local label = pin:CreateFontString(nil, "OVERLAY")
    local font = GameFontNormal and GameFontNormal:GetFont()
                 or "Fonts\\FRIZQT__.TTF"
    label:SetFont(font, 11, "OUTLINE")
    label:SetPoint("LEFT", pin, "RIGHT", 2, 0)
    label:SetTextColor(0.65, 0.9, 1, 1)
    pin.label = label
    FF.travelPin = pin
  end
  pin:SetParent(canvas)
  pin:SetFrameStrata("HIGH")
  if canvas.GetFrameLevel then
    pin:SetFrameLevel((canvas:GetFrameLevel() or 1) + 120)
  end
  pin:ClearAllPoints()
  pin:SetPoint("CENTER", canvas, "TOPLEFT",
               dest.x * w, -(dest.y * h))
  if dest.isCorpse then
    pin.dot:SetVertexColor(1, 0.25, 0.2, 0.97)  -- red: your body
    pin.label:SetTextColor(1, 0.55, 0.5, 1)
    pin.label:SetText("Your body")
  else
    pin.dot:SetVertexColor(0.3, 0.85, 1, 0.95)
    pin.label:SetTextColor(0.65, 0.9, 1, 1)
    pin.label:SetText(dest.nodeName or dest.action or "")
  end
  pin:Show()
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

-- v1.2.0-dev route navigation: advance at minimap tracking range
-- (~90 yd, Find Minerals/Herbs visibility), not on exact waypoint
-- contact; arrow follows the path polyline segment by segment.
local UpdateNavArrow  -- forward (AdvanceRoutePoint uses it)
FF.TRACK_YD = 90
FF.NearestPathIndex = function(dest, px, py, mw, mh)
  local best, bestD = 1, nil
  for i, pt in ipairs(dest.path or {}) do
    local dx, dy = (pt[1] / 100 - px) * mw, (pt[2] / 100 - py) * mh
    local d = dx * dx + dy * dy
    if not bestD or d < bestD then best, bestD = i, d end
  end
  return best
end
-- HUD "Next waypoint": skip ahead to the next numbered waypoint.
FF.AdvanceRoutePoint = function()
  if FF.corpseRun then
    Print("Corpse run - route paused until you resurrect.")
    return
  end
  local dest = navDest
  if not dest or not dest.path then
    Print("No route active to advance.")
    return
  end
  local mw, mh = MapSizeYards(dest.mapID)
  local cur = dest.path[dest.pathIndex or 1]
  local curWp, bestD = 1, nil
  for i, wp in ipairs(dest.waypoints or {}) do
    local dx, dy = (wp[1] - cur[1]) * mw / 100, (wp[2] - cur[2]) * mh / 100
    local d = dx * dx + dy * dy
    if not bestD or d < bestD then curWp, bestD = i, d end
  end
  local nextWp = curWp % #(dest.waypoints or { 1 }) + 1
  local wp = dest.waypoints[nextWp]
  dest.pathIndex = FF.NearestPathIndex(dest, wp[1] / 100, wp[2] / 100, mw, mh)
  dest.index = nextWp
  dest._lastRouteDist = nil
  if TomTomSend(dest) then return end
  UpdateNavArrow()
end

-- Minimap route line (item 7): segments of the active route path
-- drawn on the minimap, zoom + rotate-minimap aware, with a green
-- marker on the next path point.
FF.minimapFrames = {}
FF.HideMinimapRoute = function()
  for _, f in ipairs(FF.minimapFrames) do f:Hide() end
end
FF.UpdateMinimapRoute = function()
  local rc, ro, routeThick, routeOpacity = FF.RouteStyle()
  local dest = navDest
  if not Minimap or not dest or (not dest.path and not dest.isCorpse)
     or (db and db.settings and db.settings.minimapRoute == false) then
    FF.HideMinimapRoute(); return
  end
  local playerMapID = C_Map and C_Map.GetBestMapForUnit
    and Safe(C_Map.GetBestMapForUnit, "player") or nil
  local px, py = PlayerMapPos(playerMapID)
  if not px or playerMapID ~= dest.mapID then
    FF.HideMinimapRoute(); return
  end
  local mw, mh = MapSizeYards(dest.mapID)
  local radiusPx = (Minimap:GetWidth() or 140) / 2
  local zoom = (Minimap.GetZoom and Safe(Minimap.GetZoom, Minimap)) or 0
  local radiusYd = ({ [0] = 233, 200, 166, 133, 100, 66 })[zoom] or 166
  local pxPerYd = radiusPx / radiusYd
  local rotate = GetCVar and Safe(GetCVar, "rotateMinimap") == "1"
  local facing = GetPlayerFacing and Safe(GetPlayerFacing) or 0
  if facing and IsSecret(facing) then facing = 0 end
  local facingCW = rotate and -(facing or 0) or 0
  local function toScreen(pt)
    local dx = (pt[1] / 100 - px) * mw   -- east yards
    local dyS = (pt[2] / 100 - py) * mh  -- south yards
    local r = math.sqrt(dx * dx + dyS * dyS) * pxPerYd
    local rel = (math.atan2 or math.atan)(dx, -dyS) - facingCW
    return r * math.sin(rel), -r * math.cos(rel), r
  end
  local idx = 0
  local atan2 = math.atan2 or math.atan
  local path = dest.path or {}
  for i = 1, #path do
    local a, b = path[i], path[i % #path + 1]
    if dest.open and i == #path then b = a end
    local ax, ay, ar = toScreen(a)
    local bx, by, br = toScreen(b)
    if ar < radiusPx * 1.15 or br < radiusPx * 1.15 then
      -- clamp endpoints to the minimap circle
      local function clamp(x, y, r)
        if r <= radiusPx or r == 0 then return x, y end
        return x * radiusPx / r, y * radiusPx / r
      end
      ax, ay = clamp(ax, ay, ar)
      bx, by = clamp(bx, by, br)
      local dx, dy = bx - ax, by - ay
      local len = math.sqrt(dx * dx + dy * dy)
      if len > 1 then
        idx = idx + 1
        local f = FF.minimapFrames[idx]
        if not f then
          f = CreateFrame("Frame", nil, Minimap)
          local barOutline = f:CreateTexture(nil, "BACKGROUND")
          barOutline:SetTexture("Interface\\Buttons\\WHITE8X8")
          f.barOutline = barOutline
          local bar = f:CreateTexture(nil, "ARTWORK")
          bar:SetAllPoints()
          bar:SetTexture("Interface\\Buttons\\WHITE8X8")
          f.bar = bar
          local dot = f:CreateTexture(nil, "OVERLAY")
          dot:SetTexture(DOT_TEX)
          f.dot = dot
          FF.minimapFrames[idx] = f
        end
        f:SetParent(Minimap)
        f:SetFrameStrata("MEDIUM")
        if f.SetFrameLevel and Minimap.GetFrameLevel then
          Safe(f.SetFrameLevel, f, (Minimap:GetFrameLevel() or 0) + 2)
        end
        f:SetSize(len, routeThick)
        f:ClearAllPoints()
        f:SetPoint("CENTER", Minimap, "CENTER", (ax + bx) / 2, -(ay + by) / 2)
        if f.barOutline then
          f.barOutline:ClearAllPoints()
          f.barOutline:SetPoint("CENTER")
          f.barOutline:SetSize(len, routeThick + 2.5)
          f.barOutline:SetVertexColor(ro[1], ro[2], ro[3], routeOpacity * 0.95)
          if f.barOutline.SetRotation then
            Safe(f.barOutline.SetRotation, f.barOutline, atan2(-dy, dx))
          end
          f.barOutline:Show()
        end
        f.bar:ClearAllPoints(); f.bar:SetAllPoints()
        f.bar:SetVertexColor(rc[1], rc[2], rc[3], routeOpacity)
        if f.bar.SetRotation then
          Safe(f.bar.SetRotation, f.bar, atan2(-dy, dx))
        end
        f.bar:Show()
        f.dot:Hide()
        f:Show()
      end
    end
  end
  -- next-point marker
  local nxt = path[dest.pathIndex or 1]
  if nxt then
    local nx, ny, nr = toScreen(nxt)
    if nr <= radiusPx then
      idx = idx + 1
      local f = FF.minimapFrames[idx]
      if not f then
        f = CreateFrame("Frame", nil, Minimap)
        local bar = f:CreateTexture(nil, "ARTWORK")
        bar:SetAllPoints()
        bar:SetTexture("Interface\\Buttons\\WHITE8X8")
        f.bar = bar
        local dot = f:CreateTexture(nil, "OVERLAY")
        dot:SetTexture(DOT_TEX)
        f.dot = dot
        FF.minimapFrames[idx] = f
      end
      f:SetParent(Minimap)
      f:SetFrameStrata("MEDIUM")
      if f.SetFrameLevel and Minimap.GetFrameLevel then
        Safe(f.SetFrameLevel, f, (Minimap:GetFrameLevel() or 0) + 3)
      end
      local dotSize = 8 + routeThick
      f:SetSize(dotSize, dotSize)
      f:ClearAllPoints()
      f:SetPoint("CENTER", Minimap, "CENTER", nx, -ny)
      f.bar:Hide()
      if f.barOutline then f.barOutline:Hide() end
      f.dot:ClearAllPoints(); f.dot:SetAllPoints()
      f.dot:SetVertexColor(rc[1], rc[2], rc[3], math.min(1, routeOpacity + 0.02))
      f.dot:Show()
      f:Show()
    end
  end
  -- v1.2.18 corpse marker on the minimap (red dot, clamped to rim
  -- direction by toScreen radius check: only drawn in range).
  if dest.isCorpse and dest.x and dest.y then
    local cx, cy, cr = toScreen({ dest.x * 100, dest.y * 100 })
    if cr > radiusPx and cr > 0 then
      cx, cy = cx * radiusPx / cr, cy * radiusPx / cr
    end
    idx = idx + 1
    local f = FF.minimapFrames[idx]
    if not f then
      f = CreateFrame("Frame", nil, Minimap)
      local bar = f:CreateTexture(nil, "ARTWORK")
      bar:SetAllPoints()
      bar:SetTexture("Interface\\Buttons\\WHITE8X8")
      f.bar = bar
      local dot = f:CreateTexture(nil, "OVERLAY")
      dot:SetTexture(DOT_TEX)
      f.dot = dot
      FF.minimapFrames[idx] = f
    end
    f:SetParent(Minimap)
    f:SetFrameStrata("MEDIUM")
    if f.SetFrameLevel and Minimap.GetFrameLevel then
      Safe(f.SetFrameLevel, f, (Minimap:GetFrameLevel() or 0) + 5)
    end
    f:SetSize(14, 14)
    f:ClearAllPoints()
    f:SetPoint("CENTER", Minimap, "CENTER", cx, -cy)
    f.bar:Hide()
    if f.barOutline then f.barOutline:Hide() end
    f.dot:ClearAllPoints(); f.dot:SetAllPoints()
    f.dot:SetVertexColor(1, 0.25, 0.2, 0.97)
    f.dot:Show()
    f:Show()
  end
  -- v1.2.8 step markers on the minimap (type-colored dots)
  for _, m in ipairs(dest.markers or {}) do
    local mt = FF.MARKER_TYPES and FF.MARKER_TYPES[m.type]
    if mt and m.x and m.y then
      local mx, my, mr = toScreen({ m.x, m.y })
      if mr <= radiusPx then
        idx = idx + 1
        local f = FF.minimapFrames[idx]
        if not f then
          f = CreateFrame("Frame", nil, Minimap)
          local barOutline = f:CreateTexture(nil, "BACKGROUND")
          barOutline:SetTexture("Interface\\Buttons\\WHITE8X8")
          f.barOutline = barOutline
          local bar = f:CreateTexture(nil, "ARTWORK")
          bar:SetAllPoints()
          bar:SetTexture("Interface\\Buttons\\WHITE8X8")
          f.bar = bar
          local dot = f:CreateTexture(nil, "OVERLAY")
          dot:SetTexture(DOT_TEX)
          f.dot = dot
          FF.minimapFrames[idx] = f
        end
        f:SetParent(Minimap)
        f:SetFrameStrata("MEDIUM")
        if f.SetFrameLevel and Minimap.GetFrameLevel then
          Safe(f.SetFrameLevel, f, (Minimap:GetFrameLevel() or 0) + 4)
        end
        f:SetSize(13, 13)
        f:ClearAllPoints()
        f:SetPoint("CENTER", Minimap, "CENTER", mx, -my)
        f.bar:Hide()
        f.dot:ClearAllPoints(); f.dot:SetAllPoints()
        f.dot:SetVertexColor(mt.r, mt.g, mt.b, 0.97)
        f.dot:Show()
        f:Show()
      end
    end
  end
  for i = idx + 1, #FF.minimapFrames do FF.minimapFrames[i]:Hide() end
end

-- v1.2.2 nav arrow customization (Settings): size + color presets,
-- persisted in db.settings, applied live. Facing tint (default on):
-- aligned = chosen color, turning = yellow, away = red. Tint off:
-- always the chosen color.
FF.ARROW_SIZES = { small = 48, medium = 76, large = 104, xl = 140 }
FF.ARROW_COLORS = {
  green = { 0.25, 1, 0.3 }, gold = { 1, 0.82, 0 },
  red = { 1, 0.3, 0.2 }, blue = { 0.3, 0.6, 1 },
  purple = { 0.7, 0.4, 1 }, white = { 1, 1, 1 },
}
FF.ArrowColorRGB = function()
  local key = db and db.settings and db.settings.navArrowColor or "green"
  return FF.ARROW_COLORS[key] or FF.ARROW_COLORS.green
end
-- v1.2.16: nav text must never wrap into the next line (long farm
-- names like the Hyjal south loop wrapped over line2/line3).
-- Single-line, truncated with ellipsis to fit the 340px frame.
FF.NavFit = function(text, maxChars)
  text = tostring(text or "")
  if #text > maxChars then
    -- trim on a byte boundary that cannot split a UTF-8 sequence
    local cut = maxChars - 3
    while cut > 1 do
      local b = string.byte(text, cut + 1)
      if not b or b < 128 or b >= 192 then break end
      cut = cut - 1
    end
    text = string.sub(text, 1, cut) .. "..."
  end
  return text
end
FF.ApplyNavArrowStyle = function()
  if not navArrow or not navArrow.arrow then return end
  local key = db and db.settings and db.settings.navArrowSize or "medium"
  local px = FF.ARROW_SIZES[key] or FF.ARROW_SIZES.medium
  navArrow.arrow:SetSize(px, px)
  navArrow:SetSize(340, px + 78)
  if navArrow.line1 then navArrow.line1:SetPoint("TOP", 0, -(px + 6)) end
  if navArrow.line2 then navArrow.line2:SetPoint("TOP", 0, -(px + 28)) end
  if navArrow.line3 then navArrow.line3:SetPoint("TOP", 0, -(px + 48)) end
  local c = FF.ArrowColorRGB()
  navArrow.arrow:SetVertexColor(c[1], c[2], c[3], 1)
  if navDest then UpdateNavArrow() end
end

UpdateNavArrow = function()
  if FF.CaptureAlivePos then FF.CaptureAlivePos() end
  if FF.RefreshCorpseDest then FF.RefreshCorpseDest() end
  if not navArrow or not navDest then return end
  if db and db.settings and db.settings.navArrow == false then
    navArrow:Hide(); return
  end
  local dest = navDest
  local curZone = (GetRealZoneText and Safe(GetRealZoneText))
                  or (GetZoneText and Safe(GetZoneText))
  local playerMapID = nil
  if C_Map and C_Map.GetBestMapForUnit then
    playerMapID = Safe(C_Map.GetBestMapForUnit, "player")
  end
  local px, py = PlayerMapPos(playerMapID)
  local tx, ty = dest.x, dest.y
  if dest.path then
    -- Join at nearest path point once in-zone (item 6).
    if px and playerMapID == dest.mapID and not dest.joined then
      local mw0, mh0 = MapSizeYards(dest.mapID)
      dest.pathIndex = FF.NearestPathIndex(dest, px, py, mw0, mh0)
      dest.joined = true
      dest._lastRouteDist = nil
    end
    local pt = dest.path[dest.pathIndex or 1]
    tx, ty = pt[1] / 100, pt[2] / 100
    if playerMapID == dest.mapID or not dest.noYardage then
      dest.name = dest.farm.name
      dest.action = dest.farm.name
      dest.sub = dest.zone .. " route" ..
        (dest.farm.coverage
          and string.format(" \194\183 %.0f%% coverage", dest.farm.coverage)
          or "")
      -- v1.2.8: nearby step marker instruction takes the sub-line
      -- (and the headline when you are right at it).
      dest._markerAction = nil
      if px and playerMapID == dest.mapID and dest.markers
         and FF.MarkerNavText then
        local txt, nearAction = FF.MarkerNavText(dest, px, py)
        if txt then dest.sub = txt end
        dest._markerAction = nearAction
      end
    end
  end
  local facing = GetPlayerFacing and Safe(GetPlayerFacing) or nil
  if facing and IsSecret(facing) then facing = nil end
  local dist, bearingCW, crossZone = nil, nil, false
  if px and playerMapID == dest.mapID then
    local mw, mh = MapSizeYards(dest.mapID)
    local dx, dy = (tx - px) * mw, (ty - py) * mh  -- dy: south positive
    dist = math.sqrt(dx * dx + dy * dy)
    bearingCW = (math.atan2 or math.atan)(dx, -dy)  -- clockwise from north
    -- Route advance at minimap tracking range, or when the player
    -- has passed the point (distance growing again) - never require
    -- touching the exact waypoint (item 9).
    if dest.path then
      local passed = dest._lastRouteDist and dist < 170
        and dist > dest._lastRouteDist + 20
      dest._lastRouteDist = dist
      if dest.open and (dest.pathIndex or 1) >= #dest.path
         and dist < FF.TRACK_YD then
        dest.sub = "Route end - fly back / restart route"
      elseif dist < FF.TRACK_YD or passed then
        local guard = 0
        repeat
          dest.pathIndex = (dest.pathIndex or 1) % #dest.path + 1
          guard = guard + 1
          local pt = dest.path[dest.pathIndex]
          local ddx, ddy = (pt[1] / 100 - px) * mw, (pt[2] / 100 - py) * mh
          dist = math.sqrt(ddx * ddx + ddy * ddy)
        until dist >= FF.TRACK_YD or guard >= #dest.path
        dest._lastRouteDist = nil
        if TomTomSend(dest) then return end
        return UpdateNavArrow()
      end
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
  -- Travel-leg advancement (v1.2.2): arrival at the flight
  -- master/dock, landing from a taxi, or entering the arrival /
  -- farm zone moves to the next leg; flyover zones never replan.
  if dest.isLeg and dest.travel then
    local leg = dest.leg
    local curCanon = FF.CanonZone(curZone)
    local farmCanon = FF.CanonZone(dest.farm.zone)
    local function nodeCanon(name)
      local n = name and ForeverFarmTravel.nodes[name]
      return n and FF.CanonZone(n.zone) or nil
    end
    local onTaxi = UnitOnTaxi and Safe(UnitOnTaxi, "player") or false
    local advance, replan = false, false
    if leg.mode == "gryphon" then
      if onTaxi then
        dest._wasTaxi = true
        dest.action = "Flying: " .. tostring(leg.from) .. " -> " .. leg.to
        dest.sub = "Landing at " .. leg.to .. " \194\183 " .. dest.farm.name
      elseif dest._wasTaxi then
        if curCanon == nodeCanon(leg.to) or curCanon == farmCanon then
          advance = true
        else
          replan = true  -- landed short: replan from here
        end
      elseif curCanon == nodeCanon(leg.to) or curCanon == farmCanon then
        advance = true  -- got there some other way
      elseif dest._armedZone and curCanon ~= dest._armedZone
          and curCanon ~= nodeCanon(leg.from) then
        replan = true  -- walked off somewhere else entirely
      end
    elseif leg.mode == "boat" or leg.mode == "Deeprun Tram" then
      -- Transit zones ignored; only arrival advances.
      if curCanon == nodeCanon(leg.to) or curCanon == farmCanon then
        advance = true
      end
    elseif leg.mode == "hearth" or leg.mode == "portal" then
      if dest._armedZone and curCanon ~= dest._armedZone then
        if curCanon == nodeCanon(leg.to) or curCanon == farmCanon then
          advance = true
        else
          replan = true
        end
      end
    elseif leg.final then
      if curCanon == farmCanon then advance = true end
    elseif leg.mode == "ride" then
      if curCanon == farmCanon then
        -- Entered the farm zone: skip remaining travel, join route.
        dest.travel.index = #dest.travel.legs
        advance = true
      elseif dist and dist < 60 then
        advance = true
      end
    end
    if advance then
      dest.travel.index = dest.travel.index + 1
      FF.ArmTravelLeg(dest.travel, true)
      return UpdateNavArrow()
    elseif replan then
      SetNavTarget(dest.farm)
      return UpdateNavArrow()
    end
  end
  -- At your body: prompt resurrect, never auto-clear corpse nav.
  if dest.isCorpse and dist and dist < 40 and not crossZone
     and not (FF.corpseRun and FF.corpseRun.inInstance) then
    dest.sub = "Resurrect here - route resumes after"
  end
  -- Arrived at a non-route target: flash "Arrived", then hide.
  if dist and not dest.path and not dest.isLeg and not dest.isCorpse
     and dist < 25
     and not crossZone then
    if not dest._arrivedAt then dest._arrivedAt = GetTime and GetTime() or 0 end
    local ac = FF.ArrowColorRGB()
    navArrow.arrow:SetVertexColor(ac[1], ac[2], ac[3], 1)
    navArrow.line1:SetText(FF.NavFit(dest.action or dest.name, 40))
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
    local tint = not (db and db.settings
                      and db.settings.navFacingTint == false)
    local ac = FF.ArrowColorRGB()
    if not tint or err < 0.45 then
      navArrow.arrow:SetVertexColor(ac[1], ac[2], ac[3], 1)  -- chosen color
    elseif err < 1.25 then
      navArrow.arrow:SetVertexColor(1, 0.85, 0.2, 1)      -- yellow
    else
      navArrow.arrow:SetVertexColor(1, 0.3, 0.2, 1)       -- red
    end
  else
    navArrow._targetAngle = 0
    -- Hearth/portal prompt or cross-continent: no bearing, stay
    -- chosen-color-up; the text carries the instruction.
    local ac = FF.ArrowColorRGB()
    navArrow.arrow:SetVertexColor(ac[1], ac[2], ac[3], 1)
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
  navArrow.line1:SetText(FF.NavFit(
    dest._markerAction or dest.action or dest.name, 40))
  navArrow.line2:SetText(FF.NavFit(dest.sub or dest.zone or "", 46))
  if dist and not (crossZone and dest.noYardage) then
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
  local nowT = (GetTime and GetTime()) or 0
  if nowT - (FF._minimapRouteAt or 0) > 0.1 then
    FF._minimapRouteAt = nowT
    pcall(FF.UpdateMinimapRoute)
  end
end


-- v1.2.21 active-route cache invalidation. NavTargetFor captures
-- farm.path/farm.waypoints by reference when navigation is armed,
-- while waypoint edits/refinements/custom rebuilds replace those
-- tables on the farm. Without this sync the world map showed the
-- edited line but the minimap/arrow kept following the old table.
-- Call after any route replacement (and with override points for
-- the live edit preview). Preserves the current target location
-- by snapping to the nearest point on the new line.
FF.SyncActiveRoute = function(farm, pathOverride, waypointsOverride, opts)
  if not farm or not farm.name then return false end
  opts = opts or {}
  local function keyOf(f)
    if not f or not f.name then return nil end
    if f.custom and f.customId then return "custom:" .. f.customId end
    return "route:" .. f.name
  end
  local key = keyOf(farm)
  local function matches(f)
    return f == farm or (key and keyOf(f) == key)
  end
  local path = pathOverride
    or ((farm.path and #farm.path > 1) and farm.path or farm.waypoints)
  local wps = waypointsOverride or farm.waypoints or path
  if not path or #path < 2 or not wps or #wps < 2 then return false end
  local function copyPoints(points)
    local out = {}
    for _, pt in ipairs(points or {}) do out[#out + 1] = { pt[1], pt[2] } end
    return out
  end
  local synced = false
  -- Canonicalize long-lived farm references (custom rebuilds make
  -- a fresh farm table for the same route).
  if matches(pinsFarm) then pinsFarm = farm; synced = true end
  if matches(selectedFarm) then selectedFarm = farm; synced = true end
  if session and matches(session.farmRef) then
    session.farmRef = farm; synced = true
    local tr = session.routeTrack
    if tr and tr.key == key and not opts.preview then
      tr.farmRef = farm
      tr.baseline = copyPoints(path)
      tr._gap = true  -- do not learn across the edit boundary
    end
  end
  local seen = {}
  local function syncDest(dest)
    if not dest or seen[dest] then return end
    seen[dest] = true
    if dest.farmDest then syncDest(dest.farmDest) end
    if dest.travel and dest.travel.farmDest then
      syncDest(dest.travel.farmDest)
    end
    if not matches(dest.farm) then return end
    local oldPt = dest.path and dest.path[dest.pathIndex or 1] or nil
    dest.farm = farm
    dest.zone = farm.zone or dest.zone
    dest.mapID = farm._mapID or farm.mapID or dest.mapID
    dest.waypoints = wps
    dest.path = path
    dest.open = farm.open
    dest.markers = farm.markers
    dest.name = farm.name
    if not dest.isLeg and not dest.isCorpse then
      dest.action = farm.name
    end
    if oldPt then
      local mw, mh = MapSizeYards(dest.mapID)
      dest.pathIndex = FF.NearestPathIndex(
        dest, oldPt[1] / 100, oldPt[2] / 100, mw, mh)
    else
      dest.pathIndex = math.max(1, math.min(dest.pathIndex or 1, #path))
    end
    dest.index = math.max(1, math.min(dest.index or 1, #wps))
    dest._lastRouteDist = nil
    dest._arrivedAt = nil
    synced = true
  end
  syncDest(navDest)
  if FF.corpseRun then syncDest(FF.corpseRun.savedNav) end
  if not synced then return false end
  -- Bypass the 0.1s minimap throttle: the edit must show now.
  FF._minimapRouteAt = 0
  if FF.UpdateMinimapRoute then pcall(FF.UpdateMinimapRoute) end
  if navDest and navDest.path and not FF.corpseRun then
    if FF.ShowNavArrow then FF.ShowNavArrow() end
    if UpdateNavArrow then pcall(UpdateNavArrow) end
    -- UpdateNavArrow re-throttles minimap redraws; force one more
    -- pass so a just-inserted/moved segment is never a tick stale.
    FF._minimapRouteAt = 0
    if FF.UpdateMinimapRoute then pcall(FF.UpdateMinimapRoute) end
  end
  if opts.redrawMap and RefreshPins then RefreshPins(false) end
  return true
end
-- Re-apply refined overrides to every long-lived reference after
-- data import/restore/reset replaced db.refinedRoutes wholesale.
FF.SyncAllActiveRoutes = function()
  local farms, seen = {}, {}
  local function add(f)
    if f and f.waypoints and not seen[f] then
      seen[f] = true; farms[#farms + 1] = f
    end
  end
  add(session and session.farmRef)
  add(pinsFarm); add(selectedFarm)
  add(navDest and navDest.farm)
  add(navDest and navDest.farmDest and navDest.farmDest.farm)
  if FF.corpseRun then
    add(FF.corpseRun.farm)
    add(FF.corpseRun.savedNav and FF.corpseRun.savedNav.farm)
  end
  for _, f in ipairs(farms) do
    local canonical = f
    if f.custom and f.customId and FF.CustomFarms then
      for _, cf in ipairs(FF.CustomFarms()) do
        if cf.customId == f.customId then canonical = cf break end
      end
    end
    if FF.ApplyRefinedRoute then FF.ApplyRefinedRoute(canonical) end
    FF.SyncActiveRoute(canonical, nil, nil, { redrawMap = true })
  end
end

local function CreateNavArrow()
  -- Zygor/RestedXP style: no panel, just a big green arrow with
  -- centered outlined text under it. Drag to move (unless locked
  -- in settings), position/scale persisted.
  local f = CreateFrame("Frame", "ForeverFarmNavArrow", UIParent)
  f:SetSize(340, 154)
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
  local ac0 = FF.ArrowColorRGB()
  arrow:SetVertexColor(ac0[1], ac0[2], ac0[3], 1)
  f.arrow = arrow
  local function NavText(size, yOff, r, g, b)
    local t = f:CreateFontString(nil, "OVERLAY")
    local font = GameFontNormal and GameFontNormal:GetFont()
                 or "Fonts\\FRIZQT__.TTF"
    t:SetFont(font, size, "OUTLINE")
    t:SetPoint("TOP", 0, yOff)
    t:SetWidth(340)
    t:SetJustifyH("CENTER")
    t:SetWordWrap(false)
    if t.SetMaxLines then Safe(t.SetMaxLines, t, 1) end
    t:SetTextColor(r, g, b, 1)
    t:SetShadowOffset(1, -1)
    t:SetShadowColor(0, 0, 0, 0.9)
    return t
  end
  f.line1 = NavText(16, -82, 1, 1, 1)
  f.line2 = NavText(14, -104, 1, 1, 1)
  f.line3 = NavText(15, -124, 1, 1, 1)
  f._angle, f._targetAngle = 0, 0
  -- v1.2.2: apply persisted arrow size (text offsets follow)
  local px0 = FF.ARROW_SIZES[db and db.settings
              and db.settings.navArrowSize or "medium"] or 76
  arrow:SetSize(px0, px0)
  f:SetSize(340, px0 + 78)
  f.line1:SetPoint("TOP", 0, -(px0 + 6))
  f.line2:SetPoint("TOP", 0, -(px0 + 28))
  f.line3:SetPoint("TOP", 0, -(px0 + 48))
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
  self._trackT = (self._trackT or 0) + elapsed
  if self._trackT >= 0.5 then
    self._trackT = 0
    if FF.TrackRoutePoint then FF.TrackRoutePoint() end
    if FF.CaptureAlivePos then FF.CaptureAlivePos() end
    if FF.CheckCorpseState then FF.CheckCorpseState() end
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
      gatheredCount = (sess.lootGathered and sess.lootGathered[id]) or 0,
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


----------------------------------------------------------------------
-- v1.2.7 node counter (any session type): veins mined, herbs
-- gathered, corpses skinned - separate tallies + total + rate.
-- Primary signal is the gather spellcast succeeding; loot lines
-- are a fallback only (spellcast events may be unavailable or
-- secret on this client) and are deduped against the spellcast
-- so one node tap never counts twice: loot within 6s after a
-- same-profession spellcast is that tap's yield, repeated loot
-- lines from one tap (ore + stone + crystal) collapse into one
-- fallback count per 4s, and a spellcast within 3s after a
-- fallback loot count is the same tap arriving out of order.
-- Repeated spellcasts each count (multi-tap vein = one count per
-- completed tap; adjacent nodes/skins are never swallowed).
-- Fishing is tracked separately and is not a node.
----------------------------------------------------------------------
FF.NODE_LABELS = { Mining = "Mining", Herbalism = "Herb",
                   Skinning = "Skinning", Other = "Other" }
FF.GATHER_SPELL_IDS = { [2575] = "Mining", [2366] = "Herbalism",
                        [8613] = "Skinning", [7620] = "Fishing" }

FF.EnsureNodeCounts = function(sess)
  if not sess then return {} end
  if type(sess.nodeCounts) ~= "table" then sess.nodeCounts = {} end
  -- Legacy sessions only had a flat nodesGathered total: keep it
  -- visible under the session profession (or Other), never lose it.
  local sum = 0
  for _, c in pairs(sess.nodeCounts) do sum = sum + (tonumber(c) or 0) end
  local legacy = tonumber(sess.nodesGathered) or 0
  if legacy > sum then
    local prof = sess.prof
    if prof == "Herb" then prof = "Herbalism" end
    if not FF.NODE_LABELS[prof] then prof = "Other" end
    sess.nodeCounts[prof] = (sess.nodeCounts[prof] or 0) + (legacy - sum)
  end
  return sess.nodeCounts
end

FF.NodeTotal = function(sess)
  local counts, total = FF.EnsureNodeCounts(sess), 0
  for _, c in pairs(counts) do total = total + (tonumber(c) or 0) end
  return total
end

-- "23 (Mining 20, Herb 3)"; plain "0" / "5" when one profession.
FF.FormatNodeCounts = function(sess)
  local counts = FF.EnsureNodeCounts(sess)
  local total, parts = 0, {}
  for _, prof in ipairs({ "Mining", "Herbalism", "Skinning", "Other" }) do
    local c = tonumber(counts[prof]) or 0
    total = total + c
    if c > 0 then
      parts[#parts + 1] = FF.NODE_LABELS[prof] .. " " .. c
    end
  end
  if #parts > 1 then
    return total .. " (" .. table.concat(parts, ", ") .. ")"
  end
  return tostring(total)
end

-- Record one completed gather. source = "spell" | "loot".
-- Returns true if counted, false if deduped as the same tap.
FF.RecordNodeHit = function(prof, source, nowOverride)
  if not session or not prof then return false end
  if prof == "Herb" then prof = "Herbalism" end
  local now = nowOverride or (GetTime and Safe(GetTime)) or time()
  session._nodeDedupe = session._nodeDedupe or {}
  local last = session._nodeDedupe[prof]
  if last then
    local dt = now - (last.at or 0)
    if source == "loot" and last.source == "spell" and dt >= 0 and dt < 6 then
      return false  -- this tap's yield, spellcast already counted it
    end
    if source == "loot" and last.source == "loot" and dt >= 0 and dt < 4 then
      return false  -- second loot line from the same tap
    end
    if source == "spell" and last.source == "loot" and dt >= 0 and dt < 3 then
      -- Same tap, spellcast arrived after its loot: upgrade the
      -- marker so following loot lines dedupe against the spell.
      last.source, last.at = "spell", now
      return false
    end
  end
  FF.NoteSessionActivity()
  if prof == "Fishing" then
    session.fishingCatches = (session.fishingCatches or 0) + 1
  else
    local counts = FF.EnsureNodeCounts(session)
    counts[prof] = (counts[prof] or 0) + 1
    session.nodesGathered = FF.NodeTotal(session)
  end
  session._nodeDedupe[prof] = { at = now, source = source }
  session._lastNodeAt, session._lastNodeProf = now, prof
  return true
end

-- Classify a looted item name as gather yield (loot fallback).
-- Returns profession or nil. Leather/hide is weak evidence (mobs
-- drop it too) - callers only use Skinning fallback on gathering
-- / free / skinning sessions; ore + herb names are strong.
FF.HERB_NAMES = { "peacebloom", "silverleaf", "earthroot", "mageroyal",
  "briarthorn", "swiftthistle", "stranglekelp", "bruiseweed",
  "wild steelbloom", "grave moss", "kingsblood", "liferoot",
  "fadeleaf", "goldthorn", "khadgar", "wintersbite", "firebloom",
  "purple lotus", "arthas", "sungrass", "blindweed", "ghost mushroom",
  "gromsblood", "golden sansam", "dreamfoil", "mountain silversage",
  "plaguebloom", "icecap", "black lotus", "marefoil", "demonsage",
  "bloodthistle", "dreaming glory", "ragveil", "felweed", "mana thistle",
  "nightmare vine", "terocone", "ancient lichen", "netherbloom" }
FF.ClassifyGatherLoot = function(name)
  if not name then return nil end
  local low = name:lower()
  if low:find(" ore", 1, true) or low:find("dense stone", 1, true)
     or low:find("solid stone", 1, true) or low:find("heavy stone", 1, true)
     or low:find("coarse stone", 1, true) or low:find("rough stone", 1, true)
     or low == "arcane crystal" or low == "fel crystal"
     or low == "torbernite" or low:find("dark iron ore", 1, true) then
    return "Mining"
  end
  for _, herb in ipairs(FF.HERB_NAMES) do
    if low:find(herb, 1, true) then return "Herbalism" end
  end
  if low:find("leather", 1, true) or low:find("hide", 1, true) then
    return "Skinning"
  end
  return nil
end

-- v1.2.3 session timing: travel time is NOT farming time.
-- Starting a farm in another zone (or across the zone from a
-- gathering route) puts the session in "travel" phase; the
-- farming clock starts on arrival - entering the farm zone, or
-- for gathering routes coming within minimap tracking range of
-- the route path - or on first farm activity (kill/loot/gather),
-- whichever comes first. Actual g/hr divides by farming time
-- only; travel is tracked and shown separately. Once farming
-- starts the clock keeps running (vendor trips, dungeon resets
-- count - stop the session to exclude those).
-- 'Include travel in g/hr' toggle (Settings, default OFF,
-- persisted): OFF = ranking + HUD actual use at-farm/farming
-- time only; ON = ranking by effective incl. travel and HUD
-- actual divides by farming+travel. Session TIMER is
-- farming-only either way.
FF.IncludeTravelGph = function()
  return db and db.settings and db.settings.includeTravelGph
    and true or false
end

FF.FormatDuration = function(secs)
  secs = math.max(0, math.floor(secs or 0))
  if secs >= 3600 then
    return string.format("%d:%02d:%02d", math.floor(secs / 3600),
      math.floor(secs % 3600 / 60), secs % 60)
  end
  return string.format("%02d:%02d", math.floor(secs / 60), secs % 60)
end

FF.SessionTiming = function(sess, now)
  if not sess then return nil end
  now = now or time()
  local total = math.max(0, now - (sess.startedAt or now))
  -- Legacy/manual sessions with no phase fields: all farming.
  if not sess.phase and not sess.farmingSince and not sess.travelSince
      and not sess.farmingSecs and not sess.travelSecs then
    return { totalSecs = total, farmingSecs = total, travelSecs = 0,
             phase = "farming", traveling = false }
  end
  local farming = sess.farmingSecs or 0
  local travel = sess.travelSecs or 0
  if sess.farmingSince then
    farming = farming + math.max(0, now - sess.farmingSince)
  end
  if sess.travelSince then
    travel = travel + math.max(0, now - sess.travelSince)
  end
  local phase = sess.phase
    or (sess.travelSince and "travel" or "farming")
  return { totalSecs = total, farmingSecs = farming,
           travelSecs = travel, phase = phase,
           traveling = phase == "travel" }
end

FF.SetSessionPhase = function(phase)
  if not session or session.phase == phase then return false end
  local now = time()
  if session.farmingSince then
    session.farmingSecs = (session.farmingSecs or 0)
      + math.max(0, now - session.farmingSince)
    session.farmingSince = nil
  end
  if session.travelSince then
    session.travelSecs = (session.travelSecs or 0)
      + math.max(0, now - session.travelSince)
    session.travelSince = nil
  end
  session.phase = phase
  if phase == "farming" then
    session.farmingSince = now
    if not session.farmingStartedAt then
      session.farmingStartedAt = now
      session.arrivedAt = now
      Print("Arrived - farming timer started (travel "
        .. FF.FormatDuration(session.travelSecs or 0)
        .. " excluded from g/hr).")
    end
  else
    session.travelSince = now
  end
  return true
end

-- First kill/loot/gather proves arrival even if zone names or
-- route proximity have not caught up (instance subzones etc.).
FF.NoteSessionActivity = function()
  if FF.corpseRun then return end
  if session and session.phase == "travel" then
    FF.SetSessionPhase("farming")
  end
end

FF.SessionAtFarm = function()
  if not session or not session.farmZone then return true end
  local curRaw = (GetRealZoneText and Safe(GetRealZoneText))
                 or (GetZoneText and Safe(GetZoneText))
  if FF.CanonZone(curRaw) ~= FF.CanonZone(session.farmZone) then
    return false
  end
  -- Gathering route: in-zone is not arrival if the loop is on
  -- the far side of the zone - require minimap tracking range
  -- of the path when player position is readable.
  local farm = session.farmRef
  local path = farm and (farm.path or farm.waypoints)
  if farm and farm.waypoints and #farm.waypoints > 0
      and path and #path > 0 then
    local farmMapID = farm.mapID or farm._mapID
      or (navDest and navDest.farm == farm and navDest.mapID)
    local playerMapID = C_Map and C_Map.GetBestMapForUnit
      and Safe(C_Map.GetBestMapForUnit, "player") or nil
    if playerMapID and farmMapID and playerMapID == farmMapID then
      local px, py = PlayerMapPos(playerMapID)
      if px then
        local mw, mh = MapSizeYards(farmMapID)
        local bestD = nil
        for _, pt in ipairs(path) do
          local dx = (pt[1] / 100 - px) * mw
          local dy = (pt[2] / 100 - py) * mh
          local d = dx * dx + dy * dy
          if not bestD or d < bestD then bestD = d end
        end
        return bestD ~= nil
          and math.sqrt(bestD) <= (FF.TRACK_YD or 90)
      end
    end
  end
  return true
end

FF.CheckSessionArrival = function()
  if FF.corpseRun then return false end
  if session and session.phase == "travel" and FF.SessionAtFarm() then
    FF.SetSessionPhase("farming")
    return true
  end
  return false
end

local function SessionStats()
  if not session then return nil end
  local timing = FF.SessionTiming(session)
  -- secs = FARMING seconds (travel excluded, v1.2.3); every
  -- timer/g/hr display downstream reads this.
  local secs = timing.farmingSecs
  local includeTravel = FF.IncludeTravelGph()
  local rateBase = includeTravel and timing.totalSecs or secs
  local rateSecs = math.max(1, rateBase)
  local kills, ttkSum, ttkN = 0, 0, 0
  for _, k in pairs(session.kills) do
    kills = kills + k.count; ttkSum = ttkSum + k.totalTTK; ttkN = ttkN + k.ttkSamples
  end
  local goldDelta = ((Safe(GetMoney) or session.startGold) - session.startGold) / 10000
  local ledger, vendorC, ahC, valueC, unknown = LootLedger(session)
  local goldLooted = (session.goldLootedCopper or 0) / 10000
  local lootValue = valueC / 10000
  return {
    secs = secs, farmingSecs = timing.farmingSecs,
    travelSecs = timing.travelSecs, totalSecs = timing.totalSecs,
    phase = timing.phase, traveling = timing.traveling,
    gphIncludesTravel = includeTravel,
    kills = kills,
    avgTTK = ttkN > 0 and (ttkSum / ttkN) or nil,
    goldDelta = goldDelta,
    gph = rateBase > 0 and goldDelta / (rateSecs / 3600) or 0,
    goldLooted = goldLooted,
    lootVendor = vendorC / 10000,
    lootAh = ahC / 10000,
    lootValue = lootValue,
    lootUnknown = unknown,
    ledger = ledger,
    totalGph = rateBase > 0 and (goldLooted + lootValue) / (rateSecs / 3600) or 0,
    estGold = goldLooted + lootValue,
    nodes = FF.NodeTotal(session),
    nodeCounts = FF.EnsureNodeCounts(session),
    nodeText = FF.FormatNodeCounts(session),
    nodesPerHour = secs > 0 and FF.NodeTotal(session) / (secs / 3600) or 0,
    fishing = session.fishingCatches or 0,
    deaths = session.deaths or 0,
    deathSecs = session.deathSecs or 0,
    corpseRun = FF.corpseRun ~= nil,
    items = (function()
      local n = 0
      for _, c in pairs(session.loot or {}) do n = n + c end
      return n
    end)(),
  }
end

-- v1.2.12 HUD: fixed user-resized size, pinned title/summary/
-- buttons, scrollable middle, font fixed on resize (separate
-- HUD scale + font family/size/color settings).
FF.HUD_FONTS = {
  friz = "Fonts\\FRIZQT__.TTF", arial = "Fonts\\ARIALN.TTF",
  morpheus = "Fonts\\MORPHEUS.TTF", skurri = "Fonts\\skurri.TTF",
}
FF.HUD_COLORS = {
  parchment = { 0.91, 0.86, 0.75, "|cffe8dbbf" },
  gold = { 1, 0.82, 0, "|cffffd100" },
  white = { 1, 1, 1, "|cffffffff" },
  cyan = { 0.45, 0.85, 1, "|cff73d9ff" },
  green = { 0.45, 1, 0.55, "|cff73ff8c" },
}
FF.HudBodyCode = function()
  local c = FF.HUD_COLORS[(db and db.settings
    and db.settings.hudTextColor) or "parchment"]
    or FF.HUD_COLORS.parchment
  return c[4]
end
FF.ApplyHudStyle = function()
  if not hud then return end
  local st = (db and db.settings) or {}
  local font = FF.HUD_FONTS[st.hudFont or "friz"] or FF.FONT
  local size = math.max(10, math.min(18, st.hudFontSize or 12))
  local col = FF.HUD_COLORS[st.hudTextColor or "parchment"]
    or FF.HUD_COLORS.parchment
  local function set(fs, sz, rgb)
    if not fs then return end
    if fs.SetFont then Safe(fs.SetFont, fs, font, sz, "") end
    if fs.SetShadowOffset then Safe(fs.SetShadowOffset, fs, 1, -1) end
    if fs.SetShadowColor then Safe(fs.SetShadowColor, fs, 0, 0, 0, 0.85) end
    if rgb and fs.SetTextColor then
      fs:SetTextColor(rgb[1], rgb[2], rgb[3], 1)
    end
  end
  set(hud.title, size + 2, FF.GOLD_RGB)
  set(hud.subtitle, size, col)
  set(hud.text, size, col)
  set(hud.summary, size + 2, FF.GOLD_RGB)
  if hud.targetBtn and hud.targetBtn.label then
    set(hud.targetBtn.label, size, col)
  end
  Safe(hud.SetScale, hud, st.hudScale or 1)
end
FF.HudLayout = function()
  if not hud then return end
  local w = hud:GetWidth() or 320
  if hud.scrollChild then
    hud.scrollChild:SetWidth(math.max(200, w - 36))
  end
  if hud.text then hud.text:SetWidth(math.max(200, w - 36)) end
  if hud.editBtn and hud.addWaypointBtn then
    local addW = 96
    hud.addWaypointBtn:SetWidth(addW)
    hud.editBtn:SetWidth(math.max(110, w - 24 - addW - 6))
  end
end

local function UpdateHUD()
  if not hud then return end
  if not session then
    if db and db.settings and db.settings.hudSessionOnly then hud:Hide() end
    return
  end
  -- Hidden HUD (via /ffarm hud hide) stays hidden, session
  -- keeps running; /ffarm hud show restores it. Loot/timer
  -- updates must not force it open. Minimize bar is the
  -- normal way to shrink it - no close button.
  if db and db.settings and db.settings.hudHidden then
    hud:Hide()
    return
  end
  hud:Show()
  FF.CheckSessionArrival()
  local s = SessionStats()
  local mm = math.floor(s.secs / 60); local ss = s.secs % 60
  -- v1.2.0-dev item 10: minimized compact bar - timer, estimated
  -- gold so far, actual g/hr. Click bar (or +) to expand back.
  local minimized = db and db.settings and db.settings.hudMinimized
  if hud.title then hud.title:SetShown(not minimized) end
  if hud.stopBtn then hud.stopBtn:SetShown(not minimized) end
  if hud.lootBtn then hud.lootBtn:SetShown(not minimized) end
  if hud.targetBtn then hud.targetBtn:SetShown(not minimized) end
  if hud.mapBtn then hud.mapBtn:SetShown(not minimized
    and not (session.type == "free")) end
  -- v1.2.21: HUD waypoint controls for the active route. Edit is
  -- the primary button; Add waypoint (at your feet) is secondary.
  local hudRoute = session.farmRef and session.farmRef.waypoints
    and #session.farmRef.waypoints >= 3
    and session.type ~= "free"
  if hud.editBtn then hud.editBtn:SetShown(not minimized and hudRoute) end
  if hud.addWaypointBtn then
    hud.addWaypointBtn:SetShown(not minimized and hudRoute)
  end
  if hud.scroll then
    hud.scroll:ClearAllPoints()
    hud.scroll:SetPoint("TOPLEFT", 12, -54)
    hud.scroll:SetPoint("BOTTOMRIGHT", -30, hudRoute and 112 or 80)
  end
  if hud.summaryDivider then
    hud.summaryDivider:ClearAllPoints()
    hud.summaryDivider:SetPoint("BOTTOMLEFT", 12, hudRoute and 76 or 44)
    hud.summaryDivider:SetPoint("BOTTOMRIGHT", -12, hudRoute and 76 or 44)
  end
  if hud.summary then
    hud.summary:ClearAllPoints()
    hud.summary:SetPoint("BOTTOMLEFT", 12, hudRoute and 80 or 48)
    hud.summary:SetPoint("BOTTOMRIGHT", -84, hudRoute and 80 or 48)
  end
  if hud.lootBtn then
    hud.lootBtn:ClearAllPoints()
    hud.lootBtn:SetPoint("BOTTOMRIGHT", -10, hudRoute and 78 or 46)
  end
  if hud.summary then hud.summary:SetShown(not minimized) end
  if hud.summaryDivider then hud.summaryDivider:SetShown(not minimized) end
  if hud.subtitle then hud.subtitle:SetShown(not minimized) end
  if hud.scroll then hud.scroll:SetShown(not minimized) end
  if hud.lootBtn then hud.lootBtn:SetShown(not minimized) end
  if hud.minBtn then
    hud.minBtn:SetText(minimized and "+" or "-")
    -- v1.2.16: expand "+" pinned to the bar's right end when
    -- minimized (Stop is hidden, so the expanded -76 offset left
    -- it floating mid-bar over the text); expanded restores it
    -- left of Stop.
    hud.minBtn:ClearAllPoints()
    if minimized then
      hud.minBtn:SetPoint("TOPRIGHT", -8, -7)
    else
      hud.minBtn:SetPoint("TOPRIGHT", -76, -8)
    end
  end
  if hud.hudGrip then hud.hudGrip:SetShown(not minimized) end
  if hud.compactBtn then hud.compactBtn:SetShown(minimized and true or false) end
  if minimized then
    hud._expandedW = hud._expandedW
      or (db and db.settings and db.settings.hudWidth) or 320
    hud._expandedH = hud._expandedH
      or (db and db.settings and db.settings.hudHeight) or 260
    if hud.compactText then
      hud.text = hud.compactText; hud.compactText:Show()
    end
    hud.text:ClearAllPoints()
    hud.text:SetPoint("LEFT", 12, 0)
    hud.text:SetPoint("RIGHT", -40, 0)
    if FF.corpseRun then
      hud.text:SetText(string.format(
        "|cffff5040Corpse run|r %s· %02d:%02d · %d deaths|r",
        PARCH, mm, ss, s.deaths))
    elseif s.traveling then
      hud.text:SetText(string.format(
        "%sTravel %s|r %s· farming timer on arrival|r",
        GOLD, FF.FormatDuration(s.travelSecs), MUTED))
    else
      hud.text:SetText(string.format(
        "%s%02d:%02d|r %s· ~%s est|r %s· %.1fg/hr|r %s· %d nodes%s|r",
        GOLD, mm, ss, PARCH, Money(s.estGold * 10000), GOLD, s.totalGph,
        PARCH, s.nodes,
        s.deaths > 0 and (" · " .. s.deaths .. " deaths") or ""))
    end
    local tw = 0
    if hud.text.GetStringWidth then
      tw = Safe(hud.text.GetStringWidth, hud.text) or 0
    end
    hud:SetSize(math.max(300, math.min(560, tw + 56)), 34)
    return
  end
  if hud.bodyText then hud.text = hud.bodyText end
  if hud.compactText then hud.compactText:Hide() end
  hud:SetSize((db and db.settings and db.settings.hudWidth) or 320,
              (db and db.settings and db.settings.hudHeight) or 260)
  FF.HudLayout()
  -- Gathering sessions: nodes + loot value, no kills/gold lines,
  -- button advances the route instead of targeting (items 4+8).
  local gathering = session.gathering
  if hud.targetBtn then
    if hud.targetBtn.label then
      hud.targetBtn.label:SetText(gathering and "Next waypoint" or "Target")
      hud.targetBtn._tip = gathering
        and { "Next waypoint", "Skip ahead to the next route waypoint." }
        or (session.type == "free"
          and { "Target", "Target nearest enemy (/targetenemy)." }
          or { "Target", "Quick-target the farm mob (macro)." })
    end
    if not (InCombatLockdown and Safe(InCombatLockdown)) then
      Safe(hud.targetBtn.SetAttribute, hud.targetBtn, "macrotext",
           gathering and ""
             or (session.type == "free" and "/targetenemy"
                 or db.currentMacro or "/targetenemy"))
    end
  end
  if hud.title then
    hud.title:SetText(GOLD .. (session.farm or "Farm") .. "|r")
  end
  if hud.subtitle then
    hud.subtitle:SetText(string.format(
      "%s%02d:%02d|r %s· %.1fg/hr actual|r",
      GOLD, mm, ss, FF.HudBodyCode(), s.totalGph))
  end
  local BODY = FF.HudBodyCode()
  local lines = {}
  if session.type == "free" then
    local curZone = (GetRealZoneText and Safe(GetRealZoneText))
                    or (GetZoneText and Safe(GetZoneText))
    if curZone and curZone ~= "" and curZone ~= session.currentZone then
      session.currentZone = curZone
      session.zones = session.zones or {}
      if session.zones[#session.zones] ~= curZone then
        session.zones[#session.zones + 1] = curZone
      end
    end
    lines[#lines + 1] = MUTED .. "Free roam - started "
      .. (session.startZone or session.zone or "?")
      .. ((session.currentZone
           and session.currentZone ~= session.startZone)
          and (" - now " .. session.currentZone) or "")
      .. "|r"
  end
  if FF.corpseRun then
    lines[#lines + 1] = "|cffff5040Corpse run - run back to your body; route paused, timer running|r"
  end
  if s.deaths > 0 then
    lines[#lines + 1] = BODY .. "Deaths " .. s.deaths
      .. (s.deathSecs > 0 and ("  ·  dead " .. FF.FormatDuration(s.deathSecs)) or "")
      .. "|r"
  end
  if s.traveling then
    lines[#lines + 1] = MUTED .. "Traveling "
      .. FF.FormatDuration(s.travelSecs)
      .. " - farming timer starts on arrival|r"
  elseif s.travelSecs > 0 then
    lines[#lines + 1] = MUTED .. "Travel "
      .. FF.FormatDuration(s.travelSecs)
      .. " excluded · farming " .. FF.FormatDuration(s.farmingSecs)
      .. "|r"
  end
  -- v1.2.7 node counter on EVERY session type (mob farms and
  -- custom routes included): total + per-profession split + rate.
  local nodeLine = BODY .. "Nodes: " .. s.nodeText ..
    (s.secs >= 60 and string.format("  ·  %.1f/hr", s.nodesPerHour) or "") ..
    (s.fishing > 0 and ("  ·  Fishing " .. s.fishing) or "") .. "|r"
  if gathering then
    lines[#lines + 1] = nodeLine
    lines[#lines + 1] = BODY .. "Items looted " .. s.items .. "|r"
  else
    lines[#lines + 1] = BODY .. "Kills " .. s.kills ..
      (s.avgTTK and string.format("  ·  kill time %.1fs", s.avgTTK) or "") .. "|r"
    lines[#lines + 1] = BODY .. "Gold looted " .. Money(s.goldLooted * 10000) .. "|r"
    lines[#lines + 1] = nodeLine
  end
  -- Loot vendor/AH totals live in the highlighted summary line at
  -- the HUD bottom (item 12), not in the item list text.
  if hud.lootExpanded or gathering or session.type == "free" then
    for i = 1, #s.ledger do
      local e = s.ledger[i]
      lines[#lines + 1] = string.format("%s%s x%d|r%s %svend %s · AH %s|r",
        BODY, e.name, e.count,
        (e.gatheredCount or 0) > 0
          and (GOLD .. (e.gatheredCount >= e.count and " [gathered]"
            or (" [gathered x" .. e.gatheredCount .. "]")) .. "|r") or "",
        MUTED, Money(e.vendorCopper),
        e.ahCopper and Money(e.ahCopper) or "-")
    end
    if #s.ledger == 0 then
      lines[#lines + 1] = MUTED .. "No loot yet.|r"
    end
  end
  local projGph = s.gphIncludesTravel
    and (session.projectedEffGph or session.projectedGph)
    or session.projectedGph
  if projGph then
    lines[#lines + 1] = string.format("%s%.1fg/hr actual|r%s (%s, proj. %.1fg)|r",
      GOLD, s.totalGph, MUTED,
      s.gphIncludesTravel and "incl. travel" or "farming time only",
      projGph)
  else
    lines[#lines + 1] = string.format("%s%.1fg/hr actual|r%s (%s)|r",
      GOLD, s.totalGph, MUTED,
      s.gphIncludesTravel and "incl. travel" or "farming time only")
  end
  hud.text:SetText(table.concat(lines, "\n"))
  if hud.scrollChild and hud.text.GetStringHeight then
    local th = Safe(hud.text.GetStringHeight, hud.text) or (#lines * 16)
    hud.scrollChild:SetHeight(math.max(40, th + 10))
  end
  if hud.summary then
    hud.summary:SetText(string.format(
      "%sLoot value|r  %svendor %s|r %s·|r %sAH %s|r%s",
      GOLD, PARCH, Money(s.lootVendor * 10000), MUTED,
      GOLD, Money(s.lootAh * 10000),
      s.lootUnknown > 0 and (MUTED .. " (" .. s.lootUnknown ..
        " vendor-only)|r") or ""))
    hud.summary:Show()
  end
  if hud.summaryDivider then hud.summaryDivider:Show() end
  -- fixed user size: middle scrolls, summary/buttons pinned
end

-- /ffarm hud show|hide|toggle: hide keeps session running,
-- show restores (also un-minimizes). No close button - the
-- minimize bar covers shrinking the HUD.
FF.SetHUDHidden = function(hidden)
  if db and db.settings then
    db.settings.hudHidden = hidden and true or false
    if not hidden then db.settings.hudMinimized = false end
  end
  if hidden then
    if hud then hud:Hide() end
  else
    UpdateHUD()
  end
end
FF.ToggleHUD = function()
  local hidden = db and db.settings and db.settings.hudHidden
  FF.SetHUDHidden(not hidden)
  return not hidden
end

local function CreateHUD()
  local f = CreateFrame("Frame", "ForeverFarmHUD", UIParent, "BackdropTemplate")
  local st = (db and db.settings) or {}
  if not st.hudWidth and st.hudScale and st.hudScale ~= 1 then
    st.hudWidth = math.floor(270 * st.hudScale)
    st.hudScale = 1
  end
  f:SetSize(st.hudWidth or 320, st.hudHeight or 260)
  if f.SetResizeBounds then
    Safe(f.SetResizeBounds, f, 260, 180, 560, 520)
  elseif f.SetMinResize then
    Safe(f.SetMinResize, f, 260, 180)
    Safe(f.SetMaxResize, f, 560, 520)
  end
  Safe(f.SetScale, f, st.hudScale or 1)
  f:SetPoint("CENTER", UIParent, "CENTER", 320, 120)
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  StyleFrame(f)
  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  FF.StyleText(title, 14, FF.GOLD_RGB)
  title:SetPoint("TOPLEFT", 12, -10)
  title:SetPoint("TOPRIGHT", -112, -10)
  title:SetJustifyH("LEFT"); title:SetWordWrap(false)
  if title.SetMaxLines then Safe(title.SetMaxLines, title, 1) end
  title:SetText(GOLD .. "ForeverFarm Session|r")
  f.title = title
  local subtitle = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  FF.StyleText(subtitle, 12, FF.PARCH_RGB)
  subtitle:SetPoint("TOPLEFT", 12, -32)
  subtitle:SetPoint("TOPRIGHT", -12, -32)
  subtitle:SetJustifyH("LEFT"); subtitle:SetWordWrap(false)
  if subtitle.SetMaxLines then Safe(subtitle.SetMaxLines, subtitle, 1) end
  f.subtitle = subtitle
  -- Scrollable middle: pinned title/subtitle above, pinned
  -- summary + buttons below; loot list scrolls inside.
  local scroll = CreateFrame("ScrollFrame", nil, f,
    "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -54)
  scroll:SetPoint("BOTTOMRIGHT", -30, 80)
  local scrollChild = CreateFrame("Frame", nil, scroll)
  scrollChild:SetSize(284, 200)
  scroll:SetScrollChild(scrollChild)
  f.scroll = scroll; f.scrollChild = scrollChild
  local text = scrollChild:CreateFontString(nil, "OVERLAY",
    "GameFontHighlight")
  FF.StyleText(text, 12, FF.PARCH_RGB)
  text:SetPoint("TOPLEFT", 0, 0)
  text:SetWidth(284)
  text:SetJustifyH("LEFT"); text:SetWordWrap(true)
  if text.SetSpacing then Safe(text.SetSpacing, text, 2) end
  f.text = text; f.bodyText = text
  local compactText = f:CreateFontString(nil, "OVERLAY",
    "GameFontHighlight")
  FF.StyleText(compactText, 12, FF.PARCH_RGB)
  compactText:SetPoint("LEFT", 12, 0)
  compactText:SetPoint("RIGHT", -40, 0)
  compactText:SetJustifyH("LEFT"); compactText:SetWordWrap(false)
  if compactText.SetMaxLines then Safe(compactText.SetMaxLines, compactText, 1) end
  f.compactText = compactText
  local summaryDivider = f:CreateTexture(nil, "ARTWORK")
  summaryDivider:SetHeight(1)
  summaryDivider:SetPoint("BOTTOMLEFT", 12, 44)
  summaryDivider:SetPoint("BOTTOMRIGHT", -12, 44)
  FF.ColorTexture(summaryDivider, 1, 0.82, 0, 0.45)
  f.summaryDivider = summaryDivider
  local summary = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  FF.StyleText(summary, 14, FF.GOLD_RGB)
  summary:SetPoint("BOTTOMLEFT", 12, 48)
  summary:SetPoint("BOTTOMRIGHT", -84, 48)
  summary:SetJustifyH("LEFT")
  summary:SetWordWrap(false)
  if summary.SetMaxLines then Safe(summary.SetMaxLines, summary, 1) end
  f.summary = summary
  local tb = CreateFrame("Button", nil, f, "SecureActionButtonTemplate,UIPanelButtonTemplate")
  tb:SetSize(146, 24); tb:SetPoint("BOTTOMLEFT", 12, 12)
  tb:SetAttribute("type", "macro"); tb:SetAttribute("macrotext", "/targetenemy")
  local tl = tb:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  FF.StyleText(tl, 12, FF.PARCH_RGB)
  tl:SetPoint("CENTER"); tl:SetText("Target")
  tb.label = tl
  f.targetBtn = tb
  tb._tip = { "Target", "Quick-target the farm mob (macro)." }
  tb:SetScript("PostClick", function()
    if session and session.gathering then FF.AdvanceRoutePoint() end
  end)
  tb:SetScript("OnEnter", function(self) FF.ShowTip(self, self._tip) end)
  tb:SetScript("OnLeave", function()
    if GameTooltip then GameTooltip:Hide() end
  end)
  -- Item 11: re-draw current farm/route on world map + open it,
  -- re-arming pins/route if cleared, session untouched.
  local mapBtn = GoldButton(f, "Route to map", 88, 24)
  mapBtn:SetPoint("BOTTOMRIGHT", -12, 12)
  mapBtn:SetScript("OnClick", function()
    if session and session.farmRef then
      ShowPins(session.farmRef)
    elseif selectedFarm then
      ShowPins(selectedFarm)
    else
      Print("No farm selected - pick one in the panel first (/ffarm).")
    end
  end)
  f.mapBtn = mapBtn
  mapBtn._tip = FF.BUTTON_TIPS["Route to map"]
  -- v1.2.21 second HUD button row (route sessions only; UpdateHUD
  -- reserves the space and pins summary/scroll above it).
  local editBtn = GoldButton(f, "Edit waypoints", 180, 24)
  editBtn:SetPoint("BOTTOMLEFT", 12, 44)
  editBtn:SetScript("OnClick", function()
    local farm = session and session.farmRef
    if farm and FF.StartWaypointEdit then
      FF.StartWaypointEdit(farm)
    else
      Print("No active route to edit - start a route farm first.")
    end
  end)
  f.editBtn = editBtn
  editBtn._tip = FF.BUTTON_TIPS["Edit waypoints"]
  local addWaypointBtn = GoldButton(f, "Add waypoint", 96, 24)
  addWaypointBtn:SetPoint("BOTTOMRIGHT", -12, 44)
  addWaypointBtn:SetScript("OnClick", function()
    if FF.AddWaypointHere then FF.AddWaypointHere() end
  end)
  f.addWaypointBtn = addWaypointBtn
  addWaypointBtn._tip = FF.BUTTON_TIPS["Add waypoint"]
  editBtn:Hide(); addWaypointBtn:Hide()
  local stop = GoldButton(f, "Stop", 60, 20)
  stop:SetPoint("TOPRIGHT", -10, -8)
  stop:SetScript("OnClick", function() SlashCmdList["FOREVERFARM"]("stop") end)
  f.stopBtn = stop
  stop._tip = FF.BUTTON_TIPS["Stop"]
  -- Minimize to compact bar / expand back (persisted, item 10).
  local minBtn = GoldButton(f, "-", 24, 20)
  minBtn:SetPoint("TOPRIGHT", -76, -8)
  minBtn:SetScript("OnClick", function()
    if db and db.settings then
      db.settings.hudMinimized = not db.settings.hudMinimized
    end
    UpdateHUD()
  end)
  f.minBtn = minBtn
  minBtn._tip = { "Minimize / expand", "Shrink to a bar: farming timer, est. gold, g/hr, nodes. + (or click bar) expands." }
  local compactBtn = CreateFrame("Button", nil, f)
  compactBtn:SetPoint("TOPLEFT", 4, -4)
  compactBtn:SetPoint("BOTTOMRIGHT", -36, 4)
  if compactBtn.SetFrameLevel then
    Safe(compactBtn.SetFrameLevel, compactBtn, (f:GetFrameLevel() or 0) + 5)
  end
  compactBtn:SetScript("OnClick", function()
    if db and db.settings then db.settings.hudMinimized = false end
    UpdateHUD()
  end)
  compactBtn:Hide()
  f.compactBtn = compactBtn
  local lootBtn = GoldButton(f, "Loot >", 64, 18)
  lootBtn:SetPoint("BOTTOMRIGHT", -10, 46)
  lootBtn:SetScript("OnClick", function()
    f.lootExpanded = not f.lootExpanded
    lootBtn:SetText(f.lootExpanded and "Loot v" or "Loot >")
    UpdateHUD()
  end)
  f.lootBtn = lootBtn
  lootBtn._tip = { "Loot detail", "Show/hide per-item loot counts and values." }
  -- Drag corner to resize the fixed HUD frame (persisted).
  -- Font size does NOT change; see Settings HUD scale/font.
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
    local w = math.max(260, math.min(560, f:GetWidth() or 320))
    local h = math.max(180, math.min(520, f:GetHeight() or 260))
    f:SetSize(w, h)
    f._expandedW, f._expandedH = w, h
    if db and db.settings then
      db.settings.hudWidth = w; db.settings.hudHeight = h
    end
    FF.HudLayout()
    UpdateHUD()
  end)
  f.hudGrip = grip
  f:SetScript("OnUpdate", function(self, elapsed)
    self._t = (self._t or 0) + elapsed
    if self._t > 1 then self._t = 0; UpdateHUD() end
  end)
  f:SetScript("OnSizeChanged", function() FF.HudLayout() end)
  f:Hide()
  hud = f
  FF.ApplyHudStyle()
  FF.HudLayout()
  return f
end

local function StartSession(farm)
  if session then
    Print("Session already running (" .. (session.farm or "?") .. "). /ffarm stop first.")
    return
  end
  local farmName = type(farm) == "table" and farm.name or farm or db.currentMob or "unspecified"
  -- Projected = at-farm g/hr (FarmValue), never the travel-
  -- diluted effective rate the panel used to stash in _value.
  local projected = nil
  if type(farm) == "table" and farm.kind ~= "free" then
    projected = FarmValue and (FarmValue(farm)) or farm.gph
    farm._value = projected
  end
  local now = time()
  session = {
    farm = farmName,
    farmZone = type(farm) == "table" and farm.zone or nil,
    zone = Safe(GetRealZoneText),
    startedAt = now,
    phase = "travel", travelSince = now,
    farmingSecs = 0, travelSecs = 0,
    startGold = Safe(GetMoney) or 0,
    projectedGph = projected,
    projectedEffGph = type(farm) == "table" and farm._effValue or nil,
    farmRef = type(farm) == "table" and farm or nil,
    kind = type(farm) == "table" and farm.kind or nil,
    type = (type(farm) == "table" and farm.kind == "free")
           and "free" or "farm",
    startZone = Safe(GetRealZoneText) or Safe(GetZoneText),
    currentZone = Safe(GetRealZoneText) or Safe(GetZoneText),
    zones = { Safe(GetRealZoneText) or Safe(GetZoneText) },
    prof = type(farm) == "table" and farm.prof or nil,
    gathering = type(farm) == "table" and (farm.waypoints ~= nil
      or farm.kind == "mining" or farm.kind == "herbalism"
      or farm.kind == "skinning") or false,
    nodesGathered = 0, nodeCounts = {}, fishingCatches = 0,
    deaths = 0, deathSecs = 0,
    kills = {}, loot = {}, lootNames = {}, lootGathered = {},
    goldLootedCopper = 0,
  }
  -- Already at the farm (same zone, or on the route): farming
  -- clock starts now, no travel phase.
  if FF.SessionAtFarm() then
    session.phase = "farming"
    session.travelSince = nil
    session.farmingSince = now
    session.farmingStartedAt = now
    session.arrivedAt = now
  end
  if FF.BeginRouteTracking then FF.BeginRouteTracking(farm) end
  db.sessions[#db.sessions + 1] = session
  if db.settings.combatLog and LoggingCombat then
    Safe(LoggingCombat, true)
    Print("Combat logging ON (WoWCombatLog.txt).")
  end
  if db and db.settings then db.settings.hudHidden = false end
  if session.type == "free" then
    -- StartFreeFarm prints its own line.
  elseif session.phase == "travel" then
    Print("Session started: " .. farmName
      .. ". Traveling - farming timer starts on arrival"
      .. " (travel excluded from g/hr). /ffarm stop to end.")
  else
    Print("Session started: " .. farmName .. ". /ffarm stop to end.")
  end
  UpdateHUD()
end

local function StopSession()
  if not session then Print("No session running.") return end
  FF.CheckSessionArrival()
  local s = SessionStats()
  session.endedAt = time()
  session.farmingSecs = s.farmingSecs
  session.travelSecs = s.travelSecs
  session.farmingSince, session.travelSince = nil, nil
  session.endGold = Safe(GetMoney)
  if db.settings.combatLog and LoggingCombat then Safe(LoggingCombat, false) end
  Print(string.format("Session ended: %s, %.0f min farming%s, %d kills, %+.2fg gold change.",
    session.farm, s.farmingSecs / 60,
    s.travelSecs > 0 and string.format(" (+%s travel excluded)",
      FF.FormatDuration(s.travelSecs)) or "",
    s.kills, s.goldDelta))
  Print(string.format("  Nodes: %s%s%s.",
    s.nodeText,
    s.farmingSecs >= 60
      and string.format(" (%.1f/hr farming)", s.nodesPerHour) or "",
    s.fishing > 0 and (" · Fishing " .. s.fishing) or ""))
  if s.deaths > 0 then
    Print(string.format("  Deaths: %d (dead %s, timer kept running).",
      s.deaths, FF.FormatDuration(s.deathSecs)))
  end
  session._corpseRunAt = nil
  session.nodesGathered = s.nodes
  session.nodeCounts = s.nodeCounts
  session.nodesPerHour = s.nodesPerHour
  session._nodeDedupe, session._gatherSpellSeen = nil, nil
  Print(string.format("  Gold looted %s · loot vendor %s · loot AH %s%s (after 5%% cut).",
    Money(s.goldLooted * 10000), Money(s.lootVendor * 10000),
    Money(s.lootAh * 10000),
    s.lootUnknown > 0 and (" (" .. s.lootUnknown .. " item types vendor-only, no AH price)") or ""))
  local projStop = s.gphIncludesTravel
    and (session.projectedEffGph or session.projectedGph)
    or session.projectedGph
  Print(string.format("  Total %.1fg/hr actual (%s%s).",
    s.totalGph,
    s.gphIncludesTravel and "incl. travel" or "farming time only",
    projStop and string.format(" vs %.1fg projected", projStop) or ""))
  local routeTrack = session.routeTrack
  session.routeTrack = nil  -- ridden points never persist raw
  if routeTrack then
    session.routeLaps = #(routeTrack.laps or {})
    session.routePoints = routeTrack.totalPoints or 0
  end
  session = nil
  pullTimes = {}
  -- Stop ends the session AND navigation - arrow,
  -- minimap route, pins/route line, chain auto-advance.
  -- (Minimize/hide only shrinks/hides HUD; session + nav run on.)
  ClearPins()
  if db and db.settings then db.settings.hudHidden = false end
  UpdateHUD()
  if routeTrack and FF.OfferRouteRefinement then
    FF.OfferRouteRefinement(routeTrack, "stop")
  end
end

local function RecordKill(guid)
  if not session then return end
  FF.NoteSessionActivity()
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
  farm._value = FarmValue(farm)  -- at-farm g/hr, not effective
  if farm.kind == "open" then CreateTargetMacro(farm.name) end
  if session then StopSession() end
  if db.settings.pins then ShowPins(farm)
  else SetNavTarget(farm) end  -- travel nav even with pins off
  StartSession(farm)
  if panel then panel:Hide() end
  Print("Farming " .. farm.name .. " (" .. farm.zone .. ", ~" ..
        string.format("%.1f", farm._value) .. "g/hr projected, stacked).")
end

-- v1.2.5 Free Farm: session HUD for doing your own thing - no
-- selected farm, route, pins or navigation. Farming timer runs
-- from the start (no travel phase, no projection); kills, loot
-- counts, vendor/AH value and actual g/hr tracked as usual.
FF.StartFreeFarm = function()
  if session then StopSession() end  -- also stops old navigation
  ClearPins()  -- no route/pins/nav carryover into free roam
  selectedFarm = nil
  local zone = Safe(GetRealZoneText) or Safe(GetZoneText)
               or "Unknown zone"
  StartSession({ name = "Free Farm - " .. zone,
                 kind = "free", zone = zone })
  if panel then panel:Hide() end
  Print("Free Farm in " .. zone
        .. " - timer, kills, loot value and g/hr on the HUD."
        .. " Target button = nearest enemy. /ffarm stop to end.")
end

----------------------------------------------------------------------
-- Farm panel: ranked expandable list
----------------------------------------------------------------------
local RARITY = { [0] = "ff9d9d9d", [1] = "ffffffff", [2] = "ff1eff00",
                 [3] = "ff0070dd", [4] = "ffa335ee", [5] = "ffff8000" }


----------------------------------------------------------------------
-- v0.3.1 total-value stacking (tester's ranking principle):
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


-- v0.4.0 session-length ranking (tester): effective value for the
-- chosen session = farm g/hr x farm minutes after travel+setup;
-- effective g/hr spreads that over the whole session incl. travel.
local travelMinCache = {}
local function TravelMinutes(farm)
  local curZone = (GetRealZoneText and Safe(GetRealZoneText))
                  or (GetZoneText and Safe(GetZoneText)) or "?"
  local _, _, hearthReady = HearthInfo()
  local knownN = 0
  if db and db.knownTaxi then
    for _ in pairs(db.knownTaxi) do knownN = knownN + 1 end
  end
  local key = farm.zone .. "|" .. curZone .. "|"
    .. tostring(hearthReady) .. "|" .. knownN
  local cached = travelMinCache[key]
  if cached ~= nil then return cached.mins, cached.fpUnknown end
  local plan = TravelPlan(farm, true)
  local mins = plan and plan.totalMin or 0
  local fpUnknown = plan and plan.fpUnknown or false
  travelMinCache[key] = { mins = mins, fpUnknown = fpUnknown }
  return mins, fpUnknown
end
local function EffectiveValue(farm)
  local value = FarmValue(farm)
  local sessionMin = (db and db.settings and db.settings.sessionMinutes) or 60
  local travel, travelFpUnknown = TravelMinutes(farm)
  local setup = farm.kind == "dungeon" and 3 or 2
  local farmMin = math.max(0, sessionMin - travel - setup)
  local netGold = value * farmMin / 60
  local effGph = sessionMin > 0 and netGold / (sessionMin / 60) or 0
  return effGph, {
    value = value, farmGph = value, effGph = effGph,
    sessionMin = sessionMin, travelMin = travel,
    setupMin = setup, farmMin = farmMin, netGold = netGold,
    travelFpUnknown = travelFpUnknown,
    travelHeavy = sessionMin > 0 and (travel / sessionMin) > 0.4,
  }
end

-- v1.2.4 column-header sorting: click a column header to sort,
-- click again to flip direction. Persisted per list.
FF.SORT_DEFAULTS = {
  farms = { key = "gph", dir = -1 },
  favorites = { key = "gph", dir = -1 },
  dunggold = { key = "gph", dir = -1 },
  quests = { key = "gold", dir = -1 },
  reps = { key = "rep", dir = 1 },
  profs = { key = "profit", dir = -1 },
}
FF.GetSort = function(list)
  local d = FF.SORT_DEFAULTS[list] or { key = "name", dir = 1 }
  local saved = db and db.settings and db.settings.sortModes
                and db.settings.sortModes[list]
  if type(saved) == "table" and saved.key then
    return { key = saved.key, dir = saved.dir == 1 and 1 or -1 }
  end
  return { key = d.key, dir = d.dir }
end
FF.ToggleSort = function(list, key, defaultDir)
  if not (db and db.settings) then return end
  db.settings.sortModes = db.settings.sortModes or {}
  local cur = FF.GetSort(list)
  if cur.key == key then
    db.settings.sortModes[list] = { key = key, dir = -cur.dir }
  else
    db.settings.sortModes[list] =
      { key = key, dir = defaultDir or -1 }
  end
end
-- Generic comparator: values via keyFn(a)/keyFn(b), nils last-ish
-- (treated as -inf numeric / "" string by callers), name tiebreak.
FF.SortBy = function(rows, sort, keyFn, nameFn)
  table.sort(rows, function(a, b)
    local av, bv = keyFn(a), keyFn(b)
    if av ~= bv then
      if sort.dir >= 0 then return av < bv end
      return av > bv
    end
    return (nameFn and nameFn(a) or "") < (nameFn and nameFn(b) or "")
  end)
end
FF.TravelColText = function(mins, fpUnknown)
  if mins and mins > 0 then
    return string.format("~%.0fm%s", mins, fpUnknown and "*" or "")
  end
  return "in zone"
end
-- Right-aligned tabular column text on a row header.
FF.AddColumnText = function(headerBtn, text, rightOffset, width, muted)
  local fs = headerBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  FF.StyleText(fs, 12, muted and FF.MUTED_RGB or FF.PARCH_RGB, true)
  fs:SetPoint("TOPRIGHT", -rightOffset, -7)
  fs:SetWidth(width or 64)
  fs:SetJustifyH("RIGHT"); fs:SetWordWrap(false)
  if fs.SetMaxLines then Safe(fs.SetMaxLines, fs, 1) end
  fs:SetText((muted and MUTED or PARCH) .. text .. "|r")
  return fs
end

local function FilteredFarms()
  local out = {}
  local data = {}
  for _, f in ipairs((ForeverFarmData and ForeverFarmData.farms) or {}) do
    -- old modeled mining entries superseded by computed routes
    -- (v1.2.2: Mount Hyjal now has sub-area routes too)
    if not (f.kind == "mining" and ForeverFarmRoutes) then
      data[#data + 1] = f
    end
  end
  for _, r in ipairs((ForeverFarmRoutes and ForeverFarmRoutes.routes) or {}) do
    data[#data + 1] = r
  end
  for _, f in ipairs((ForeverFarmClassFarms and ForeverFarmClassFarms.farms) or {}) do
    data[#data + 1] = f
  end
  for _, f in ipairs(FF.CustomFarms()) do  -- v1.2.6 recorded/imported
    data[#data + 1] = f
  end
  for _, f in ipairs(data) do
    if FF.ApplyRefinedRoute then FF.ApplyRefinedRoute(f) end
    local typeOk = filterKind == "all" or filterKind == "rotation"
      or (filterKind == "custom" and f.custom)
      or f.kind == filterKind
      or (filterKind == "skinning" and f.skin ~= nil)
    local kindOk = typeOk
      and (panelTab ~= "favorites" or FF.IsFavorite(f))
    local searchOk = searchText == "" or
      f.name:lower():find(searchText, 1, true) or
      f.zone:lower():find(searchText, 1, true) or
      (f.custom and ("custom " .. (f.customKind or "") .. " "
        .. (f.author or "") .. " " .. (f.notes or ""))
        :lower():find(searchText, 1, true))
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
    -- _value = at-farm g/hr (primary ranking + header, v1.2.3);
    -- _effValue = effective incl. travel for the chosen session
    -- length, shown labeled in the expanded row only.
    f._effValue, f._eff = EffectiveValue(f)
    f._value = f._eff.value
    f._travelMin = f._eff.travelMin or 0
  end
  -- Ranking key follows the toggle: at-farm g/hr by default,
  -- effective incl. travel when 'Include travel in g/hr' is on.
  local function rankKey(f)
    return FF.IncludeTravelGph() and (f._effValue or 0)
      or (f._value or 0)
  end
  local farmSort = FF.GetSort(panelTab == "favorites"
                              and "favorites" or "farms")
  local function farmCmp(a, b)
    local av, bv
    if farmSort.key == "name" then
      av, bv = a.name:lower(), b.name:lower()
    elseif farmSort.key == "travel" then
      av, bv = a._travelMin or 0, b._travelMin or 0
    else
      av, bv = rankKey(a), rankKey(b)
    end
    if av ~= bv then
      if farmSort.dir >= 0 then return av < bv end
      return av > bv
    end
    if rankKey(a) ~= rankKey(b) then return rankKey(a) > rankKey(b) end
    return a.name:lower() < b.name:lower()
  end
  table.sort(out, farmCmp)
  if filterKind == "rotation" and #out > 0 then
    -- Rotation trio: 3 varied farms (different zone + type) within
    -- ~15% of top stacked g/hr, shuffled by seed so sessions vary.
    local top = rankKey(out[1])
    local pool, rest = {}, {}
    for _, f in ipairs(out) do
      if rankKey(f) >= top * 0.85 then pool[#pool + 1] = f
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
    table.sort(trio, farmCmp)
    return trio
  end
  return out
end

local RefreshPanel  -- forward

-- v0.9.0 tab state: panelTab is the visible tab; filterKind stays
-- the list kind the row builders expect (farm type on Farms tab).
-- v1.2.0-dev favorites: starred farms persist in db.favorites
-- (farm name -> true) and get their own tab with live prices.
FF.IsFavorite = function(farm)
  return db and db.favorites and farm and db.favorites[farm.name]
    and true or false
end
FF.ToggleFavorite = function(farm)
  if not db or not farm then return end
  db.favorites = db.favorites or {}
  if db.favorites[farm.name] then db.favorites[farm.name] = nil
  else db.favorites[farm.name] = true end
  RefreshPanel()
end

local function SetPanelTab(tab)
  if tab == "quests" then tab = "dungeons" end  -- v1.2.0-dev rename
  local valid = { farms = true, favorites = true, dungeons = true,
                  reps = true, profs = true, settings = true }
  if not valid[tab] then tab = "farms" end
  panelTab = tab
  if db and db.settings then db.settings.panelTab = tab end
  if tab == "farms" or tab == "favorites" then filterKind = farmKind
  elseif tab == "settings" then filterKind = "settings"
  else filterKind = tab end
  if panel and panel:IsShown() then RefreshPanel() end
end




----------------------------------------------------------------------
-- v1.2.8 custom routes, multi-lap + markers: keep recording lap
-- after lap and the save builds an optimized consensus centerline
-- (node detours pruned); step markers (talk to NPC / slow fall /
-- flight / portal / note) ride along on map, minimap, nav arrow
-- and the FFROUTE2 share string (FFROUTE1 still imports).
-- v1.2.6 custom routes: record your own loop in game, save it to
-- SavedVariables, run it like a built-in route (line/minimap/nav/
-- HUD/star), and share it with friends as a copy/paste string.
-- Sharing is manual copy/paste only (ToS-safe, no automation, no
-- addon-to-addon comms). Imported strings are fully validated
-- (prefix, checksum, field lengths, kind whitelist, waypoint
-- count/coords) before anything is saved.
----------------------------------------------------------------------
FF.CUSTOM_KINDS = { mining = "Mining", herbalism = "Herbalism",
                    mob = "Mob", free = "Free" }
FF.customFarms = {}
FF.recording = nil
FF.pendingRoute = nil

-- v1.2.8 step markers: an instruction pinned to a spot on the
-- route (e.g. talk to the slow-fall NPC at the diving board).
FF.MARKER_TYPES = {
  npc      = { label = "Talk to NPC", letter = "!",
               verb = "Talk to", r = 1, g = 0.85, b = 0.2 },
  slowfall = { label = "Slow Fall", letter = "S",
               verb = "Get Slow Fall", r = 0.45, g = 0.85, b = 1 },
  flight   = { label = "Flight point", letter = "F",
               verb = "Flight point", r = 0.3, g = 0.95, b = 0.55 },
  portal   = { label = "Portal", letter = "P",
               verb = "Take portal", r = 0.75, g = 0.45, b = 1 },
  note     = { label = "Note", letter = "?",
               verb = "Note", r = 1, g = 0.55, b = 0.3 },
}
FF.MARKER_ORDER = { "npc", "slowfall", "flight", "portal", "note" }
FF.MarkerInstruction = function(m)
  local mt = FF.MARKER_TYPES[m and m.type] or FF.MARKER_TYPES.note
  local label = tostring((m and m.label) or "")
  if label ~= "" then return mt.verb .. ": " .. label end
  return mt.label
end
-- Validate/cap a marker list from recording, SavedVariables or an
-- imported string. Same type+label within ~50 yd dedupes (marker
-- dropped every lap collapses to one).
FF.NormalizeMarkers = function(list, mapID)
  local out = {}
  if type(list) ~= "table" then return out end
  local mw, mh = MapSizeYards(mapID)
  for _, m in ipairs(list) do
    if type(m) == "table" and FF.MARKER_TYPES[m.type]
       and type(m.x) == "number" and type(m.y) == "number"
       and m.x >= 0 and m.x <= 100 and m.y >= 0 and m.y <= 100 then
      local label = tostring(m.label or ""):sub(1, 60)
      local dup = false
      for _, o in ipairs(out) do
        if o.type == m.type and o.label == label then
          local dx, dy = (m.x - o.x) * mw / 100, (m.y - o.y) * mh / 100
          if dx * dx + dy * dy < 2500 then dup = true break end
        end
      end
      if not dup then
        out[#out + 1] = { x = math.floor(m.x * 100 + 0.5) / 100,
                          y = math.floor(m.y * 100 + 0.5) / 100,
                          type = m.type, label = label }
        if #out >= 50 then break end
      end
    end
  end
  return out
end
-- Nav-arrow text for the closest step marker: sub-line within
-- 220 yd, headline action within 55 yd. px,py are 0..1 map pos.
FF.MarkerNavText = function(dest, px, py)
  local mw, mh = MapSizeYards(dest.mapID)
  local best, bestD = nil, nil
  for _, m in ipairs(dest.markers or {}) do
    local dx, dy = (m.x / 100 - px) * mw, (m.y / 100 - py) * mh
    local d = math.sqrt(dx * dx + dy * dy)
    if not bestD or d < bestD then best, bestD = m, d end
  end
  if not best or bestD > 220 then return nil, nil end
  local instr = FF.MarkerInstruction(best)
  if bestD <= 55 then
    return instr .. " (here)", instr
  end
  return string.format("Marker %d yd: %s",
    math.floor(bestD + 0.5), instr), nil
end

-- Share-string codec: delta-encoded coords -> base64 + checksum.
FF.B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
FF.B64Enc = function(data)
  local out = {}
  for i = 1, #data, 3 do
    local a = data:byte(i)
    local b = data:byte(i + 1)
    local c = data:byte(i + 2)
    local n = a * 65536 + (b or 0) * 256 + (c or 0)
    out[#out + 1] = FF.B64:sub(math.floor(n / 262144) % 64 + 1,
                               math.floor(n / 262144) % 64 + 1)
    out[#out + 1] = FF.B64:sub(math.floor(n / 4096) % 64 + 1,
                               math.floor(n / 4096) % 64 + 1)
    out[#out + 1] = b and FF.B64:sub(math.floor(n / 64) % 64 + 1,
                                     math.floor(n / 64) % 64 + 1) or "="
    out[#out + 1] = c and FF.B64:sub(n % 64 + 1, n % 64 + 1) or "="
  end
  return table.concat(out)
end
FF.B64Dec = function(text)
  text = tostring(text or ""):gsub("[^%w%+%/%=]", "")
  if #text % 4 ~= 0 then return nil end
  local rev = {}
  for i = 1, 64 do rev[FF.B64:sub(i, i)] = i - 1 end
  local out = {}
  for i = 1, #text, 4 do
    local c1, c2, c3, c4 = text:sub(i, i), text:sub(i + 1, i + 1),
                           text:sub(i + 2, i + 2), text:sub(i + 3, i + 3)
    local v1, v2 = rev[c1], rev[c2]
    local v3 = c3 == "=" and 0 or rev[c3]
    local v4 = c4 == "=" and 0 or rev[c4]
    if v1 == nil or v2 == nil or v3 == nil or v4 == nil then
      return nil
    end
    local n = v1 * 262144 + v2 * 4096 + v3 * 64 + v4
    out[#out + 1] = string.char(math.floor(n / 65536) % 256)
    if c3 ~= "=" then
      out[#out + 1] = string.char(math.floor(n / 256) % 256)
    end
    if c4 ~= "=" then out[#out + 1] = string.char(n % 256) end
  end
  return table.concat(out)
end
FF.RouteChecksum = function(data)
  local sum = 0
  for i = 1, #data do sum = (sum + data:byte(i) * (i % 251 + 1)) % 10007 end
  return sum
end
FF.RouteEsc = function(s)
  return tostring(s or ""):gsub("%%", "%%25"):gsub("\n", "%%0A")
                           :gsub("\r", "%%0D")
end
FF.RouteUnesc = function(s)
  return tostring(s or ""):gsub("%%0D", "\r"):gsub("%%0A", "\n")
                           :gsub("%%25", "%%")
end
FF.EncodeCustomRoute = function(route)
  local pts, px, py = {}, 0, 0
  for i, p in ipairs(route.waypoints or {}) do
    local x = math.floor((p[1] or 0) * 100 + 0.5)
    local y = math.floor((p[2] or 0) * 100 + 0.5)
    if i == 1 then pts[#pts + 1] = x .. "," .. y
    else pts[#pts + 1] = (x - px) .. "," .. (y - py) end
    px, py = x, y
  end
  -- v1.2.8 markers field: type,x100,y100,label entries joined by
  -- ";", label escaped for the separators too.
  local mks = {}
  for _, m in ipairs(FF.NormalizeMarkers(route.markers, route.mapID)) do
    mks[#mks + 1] = m.type .. "," ..
      math.floor(m.x * 100 + 0.5) .. "," ..
      math.floor(m.y * 100 + 0.5) .. "," ..
      FF.RouteEsc(m.label):gsub(";", "%%3B"):gsub(",", "%%2C")
  end
  local payload = table.concat({
    "FFR2", FF.RouteEsc(route.name), FF.RouteEsc(route.zone),
    tostring(route.mapID or ""), route.kind or "free",
    FF.RouteEsc(route.author), FF.RouteEsc(route.notes),
    table.concat(pts, ";"), table.concat(mks, ";"),
    tostring(route.laps or "") }, "\n")
  return "FFROUTE2:" .. FF.B64Enc(payload) .. "."
         .. FF.RouteChecksum(payload)
end
-- v1.2.13 Discord sharing: import accepts a whole pasted
-- Discord message and extracts the FFROUTE string, ignoring the
-- route title, instructions, surrounding chat and code fences.
-- The payload/checksum format is unchanged (FFROUTE2, FFROUTE1
-- still imports), so old and new strings are interchangeable.
FF.ExtractRouteString = function(text)
  text = tostring(text or "")
  local startAt, _, ver = text:find("FFROUTE([12]):")
  if not startAt then return nil end
  local rest = text:sub(startAt + 9)  -- after "FFROUTE2:"
  -- Base64 body may be line-wrapped by Discord/a manual paste;
  -- stop at the checksum dot, then take only its digits so a
  -- closing code fence or following chat is left behind.
  local body, check = rest:match("^([%w%+%/%=%s]+)%.(%d+)")
  if not body then return nil end
  body = body:gsub("%s+", "")
  if body == "" then return nil end
  return "FFROUTE" .. ver .. ":" .. body .. "." .. check
end
FF.DiscordRouteText = function(route, shareString)
  local function clean(v)
    return tostring(v or ""):gsub("[%c`%*%_%~|]", " ")
      :gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
  end
  local kind = FF.CUSTOM_KINDS[route.kind] or clean(route.kind)
  local meta = { clean(route.zone), kind }
  if route.author and route.author ~= "" then
    meta[#meta + 1] = "by " .. clean(route.author)
  end
  local nPts = #(route.waypoints or {})
  meta[#meta + 1] = nPts .. (nPts == 1 and " waypoint" or " waypoints")
  local nMarks = #(route.markers or {})
  if nMarks > 0 then
    meta[#meta + 1] = nMarks .. (nMarks == 1 and " marker" or " markers")
  end
  if route.laps and route.laps > 1 then
    meta[#meta + 1] = route.laps .. " laps optimized"
  end
  return "**ForeverFarm route: " .. clean(route.name) .. "**\n"
    .. table.concat(meta, " \194\183 ") .. "\n"
    .. "Import in ForeverFarm: Farms > Import route "
    .. "(or /ffarm import), then paste this whole message.\n"
    .. "```text\n" .. shareString .. "\n```"
end
FF.DecodeCustomRoute = function(text)
  text = FF.ExtractRouteString(text) or ""
  local ver, body, check =
    text:match("^FFROUTE([12]):([%w%+%/%=]+)%.(%d+)$")
  if not body then
    return nil, "no ForeverFarm route code found (expected FFROUTE2:... in the pasted text)"
  end
  local payload = FF.B64Dec(body)
  if not payload then return nil, "route string is corrupted (base64)" end
  if FF.RouteChecksum(payload) ~= tonumber(check) then
    return nil, "route string checksum mismatch - copy the whole string"
  end
  local fields = {}
  for line in (payload .. "\n"):gmatch("(.-)\n") do
    fields[#fields + 1] = line
  end
  if fields[1] ~= "FFR" .. ver or #fields < 8 then
    return nil, "route string format not recognized"
  end
  local route = {
    name = FF.RouteUnesc(fields[2]):sub(1, 80),
    zone = FF.RouteUnesc(fields[3]):sub(1, 60),
    mapID = tonumber(fields[4]),
    kind = fields[5],
    author = FF.RouteUnesc(fields[6]):sub(1, 40),
    notes = FF.RouteUnesc(fields[7]):sub(1, 300),
    waypoints = {},
  }
  if route.name == "" or route.zone == "" then
    return nil, "route string is missing a name or zone"
  end
  if not FF.CUSTOM_KINDS[route.kind] then
    return nil, "route string has an unknown kind: " .. tostring(route.kind)
  end
  if route.mapID and (route.mapID < 1 or route.mapID > 10000) then
    route.mapID = nil
  end
  local px, py = 0, 0
  for pair in tostring(fields[8] or ""):gmatch("[^;]+") do
    local dx, dy = pair:match("^(%-?%d+),(%-?%d+)$")
    if not dx then return nil, "route string has bad coordinates" end
    px, py = px + tonumber(dx), py + tonumber(dy)
    local x, y = px / 100, py / 100
    if x < 0 or x > 100 or y < 0 or y > 100 then
      return nil, "route string has out-of-zone coordinates"
    end
    route.waypoints[#route.waypoints + 1] = { x, y }
    if #route.waypoints > 500 then
      return nil, "route string has too many waypoints (max 500)"
    end
  end
  if #route.waypoints < 2 then
    return nil, "route needs at least 2 waypoints"
  end
  -- v1.2.8 markers (field 9) + recorded laps (field 10); absent
  -- on FFROUTE1 strings, which import exactly as before.
  route.markers = {}
  if ver == "2" and fields[9] and fields[9] ~= "" then
    local raw = {}
    for entry in fields[9]:gmatch("[^;]+") do
      local mtype, mx, my, mlabel =
        entry:match("^(%a+),(%-?%d+),(%-?%d+),(.*)$")
      if not mtype or not FF.MARKER_TYPES[mtype] then
        return nil, "route string has a bad marker"
      end
      local x, y = tonumber(mx) / 100, tonumber(my) / 100
      if x < 0 or x > 100 or y < 0 or y > 100 then
        return nil, "route string has an out-of-zone marker"
      end
      raw[#raw + 1] = { type = mtype, x = x, y = y,
        label = FF.RouteUnesc(mlabel:gsub("%%2C", ",")
                                     :gsub("%%3B", ";")) }
      if #raw > 50 then
        return nil, "route string has too many markers (max 50)"
      end
    end
    route.markers = FF.NormalizeMarkers(raw, route.mapID)
  end
  local laps = ver == "2" and tonumber(fields[10]) or nil
  if laps and laps >= 1 and laps <= 99 then
    route.laps = math.floor(laps)
  end
  return route
end


----------------------------------------------------------------------
-- v1.2.17 data persistence: everything the user creates lives in
-- account SavedVariables (ForeverFarmDB, stored by the client in
-- WTF/Account/<account>/SavedVariables/ForeverFarm.lua) - NOT in
-- the Interface/AddOns/ForeverFarm folder. Replacing the addon
-- folder for an update therefore cannot touch custom routes,
-- favorites, settings, refined routes or sessions; the zip ships
-- no SavedVariables file to overwrite. On top of that: a versioned
-- schema with a pre-migration backup copy (db.backup), and a
-- Settings > Data export/import string (FFDATA1) so the whole set
-- can be backed up to a text file / moved to another account.
-- Import is parsed by a strict decoder (no loadstring), validated
-- and checksummed, and always backs up current data first.
----------------------------------------------------------------------
FF.DB_SCHEMA = 1
FF.DeepCopy = function(v, seen)
  if type(v) ~= "table" then return v end
  seen = seen or {}
  if seen[v] then return seen[v] end
  local out = {}
  seen[v] = out
  for k, val in pairs(v) do
    out[FF.DeepCopy(k, seen)] = FF.DeepCopy(val, seen)
  end
  return out
end
-- Snapshot of the whole db (minus the backup itself and the
-- macroOpts alias) kept in db.backup before any migration,
-- import, restore or reset, so nothing is ever one click from gone.
FF.MakeBackup = function(reason)
  if not db then return nil end
  local copy = {}
  for k, v in pairs(db) do
    if k ~= "backup" and k ~= "macroOpts" then
      copy[k] = FF.DeepCopy(v)
    end
  end
  db.backup = { reason = reason or "manual",
                schemaVersion = db.schemaVersion or 0,
                savedAt = (time and time()) or 0,
                data = copy }
  return db.backup
end
FF.SettingDefaults = { marker = true, pet = true, mark = false,
  combatLog = false, pins = true, routeNodes = false,
  hudSessionOnly = true, skinning = true,
  stackNodes = true, pinSize = "small",
  showOtherClasses = false, navArrow = true,
  sessionMinutes = 60, priceSource = "auto",
  useTomTom = false, navLock = false,
  navScale = 1, navArrowSize = "medium",
  navArrowColor = "green", navFacingTint = true,
  questMyLevel = false,
  questHideDone = true, profFreqMin = 0, profFilter = "All",
  profSource = "all",
  repSort = "closest", repQuestSort = "rep", repGold = true,
  panelTab = "farms", farmKind = "all",
  minimapButton = true, minimapAngle = 215,
  panelWidth = 560, panelHeight = 560, hudScale = 1,
  hudWidth = 320, hudHeight = 260,
  hudFont = "friz", hudFontSize = 12,
  hudTextColor = "parchment",
  dungeonView = "quests", dungeonPartySize = 1,
  hudMinimized = false, hudHidden = false,
  minimapRoute = true, routeColor = "white",
  routeColorChosen = false,
  routeThickness = 3.2, routeOpacity = 0.95,
  routeLearning = true,
  includeTravelGph = false,
  recordSmooth = true, recordSpacingYd = 40 }
FF.FillSettingDefaults = function()
  db.settings = type(db.settings) == "table" and db.settings or {}
  for k, v in pairs(FF.SettingDefaults) do
    if db.settings[k] == nil then db.settings[k] = v end
  end
  if db.settings.priceSource == "web"
     or db.settings.priceSource == "baked" then
    db.settings.priceSource = "auto"
  end
  -- v1.2.19: white is the new route-color default. Older builds
  -- saved the then-default "zygor" even when the user never opened
  -- Settings, so an unmarked zygor value is treated as untouched
  -- and migrated to white. Picking any preset now records
  -- routeColorChosen, and non-default legacy values could only
  -- have come from an explicit pick, so both are preserved.
  if db.settings.routeColorChosen ~= true then
    if db.settings.routeColor == nil
       or db.settings.routeColor == "zygor" then
      db.settings.routeColor = "white"
    elseif db.settings.routeColor ~= "white" then
      db.settings.routeColorChosen = true
    end
  end
  -- v1.2.20: sanitize route line appearance (custom RGB from the
  -- color wheel, thickness, opacity) so imported/restored or
  -- hand-edited settings can never break route drawing.
  db.settings.routeThickness = FF.ClampRouteValue(
    db.settings.routeThickness, 1, 8, 3.2)
  db.settings.routeOpacity = FF.ClampRouteValue(
    db.settings.routeOpacity, 0.1, 1, 0.95)
  local rcc = db.settings.routeCustomColor
  if type(rcc) == "table" then
    local r = FF.ClampRouteValue(rcc.r or rcc[1], 0, 1, nil)
    local g = FF.ClampRouteValue(rcc.g or rcc[2], 0, 1, nil)
    local b = FF.ClampRouteValue(rcc.b or rcc[3], 0, 1, nil)
    if r and g and b then
      db.settings.routeCustomColor = { r = r, g = g, b = b }
    else
      db.settings.routeCustomColor = nil
    end
  elseif rcc ~= nil then
    db.settings.routeCustomColor = nil
  end
  if db.settings.routeColor == "custom"
     and not db.settings.routeCustomColor then
    db.settings.routeColor = "white"
  elseif db.settings.routeColor ~= "custom"
     and not FF.ROUTE_COLORS[db.settings.routeColor] then
    db.settings.routeColor = "white"
  end
  db.macroOpts = db.settings  -- v0.1 compat alias
end
-- Schema migrations, run once at ADDON_LOADED. Existing data is
-- backed up first and never wiped: unknown/extra fields are kept,
-- wrong-typed fields are preserved under db._corrupt, and a db
-- from a NEWER schema (addon downgrade) is left untouched.
FF.MigrateDB = function()
  local fields = { "sessions", "mobNames", "settings", "favorites",
                   "customRoutes", "refinedRoutes",
                   "routeAutoRefine" }
  for _, f in ipairs(fields) do
    if db[f] ~= nil and type(db[f]) ~= "table" then
      db._corrupt = db._corrupt or {}
      db._corrupt[f] = db[f]
      db[f] = {}
    end
  end
  local from = tonumber(db.schemaVersion) or 0
  if from == FF.DB_SCHEMA then return end
  if from > FF.DB_SCHEMA then
    FF.MakeBackup("newer-schema")
    Print("Saved data is from a newer ForeverFarm (schema "
          .. from .. "); leaving it untouched, backup kept in "
          .. "Settings > Data.")
    return
  end
  local hadData = next(db) ~= nil
  if hadData then FF.MakeBackup("pre-migration") end
  -- 0 -> 1: stamp only. customRoutes/favorites/settings/
  -- refinedRoutes/sessions already live in SavedVariables and
  -- carry over exactly as saved.
  db.schemaVersion = FF.DB_SCHEMA
  if hadData then
    Print("Data kept across update: "
          .. #((db.customRoutes) or {}) .. " custom route(s), "
          .. "favorites/settings/refined routes preserved "
          .. "(pre-migration backup in Settings > Data).")
  end
end
-- Strict table serializer for the FFDATA1 export string.
-- Grammar: Z=nil B0/B1=bool N<num>; S<len>:<bytes> T<count>: k v...
FF.DataSerialize = function(v, out, depth)
  out = out or {}
  depth = depth or 0
  local t = type(v)
  if t == "nil" then out[#out + 1] = "Z"
  elseif t == "boolean" then out[#out + 1] = v and "B1" or "B0"
  elseif t == "number" then
    out[#out + 1] = "N" .. string.format("%.14g", v) .. ";"
  elseif t == "string" then
    out[#out + 1] = "S" .. #v .. ":" .. v
  elseif t == "table" and depth < 12 then
    local keys = {}
    for k in pairs(v) do
      if type(k) == "string" or type(k) == "number" then
        keys[#keys + 1] = k
      end
    end
    table.sort(keys, function(a, b)
      if type(a) ~= type(b) then return type(a) < type(b) end
      return a < b
    end)
    out[#out + 1] = "T" .. #keys .. ":"
    for _, k in ipairs(keys) do
      FF.DataSerialize(k, out, depth + 1)
      FF.DataSerialize(v[k], out, depth + 1)
    end
  else
    out[#out + 1] = "Z"  -- functions/userdata never persist
  end
  return table.concat(out)
end
FF.DataDeserialize = function(text)
  local pos, budget = 1, 400000
  local function parse(depth)
    if depth > 12 or pos > #text then error("bad data") end
    budget = budget - 1
    if budget < 0 then error("too much data") end
    local tag = text:sub(pos, pos); pos = pos + 1
    if tag == "Z" then return nil
    elseif tag == "B" then
      local b = text:sub(pos, pos); pos = pos + 1
      if b == "1" then return true
      elseif b == "0" then return false end
      error("bad bool")
    elseif tag == "N" then
      local stop = text:find(";", pos, true)
      if not stop or stop - pos > 32 then error("bad number") end
      local n = tonumber(text:sub(pos, stop - 1))
      if n == nil then error("bad number") end
      pos = stop + 1
      return n
    elseif tag == "S" then
      local colon = text:find(":", pos, true)
      if not colon or colon - pos > 10 then error("bad string") end
      local len = tonumber(text:sub(pos, colon - 1))
      if not len or len < 0 or len > 100000 then
        error("bad string length")
      end
      local s = text:sub(colon + 1, colon + len)
      if #s ~= len then error("short string") end
      pos = colon + len + 1
      return s
    elseif tag == "T" then
      local colon = text:find(":", pos, true)
      if not colon or colon - pos > 10 then error("bad table") end
      local count = tonumber(text:sub(pos, colon - 1))
      if not count or count < 0 or count > 100000 then
        error("bad table size")
      end
      pos = colon + 1
      local out = {}
      for _ = 1, count do
        local k = parse(depth + 1)
        local v = parse(depth + 1)
        if k ~= nil then out[k] = v end
      end
      return out
    end
    error("bad tag")
  end
  local ok, result = pcall(parse, 0)
  if not ok or pos ~= #text + 1 then return nil end
  return result
end
FF.DataCounts = function(data)
  local fav = 0
  for _ in pairs((data and data.favorites) or {}) do fav = fav + 1 end
  local refined = 0
  for _ in pairs((data and data.refinedRoutes) or {}) do
    refined = refined + 1
  end
  return #((data and data.customRoutes) or {}), fav, refined
end
FF.ExportAllData = function()
  local payload = FF.DataSerialize({
    format = "FFDATA", version = 1,
    schemaVersion = db.schemaVersion or FF.DB_SCHEMA,
    exportedAt = (time and time()) or 0,
    customRoutes = db.customRoutes or {},
    favorites = db.favorites or {},
    settings = db.settings or {},
    refinedRoutes = db.refinedRoutes or {},
    routeAutoRefine = db.routeAutoRefine or {},
  })
  return "FFDATA1:" .. FF.B64Enc(payload) .. "."
         .. FF.RouteChecksum(payload)
end
FF.DecodeAllData = function(text)
  text = tostring(text or "")
  local startAt = text:find("FFDATA1:", 1, true)
  if not startAt then
    return nil, "no FFDATA1: code found in the pasted text"
  end
  local body, check = text:sub(startAt + 8)
    :match("^([%w%+%/%=%s]+)%.(%d+)")
  if not body then return nil, "data string is incomplete" end
  body = body:gsub("%s+", "")
  if #body > 3000000 then return nil, "data string too large" end
  local payload = FF.B64Dec(body)
  if not payload then return nil, "data string is corrupted (base64)" end
  if FF.RouteChecksum(payload) ~= tonumber(check) then
    return nil, "data string checksum mismatch - copy the whole string"
  end
  local data = FF.DataDeserialize(payload)
  if type(data) ~= "table" or data.format ~= "FFDATA" then
    return nil, "data string format not recognized"
  end
  for _, f in ipairs({ "customRoutes", "favorites", "settings",
                       "refinedRoutes", "routeAutoRefine" }) do
    if data[f] ~= nil and type(data[f]) ~= "table" then
      return nil, "data string has a bad " .. f .. " field"
    end
    data[f] = data[f] or {}
  end
  if #data.customRoutes > 500 then
    return nil, "data string has too many custom routes"
  end
  for _, r in ipairs(data.customRoutes) do
    if type(r) ~= "table" or type(r.name) ~= "string"
       or type(r.zone) ~= "string"
       or type(r.waypoints) ~= "table"
       or #r.waypoints < 2 or #r.waypoints > 500
       or not FF.CUSTOM_KINDS[r.kind or "free"] then
      return nil, "data string has a bad custom route"
    end
  end
  return data
end
-- Replace the exported fields with imported/restored ones.
-- Always backs up current data first; sessions/character and
-- other SavedVariables fields are not touched by an import.
FF.ApplyDataImport = function(data, why)
  FF.MakeBackup(why or "pre-import")
  db.customRoutes = FF.DeepCopy(data.customRoutes or {})
  db.favorites = FF.DeepCopy(data.favorites or {})
  db.settings = FF.DeepCopy(data.settings or {})
  db.refinedRoutes = FF.DeepCopy(data.refinedRoutes or {})
  db.routeAutoRefine = FF.DeepCopy(data.routeAutoRefine or {})
  FF.FillSettingDefaults()
  FF.RebuildCustomFarms()
  if FF.ApplyHudStyle then pcall(FF.ApplyHudStyle) end
  if FF.ApplyNavArrowStyle then pcall(FF.ApplyNavArrowStyle) end
  if FF.ApplyRouteStyle then pcall(FF.ApplyRouteStyle) end
  if FF.SyncAllActiveRoutes then FF.SyncAllActiveRoutes() end
  RefreshPanel(); UpdateHUD()
  local routes, fav, refined = FF.DataCounts(db)
  Print("Data restored: " .. routes .. " custom route(s), "
        .. fav .. " favorite(s), " .. refined
        .. " refined route(s), settings applied. Previous data "
        .. "kept as backup (Settings > Data > Restore backup).")
end
FF.RestoreBackup = function()
  local backup = db and db.backup
  if not backup or type(backup.data) ~= "table" then
    Print("No backup saved yet.")
    return
  end
  local keep = backup
  local data = FF.DeepCopy(backup.data)
  for k in pairs(db) do db[k] = nil end
  for k, v in pairs(data) do db[k] = v end
  db.backup = keep
  db.sessions = db.sessions or {}
  db.mobNames = db.mobNames or {}
  db.favorites = db.favorites or {}
  db.customRoutes = db.customRoutes or {}
  db.refinedRoutes = db.refinedRoutes or {}
  db.routeAutoRefine = db.routeAutoRefine or {}
  FF.FillSettingDefaults()
  FF.RebuildCustomFarms()
  if FF.ApplyHudStyle then pcall(FF.ApplyHudStyle) end
  if FF.ApplyNavArrowStyle then pcall(FF.ApplyNavArrowStyle) end
  if FF.ApplyRouteStyle then pcall(FF.ApplyRouteStyle) end
  if FF.SyncAllActiveRoutes then FF.SyncAllActiveRoutes() end
  RefreshPanel(); UpdateHUD()
  local routes, fav, refined = FF.DataCounts(db)
  Print("Backup restored (" .. tostring(keep.reason) .. "): "
        .. routes .. " custom route(s), " .. fav
        .. " favorite(s), " .. refined .. " refined route(s).")
end
FF.ResetData = function(kind)
  FF.MakeBackup("pre-reset-" .. tostring(kind))
  if kind == "settings" or kind == "all" then
    db.settings = {}
    FF.FillSettingDefaults()
  end
  if kind == "favorites" or kind == "all" then
    db.favorites = {}
    db.refinedRoutes = {}
    db.routeAutoRefine = {}
  end
  if kind == "custom" or kind == "all" then
    db.customRoutes = {}
    FF.RebuildCustomFarms()
  end
  if kind == "all" then
    db.sessions = {}
    db.mobNames = {}
    db.currentMob = nil
  end
  if FF.ApplyHudStyle then pcall(FF.ApplyHudStyle) end
  if FF.SyncAllActiveRoutes then FF.SyncAllActiveRoutes() end
  RefreshPanel(); UpdateHUD()
  Print("Reset done (" .. tostring(kind)
        .. "). Previous data kept as backup - Settings > Data "
        .. "> Restore backup undoes it.")
end

-- Light Douglas-Peucker smoothing in yard space (recorded paths
-- wiggle with every strafe). Endpoints always kept.
FF.SmoothPoints = function(points, mapID, epsYd)
  if not points or #points < 3 then return points end
  local mw, mh = MapSizeYards(mapID)
  local pts = {}
  for _, p in ipairs(points) do
    local last = pts[#pts]
    if not last then pts[#pts + 1] = p
    else
      local dx, dy = (p[1] - last[1]) * mw / 100,
                     (p[2] - last[2]) * mh / 100
      if dx * dx + dy * dy >= 100 then pts[#pts + 1] = p end
    end
  end
  if #pts < 3 then return pts end
  local keep = { [1] = true, [#pts] = true }
  local stack = { { 1, #pts } }
  local eps = epsYd or 15
  while #stack > 0 do
    local seg = table.remove(stack)
    local a, b = pts[seg[1]], pts[seg[2]]
    local ax, ay = a[1] * mw / 100, a[2] * mh / 100
    local bx, by = b[1] * mw / 100, b[2] * mh / 100
    local len = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
    local best, bestD = nil, eps
    for i = seg[1] + 1, seg[2] - 1 do
      local px, py = pts[i][1] * mw / 100, pts[i][2] * mh / 100
      local d
      if len < 0.01 then
        d = math.sqrt((px - ax) ^ 2 + (py - ay) ^ 2)
      else
        d = math.abs((by - ay) * px - (bx - ax) * py
                     + bx * ay - by * ax) / len
      end
      if d > bestD then best, bestD = i, d end
    end
    if best then
      keep[best] = true
      stack[#stack + 1] = { seg[1], best }
      stack[#stack + 1] = { best, seg[2] }
    end
  end
  local out = {}
  for i, p in ipairs(pts) do
    if keep[i] then out[#out + 1] = p end
  end
  return out
end

-- v1.2.8 multi-lap optimization. Riding the loop more than once
-- while recording gives consensus data: the shortest lap is the
-- spine (node detours only ever add length), every other lap's
-- points vote on where the centerline sits, and points far from
-- the spine (offshoots to grab a node) are pruned instead of
-- becoming part of the route. A detour ridden on EVERY lap is
-- consensus and stays. Single lap returns unchanged.
FF.PathLengthYd = function(points, mapID, closed)
  local mw, mh = MapSizeYards(mapID)
  local total, n = 0, #(points or {})
  local last = closed and n or n - 1
  for i = 1, last do
    local a, b = points[i], points[i % n + 1]
    local dx, dy = (b[1] - a[1]) * mw / 100, (b[2] - a[2]) * mh / 100
    total = total + math.sqrt(dx * dx + dy * dy)
  end
  return total
end
FF.DistToPathYd = function(x, y, path, mapID)
  local mw, mh = MapSizeYards(mapID)
  local px, py = x * mw / 100, y * mh / 100
  local best = math.huge
  for i = 1, #path do
    local a, b = path[i], path[i % #path + 1]
    local ax, ay = a[1] * mw / 100, a[2] * mh / 100
    local bx, by = b[1] * mw / 100, b[2] * mh / 100
    local dx, dy = bx - ax, by - ay
    local len2 = dx * dx + dy * dy
    local t = 0
    if len2 > 0 then
      t = ((px - ax) * dx + (py - ay) * dy) / len2
      if t < 0 then t = 0 elseif t > 1 then t = 1 end
    end
    local ex, ey = px - (ax + t * dx), py - (ay + t * dy)
    local d = ex * ex + ey * ey
    if d < best then best = d end
  end
  return math.sqrt(best)
end
-- Resample a closed lap to n points evenly spaced by arc length,
-- starting at its first point.
FF.ResampleClosed = function(points, mapID, n)
  local mw, mh = MapSizeYards(mapID)
  local total = FF.PathLengthYd(points, mapID, true)
  if total <= 0 or #points < 2 then return points end
  local step, out, acc, seg = total / n, {}, 0, 1
  local a = points[1]
  local b = points[2 % #points + 1]
  local segLen = 0
  local function segDist(u, v)
    local dx, dy = (v[1] - u[1]) * mw / 100, (v[2] - u[2]) * mh / 100
    return math.sqrt(dx * dx + dy * dy)
  end
  segLen = segDist(a, b)
  for i = 0, n - 1 do
    local target = i * step
    while acc + segLen < target and seg <= #points do
      acc = acc + segLen
      seg = seg + 1
      a = points[(seg - 1) % #points + 1]
      b = points[seg % #points + 1]
      segLen = segDist(a, b)
    end
    local t = segLen > 0 and (target - acc) / segLen or 0
    if t < 0 then t = 0 elseif t > 1 then t = 1 end
    out[#out + 1] = { a[1] + (b[1] - a[1]) * t,
                      a[2] + (b[2] - a[2]) * t }
  end
  return out
end
-- laps: array of point arrays. Returns optimized points + stats
-- { laps, recorded, pruned, kept } (kept = recorded - pruned).
FF.OptimizeLaps = function(laps, mapID)
  local clean = {}
  for _, lap in ipairs(laps or {}) do
    if type(lap) == "table" and #lap >= 3 then
      clean[#clean + 1] = lap
    end
  end
  local recorded = 0
  for _, lap in ipairs(clean) do recorded = recorded + #lap end
  if #clean < 2 then
    return (clean[1] or (laps and laps[1]) or {}),
      { laps = #clean, recorded = recorded, pruned = 0,
        kept = recorded }
  end
  local mw, mh = MapSizeYards(mapID)
  -- Spine = shortest lap; detours add length, never remove it.
  local spine, spineLen = clean[1], math.huge
  for _, lap in ipairs(clean) do
    local len = FF.PathLengthYd(lap, mapID, true)
    if len < spineLen then spine, spineLen = lap, len end
  end
  local n = math.floor(spineLen / 40 + 0.5)
  if n < 16 then n = 16 elseif n > 250 then n = 250 end
  local samples = FF.ResampleClosed(spine, mapID, n)
  local consensusYd = 90  -- tracking range: inside = same road
  local out = {}
  for _, sp in ipairs(samples) do
    -- Each lap votes with its nearest point, if it rode this
    -- stretch at all (within consensus range of the spine).
    local votes = { sp }
    for _, lap in ipairs(clean) do
      if lap ~= spine then
        local bestP, bestD = nil, nil
        for _, pt in ipairs(lap) do
          local dx, dy = (pt[1] - sp[1]) * mw / 100,
                         (pt[2] - sp[2]) * mh / 100
          local d = dx * dx + dy * dy
          if not bestD or d < bestD then bestP, bestD = pt, d end
        end
        if bestP and bestD <= consensusYd * consensusYd then
          votes[#votes + 1] = bestP
        end
      end
    end
    local xs, ys = {}, {}
    for _, v in ipairs(votes) do
      xs[#xs + 1] = v[1]; ys[#ys + 1] = v[2]
    end
    table.sort(xs); table.sort(ys)
    local mid = math.floor((#xs + 1) / 2)
    out[#out + 1] = { xs[mid], ys[mid] }
  end
  -- One light circular smoothing pass over the centerline.
  local smooth = {}
  for i = 1, #out do
    local prev = out[(i - 2) % #out + 1]
    local cur = out[i]
    local nxt = out[i % #out + 1]
    smooth[i] = { math.floor((prev[1] + cur[1] * 2 + nxt[1]) / 4
                    * 100 + 0.5) / 100,
                  math.floor((prev[2] + cur[2] * 2 + nxt[2]) / 4
                    * 100 + 0.5) / 100 }
  end
  local pruned = 0
  for _, lap in ipairs(clean) do
    for _, pt in ipairs(lap) do
      if FF.DistToPathYd(pt[1], pt[2], smooth, mapID) > consensusYd then
        pruned = pruned + 1
      end
    end
  end
  return smooth, { laps = #clean, recorded = recorded,
                   pruned = pruned, kept = recorded - pruned }
end

----------------------------------------------------------------------
-- v1.2.10 route learning: while running any pre-made route
-- session (built-in, sub-area or custom), track the path actually
-- ridden. On lap complete / Stop, if the ridden path consistently
-- deviates from the stored line, SUGGEST a refinement - never
-- apply silently. Suggestion dialog previews old (faded) vs new
-- (route color) on the world map; Accept persists a refined
-- override in SavedVariables (db.refinedRoutes) that replaces the
-- built-in line everywhere, Reject discards, and "accept all
-- future for this route" opts that route into auto-accept.
-- Merge is consensus like multi-lap recording: one-off detours to
-- nodes (>90 yd off line, seen once) are pruned; a deviation
-- ridden repeatedly (or a consistent terrain correction within
-- tracking range) is adopted. Reset in the expanded row restores
-- the original line. Settings > Route learning toggles tracking.
----------------------------------------------------------------------
FF.RouteKey = function(farm)
  if not farm or not farm.name then return nil end
  if farm.custom and farm.customId then
    return "custom:" .. farm.customId
  end
  return "route:" .. farm.name
end
FF.RefinedEntry = function(farm)
  local key = FF.RouteKey(farm)
  if not key or not db or not db.refinedRoutes then return nil end
  local e = db.refinedRoutes[key]
  if type(e) == "table" and type(e.path) == "table"
     and #e.path >= 3 then return e end
  return nil
end
-- Apply persisted refined override to a farm table (idempotent;
-- original line kept on the farm for Reset/preview).
FF.ApplyRefinedRoute = function(farm)
  if not farm or not farm.waypoints then return farm end
  if not farm._origWaypoints then
    farm._origWaypoints = farm.waypoints
    farm._origPath = farm.path
  end
  local e = FF.RefinedEntry(farm)
  if e then
    farm.waypoints = e.waypoints or e.path
    farm.path = e.path
    farm.refinedRuns = e.runs or 0
    farm.refinedManual = e.manual and true or nil
  else
    farm.waypoints = farm._origWaypoints
    farm.path = farm._origPath
    farm.refinedRuns = nil
    farm.refinedManual = nil
  end
  return farm
end
FF.RefinedLabel = function(farm)
  if farm.refinedRuns and farm.refinedRuns > 0 then
    return "learned from " .. farm.refinedRuns .. " accepted run(s)"
      .. (farm.refinedManual and " + manual edits" or "")
  end
  return "manually edited waypoints"
end
FF.ResetRefinedRoute = function(farm)
  local key = FF.RouteKey(farm)
  if not key or not db then return false end
  if db.refinedRoutes then db.refinedRoutes[key] = nil end
  if db.routeAutoRefine then db.routeAutoRefine[key] = nil end
  FF.ApplyRefinedRoute(farm)
  local canonical = farm
  if farm.custom then
    FF.RebuildCustomFarms()
    for _, cf in ipairs(FF.CustomFarms()) do
      if cf.customId == farm.customId then canonical = cf break end
    end
    FF.ApplyRefinedRoute(canonical)
  end
  Print("Route reset to original: " .. farm.name)
  -- Minimap/nav captured the refined table; push the original
  -- line back into them immediately (v1.2.21).
  FF.SyncActiveRoute(canonical, nil, nil, { redrawMap = true })
  RefreshPanel()
  return true
end

-- Begin tracking for a route session (called from StartSession).
FF.BeginRouteTracking = function(farm)
  if not session or type(farm) ~= "table" then return end
  if db and db.settings and db.settings.routeLearning == false then
    return
  end
  if not farm.waypoints or #farm.waypoints < 3 then return end
  FF.ApplyRefinedRoute(farm)
  local baseline = farm.path or farm.waypoints
  if not baseline or #baseline < 3 then return end
  session.routeTrack = {
    key = FF.RouteKey(farm), name = farm.name, zone = farm.zone,
    mapID = farm.mapID or farm._mapID, customId = farm.customId,
    baseline = baseline, points = {}, laps = {},
    lapDist = 0, maxFromStart = 0, totalPoints = 0,
    lapStartedAt = (GetTime and GetTime()) or 0,
    offered = false, farmRef = farm,
  }
end

-- Sample the ridden path (pinWatcher ticker, 2x/sec; a point
-- drops every ~35 yd while farming in the route zone).
FF.TrackRoutePoint = function()
  local tr = session and session.routeTrack
  if not tr or session.phase ~= "farming" or FF.corpseRun then return end
  local zone, mapID, x, y = FF.PlayerZonePos()
  if not x then return end
  if not tr.mapID then tr.mapID = mapID end
  if mapID ~= tr.mapID then return end
  -- Far off the line = vendor trip / corpse run / detour to
  -- another area: pause sampling instead of learning it.
  if FF.DistToPathYd(x, y, tr.baseline, tr.mapID) > 300 then
    tr._gap = true
    return
  end
  local mw, mh = MapSizeYards(tr.mapID)
  local last = tr.points[#tr.points]
  local step = math.huge
  if last then
    local dx, dy = (x - last[1]) * mw / 100, (y - last[2]) * mh / 100
    step = math.sqrt(dx * dx + dy * dy)
    if step < 35 then return end
    if step > 300 then tr._gap = true return end  -- teleport/flight
  end
  if tr.totalPoints >= 2000 then return end
  -- Lap detection, same thresholds as custom-route recording.
  local startPt = tr.points[1]
  if startPt and not tr._gap then
    local dx, dy = (x - startPt[1]) * mw / 100,
                   (y - startPt[2]) * mh / 100
    local fromStart = math.sqrt(dx * dx + dy * dy)
    if fromStart > (tr.maxFromStart or 0) then
      tr.maxFromStart = fromStart
    end
    local now = (GetTime and GetTime()) or 0
    if #tr.points >= 8 and (tr.lapDist or 0) >= 700
       and (tr.maxFromStart or 0) >= 250 and fromStart <= 70
       and now - (tr.lapStartedAt or 0) >= 60 then
      tr.laps[#tr.laps + 1] = tr.points
      tr.points = { { math.floor(x * 100 + 0.5) / 100,
                      math.floor(y * 100 + 0.5) / 100 } }
      tr.lapDist, tr.maxFromStart, tr.lapStartedAt = 0, 0, now
      tr.totalPoints = tr.totalPoints + 1
      Print("Route lap " .. #tr.laps .. " complete (" .. tr.name
            .. ") - path tracked for refinement.")
      if not tr.offered then
        tr.offered = true
        FF.OfferRouteRefinement(tr, "lap")
      end
      return
    end
  end
  tr._gap = false
  if step ~= math.huge then tr.lapDist = (tr.lapDist or 0) + step end
  tr.points[#tr.points + 1] =
    { math.floor(x * 100 + 0.5) / 100, math.floor(y * 100 + 0.5) / 100 }
  tr.totalPoints = tr.totalPoints + 1
end

-- Consensus merge: baseline samples move toward where laps were
-- actually ridden. Returns newPath, stats or nil if the ridden
-- path matches the stored line (nothing worth suggesting).
FF.MergeRefinement = function(baseline, laps, mapID, priorRuns)
  local clean = {}
  for _, lap in ipairs(laps or {}) do
    if type(lap) == "table" and #lap >= 8 then
      clean[#clean + 1] = lap
    end
  end
  if #clean == 0 or not baseline or #baseline < 3 then return nil end
  local mw, mh = MapSizeYards(mapID)
  local baseLen = FF.PathLengthYd(baseline, mapID, true)
  local n = math.floor(baseLen / 40 + 0.5)
  if n < 16 then n = 16 elseif n > 250 then n = 250 end
  local samples = FF.ResampleClosed(baseline, mapID, n)
  -- Adoption strength: repeated laps convince more; a route
  -- already refined from many runs moves less per new run.
  local factor = #clean >= 2 and 0.85 or 0.65
  if (priorRuns or 0) >= 2 and #clean < 2 then factor = 0.5 end
  local out, changed, stretches, inStretch = {}, 0, 0, false
  local maxMove, detourPts = 0, 0
  for si, sp in ipairs(samples) do
    -- Baseline tangent (yard space): only the LATERAL part of a
    -- vote moves the line; along-track offset is just where the
    -- rider happened to sample, not a terrain correction.
    local prevS = samples[(si - 2) % #samples + 1]
    local nextS = samples[si % #samples + 1]
    local txv = (nextS[1] - prevS[1]) * mw / 100
    local tyv = (nextS[2] - prevS[2]) * mh / 100
    local tlen = math.sqrt(txv * txv + tyv * tyv)
    if tlen > 0 then txv, tyv = txv / tlen, tyv / tlen end
    local votes, farVotes = {}, 0
    for _, lap in ipairs(clean) do
      -- Vote = nearest point ON the ridden polyline (segment
      -- projection), so along-track point spacing never reads
      -- as a lateral deviation.
      local bestP, bestD = nil, nil
      for i = 1, #lap do
        local a, b = lap[i], lap[i % #lap + 1]
        local ax, ay = a[1] * mw / 100, a[2] * mh / 100
        local bx, by = b[1] * mw / 100, b[2] * mh / 100
        local px, py = sp[1] * mw / 100, sp[2] * mh / 100
        local dx, dy = bx - ax, by - ay
        local len2 = dx * dx + dy * dy
        local t = 0
        if len2 > 0 then
          t = ((px - ax) * dx + (py - ay) * dy) / len2
          if t < 0 then t = 0 elseif t > 1 then t = 1 end
        end
        local ex, ey = px - (ax + t * dx), py - (ay + t * dy)
        local d = ex * ex + ey * ey
        if not bestD or d < bestD then
          bestD = d
          bestP = { (ax + t * dx) * 100 / mw,
                    (ay + t * dy) * 100 / mh }
        end
      end
      if bestP then
        local d = math.sqrt(bestD)
        if d <= 90 then
          votes[#votes + 1] = bestP
        elseif d <= 170 then
          farVotes = farVotes + 1
          votes[#votes + 1] = bestP  -- kept only if repeated
        end
      end
    end
    -- Far votes = node detours: pruned unless ridden on 2+ laps.
    if farVotes > 0 and farVotes < 2 then
      local kept = {}
      for _, v in ipairs(votes) do
        local dx, dy = (v[1] - sp[1]) * mw / 100,
                       (v[2] - sp[2]) * mh / 100
        if math.sqrt(dx * dx + dy * dy) <= 90 then
          kept[#kept + 1] = v
        else
          detourPts = detourPts + 1
        end
      end
      votes = kept
    end
    local nx, ny = sp[1], sp[2]
    if #votes >= math.ceil(#clean / 2) then
      local xs, ys = {}, {}
      for _, v in ipairs(votes) do
        xs[#xs + 1] = v[1]; ys[#ys + 1] = v[2]
      end
      table.sort(xs); table.sort(ys)
      local mid = math.floor((#xs + 1) / 2)
      local tx, ty = xs[mid], ys[mid]
      local dx, dy = (tx - sp[1]) * mw / 100, (ty - sp[2]) * mh / 100
      local along = dx * txv + dy * tyv
      local lx, ly = dx - along * txv, dy - along * tyv
      local offset = math.sqrt(lx * lx + ly * ly)
      if offset > 25 then  -- consistent deviation worth adopting
        nx = sp[1] + lx * factor * 100 / mw
        ny = sp[2] + ly * factor * 100 / mh
        local mx, my = (nx - sp[1]) * mw / 100, (ny - sp[2]) * mh / 100
        local move = math.sqrt(mx * mx + my * my)
        if move > maxMove then maxMove = move end
        changed = changed + 1
        if not inStretch then stretches = stretches + 1 end
        inStretch = true
      else
        inStretch = false
      end
    else
      inStretch = false
    end
    out[#out + 1] = { math.floor(nx * 100 + 0.5) / 100,
                      math.floor(ny * 100 + 0.5) / 100 }
  end
  if changed < 3 or maxMove < 20 then return nil end
  -- Light circular smoothing, same as multi-lap optimizer.
  local smooth = {}
  for i = 1, #out do
    local prev = out[(i - 2) % #out + 1]
    local cur = out[i]
    local nxt = out[i % #out + 1]
    smooth[i] = { math.floor((prev[1] + cur[1] * 2 + nxt[1]) / 4
                    * 100 + 0.5) / 100,
                  math.floor((prev[2] + cur[2] * 2 + nxt[2]) / 4
                    * 100 + 0.5) / 100 }
  end
  return smooth, { changed = changed, stretches = stretches,
                   maxMove = math.floor(maxMove + 0.5),
                   laps = #clean, detourPts = detourPts }
end

-- Persist an accepted refinement; applies everywhere the route
-- is drawn/navigated. Runs = accepted refinements for this route.
FF.AcceptRefinement = function(tr, newPath, stats, autoFuture)
  if not db or not tr or not newPath then return false end
  db.refinedRoutes = db.refinedRoutes or {}
  db.routeAutoRefine = db.routeAutoRefine or {}
  local prev = db.refinedRoutes[tr.key]
  local wps
  if stats and stats.waypoints and #stats.waypoints >= 3 then
    -- Manual edit / Add waypoint: keep the exact numbered points.
    -- Smoothing here could silently drop the point just added.
    wps = {}
    for _, pt in ipairs(stats.waypoints) do
      wps[#wps + 1] = { pt[1], pt[2] }
    end
  else
    wps = FF.SmoothPoints(newPath, tr.mapID, 30)
    if not wps or #wps < 3 then wps = newPath end
  end
  db.refinedRoutes[tr.key] = {
    name = tr.name, zone = tr.zone, mapID = tr.mapID,
    customId = tr.customId, path = newPath, waypoints = wps,
    runs = ((prev and prev.runs) or 0)
      + ((stats and stats.manual) and 0 or 1),
    manual = (stats and stats.manual) and true
      or (prev and prev.manual) or nil,
    lapsTotal = ((prev and prev.lapsTotal) or 0)
      + ((stats and stats.laps) or 1),
    updatedAt = time and time() or nil,
  }
  if autoFuture then db.routeAutoRefine[tr.key] = true end
  if tr.farmRef then FF.ApplyRefinedRoute(tr.farmRef) end
  local canonical = tr.farmRef
  if tr.customId then
    FF.RebuildCustomFarms()
    for _, cf in ipairs(FF.CustomFarms()) do
      if cf.customId == tr.customId then canonical = cf break end
    end
    if canonical then FF.ApplyRefinedRoute(canonical) end
  end
  -- v1.2.21: minimap/nav held the pre-edit path table. Push the
  -- accepted line into every active destination right now.
  if canonical then
    FF.SyncActiveRoute(canonical, nil, nil, { redrawMap = true })
  end
  Print("Route refined: " .. tr.name .. " ("
        .. FF.RefinedLabel({ refinedRuns =
             db.refinedRoutes[tr.key].runs,
             refinedManual = db.refinedRoutes[tr.key].manual })
        .. "; Reset in the expanded row restores "
        .. "the original line).")
  RefreshPanel()
  return true
end

-- Old-line preview overlay (faded) drawn over the new line.
FF.previewFrames = {}
FF.HideRefinePreview = function()
  FF.previewOldPath = nil
  for _, f in ipairs(FF.previewFrames) do f:Hide() end
end
FF.DrawRefinePreview = function(canvas, w, h)
  if not FF.previewOldPath or not canvas then return end
  local _, _, routeThick, routeOpacity = FF.RouteStyle()
  local path = FF.previewOldPath
  local atan2 = math.atan2 or math.atan
  local idx = 0
  for i = 1, #path do
    local a, b = path[i], path[i % #path + 1]
    local dx = ((b[1] - a[1]) / 100) * w
    local dy = -((b[2] - a[2]) / 100) * h
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 1 then
      idx = idx + 1
      local f = FF.previewFrames[idx]
      if not f then
        f = CreateFrame("Frame", nil, UIParent)
        local bar = f:CreateTexture(nil, "ARTWORK")
        bar:SetAllPoints()
        bar:SetTexture("Interface\\Buttons\\WHITE8X8")
        f.bar = bar
        FF.previewFrames[idx] = f
      end
      f:SetParent(canvas)
      f:SetFrameStrata("HIGH")
      local lvl = (canvas.GetFrameLevel and canvas:GetFrameLevel() or 1)
      f:SetFrameLevel(lvl + 99)  -- under the new line (+100)
      f:SetScale(1)
      f:SetSize(len, math.max(1, routeThick * 0.65))
      f:ClearAllPoints()
      f:SetPoint("CENTER", canvas, "TOPLEFT",
        ((a[1] + b[1]) / 200) * w, -((a[2] + b[2]) / 200) * h)
      f.bar:ClearAllPoints(); f.bar:SetAllPoints()
      -- faded parchment-grey: the OLD line
      f.bar:SetVertexColor(0.85, 0.80, 0.70, routeOpacity * 0.37)
      if f.bar.SetRotation and atan2 then
        Safe(f.bar.SetRotation, f.bar, atan2(-dy, dx))
      end
      f.bar:Show()
      f:Show()
    end
  end
  for i = idx + 1, #FF.previewFrames do FF.previewFrames[i]:Hide() end
end

-- Evaluate tracked laps; suggest (or auto-accept if opted in).
FF.OfferRouteRefinement = function(tr, when)
  if not tr or not db then return end
  if db.settings and db.settings.routeLearning == false then return end
  local laps = {}
  for _, lap in ipairs(tr.laps or {}) do laps[#laps + 1] = lap end
  if #tr.points >= 8 then
    -- Partial lap counts only if it covered most of the loop.
    local baseLen = FF.PathLengthYd(tr.baseline, tr.mapID, true)
    local partLen = FF.PathLengthYd(tr.points, tr.mapID, false)
    if #laps == 0 and partLen >= math.max(700, baseLen * 0.6) then
      laps[#laps + 1] = tr.points
    elseif #laps > 0 and partLen >= baseLen * 0.7 then
      laps[#laps + 1] = tr.points
    end
  end
  if #laps == 0 then return end
  local prev = db.refinedRoutes and db.refinedRoutes[tr.key]
  local newPath, stats = FF.MergeRefinement(tr.baseline, laps,
                                            tr.mapID,
                                            prev and prev.runs)
  if not newPath then
    if when == "stop" then
      Print("Route learning: " .. tr.name
            .. " - ridden path matches the stored line, "
            .. "no refinement suggested.")
    end
    return
  end
  if db.routeAutoRefine and db.routeAutoRefine[tr.key] then
    FF.AcceptRefinement(tr, newPath, stats, true)
    Print("  (auto-accepted: 'accept all future' is on for "
          .. "this route; Reset in the expanded row undoes it.)")
    return
  end
  FF.ShowRefineDialog(tr, newPath, stats)
end

FF.ShowRefineDialog = function(tr, newPath, stats)
  local f = FF.MakeDialog("refineDialog", "Refine route?", 460, 300)
  if not f.body then
    f.body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    FF.StyleText(f.body, 12, FF.PARCH_RGB)
    f.body:SetPoint("TOPLEFT", 16, -52)
    f.body:SetPoint("TOPRIGHT", -16, -52)
    f.body:SetJustifyH("LEFT"); f.body:SetWordWrap(true)
    f.autoCheck = CreateFrame("CheckButton", nil, f,
                              "UICheckButtonTemplate")
    f.autoCheck:SetSize(22, 22)
    f.autoCheck:SetPoint("TOPLEFT", 16, -176)
    local al = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    FF.StyleText(al, 12, FF.PARCH_RGB)
    al:SetPoint("LEFT", f.autoCheck, "RIGHT", 0, 0)
    al:SetText(PARCH .. "Accept all future refinements for this route|r")
    f.acceptBtn = GoldButton(f, "Accept", 110, 24)
    f.acceptBtn:SetPoint("BOTTOMLEFT", 16, 14)
    f.rejectBtn = GoldButton(f, "Reject", 110, 24)
    f.rejectBtn:SetPoint("LEFT", f.acceptBtn, "RIGHT", 8, 0)
    f.previewBtn = GoldButton(f, "Preview on map", 150, 24)
    f.previewBtn:SetPoint("LEFT", f.rejectBtn, "RIGHT", 8, 0)
  end
  f._tr, f._newPath, f._stats = tr, newPath, stats
  f.autoCheck:SetChecked(false)
  f.titleText:SetText(GOLD .. "Refine route from this run?|r")
  f.body:SetText(PARCH .. tr.name .. "|r\n"
    .. MUTED .. "Your ridden path consistently deviates from the "
    .. "stored line. Proposed: |r" .. GOLD .. stats.changed
    .. " waypoint changes|r" .. MUTED .. " across "
    .. stats.stretches .. " stretch(es), biggest shift ~"
    .. stats.maxMove .. " yd, from " .. stats.laps .. " lap(s)"
    .. (stats.detourPts > 0
        and ("; " .. stats.detourPts
             .. " one-off detour vote(s) pruned") or "")
    .. ".\nPreview shows the NEW line in route color over the "
    .. "OLD line faded. Nothing changes unless you Accept.|r")
  local function closePreview()
    FF.HideRefinePreview()
  end
  f.acceptBtn:SetScript("OnClick", function()
    local auto = f.autoCheck:GetChecked() and true or false
    closePreview()
    f:Hide()
    FF.AcceptRefinement(f._tr, f._newPath, f._stats, auto)
    if pinsFarm and pinsFarm.name == f._tr.name then
      RefreshPins(false)
    end
  end)
  f.rejectBtn:SetScript("OnClick", function()
    closePreview()
    f:Hide()
    Print("Refinement rejected for " .. f._tr.name
          .. " - stored line unchanged.")
  end)
  f.previewBtn:SetScript("OnClick", function()
    -- Draw NEW line as the armed route, OLD line faded under it.
    local previewFarm = {
      name = tr.name, zone = tr.zone, mapID = tr.mapID,
      kind = "mining", waypoints = FF.SmoothPoints(newPath,
                                                   tr.mapID, 30),
      path = newPath, coords = newPath, nodes = #newPath,
      loopMin = 0, expHarvests = 0, gph = 0,
    }
    if not previewFarm.waypoints or #previewFarm.waypoints < 3 then
      previewFarm.waypoints = newPath
    end
    FF.previewOldPath = tr.baseline
    pinsFarm = previewFarm
    pinsEnabledFor = tr.name
    pinsForce = false
    pinLastKey = nil
    OpenMapToFarm(previewFarm)
    RefreshPins(false)
  end)
  f:SetScript("OnHide", function() FF.HideRefinePreview() end)
  f:Show()
end

----------------------------------------------------------------------
-- v1.2.10 manual waypoint editing: "Edit waypoints" on a route
-- row opens map edit mode - numbered dots drag to move, click a
-- line segment to insert a point there, right-click a point to
-- delete it, Undo steps back, Save/Cancel on the edit bar. Save
-- stores the edited line as the refined-route override (same
-- store as accepted learning suggestions); Reset route in the
-- expanded row restores the original. Cancel changes nothing.
----------------------------------------------------------------------
FF.editState = nil
FF.editFrames = {}
FF.CopyPoints = function(points)
  local out = {}
  for _, p in ipairs(points or {}) do
    out[#out + 1] = { p[1], p[2] }
  end
  return out
end
FF.CursorMapCoords = function(canvas)
  if not canvas or not GetCursorPosition then return nil end
  local cx, cy = GetCursorPosition()
  local scale = (canvas.GetEffectiveScale
                 and canvas:GetEffectiveScale()) or 1
  if not scale or scale == 0 then scale = 1 end
  local left, top = canvas:GetLeft(), canvas:GetTop()
  local w, h = canvas:GetWidth() or 0, canvas:GetHeight() or 0
  if not left or not top or w <= 0 or h <= 0 then return nil end
  local x = (cx / scale - left) / w * 100
  local y = (top - cy / scale) / h * 100
  if x < 0 then x = 0 elseif x > 100 then x = 100 end
  if y < 0 then y = 0 elseif y > 100 then y = 100 end
  return math.floor(x * 100 + 0.5) / 100,
         math.floor(y * 100 + 0.5) / 100
end
FF.EditPushHistory = function()
  local st = FF.editState
  if not st then return end
  st.history[#st.history + 1] = FF.CopyPoints(st.points)
  if #st.history > 50 then table.remove(st.history, 1) end
end
FF.UpdateEditBar = function()
  local st, bar = FF.editState, FF.editBar
  if not st or not bar then return end
  bar.text:SetText(GOLD .. "Editing waypoints|r" .. PARCH .. " - "
    .. st.farm.name .. " - " .. #st.points
    .. " points. Drag dots, click line to add, "
    .. "right-click dot to delete.|r")
end
FF.HideEditOverlay = function()
  for _, f in ipairs(FF.editFrames) do f:Hide() end
  if FF.editBar then FF.editBar:Hide() end
end
-- Draw editable line + numbered draggable dots on the map canvas.
FF.DrawEditOverlay = function(canvas, w, h)
  local st = FF.editState
  if not st or not canvas then return end
  local rc, ro, routeThick, routeOpacity = FF.RouteStyle()
  local pts = st.points
  local atan2 = math.atan2 or math.atan
  local idx = 0
  local function nextFrame(kind)
    idx = idx + 1
    local f = FF.editFrames[idx]
    if not f or f._kind ~= kind then
      if kind == "dot" then
        f = CreateFrame("Button", nil, UIParent)
        local dot = f:CreateTexture(nil, "ARTWORK")
        dot:SetAllPoints()
        dot:SetTexture(DOT_TEX)
        f.dot = dot
        local label = f:CreateFontString(nil, "OVERLAY",
                                         "GameFontNormalSmall")
        label:SetPoint("CENTER")
        f.label = label
      else
        f = CreateFrame("Button", nil, UIParent)
        local outline = f:CreateTexture(nil, "BACKGROUND")
        outline:SetTexture("Interface\\Buttons\\WHITE8X8")
        f.outline = outline
        local bar = f:CreateTexture(nil, "ARTWORK")
        bar:SetTexture("Interface\\Buttons\\WHITE8X8")
        f.bar = bar
      end
      f._kind = kind
      FF.editFrames[idx] = f
    end
    f:SetParent(canvas)
    f:SetFrameStrata("HIGH")
    local lvl = (canvas.GetFrameLevel and canvas:GetFrameLevel() or 1)
    f:SetFrameLevel(lvl + 120)
    f:SetScale(1)
    f:EnableMouse(true)
    if f.RegisterForClicks then
      Safe(f.RegisterForClicks, f, "AnyUp", "AnyDown")
    end
    return f
  end
  -- Segments first (click to insert), dots on top.
  for i = 1, #pts do
    local a, b = pts[i], pts[i % #pts + 1]
    local dx = ((b[1] - a[1]) / 100) * w
    local dy = -((b[2] - a[2]) / 100) * h
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 1 then
      local f = nextFrame("seg")
      f:SetSize(len, math.max(16, routeThick + 10))  -- fat click target
      f:ClearAllPoints()
      f:SetPoint("CENTER", canvas, "TOPLEFT",
        ((a[1] + b[1]) / 200) * w, -((a[2] + b[2]) / 200) * h)
      f.outline:ClearAllPoints()
      f.outline:SetPoint("CENTER")
      f.outline:SetSize(len, routeThick + 2.5)
      f.outline:SetVertexColor(ro[1], ro[2], ro[3], routeOpacity * 0.95)
      f.bar:ClearAllPoints()
      f.bar:SetPoint("CENTER")
      f.bar:SetSize(len, routeThick)
      f.bar:SetVertexColor(rc[1], rc[2], rc[3], routeOpacity)
      if atan2 then
        if f.outline.SetRotation then
          Safe(f.outline.SetRotation, f.outline, atan2(-dy, dx))
        end
        if f.bar.SetRotation then
          Safe(f.bar.SetRotation, f.bar, atan2(-dy, dx))
        end
      end
      f.outline:Show(); f.bar:Show()
      local segIdx = i
      f:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        local x, y = FF.CursorMapCoords(canvas)
        if not x then return end
        FF.EditPushHistory()
        table.insert(FF.editState.points, segIdx + 1, { x, y })
        FF.UpdateEditBar()
        FF.SyncActiveRoute(FF.editState.farm, FF.editState.points,
                           FF.editState.points, { preview = true })
        RefreshPins(false)
      end)
      f:Show()
    end
  end
  for i, p in ipairs(pts) do
    local f = nextFrame("dot")
    f:SetFrameLevel((canvas.GetFrameLevel
                     and canvas:GetFrameLevel() or 1) + 130)
    f:SetSize(22, 22)
    f:ClearAllPoints()
    f:SetPoint("CENTER", canvas, "TOPLEFT",
               (p[1] / 100) * w, -(p[2] / 100) * h)
    f.dot:ClearAllPoints(); f.dot:SetAllPoints()
    f.dot:SetVertexColor(rc[1], rc[2], rc[3], math.min(1, routeOpacity + 0.02))
    f.dot:Show()
    f.label:SetText("|cff1a1206" .. i .. "|r")
    local ptIdx = i
    if f.RegisterForDrag then Safe(f.RegisterForDrag, f, "LeftButton") end
    f:SetScript("OnMouseDown", function(_, button)
      if button == "RightButton" then
        if #FF.editState.points <= 3 then
          Print("A route needs at least 3 waypoints.")
          return
        end
        FF.EditPushHistory()
        table.remove(FF.editState.points, ptIdx)
        FF.UpdateEditBar()
        FF.SyncActiveRoute(FF.editState.farm, FF.editState.points,
                           FF.editState.points, { preview = true })
        RefreshPins(false)
      end
    end)
    f:SetScript("OnDragStart", function(self)
      FF.EditPushHistory()
      self._dragging = true
    end)
    f:SetScript("OnDragStop", function(self)
      self._dragging = false
      self:SetScript("OnUpdate", nil)
      if FF.editState then
        FF.SyncActiveRoute(FF.editState.farm, FF.editState.points,
                           FF.editState.points, { preview = true })
      end
      RefreshPins(false)
    end)
    f:SetScript("OnUpdate", function(self)
      if not self._dragging then return end
      local x, y = FF.CursorMapCoords(canvas)
      if x and FF.editState.points[ptIdx] then
        FF.editState.points[ptIdx] = { x, y }
        FF.DrawEditOverlay(canvas, w, h)
        -- Live minimap preview while dragging (throttled; the
        -- final position syncs again on drag stop).
        local now = (GetTime and GetTime()) or 0
        if now - (FF.editState._syncAt or 0) > 0.1 then
          FF.editState._syncAt = now
          FF.SyncActiveRoute(FF.editState.farm, FF.editState.points,
                             FF.editState.points, { preview = true })
        end
      end
    end)
    f:Show()
  end
  for i = idx + 1, #FF.editFrames do FF.editFrames[i]:Hide() end
  FF.UpdateEditBar()
end
FF.EndWaypointEdit = function(save)
  local st = FF.editState
  if not st then return end
  FF.editState = nil
  FF.HideEditOverlay()
  if not save then
    -- Preview synced the minimap to unsaved points; revert it to
    -- the stored line before anything else redraws.
    FF.ApplyRefinedRoute(st.farm)
    FF.SyncActiveRoute(st.farm)
  end
  if save then
    if #st.points < 3 then
      Print("Route needs at least 3 waypoints - edit discarded.")
    else
      FF.AcceptRefinement({
        key = FF.RouteKey(st.farm), name = st.farm.name,
        zone = st.farm.zone,
        mapID = st.farm.mapID or st.farm._mapID,
        customId = st.farm.customId, farmRef = st.farm,
      }, FF.CopyPoints(st.points),
        { laps = 0, manual = true,
          waypoints = FF.CopyPoints(st.points) })
      Print("Waypoints saved for " .. st.farm.name
            .. " (" .. #st.points
            .. " points; Reset route restores the original).")
    end
  else
    Print("Waypoint edit cancelled - " .. st.farm.name
          .. " unchanged.")
  end
  RefreshPins(false)
  RefreshPanel()
end
FF.StartWaypointEdit = function(farm)
  if not farm or not farm.waypoints or #farm.waypoints < 3 then
    Print("This farm has no route waypoints to edit.")
    return
  end
  if FF.editState then
    if FF.editState.farm == farm
       or FF.RouteKey(FF.editState.farm) == FF.RouteKey(farm) then
      OpenMapToFarm(FF.editState.farm)
      RefreshPins(false)
      Print("Already editing waypoints: " .. farm.name .. ".")
    else
      Print("Finish or cancel editing " .. FF.editState.farm.name
            .. " first (Save/Cancel on the edit bar).")
    end
    return
  end
  FF.ApplyRefinedRoute(farm)
  FF.editState = { farm = farm,
                   points = FF.CopyPoints(farm.waypoints),
                   history = {} }
  if not FF.editBar then
    local bar = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    bar:SetSize(760, 40)
    bar:SetPoint("TOP", UIParent, "TOP", 0, -70)
    bar:SetFrameStrata("DIALOG")
    bar:SetMovable(true); bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function(self) self:StartMoving() end)
    bar:SetScript("OnDragStop",
                  function(self) self:StopMovingOrSizing() end)
    StyleFrame(bar)
    bar.text = bar:CreateFontString(nil, "OVERLAY",
                                    "GameFontHighlight")
    FF.StyleText(bar.text, 12, FF.PARCH_RGB)
    bar.text:SetPoint("LEFT", 12, 0)
    bar.text:SetPoint("RIGHT", -330, 0)
    bar.text:SetJustifyH("LEFT"); bar.text:SetWordWrap(true)
    local save = GoldButton(bar, "Save", 80, 24)
    save:SetPoint("RIGHT", -12, 0)
    save:SetScript("OnClick", function() FF.EndWaypointEdit(true) end)
    local cancel = GoldButton(bar, "Cancel", 90, 24)
    cancel:SetPoint("RIGHT", save, "LEFT", -6, 0)
    cancel:SetScript("OnClick",
                     function() FF.EndWaypointEdit(false) end)
    local undo = GoldButton(bar, "Undo", 80, 24)
    undo:SetPoint("RIGHT", cancel, "LEFT", -6, 0)
    undo:SetScript("OnClick", function()
      local st = FF.editState
      if st and #st.history > 0 then
        st.points = table.remove(st.history)
        FF.UpdateEditBar()
        FF.SyncActiveRoute(st.farm, st.points, st.points,
                           { preview = true })
        RefreshPins(false)
      else
        Print("Nothing to undo.")
      end
    end)
    FF.editBar = bar
  end
  FF.editBar:Show()
  FF.UpdateEditBar()
  FF.SyncActiveRoute(farm, FF.editState.points, FF.editState.points,
                     { preview = true })
  pinsFarm = farm
  pinsEnabledFor = farm.name
  pinsForce = false
  pinLastKey = nil
  if panel and panel:IsShown() then panel:Hide() end
  OpenMapToFarm(farm)
  RefreshPins(false)
  Print("Editing waypoints: " .. farm.name
        .. " - drag numbered dots, click the line to add a point, "
        .. "right-click a dot to delete. Save/Cancel on the edit bar.")
end


-- v1.2.21 HUD/slash/keybind "Add waypoint here": insert the
-- player's position into the active route ordered by nearest
-- segment (closed loop unless farm.open). Persisted immediately
-- as the refined override; exact numbered waypoints are kept and
-- the denser path polyline gets the same point inserted so the
-- terrain line is preserved. While map-editing, inserts into the
-- unsaved edit points instead (Save persists, Cancel discards).
FF.NearestSegmentInsert = function(points, x, y, mapID, open)
  if not points or #points < 2 then return nil end
  local mw, mh = MapSizeYards(mapID)
  local px, py = x * mw / 100, y * mh / 100
  local lastSeg = open and (#points - 1) or #points
  local bestIdx, bestD, bestT = nil, nil, 0
  for i = 1, lastSeg do
    local a = points[i]
    local b = points[i % #points + 1]
    local ax, ay = a[1] * mw / 100, a[2] * mh / 100
    local bx, by = b[1] * mw / 100, b[2] * mh / 100
    local dx, dy = bx - ax, by - ay
    local len2 = dx * dx + dy * dy
    local t = 0
    if len2 > 0 then
      t = ((px - ax) * dx + (py - ay) * dy) / len2
      if t < 0 then t = 0 elseif t > 1 then t = 1 end
    end
    local qx, qy = ax + dx * t, ay + dy * t
    local d = (px - qx) ^ 2 + (py - qy) ^ 2
    if not bestD or d < bestD then
      bestIdx, bestD, bestT = i, d, t
    end
  end
  if not bestIdx then return nil end
  local insertAt = bestIdx + 1
  if open and bestIdx == #points - 1 and bestT >= 1 then
    insertAt = #points + 1
  elseif open and bestIdx == 1 and bestT <= 0 then
    insertAt = 1
  end
  return insertAt, math.sqrt(bestD), bestIdx
end
FF.ActiveRouteFarm = function()
  local farm = (session and session.farmRef)
    or (navDest and navDest.farm) or pinsFarm or selectedFarm
  if farm and farm.waypoints and #farm.waypoints >= 3
     and farm.kind ~= "free" then
    return farm
  end
  return nil
end
FF.AddWaypointHere = function()
  if FF.corpseRun then
    Print("Corpse run - resurrect before adding a waypoint.")
    return false
  end
  local zone, mapID, x, y = FF.PlayerZonePos()
  if not x or not mapID then
    Print("Cannot read your map position here.")
    return false
  end
  x = math.floor(x * 100 + 0.5) / 100
  y = math.floor(y * 100 + 0.5) / 100
  -- Editing on the map: insert into the unsaved edit line.
  if FF.editState then
    local st = FF.editState
    local farmMapID = st.farm._mapID or st.farm.mapID
    if farmMapID and mapID ~= farmMapID then
      Print("You are not in " .. st.farm.zone
            .. " - waypoint not added.")
      return false
    end
    local insertAt, dist = FF.NearestSegmentInsert(
      st.points, x, y, farmMapID or mapID, st.farm.open)
    if not insertAt then return false end
    FF.EditPushHistory()
    table.insert(st.points, insertAt, { x, y })
    FF.UpdateEditBar()
    FF.SyncActiveRoute(st.farm, st.points, st.points,
                       { preview = true })
    RefreshPins(false)
    Print(string.format(
      "Waypoint added to edit at %.1f, %.1f (point %d of %d, %.0f yd from line) - Save to keep it.",
      x, y, insertAt, #st.points, dist or 0))
    return true
  end
  local farm = FF.ActiveRouteFarm()
  if not farm then
    Print("No active route - start a route farm first, then Add waypoint.")
    return false
  end
  FF.ApplyRefinedRoute(farm)
  local farmMapID = farm._mapID or farm.mapID
  if (farmMapID and mapID ~= farmMapID)
     or (not farmMapID and FF.CanonZone(zone) ~= FF.CanonZone(farm.zone)) then
    Print("You are in " .. tostring(zone) .. ", not " .. farm.zone
          .. " - waypoint not added to " .. farm.name .. ".")
    return false
  end
  farmMapID = farmMapID or mapID
  local mw, mh = MapSizeYards(farmMapID)
  for i, wp in ipairs(farm.waypoints) do
    local dx, dy = (x - wp[1]) * mw / 100, (y - wp[2]) * mh / 100
    if dx * dx + dy * dy < 64 then  -- within 8 yd
      Print("Already at waypoint " .. i .. " of " .. farm.name
            .. " - move a little and add again.")
      return false
    end
  end
  local wps = FF.CopyPoints(farm.waypoints)
  local insertAt, dist, segIdx = FF.NearestSegmentInsert(
    wps, x, y, farmMapID, farm.open)
  if not insertAt then return false end
  table.insert(wps, insertAt, { x, y })
  local path = FF.CopyPoints(
    (farm.path and #farm.path > 1) and farm.path or farm.waypoints)
  local pathInsert = FF.NearestSegmentInsert(
    path, x, y, farmMapID, farm.open)
  if pathInsert then table.insert(path, pathInsert, { x, y }) end
  local ok = FF.AcceptRefinement({
    key = FF.RouteKey(farm), name = farm.name, zone = farm.zone,
    mapID = farmMapID, customId = farm.customId, farmRef = farm,
  }, path, { laps = 0, manual = true, waypoints = wps })
  if not ok then return false end
  local prevLabel = farm.open and insertAt == 1 and "start"
    or tostring(insertAt > 1 and insertAt - 1 or #wps)
  local nextLabel = farm.open and insertAt == #wps and "end"
    or tostring(insertAt < #wps and insertAt + 1 or 1)
  Print(string.format(
    "Waypoint added to %s at %.1f, %.1f - now point %d of %d (between %s and %s, %.0f yd from line). Minimap/nav updated.",
    farm.name, x, y, insertAt, #wps, prevLabel, nextLabel, dist or 0))
  RefreshPanel()
  return true
end
FF.EditActiveWaypoints = function()
  local farm = FF.ActiveRouteFarm()
  if not farm then
    Print("No active route to edit - start a route farm first.")
    return false
  end
  FF.StartWaypointEdit(farm)
  return true
end

FF.CustomRouteToFarm = function(route)
  local mw, mh = MapSizeYards(route.mapID)
  local dist, pts = 0, route.waypoints or {}
  for i = 1, #pts do
    local a, b = pts[i], pts[i % #pts + 1]
    local dx, dy = (b[1] - a[1]) * mw / 100, (b[2] - a[2]) * mh / 100
    dist = dist + math.sqrt(dx * dx + dy * dy)
  end
  local kindMap = { mining = "mining", herbalism = "herbalism",
                    mob = "open", free = "custom" }
  local profMap = { mining = "Mining", herbalism = "Herbalism" }
  return {
    name = route.name, zone = route.zone, mapID = route.mapID,
    kind = kindMap[route.kind] or "custom", customKind = route.kind,
    prof = profMap[route.kind], custom = true, customId = route.id,
    author = route.author, notes = route.notes,
    markers = FF.NormalizeMarkers(route.markers, route.mapID),
    laps = route.laps,
    note = (route.notes and route.notes ~= "" and route.notes .. " " or "")
      .. "Custom route (" .. (FF.CUSTOM_KINDS[route.kind] or route.kind)
      .. (route.author and route.author ~= ""
          and (", by " .. route.author) or "")
      .. (route.laps and route.laps > 1
          and (", optimized from " .. route.laps .. " laps") or "")
      .. "). g/hr unknown until you run it - session HUD measures it.",
    gph = 0, level = 60, loopMin = math.max(1,
      math.floor(dist / 11 / 60 * 10 + 0.5) / 10),
    loopVal = 0, expHarvests = 0, nodes = #pts,
    counts = {}, waypoints = pts, path = pts, coords = pts,
    fp = (ZONE_GUIDE[route.zone] and ZONE_GUIDE[route.zone].fly) or nil,
  }
end
FF.RebuildCustomFarms = function()
  FF.customFarms = {}
  for _, route in ipairs((db and db.customRoutes) or {}) do
    if type(route) == "table" and route.name and route.zone
       and type(route.waypoints) == "table"
       and #route.waypoints >= 2 then
      local cf = FF.CustomRouteToFarm(route)
      if FF.ApplyRefinedRoute then FF.ApplyRefinedRoute(cf) end
      FF.customFarms[#FF.customFarms + 1] = cf
    end
  end
  return FF.customFarms
end
FF.CustomFarms = function() return FF.customFarms or {} end
FF.FindCustomRoute = function(id)
  for _, route in ipairs((db and db.customRoutes) or {}) do
    if route.id == id then return route end
  end
  return nil
end
-- Save (or update by id). Duplicate names get a suffix so the
-- favorites-by-name table can never alias two routes.
FF.SaveCustomRoute = function(data, existingId)
  if not db then return nil, "addon not loaded yet" end
  db.customRoutes = db.customRoutes or {}
  local name = tostring(data.name or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if name == "" then return nil, "give the route a name" end
  if not data.zone or data.zone == "" then
    return nil, "route has no zone"
  end
  if not data.waypoints or #data.waypoints < 2 then
    return nil, "route needs at least 2 waypoints"
  end
  local base, suffix = name:sub(1, 80), 2
  name = base
  local function nameTaken(n)
    for _, r in ipairs(db.customRoutes) do
      if r.name == n and r.id ~= existingId then return true end
    end
    return false
  end
  while nameTaken(name) do
    name = base .. " (" .. suffix .. ")"
    suffix = suffix + 1
  end
  local route = existingId and FF.FindCustomRoute(existingId) or nil
  local oldName = route and route.name or nil
  if not route then
    route = { id = "cr" .. tostring(time and time() or 0)
                   .. "-" .. tostring(#db.customRoutes + 1)
                   .. "-" .. tostring(math.random(1000, 9999)),
              createdAt = time and time() or nil }
    db.customRoutes[#db.customRoutes + 1] = route
  end
  route.name, route.zone, route.mapID = name, data.zone, data.mapID
  route.kind = FF.CUSTOM_KINDS[data.kind] and data.kind or "free"
  route.author = tostring(data.author or ""):sub(1, 40)
  route.notes = tostring(data.notes or ""):sub(1, 300)
  route.waypoints = data.waypoints
  route.markers = FF.NormalizeMarkers(data.markers, data.mapID)
  route.laps = (type(data.laps) == "number" and data.laps >= 1)
    and math.floor(data.laps) or nil
  if oldName and oldName ~= name and db.favorites
     and db.favorites[oldName] then
    db.favorites[oldName] = nil
    db.favorites[name] = true
  end
  if expandedName == oldName then expandedName = name end
  FF.RebuildCustomFarms()
  return route
end
FF.DeleteCustomRoute = function(farm)
  if not db or not farm or not farm.customId then return false end
  for i, route in ipairs(db.customRoutes or {}) do
    if route.id == farm.customId then
      table.remove(db.customRoutes, i)
      if db.refinedRoutes then
        db.refinedRoutes["custom:" .. farm.customId] = nil
      end
      if db.routeAutoRefine then
        db.routeAutoRefine["custom:" .. farm.customId] = nil
      end
      if db.favorites then db.favorites[farm.name] = nil end
      if expandedName == farm.name then expandedName = nil end
      FF.RebuildCustomFarms()
      Print("Custom route deleted: " .. farm.name)
      RefreshPanel()
      return true
    end
  end
  return false
end
FF.ImportCustomRouteString = function(text)
  local route, err = FF.DecodeCustomRoute(text)
  if not route then
    Print("Import failed: " .. tostring(err))
    return nil, err
  end
  local saved, serr = FF.SaveCustomRoute(route)
  if not saved then
    Print("Import failed: " .. tostring(serr))
    return nil, serr
  end
  Print("Imported custom route: " .. saved.name .. " (" .. saved.zone
        .. ", " .. #saved.waypoints .. " waypoints"
        .. (#(saved.markers or {}) > 0
            and (", " .. #saved.markers .. " markers") or "")
        .. "). Find it under Farms > Custom.")
  RefreshPanel()
  return saved
end

----------------------------------------------------------------------
-- v1.2.18 corpse-run navigation (tester request): on death during a
-- session/nav, pause the route and point the arrow + minimap/world
-- map marker back to the body; on resurrect, resume the saved
-- destination joining the route at its nearest point. Farming
-- timer KEEPS running (death is part of the farm's real g/hr);
-- deaths + dead time are counted in HUD/stop summary. Spirit
-- healer / instance / unknown corpse position all resume too.
----------------------------------------------------------------------
FF.corpseRun = nil
FF.IsDeadOrGhost = function()
  if UnitIsGhost and Safe(UnitIsGhost, "player") then return true end
  if UnitIsDead and Safe(UnitIsDead, "player") then return true end
  if UnitIsDeadOrGhost and Safe(UnitIsDeadOrGhost, "player") then
    return true
  end
  return false
end
-- Last readable alive position: fallback corpse target when the
-- corpse API is missing/secret on this client.
FF.CaptureAlivePos = function()
  if FF.corpseRun or FF.IsDeadOrGhost() then return end
  local zone, mapID, x, y = FF.PlayerZonePos()
  if x and mapID then
    FF._lastAlivePos = { zone = zone, mapID = mapID,
                         x = x / 100, y = y / 100 }
  end
end
-- Corpse position probes, newest API first. Returns x, y (0-1).
FF.CorpseMapPos = function(mapID)
  local function norm(a, b)
    local x, y = a, b
    if type(a) == "table" or type(a) == "userdata" then
      if a.GetXY then x, y = Safe(a.GetXY, a) end
      if not x then x, y = a.x, a.y end
    end
    if not x or not y or IsSecret(x) or IsSecret(y) then return nil end
    if x > 1 or y > 1 then x, y = x / 100, y / 100 end
    if x <= 0 or y <= 0 or x > 1 or y > 1 then return nil end
    return x, y
  end
  if C_DeathInfo and C_DeathInfo.GetCorpseMapPosition then
    if mapID then
      local x, y = norm(Safe(C_DeathInfo.GetCorpseMapPosition, mapID))
      if x then return x, y end
    end
    local x, y = norm(Safe(C_DeathInfo.GetCorpseMapPosition))
    if x then return x, y end
  end
  if GetCorpseMapPosition then
    if mapID then
      local x, y = norm(Safe(GetCorpseMapPosition, mapID))
      if x then return x, y end
    end
    local x, y = norm(Safe(GetCorpseMapPosition))
    if x then return x, y end
  end
  return nil
end
FF.CancelCorpseRun = function()
  if not FF.corpseRun then return false end
  FF.corpseRun = nil
  if session then session._corpseRunAt = nil end
  if FF.HideTravelPin then FF.HideTravelPin() end
  return true
end
FF.OnPlayerDeath = function(source)
  if FF.corpseRun then return false end
  if not session and not navDest then return false end
  local savedNav = (navDest and not navDest.isCorpse) and navDest or nil
  local farm = (session and session.farmRef)
               or (savedNav and savedNav.farm) or nil
  local zone, mapID, px, py = FF.PlayerZonePos()
  local death = nil
  if px and mapID then
    death = { zone = zone, mapID = mapID, x = px / 100, y = py / 100 }
  elseif FF._lastAlivePos then
    death = FF._lastAlivePos
  end
  local hintMap = (death and death.mapID)
                  or (savedNav and savedNav.mapID)
                  or (farm and (farm._mapID or farm.mapID))
  local cx, cy = FF.CorpseMapPos(hintMap)
  local inInstance, instanceType = false, nil
  if IsInInstance then
    inInstance, instanceType = Safe(IsInInstance)
  end
  local target = nil
  if cx then
    target = { x = cx, y = cy, mapID = hintMap,
               zone = (death and death.zone)
                      or (farm and farm.zone) or zone,
               source = "corpse API" }
  elseif death then
    target = { x = death.x, y = death.y, mapID = death.mapID,
               zone = death.zone, source = "death location" }
  end
  FF.corpseRun = {
    savedNav = savedNav, farm = farm, deathAt = time(),
    inInstance = inInstance and true or false,
    instanceType = instanceType, source = source,
    targetSource = target and target.source or nil,
  }
  if session then
    session.deaths = (session.deaths or 0) + 1
    session._corpseRunAt = time()
    if session.routeTrack then session.routeTrack._gap = true end
  end
  local farmName = (farm and farm.name)
                   or (session and session.farm) or "farm"
  local sub
  if inInstance then
    sub = "Corpse run - re-enter the instance, then resurrect"
  elseif target then
    sub = "Route paused - resurrect to resume " .. farmName
  else
    sub = "Corpse position unknown - follow the map marker"
  end
  navDest = {
    isCorpse = true, farm = farm or { name = farmName },
    zone = (target and target.zone) or zone
           or (farm and farm.zone) or "Corpse",
    mapID = target and target.mapID or hintMap,
    x = target and target.x or nil,
    y = target and target.y or nil,
    action = "Run back to your body", sub = sub,
    name = "Run back to your body",
    noYardage = not target and true or nil,
  }
  FF.ShowNavArrow()
  if UpdateNavArrow then pcall(UpdateNavArrow) end
  if UpdateHUD then pcall(UpdateHUD) end
  Print("You died - corpse-run navigation on. Route paused; "
        .. "resurrect to resume " .. farmName
        .. " (timer keeps running).")
  return true
end
-- Corpse API may only populate after releasing spirit; re-probe
-- while ghost-running. Also poll-resurrect fallback if the
-- PLAYER_UNGHOST event is unknown on this client.
FF.RefreshCorpseDest = function()
  local run = FF.corpseRun
  if not run or not navDest or not navDest.isCorpse then return end
  local now = (GetTime and Safe(GetTime)) or time()
  if now - (run._probeAt or 0) < 1 then return end
  run._probeAt = now
  local cx, cy = FF.CorpseMapPos(navDest.mapID)
  if cx and (cx ~= navDest.x or cy ~= navDest.y) then
    navDest.x, navDest.y = cx, cy
    navDest.noYardage = nil
    run.targetSource = "corpse API"
  end
end
FF.OnPlayerResurrect = function(source)
  local run = FF.corpseRun
  if not run then return false end
  FF.corpseRun = nil
  if FF.HideTravelPin then FF.HideTravelPin() end
  if session then
    local deadFor = math.max(0, time() - (run.deathAt or time()))
    session.deathSecs = (session.deathSecs or 0) + deadFor
    session._corpseRunAt = nil
  end
  local saved = run.savedNav
  if saved and saved.farm and saved.isLeg then
    -- Travel-leg state is stale after a corpse run (spirit healer
    -- may have moved you): replan from wherever you woke up.
    FF._resumingCorpse = true
    SetNavTarget(saved.farm)
    FF._resumingCorpse = nil
    Print("Resurrected - replanning travel to " .. saved.farm.name .. ".")
  elseif saved then
    if saved.path then
      saved.joined = false  -- rejoin route at nearest point
      saved._lastRouteDist = nil
    end
    saved._arrivedAt = nil
    navDest = saved
    FF.ShowNavArrow()
    if UpdateNavArrow then pcall(UpdateNavArrow) end
    Print("Resurrected - resuming "
          .. ((saved.farm and saved.farm.name) or saved.name or "route")
          .. (saved.path and " at the nearest route point." or "."))
  else
    ClearNavTarget()
    Print("Resurrected - corpse run done"
          .. (session and "; session still running." or "."))
  end
  if UpdateHUD then pcall(UpdateHUD) end
  return true
end
-- Poll fallback (pinWatcher, 2x/sec): catches death/rez even if
-- PLAYER_DEAD / PLAYER_UNGHOST are unknown events here.
FF.CheckCorpseState = function()
  if FF.corpseRun then
    if not FF.IsDeadOrGhost() then
      FF.OnPlayerResurrect("poll")
    end
  elseif (session or navDest) and FF.IsDeadOrGhost() then
    FF.OnPlayerDeath("poll")
  end
end

-- Recording -----------------------------------------------------
FF.PlayerZonePos = function()
  local mapID = C_Map and C_Map.GetBestMapForUnit
                and Safe(C_Map.GetBestMapForUnit, "player")
  local zone = Safe(GetRealZoneText) or Safe(GetZoneText)
  if not mapID then return zone, nil, nil, nil end
  local x, y = PlayerMapPos(mapID)
  if not x then return zone, mapID, nil, nil end
  return zone, mapID, x * 100, y * 100
end
FF.RecordPointDist = function(rec, x, y)
  local last = rec.points[#rec.points]
  if not last then return math.huge end
  local mw, mh = MapSizeYards(rec.mapID)
  local dx, dy = (x - last[1]) * mw / 100, (y - last[2]) * mh / 100
  return math.sqrt(dx * dx + dy * dy)
end
FF.AddRecordPoint = function(manual)
  local rec = FF.recording
  if not rec then
    if manual then
      Print("Not recording. /ffarm record start to begin a custom route.")
    end
    return false
  end
  local zone, mapID, x, y = FF.PlayerZonePos()
  if not x then
    if manual then Print("Cannot read your map position here.") end
    return false
  end
  if mapID ~= rec.mapID then
    if not rec._paused then
      rec._paused = true
      Print("Recording paused - you left " .. rec.zone
            .. ". Points only drop in the start zone; return to resume, "
            .. "or /ffarm record stop to save what you have.")
    end
    if FF.UpdateRecordBar then FF.UpdateRecordBar() end
    return false
  end
  if rec._paused then
    rec._paused = false
    Print("Recording resumed in " .. rec.zone .. ".")
  end
  -- v1.2.8 lap detection: back near the lap start after really
  -- riding the loop (distance + time + got well away from start)
  -- completes the lap and starts the next one. More laps = the
  -- save-time optimizer prunes node detours by consensus.
  local startPt = rec.points[1]
  if startPt then
    local mw, mh = MapSizeYards(rec.mapID)
    local dx, dy = (x - startPt[1]) * mw / 100,
                   (y - startPt[2]) * mh / 100
    local fromStart = math.sqrt(dx * dx + dy * dy)
    if fromStart > (rec.maxFromStart or 0) then
      rec.maxFromStart = fromStart
    end
    local now = (GetTime and GetTime()) or (time and time()) or 0
    if #rec.points >= 8 and (rec.lapDist or 0) >= 700
       and (rec.maxFromStart or 0) >= 250 and fromStart <= 70
       and now - (rec.lapStartedAt or 0) >= 60 then
      rec.laps[#rec.laps + 1] = rec.points
      rec.points = { { math.floor(x * 100 + 0.5) / 100,
                       math.floor(y * 100 + 0.5) / 100 } }
      rec.lapDist, rec.maxFromStart, rec.lapStartedAt = 0, 0, now
      rec.totalPoints = (rec.totalPoints or 0) + 1
      Print("Lap " .. #rec.laps .. " complete - keep riding for "
            .. "another lap (more laps = detours pruned on save), "
            .. "or /ffarm record stop to name + save.")
      if FF.UpdateRecordBar then FF.UpdateRecordBar() end
      return true
    end
  end
  local spacing = (db and db.settings and db.settings.recordSpacingYd)
                  or 40
  local minDist = manual and 5 or spacing
  local stepDist = FF.RecordPointDist(rec, x, y)
  if stepDist < minDist then
    if manual then Print("Too close to the last point - move a bit first.") end
    return false
  end
  if #rec.points >= 500 or (rec.totalPoints or 0) >= 2000 then
    Print("Recording full. /ffarm record stop to save.")
    return false
  end
  if stepDist ~= math.huge then
    rec.lapDist = (rec.lapDist or 0) + stepDist
  end
  rec.points[#rec.points + 1] =
    { math.floor(x * 100 + 0.5) / 100, math.floor(y * 100 + 0.5) / 100 }
  rec.totalPoints = (rec.totalPoints or 0) + 1
  if manual then
    Print("Route point " .. #rec.points .. " added ("
          .. string.format("%.1f, %.1f", x, y) .. ").")
  end
  if FF.UpdateRecordBar then FF.UpdateRecordBar() end
  return true
end
FF.RecordingSummary = function(rec)
  if not rec then return "not recording" end
  return #rec.laps .. " lap(s) done, " .. #rec.points
    .. " points this lap, " .. #(rec.markers or {}) .. " marker(s)"
    .. (rec._paused and " (paused: wrong zone)" or "")
end
-- v1.2.8 drop a step marker at the current spot while recording.
FF.AddRecordMarker = function(mtype, label, x, y)
  local rec = FF.recording
  if not rec then
    Print("Not recording. /ffarm record start, then add markers "
          .. "at NPC/portal/slow-fall spots on the loop.")
    return false
  end
  if not FF.MARKER_TYPES[mtype] then mtype = "note" end
  if not x then
    local zone, mapID
    zone, mapID, x, y = FF.PlayerZonePos()
    if not x or mapID ~= rec.mapID then
      Print("Cannot add marker here - be in " .. rec.zone
            .. " with a readable map position.")
      return false
    end
  end
  rec.markers = rec.markers or {}
  local before = #FF.NormalizeMarkers(rec.markers, rec.mapID)
  rec.markers[#rec.markers + 1] =
    { x = x, y = y, type = mtype, label = tostring(label or ""):sub(1, 60) }
  rec.markers = FF.NormalizeMarkers(rec.markers, rec.mapID)
  if #rec.markers == before then
    Print("Marker already there (same type/label nearby) - skipped.")
    return false
  end
  Print("Marker added: " .. FF.MarkerInstruction(rec.markers[#rec.markers])
        .. string.format(" (%.1f, %.1f)", x, y) .. ".")
  if FF.UpdateRecordBar then FF.UpdateRecordBar() end
  return true
end
FF.StartRecording = function()
  if FF.recording then
    Print("Already recording (" .. FF.RecordingSummary(FF.recording)
          .. "). /ffarm record stop to save, "
          .. "/ffarm record cancel to discard.")
    return
  end
  local zone, mapID, x, y = FF.PlayerZonePos()
  if not zone or not mapID or not x then
    Print("Cannot start recording here - no readable zone/map position.")
    return
  end
  FF.recording = { zone = zone, mapID = mapID, points = {},
                   laps = {}, markers = {}, lapDist = 0,
                   maxFromStart = 0, totalPoints = 0,
                   lapStartedAt = (GetTime and GetTime())
                     or (time and time()) or 0,
                   startedAt = time and time() or nil }
  FF.AddRecordPoint(false)
  if FF.ShowRecordBar then FF.ShowRecordBar() end
  Print("Recording custom route in " .. zone
        .. " - a point drops every ~"
        .. tostring((db and db.settings
                     and db.settings.recordSpacingYd) or 40)
        .. " yd. Ride the loop more than once and saving "
        .. "optimizes it (node detours pruned). Add marker at "
        .. "NPC/slow-fall/portal spots. /ffarm record stop to save.")
end
FF.StopRecording = function()
  local rec = FF.recording
  if not rec then
    if FF.pendingRoute then FF.ShowRouteSaveDialog(FF.pendingRoute)
    else Print("Not recording. /ffarm record start to begin.") end
    return
  end
  FF.AddRecordPoint(true)
  local laps = {}
  for _, lap in ipairs(rec.laps or {}) do laps[#laps + 1] = lap end
  local partial = 0
  if #laps == 0 then
    if #rec.points >= 2 then laps[1] = rec.points end
  elseif #rec.points >= 8 then
    -- A nearly-finished last lap counts; a short tail after the
    -- final lap line is a partial and stays out of the optimizer.
    local lens = {}
    for _, lap in ipairs(laps) do
      lens[#lens + 1] = FF.PathLengthYd(lap, rec.mapID, true)
    end
    table.sort(lens)
    local median = lens[math.floor((#lens + 1) / 2)]
    if FF.PathLengthYd(rec.points, rec.mapID, false) >= median * 0.7 then
      laps[#laps + 1] = rec.points
    else
      partial = #rec.points
    end
  else
    partial = #rec.points
  end
  if #laps == 0 then
    Print("Only " .. #rec.points .. " point(s) recorded - ride the "
          .. "loop a bit first, or /ffarm record cancel.")
    return
  end
  local optimized, stats = FF.OptimizeLaps(laps, rec.mapID)
  if not optimized or #optimized < 2 then
    Print("Recorded path too short to save - ride the loop a bit "
          .. "first, or /ffarm record cancel.")
    return
  end
  FF.pendingRoute = { zone = rec.zone, mapID = rec.mapID,
                      waypoints = optimized,
                      markers = FF.NormalizeMarkers(rec.markers,
                                                    rec.mapID),
                      laps = stats.laps, recorded = stats.recorded,
                      pruned = stats.pruned, kept = stats.kept,
                      partialPoints = partial }
  FF.recording = nil
  if FF.HideRecordBar then FF.HideRecordBar() end
  FF.ShowRouteSaveDialog(FF.pendingRoute)
end
FF.CancelRecording = function()
  if not FF.recording and not FF.pendingRoute then
    Print("Nothing recording to cancel.")
    return
  end
  FF.recording, FF.pendingRoute = nil, nil
  if FF.HideRecordBar then FF.HideRecordBar() end
  Print("Custom route recording discarded.")
end

-- Dialogs -------------------------------------------------------
-- v1.2.14 edit-box focus fix: dialogs must sit ABOVE the panel
-- (both were DIALOG strata, so the panel could cover/intercept
-- the import box), and focus is retried a tick after Show -
-- SetFocus in the same frame as Show can silently fail, leaving
-- an edit box that looks fine but takes no typing/paste.
FF.FocusEdit = function(eb, highlight)
  if not eb then return end
  if eb.EnableMouse then eb:EnableMouse(true) end
  local function Grab()
    if eb.SetFocus then eb:SetFocus() end
    if highlight and eb.HighlightText then
      Safe(eb.HighlightText, eb)
    end
  end
  Grab()
  if C_Timer and C_Timer.After then
    C_Timer.After(0.05, function()
      if eb.IsShown and eb:IsShown() then Grab() end
    end)
  end
end
FF.MakeDialog = function(key, title, w, h)
  if FF[key] then
    local existing = FF[key]
    existing:SetFrameStrata("FULLSCREEN_DIALOG")
    if existing.SetFrameLevel then
      Safe(existing.SetFrameLevel, existing, 100)
    end
    if existing.Raise then Safe(existing.Raise, existing) end
    return existing
  end
  local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  f:SetSize(w, h)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  if f.SetFrameLevel then Safe(f.SetFrameLevel, f, 100) end
  f:SetScript("OnShow", function(self)
    if self.Raise then Safe(self.Raise, self) end
  end)
  f:SetMovable(true); f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  StyleFrame(f)
  local head = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  FF.StyleText(head, 15, FF.GOLD_RGB)
  head:SetPoint("TOPLEFT", 16, -14)
  head:SetText(GOLD .. title .. "|r")
  f.titleText = head
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -6, -6)
  f:Hide()
  FF[key] = f
  return f
end
FF.DialogLabel = function(parent, x, y, text)
  local lbl = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  FF.StyleText(lbl, 12, FF.MUTED_RGB)
  lbl:SetPoint("TOPLEFT", x, y)
  lbl:SetText(MUTED .. text .. "|r")
  return lbl
end
FF.DialogEdit = function(parent, x, y, w)
  local eb = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  eb:SetSize(w, 22)
  eb:SetPoint("TOPLEFT", x, y)
  eb:SetAutoFocus(false)
  if eb.EnableMouse then eb:EnableMouse(true) end
  if eb.SetFrameLevel and parent.GetFrameLevel then
    Safe(eb.SetFrameLevel, eb, (parent:GetFrameLevel() or 100) + 20)
  end
  if eb.SetTextInsets then Safe(eb.SetTextInsets, eb, 6, 6, 0, 0) end
  if eb.SetMaxLetters then Safe(eb.SetMaxLetters, eb, 0) end
  -- Escape drops keyboard focus only; it must not close the dialog.
  eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  eb:SetScript("OnMouseDown", function(self) FF.FocusEdit(self) end)
  return eb
end

FF.ShowRouteSaveDialog = function(pending, existing)
  local f = FF.MakeDialog("routeSaveDialog", "Save custom route", 460, 330)
  if not f.nameEdit then
    FF.DialogLabel(f, 16, -48, "Name")
    f.nameEdit = FF.DialogEdit(f, 20, -66, 420)
    FF.DialogLabel(f, 16, -96, "Kind")
    f.kindValue = "mining"
    f.kindSeg = FF.MakeSegmented(f, 16, -114, {
      { value = "mining", label = "Mining" },
      { value = "herbalism", label = "Herb" },
      { value = "mob", label = "Mob" },
      { value = "free", label = "Free" },
    }, function() return f.kindValue end,
    function(v) f.kindValue = v end, 100)
    FF.DialogLabel(f, 16, -146, "Notes (optional, shared on export)")
    f.notesEdit = FF.DialogEdit(f, 20, -164, 420)
    f.smoothCheck = CreateFrame("CheckButton", nil, f,
                                "UICheckButtonTemplate")
    f.smoothCheck:SetSize(22, 22)
    f.smoothCheck:SetPoint("TOPLEFT", 16, -196)
    local sl = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    FF.StyleText(sl, 12, FF.PARCH_RGB)
    sl:SetPoint("LEFT", f.smoothCheck, "RIGHT", 0, 0)
    sl:SetText(PARCH .. "Smooth recorded path (light)|r")
    f.info = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    FF.StyleText(f.info, 11, FF.MUTED_RGB)
    f.info:SetPoint("TOPLEFT", 16, -226)
    f.info:SetPoint("TOPRIGHT", -16, -226)
    f.info:SetJustifyH("LEFT"); f.info:SetWordWrap(true)
    f.saveBtn = GoldButton(f, "Save route", 120, 24)
    f.saveBtn:SetPoint("BOTTOMLEFT", 16, 14)
    f.cancelBtn = GoldButton(f, "Cancel", 90, 24)
    f.cancelBtn:SetPoint("LEFT", f.saveBtn, "RIGHT", 8, 0)
    f.cancelBtn:SetScript("OnClick", function()
      f:Hide()
      if FF.pendingRoute then
        Print("Route not saved yet - /ffarm record stop reopens the "
              .. "save dialog, /ffarm record cancel discards it.")
      end
    end)
  end
  local data = existing or pending or {}
  f._pending, f._existing = pending, existing
  f.titleText:SetText(GOLD .. (existing and "Edit custom route"
                               or "Save custom route") .. "|r")
  f.nameEdit:SetText(data.name or ((data.zone or "Custom") .. " loop"))
  f.notesEdit:SetText(data.notes or "")
  f.kindValue = data.kind or "mining"
  if f.kindSeg and f.kindSeg.Update then f.kindSeg.Update() end
  -- Multi-lap routes are already consensus-smoothed; extra
  -- Douglas-Peucker would collapse them, so default it off there.
  f.smoothCheck:SetChecked(not existing
    and not (data.laps and data.laps > 1)
    and db and db.settings
    and db.settings.recordSmooth ~= false or false)
  f.smoothCheck:SetShown(not existing)
  local infoText = tostring(data.zone or "?") .. " - "
    .. tostring(#(data.waypoints or {})) .. " waypoints"
  if data.laps and data.laps > 1 then
    infoText = infoText .. " optimized from " .. data.laps
      .. " laps (" .. tostring(data.recorded or "?")
      .. " points recorded, " .. tostring(data.pruned or 0)
      .. " detour points pruned, " .. tostring(data.kept or "?")
      .. " kept)"
  elseif data.laps == 1 then
    infoText = infoText .. " (1 lap - ride it 2+ times next "
      .. "recording to prune node detours)"
  end
  if #(data.markers or {}) > 0 then
    infoText = infoText .. ", " .. #data.markers .. " marker(s)"
  end
  if data.partialPoints and data.partialPoints > 0 then
    infoText = infoText .. "; " .. data.partialPoints
      .. " partial-lap points left out"
  end
  f.info:SetText(MUTED .. infoText .. ". Saved routes appear in "
    .. "the Farms tab and can be starred, run, exported "
    .. "and shared.|r")
  f.saveBtn:SetScript("OnClick", function()
    local pts = data.waypoints or {}
    if not existing and f.smoothCheck:GetChecked() then
      pts = FF.SmoothPoints(pts, data.mapID, 15)
    end
    local saved, err = FF.SaveCustomRoute({
      name = f.nameEdit:GetText(), zone = data.zone,
      mapID = data.mapID, kind = f.kindValue,
      author = (existing and existing.author)
        or (db and db.character and db.character.name)
        or Safe(UnitName, "player") or "",
      notes = f.notesEdit:GetText(), waypoints = pts,
      markers = data.markers, laps = data.laps,
    }, existing and existing.id or nil)
    if not saved then Print("Cannot save route: " .. tostring(err)) return end
    FF.pendingRoute = nil
    f:Hide()
    Print("Custom route saved: " .. saved.name .. " (" .. saved.zone
          .. ", " .. #saved.waypoints .. " waypoints"
          .. (saved.laps and saved.laps > 1
              and (", " .. saved.laps .. " laps optimized") or "")
          .. (#(saved.markers or {}) > 0
              and (", " .. #saved.markers .. " markers") or "")
          .. "). Find it under Farms > Custom.")
    RefreshPanel()
  end)
  f:Show()
  FF.FocusEdit(f.nameEdit, true)
end

FF.ShowShareDialog = function(mode, farm)
  local f = FF.MakeDialog("routeShareDialog", "Share custom route", 520, 360)
  if not f.shareEdit then
    f.info = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    FF.StyleText(f.info, 12, FF.PARCH_RGB)
    f.info:SetPoint("TOPLEFT", 16, -48)
    f.info:SetPoint("TOPRIGHT", -16, -48)
    f.info:SetJustifyH("LEFT"); f.info:SetWordWrap(true)
    -- Visible bordered well behind the text area; clicking
    -- anywhere in the well focuses the edit box. (v1.2.14: the
    -- edit box previously had NO anchor point as a scroll child
    -- and no backdrop, so there was effectively nothing to
    -- click/type/paste into.)
    local well = CreateFrame("Frame", nil, f, "BackdropTemplate")
    well:SetPoint("TOPLEFT", 12, -88)
    well:SetPoint("BOTTOMRIGHT", -36, 54)
    if well.SetBackdrop then
      well:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 } })
      well:SetBackdropColor(0.02, 0.02, 0.02, 0.92)
      if well.SetBackdropBorderColor then
        well:SetBackdropBorderColor(1, 0.82, 0, 0.55)
      end
    end
    if well.EnableMouse then well:EnableMouse(true) end
    local scroll = CreateFrame("ScrollFrame", nil, f,
                               "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, -92)
    scroll:SetPoint("BOTTOMRIGHT", -40, 58)
    if scroll.EnableMouse then scroll:EnableMouse(true) end
    if scroll.SetFrameLevel and f.GetFrameLevel then
      Safe(scroll.SetFrameLevel, scroll,
           (f:GetFrameLevel() or 100) + 10)
    end
    local eb = CreateFrame("EditBox", nil, scroll)
    eb:SetMultiLine(true)
    eb:SetPoint("TOPLEFT", 4, -4)
    eb:SetWidth(440)
    eb:SetHeight(220)
    eb:SetAutoFocus(false)
    if eb.EnableMouse then eb:EnableMouse(true) end
    if eb.SetFrameLevel and f.GetFrameLevel then
      Safe(eb.SetFrameLevel, eb, (f:GetFrameLevel() or 100) + 30)
    end
    if eb.SetTextInsets then Safe(eb.SetTextInsets, eb, 4, 4, 4, 4) end
    if eb.SetMaxLetters then Safe(eb.SetMaxLetters, eb, 0) end
    eb:SetFontObject("ChatFontNormal")
    -- Escape drops focus only; dialog stays open.
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnMouseDown", function(self) FF.FocusEdit(self) end)
    scroll:SetScrollChild(eb)
    well:SetScript("OnMouseDown", function() FF.FocusEdit(eb) end)
    scroll:SetScript("OnMouseDown", function() FF.FocusEdit(eb) end)
    f.shareWell = well
    f.shareScroll = scroll
    f.shareEdit = eb
    f.actionBtn = GoldButton(f, "Import route", 150, 24)
    f.actionBtn:SetPoint("BOTTOMLEFT", 16, 14)
    f.rawBtn = GoldButton(f, "Raw string", 110, 24)
    f.rawBtn:SetPoint("LEFT", f.actionBtn, "RIGHT", 8, 0)
    f.rawBtn._tip = { "Raw string / Discord format",
      "Toggle between the Discord-ready message and the bare FFROUTE code." }
    f.closeBtn = GoldButton(f, "Close", 90, 24)
    f.closeBtn:SetPoint("LEFT", f.rawBtn, "RIGHT", 8, 0)
    f.closeBtn:SetScript("OnClick", function() f:Hide() end)
  end
  if mode == "export" and farm then
    local route = FF.FindCustomRoute(farm.customId)
    if not route then Print("That custom route no longer exists.") return end
    f.titleText:SetText(GOLD .. "Export: " .. route.name .. "|r")
    f.info:SetText(PARCH .. "Discord-ready message below. "
      .. "Copy for Discord selects it - press Ctrl+C, paste it "
      .. "in Discord. Friends copy the whole message and paste "
      .. "it into ForeverFarm Import (/ffarm import).|r")
    if farm.refinedRuns then
      local copy = {}
      for k, v in pairs(route) do copy[k] = v end
      copy.waypoints = farm.path or farm.waypoints
      route = copy
    end
    local shareString = FF.EncodeCustomRoute(route)
    f._rawShare = shareString
    f._discordShare = FF.DiscordRouteText(route, shareString)
    f._rawMode = false
    f.shareEdit:SetText(f._discordShare)
    f.actionBtn:SetText("Copy for Discord")
    f.actionBtn._tip = { "Copy for Discord",
      "Selects the Discord-ready message. Press Ctrl+C, then paste it in Discord." }
    f.actionBtn:SetScript("OnClick", function()
      FF.FocusEdit(f.shareEdit, true)
    end)
    f.rawBtn:Show()
    f.rawBtn:SetText("Raw string")
    f.rawBtn:SetScript("OnClick", function()
      f._rawMode = not f._rawMode
      f.shareEdit:SetText(f._rawMode and f._rawShare
                          or f._discordShare)
      f.rawBtn:SetText(f._rawMode and "Discord format"
                       or "Raw string")
      FF.FocusEdit(f.shareEdit, true)
    end)
  elseif mode == "dataExport" then
    f.titleText:SetText(GOLD .. "Export all ForeverFarm data|r")
    local routes, fav, refined = FF.DataCounts(db)
    f.info:SetText(PARCH .. routes .. " custom route(s), " .. fav
      .. " favorite(s), " .. refined .. " refined route(s) + "
      .. "settings. Copy (Ctrl+C) and save this FFDATA1 string "
      .. "somewhere safe - paste it into Settings > Data > "
      .. "Import data to restore on this or another account. "
      .. "Updating the addon does not need this: data lives in "
      .. "account SavedVariables, not the addon folder.|r")
    if f.rawBtn then f.rawBtn:Hide() end
    f.shareEdit:SetText(FF.ExportAllData())
    f.actionBtn:SetText("Copy data string")
    f.actionBtn:SetScript("OnClick", function()
      FF.FocusEdit(f.shareEdit, true)
    end)
  elseif mode == "dataImport" then
    f.titleText:SetText(GOLD .. "Import ForeverFarm data|r")
    f.info:SetText(PARCH .. "Paste an FFDATA1 data string "
      .. "(Ctrl+V). It replaces custom routes, favorites, "
      .. "settings and refined routes - current data is backed "
      .. "up first (Settings > Data > Restore backup).|r")
    if f.rawBtn then f.rawBtn:Hide() end
    f.shareEdit:SetText("")
    f.actionBtn:SetText("Import data")
    f.actionBtn:SetScript("OnClick", function()
      local data, err = FF.DecodeAllData(f.shareEdit:GetText())
      if not data then
        Print("Cannot import data: " .. tostring(err))
        return
      end
      local routes, fav, refined = FF.DataCounts(data)
      f:Hide()
      FF.ShowConfirm("Replace current data with the imported "
        .. routes .. " custom route(s), " .. fav
        .. " favorite(s), " .. refined .. " refined route(s) "
        .. "and its settings? Current data is backed up first.",
        function() FF.ApplyDataImport(data, "pre-import") end)
    end)
  else
    f.titleText:SetText(GOLD .. "Import custom route|r")
    f.info:SetText(PARCH .. "Paste a friend's whole Discord "
      .. "message (Ctrl+V) - the FFROUTE code is found "
      .. "automatically, code fences and surrounding text are "
      .. "ignored. A bare FFROUTE2:/FFROUTE1: string works too. "
      .. "Validated before saving.|r")
    if f.rawBtn then f.rawBtn:Hide() end
    f.shareEdit:SetText("")
    f.actionBtn:SetText("Import route")
    f.actionBtn:SetScript("OnClick", function()
      local saved = FF.ImportCustomRouteString(f.shareEdit:GetText())
      if saved then f:Hide() end
    end)
  end
  f:Show()
  FF.FocusEdit(f.shareEdit, mode == "export" or mode == "dataExport")
end

FF.ShowConfirm = function(text, onYes)
  local f = FF.MakeDialog("confirmDialog", "Are you sure?", 400, 170)
  if not f.body then
    f.body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    FF.StyleText(f.body, 12, FF.PARCH_RGB)
    f.body:SetPoint("TOPLEFT", 16, -52)
    f.body:SetPoint("TOPRIGHT", -16, -52)
    f.body:SetJustifyH("LEFT"); f.body:SetWordWrap(true)
    f.yesBtn = GoldButton(f, "Yes", 90, 24)
    f.yesBtn:SetPoint("BOTTOMLEFT", 16, 14)
    f.noBtn = GoldButton(f, "No", 90, 24)
    f.noBtn:SetPoint("LEFT", f.yesBtn, "RIGHT", 8, 0)
    f.noBtn:SetScript("OnClick", function() f:Hide() end)
  end
  f.body:SetText(PARCH .. text .. "|r")
  f.yesBtn:SetScript("OnClick", function()
    f:Hide()
    if onYes then onYes() end
  end)
  f:Show()
end

-- v1.2.8 marker dialog: type buttons + label, position captured
-- when the dialog opens (so typing the label doesn't move it).
FF.ShowMarkerDialog = function()
  local rec = FF.recording
  if not rec then
    Print("Not recording. /ffarm record start, then add markers "
          .. "at NPC/portal/slow-fall spots on the loop.")
    return
  end
  local zone, mapID, x, y = FF.PlayerZonePos()
  if not x or mapID ~= rec.mapID then
    Print("Cannot add marker here - be in " .. rec.zone .. ".")
    return
  end
  local f = FF.MakeDialog("markerDialog", "Add route marker", 480, 250)
  if not f.labelEdit then
    FF.DialogLabel(f, 16, -48, "Marker type")
    f.markerType = "npc"
    local opts = {}
    for _, key in ipairs(FF.MARKER_ORDER) do
      opts[#opts + 1] = { value = key,
        label = FF.MARKER_TYPES[key].label, width = 86 }
    end
    f.typeSeg = FF.MakeSegmented(f, 16, -66, opts,
      function() return f.markerType end,
      function(v) f.markerType = v end, 86)
    FF.DialogLabel(f, 16, -104,
      "Label (NPC name / what to do, shared on export)")
    f.labelEdit = FF.DialogEdit(f, 20, -122, 440)
    f.info = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    FF.StyleText(f.info, 11, FF.MUTED_RGB)
    f.info:SetPoint("TOPLEFT", 16, -154)
    f.info:SetPoint("TOPRIGHT", -16, -154)
    f.info:SetJustifyH("LEFT"); f.info:SetWordWrap(true)
    f.addBtn = GoldButton(f, "Add marker", 120, 24)
    f.addBtn:SetPoint("BOTTOMLEFT", 16, 14)
    f.addBtn:SetScript("OnClick", function()
      if FF.AddRecordMarker(f.markerType, f.labelEdit:GetText(),
                            f._x, f._y) then
        f:Hide()
      end
    end)
    f.cancelBtn = GoldButton(f, "Cancel", 90, 24)
    f.cancelBtn:SetPoint("LEFT", f.addBtn, "RIGHT", 8, 0)
    f.cancelBtn:SetScript("OnClick", function() f:Hide() end)
  end
  f._x, f._y = x, y
  f.labelEdit:SetText("")
  if f.typeSeg and f.typeSeg.Update then f.typeSeg.Update() end
  f.info:SetText(MUTED .. string.format(
    "Marker drops at %.1f, %.1f in %s. It shows on the map and "
    .. "minimap, the nav arrow calls it out as you approach, and "
    .. "it exports with the route.|r", x, y, rec.zone))
  f:Show()
  FF.FocusEdit(f.labelEdit)
end

-- Recording bar (small, movable, only while recording)
FF.ShowRecordBar = function()
  if not FF.recordBar then
    local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    f:SetSize(472, 64)
    f:SetPoint("TOP", UIParent, "TOP", 0, -120)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true); f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    StyleFrame(f)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    FF.StyleText(f.text, 12, FF.GOLD_RGB)
    f.text:SetPoint("TOPLEFT", 12, -8)
    f.text:SetPoint("TOPRIGHT", -12, -8)
    f.text:SetJustifyH("LEFT"); f.text:SetWordWrap(false)
    local add = GoldButton(f, "Add point", 90, 22)
    add:SetPoint("BOTTOMLEFT", 10, 8)
    add._tip = { "Add point",
      "Drop a waypoint here now (/ffarm record point)." }
    add:SetScript("OnClick", function() FF.AddRecordPoint(true) end)
    local marker = GoldButton(f, "Add marker", 104, 22)
    marker:SetPoint("LEFT", add, "RIGHT", 6, 0)
    marker._tip = { "Add marker",
      "Step marker here: talk to NPC / Slow Fall / flight / portal / note (/ffarm record marker)." }
    marker:SetScript("OnClick", function() FF.ShowMarkerDialog() end)
    local stop = GoldButton(f, "Stop & save", 110, 22)
    stop:SetPoint("LEFT", marker, "RIGHT", 6, 0)
    stop._tip = { "Stop & save",
      "Finish recording and name/save the route." }
    stop:SetScript("OnClick", function() FF.StopRecording() end)
    local cancel = GoldButton(f, "Cancel", 80, 22)
    cancel:SetPoint("LEFT", stop, "RIGHT", 6, 0)
    cancel._tip = { "Cancel recording", "Discard the recorded points." }
    cancel:SetScript("OnClick", function() FF.CancelRecording() end)
    f:SetScript("OnUpdate", function(self, elapsed)
      self._t = (self._t or 0) + elapsed
      if self._t >= 0.25 then
        self._t = 0
        if FF.recording then FF.AddRecordPoint(false) end
      end
    end)
    FF.recordBar = f
  end
  FF.recordBar:Show()
  FF.UpdateRecordBar()
end
FF.HideRecordBar = function()
  if FF.recordBar then FF.recordBar:Hide() end
end
FF.UpdateRecordBar = function()
  local f, rec = FF.recordBar, FF.recording
  if not f or not rec then return end
  f.text:SetText(GOLD .. "Recording route|r" .. PARCH .. " - "
    .. rec.zone .. " - lap " .. (#rec.laps + 1) .. ", "
    .. #rec.points .. " pts, " .. #(rec.markers or {})
    .. " markers"
    .. (rec._paused and " (paused: wrong zone)" or "") .. "|r")
end

-- Expanded-row buttons for custom routes (Export/Rename/Delete)
FF.AddCustomRowButtons = function(row, farm, anchor)
  local exportBtn = GoldButton(row, "Export", 76, 22)
  exportBtn:SetPoint("LEFT", anchor, "RIGHT", 6, 0)
  exportBtn._tip = { "Export route",
    "Discord-ready route message for friends to import." }
  exportBtn:SetScript("OnClick", function()
    FF.ShowShareDialog("export", farm)
  end)
  local renameBtn = GoldButton(row, "Rename", 80, 22)
  renameBtn:SetPoint("LEFT", exportBtn, "RIGHT", 6, 0)
  renameBtn._tip = { "Rename / edit",
    "Change name, kind and notes. Waypoints stay." }
  renameBtn:SetScript("OnClick", function()
    local route = FF.FindCustomRoute(farm.customId)
    if route then FF.ShowRouteSaveDialog(nil, route) end
  end)
  local deleteBtn = GoldButton(row, "Delete", 72, 22)
  deleteBtn:SetPoint("LEFT", renameBtn, "RIGHT", 6, 0)
  deleteBtn._tip = { "Delete route",
    "Remove this custom route (asks first)." }
  deleteBtn:SetScript("OnClick", function()
    FF.ShowConfirm("Delete custom route \"" .. farm.name
      .. "\"? Export it first if a friend might want it.",
      function() FF.DeleteCustomRoute(farm) end)
  end)
  return deleteBtn
end

-- Optional keybinds (Bindings.xml): record point / toggle record
BINDING_HEADER_FOREVERFARM = "ForeverFarm"
BINDING_NAME_FOREVERFARM_RECORD_POINT = "Add custom route point"
BINDING_NAME_FOREVERFARM_RECORD_TOGGLE = "Start/stop custom route recording"
BINDING_NAME_FOREVERFARM_RECORD_MARKER = "Add custom route marker"
BINDING_NAME_FOREVERFARM_WAYPOINT_EDIT = "Edit active route waypoints"
BINDING_NAME_FOREVERFARM_WAYPOINT_ADD = "Add waypoint at current position"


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
  local _, baseSize = FF.Appearance()
  size = (size or 12) + math.max(-2, math.min(3, baseSize - 12))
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
    row:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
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

local function NewDetail(row, key, startY)
  local width = (row.GetWidth and row:GetWidth()) or PanelContentWidth()
  local d = { row = row, key = key, width = width, inner = width - 20,
              y = startY or -34, startY = startY or -34, zebra = false }
  function d:Section(title)
    if self.y < self.startY then self.y = self.y - 8 end
    local band = CreateFrame("Frame", nil, self.row, "BackdropTemplate")
    if band.EnableMouse then band:EnableMouse(false) end
    band:SetSize(self.inner, 24)
    band:SetPoint("TOPLEFT", 10, self.y)
    if band.SetBackdrop then
      band:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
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
        band:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background" })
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


-- v1.2.14 quick start: every farm action lives in a wrapping
-- action bar pinned directly under the row header, so Start
-- Farm / Route are visible the moment a row expands - no
-- scrolling to the bottom of a long detail (even at max panel
-- height the old footer could be off-screen). The detail text
-- starts below the bar and scrolls under it in the list.
-- Returns the bar height so the caller can offset the detail.
FF.AddFarmActionBar = function(row, farm, width)
  local specs = {}
  local function Spec(text, w, onClick, tip)
    specs[#specs + 1] = { text = text, w = w,
                          onClick = onClick, tip = tip }
  end
  Spec("Start Farm", 104, function() StartFarm(farm) end)
  if farm.kind == "open" then
    Spec("Macro", 80, function() CreateTargetMacro(farm.name) end)
  end
  Spec(farm.waypoints and "Route" or "Pins", 70,
       function() ShowPins(farm) end)
  if farm.waypoints then
    Spec("Edit waypoints", 118,
      function() FF.StartWaypointEdit(farm) end,
      { "Edit waypoints",
        "Map edit mode: drag numbered dots, click line to add, right-click dot to delete. Save stores a refined override." })
  end
  if farm.custom then
    Spec("Export", 76,
      function() FF.ShowShareDialog("export", farm) end,
      { "Export route",
        "Discord-ready route message for friends to import." })
    Spec("Rename", 80, function()
        local route = FF.FindCustomRoute(farm.customId)
        if route then FF.ShowRouteSaveDialog(nil, route) end
      end,
      { "Rename / edit",
        "Change name, kind and notes. Waypoints stay." })
    Spec("Delete", 72, function()
        FF.ShowConfirm("Delete custom route \"" .. farm.name
          .. "\"? Export it first if a friend might want it.",
          function() FF.DeleteCustomRoute(farm) end)
      end,
      { "Delete route",
        "Remove this custom route (asks first)." })
  end
  if farm.refinedRuns ~= nil then
    Spec("Reset route", 104, function()
        FF.ShowConfirm("Reset \"" .. farm.name
          .. "\" to the original route line? Refinement ("
          .. FF.RefinedLabel(farm) .. ") is discarded.",
          function() FF.ResetRefinedRoute(farm) end)
      end,
      { "Reset to original route",
        "Drop the learned refinement (and auto-accept) for this route." })
  end
  local x, y, rows = 10, -30, 1
  local maxX = (width or PanelContentWidth()) - 10
  for _, spec in ipairs(specs) do
    if x > 10 and x + spec.w > maxX then
      x = 10
      y = y - 28
      rows = rows + 1
    end
    local btn = GoldButton(row, spec.text, spec.w, 22)
    btn:SetPoint("TOPLEFT", x, y)
    if btn.SetFrameLevel and row.GetFrameLevel then
      Safe(btn.SetFrameLevel, btn, (row:GetFrameLevel() or 1) + 30)
    end
    if spec.tip then btn._tip = spec.tip end
    btn:SetScript("OnClick", spec.onClick)
    x = x + spec.w + 6
  end
  return rows * 28 + 2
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
  -- v1.2.13: favorite star owns the far-left column; rank/name
  -- start after it (column header Name aligns at the same x).
  head:SetPoint("TOPLEFT", 30, -6)
  -- Reserve fixed right columns for Travel + g/hr so long titles
  -- truncate (ellipsis) instead of running underneath them.
  head:SetPoint("TOPRIGHT", -192, -6)
  head:SetJustifyH("LEFT")
  head:SetWordWrap(false)
  if head.SetMaxLines then Safe(head.SetMaxLines, head, 1) end
  local effValue, eff = EffectiveValue(farm)
  local travelText = eff.travelHeavy
    and (" · travel-heavy for " .. eff.sessionMin .. "m") or "" 
  if farm.custom then
    head:SetText(string.format("%s%s #%d|r %s%s|r %s· custom %s · %s · %d points%s|r",
      GOLD, expanded and "-" or "+", rank, PARCH, farm.name, MUTED,
      FF.CUSTOM_KINDS[farm.customKind] or farm.customKind or "route",
      farm.zone, #(farm.waypoints or {}), travelText))
  elseif farm.waypoints then
    local top = {}
    for i = 1, math.min(2, #(farm.counts or {})) do
      top[#top + 1] = farm.counts[i].name
    end
    head:SetText(string.format("%s%s #%d|r %s%s|r %s· %s · %d spawns%s|r",
      GOLD, expanded and "-" or "+", rank, PARCH, farm.name, MUTED,
      table.concat(top, ", "), farm.nodes or 0, travelText))
  else
    local badge = ClassBadge(farm)
    head:SetText(string.format("%s%s #%d|r %s%s|r %s· %s · lvl %d%s%s|r",
      GOLD, expanded and "-" or "+", rank, PARCH, farm.name, MUTED, farm.zone, farm.level or 0,
      (badge and (" · [" .. badge .. "]") or ""), travelText))
  end
  -- v1.2.13 favorite star at the FAR LEFT of the row, before
  -- rank/name (v1.2.4: raid-marker star texture, gold filled
  -- when favorited, grey otherwise; own button above the header
  -- strip so clicking never expands the row).
  FF.AddColumnText(headerBtn,
    FF.TravelColText(eff.travelMin, eff.travelFpUnknown), 122, 64, true)
  local star = CreateFrame("Button", nil, row)
  star:SetSize(22, 22)
  star:SetPoint("TOPLEFT", 4, -2)
  if star.SetFrameLevel and row.GetFrameLevel then
    Safe(star.SetFrameLevel, star, (row:GetFrameLevel() or 1) + 60)
  end
  if star.RegisterForClicks then
    Safe(star.RegisterForClicks, star, "AnyUp")
  end
  local starTex = star:CreateTexture(nil, "OVERLAY")
  starTex:SetSize(18, 18)
  starTex:SetPoint("CENTER")
  starTex:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1")
  local function StyleStar(hover)
    local fav = FF.IsFavorite(farm)
    if starTex.SetDesaturated then
      Safe(starTex.SetDesaturated, starTex, not fav)
    end
    if starTex.SetVertexColor then
      if fav then starTex:SetVertexColor(1, 0.82, 0, 1)
      elseif hover then starTex:SetVertexColor(1, 0.9, 0.5, 0.95)
      else starTex:SetVertexColor(0.55, 0.55, 0.55, 0.75) end
    end
    starTex:SetSize(hover and 20 or 18, hover and 20 or 18)
  end
  StyleStar(false)
  star:SetScript("OnClick", function() FF.ToggleFavorite(farm) end)
  star:SetScript("OnEnter", function(self)
    StyleStar(true)
    if GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(FF.IsFavorite(farm)
        and "Remove from Favorites" or "Add to Favorites")
      GameTooltip:Show()
    end
  end)
  star:SetScript("OnLeave", function()
    StyleStar(false)
    if GameTooltip then GameTooltip:Hide() end
  end)
  local gph = headerBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  FF.StyleText(gph, 13, FF.GOLD_RGB, true)
  gph:SetPoint("TOPRIGHT", -40, -6)
  gph:SetWidth(78)
  gph:SetJustifyH("RIGHT")
  gph:SetWordWrap(false)
  local totalValue, stack = FarmValue(farm)
  farm._value, farm._effValue, farm._eff = totalValue, effValue, eff
  -- Header = at-farm g/hr by default; with 'Include travel in
  -- g/hr' on it shows effective incl. travel (expanded row
  -- always labels both).
  gph:SetText(string.format("%s%.1fg|r%s/hr|r", GOLD,
    FF.IncludeTravelGph() and effValue or totalValue, MUTED))
  -- v1.2.14 quick-start play button on every farm row (collapsed
  -- or expanded): one click starts the farm without expanding
  -- or scrolling. Own button above the header strip, like the
  -- star, so clicking it never expands/collapses the row.
  local play = GoldButton(row, ">", 24, 22)
  play:SetPoint("TOPRIGHT", -6, -2)
  if play.SetFrameLevel and row.GetFrameLevel then
    Safe(play.SetFrameLevel, play, (row:GetFrameLevel() or 1) + 60)
  end
  if play.RegisterForClicks then
    Safe(play.RegisterForClicks, play, "AnyUp")
  end
  play._tip = { "Quick start",
    "Start this farm now: target macro, pins/route, navigation and session HUD. No need to expand the row." }
  play:SetScript("OnClick", function() StartFarm(farm) end)
  local height = 26
  if expanded then
    local actionH = FF.AddFarmActionBar(row, farm, PanelContentWidth())
    local d = NewDetail(row, "farm:" .. farm.name, -34 - actionH)
    d:Section("Summary")
    if farm.note and farm.note ~= "" then
      d:Bullet(MUTED .. farm.note .. "|r")
    end
    if farm.slowFall then
      d:Bullet(GOLD .. farm.slowFall .. "|r")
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
    d:Table(PARCH .. "Farm rate|r",
      GOLD .. string.format("%.1fg/hr at farm|r", totalValue), 190)
    d:Table(PARCH .. "Estimated travel|r",
      (eff.travelMin or 0) > 0
        and string.format("%s~%.0fm|r %sfastest route%s|r",
          GOLD, eff.travelMin, MUTED,
          eff.travelFpUnknown
            and " (arrival FP not in known list)" or "")
        or (PARCH .. "in zone|r"), 190)
    d:Table(PARCH .. "Session " .. eff.sessionMin .. " min incl. travel|r",
      string.format("%snet ~%.1fg|r %s(%.1fg/hr eff. incl. travel)|r",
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
    if farm.waypoints and not farm.custom then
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
      if farm.coverage then
        d:Table(PARCH .. "Node coverage|r",
          string.format("%s%.0f%%|r %swithin minimap tracking (~90 yd)|r",
            GOLD, farm.coverage, MUTED), 210)
      end
      if farm.refinedRuns then
        d:Table(PARCH .. "Refined route|r", GOLD
          .. FF.RefinedLabel(farm) .. "|r", 210)
      end
      d:Note(MUTED .. "Coverage loop: ride the line, nodes show on minimap tracking - no need to hit waypoints exactly. Estimate: ~12 min node respawn, 35% competition. Route learning tracks your ridden path and suggests refinements on lap/Stop - nothing applies without Accept.|r")
      d:Table(PARCH .. "Fly to|r", PARCH .. (farm.fp or "?") .. "|r", 190)
    end
    if farm.custom then
      d:Section("Custom route")
      d:Table(PARCH .. "Kind|r", PARCH
        .. (FF.CUSTOM_KINDS[farm.customKind] or farm.customKind or "?")
        .. "|r", 190)
      d:Table(PARCH .. "Waypoints|r", PARCH
        .. #(farm.waypoints or {}) .. " points, ~"
        .. tostring(farm.loopMin) .. " min loop|r", 190)
      if farm.laps and farm.laps > 1 then
        d:Table(PARCH .. "Recorded|r", GOLD
          .. "optimized from " .. farm.laps .. " laps|r", 190)
      end
      if farm.refinedRuns then
        d:Table(PARCH .. "Refined route|r", GOLD
          .. FF.RefinedLabel(farm) .. "|r", 210)
      end
      if farm.author and farm.author ~= "" then
        d:Table(PARCH .. "Author|r", PARCH .. farm.author .. "|r", 190)
      end
      for _, m in ipairs(farm.markers or {}) do
        d:Bullet(GOLD .. FF.MarkerInstruction(m) .. "|r " .. MUTED
          .. string.format("(%.1f, %.1f)|r", m.x or 0, m.y or 0), 11)
      end
      d:Note(MUTED .. "Export shares this route (markers included) "
        .. "as a Discord-ready message; friends paste the whole "
        .. "message into Import. Rename/Delete below.|r")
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
    if not farm.custom then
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
    end  -- not farm.custom (value stack)
    height = d:Finish(12)
  end
  row:SetHeight(height)
  return row, height
end

----------------------------------------------------------------------
-- v0.6.0 dungeon quest tracker. ALL dungeons with uncompleted
-- quests listed by default (tester: at 50+ Deadmines still shows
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
    chainLabel = (open and "-" or "+") .. " Prerequisite chain ("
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
ForeverFarmDebug = { getSort = FF.GetSort,
  toggleSort = FF.ToggleSort, travelColText = FF.TravelColText,
  chainSteps = FF.ChainSteps,
                     nextQuestStep = FF.NextQuestStep,
                     armChainNav = FF.ArmChainNav,
                     renderQuestChain = FF.RenderQuestChain,
                     isFavorite = FF.IsFavorite,
                     toggleFavorite = FF.ToggleFavorite,
                     advanceRoutePoint = FF.AdvanceRoutePoint,
                     updateMinimapRoute = FF.UpdateMinimapRoute,
                     startFarm = StartFarm,
                     setNavTarget = SetNavTarget,
                     travelPlan = TravelPlan,
                     navDest = function() return navDest end,
                     updateNavArrow = function() return UpdateNavArrow() end,
                     sessionStats = SessionStats,
                     sessionTiming = FF.SessionTiming,
                     checkSessionArrival = FF.CheckSessionArrival,
                     session = function() return session end,
                     corpseRun = function() return FF.corpseRun end,
                     syncActiveRoute = FF.SyncActiveRoute,
                     addWaypointHere = FF.AddWaypointHere,
                     editActiveWaypoints = FF.EditActiveWaypoints,
                     activeRouteFarm = FF.ActiveRouteFarm,
                     editState = function() return FF.editState end,
                     hud = function() return hud end,
                     onPlayerDeath = FF.OnPlayerDeath,
                     onPlayerResurrect = FF.OnPlayerResurrect,
                     checkCorpseState = FF.CheckCorpseState,
                     filteredFarms = FilteredFarms }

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
      local tMin, tFp = TravelMinutes({ zone = d.zone })
      rows[#rows + 1] = { dungeon = d, total = total,
        remaining = remaining, xpLeft = xpLeft, goldLeft = goldLeft,
        quests = quests, charLevel = charLevel,
        travelMin = tMin, travelFpUnknown = tFp }
    end
  end
  local qSort = FF.GetSort("quests")
  FF.SortBy(rows, qSort, function(r)
    if qSort.key == "name" then return r.dungeon.name:lower() end
    if qSort.key == "level" then return r.dungeon.minLevel or 0 end
    if qSort.key == "travel" then return r.travelMin or 0 end
    return r.charLevel >= 60 and r.goldLeft or r.xpLeft
  end, function(r) return r.dungeon.name:lower() end)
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
  head:SetPoint("TOPRIGHT", -240, -6)
  head:SetJustifyH("LEFT")
  head:SetWordWrap(false)
  if head.SetMaxLines then Safe(head.SetMaxLines, head, 1) end
  FF.AddColumnText(headerBtn,
    FF.TravelColText(rowData.travelMin, rowData.travelFpUnknown),
    112, 64, true)
  FF.AddColumnText(headerBtn,
    string.format("%d-%d", d.minLevel, d.maxLevel), 182, 52, true)
  head:SetText(string.format("%s%s #%d|r %s%s|r %s· %d/%d quests left|r",
    GOLD, expanded and "-" or "+", rank, PARCH, d.name, MUTED,
    rowData.remaining, rowData.total))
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
-- v1.2.0-dev Dungeons > Gold: estimated gold per full-clear run =
-- coin + trash vendor + expected BoEs (AH) + disenchant value.
-- Party size selector: loot split per person, clear-time scaling,
-- 5 runs/hour instance cap, solo feasibility at your level.
-- BoE/DE reprice from active scan via representative items;
-- disenchant counted only with Enchanting, else shown as potential.
-- All figures are modeled estimates (ForeverFarmDungeonGold).
----------------------------------------------------------------------
FF.DungeonGoldRows = function()
  local rows = {}
  local party = (db and db.settings and db.settings.dungeonPartySize) or 1
  party = math.max(1, math.min(5, party))
  local charLevel = Safe(UnitLevel, "player") or
    (db and db.character and db.character.level) or 60
  local hasEnchanting = KnowsProfession("Enchanting")
  local prices = AHPriceByName()
  local timeFactor = { 1, 0.72, 0.58, 0.50, 0.44 }
  local goldByName, questByName = {}, {}
  for _, g in ipairs(ForeverFarmDungeonGold or {}) do goldByName[g.name] = g end
  for _, d in ipairs(ForeverFarmDungeonQuests or {}) do questByName[d.name] = d end
  for name, g in pairs(goldByName) do
    local d = questByName[name] or { name = name, minLevel = 0,
      maxLevel = 60, zone = "?", x = 50, y = 50 }
    local searchOk = searchText == "" or
      name:lower():find(searchText, 1, true) or
      (d.zone or ""):lower():find(searchText, 1, true)
    if searchOk then
      -- BoE value: scan-priced representative items where available,
      -- else expected count x bundled average. After 5% AH cut.
      local boe, boePriced = 0, false
      for _, it in ipairs(g.boeItems or {}) do
        local unit = prices[it[1]]
        if unit then boe = boe + unit * 0.95 * it[2]; boePriced = true end
      end
      if not boePriced then boe = (g.boeQty or 0) * (g.boeAvg or 0) * 0.95 end
      -- Disenchant value: scan-priced mats where available.
      local de, dePriced = 0, false
      for _, it in ipairs(g.deItems or {}) do
        local unit = prices[it[1]]
        if unit then de = de + unit * 0.95 * it[2]; dePriced = true end
      end
      if not dePriced then de = (g.deQty or 0) * (g.deAvg or 0) * 0.95 end
      local coin, trash = g.coin or 0, g.trash or 0
      local total = coin + trash + boe + (hasEnchanting and de or 0)
      local clearMin = (g.clearMin or 30) * (timeFactor[party] or 1)
      -- Below the dungeon's level range a "clear" is a group run at
      -- level: slower, and solo is not feasible.
      local atLevel = charLevel < (d.maxLevel or 60) + 5
      if atLevel and party == 1 then clearMin = clearMin * 2 end
      local runsPerHour = math.min(5, 60 / math.max(clearMin, 1))
      local perPerson = total / party
      local feasibility
      if party >= 4 then feasibility = "group clear"
      elseif charLevel >= (d.maxLevel or 60) + 10 then
        feasibility = g.solo == "full" and "solo full clear at your level"
          or g.solo == "partial" and "solo partial (trash/early bosses)"
          or "bring a group for a full clear"
        if party > 1 then feasibility = feasibility .. "; easy with " .. party end
      elseif charLevel >= (d.minLevel or 0) then
        feasibility = party == 1 and "at level: solo not advised"
          or "at level: group run"
      else
        feasibility = "above your level"
      end
      rows[#rows + 1] = {
        dungeon = d, gold = g, party = party, charLevel = charLevel,
        coin = coin, trash = trash, boe = boe, de = de,
        boePriced = boePriced, dePriced = dePriced,
        hasEnchanting = hasEnchanting, total = total,
        perPerson = perPerson, clearMin = clearMin,
        runsPerHour = runsPerHour,
        gph = perPerson / 10000 * runsPerHour,
        feasibility = feasibility,
        travelMin = select(1, TravelMinutes({ zone = d.zone })),
        travelFpUnknown = select(2, TravelMinutes({ zone = d.zone })),
      }
    end
  end
  local gSort = FF.GetSort("dunggold")
  FF.SortBy(rows, gSort, function(r)
    if gSort.key == "name" then return r.dungeon.name:lower() end
    if gSort.key == "travel" then return r.travelMin or 0 end
    return r.gph or 0
  end, function(r) return r.dungeon.name:lower() end)
  return rows
end

FF.BuildDungeonGoldRow = function(parent, rowData, rank, y)
  local d, g = rowData.dungeon, rowData.gold
  local expanded = expandedName == ("dunggold:" .. d.name)
  local row = CreateFrame("Button", nil, parent, "BackdropTemplate")
  row:SetSize(PanelContentWidth(), 26)
  row:SetPoint("TOPLEFT", 0, y)
  FF.StyleRow(row, expanded)
  local headerBtn = MakeRowHeader(row, "dunggold:" .. d.name)
  local head = headerBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  FF.StyleText(head, 13, FF.PARCH_RGB)
  head:SetPoint("TOPLEFT", 10, -6)
  head:SetPoint("TOPRIGHT", -182, -6)
  head:SetJustifyH("LEFT"); head:SetWordWrap(false)
  FF.AddColumnText(headerBtn,
    FF.TravelColText(rowData.travelMin, rowData.travelFpUnknown),
    112, 64, true)
  if head.SetMaxLines then Safe(head.SetMaxLines, head, 1) end
  head:SetText(string.format("%s%s #%d|r %s%s|r %s· lvl %d-%d · %s|r",
    GOLD, expanded and "-" or "+", rank, PARCH, d.name, MUTED,
    d.minLevel or 0, d.maxLevel or 0, d.zone or ""))
  local val = headerBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  FF.StyleText(val, 13, FF.GOLD_RGB, true)
  val:SetPoint("TOPRIGHT", -10, -6)
  val:SetWidth(98); val:SetJustifyH("RIGHT"); val:SetWordWrap(false)
  val:SetText(string.format("%s%.1fg|r%s/hr pp|r", GOLD, rowData.gph, MUTED))
  local height = 26
  if expanded then
    local det = NewDetail(row, "dunggold:" .. d.name)
    det:Section("Estimated per run (full clear)")
    det:Table(PARCH .. "Coin from mobs|r " .. MUTED ..
      "(~" .. (g.mobs or 0) .. " mobs)|r", GOLD .. Money(rowData.coin) .. "|r", 130)
    det:Table(PARCH .. "Trash loot (vendor)|r",
      GOLD .. Money(rowData.trash) .. "|r", 130)
    det:Table(PARCH .. "BoEs on AH|r " .. MUTED .. "(expected, after cut" ..
      (rowData.boePriced and ", scan-priced" or ", modeled avg") .. ")|r",
      GOLD .. Money(rowData.boe) .. "|r", 130)
    if rowData.hasEnchanting then
      det:Table(PARCH .. "Disenchant|r " .. MUTED .. "(after cut" ..
        (rowData.dePriced and ", scan-priced" or ", modeled avg") .. ")|r",
        GOLD .. Money(rowData.de) .. "|r", 130)
    else
      det:Table(MUTED .. "Disenchant potential (needs Enchanting)|r",
        MUTED .. Money(rowData.de) .. "|r", 130)
    end
    det:Table(GOLD .. "Total per run|r",
      GOLD .. Money(rowData.total) .. "|r", 130)
    det:Section("Party of " .. rowData.party)
    det:Table(PARCH .. "Per person per run|r",
      GOLD .. Money(rowData.perPerson) .. "|r", 130)
    det:Table(PARCH .. "Clear time (est.)|r",
      string.format("%s~%.0f min|r %s· %.1f runs/hr (cap 5)|r",
        GOLD, rowData.clearMin, MUTED, rowData.runsPerHour), 190)
    det:Table(GOLD .. "Per person|r",
      GOLD .. string.format("%.1fg/hr|r", rowData.gph), 130)
    det:Bullet(PARCH .. rowData.feasibility .. "|r")
    det:Note(MUTED .. "Modeled estimates: trash/coin/BoE/DE yields are " ..
      "Classic-bracket averages, not measured Forever data. Actual " ..
      "depends on clear speed, drops and AH sell-through.|r")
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

if ForeverFarmDebug then
  ForeverFarmDebug.dungeonGoldRows = FF.DungeonGoldRows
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
  local pSort = FF.GetSort("profs")
  if pSort.key == "profit" and pSort.dir < 0 then
    -- default: profit x frequency score, unknown-profit last
    table.sort(rows, function(a, b)
      local ap, bp = a.profit ~= nil, b.profit ~= nil
      if ap ~= bp then return ap end
      if a.score ~= b.score then return a.score > b.score end
      return a.rec.skill > b.rec.skill
    end)
  else
    FF.SortBy(rows, pSort, function(r)
      if pSort.key == "name" then return r.rec.name:lower() end
      if pSort.key == "freq" then return r.freq or -1 end
      return r.profit or -1e18
    end, function(r) return r.rec.name:lower() end)
  end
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
  local cSort = FF.GetSort("profs")
  FF.SortBy(rows, cSort, function(r)
    if cSort.key == "name" then return r.rec.name:lower() end
    if cSort.key == "freq" then return r.freq or -1 end
    return r.profit or -1e18
  end, function(r) return r.rec.name:lower() end)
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
  head:SetPoint("TOPRIGHT", -182, -6)
  head:SetJustifyH("LEFT")
  head:SetWordWrap(false)
  if head.SetMaxLines then Safe(head.SetMaxLines, head, 1) end
  FF.AddColumnText(headerBtn,
    rowData.freq and tostring(rowData.freq) or "?", 112, 64, true)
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
    sub = string.format("%s · skill %d%s · %s",
      rec.prof, rec.skill,
      rowData.skillGap and (" (+" .. rowData.skillGap .. " to learn)") or "",
      acq)
  else
    sub = string.format("%s · %s x%d",
      rowData.verdict, ItemName(rec.product),
      rec.qty * rowData.capCrafts)
  end
  head:SetText(string.format("%s%s #%d|r %s%s|r %s· %s|r",
    GOLD, expanded and "-" or "+", rank, PARCH, rec.name, MUTED, sub))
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
  local rSort = FF.GetSort("reps")
  table.sort(rows, function(a, b)
    -- featured faction pinned only in the default rep-left view;
    -- an explicit Name sort is purely alphabetical
    if rSort.key == "rep" and a.fac.featured ~= b.fac.featured then
      return a.fac.featured
    end
    local av, bv
    if rSort.key == "name" then
      av, bv = a.fac.name:lower(), b.fac.name:lower()
    else
      av, bv = a.remaining or 999999, b.remaining or 999999
    end
    if av ~= bv then
      if rSort.dir >= 0 then return av < bv end
      return av > bv
    end
    return a.fac.name:lower() < b.fac.name:lower()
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
    GOLD, expanded and "-" or "+", rank, PARCH, fac.name,
    fac.featured and " (featured)" or "", MUTED, standingText))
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
    if key == "includeTravelGph" then
      RefreshPanel(); UpdateHUD()
    end
    if key == "navFacingTint" and FF.ApplyNavArrowStyle then
      FF.ApplyNavArrowStyle()
    end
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
    if type(sh) == "number" and sh + 30 > h then h = sh + 30 end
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
  -- v1.2.20 route line appearance: color presets + custom color
  -- wheel, thickness and opacity sliders, live preview swatch/line.
  -- Applies to world map, minimap, dots, arrows, preview/edit.
  local routeRow = CreateFrame("Frame", nil, child)
  routeRow:SetSize(PanelContentWidth(), 178)
  routeRow:SetPoint("TOPLEFT", 0, y)
  local routeHead = routeRow:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  DetailFont(routeHead, 13)
  routeHead:SetPoint("TOPLEFT", 10, -4)
  routeHead:SetText(GOLD .. "Route line|r")
  local routeSeg
  local customBtn = GoldButton(routeRow, "Custom color...", 132, 24)
  customBtn:SetPoint("TOPLEFT", 10, -58)
  customBtn._tip = { "Custom color",
    "Open the color wheel and pick any route line color. "
    .. "Cancel restores the previous color." }
  -- Preview: outline + core line at the chosen thickness/opacity,
  -- with a swatch dot and hex readout.
  local preview = CreateFrame("Frame", nil, routeRow)
  preview:SetSize(170, 24)
  preview:SetPoint("TOPLEFT", 154, -58)
  local previewOutline = preview:CreateTexture(nil, "BACKGROUND")
  previewOutline:SetTexture("Interface\\Buttons\\WHITE8X8")
  previewOutline:SetPoint("LEFT", 0, 0)
  local previewLine = preview:CreateTexture(nil, "ARTWORK")
  previewLine:SetTexture("Interface\\Buttons\\WHITE8X8")
  previewLine:SetPoint("LEFT", 0, 0)
  local previewDot = preview:CreateTexture(nil, "OVERLAY")
  previewDot:SetTexture(DOT_TEX)
  previewDot:SetPoint("CENTER", preview, "CENTER", 0, 0)
  local hexLbl = routeRow:CreateFontString(nil, "OVERLAY",
                                            "GameFontNormal")
  DetailFont(hexLbl, 12)
  hexLbl:SetPoint("TOPLEFT", 334, -63)
  local thickLbl = routeRow:CreateFontString(nil, "OVERLAY",
                                              "GameFontNormal")
  DetailFont(thickLbl, 12)
  thickLbl:SetPoint("TOPLEFT", 10, -96)
  local opacityLbl = routeRow:CreateFontString(nil, "OVERLAY",
                                                "GameFontNormal")
  DetailFont(opacityLbl, 12)
  opacityLbl:SetPoint("TOPLEFT", 10, -126)
  local routeNote = routeRow:CreateFontString(nil, "OVERLAY",
                                               "GameFontNormal")
  DetailFont(routeNote, 11)
  routeNote:SetPoint("TOPLEFT", 10, -154)
  routeNote:SetText(MUTED
    .. "Applies live: world map, minimap, waypoint dots, "
    .. "direction arrows, preview/edit lines.|r")
  local function updateRoutePreview()
    local core, outline, thick, opacity = FF.RouteStyle()
    previewOutline:SetSize(170, thick + 2.5)
    previewOutline:SetVertexColor(outline[1], outline[2],
                                  outline[3], opacity * 0.95)
    previewLine:SetSize(170, thick)
    previewLine:SetVertexColor(core[1], core[2], core[3], opacity)
    local dotSize = 8 + thick
    previewDot:SetSize(dotSize, dotSize)
    previewDot:SetVertexColor(core[1], core[2], core[3],
                              math.min(1, opacity + 0.02))
    hexLbl:SetText(PARCH .. string.format(
      "#%02X%02X%02X%s", math.floor(core[1] * 255 + 0.5),
      math.floor(core[2] * 255 + 0.5),
      math.floor(core[3] * 255 + 0.5),
      db.settings.routeColor == "custom" and " custom" or "")
      .. "|r")
    thickLbl:SetText(PARCH .. "Thickness "
      .. string.format("%.1f", thick) .. "px|r")
    opacityLbl:SetText(PARCH .. "Opacity "
      .. math.floor(opacity * 100 + 0.5) .. "%|r")
    if routeSeg and routeSeg.Update then routeSeg.Update() end
    local fs = customBtn.GetFontString
      and Safe(customBtn.GetFontString, customBtn)
    if fs then
      FF.StyleText(fs, 12,
        db.settings.routeColor == "custom"
          and FF.GOLD_RGB or FF.PARCH_RGB)
    end
    if customBtn.SetAlpha then
      customBtn:SetAlpha(
        db.settings.routeColor == "custom" and 1 or 0.85)
    end
  end
  FF._routePreviewUpdate = updateRoutePreview
  routeSeg = FF.MakeSegmented(routeRow, 10, -28, {
    { value = "white", label = "White" },
    { value = "zygor", label = "Zygor" },
    { value = "green", label = "Green" },
    { value = "gold", label = "Gold" },
    { value = "cyan", label = "Cyan" },
    { value = "magenta", label = "Magenta" },
  }, function()
    return (db.settings and db.settings.routeColor) or "white"
  end, function(v)
    db.settings.routeColor = v
    db.settings.routeColorChosen = true
    FF.ApplyRouteStyle()
  end, 80)
  customBtn:SetScript("OnClick", function()
    FF.OpenRouteColorPicker()
  end)
  local routeBuilding = true
  local thickSlider = CreateFrame("Slider", nil, routeRow,
    "OptionsSliderTemplate")
  thickSlider:SetPoint("TOPLEFT", 130, -92)
  thickSlider:SetSize(220, 16)
  thickSlider:SetMinMaxValues(1, 8)
  thickSlider:SetValueStep(0.5)
  if thickSlider.SetObeyStepOnDrag then
    thickSlider:SetObeyStepOnDrag(true)
  end
  thickSlider:SetValue(db.settings.routeThickness or 3.2)
  thickSlider:SetScript("OnValueChanged", function(self, v)
    db.settings.routeThickness =
      FF.ClampRouteValue(v, 1, 8, 3.2)
    if not routeBuilding then FF.ApplyRouteStyle() end
  end)
  local opacitySlider = CreateFrame("Slider", nil, routeRow,
    "OptionsSliderTemplate")
  opacitySlider:SetPoint("TOPLEFT", 130, -122)
  opacitySlider:SetSize(220, 16)
  opacitySlider:SetMinMaxValues(10, 100)
  opacitySlider:SetValueStep(5)
  if opacitySlider.SetObeyStepOnDrag then
    opacitySlider:SetObeyStepOnDrag(true)
  end
  opacitySlider:SetValue(
    math.floor((db.settings.routeOpacity or 0.95) * 100 + 0.5))
  opacitySlider:SetScript("OnValueChanged", function(self, v)
    db.settings.routeOpacity =
      FF.ClampRouteValue((tonumber(v) or 95) / 100, 0.1, 1, 0.95)
    if not routeBuilding then FF.ApplyRouteStyle() end
  end)
  routeBuilding = false
  updateRoutePreview()
  rows[#rows + 1] = routeRow; y = y - 184

  -- v1.2.12 HUD display: font family/size/color + separate scale.
  -- Resizing the HUD frame never changes font size.
  local hudRow = CreateFrame("Frame", nil, child)
  hudRow:SetSize(PanelContentWidth(), 150)
  hudRow:SetPoint("TOPLEFT", 0, y)
  local hudHead = hudRow:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  DetailFont(hudHead, 13)
  hudHead:SetPoint("TOPLEFT", 10, -4)
  hudHead:SetText(GOLD .. "Appearance - panel + HUD font|r")
  FF.MakeSegmented(hudRow, 10, -28, {
    { value = "friz", label = "Friz Quadrata" },
    { value = "arial", label = "Arial Narrow" },
    { value = "morpheus", label = "Morpheus" },
    { value = "skurri", label = "Skurri" },
  }, function() return db.settings.hudFont or "friz" end,
  function(v) db.settings.hudFont = v; FF.ApplyHudStyle(); UpdateHUD(); RefreshPanel() end, 104)
  local sizeLbl = hudRow:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  DetailFont(sizeLbl, 12)
  sizeLbl:SetPoint("TOPLEFT", 10, -62)
  local function sizeText()
    sizeLbl:SetText(PARCH .. "Font size " ..
      (db.settings.hudFontSize or 12) .. "|r")
  end
  sizeText()
  local slider = CreateFrame("Slider", nil, hudRow,
    "OptionsSliderTemplate")
  slider:SetPoint("TOPLEFT", 110, -58)
  slider:SetSize(220, 16)
  slider:SetMinMaxValues(10, 18)
  slider:SetValueStep(1)
  if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
  slider:SetValue(db.settings.hudFontSize or 12)
  slider:SetScript("OnValueChanged", function(self, v)
    db.settings.hudFontSize = math.floor(v + 0.5)
    sizeText(); FF.ApplyHudStyle(); UpdateHUD(); RefreshPanel()
  end)
  FF.MakeSegmented(hudRow, 10, -88, {
    { value = "parchment", label = "Parchment" },
    { value = "gold", label = "Gold" },
    { value = "white", label = "White" },
    { value = "cyan", label = "Cyan" },
    { value = "green", label = "Green" },
  }, function() return db.settings.hudTextColor or "parchment" end,
  function(v)
    db.settings.hudTextColor = v; FF.ApplyHudStyle(); UpdateHUD(); RefreshPanel()
  end, 86)
  FF.MakeSegmented(hudRow, 10, -118, {
    { value = 0.85, label = "Scale 85%" },
    { value = 1, label = "Scale 100%" },
    { value = 1.15, label = "Scale 115%" },
    { value = 1.3, label = "Scale 130%" },
  }, function() return db.settings.hudScale or 1 end,
  function(v) db.settings.hudScale = v; FF.ApplyHudStyle() end, 104)
  rows[#rows + 1] = hudRow; y = y - 156

  local r, h = SettingsTextBlock(child, y, "Character", charLines)
  rows[#rows + 1] = r; y = y - h - 6

  local groups = {
    { "Farming & macro", {
      { "marker", "Skull marker" }, { "pet", "Pet attack" },
      { "mark", "Hunter's Mark" }, { "skinning", "Skinning value" },
      { "stackNodes", "Stack nodes" },
      { "includeTravelGph", "Include travel in g/hr" },
      { "showOtherClasses", "Other classes" } } },
    { "Map & navigation", {
      { "pins", "Map pins" }, { "routeNodes", "Node dots" },
      { "navArrow", "Nav arrow" }, { "useTomTom", "Use TomTom" },
      { "navLock", "Lock arrow" }, { "minimapRoute", "Minimap route" },
      { "navFacingTint", "Facing tint" },
      { "routeLearning", "Route learning" },
      { "recordSmooth", "Smooth custom routes" } } },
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

  -- v1.2.17 Data: persistence lives in account SavedVariables,
  -- so folder-replacement updates keep everything; export/import
  -- + backup/restore + resets for moving or recovering data.
  local dataRow = CreateFrame("Frame", nil, child)
  dataRow:SetSize(PanelContentWidth(), 150)
  dataRow:SetPoint("TOPLEFT", 0, y)
  local dataHead = dataRow:CreateFontString(nil, "OVERLAY",
                                            "GameFontNormal")
  DetailFont(dataHead, 13)
  dataHead:SetPoint("TOPLEFT", 10, -4)
  dataHead:SetText(GOLD .. "Data - saved on your account|r")
  local nRoutes, nFav, nRefined = FF.DataCounts(db)
  local dataInfo = dataRow:CreateFontString(nil, "OVERLAY",
                                            "GameFontHighlight")
  DetailFont(dataInfo, 11)
  dataInfo:SetPoint("TOPLEFT", 10, -26)
  dataInfo:SetPoint("TOPRIGHT", -10, -26)
  dataInfo:SetJustifyH("LEFT"); dataInfo:SetWordWrap(true)
  dataInfo:SetText(MUTED .. nRoutes .. " custom route(s), "
    .. nFav .. " favorite(s), " .. nRefined
    .. " refined route(s), " .. #((db and db.sessions) or {})
    .. " session(s). Stored in account SavedVariables "
    .. "(WTF), not the addon folder - replacing the folder to "
    .. "update keeps all of it. Export a backup string before "
    .. "big changes.|r")
  local function dataBtn(label, x, yy, w, tip, fn)
    local b = GoldButton(dataRow, label, w, 24)
    b:SetPoint("TOPLEFT", x, yy)
    b._tip = tip
    b:SetScript("OnClick", fn)
    return b
  end
  dataBtn("Export data", 10, -62, 110,
    { "Export all data",
      "Copyable FFDATA1 string: custom routes + favorites + settings + refined routes. Save it in a text file/Discord." },
    function() FF.ShowShareDialog("dataExport") end)
  dataBtn("Import data", 128, -62, 110,
    { "Import data",
      "Paste an FFDATA1 string to restore. Current data is backed up first." },
    function() FF.ShowShareDialog("dataImport") end)
  dataBtn("Restore backup", 246, -62, 130,
    { "Restore backup",
      "Undo the last migration/import/reset from the automatic backup copy." },
    function()
      if not (db.backup and db.backup.data) then
        Print("No backup saved yet.")
        return
      end
      FF.ShowConfirm("Restore the automatic backup ("
        .. tostring(db.backup.reason) .. ")? This replaces "
        .. "current custom routes, favorites, settings and "
        .. "refined routes.",
        function() FF.RestoreBackup() end)
    end)
  dataBtn("Reset settings", 10, -94, 120,
    { "Reset settings", "Defaults again. Backup kept." },
    function()
      FF.ShowConfirm("Reset all settings to defaults? "
        .. "Custom routes/favorites are kept; a backup is saved.",
        function() FF.ResetData("settings") end)
    end)
  dataBtn("Clear favorites", 138, -94, 124,
    { "Clear favorites + refined",
      "Unstar everything and drop refined-route overrides. Backup kept." },
    function()
      FF.ShowConfirm("Clear favorites and refined routes? "
        .. "A backup is saved first.",
        function() FF.ResetData("favorites") end)
    end)
  dataBtn("Delete custom", 270, -94, 116,
    { "Delete custom routes",
      "Remove every recorded/imported route. Backup kept - export first if unsure." },
    function()
      FF.ShowConfirm("Delete all " .. nRoutes
        .. " custom route(s)? A backup is saved first, and "
        .. "Export data gives you a copy to keep.",
        function() FF.ResetData("custom") end)
    end)
  dataBtn("Factory reset", 394, -94, 110,
    { "Factory reset",
      "Settings, favorites, refined + custom routes and sessions. Backup kept." },
    function()
      FF.ShowConfirm("Factory reset ALL ForeverFarm data? "
        .. "A backup is saved first (Restore backup undoes it).",
        function() FF.ResetData("all") end)
    end)
  rows[#rows + 1] = dataRow; y = y - 156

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

  local version = "1.2.21"
  if GetAddOnMetadata then
    version = Safe(GetAddOnMetadata, ADDON, "Version") or version
  end
  local helpLines = {
    MUTED .. "/ffarm|r" .. PARCH .. " panel (last tab) · " ..
      MUTED .. "/ffarm farms|favorites|dungeons|reps|profs|settings|r" ..
      PARCH .. " open tab|r",
    MUTED .. "/ffarm scan|r" .. PARCH .. " re-read character · " ..
      MUTED .. "/ffarm macro <mob>|r" .. PARCH .. " target macro|r",
    MUTED .. "/ffarm record start|point|marker|stop|r" .. PARCH ..
      " record custom route (multi-lap optimizes) · " .. MUTED .. "/ffarm import|r" ..
      PARCH .. " paste a friend's route string|r",
    MUTED .. "/ffarm waypoint edit|add|r" .. PARCH ..
      " edit active route on map / add waypoint at your feet · " ..
      MUTED .. "/ffarm free|r" .. PARCH .. " free-roam session (no farm/route/nav) · " ..
      MUTED .. "/ffarm start|stop|status|r" .. PARCH ..
      " session · " .. MUTED .. "/ffarm clear|r" .. PARCH ..
      " clear map pins/route|r",
    MUTED .. "/ffarm pins [off|force|debug|size]|r" .. PARCH ..
      " · " .. MUTED .. "/ffarm nav [off|lock|scale]|r",
    MUTED .. "/ffarm minimap [show|hide|reset]|r" .. PARCH ..
      " minimap button · " .. MUTED .. "/ffarm size reset|r" ..
      PARCH .. " panel size (drag corner)|r",
    MUTED .. "/ffarm data export|import|restore|r" .. PARCH ..
      " backup/restore all data (Settings > Data)|r",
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
      if b.merge then
        if panelTab == tab then b.merge:Show() else b.merge:Hide() end
      end
      -- page-tab look: active taller/merging, inactive recessed
      b:SetHeight(panelTab == tab and 28 or 24)
      if b.SetAlpha then
        b:SetAlpha(panelTab == tab and 1 or 0.72)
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
    if panelTab == "settings" then
      panel.search:Hide()
      if panel.searchClear then panel.searchClear:Hide() end
    else
      panel.search:Show()
      if panel.searchClear then
        panel.searchClear:SetShown(searchText ~= "")
      end
    end
  end
  for _, dd in ipairs(panel.dropdowns or {}) do dd.UpdateLabel() end
  for _, seg in ipairs(panel.segmented or {}) do seg.Update() end
  if panel.UpdateColumnHeader then panel.UpdateColumnHeader() end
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
        banner:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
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
  elseif panelTab == "dungeons" and dungeonView == "gold" then
    farms = FF.DungeonGoldRows()
    for i, r in ipairs(farms) do
      local rowFrame, h = FF.BuildDungeonGoldRow(child, r, i, y)
      panel.rows[#panel.rows + 1] = rowFrame
      y = y - h - 4
    end
  elseif panelTab == "dungeons" then
    farms = DungeonQuestRows()
    for i, r in ipairs(farms) do
      local rowFrame, h = BuildQuestRow(child, r, i, y)
      panel.rows[#panel.rows + 1] = rowFrame
      y = y - h - 4
    end
  elseif panelTab == "favorites" then
    farms = FilteredFarms()
    if #farms == 0 then
      local empty = CreateFrame("Frame", nil, child, "BackdropTemplate")
      empty:SetSize(PanelContentWidth(), 44)
      empty:SetPoint("TOPLEFT", 0, y)
      FF.StyleRow(empty, false)
      local et = empty:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      FF.StyleText(et, 12, FF.PARCH_RGB)
      et:SetPoint("TOPLEFT", 12, -8)
      et:SetPoint("TOPRIGHT", -12, -8)
      et:SetJustifyH("LEFT"); et:SetWordWrap(true)
      et:SetText(PARCH .. (filterKind == "custom"
        and "No favorite custom routes - star a route under " ..
          "Farms > Custom to pin it here."
        or "No favorites yet - click the star on any " ..
          "farm row in the Farms tab to pin it here.") .. "|r")
      panel.rows[#panel.rows + 1] = empty
      y = y - 48
    end
    for i, f in ipairs(farms) do
      local rowFrame, h = BuildRow(child, f, i, y)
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
  -- Empty state (except Favorites/Settings, handled above)
  if #farms == 0 and panelTab ~= "favorites" and panelTab ~= "settings" then
    local empty = CreateFrame("Frame", nil, child, "BackdropTemplate")
    empty:SetSize(PanelContentWidth(), 44)
    empty:SetPoint("TOPLEFT", 0, y)
    FF.StyleRow(empty, false)
    local et = empty:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    FF.StyleText(et, 12, FF.PARCH_RGB)
    et:SetPoint("TOPLEFT", 12, -8)
    et:SetPoint("TOPRIGHT", -12, -8)
    et:SetJustifyH("LEFT"); et:SetWordWrap(true)
    et:SetText(PARCH .. (searchText ~= ""
      and ("Nothing matches \"" .. searchText ..
           "\" - clear the search box (top right) or change filters.")
      or filterKind == "custom"
      and "No custom routes yet - Record route to make your own, or Import route to add a friend's Discord route message."
      or "Nothing to show here with the current filters - try another filter, or scan the AH for fresh prices.") .. "|r")
    panel.rows[#panel.rows + 1] = empty
    y = y - 48
  end
  -- First-run hint until a real AH scan backs the prices
  if (panelTab == "farms" or panelTab == "favorites")
     and ForeverFarmPrices and ForeverFarmPrices.source == "bundled" then
    local hint = CreateFrame("Frame", nil, child, "BackdropTemplate")
    hint:SetSize(PanelContentWidth(), 36)
    hint:SetPoint("TOPLEFT", 0, y)
    FF.StyleRow(hint, false)
    local ht = hint:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    FF.StyleText(ht, 12, FF.PARCH_RGB)
    ht:SetPoint("TOPLEFT", 12, -6)
    ht:SetPoint("TOPRIGHT", -12, -6)
    ht:SetJustifyH("LEFT"); ht:SetWordWrap(true)
    ht:SetText(GOLD .. "First run:|r" .. PARCH ..
      " prices are bundled estimates. Scan the Auction House with Auctionator or AHledger, close it, and rankings reprice automatically.|r")
    panel.rows[#panel.rows + 1] = hint
    y = y - 40
  end
  child:SetHeight(math.max(1, -y))
  if panel.clearBtn then
    local active = pinsFarm or navState or chainNav
    if panel.clearBtn.SetEnabled then
      Safe(panel.clearBtn.SetEnabled, panel.clearBtn, active and true or false)
    end
    if panel.clearBtn.SetAlpha then
      panel.clearBtn:SetAlpha(active and 1 or 0.45)
    end
  end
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
    or (panelTab == "farms" or panelTab == "favorites")
       and filterKind == "custom"
    and (#farms .. (panelTab == "favorites"
      and " favorite custom routes" or " custom routes")
      .. " \194\183 recorded/imported \194\183 Export shares to Discord")
    or panelTab == "favorites"
    and (#farms .. " favorite farms · ranked by "
      .. (FF.IncludeTravelGph() and "eff. g/hr incl. travel"
          or "at-farm g/hr") .. " · live prices")
    or panelTab == "dungeons" and dungeonView == "gold"
    and (#farms .. " dungeons · estimated gold per run, per person · party of " ..
      ((db.settings and db.settings.dungeonPartySize) or 1))
    or panelTab == "dungeons"
    and (#farms .. " dungeons with quests left · sorted by XP still available · all levels shown")
    or filterKind == "rotation"
    and ("Rotation trio - varied zone+type within ~15% of top; Shuffle for another")
    or (#farms .. " farms · ranked by "
        .. (FF.IncludeTravelGph()
            and "eff. g/hr incl. travel (at-farm rate in rows)"
            or "at-farm g/hr (eff. incl. travel in rows)") ..
        (mine and (" · for " .. (CLASS_NAMES[mine] or mine)) or "") ..
        ((db.settings and db.settings.showOtherClasses)
          and " · other classes shown" or "")))
  if session then
    local st = SessionStats()
    if st.traveling then
      panel.count:SetText(panel.count:GetText() .. string.format(
        "  ·  session: %s traveling %s (farming timer on arrival)",
        session.farm or "farm", FF.FormatDuration(st.travelSecs)))
    else
      panel.count:SetText(panel.count:GetText() .. string.format(
        "  ·  session: %s %02d:%02d farming · %.1fg/hr · %d nodes",
        session.farm or "farm", math.floor(st.farmingSecs / 60),
        st.farmingSecs % 60, st.totalGph, st.nodes))
    end
  end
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
  listLine:SetPoint("TOPLEFT", 16, -216)
  listLine:SetPoint("TOPRIGHT", -16, -216)
  listLine:SetHeight(1)

  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -6, -6)
  local clearBtn = GoldButton(f, "Clear map", 96, 22)
  clearBtn:SetPoint("TOPRIGHT", -42, -12)
  clearBtn:SetScript("OnClick", function() ClearMap() end)
  f.clearBtn = clearBtn
  local freeBtn = GoldButton(f, "Free Farm", 96, 22)
  freeBtn:SetPoint("TOPRIGHT", -146, -12)
  freeBtn:SetScript("OnClick", function() FF.StartFreeFarm() end)
  f.freeBtn = freeBtn

  -- v1.2.4 page tabs: tab row sits on a divider line; the active
  -- tab is taller and merges into the content below (merge strip
  -- covers the divider under it), inactive tabs are recessed.
  local tabDivider = FF.Hairline(f, 16, -84, 100, 0.55)
  tabDivider:ClearAllPoints()
  tabDivider:SetPoint("TOPLEFT", 16, -84)
  tabDivider:SetPoint("TOPRIGHT", -16, -84)
  tabDivider:SetHeight(1)
  local tabDivider2 = FF.Hairline(f, 16, -86, 100, 0.18)
  tabDivider2:ClearAllPoints()
  tabDivider2:SetPoint("TOPLEFT", 16, -86)
  tabDivider2:SetPoint("TOPRIGHT", -16, -86)
  tabDivider2:SetHeight(1)
  local tabs = { "farms", "favorites", "dungeons", "reps", "profs", "settings" }
  f.tabBtns = {}
  local tx = 16
  for _, tab in ipairs(tabs) do
    local w = tab == "settings" and 112 or 100
    local b = GoldButton(f, tab, w, 26)
    b:SetPoint("TOPLEFT", tx, -56)
    local t = tab
    local accent = b:CreateTexture(nil, "OVERLAY")
    accent:SetHeight(3)
    accent:SetPoint("TOPLEFT", 6, -2)
    accent:SetPoint("TOPRIGHT", -6, -2)
    FF.ColorTexture(accent, 1, 0.82, 0, 0.95)
    accent:Hide()
    b.accent = accent
    -- merge strip: panel-dark block over the divider so the
    -- active tab reads as one page with the content area
    local merge = b:CreateTexture(nil, "OVERLAY")
    merge:SetHeight(5)
    merge:SetPoint("BOTTOMLEFT", 3, -3)
    merge:SetPoint("BOTTOMRIGHT", -3, -3)
    FF.ColorTexture(merge, 0.07, 0.055, 0.03, 1)
    merge:Hide()
    b.merge = merge
    b:SetScript("OnClick", function() SetPanelTab(t) end)
    f.tabBtns[tab] = b
    tx = tx + w + 4
  end

  f.dropdowns = {}
  f.segmented = {}
  f.fixedChecks = {}
  f.controlFrames = {}
  f.rows = {}
  local function Dropdown(parent, x, y, w, labelFn, optionsFn, onSelect)
    local dd = MakeDropdown(parent, x, y, w, labelFn, optionsFn, onSelect)
    f.dropdowns[#f.dropdowns + 1] = dd
    return dd
  end
  local function Segmented(parent, x, y, options, getValue, onSelect, btnW)
    local seg = FF.MakeSegmented(parent, x, y, options, getValue,
                              onSelect, btnW)
    f.segmented[#f.segmented + 1] = seg
    return seg
  end
  local function SegLabel(parent, x, y, text, w)
    local lbl = parent:CreateFontString(nil, "OVERLAY",
                                        "GameFontHighlightSmall")
    FF.StyleText(lbl, 11, FF.MUTED_RGB)
    lbl:SetPoint("TOPLEFT", x, y - 6)
    lbl:SetWidth(w or 52)
    lbl:SetJustifyH("LEFT"); lbl:SetWordWrap(false)
    lbl:SetText(MUTED .. text .. "|r")
    return lbl
  end
  local function Check(parent, x, y, key, label)
    local cb = SettingCheck(parent, x, y, key, label)
    f.fixedChecks[#f.fixedChecks + 1] = { key = key, cb = cb }
    return cb
  end
  local function ControlFrame(tab)
    local fr = CreateFrame("Frame", nil, f)
    fr:SetSize(math.max(508, (f:GetWidth() or 560) - 32), 84)
    fr:SetPoint("TOPLEFT", 16, -90)
    f.controlFrames[tab] = fr
    return fr
  end
  local function Hint(parent, text, y)
    local lbl = parent:CreateFontString(nil, "OVERLAY",
                                        "GameFontHighlightSmall")
    FF.StyleText(lbl, 11, FF.MUTED_RGB)
    lbl:SetPoint("TOPLEFT", 2, (y or -56) - 6)
    lbl:SetText(MUTED .. text .. "|r")
    return lbl
  end
  local sessionOptions = {
    { value = 15, label = "15m" }, { value = 30, label = "30m" },
    { value = 60, label = "60m" }, { value = 120, label = "120m" },
  }
  local function SessionSegmented(ctl)
    SegLabel(ctl, 0, -28, "Session", 52)
    Segmented(ctl, 54, -28, sessionOptions,
      function() return (db.settings and db.settings.sessionMinutes) or 60 end,
      function(v) db.settings.sessionMinutes = v; RefreshPanel() end, 52)
  end
  local questSortOptions = {
    { value = "rep", label = "XP/Rep" },
    { value = "level", label = "Level" },
    { value = "zone", label = "Zone" },
  }
  local function QuestSortSegmented(ctl, x, y)
    SegLabel(ctl, x, y, "Quest sort", 72)
    Segmented(ctl, x + 74, y, questSortOptions,
      function() return (db.settings and db.settings.repQuestSort) or "rep" end,
      function(v) db.settings.repQuestSort = v; RefreshPanel() end, 72)
  end

  -- Farms/Favorites type filter. v1.2.13 Custom shows only
  -- recorded/imported routes, with a live count badge.
  local function FarmTypeOptions()
    return {
      { value = "all", label = "Best", width = 48 },
      { value = "open", label = "Open", width = 48 },
      { value = "dungeon", label = "Dungeon", width = 66 },
      { value = "mining", label = "Mining", width = 58 },
      { value = "herbalism", label = "Herb", width = 46 },
      { value = "skinning", label = "Skin", width = 46 },
      { value = "custom", label = "Custom", width = 88,
        labelFn = function()
          return "Custom (" .. #((db and db.customRoutes) or {}) .. ")"
        end,
        tip = { "Custom routes",
          "Only routes you recorded or imported from friends." } },
      { value = "rotation", label = "Rotate", width = 58 },
    }
  end

  -- Farms tab controls: segmented button rows (v1.2.4)
  local farmsCtl = ControlFrame("farms")
  Segmented(farmsCtl, 0, 0, FarmTypeOptions(),
  function() return farmKind end,
  function(v)
    farmKind = v; filterKind = v
    db.settings.farmKind = v
    RefreshPanel()
  end, 70)
  SessionSegmented(farmsCtl)
  local shuffle = GoldButton(farmsCtl, "Shuffle", 76, 24)
  shuffle:SetPoint("TOPLEFT", 274, -28)
  shuffle:SetScript("OnClick", function()
    db.rotationSeed = (db.rotationSeed or 1) + 1
    farmKind = "rotation"; filterKind = "rotation"
    db.settings.farmKind = "rotation"
    RefreshPanel()
  end)
  Check(farmsCtl, 356, -28, "showOtherClasses", "Other classes")
  Hint(farmsCtl, "Click a column header to sort", -56)
  local recordBtn = GoldButton(farmsCtl, "Record route", 110, 24)
  recordBtn:SetPoint("TOPLEFT", 230, -56)
  recordBtn._tip = { "Record custom route",
    "Ride your loop (2+ laps optimizes it, detours pruned); waypoint every ~40 yd, Add marker for NPC/slow-fall steps. /ffarm record start" }
  recordBtn:SetScript("OnClick", function()
    if FF.recording then FF.StopRecording()
    else FF.StartRecording(); if panel then panel:Hide() end end
  end)
  local importBtn = GoldButton(farmsCtl, "Import route", 110, 24)
  importBtn:SetPoint("TOPLEFT", 346, -56)
  importBtn._tip = { "Import custom route",
    "Paste a friend's whole Discord route message (or a bare FFROUTE string). /ffarm import" }
  importBtn:SetScript("OnClick", function()
    FF.ShowShareDialog("import")
  end)

  -- Favorites tab controls (same session ranking as Farms)
  local favCtl = ControlFrame("favorites")
  Segmented(favCtl, 0, 0, FarmTypeOptions(),
  function() return farmKind end,
  function(v)
    farmKind = v; filterKind = v
    db.settings.farmKind = v
    RefreshPanel()
  end, 70)
  SessionSegmented(favCtl)
  Hint(favCtl, "Star farms in the Farms tab to pin them here", -56)

  -- Dungeons tab controls: Gold/Quests + party size segmented
  local questsCtl = ControlFrame("dungeons")
  Segmented(questsCtl, 0, 0, {
    { value = "gold", label = "Gold" },
    { value = "quests", label = "Quests" },
  }, function() return dungeonView end,
  function(v)
    dungeonView = v
    db.settings.dungeonView = v
    RefreshPanel()
  end, 92)
  Segmented(questsCtl, 190, 0, {
    { value = 1, label = "Solo" }, { value = 2, label = "Duo" },
    { value = 3, label = "Trio" }, { value = 4, label = "4" },
    { value = 5, label = "5" },
  }, function()
    return (db.settings and db.settings.dungeonPartySize) or 1
  end,
  function(v) db.settings.dungeonPartySize = v; RefreshPanel() end, 62)
  QuestSortSegmented(questsCtl, 0, -28)
  Check(questsCtl, 300, -28, "questHideDone", "Hide done")
  Check(questsCtl, 396, -28, "questMyLevel", "My lvl")
  Hint(questsCtl, "Gold = coin+trash+BoE+disenchant est. per person", -56)

  -- Reps tab controls (faction sort = column headers)
  local repsCtl = ControlFrame("reps")
  QuestSortSegmented(repsCtl, 0, 0)
  Check(repsCtl, 300, 0, "repGold", "Gold+Rep")
  Hint(repsCtl, "Mobs, quests and turn-ins per faction", -28)

  -- Profs tab controls
  local profsCtl = ControlFrame("profs")
  Segmented(profsCtl, 0, 0, {
    { value = "craft", label = "Craft mats" },
    { value = "buy", label = "Get recipes" },
  }, function() return profView end,
  function(v) profView = v; RefreshPanel() end, 126)
  Segmented(profsCtl, 256, 0, {
    { value = 0, label = "Any" }, { value = 10, label = "10+" },
    { value = 100, label = "100+" }, { value = 1000, label = "1000+" },
  }, function()
    return (db.settings and db.settings.profFreqMin) or 0
  end,
  function(v) db.settings.profFreqMin = v; RefreshPanel() end, 62)
  Segmented(profsCtl, 0, -28, {
    { value = "all", label = "All" }, { value = "ah", label = "AH" },
    { value = "vendor", label = "Vendor" },
    { value = "rep", label = "Rep" },
    { value = "quest", label = "Quest" },
    { value = "drop", label = "Drop" },
    { value = "trainer", label = "Trainer" },
  }, function()
    return (db.settings and db.settings.profSource) or "all"
  end,
  function(v) db.settings.profSource = v; RefreshPanel() end, 70)
  -- Profession filter stays a dropdown: option set is dynamic
  Dropdown(profsCtl, 0, -56, 190,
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
  local profHint = profsCtl:CreateFontString(nil, "OVERLAY",
                                             "GameFontHighlightSmall")
  FF.StyleText(profHint, 11, FF.MUTED_RGB)
  profHint:SetPoint("TOPLEFT", 196, -62)
  profHint:SetText(MUTED .. "Frequency = listed qty|r")

  -- Settings tab controls (price source stays a dropdown: labels
  -- carry scan ages; pin/arrow pick-ones are segmented)
  local settingsCtl = ControlFrame("settings")
  Dropdown(settingsCtl, 0, 0, 344,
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
  refreshBtn:SetPoint("TOPLEFT", 350, 0)
  refreshBtn:SetScript("OnClick", function()
    if ForeverFarmPrices and ForeverFarmPrices.Refresh then
      pcall(ForeverFarmPrices.Refresh, db.settings.priceSource)
      Print(ForeverFarmPrices.Label())
    end
    RefreshPanel()
  end)
  SegLabel(settingsCtl, 0, -28, "Pin", 32)
  Segmented(settingsCtl, 34, -28, {
    { value = "small", label = "Small" },
    { value = "medium", label = "Med" },
    { value = "large", label = "Large" },
  }, function()
    return (db.settings and db.settings.pinSize) or "small"
  end,
  function(v) db.settings.pinSize = v; RefreshPins(false) end, 62)
  SegLabel(settingsCtl, 232, -28, "Arrow", 42)
  Segmented(settingsCtl, 276, -28, {
    { value = "small", label = "S" }, { value = "medium", label = "M" },
    { value = "large", label = "L" }, { value = "xl", label = "XL" },
  }, function()
    return (db.settings and db.settings.navArrowSize) or "medium"
  end,
  function(v)
    db.settings.navArrowSize = v
    if FF.ApplyNavArrowStyle then FF.ApplyNavArrowStyle() end
  end, 52)
  SegLabel(settingsCtl, 0, -56, "Color", 42)
  Segmented(settingsCtl, 44, -56, {
    { value = "green", label = "Green" },
    { value = "gold", label = "Gold" },
    { value = "red", label = "Red" },
    { value = "blue", label = "Blue" },
    { value = "purple", label = "Purple" },
    { value = "white", label = "White" },
  }, function()
    return (db.settings and db.settings.navArrowColor) or "green"
  end,
  function(v)
    db.settings.navArrowColor = v
    if FF.ApplyNavArrowStyle then FF.ApplyNavArrowStyle() end
  end, 70)

  -- Search (list tabs)
  local search = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
  search:SetSize(180, 22)
  search:SetPoint("TOPRIGHT", -42, -146)
  search:SetAutoFocus(false)
  if search.EnableMouse then search:EnableMouse(true) end
  if search.SetFrameLevel and f.GetFrameLevel then
    Safe(search.SetFrameLevel, search, (f:GetFrameLevel() or 1) + 30)
  end
  if search.SetTextInsets then
    Safe(search.SetTextInsets, search, 6, 6, 0, 0)
  end
  search:SetScript("OnMouseDown", function(self) FF.FocusEdit(self) end)
  local searchHint = search:CreateFontString(nil, "OVERLAY",
                                             "GameFontHighlightSmall")
  FF.StyleText(searchHint, 11, FF.MUTED_RGB)
  searchHint:SetPoint("LEFT", 6, 0)
  searchHint:SetText(MUTED .. "Search name / zone / drop...|r")
  local searchClear = GoldButton(f, "x", 22, 22)
  searchClear:SetPoint("LEFT", search, "RIGHT", 2, 0)
  searchClear._tip = { "Clear search", "Clear the search filter." }
  searchClear:Hide()
  searchClear:SetScript("OnClick", function()
    search:SetText("")
    search:ClearFocus()
  end)
  local function SyncSearchHint()
    local has = (search:GetText() or "") ~= ""
    searchHint:SetShown(not has)
    searchClear:SetShown(has)
  end
  search:SetScript("OnTextChanged", function(self)
    searchText = (self:GetText() or ""):lower()
    SyncSearchHint()
    RefreshPanel()
  end)
  search:SetScript("OnEscapePressed", function(self)
    self:SetText("")
    self:ClearFocus()
  end)
  SyncSearchHint()
  f.search = search
  f.searchClear = searchClear

  local count = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  FF.StyleText(count, 11, FF.MUTED_RGB)
  count:SetPoint("TOPLEFT", 16, -178)
  count:SetPoint("TOPRIGHT", -16, -178)
  count:SetJustifyH("LEFT")
  count:SetWordWrap(false)
  if count.SetMaxLines then Safe(count.SetMaxLines, count, 1) end
  f.count = count

  -- v1.2.4 column header row: click to sort asc/desc, arrow on
  -- the active column, active column gold. Travel is its own
  -- right-aligned column before the value column.
  local colHeader = CreateFrame("Frame", nil, f, "BackdropTemplate")
  colHeader:SetSize(PanelContentWidth(), 20)
  colHeader:SetPoint("TOPLEFT", 16, -194)
  if colHeader.SetBackdrop then
    colHeader:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background" })
    colHeader:SetBackdropColor(0.16, 0.11, 0.04, 0.85)
  end
  if colHeader.SetFrameLevel and f.GetFrameLevel then
    Safe(colHeader.SetFrameLevel, colHeader,
         (f:GetFrameLevel() or 1) + 20)
  end
  -- v1.2.13 star column header (Farms/Favorites incl. Custom
  -- filter): small star icon over the row stars; Name header
  -- starts after it. Other lists keep Name at the row text x.
  local colStar = colHeader:CreateTexture(nil, "OVERLAY")
  colStar:SetSize(14, 14)
  colStar:SetPoint("LEFT", 7, 0)
  colStar:SetTexture(
    "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1")
  if colStar.SetVertexColor then
    colStar:SetVertexColor(1, 0.82, 0, 0.9)
  end
  colStar:Hide()
  f.columnStar = colStar
  f.columnBtns = {}
  local function ColumnDefs()
    if panelTab == "settings" then return nil end
    if panelTab == "dungeons" and dungeonView == "gold" then
      return "dunggold", {
        { key = "name", label = "Name", dir = 1, align = "LEFT", left = 10 },
        { key = "travel", label = "Travel", dir = 1, right = 112, width = 64 },
        { key = "gph", label = "g/hr pp", dir = -1, right = 10, width = 98 },
      }
    elseif panelTab == "dungeons" then
      return "quests", {
        { key = "name", label = "Name", dir = 1, align = "LEFT", left = 10 },
        { key = "travel", label = "Travel", dir = 1, right = 112, width = 64 },
        { key = "gold", label = "Gold", dir = -1, right = 10, width = 98 },
        { key = "level", label = "Level", dir = 1, right = 182, width = 52 },
      }
    elseif panelTab == "reps" then
      return "reps", {
        { key = "name", label = "Name", dir = 1, align = "LEFT", left = 10 },
        { key = "rep", label = "Rep left", dir = 1, right = 10, width = 118 },
      }
    elseif panelTab == "profs" then
      return "profs", {
        { key = "name", label = "Name", dir = 1, align = "LEFT", left = 10 },
        { key = "freq", label = "Frequency", dir = -1, right = 112, width = 64 },
        { key = "profit", label = "Profit", dir = -1, right = 10, width = 98 },
      }
    end
    return panelTab == "favorites" and "favorites" or "farms", {
      { key = "name", label = "Name", dir = 1, align = "LEFT", left = 30 },
      { key = "travel", label = "Travel", dir = 1, right = 122, width = 64 },
      { key = "gph", label = "g/hr", dir = -1, right = 40, width = 78 },
    }
  end
  f.UpdateColumnHeader = function()
    for _, b in ipairs(f.columnBtns or {}) do
      b:Hide(); b:SetParent(nil)
    end
    f.columnBtns = {}
    local list, cols = ColumnDefs()
    if not cols then colHeader:Hide(); return end
    colHeader:Show()
    if f.columnStar then
      f.columnStar:SetShown(panelTab == "farms"
                            or panelTab == "favorites")
    end
    colHeader:SetWidth(PanelContentWidth())
    local sort = FF.GetSort(list)
    for _, col in ipairs(cols) do
      local active = sort.key == col.key
      local arrow = active and (sort.dir >= 0 and " ^" or " v") or ""
      local b = CreateFrame("Button", nil, colHeader)
      b:SetHeight(20)
      if col.align == "LEFT" then
        b:SetPoint("TOPLEFT", col.left or 10, 0)
        b:SetWidth(220)
      else
        b:SetPoint("TOPRIGHT", -(col.right - (col.width or 64)), 0)
        b:SetWidth(col.width or 64)
      end
      local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      FF.StyleText(fs, 11, active and FF.GOLD_RGB or FF.MUTED_RGB, true)
      fs:SetAllPoints()
      fs:SetJustifyH(col.align == "LEFT" and "LEFT" or "RIGHT")
      fs:SetText((active and GOLD or MUTED) .. col.label .. arrow .. "|r")
      b._tip = { "Sort by " .. col.label,
                 "Click to sort; click again to reverse." }
      b:SetScript("OnEnter", function(self)
        FF.ShowTip(self, self._tip)
      end)
      b:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
      end)
      local key, dir = col.key, col.dir
      b:SetScript("OnClick", function()
        FF.ToggleSort(list, key, dir)
        RefreshPanel()
      end)
      f.columnBtns[#f.columnBtns + 1] = b
    end
  end

  local scroll = CreateFrame("ScrollFrame", "ForeverFarmScroll", f, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 16, -220)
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
    local tabW = math.floor((w - 32 - (#tabs - 1) * 4) / #tabs)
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
    if f.columnHeader then f.columnHeader:SetWidth(PanelContentWidth()) end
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
                      "QUEST_TURNED_IN", "QUEST_LOG_UPDATE",
                      "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED",
                      "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
                      "UNIT_SPELLCAST_SUCCEEDED" }) do
  SafeRegisterEvent(frame, ev)
end

local function OnEventHandler(_, event, ...)
  if event == "ADDON_LOADED" then
    if (...) ~= ADDON then return end
    db = ForeverFarmDB
    FF.MigrateDB()
    db.sessions = db.sessions or {}
    db.mobNames = db.mobNames or {}
    db.settings = db.settings or {}
    FF.FillSettingDefaults()
    db.favorites = db.favorites or {}
    db.customRoutes = db.customRoutes or {}
    db.refinedRoutes = db.refinedRoutes or {}
    db.routeAutoRefine = db.routeAutoRefine or {}
    FF.RebuildCustomFarms()
    dungeonView = db.settings.dungeonView or "quests"
    panelTab = db.settings.panelTab or "farms"
    if panelTab == "quests" then panelTab = "dungeons" end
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
    Print("v1.2.21 loaded. /ffarm for the panel (Farms/Favorites/Dungeons/Reps/Profs/Settings), /ffarm help for commands.")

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

  elseif event == "ZONE_CHANGED_NEW_AREA" or event == "ZONE_CHANGED" then
    -- Travel legs advance on zone entry even when the arrow is
    -- hidden (TomTom mode / navArrow off): drive one update tick.
    if navDest and navDest.isLeg then pcall(UpdateNavArrow) end
    if FF.CheckSessionArrival then pcall(FF.CheckSessionArrival) end
    pcall(RefreshPins, false)

  elseif event == "QUEST_TURNED_IN" then
    -- v1.1.0 chain navigation auto-advance.
    local turnedId = ...
    pcall(FF.ChainNavAdvance, turnedId)
    if panel and panel:IsShown()
       and (panelTab == "dungeons" or panelTab == "reps") then
      RefreshPanel()
    end

  elseif event == "QUEST_LOG_UPDATE" then
    -- Fallback if QUEST_TURNED_IN is unknown on this client:
    -- advance only when the navigated quest now reads complete.
    if chainNav and QuestDone(chainNav.currentId) then
      pcall(FF.ChainNavAdvance, chainNav.currentId)
    end

  elseif event == "PLAYER_DEAD" then
    pcall(FF.OnPlayerDeath, "PLAYER_DEAD")
  elseif event == "PLAYER_UNGHOST" then
    pcall(FF.OnPlayerResurrect, "PLAYER_UNGHOST")
  elseif event == "PLAYER_ALIVE" then
    -- Fires on release-spirit too: only a real resurrect (alive
    -- and not ghost) resumes the route.
    if FF.corpseRun and not FF.IsDeadOrGhost() then
      pcall(FF.OnPlayerResurrect, "PLAYER_ALIVE")
    elseif not FF.corpseRun and FF.IsDeadOrGhost() then
      pcall(FF.OnPlayerDeath, "PLAYER_ALIVE-ghost")
    end
  elseif event == "PLAYER_ENTERING_WORLD" then
    if FF.CheckCorpseState then pcall(FF.CheckCorpseState) end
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

  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    -- v1.2.7 node counter: every session type, per-profession.
    if session then
      local unit, _, spellID = ...
      if unit == "player" and spellID and not IsSecret(spellID) then
        local prof = FF.GATHER_SPELL_IDS[spellID]
        if not prof then
          local spellName = nil
          if C_Spell and C_Spell.GetSpellName then
            spellName = Safe(C_Spell.GetSpellName, spellID)
          end
          if not spellName and GetSpellInfo then
            spellName = Safe(GetSpellInfo, spellID)
          end
          if spellName == "Mining" or spellName == "Herbalism"
             or spellName == "Skinning" or spellName == "Fishing" then
            prof = spellName
          end
        end
        if prof and FF.RecordNodeHit(prof, "spell") then
          UpdateHUD()
        end
      end
    end

  elseif event == "CHAT_MSG_LOOT" then
    if not session then return end
    local msg = ...
    if msg and not IsSecret(msg) then
      -- Own loot only: "You receive loot/item: ..." Party members'
      -- loot and crafted items ("You create:") are not farm income.
      if msg:match("^You receive") or msg:match("^You loot") then
        FF.NoteSessionActivity()
        local itemID = msg:match("|Hitem:(%d+)")
        if itemID then
          itemID = tonumber(itemID)
          local count = tonumber(msg:match("x(%d+)%.?$")) or 1
          session.loot[itemID] = (session.loot[itemID] or 0) + count
          local nm = msg:match("|h%[(.-)%]|h")
          if nm then
            session.lootNames = session.lootNames or {}
            session.lootNames[itemID] = nm
            -- v1.2.7 loot fallback + gathered marking. Ore/herb
            -- yield counts on any session if no spellcast counted
            -- the tap; leather/hide only on gathering/free/skinning
            -- sessions (mobs drop it too). Dedupe in RecordNodeHit
            -- stops spellcast + loot double-counting one tap, and
            -- collapses ore+stone+crystal lines into one count.
            local gprof = FF.ClassifyGatherLoot(nm)
            local nowGT = (GetTime and Safe(GetTime)) or time()
            local recentNode = session._lastNodeAt
              and (nowGT - session._lastNodeAt) >= 0
              and (nowGT - session._lastNodeAt) < 6
            local fallbackOK = gprof and (gprof ~= "Skinning"
              or session.gathering or session.type == "free"
              or session.prof == "Skinning" or session.kind == "skinning")
            local counted = false
            if fallbackOK then
              counted = FF.RecordNodeHit(gprof, "loot", nowGT)
            end
            if counted or recentNode or (fallbackOK and gprof) then
              -- Yield of a node tap (counted now, or spellcast
              -- counted it moments ago): tag in the loot ledger.
              if counted or recentNode then
                session.lootGathered = session.lootGathered or {}
                session.lootGathered[itemID] =
                  (session.lootGathered[itemID] or 0) + count
              end
              UpdateHUD()
            end
          end
        end
      end
    end

  elseif event == "CHAT_MSG_MONEY" then
    if not session then return end
    local msg = ...
    if msg and not IsSecret(msg) and msg:match("^You") then
      FF.NoteSessionActivity()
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
  elseif cmd == "quests" or cmd == "dungeons" or cmd == "dungeon" then
    local sub = rest:lower()
    if sub:match("^gold") then dungeonView = "gold"
    elseif sub:match("^quest") then dungeonView = "quests" end
    if db and db.settings then db.settings.dungeonView = dungeonView end
    if not panel then panel = CreatePanel() end
    panel:Show(); SetPanelTab("dungeons"); RefreshPanel()
  elseif cmd == "favorites" or cmd == "favs" or cmd == "fav" then
    if not panel then panel = CreatePanel() end
    panel:Show(); SetPanelTab("favorites"); RefreshPanel()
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
    local sub = rest:lower():gsub("%s+", "")
    if sub == "reset" then
      db.settings.hudScale = 1
      db.settings.hudWidth = 320; db.settings.hudHeight = 260
      db.settings.hudFont = "friz"; db.settings.hudFontSize = 12
      db.settings.hudTextColor = "parchment"
      db.settings.hudMinimized = false
      FF.ApplyHudStyle()
      FF.SetHUDHidden(false)
      Print("HUD reset (320x260, expanded). Drag corner to resize frame; font in Settings.")
    elseif sub == "min" or sub == "minimize" then
      db.settings.hudMinimized = not db.settings.hudMinimized
      db.settings.hudHidden = false  -- show, but keep minimized state
      UpdateHUD()
    elseif sub == "show" or sub == "open" then
      FF.SetHUDHidden(false)
      if session then Print("Session HUD shown.")
      else Print("No session running - HUD appears when a farm session starts.") end
    elseif sub == "hide" or sub == "close" then
      FF.SetHUDHidden(true)
      Print("Session HUD hidden"
            .. (session and " (session still running). /ffarm hud show to restore." or "."))
    elseif sub == "toggle" or sub == "" then
      local shown = FF.ToggleHUD()
      Print("Session HUD " .. (shown and "shown." or "hidden"
            .. (session and " (session still running)." or ".")))
    else
      Print("Usage: /ffarm hud [show|hide|toggle|min|reset]")
    end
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
  elseif cmd == "waypoint" or cmd == "waypoints"
      or cmd == "editwaypoints" then
    local sub = rest:lower():gsub("%s+", "")
    if cmd == "editwaypoints" or sub == "edit" or sub == "" then
      FF.EditActiveWaypoints()
    elseif sub == "add" or sub == "here" then
      FF.AddWaypointHere()
    else
      Print("Usage: /ffarm waypoint [edit|add] - edit active route on the map, or add a waypoint at your current position.")
    end
  elseif cmd == "record" or cmd == "rec" then
    local sub = rest:lower():gsub("%s+", "")
    local firstWord = rest:lower():match("^(%a+)") or ""
    if sub == "start" or sub == "" then
      if FF.recording then FF.StopRecording() else FF.StartRecording() end
    elseif sub == "stop" or sub == "save" then FF.StopRecording()
    elseif sub == "point" or sub == "add" then
      FF.AddRecordPoint(true)
    elseif firstWord == "marker" or firstWord == "mark" then
      -- /ffarm record marker [npc|slowfall|flight|portal|note] [label]
      local tail = rest:gsub("^%a+%s*", "")
      local mtype = tail:lower():match("^(%a+)")
      if mtype and FF.MARKER_TYPES[mtype] then
        FF.AddRecordMarker(mtype, (tail:gsub("^%a+%s*", "")))
      elseif tail ~= "" then
        FF.AddRecordMarker("note", tail)
      else
        FF.ShowMarkerDialog()
      end
    elseif sub == "cancel" or sub == "discard" then FF.CancelRecording()
    elseif sub == "status" then
      if FF.recording then
        Print("Recording in " .. FF.recording.zone .. ": "
              .. FF.RecordingSummary(FF.recording)
              .. ". /ffarm record point|marker|stop|cancel")
      elseif FF.pendingRoute then
        Print("Recorded route waiting to be saved ("
              .. #FF.pendingRoute.waypoints .. " waypoints"
              .. (FF.pendingRoute.laps and FF.pendingRoute.laps > 1
                  and (", " .. FF.pendingRoute.laps .. " laps, "
                    .. tostring(FF.pendingRoute.pruned or 0)
                    .. " detour points pruned") or "")
              .. "). /ffarm record stop to save it.")
      else
        Print("Not recording. /ffarm record start, ride your loop "
              .. "(2+ laps optimizes it), /ffarm record stop to save.")
      end
    else
      Print("Usage: /ffarm record [start|point|marker|stop|cancel|status]")
    end
  elseif cmd == "import" then
    if rest ~= "" then FF.ImportCustomRouteString(rest)
    else FF.ShowShareDialog("import") end
  elseif cmd == "export" then
    local needle = rest:lower()
    local found = nil
    for _, f in ipairs(FF.CustomFarms()) do
      if needle == "" or f.name:lower():find(needle, 1, true) then
        found = f break
      end
    end
    if found then FF.ShowShareDialog("export", found)
    else
      Print("No custom route to export"
            .. (needle ~= "" and (" matching \"" .. rest .. "\"") or "")
            .. ". Record one with /ffarm record start, or expand a "
            .. "custom route in Farms and hit Export.")
    end
  elseif cmd == "data" then
    local sub = (rest or ""):match("^(%S+)") or ""
    if sub == "export" then FF.ShowShareDialog("dataExport")
    elseif sub == "import" then FF.ShowShareDialog("dataImport")
    elseif sub == "restore" then
      if db and db.backup and db.backup.data then
        FF.ShowConfirm("Restore the automatic backup ("
          .. tostring(db.backup.reason) .. ")?",
          function() FF.RestoreBackup() end)
      else Print("No backup saved yet.") end
    else
      panelTab = "settings"; filterKind = "settings"
      if panel then panel:Show(); RefreshPanel() end
      Print("Data: /ffarm data export|import|restore - or "
            .. "Settings > Data. Data lives in account "
            .. "SavedVariables; updating the addon folder "
            .. "keeps custom routes/favorites/settings.")
    end
  elseif cmd == "free" or cmd == "freefarm" or cmd == "roam" then
    FF.StartFreeFarm()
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
      Print(string.format("Session: %s, %s farming%s, %d kills, nodes %s, %.1fg/hr actual (%s).",
        session.farm, FF.FormatDuration(s.farmingSecs),
        s.travelSecs > 0 and (" (+" .. FF.FormatDuration(s.travelSecs)
          .. " travel excluded)") or "",
        s.kills, s.nodeText, s.totalGph,
        s.gphIncludesTravel and "incl. travel" or "farming time only"))
    else
      Print("No session running. Current mob: " .. (db.currentMob or "none") .. ".")
    end
  else
    Print("Commands:")
    Print("  /ffarm — panel, last tab (Farms/Favorites/Dungeons/Reps/Profs/Settings)")
    Print("  /ffarm farms|favorites|dungeons [gold|quests]|reps|profs|settings — open that tab")
    Print("  /ffarm quests — alias for Dungeons > Quests")
    Print("  /ffarm scan — re-read character info")
    Print("  /ffarm profs [get|craft] — recipes to get (AH/vendor/rep/quest/drop/trainer) / craft vs sell raw")
    Print("  /ffarm reps — reputation guide (mobs/quests/turn-ins per faction)")
    Print("  /ffarm macro <mob> / target / button / hud [show|hide|toggle|min|reset] / clear / classdebug / pins [off|force|debug|size small|medium|large]")
    Print("  /ffarm free — free-roam session HUD, no farm/route/nav (also Free Farm button in panel header)")
    Print("  /ffarm waypoint [edit|add] — edit active route waypoints on the map (HUD Edit waypoints button too), or add a waypoint at your current position")
    Print("  /ffarm record [start|point|marker|stop|cancel|status] — record a custom route (multi-lap optimizes, markers for NPC steps); /ffarm import|export [name] — share routes by copy/paste string")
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
