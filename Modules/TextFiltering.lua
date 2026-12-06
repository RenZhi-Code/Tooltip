local addonName, ET = ...

ET.TextFiltering = ET.TextFiltering or {}
local TextFiltering = ET.TextFiltering
local L = ET.L or {}

local IsSecretValue = ET.IsSecret

TextFiltering.HidePatterns = {
    PVP           = "^" .. (PVP_ENABLED or "PvP Enabled") .. "$",
    RIGHT_CLICK   = (UNIT_POPUP_RIGHT_CLICK or "Right click for more options"),
}

local function EscapePattern(s)
    return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
end
TextFiltering.EscapePattern = EscapePattern

-- Strip colour codes and inline textures so comparisons see only the visible words
local function PlainText(s)
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
    return strtrim and strtrim(s) or s:match("^%s*(.-)%s*$")
end
TextFiltering.PlainText = PlainText

local function SafeString(fn, ...)
    if not fn then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok then return nil end
    return a, b
end

local Usable = ET.UsableString

-- Every reputation faction name, localised. NPC tooltips show the NPC's faction
-- as a plain line, and this is the only reliable way to recognise it.
-- Built in small batches across frames after login so it never causes a hitch;
-- until it finishes, faction lines simply aren't hidden yet.
local FACTION_ID_MAX   = 4000
local FACTION_PER_TICK = 100
local factionNames     = {}
local factionScanStarted = false
local nextFactionId = 1

local function NeedsFactionNames()
    return TooltipDB and TooltipDB.enabled
        and (TooltipDB.showNPCFactionLine == false or TooltipDB.showNPCTitle == false)
end

local function GetFactionNameGetter()
    if C_Reputation and C_Reputation.GetFactionDataByID then
        return function(id)
            local d = C_Reputation.GetFactionDataByID(id)
            return d and d.name
        end
    elseif GetFactionInfoByID then
        return function(id) return (GetFactionInfoByID(id)) end
    end
end

function TextFiltering.StartFactionScan()
    if factionScanStarted or nextFactionId > FACTION_ID_MAX or not NeedsFactionNames() then return end
    local getter = GetFactionNameGetter()
    if not getter or not C_Timer or not C_Timer.After then return end
    factionScanStarted = true

    local function step()
        if not NeedsFactionNames() then factionScanStarted = false; return end
        local last = math.min(nextFactionId + FACTION_PER_TICK - 1, FACTION_ID_MAX)
        for id = nextFactionId, last do
            local ok, name = pcall(getter, id)
            if ok and Usable(name) then factionNames[name] = true end
        end
        nextFactionId = last + 1
        if nextFactionId <= FACTION_ID_MAX then C_Timer.After(0, step)
        else factionScanStarted = false end
    end
    C_Timer.After(0, step)
end

local function GetFactionNameSet()
    TextFiltering.StartFactionScan()
    return factionNames
end

local function IsOn(key)
    return TooltipDB[key] ~= false
end

-- Per-unit facts used to recognise Blizzard's lines in any locale.
-- Returns nil when nothing on this unit needs hiding.
local function BuildUnitContext(unit)
    if not unit or not TooltipDB then return nil end
    local okPlayer, isPlayer = pcall(UnitIsPlayer, unit)
    if not okPlayer or IsSecretValue(isPlayer) then return nil end

    local ctx = { level = LEVEL or "Level", isPlayer = isPlayer and true or false }

    if not isPlayer then
        ctx.hideLevel      = not IsOn("showNPCLevelLine")
        ctx.hideSubtitle   = not IsOn("showNPCTitle")
        ctx.hideNPCFaction = not IsOn("showNPCFactionLine")
        if not ctx.hideLevel and not ctx.hideSubtitle and not ctx.hideNPCFaction then
            return nil
        end
        return ctx
    end

    ctx.hideLevel = not IsOn("showLevelLine")
    if not TooltipDB.hideGuildLine and not TooltipDB.hideFactionLine
    and not TooltipDB.hideSpecializationAndClassText and not ctx.hideLevel then
        return nil
    end

    -- Always look the guild up: the class check must not mistake a guild
    -- called "Mage Tower" for a mage's spec line.
    local guild = SafeString(GetGuildInfo, unit)
    if Usable(guild) then ctx.guild = guild end
    ctx.hideGuild = TooltipDB.hideGuildLine and true or false

    if TooltipDB.hideFactionLine then
        ctx.faction = {}
        if FACTION_ALLIANCE then ctx.faction[FACTION_ALLIANCE] = true end
        if FACTION_HORDE    then ctx.faction[FACTION_HORDE]    = true end
        local _, localized = SafeString(UnitFactionGroup, unit)
        if Usable(localized) then ctx.faction[localized] = true end
    end

    if TooltipDB.hideSpecializationAndClassText then
        local className = SafeString(UnitClass, unit)
        if Usable(className) then ctx.class = className end
    end

    return ctx
end

local function IsGuildLine(plain, guild)
    local p = plain:gsub("^<", ""):gsub(">$", "")
    -- Cross-realm guilds show as "Guild-Realm"
    return p == guild or p:sub(1, #guild + 1) == guild .. "-"
end

-- Returns "hide", or nil to leave the line alone.
local function ClassifyUnitLine(ctx, text, index)
    local plain = PlainText(text)
    if plain == "" then return nil end

    -- Labelled lines ("Item Level: 245", "Target: X") are the addon's own, never Blizzard's level line
    local isLevelLine = plain:find(ctx.level, 1, true) and not plain:find(":", 1, true)
    if isLevelLine then
        return ctx.hideLevel and "hide" or nil
    end

    if not ctx.isPlayer then
        if ctx.hideNPCFaction or ctx.hideSubtitle then
            if GetFactionNameSet()[plain] then
                return ctx.hideNPCFaction and "hide" or nil
            end
        end
        -- Line 2 above the level line is the subtitle ("<Innkeeper>") or pet owner
        if ctx.hideSubtitle and index == 2 and not plain:match(TextFiltering.HidePatterns.PVP) then
            return "hide"
        end
        return nil
    end

    if ctx.guild and IsGuildLine(plain, ctx.guild) then
        return ctx.hideGuild and "hide" or nil
    end
    if ctx.faction and ctx.faction[plain] then
        return "hide"
    end
    if ctx.class and plain:find(ctx.class, 1, true) and not plain:find(":", 1, true) then
        -- Retail spec line, e.g. "Havoc Demon Hunter"
        return "hide"
    end
    return nil
end

TextFiltering.ReactionColors = {
    [1] = { r = 0.8, g = 0.1, b = 0.1 },
    [2] = { r = 0.8, g = 0.4, b = 0.1 },
    [3] = { r = 0.8, g = 0.8, b = 0.1 },
    [4] = { r = 0.1, g = 0.8, b = 0.1 },
    [5] = { r = 0.1, g = 0.8, b = 0.1 },
    [6] = { r = 0.1, g = 0.8, b = 0.1 },
    [7] = { r = 0.0, g = 0.6, b = 0.9 },
    [8] = { r = 0.0, g = 0.4, b = 1.0 },
    [9] = { r = 0.6, g = 0.2, b = 1.0 },
}

TextFiltering.CustomClassColors = {
    ["WARRIOR"]    = { r = 0.78, g = 0.61, b = 0.43 },
    ["PALADIN"]    = { r = 0.96, g = 0.55, b = 0.73 },
    ["HUNTER"]     = { r = 0.67, g = 0.83, b = 0.45 },
    ["ROGUE"]      = { r = 1.00, g = 0.96, b = 0.41 },
    ["PRIEST"]     = { r = 1.00, g = 1.00, b = 1.00 },
    ["DEATHKNIGHT"]= { r = 0.77, g = 0.12, b = 0.23 },
    ["SHAMAN"]     = { r = 0.00, g = 0.44, b = 0.87 },
    ["MAGE"]       = { r = 0.25, g = 0.78, b = 0.92 },
    ["WARLOCK"]    = { r = 0.53, g = 0.53, b = 0.93 },
    ["MONK"]       = { r = 0.00, g = 1.00, b = 0.59 },
    ["DRUID"]      = { r = 1.00, g = 0.49, b = 0.04 },
    ["DEMONHUNTER"]= { r = 0.64, g = 0.19, b = 0.79 },
    ["EVOKER"]     = { r = 0.20, g = 0.58, b = 0.50 },
}

function TextFiltering.ShouldHideText(text)
    if IsSecretValue(text) then return false end
    if not text or type(text) ~= "string" or text == "" then return false end

    if TooltipDB.hidePvpText and text:match(TextFiltering.HidePatterns.PVP) then
        return true
    end
    if TooltipDB.hideRightClickText and text:find(TextFiltering.HidePatterns.RIGHT_CLICK) then
        return true
    end
    return false
end

-- Returns a class color object. Guards C_ClassColor for Classic compatibility.
function TextFiltering.GetClassColor(classFileName)
    if not classFileName then return nil end

    if TooltipDB.enableCustomClassColors and TextFiltering.CustomClassColors[classFileName] then
        local c = TextFiltering.CustomClassColors[classFileName]
        -- CreateColor is retail-only; fall back to RAID_CLASS_COLORS on Classic
        if CreateColor then
            return CreateColor(c.r, c.g, c.b, 1)
        end
        return nil
    end

    -- C_ClassColor is retail-only
    if C_ClassColor and C_ClassColor.GetClassColor then
        return C_ClassColor.GetClassColor(classFileName)
    end

    -- Classic fallback: return a plain table mimicking ColorMixin
    if RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFileName] then
        local c = RAID_CLASS_COLORS[classFileName]
        return {
            r = c.r, g = c.g, b = c.b,
            GetRGB = function(self) return self.r, self.g, self.b end,
            WrapTextInColorCode = function(self, text)
                return string.format("|cff%02x%02x%02x%s|r",
                    self.r * 255, self.g * 255, self.b * 255, text)
            end,
        }
    end

    return nil
end

function TextFiltering.GetReactionColor(unit)
    if not TooltipDB.useReactionColoring then return nil end
    if not unit then return nil end

    local reaction = UnitReaction("player", unit)
    if not reaction then return nil end

    local colorData = TextFiltering.ReactionColors[reaction]
    if not colorData then return nil end

    if CreateColor then
        return CreateColor(colorData.r, colorData.g, colorData.b, 1)
    end
    -- Classic fallback
    return {
        r = colorData.r, g = colorData.g, b = colorData.b,
        GetRGB = function(self) return self.r, self.g, self.b end,
        WrapTextInColorCode = function(self, text)
            return string.format("|cff%02x%02x%02x%s|r",
                self.r * 255, self.g * 255, self.b * 255, text)
        end,
    }
end

function TextFiltering.FilterTooltipLines(tooltip, unit)
    if not tooltip or not TooltipDB then return end
    local ctx = BuildUnitContext(unit)
    if not TooltipDB.hidePvpText
    and not TooltipDB.hideRightClickText
    and not ctx then
        return
    end
    if ET.Tooltip.IsWorldQuestTooltip(tooltip) then return end

    local okName, tooltipName = pcall(tooltip.GetName, tooltip)
    if not okName or not tooltipName or IsSecretValue(tooltipName) then return end

    local numLines = 0
    if tooltip.NumLines then
        local ok, n = pcall(tooltip.NumLines, tooltip)
        if ok and type(n) == "number" then numLines = n end
    end
    if numLines == 0 then return end

    local changed = false
    for i = 1, numLines do
        local leftLine  = _G[tooltipName .. "TextLeft"  .. i]
        local rightLine = _G[tooltipName .. "TextRight" .. i]

        local leftText, rightText
        if leftLine and leftLine.GetText then
            local ok, text = pcall(leftLine.GetText, leftLine)
            if ok and text and not IsSecretValue(text) then leftText = text end
        end
        if rightLine and rightLine.GetText then
            local ok, text = pcall(rightLine.GetText, rightLine)
            if ok and text and not IsSecretValue(text) then rightText = text end
        end

        local hideLeft  = leftText  and TextFiltering.ShouldHideText(leftText)
        local hideRight = rightText and TextFiltering.ShouldHideText(rightText)

        -- Line 1 is the unit name; never touch it
        if ctx and i > 1 and leftText and not hideLeft then
            if ClassifyUnitLine(ctx, leftText, i) == "hide" then
                hideLeft = true
            end
        end

        if hideLeft and hideRight then
            if leftLine  then leftLine:SetText("");  leftLine:Hide()  end
            if rightLine then rightLine:SetText(""); rightLine:Hide() end
            changed = true
        elseif hideLeft then
            if rightText and rightText ~= "" and leftLine and rightLine then
                leftLine:SetText(rightText); leftLine:Show()
                rightLine:SetText(""); rightLine:Hide()
            elseif leftLine then
                leftLine:SetText(""); leftLine:Hide()
            end
            changed = true
        elseif hideRight then
            if rightLine then rightLine:SetText(""); rightLine:Hide() end
            changed = true
        end
    end

    if changed and tooltip.Show then
        pcall(tooltip.Show, tooltip)
    end
end

function TextFiltering.ApplyTooltipColoring(tooltip, unit)
    if not tooltip or not unit then return end
    if not TooltipDB.useReactionColoring and not TooltipDB.enableCustomClassColors then return end

    local tooltipName = tooltip:GetName()
    if not tooltipName then return end

    local numLines = 0
    if tooltip.NumLines then
        local ok, n = pcall(tooltip.NumLines, tooltip)
        if ok and type(n) == "number" then numLines = n end
    end
    if numLines == 0 then return end

    for i = 1, numLines do
        local leftLine = _G[tooltipName .. "TextLeft" .. i]
        if leftLine and leftLine:IsShown() then
            local ok, text = pcall(leftLine.GetText, leftLine)
            if ok and text and not IsSecretValue(text) and text ~= "" then
                if i == 1 then
                    local coloredText = TextFiltering.ApplyColoringToText(text, unit, true)
                    if coloredText ~= text then leftLine:SetText(coloredText) end
                elseif not UnitIsPlayer(unit) then
                    local reactionColor = TextFiltering.GetReactionColor(unit)
                    if reactionColor then
                        local r, g, b = reactionColor:GetRGB()
                        leftLine:SetTextColor(r, g, b)
                    end
                end
            end
        end

        local rightLine = _G[tooltipName .. "TextRight" .. i]
        if rightLine and rightLine:IsShown() and not UnitIsPlayer(unit) then
            local ok, text = pcall(rightLine.GetText, rightLine)
            if ok and text and not IsSecretValue(text) and text ~= "" then
                local reactionColor = TextFiltering.GetReactionColor(unit)
                if reactionColor then
                    local r, g, b = reactionColor:GetRGB()
                    rightLine:SetTextColor(r, g, b)
                end
            end
        end
    end
end

function TextFiltering.ApplyColoringToText(text, unit, isPlayerName)
    if not text or text == "" or IsSecretValue(text) then return text end
    if not unit then return text end

    if isPlayerName and UnitIsPlayer(unit) then
        local _, classFileName = UnitClass(unit)
        local classColor = TextFiltering.GetClassColor(classFileName)
        if classColor then
            return classColor:WrapTextInColorCode(text)
        end
    end

    if not UnitIsPlayer(unit) then
        local reactionColor = TextFiltering.GetReactionColor(unit)
        if reactionColor then
            return reactionColor:WrapTextInColorCode(text)
        end
    end

    return text
end

function TextFiltering.Initialize()
    return true
end
