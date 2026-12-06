-- Regen Timer
-- A single, Blizzard-styled bar that counts down the "five second rule":
-- the time after spending mana until full spirit-based mana regen resumes.
-- Move it via Esc > Edit Mode.

local ADDON_NAME = ...
local DURATION   = 5
local LABEL      = "Mana Regen"
local MANA       = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
local PAIR_WINDOW = 0.5 -- seconds allowed between a cast and its mana drop

local DEFAULT_POS = { point = "CENTER", relPoint = "CENTER", x = 0, y = -160 }

---------------------------------------------------------------------------
-- Frame (default UI look: Blizzard status bar, tooltip border, game fonts)
---------------------------------------------------------------------------
local frame = CreateFrame("Frame", "RegenTimerFrame", UIParent)
frame:SetSize(150, 12)
frame:SetMovable(true)
frame:SetClampedToScreen(true)
frame:SetFrameStrata("MEDIUM")
frame:Hide()

local bar = CreateFrame("StatusBar", nil, frame)
bar:SetAllPoints()
bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
local c = PowerBarColor and PowerBarColor["MANA"]
bar:SetStatusBarColor(c and c.r or 0, c and c.g or 0, c and c.b or 1)
bar:SetMinMaxValues(0, DURATION)
bar:SetValue(0)

local bg = bar:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints()
bg:SetColorTexture(0, 0, 0, 0.5)

local border = CreateFrame("Frame", nil, frame, BackdropTemplateMixin and "BackdropTemplate" or nil)
border:SetPoint("TOPLEFT", -4, 4)
border:SetPoint("BOTTOMRIGHT", 4, -4)
if border.SetBackdrop then
    border:SetBackdrop({
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12,
    })
    border:SetBackdropBorderColor(0.8, 0.8, 0.8, 1)
end

local spark = bar:CreateTexture(nil, "OVERLAY")
spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
spark:SetBlendMode("ADD")
spark:SetSize(16, 28)

local text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
text:SetPoint("CENTER")

---------------------------------------------------------------------------
-- Saved position (stored per Edit Mode layout, like Blizzard frames)
---------------------------------------------------------------------------
local function LayoutKey()
    local ok, info = pcall(function()
        return EditModeManagerFrame and EditModeManagerFrame:GetActiveLayoutInfo()
    end)
    if ok and type(info) == "table" and info.layoutName then
        return info.layoutName
    end
    return "Default"
end

local function ApplyPosition()
    RegenTimerDB = RegenTimerDB or {}
    RegenTimerDB.positions = RegenTimerDB.positions or {}
    local p = RegenTimerDB.positions[LayoutKey()] or DEFAULT_POS
    frame:ClearAllPoints()
    frame:SetPoint(p.point, UIParent, p.relPoint, p.x, p.y)
end

local function SavePosition()
    local point, _, relPoint, x, y = frame:GetPoint(1)
    RegenTimerDB.positions[LayoutKey()] = {
        point = point, relPoint = relPoint,
        x = math.floor(x + 0.5), y = math.floor(y + 0.5),
    }
end

---------------------------------------------------------------------------
-- Timer
---------------------------------------------------------------------------
local endTime, inEditMode = nil, false

local function SetPreview()
    bar:SetValue(DURATION)
    text:SetText(LABEL)
    spark:Hide()
end

local function Stop()
    endTime = nil
    if inEditMode then
        SetPreview()
    else
        frame:Hide()
    end
end

local function Start(t)
    endTime = t + DURATION
    spark:Show()
    frame:Show()
end

frame:SetScript("OnUpdate", function()
    if not endTime then return end
    local remaining = endTime - GetTime()
    if remaining <= 0 then
        Stop()
        return
    end
    local elapsed = DURATION - remaining
    bar:SetValue(elapsed)
    text:SetFormattedText("%s in %.1f", LABEL, remaining)
    spark:SetPoint("CENTER", bar, "LEFT", bar:GetWidth() * (elapsed / DURATION), 0)
end)

---------------------------------------------------------------------------
-- Edit Mode integration
---------------------------------------------------------------------------
local selection
local ok = pcall(function()
    selection = CreateFrame("Frame", nil, frame, "EditModeSystemSelectionTemplate")
end)
if not ok or not selection then
    -- Fallback highlight if the Blizzard template is unavailable.
    selection = CreateFrame("Frame", nil, frame)
    local tex = selection:CreateTexture(nil, "BACKGROUND")
    tex:SetAllPoints()
    tex:SetColorTexture(0.1, 0.45, 0.9, 0.4)
    selection.Label = selection:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    selection.Label:SetPoint("CENTER")
    selection.ShowHighlighted = function(s) tex:SetColorTexture(0.1, 0.45, 0.9, 0.4) end
    selection.ShowSelected   = function(s) tex:SetColorTexture(0.9, 0.75, 0.1, 0.4) end
end
selection.system = { GetSystemName = function() return LABEL end }
selection:SetPoint("TOPLEFT", -6, 6)
selection:SetPoint("BOTTOMRIGHT", 6, -6)
selection:SetFrameLevel(frame:GetFrameLevel() + 10)
selection:EnableMouse(true)
selection:RegisterForDrag("LeftButton")
if selection.Label then selection.Label:SetText(LABEL) end
selection:Hide()

local function Highlight() pcall(selection.ShowHighlighted, selection) end
local function Select()    pcall(selection.ShowSelected, selection) end

selection:SetScript("OnMouseDown", Select)
selection:SetScript("OnDragStart", function()
    Select()
    frame:StartMoving()
end)
selection:SetScript("OnDragStop", function()
    frame:StopMovingOrSizing()
    frame:SetUserPlaced(false)
    SavePosition()
    ApplyPosition()
end)

local function EnterEditMode()
    inEditMode = true
    selection:Show()
    Highlight()
    if not endTime then SetPreview() end
    frame:Show()
end

local function ExitEditMode()
    inEditMode = false
    selection:Hide()
    if not endTime then frame:Hide() end
end

---------------------------------------------------------------------------
-- Events: mana spent by a cast starts the five second timer
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
local lastMana, lastCast, lastDrop = 0, nil, nil

events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
events:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
events:RegisterUnitEvent("UNIT_MAXPOWER", "player")

events:SetScript("OnEvent", function(_, event, unit, arg2)
    if event == "PLAYER_LOGIN" then
        RegenTimerDB = RegenTimerDB or {}
        ApplyPosition()
        lastMana = UnitPower("player", MANA)
        if EventRegistry then
            EventRegistry:RegisterCallback("EditMode.Enter", EnterEditMode, ADDON_NAME)
            EventRegistry:RegisterCallback("EditMode.Exit", ExitEditMode, ADDON_NAME)
        end
        if EditModeManagerFrame then
            -- Revert to "highlighted" when a Blizzard frame gets selected instead.
            pcall(hooksecurefunc, EditModeManagerFrame, "SelectSystem", Highlight)
        end

    elseif event == "EDIT_MODE_LAYOUTS_UPDATED" then
        if RegenTimerDB then ApplyPosition() end

    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local now = GetTime()
        lastCast = now
        if lastDrop and now - lastDrop <= PAIR_WINDOW then
            Start(lastDrop)
            lastDrop = nil
        end

    elseif event == "UNIT_POWER_FREQUENT" or event == "UNIT_MAXPOWER" then
        if event == "UNIT_POWER_FREQUENT" and arg2 ~= "MANA" then return end
        local now = GetTime()
        local cur = UnitPower("player", MANA)
        if cur < lastMana then
            if lastCast and now - lastCast <= PAIR_WINDOW then
                Start(now)
                lastCast = nil
            else
                lastDrop = now
            end
        end
        lastMana = cur
        if endTime and cur >= UnitPowerMax("player", MANA) then
            Stop()
        end
    end
end)

---------------------------------------------------------------------------
-- Slash command: /regentimer reset | test
---------------------------------------------------------------------------
SLASH_REGENTIMER1 = "/regentimer"
SlashCmdList.REGENTIMER = function(msg)
    msg = (msg or ""):lower()
    if msg == "reset" then
        RegenTimerDB.positions[LayoutKey()] = nil
        ApplyPosition()
        print("|cff33aaffRegen Timer|r: position reset.")
    elseif msg == "test" then
        Start(GetTime())
    else
        print("|cff33aaffRegen Timer|r: move it in Esc > Edit Mode.  /regentimer test | reset")
    end
end
