local addonName, ET = ...

ET.FontManager = ET.FontManager or {}
local FontManager = ET.FontManager

FontManager.fontObjects        = {}
FontManager.fontsInitialized   = false
FontManager.lastFontConfig     = {}

-- these have no cyrillic letters, so russian text needs another file
local CYRILLIC = {
    ["Fonts\\FRIZQT__.TTF"] = "Fonts\\FRIZQT___CYR.TTF",
    ["Fonts\\MORPHEUS.TTF"] = "Fonts\\MORPHEUS_CYR.TTF",
    ["Interface\\AddOns\\Tooltip\\Media\\fonts\\BarlowCondensed-Bold.otf"] = "Fonts\\FRIZQT___CYR.TTF",
}

local families, numFamilies = {}, 0

-- a plain CreateFont only has one file, a family picks the file by alphabet like blizz does
local function GetFamily(file, size)
    local key = file .. size
    if not families[key] then
        numFamilies = numFamilies + 1
        families[key] = CreateFontFamily("Tooltip_Font" .. numFamilies, {
            { alphabet = "roman",              file = file,                     height = size, flags = "" },
            { alphabet = "russian",            file = CYRILLIC[file] or file,   height = size, flags = "" },
            { alphabet = "korean",             file = "Fonts\\2002.TTF",        height = size, flags = "" },
            { alphabet = "simplifiedchinese",  file = "Fonts\\ARKai_T.TTF",     height = size, flags = "" },
            { alphabet = "traditionalchinese", file = "Fonts\\bLEI00D.TTF",     height = size, flags = "" },
        })
    end
    return families[key]
end

-- SetFontObject can bring the font's own color and shadow along
local function SetFontKeepStyle(obj, font)
    local r, g, b, a = obj:GetTextColor()
    local sr, sg, sb, sa = obj:GetShadowColor()
    local sx, sy = obj:GetShadowOffset()
    obj:SetFontObject(font)
    obj:SetTextColor(r, g, b, a)
    obj:SetShadowColor(sr, sg, sb, sa)
    obj:SetShadowOffset(sx, sy)
end

function FontManager:EnsureFontsCreated()
    if not TooltipDB then return end

    local currentConfig = {
        family    = TooltipDB.fontFamily          or "Fonts\\FRIZQT__.TTF",
        titleSize = TooltipDB.titleFontSize       or 14,
        infoSize  = TooltipDB.infoFontSize        or 12,
        headerSize= TooltipDB.headerFontSize      or 13,
        descSize  = TooltipDB.descriptionFontSize or 11,
        templates = TooltipDB.enabled and true or false,
    }

    if self.fontsInitialized then
        local changed = false
        for key, value in pairs(currentConfig) do
            if self.lastFontConfig[key] ~= value then changed = true; break end
        end
        if not changed then return end
    end

    local family = currentConfig.family
    self.fontObjects.title       = GetFamily(family, currentConfig.titleSize)
    self.fontObjects.info        = GetFamily(family, currentConfig.infoSize)
    self.fontObjects.header      = GetFamily(family, currentConfig.headerSize)
    self.fontObjects.description = GetFamily(family, currentConfig.descSize)

    self.lastFontConfig  = currentConfig
    self.fontsInitialized = true

    self:ApplyTemplateFonts()
end

-- Restyle blizz's shared tooltip fonts, not each line. Tooltips that rebuild every tick
-- (auction house) flicker otherwise. Put back when the addon is disabled.
local TEMPLATE_NAMES = { "GameTooltipHeaderText", "GameTooltipText", "GameTooltipTextSmall" }
FontManager.originalTemplateFonts = FontManager.originalTemplateFonts or nil
FontManager.templatesModified     = FontManager.templatesModified or false

function FontManager:ApplyTemplateFonts()
    if not TooltipDB then return end

    if not self.originalTemplateFonts then
        self.originalTemplateFonts = {}
        for _, name in ipairs(TEMPLATE_NAMES) do
            local fo = _G[name]
            if fo then self.originalTemplateFonts[name] = fo:GetFontObject() end
        end
    end

    if TooltipDB.enabled then
        local family = TooltipDB.fontFamily or "Fonts\\FRIZQT__.TTF"
        local sizes = {
            GameTooltipHeaderText = TooltipDB.titleFontSize       or 14,
            GameTooltipText       = TooltipDB.infoFontSize        or 12,
            GameTooltipTextSmall  = TooltipDB.descriptionFontSize or 11,
        }
        for _, name in ipairs(TEMPLATE_NAMES) do
            local fo = _G[name]
            if fo then SetFontKeepStyle(fo, GetFamily(family, sizes[name])) end
        end
        self.templatesModified = true
    elseif self.templatesModified then
        for name, orig in pairs(self.originalTemplateFonts) do
            SetFontKeepStyle(_G[name], orig)
        end
        self.templatesModified = false
    else
        return
    end

    -- Resize an open tooltip so it fits the changed fonts
    if GameTooltip and GameTooltip:IsShown() and not (GameTooltip.IsForbidden and GameTooltip:IsForbidden()) then
        pcall(GameTooltip.Show, GameTooltip)
    end
end

function FontManager:ApplyFonts(tooltip, isUnit)
    if not TooltipDB or not tooltip then return end
    self:EnsureFontsCreated()

    -- everything else already gets our font from the templates
    if not isUnit then return end

    local tooltipName = tooltip:GetName()
    if not tooltipName then return end

    local n = tooltip:NumLines()
    for i = 1, n do
        local leftLine = _G[tooltipName .. "TextLeft" .. i]
        if leftLine and leftLine:IsShown() then
            if i == 1 then
                SetFontKeepStyle(leftLine, self.fontObjects.title)
            elseif i <= 3 then
                SetFontKeepStyle(leftLine, self.fontObjects.header)
            else
                SetFontKeepStyle(leftLine, self.fontObjects.info)
            end
        end

        local rightLine = _G[tooltipName .. "TextRight" .. i]
        if rightLine and rightLine:IsShown() then
            SetFontKeepStyle(rightLine, self.fontObjects.description)
        end
    end
end
