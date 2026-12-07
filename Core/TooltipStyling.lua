local addonName, ET = ...

ET.TooltipStyling = ET.TooltipStyling or {}
local TooltipStyling = ET.TooltipStyling

-- Private state keyed by tostring(tooltip) - never written to Blizzard frame objects
local stylingFrames = {}
local stylingHooked = {}

-- Health bar extend height - must match BAR_H in SkinHealthBar
local BAR_EXTEND = 8

local function shouldExtend(tooltip)
    return tooltip == GameTooltip
        and TooltipDB and TooltipDB.skinHealthBar
        and not (TooltipDB.hideHealthBar and TooltipDB.hideNPCHealthBar)
end

-- Blizzard's classic tooltip edge: rounded corners, tinted via SetBackdropBorderColor.
-- Background uses a flat white texture so the colour picker value is shown exactly.
local ROUNDED_BACKDROP = {
    bgFile   = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile     = false,
    edgeSize = 16,
    insets   = { left = 4, right = 4, top = 4, bottom = 4 },
}
-- Extra room below the health bar so the rounded bottom edge doesn't cover it
local ROUNDED_BAR_PAD = 4

local function isRounded()
    return TooltipDB and TooltipDB.borderStyle == "rounded"
end

local function positionFrames(styling, tooltip)
    local ext = 0
    if shouldExtend(tooltip) then
        ext = BAR_EXTEND + (isRounded() and ROUNDED_BAR_PAD or 0)
    end
    styling.bgFrame:ClearAllPoints()
    styling.bgFrame:SetPoint("TOPLEFT",     tooltip, "TOPLEFT",     0,  0)
    styling.bgFrame:SetPoint("BOTTOMRIGHT", tooltip, "BOTTOMRIGHT", 0, -ext)
    styling.borderFrame:ClearAllPoints()
    styling.borderFrame:SetPoint("TOPLEFT",     tooltip, "TOPLEFT",     0,  0)
    styling.borderFrame:SetPoint("BOTTOMRIGHT", tooltip, "BOTTOMRIGHT", 0, -ext)
end

local SafeGetItemLink = ET.SafeGetItemLink

local function GetItemQualityBorderColor(tooltip)
    local itemLink = SafeGetItemLink(tooltip)
    if not itemLink then return nil end

    local getItemInfo = ET.API and ET.API.GetItemInfo
    local getQualityColor = ET.API and ET.API.GetItemQualityColor
    if not getItemInfo or not getQualityColor then return nil end

    local quality = select(3, getItemInfo(itemLink))
    if type(quality) ~= "number" then return nil end

    local r, g, b = getQualityColor(quality)
    if not r or not g or not b then return nil end

    return { r = r, g = g, b = b, a = 1 }
end

function TooltipStyling:ApplyModernStyling(tooltip, bgColor, borderColor, opacity)
    if not tooltip then return end

    bgColor     = (type(bgColor)     == "table" and bgColor.r)     and bgColor     or { r=0,   g=0,   b=0,   a=0.8 }
    borderColor = (type(borderColor) == "table" and borderColor.r) and borderColor or { r=0.3, g=0.3, b=0.4, a=1.0 }
    opacity     = opacity or 0.8

    local id      = tostring(tooltip)
    local styling = stylingFrames[id]

    if not styling then
        local bgFrame     = CreateFrame("Frame", nil, tooltip, "BackdropTemplate")
        local borderFrame = CreateFrame("Frame", nil, tooltip)
        if not bgFrame or not borderFrame then return end

        styling = { bgFrame = bgFrame, borderFrame = borderFrame }
        styling.bgTexture = bgFrame:CreateTexture(nil, "BACKGROUND", nil, -8)
        styling.bgTexture:SetAllPoints(bgFrame)

        styling.borders = {}
        for _, side in ipairs({"top", "bottom", "left", "right"}) do
            styling.borders[side] = borderFrame:CreateTexture(nil, "OVERLAY")
        end

        stylingFrames[id] = styling

        if not stylingHooked[id] then
            tooltip:HookScript("OnSizeChanged", function(self)
                if not TooltipDB or not TooltipDB.enabled then return end
                local s = stylingFrames[tostring(self)]
                if not s then return end
                positionFrames(s, self)
                s.bgFrame:Show()
                s.borderFrame:Show()
                if self.NineSlice then
                    pcall(function() self.NineSlice:SetAlpha(0); self.NineSlice:Hide() end)
                end
            end)
            stylingHooked[id] = true
        end
    end

    positionFrames(styling, tooltip)

    styling.bgFrame:SetFrameStrata("TOOLTIP")
    styling.borderFrame:SetFrameStrata("TOOLTIP")

    local tooltipLevel = 0
    if tooltip.GetFrameLevel then
        local ok, lvl = pcall(tooltip.GetFrameLevel, tooltip)
        if ok and type(lvl) == "number" then tooltipLevel = lvl end
    end
    styling.bgFrame:SetFrameLevel(tooltipLevel)
    styling.borderFrame:SetFrameLevel(tooltipLevel + 1)

    styling.bgTexture:SetDrawLayer("BACKGROUND", -8)

    local finalAlpha = math.max(0, math.min(1, (bgColor.a or 0.8) * opacity))
    local bc         = borderColor
    local borders    = styling.borders

    if isRounded() and styling.bgFrame.SetBackdrop then
        if styling.backdropStyle ~= "rounded" then
            styling.bgFrame:SetBackdrop(ROUNDED_BACKDROP)
            styling.backdropStyle = "rounded"
        end
        styling.bgFrame:SetBackdropColor(bgColor.r, bgColor.g, bgColor.b, finalAlpha)
        styling.bgFrame:SetBackdropBorderColor(bc.r, bc.g, bc.b, bc.a or 1)
        styling.bgTexture:Hide()
        for _, border in pairs(borders) do border:Hide() end
    else
        if styling.backdropStyle then
            styling.bgFrame:SetBackdrop(nil)
            styling.backdropStyle = nil
        end

        styling.bgTexture:SetColorTexture(bgColor.r, bgColor.g, bgColor.b, finalAlpha)
        styling.bgTexture:Show()

        local thickness = (TooltipDB and TooltipDB.borderWidth) or 2
        local bf        = styling.borderFrame

        borders.top:SetPoint("TOPLEFT",       bf, "TOPLEFT",     0, 0)
        borders.top:SetPoint("TOPRIGHT",      bf, "TOPRIGHT",    0, 0)
        borders.top:SetHeight(thickness)

        borders.bottom:SetPoint("BOTTOMLEFT",  bf, "BOTTOMLEFT",  0, 0)
        borders.bottom:SetPoint("BOTTOMRIGHT", bf, "BOTTOMRIGHT", 0, 0)
        borders.bottom:SetHeight(thickness)

        borders.left:SetPoint("TOPLEFT",    bf, "TOPLEFT",    0, 0)
        borders.left:SetPoint("BOTTOMLEFT", bf, "BOTTOMLEFT", 0, 0)
        borders.left:SetWidth(thickness)

        borders.right:SetPoint("TOPRIGHT",    bf, "TOPRIGHT",    0, 0)
        borders.right:SetPoint("BOTTOMRIGHT", bf, "BOTTOMRIGHT", 0, 0)
        borders.right:SetWidth(thickness)

        for _, border in pairs(borders) do
            border:SetColorTexture(bc.r, bc.g, bc.b, bc.a or 1)
            border:Show()
        end
    end

    styling.bgFrame:Show()
    styling.borderFrame:Show()
    styling.bgFrame:SetAlpha(1)
    styling.borderFrame:SetAlpha(1)

    if tooltip.NineSlice then
        pcall(function() tooltip.NineSlice:SetAlpha(0); tooltip.NineSlice:Hide() end)
    end
    if tooltip.SetBackdrop then
        pcall(tooltip.SetBackdrop, tooltip, nil)
    end
end

function TooltipStyling:ApplyAdvancedStyling(tooltip, unit)
    if not TooltipDB or not tooltip then return end

    if ET.Tooltip.IsWorldQuestTooltip(tooltip) then
        return
    end

    local bgColor     = TooltipDB.backgroundColor or { r=0,   g=0,   b=0,   a=0.8 }
    local borderColor = TooltipDB.borderColor      or { r=0.3, g=0.3, b=0.4, a=1.0 }
    local opacity     = TooltipDB.backgroundOpacity or 0.8

    if unit and TooltipDB.reactionColoredBackground and ET.ColorUtils and ET.ColorUtils.GetReactionColor then
        local reactionBg, reactionBorder = ET.ColorUtils:GetReactionColor(unit)
        if reactionBg     then bgColor     = reactionBg    end
        if reactionBorder then borderColor = reactionBorder end
    end

    if unit and UnitIsPlayer(unit) then
        local _, cls = UnitClass(unit)
        if cls and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls] then
            local c = RAID_CLASS_COLORS[cls]
            if TooltipDB.classColoredBackground then
                bgColor = { r=c.r, g=c.g, b=c.b, a=bgColor.a or 0.8 }
            end
            if TooltipDB.classColoredBorder then
                borderColor = { r=c.r, g=c.g, b=c.b, a=1 }
            end
        end
    end

    if not unit and TooltipDB.itemQualityBorder then
        local itemQualityBorder = GetItemQualityBorderColor(tooltip)
        if itemQualityBorder then
            borderColor = itemQualityBorder
        end
    end

    self:ApplyModernStyling(tooltip, bgColor, borderColor, opacity)
end

local BAR_H = 8  -- must match BAR_EXTEND above

-- Private refs to textures we create on the health bar - stored here, not on the bar itself
local healthBarStyling = {}

local FLAT = "Interface\\Buttons\\WHITE8X8"
-- SharedMedia bars get added to these if some other addon loaded the lib
local BAR_TEXTURES = {
    { value = "Blizzard", text = "Blizzard",   tex = "Interface\\TargetingFrame\\UI-StatusBar" },
    { value = "Flat",     text = "Flat",       tex = FLAT },
    { value = "Raid",     text = "Raid Frame", tex = "Interface\\RaidFrame\\Raid-Bar-Hp-Fill" },
}

local function LSM() return LibStub and LibStub("LibSharedMedia-3.0", true) end

local function BarTexturePath(name)
    for i = 1, #BAR_TEXTURES do
        if BAR_TEXTURES[i].value == name then return BAR_TEXTURES[i].tex end
    end
    local lsm = LSM()
    if lsm and lsm:IsValid("statusbar", name) then return lsm:Fetch("statusbar", name, true) end
end

function TooltipStyling:BarTextureOptions()
    local opts, seen = {}, {}
    for i, t in ipairs(BAR_TEXTURES) do opts[i] = t; seen[t.tex] = true end
    local lsm = LSM()
    if lsm then
        for _, name in ipairs(lsm:List("statusbar")) do
            local path = lsm:Fetch("statusbar", name, true)
            if path and not seen[path] then
                seen[path] = true
                opts[#opts + 1] = { value = name, text = name, tex = path }
            end
        end
    end
    return opts
end

-- what the dropdown shows when nothing's been picked yet
function TooltipStyling:CurrentBarTexture()
    if TooltipDB and TooltipDB.healthBarTexture then return TooltipDB.healthBarTexture end
    return TooltipDB and TooltipDB.skinHealthBar and "Flat" or "Blizzard"
end

local origBarTex -- blizz's own, so we can put it back

function TooltipStyling:ApplyBarTexture()
    local bar = GameTooltipStatusBar
    if not bar or not TooltipDB then return end
    -- picked texture can vanish if its addon gets removed, fall back then
    local path = TooltipDB.healthBarTexture and BarTexturePath(TooltipDB.healthBarTexture)
    if not path then
        if TooltipDB.skinHealthBar then path = FLAT
        elseif origBarTex then path = origBarTex
        else return end
    end
    if not origBarTex then
        local t = bar:GetStatusBarTexture()
        origBarTex = t and t:GetTexture() or "Interface\\TargetingFrame\\UI-StatusBar"
    end
    bar:SetStatusBarTexture(path)
    if TooltipDB.skinHealthBar then
        local t = bar:GetStatusBarTexture()
        if t then t:SetVertexColor(0.18, 0.55, 0.18, 1) end
    end
end

function TooltipStyling:SkinHealthBar()
    if not GameTooltipStatusBar or not TooltipDB then return end
    self:ApplyBarTexture()
    if not TooltipDB.skinHealthBar then return end

    if not healthBarStyling.bg then
        local bg = GameTooltipStatusBar:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.05, 0.05, 0.06, 1)
        healthBarStyling.bg = bg
    end

    if not healthBarStyling.sep then
        local sep = GameTooltipStatusBar:CreateTexture(nil, "OVERLAY")
        sep:SetHeight(1)
        sep:SetPoint("TOPLEFT",  GameTooltipStatusBar, "TOPLEFT",  0, 0)
        sep:SetPoint("TOPRIGHT", GameTooltipStatusBar, "TOPRIGHT", 0, 0)
        sep:SetColorTexture(0.2, 0.2, 0.25, 1)
        healthBarStyling.sep = sep
    end

    GameTooltipStatusBar:SetHeight(BAR_H)

    if GameTooltipStatusBar.TextLeft then
        GameTooltipStatusBar.TextLeft:SetAlpha(0)
    end
end

function TooltipStyling:CleanupTooltipStyling(tooltip)
    local styling = stylingFrames[tostring(tooltip)]
    if styling then
        if styling.bgFrame     then styling.bgFrame:Hide()     end
        if styling.borderFrame then styling.borderFrame:Hide() end
    end
    if tooltip.NineSlice then
        pcall(function() tooltip.NineSlice:SetAlpha(1); tooltip.NineSlice:Show() end)
    end
end
