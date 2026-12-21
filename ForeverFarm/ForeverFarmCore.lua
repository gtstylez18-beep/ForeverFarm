-- ForeverFarmCore.lua — loaded FIRST (see .toc).
-- Bulletproof entry points: registers /ffarm and the minimap button
-- before any data file or the main module runs, so even if a later
-- file errors on load the user still has a working command/button
-- and a chat diagnostic instead of silence. Main module installs
-- its real slash handler into ForeverFarmCore.handler when it loads.

ForeverFarmDB = ForeverFarmDB or {}
ForeverFarmCore = ForeverFarmCore or {}
local Core = ForeverFarmCore

local GOLD = "|cffffd100"
local function Print(msg)
  if DEFAULT_CHAT_FRAME then
    DEFAULT_CHAT_FRAME:AddMessage(GOLD .. "ForeverFarm:|r " .. msg)
  end
end
Core.Print = Print

local function Settings()
  ForeverFarmDB.settings = ForeverFarmDB.settings or {}
  return ForeverFarmDB.settings
end

----------------------------------------------------------------------
-- Slash commands (registered immediately, before anything else)
----------------------------------------------------------------------
SLASH_FOREVERFARM1 = "/ffarm"
SLASH_FOREVERFARM2 = "/foreverfarm"
SlashCmdList = SlashCmdList or {}
SlashCmdList["FOREVERFARM"] = function(input)
  local cmd = ((input or ""):match("^(%S*)") or ""):lower()
  local rest = (input or ""):match("^%S*%s*(.-)$") or ""
  if cmd == "minimap" then
    local sub = rest:lower():gsub("%s+", "")
    local s = Settings()
    if sub == "hide" then
      s.minimapButton = false; Core.EnsureMinimap()
      Print("Minimap button hidden. /ffarm minimap show to restore.")
    elseif sub == "reset" then
      s.minimapButton = true; s.minimapAngle = 215
      Core.EnsureMinimap()
      Print("Minimap button reset to lower-left of the minimap.")
    elseif sub == "show" or sub == "" then
      s.minimapButton = true; Core.EnsureMinimap()
      Print("Minimap button shown (drag to move, right-click = Settings).")
    else
      Print("Usage: /ffarm minimap [show|hide|reset]")
    end
    return
  end
  if Core.handler then
    local ok, err = pcall(Core.handler, input)
    if not ok then
      Print("error handling /ffarm " .. tostring(input) .. ": "
            .. tostring(err))
    end
  else
    Print("main module did not load — check for Lua errors "
          .. "(/console scriptErrors 1), make sure ForeverFarm is "
          .. "enabled and 'Load out of date AddOns' is checked, "
          .. "then /reload. Minimap button + /ffarm minimap still work.")
  end
end

----------------------------------------------------------------------
-- Minimap button (draggable around the rim, persisted angle)
----------------------------------------------------------------------
local DEFAULT_ANGLE = 215  -- degrees, lower-left rim
local btn

local function Position()
  if not btn then return end
  local angle = Settings().minimapAngle or DEFAULT_ANGLE
  local rad = math.rad(angle)
  btn:ClearAllPoints()
  if Minimap then
    local w = Minimap:GetWidth() or 140
    local h = Minimap:GetHeight() or 140
    btn:SetPoint("CENTER", Minimap, "CENTER",
                 math.cos(rad) * (w / 2 + 2),
                 math.sin(rad) * (h / 2 + 2))
  else
    btn:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -120, -120)
  end
end

function Core.EnsureMinimap()
  if not btn then
    local ok, b = pcall(CreateFrame, "Button",
                        "ForeverFarmMinimapButton", Minimap or UIParent)
    if not ok or not b then return nil end
    btn = b
    btn:SetSize(32, 32)
    local icon = btn:CreateTexture(nil, "BACKGROUND")
    icon:SetSize(20, 20); icon:SetPoint("CENTER")
    icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(52, 52); border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    btn:SetScript("OnDragStart", function(self)
      self._dragging = true; self._dragMoved = false
    end)
    btn:SetScript("OnDragStop", function(self)
      self._dragging = false
    end)
    btn:SetScript("OnUpdate", function(self)
      if not self._dragging or not Minimap then return end
      local cx, cy = Minimap:GetCenter()
      if not cx then return end
      local scale = (UIParent and UIParent:GetEffectiveScale()) or 1
      local mx, my = GetCursorPosition()
      mx, my = mx / scale, my / scale
      Settings().minimapAngle = math.deg(math.atan2(my - cy, mx - cx))
      self._dragMoved = true
      Position()
    end)
    btn:SetScript("OnClick", function(self, button)
      if self._dragMoved then self._dragMoved = false; return end
      if button == "RightButton" then
        if IsShiftKeyDown and IsShiftKeyDown() then
          SlashCmdList["FOREVERFARM"]("stop")
        else
          SlashCmdList["FOREVERFARM"]("settings")
        end
      else
        SlashCmdList["FOREVERFARM"]("")
      end
    end)
    btn:SetScript("OnEnter", function(self)
      if GameTooltip then
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(GOLD .. "ForeverFarm|r")
        GameTooltip:AddLine("Left-click: panel (last tab)",
                            0.9, 0.86, 0.75)
        GameTooltip:AddLine("Right-click: Settings tab",
                            0.9, 0.86, 0.75)
        GameTooltip:AddLine("Drag: move around minimap · "
                            .. "Shift+right-click: stop session",
                            0.62, 0.56, 0.44)
        GameTooltip:Show()
      end
    end)
    btn:SetScript("OnLeave", function()
      if GameTooltip then GameTooltip:Hide() end
    end)
  end
  -- Re-assert parent/strata/visibility: a minimap addon loading
  -- after us may have reparented, restacked or hidden the button.
  if Minimap and btn:GetParent() ~= Minimap then
    btn:SetParent(Minimap)
  end
  btn:SetFrameStrata("HIGH")
  if Minimap and Minimap.GetFrameLevel then
    btn:SetFrameLevel((Minimap:GetFrameLevel() or 0) + 10)
  end
  Position()
  if Settings().minimapButton == false then btn:Hide()
  else btn:Show() end
  return btn
end

-- Create now, and re-ensure after login / delayed, in case the
-- minimap or a minimap addon was not ready at file load.
pcall(Core.EnsureMinimap)
-- RegisterEvent throws on unknown events; never let that kill load.
function Core.SafeRegisterEvent(frame, event)
  if not frame or not event then return false end
  return (pcall(frame.RegisterEvent, frame, event))
end
local watcherOk, watcher = pcall(CreateFrame, "Frame")
if watcherOk and watcher then
  Core.SafeRegisterEvent(watcher, "PLAYER_LOGIN")
  Core.SafeRegisterEvent(watcher, "PLAYER_ENTERING_WORLD")
  watcher:SetScript("OnEvent", function()
  pcall(Core.EnsureMinimap)
  if C_Timer and C_Timer.After then
    C_Timer.After(2, function() pcall(Core.EnsureMinimap) end)
    C_Timer.After(6, function() pcall(Core.EnsureMinimap) end)
  end
end)
end -- watcher exists
