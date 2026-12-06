local addonName, ET = ...

-- Live tooltip preview.
-- Shows a real tooltip frame filled with sample player data while the options
-- window is open, placed exactly the way the live tooltip would be:
--   Default      - WoW's own default anchor (respects other addons' hooks)
--   Follow Mouse - follows the real cursor
--   Smart        - uses the same quadrant logic as the live tooltip
--   Fixed        - sits at the saved anchor and can be DRAGGED to reposition
-- In Follow Mouse / Smart mode the preview parks beside the options window
-- while the cursor is over it, so it never covers the controls being used.

ET.Preview = ET.Preview or {}
local Preview = ET.Preview

local PREVIEW_NAME   = "TooltipAddonPreview"
local CONFIG_NAME    = "TooltipAddonConfigFrame"
local POLL_INTERVAL  = 0.05

local previewFrame   = nil
local caption        = nil
local marker         = nil
local driver         = nil
local refreshPending = false
local dragging       = false
-- Tracked explicitly: Refresh() has to run against a frame that may not be
-- shown yet, so the frame's own visibility can't stand in for "user wants it".
local previewActive  = false
local lastStateKey   = nil

-- Sample values chosen to exercise every optional line without needing a real
-- unit, so the preview works while standing alone in a capital city.
local SAMPLE = {
    name      = "Ravencrest",
    title     = "the Patient",
    realm     = "Silvermoon",
    specClass = "Restoration Druid",
    guild     = "Midnight Vanguard",
    level     = "Level 60 Night Elf Druid",
    faction   = "Alliance",
    guildRank = "Officer",
    target    = "Training Dummy",
    role      = "Healer",
    spec      = "Restoration",
    ilvl      = "245",
    stats     = "|cff3fc7ebHaste|r 6,880  |cffe04848Crit|r 4,210  |cffaa66ffMastery|r 2,100  |cff40d080Vers|r 1,450",
    power     = "12,500 / 12,500 (100%)",
}

local MODE_LABEL = {
    default = "Default (WoW)",
    mouse   = "Follow Mouse",
    smart   = "Smart",
    fixed   = "Fixed Position",
}

-- Helpers
local function GetMode()
    return (TooltipDB and TooltipDB.anchoring) or "default"
end

local function GetConfigFrame()
    local f = _G[CONFIG_NAME]
    if f and f:IsShown() then return f end
    return nil
end

local function CursorOverConfig()
    local cfg = GetConfigFrame()
    return cfg and cfg.IsMouseOver and cfg:IsMouseOver() or false
end

-- Same quadrant test as TooltipAnchoring:SmartAnchor, so the preview flips
-- exactly when the live tooltip would.
local function SmartQuadrant()
    local scale = UIParent:GetEffectiveScale()
    local x, y = GetCursorPosition()
    local h = (x > (GetScreenWidth() * scale) / 2) and "R" or "L"
    local v = (y < (GetScreenHeight() * scale) / 2) and "B" or "T"
    return h .. v
end

local function classColorRGB()
    local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS["DRUID"]
    if color and color.GetRGB then
        local r, g, b = color:GetRGB()
        return r, g, b
    elseif color and color.r then
        return color.r, color.g, color.b
    end
    return 1, 0.49, 0.04
end

-- Frames
local function SaveDraggedPosition(tip)
    if not TooltipDB then return end
    local anchoring = ET.TooltipAnchoring
    if not (anchoring and anchoring.ComputeFixedAnchor) then return end

    local point, x, y = anchoring:ComputeFixedAnchor(tip)
    if not point then return end

    TooltipDB.fixedAnchorPoint = point
    TooltipDB.fixedAnchorX     = x
    TooltipDB.fixedAnchorY     = y

    -- Rebuild the open page so the anchor dropdown and X/Y sliders show the
    -- values the drag just produced.
    if ET.ConfigManager and ET.ConfigManager.ClearCache then
        pcall(ET.ConfigManager.ClearCache)
    end
end

function Preview.Get()
    if previewFrame then return previewFrame end

    previewFrame = CreateFrame("GameTooltip", PREVIEW_NAME, UIParent, "GameTooltipTemplate")
    -- A templated GameTooltip will not lay out or size its lines until it has an
    -- owner; ANCHOR_NONE leaves us free to SetPoint it ourselves.
    previewFrame:SetOwner(UIParent, "ANCHOR_NONE")
    previewFrame:SetFrameStrata("TOOLTIP")
    previewFrame:SetClampedToScreen(true)
    previewFrame:SetMovable(true)
    previewFrame:RegisterForDrag("LeftButton")
    previewFrame:EnableMouse(false)

    previewFrame:SetScript("OnDragStart", function(self)
        if GetMode() ~= "fixed" then return end
        dragging = true
        self:StartMoving()
    end)
    previewFrame:SetScript("OnDragStop", function(self)
        if not dragging then return end
        self:StopMovingOrSizing()
        if self.SetUserPlaced then self:SetUserPlaced(false) end
        dragging = false
        SaveDraggedPosition(self)
        Preview.Refresh()
    end)

    -- Caption above the preview: says what you're looking at and what to do.
    caption = CreateFrame("Frame", nil, previewFrame)
    caption:SetSize(1, 14)
    caption:SetPoint("BOTTOMLEFT", previewFrame, "TOPLEFT", 2, 2)
    caption.text = caption:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    caption.text:SetPoint("BOTTOMLEFT")
    caption.text:SetJustifyH("LEFT")

    -- Crosshair on the screen anchor point the fixed position is measured from.
    marker = CreateFrame("Frame", nil, UIParent)
    marker:SetSize(20, 20)
    marker:SetFrameStrata("TOOLTIP")
    local tex = marker:CreateTexture(nil, "OVERLAY")
    tex:SetAllPoints()
    tex:SetTexture("Interface\\Cursor\\Crosshairs")
    tex:SetVertexColor(1, 0.82, 0)
    marker:Hide()

    -- Driver: notices when the cursor enters/leaves the options window or
    -- crosses a Smart quadrant, and re-places the preview only then.
    driver = CreateFrame("Frame")
    driver.elapsed = 0
    driver:Hide()
    driver:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = self.elapsed + elapsed
        if self.elapsed < POLL_INTERVAL then return end
        self.elapsed = 0
        if not previewActive or dragging then return end

        local mode = GetMode()
        local key = mode
        if mode == "mouse" or mode == "smart" then
            key = key .. (CursorOverConfig() and ":park" or ":live")
            if mode == "smart" then key = key .. ":" .. SmartQuadrant() end
        end
        if key ~= lastStateKey then
            Preview.Refresh()
        end
    end)

    previewFrame:Hide()
    return previewFrame
end

-- Content
local function Fill(tip)
    tip:ClearLines()

    local r, g, b = classColorRGB()

    local classIcon = ""
    if TooltipDB and TooltipDB.showClassIcon and ET.Utils and ET.Utils.GetClassIcon then
        classIcon = ET.Utils:GetClassIcon("DRUID") or ""
        if classIcon ~= "" then classIcon = classIcon .. " " end
    end

    local db = TooltipDB or {}
    local name = SAMPLE.name
    if db.showTitle ~= false then name = name .. " " .. SAMPLE.title end
    if db.showRealm ~= false then name = name .. "-" .. SAMPLE.realm end
    tip:AddLine(classIcon .. name, r, g, b)
    if not db.hideGuildLine then
        tip:AddLine("<" .. SAMPLE.guild .. ">", 0.25, 1, 0.25)
    end
    if db.showLevelLine ~= false then
        tip:AddLine(SAMPLE.level, 1, 1, 1)
    end
    if not db.hideSpecializationAndClassText then
        tip:AddLine(SAMPLE.specClass, r, g, b)
    end
    if not db.hideFactionLine then
        tip:AddLine(SAMPLE.faction, 0, 0.5, 1)
    end
    if not db.hidePvpText then
        tip:AddLine(PVP or "PvP", 1, 1, 1)
    end

    if db.showGuildRank and not db.hideGuildLine then
        tip:AddDoubleLine("Guild Rank:", SAMPLE.guildRank, 1, 1, 0, 0.8, 0.8, 0.8)
    end
    if TooltipDB and TooltipDB.showTarget then
        tip:AddDoubleLine("Target:", SAMPLE.target, 1, 1, 0, 1, 0, 0)
    end
    if TooltipDB and TooltipDB.showRoleIcon then
        local icon = ET.Utils:GetRoleIcon(SAMPLE.role) or ""
        local text = (icon ~= "" and (icon .. " ") or "") .. SAMPLE.role
        tip:AddDoubleLine("Role:", text, 1, 1, 0, 1, 1, 1)
    end
    if TooltipDB and TooltipDB.showSpec then
        tip:AddDoubleLine("Specialization:", SAMPLE.spec, 1, 1, 0, 1, 1, 1)
    end
    if TooltipDB and TooltipDB.showIlvl then
        tip:AddDoubleLine("Item Level:", SAMPLE.ilvl, 1, 1, 0, 1, 1, 1)
    end
    if TooltipDB and TooltipDB.showStats ~= false then
        tip:AddDoubleLine("Stats:", SAMPLE.stats, 1, 1, 0, 1, 1, 1)
    end
    if TooltipDB and TooltipDB.showPower then
        tip:AddDoubleLine("Mana:", SAMPLE.power, 1, 1, 0, 0.31, 0.45, 0.85)
    end
end

-- Placement

-- Put the preview beside the options window (right side, or left if there is
-- no room) so it stays visible without covering the controls.
local function ParkBesideConfig(tip)
    local cfg = GetConfigFrame()
    tip:ClearAllPoints()
    if not cfg then
        tip:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -60, 80)
        return
    end

    local uiScale  = UIParent:GetEffectiveScale()
    local cfgRight = (cfg:GetRight() or 0) * cfg:GetEffectiveScale() / uiScale
    local tipWidth = (tip:GetWidth() or 200) * tip:GetEffectiveScale() / uiScale
    local gap      = 12

    if cfgRight + gap + tipWidth <= GetScreenWidth() then
        tip:SetPoint("TOPLEFT", cfg, "TOPRIGHT", gap, 0)
    else
        tip:SetPoint("TOPRIGHT", cfg, "TOPLEFT", -gap, 0)
    end
end

local function DefaultAnchorFallback(tip)
    tip:SetOwner(UIParent, "ANCHOR_NONE")
    tip:ClearAllPoints()
    local ox = (CONTAINER_OFFSET_X or 0) + 13
    local oy = CONTAINER_OFFSET_Y or 70
    tip:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -ox, oy)
end

-- Sets owner/anchor (which clears the tooltip) and returns:
--   needsPoint  - a function to call after Fill() for SetPoint-based modes
--   captionText - hint shown above the preview
--   key         - state key the driver compares against
local ATTACHED_HINT = {
    default = "WoW's standard spot (bottom right)",
    mouse   = "real tooltip follows your cursor",
    smart   = "real tooltip flips to stay on screen",
    fixed   = "real tooltip sits at the gold crosshair",
}

local function PrepareOwner(tip, mode)
    -- The preview is always attached to the options window, so it never
    -- overlaps (or gets confused with) real tooltips in the world. The
    -- caption says where the real tooltip will go instead.
    if Preview.attachToConfig ~= false then
        tip:SetOwner(UIParent, "ANCHOR_NONE")
        return ParkBesideConfig, ATTACHED_HINT[mode] or "", "attached:" .. mode
    end

    if mode == "mouse" then
        local side = TooltipDB and TooltipDB.cursorSide or "RIGHT"
        local anchoring = ET.TooltipAnchoring
        if side ~= "cursor" and anchoring and anchoring.PlaceAtCursor then
            tip:SetOwner(UIParent, "ANCHOR_NONE")
            return function(t) anchoring:PlaceAtCursor(t) end, "following your cursor", "mouse:live"
        end
        tip:SetOwner(UIParent, "ANCHOR_CURSOR")
        return nil, "following your cursor", "mouse:live"

    elseif mode == "smart" then
        local anchoring = ET.TooltipAnchoring
        if anchoring and anchoring.SmartAnchor then
            anchoring:SmartAnchor(tip, UIParent)
        else
            tip:SetOwner(UIParent, "ANCHOR_CURSOR")
        end
        return nil, "flips to stay on screen as your cursor moves", "smart:live:" .. SmartQuadrant()

    elseif mode == "fixed" then
        tip:SetOwner(UIParent, "ANCHOR_NONE")
        local function place(t)
            local point = (TooltipDB and TooltipDB.fixedAnchorPoint) or "BOTTOMRIGHT"
            local x     = (TooltipDB and TooltipDB.fixedAnchorX) or -50
            local y     = (TooltipDB and TooltipDB.fixedAnchorY) or 100
            t:ClearAllPoints()
            t:SetPoint(point, UIParent, point, x, y)
        end
        return place, "drag me to move", "fixed"
    end

    -- Default: let WoW (and any addon hooking it) place the preview, exactly
    -- like the live tooltip. Must run before Fill() because SetOwner clears it.
    local ok = false
    if GameTooltip_SetDefaultAnchor then
        ok = pcall(GameTooltip_SetDefaultAnchor, tip, UIParent)
    end
    if not ok then DefaultAnchorFallback(tip) end
    return nil, "WoW's standard position", "default"
end

local function UpdateMarker(mode)
    if not marker then return end
    if mode == "fixed" and previewActive then
        local point = (TooltipDB and TooltipDB.fixedAnchorPoint) or "BOTTOMRIGHT"
        marker:ClearAllPoints()
        marker:SetPoint(point, UIParent, point, 0, 0)
        marker:Show()
    else
        marker:Hide()
    end
end

-- Public API
function Preview.Refresh()
    if not previewActive or not previewFrame or dragging then return end

    local tip  = previewFrame
    local mode = GetMode()

    tip:SetScale((TooltipDB and TooltipDB.scale) or 1.0)

    local place, hint, key = PrepareOwner(tip, mode)
    lastStateKey = key

    Fill(tip)
    if place then place(tip) end

    -- Dragging only makes sense when the preview is free-floating
    tip:EnableMouse(mode == "fixed" and Preview.attachToConfig == false)

    if caption and caption.text then
        caption.text:SetText("|cFFFFD100Preview|r |cFFAAAAAA- " .. (MODE_LABEL[mode] or mode)
            .. ": " .. hint .. "|r")
    end

    -- Show before styling so the backdrop frames measure a laid-out tooltip
    tip:Show()

    if ET.TooltipStyling and ET.TooltipStyling.ApplyAdvancedStyling then
        pcall(ET.TooltipStyling.ApplyAdvancedStyling, ET.TooltipStyling, tip, nil)
    end
    if ET.FontManager and ET.FontManager.ApplyFonts then
        pcall(ET.FontManager.ApplyFonts, ET.FontManager, tip, true)
    end

    -- Parking depends on the laid-out width, so re-place once it is known.
    if place == ParkBesideConfig then ParkBesideConfig(tip) end

    UpdateMarker(mode)
end

-- Coalesce the burst of refreshes a slider drag produces into one per frame.
function Preview.RequestRefresh()
    if refreshPending then return end
    refreshPending = true
    C_Timer.After(0, function()
        refreshPending = false
        Preview.Refresh()
    end)
end

function Preview.IsEnabled()
    return not (TooltipDB and TooltipDB.showPreview == false)
end

function Preview.SetEnabled(v)
    if TooltipDB then TooltipDB.showPreview = v and true or false end
    if v then Preview.Show() else Preview.Hide() end
end

-- Called when the options window opens: show the preview unless the user
-- has switched it off.
function Preview.SyncWithConfig()
    if Preview.IsEnabled() and GetConfigFrame() then
        Preview.Show()
    else
        Preview.Hide()
    end
end

function Preview.Show()
    Preview.Get()
    previewActive = true
    lastStateKey = nil
    -- The cursor-tracking driver is only needed for the free-floating mode
    if driver and Preview.attachToConfig == false then driver:Show() end
    Preview.Refresh()   -- owns, fills, positions, then shows
end

function Preview.Hide()
    previewActive = false
    if dragging and previewFrame then
        previewFrame:StopMovingOrSizing()
        dragging = false
    end
    if driver then driver:Hide() end
    if marker then marker:Hide() end
    if previewFrame then previewFrame:Hide() end
end

function Preview.IsShown()
    return previewActive
end

function Preview.Toggle()
    if Preview.IsShown() then Preview.Hide() else Preview.Show() end
    return Preview.IsShown()
end
