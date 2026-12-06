local addonName, ET = ...

ET.Tooltip = ET.Tooltip or {}
local Tooltip = ET.Tooltip
local L = ET.L or {}

-- String helpers shared with TextFiltering (loaded earlier in the TOC)
local EscapePattern = ET.TextFiltering.EscapePattern
local PlainText = ET.TextFiltering.PlainText

-- External state table - never write custom properties to Blizzard frames (taint risk)
local tooltipStateData = {}
ET.TooltipState = {}

function ET.TooltipState:Get(tooltip, key)
    local id = tostring(tooltip)
    return tooltipStateData[id] and tooltipStateData[id][key]
end

function ET.TooltipState:Set(tooltip, key, value)
    local id = tostring(tooltip)
    if not tooltipStateData[id] then tooltipStateData[id] = {} end
    tooltipStateData[id][key] = value
end

function ET.TooltipState:Clear(tooltip)
    tooltipStateData[tostring(tooltip)] = nil
end

local IsSecretValue = ET.IsSecret

local SafeGetUnit = ET.SafeGetUnit

local TooltipHasSpell = ET.TooltipHasSpell

-- Walk a frame's parent chain to check if it is a descendant of WorldMapFrame
local function IsDescendantOfWorldMap(frame)
    if not frame then return false end
    local worldMap = _G.WorldMapFrame
    if not worldMap then return false end
    local current = frame
    for _ = 1, 10 do
        if current == worldMap then return true end
        local ok, parent = pcall(function() return current:GetParent() end)
        if not ok or not parent then break end
        current = parent
    end
    return false
end

local function IsWorldQuestTooltip(tooltip)
    if not tooltip then return false end

    local okName, tooltipName = pcall(tooltip.GetName, tooltip)
    if okName and tooltipName and not IsSecretValue(tooltipName) then
        if tooltipName:find("WorldQuest") or tooltipName:find("World_Quest") then
            return true
        end
    end

    if tooltip == _G.WorldQuestTooltip or tooltip == _G.WorldQuestDataProviderTooltip then
        return true
    end

    local owner = nil
    if tooltip.GetOwner then
        local ok, o = pcall(tooltip.GetOwner, tooltip)
        if ok then owner = o end
    end
    if not owner and tooltip.GetOwnerRegion then
        local ok, o = pcall(tooltip.GetOwnerRegion, tooltip)
        if ok then owner = o end
    end
    if owner and IsDescendantOfWorldMap(owner) then return true end

    return false
end

function Tooltip.IsWorldQuestTooltip(tooltip)
    return IsWorldQuestTooltip(tooltip)
end

Tooltip.hooksInstalled = Tooltip.hooksInstalled or false
Tooltip.statusBarHooksInstalled = Tooltip.statusBarHooksInstalled or false

-- isInRestrictedInstance tracks dungeon/raid/scenario state so we never call
-- tooltip:GetUnit() inside a TooltipDataProcessor callback (which would taint the chain).
local isInRestrictedInstance = false

local instanceTypeLabels = {
    party    = "Dungeon",
    raid     = "Raid",
    scenario = "Scenario",
}

local function UpdateRestrictedState()
    local inInstance, instanceType = IsInInstance()
    local wasRestricted = isInRestrictedInstance

    isInRestrictedInstance = inInstance
        and (instanceType == "party" or instanceType == "raid" or instanceType == "scenario")
        or false

    if isInRestrictedInstance and not wasRestricted then
        local label = instanceTypeLabels[instanceType] or instanceType or "Instance"
        print("|cFFFFD100Tooltip|r |cffaaaaaa-|r Tooltip enhancements paused |cffffffff(" .. label .. ")|r |cffaaaaaa- Blizzard Midnight API restrictions|r")
    elseif wasRestricted and not isInRestrictedInstance then
        print("|cFFFFD100Tooltip|r |cffaaaaaa-|r Tooltip enhancements |cff00ff00resumed|r")
    end
end

-- Background/border/scale/width/fonts only, no unit APIs. Used for every
-- non-unit tooltip, and for all tooltips inside restricted instances.
local function ApplyRestrictedInstanceCosmetics(tooltip)
    if not tooltip then return end
    if not TooltipDB or not TooltipDB.enabled then return end

    pcall(function()
        if ET.TooltipStyling then
            ET.TooltipStyling:ApplyAdvancedStyling(tooltip, nil)
        end
        local scale = TooltipDB.scale or 1.0
        tooltip:SetScale(scale)
        ET.Tooltip:ApplyMaxWidthAndWrap(tooltip)
        ET.FontManager:ApplyFonts(tooltip)
    end)
end

-- Returns the best available unit token without calling tooltip:GetUnit()
local function GetRestrictedTooltipUnitToken()
    if UnitExists("mouseover") then return "mouseover" end
    if UnitExists("target")    then return "target"    end
    if UnitExists("focus")     then return "focus"     end
    return nil
end

-- Apply unit enhancements inside instances. Only ever called from C_Timer.After callbacks,
-- never from inside a TooltipDataProcessor callback, so GetUnit() is safe here.
local function ApplyRestrictedInstanceUnitEnhancements(tooltip)
    if not tooltip then return end
    if not TooltipDB or not TooltipDB.enabled then return end

    local unit = SafeGetUnit(tooltip)
    if not unit or not UnitExists(unit) then
        unit = GetRestrictedTooltipUnitToken()
    end
    if not unit or not UnitExists(unit) then return end

    pcall(function()
        if Tooltip.InsertCustomInfo then Tooltip.InsertCustomInfo(tooltip, unit) end
    end)
    pcall(function()
        ET.FontManager:ApplyFonts(tooltip, true)
    end)
    pcall(function()
        ET.TextFiltering.FilterTooltipLines(tooltip, unit)
    end)
    pcall(function()
        ET.TextFiltering.ApplyTooltipColoring(tooltip, unit)
    end)

    pcall(tooltip.SetHeight, tooltip, 0)
    pcall(tooltip.Show, tooltip)
end

local function ApplyRestrictedInstanceHealthBarVisibility()
    if not TooltipDB or not TooltipDB.enabled then return end
    if not (TooltipDB.hideHealthBar or TooltipDB.hideNPCHealthBar) then return end
    if not GameTooltipStatusBar then return end

    local unit = GetRestrictedTooltipUnitToken()

    local shouldHide = false
    if unit then
        shouldHide = (UnitIsPlayer(unit) and TooltipDB.hideHealthBar)
                  or (not UnitIsPlayer(unit) and TooltipDB.hideNPCHealthBar)
    else
        shouldHide = TooltipDB.hideHealthBar and TooltipDB.hideNPCHealthBar
    end

    if shouldHide then
        pcall(GameTooltipStatusBar.Hide, GameTooltipStatusBar)
    end
end

local StyleNonUnitTooltip = ApplyRestrictedInstanceCosmetics

-- Inside restricted instances all work waits one frame, outside Blizzard's
-- tooltip processing (see SetupUnifiedTooltipProcessor).
local function RestrictedPassNextFrame(tooltip)
    C_Timer.After(0, function()
        if not isInRestrictedInstance or not tooltip:IsShown() then return end
        pcall(ApplyRestrictedInstanceHealthBarVisibility)
        ApplyRestrictedInstanceCosmetics(tooltip)
        ApplyRestrictedInstanceUnitEnhancements(tooltip)
    end)
end

local function RestrictedCosmeticsNextFrame(tooltip)
    C_Timer.After(0, function()
        if isInRestrictedInstance and tooltip:IsShown() then
            ApplyRestrictedInstanceCosmetics(tooltip)
        end
    end)
end

-- num may be a secret value in instances (Midnight 12.0+)
function Tooltip.FormatNumber(num)
    if not num then return "0" end
    if IsSecretValue(num) then return "?" end

    local ok, isZero = pcall(function() return num == 0 end)
    if not ok or isZero then return "0" end

    if BreakUpLargeNumbers then
        local ok2, result = pcall(BreakUpLargeNumbers, num)
        if ok2 and result then return result end
    end

    local ok3, formatted = pcall(function()
        local absNum = math.abs(num)
        local sign   = num < 0 and "-" or ""
        if absNum >= 1000000 then
            return string.format("%s%.1fM", sign, absNum / 1000000)
        elseif absNum >= 1000 then
            return string.format("%s%.1fK", sign, absNum / 1000)
        else
            return tostring(num)
        end
    end)

    return (ok3 and formatted) or "?"
end

local UsableString = ET.UsableString

-- Removes the title and/or realm from Blizzard's name line, per the Show Title / Show Realm toggles
local function StripNameParts(text, unit)
    if not TooltipDB then return text end
    local okN, plainName, realm = pcall(UnitName, unit)
    if not okN then return text end

    if TooltipDB.showTitle == false and UnitPVPName and UsableString(plainName) then
        local okP, pvpName = pcall(UnitPVPName, unit)
        if okP and UsableString(pvpName) and pvpName ~= plainName then
            local s, e = text:find(pvpName, 1, true)
            if s then text = text:sub(1, s - 1) .. plainName .. text:sub(e + 1) end
        end
    end

    if TooltipDB.showRealm == false then
        if UsableString(realm) then
            for _, r in ipairs({ realm, (realm:gsub("%s", "")) }) do
                local s, e = text:find("-" .. r, 1, true)
                if s then
                    text = text:sub(1, s - 1) .. text:sub(e + 1)
                    break
                end
            end
        end
        -- Connected-realm marker
        text = text:gsub("%s*%(%*%)", "")
    end
    return text
end

-- Inspect results per GUID for clients without the slot scanner (Classic)
local classicInspect = {}

local function SafeGUID(unit)
    local ok, guid = pcall(UnitGUID, unit)
    if ok and guid and not IsSecretValue(guid) then return guid end
end

local function RoundedIlvl(v)
    if type(v) ~= "number" or IsSecretValue(v) then return nil end
    local f = math.floor(v + 0.5)
    return f > 0 and f or nil
end

-- Inspect data for one GUID: { specName, role, ilevel, stats } or nil.
-- Always keyed by GUID so one player's data never shows on another's tooltip.
function Tooltip.GetInspectInfo(guid)
    if not guid then return nil end
    if ET.IlvlScanner then return ET.IlvlScanner.GetInfo(guid) end
    return classicInspect[guid]
end

-- Role, spec, item level text for a player unit. Yourself is read directly;
-- anyone else comes from their own inspect entry (nothing until inspected).
local function GetUnitInfo(unit)
    if UnitIsUnit(unit, "player") then
        local U = ET.Utils
        local ilvl
        if GetAverageItemLevel then
            local ok, avg = pcall(GetAverageItemLevel)
            ilvl = ok and RoundedIlvl(avg)
        end
        if not ilvl and C_PaperDollInfo and C_PaperDollInfo.GetInspectItemLevel then
            local ok, val = pcall(C_PaperDollInfo.GetInspectItemLevel, "player")
            ilvl = ok and RoundedIlvl(val)
        end
        return U and U:GetRole(unit) or "", U and U:GetSpec(unit) or "", ilvl and tostring(ilvl)
    end
    local c = Tooltip.GetInspectInfo(SafeGUID(unit))
    if not c then return "", "", nil end
    local ilvl = (type(c.ilevel) == "number" and c.ilevel > 0) and string.format("%.1f", c.ilevel) or nil
    return c.role or "", c.specName or "", ilvl
end

-- Left-hand texts already on the tooltip being filled; a label found here is
-- never added again. Reused across calls (InsertCustomInfo isn't re-entered).
local present = {}
local addTip

-- Duplicate-safe line adder, also handed to ItemStats and the power line
local function AddOnce(label, value, vr, vg, vb)
    local key = PlainText(label)
    if present[key] then return end
    present[key] = true
    addTip:AddDoubleLine(label, value, 1, 1, 0, vr or 1, vg or 1, vb or 1)
end

function Tooltip.InsertCustomInfo(tooltip, unit)
    if not unit or not UnitIsPlayer(unit) then return end
    if not TooltipDB or not TooltipDB.enabled then return end

    -- Deduplicate per unit GUID so we don't add lines twice on rapid refreshes.
    -- (In instances the GUID can be secret; the per-label check below covers that.)
    local guid = SafeGUID(unit)
    if guid then
        if ET.TooltipState:Get(tooltip, "processedGuid") == guid then return end
        ET.TooltipState:Set(tooltip, "processedGuid", guid)
    end

    local className, classFileName = UnitClass(unit)
    local tooltipName = tooltip:GetName() or "GameTooltip"

    -- Class color for name and class-matching lines
    local classColor = classFileName and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFileName]
    local r, g, b = 1, 1, 1
    if classColor then r, g, b = classColor:GetRGB() end

    -- Single pass over all visible lines: color, guild rank dupe-check, target dupe-check
    local numLines = tooltip:NumLines()
    wipe(present)
    addTip = tooltip

    local nameLine = _G[tooltipName .. "TextLeft1"]
    if nameLine then
        local ok, nameText = pcall(nameLine.GetText, nameLine)
        if ok and nameText and not IsSecretValue(nameText) then
            local newText = StripNameParts(nameText, unit)
            if TooltipDB.showClassIcon then
                local classIcon = ET.Utils:GetClassIcon(classFileName) or ""
                if classIcon ~= "" and not newText:find("ClassIcon_") then
                    newText = classIcon .. " " .. newText
                end
            end
            if newText ~= nameText then nameLine:SetText(newText) end
            nameLine:SetTextColor(r, g, b)
        end
    end

    -- Localised markers so detection works on every client language
    local guildRankLabel = L["Guild Rank:"] or "Guild Rank:"
    local targetLabel    = L["Target:"] or "Target:"
    local levelWord      = LEVEL or "Level"
    local playerTag      = "%s*%(" .. EscapePattern(PLAYER or "Player") .. "%)"
    local allianceText   = FACTION_ALLIANCE or "Alliance"
    local hordeText      = FACTION_HORDE or "Horde"
    local guildName
    do
        local okG, g = pcall(GetGuildInfo, unit)
        if okG and type(g) == "string" and g ~= "" and not IsSecretValue(g) then guildName = g end
    end

    for i = 2, numLines do
        local left = _G[tooltipName .. "TextLeft" .. i]
        if left then
            local ok, text = pcall(left.GetText, left)
            if ok and text and not IsSecretValue(text) then
                local plain = PlainText(text)
                present[plain] = true
                if text:find(guildRankLabel, 1, true) or text:find(targetLabel, 1, true) then
                    -- our own line from an earlier pass
                elseif guildName and (plain == guildName or plain:sub(1, #guildName + 1) == guildName .. "-") then
                    left:SetText("<" .. plain .. ">")
                    left:SetTextColor(0.25, 1, 0.25)
                elseif plain:find(levelWord, 1, true) or text:find(playerTag) then
                    text = text:gsub(playerTag, "")
                    text = text:gsub("%s*%(Player%)", "")
                    text = text:gsub("%s*%(Item Level %d+%)", "")
                    text = text:gsub("%s*Item Level: %d+", "")
                    if strtrim then text = strtrim(text) end
                    left:SetText(text)
                elseif className and text:find(className, 1, true) then
                    left:SetTextColor(r, g, b)
                elseif plain == allianceText then
                    left:SetTextColor(0, 0.5, 1)
                elseif plain == hordeText then
                    left:SetTextColor(1, 0, 0)
                end
            end
        end
    end

    if TooltipDB.showGuildRank and not TooltipDB.hideGuildLine then
        local guildName, guildRankName = GetGuildInfo(unit)
        if guildName and guildRankName and guildName ~= "" and guildRankName ~= "" then
            AddOnce(guildRankLabel, guildRankName, 0.8, 0.8, 0.8)
        end
    end

    if TooltipDB.showTarget then
        local targetUnit = unit .. "target"
        if UnitExists(targetUnit) then
            local targetName = UnitName(targetUnit)
            if targetName and targetName ~= "" and targetName ~= UNKNOWN then
                AddOnce(targetLabel, targetName, 1, 0, 0)
            end
        end
    end

    local role, spec, ilvl = GetUnitInfo(unit)

    if TooltipDB.showRoleIcon and role ~= "" then
        local roleIcon = ET.Utils and ET.Utils:GetRoleIcon(role) or ""
        AddOnce(L["Role:"] or "Role:", (roleIcon ~= "" and (roleIcon .. " ") or "") .. role)
    end

    if TooltipDB.showSpec and spec ~= "" then
        AddOnce(L["Specialization:"] or "Specialization:", spec)
    end

    if TooltipDB.showIlvl and ilvl then
        -- Skip if another addon (e.g. EllesmereUI's tooltip skin) already added an item level line.
        local ilvlLabel = L["Item Level:"] or "Item Level:"
        local ilvlWord  = ilvlLabel:gsub("[:：]%s*$", "")
        local hasIlvl = false
        for text in pairs(present) do
            if text:find(ilvlWord, 1, true) or text:find("Item Level", 1, true) then
                hasIlvl = true
                break
            end
        end
        if not hasIlvl then AddOnce(ilvlLabel, ilvl) end
    end

    if ET.ItemStats and ET.ItemStats.AddPlayerLines then
        pcall(ET.ItemStats.AddPlayerLines, tooltip, unit, AddOnce)
    end

    if TooltipDB.showPower then
        Tooltip.AddPowerLine(tooltip, unit, AddOnce)
    end
end

-- Power bar colors keyed by power token, with a sane fallback.
local POWER_COLORS = {
    MANA        = { 0.31, 0.45, 0.85 },
    RAGE        = { 0.85, 0.20, 0.20 },
    FOCUS       = { 0.85, 0.55, 0.30 },
    ENERGY      = { 0.95, 0.90, 0.35 },
    RUNIC_POWER = { 0.00, 0.70, 0.90 },
    LUNAR_POWER = { 0.30, 0.52, 0.90 },
    INSANITY    = { 0.55, 0.30, 0.85 },
    MAELSTROM   = { 0.00, 0.50, 1.00 },
    FURY        = { 0.79, 0.26, 0.99 },
    PAIN        = { 1.00, 0.61, 0.00 },
}

-- add(label, value, r, g, b) is InsertCustomInfo's duplicate-safe adder
function Tooltip.AddPowerLine(tooltip, unit, add)
    if not tooltip or not unit or not UnitExists(unit) then return end

    -- UnitPowerType returns the unit's *active* power, so casters show mana
    -- while a rogue shows energy rather than an empty mana bar.
    local okType, powerType, powerToken = pcall(UnitPowerType, unit)
    if not okType or IsSecretValue(powerType) then return end

    local okCur, current = pcall(UnitPower, unit, powerType)
    local okMax, maximum = pcall(UnitPowerMax, unit, powerType)
    if not okCur or not okMax then return end
    if IsSecretValue(current) or IsSecretValue(maximum) then return end
    if type(current) ~= "number" or type(maximum) ~= "number" or maximum <= 0 then return end

    -- Prefer the game's own bar color so we match the UI the player already sees
    local color = POWER_COLORS[powerToken]
    if not color and powerToken and PowerBarColor then
        local pbc = PowerBarColor[powerToken]
        if pbc and pbc.r then color = { pbc.r, pbc.g, pbc.b } end
    end
    color = color or { 0.8, 0.8, 0.8 }

    -- Power tokens double as localized globals (MANA, RAGE, ENERGY...), but
    -- only for the classic resources; anything else falls back to "Power".
    local label
    if powerToken then
        local localized = rawget(_G, powerToken)
        if type(localized) == "string" and localized ~= "" then label = localized end
    end
    label = label or L["Power"] or "Power"

    local percent = math.floor((current / maximum) * 100 + 0.5)
    local value = string.format("%s / %s (%d%%)",
        Tooltip.FormatNumber(current), Tooltip.FormatNumber(maximum), percent)

    if add then
        add(label .. ":", value, color[1], color[2], color[3])
    else
        tooltip:AddDoubleLine(label .. ":", value, 1, 1, 0, color[1], color[2], color[3])
    end
end

function Tooltip.ProcessHealthBarVisibility(tooltip, unit)
    if not tooltip or not unit or not UnitExists(unit) then return end
    if not TooltipDB or not TooltipDB.enabled then return end
    if not GameTooltipStatusBar then return end

    local shouldHide = (UnitIsPlayer(unit) and TooltipDB.hideHealthBar)
                    or (not UnitIsPlayer(unit) and TooltipDB.hideNPCHealthBar)

    if shouldHide then GameTooltipStatusBar:Hide() end
end

function Tooltip:ApplyMaxWidthAndWrap(tooltip)
    if not tooltip or not TooltipDB then return end
    if IsWorldQuestTooltip(tooltip) then return end

    local maxW = TooltipDB.maxTooltipWidth
    if maxW and maxW > 0 and tooltip.GetScale and tooltip.GetWidth then
        local okScale, scale = pcall(tooltip.GetScale, tooltip)
        if okScale and type(scale) == "number" and scale ~= 0 and not IsSecretValue(scale) then
            local targetWidth = maxW / scale
            local okWidth, currentWidth = pcall(tooltip.GetWidth, tooltip)
            if okWidth and type(currentWidth) == "number" and not IsSecretValue(currentWidth) then
                if currentWidth > targetWidth then
                    pcall(tooltip.SetWidth, tooltip, targetWidth)
                end
            end
        end
    end

    local name = tooltip:GetName()
    if not name then return end

    local n = tooltip:NumLines()
    for i = 1, n do
        local left = _G[name .. "TextLeft" .. i]
        if left then
            if left.SetWordWrap    then left:SetWordWrap(true)    end
            if left.SetNonSpaceWrap then left:SetNonSpaceWrap(true) end
            left:SetJustifyH("LEFT")
        end
        local right = _G[name .. "TextRight" .. i]
        if right then
            if right.SetWordWrap    then right:SetWordWrap(true)    end
            if right.SetNonSpaceWrap then right:SetNonSpaceWrap(true) end
        end
    end
end

function Tooltip.ProcessPlayerUnit(tooltip, unit, inline)
    Tooltip.InsertCustomInfo(tooltip, unit)
    -- Health bar is left to the deferred pass / status bar OnShow hook when inline
    if not inline then Tooltip.ProcessHealthBarVisibility(tooltip, unit) end
end

-- inline = true: called from inside Blizzard's tooltip build for a refresh of a
-- unit we've already processed. Blizzard shows the tooltip itself afterwards,
-- so we skip Show/SetHeight and the health bar (handled by its OnShow hook).
function Tooltip.ProcessUnitTooltip(tooltip, unit, inline)
    if not tooltip or not unit or not UnitExists(unit) then return end
    if not TooltipDB or not TooltipDB.enabled then return end
    if IsWorldQuestTooltip(tooltip) then return end

    -- Reset state when the hovered unit changes
    local okGuid, guid = pcall(UnitGUID, unit)
    if okGuid and guid and not IsSecretValue(guid) then
        local lastGuid = ET.TooltipState:Get(tooltip, "unitGuid")
        if lastGuid ~= guid then
            ET.TooltipState:Clear(tooltip)
            ET.TooltipState:Set(tooltip, "unitGuid", guid)
        end
    end

    -- Throttle burst re-processing (e.g. self-tooltip rapid refreshes)
    local okTime, now = pcall(GetTime)
    if okTime and type(now) == "number" and okGuid and guid and not IsSecretValue(guid) then
        local lastTime = ET.TooltipState:Get(tooltip, "lastProcessedTime")
        local lastGuid = ET.TooltipState:Get(tooltip, "unitGuid")
        -- Only skip when our lines are actually still on the tooltip; skipping right
        -- after a Blizzard rebuild left it showing the plain version (flicker).
        local linesPresent = ET.TooltipState:Get(tooltip, "processedGuid") == guid
        if linesPresent and lastGuid == guid and type(lastTime) == "number" and (now - lastTime) < 0.05 then
            pcall(tooltip.SetHeight, tooltip, 0)
            pcall(tooltip.Show, tooltip)
            return
        end
        ET.TooltipState:Set(tooltip, "lastProcessedTime", now)
    end

    if TooltipDB.hideInCombat and InCombatLockdown() then return end

    local success, err = pcall(function()
        local scale = TooltipDB.scale or 1.0
        tooltip:SetScale(scale)
        ET.Tooltip:ApplyMaxWidthAndWrap(tooltip)

        if UnitIsPlayer(unit) then
            Tooltip.ProcessPlayerUnit(tooltip, unit, inline)
        elseif not inline then
            Tooltip.ProcessHealthBarVisibility(tooltip, unit)
        end

        if ET.TooltipStyling then
            ET.TooltipStyling:ApplyAdvancedStyling(tooltip, unit)
        end
        ET.FontManager:ApplyFonts(tooltip, true)
        ET.TextFiltering.FilterTooltipLines(tooltip, unit)
        ET.TextFiltering.ApplyTooltipColoring(tooltip, unit)

        if not inline then
            pcall(tooltip.SetHeight, tooltip, 0)
            tooltip:Show()
        end
    end)

    if not success then
        if TooltipDB.debugMode then
            print("Tooltip: Error in ProcessUnitTooltip:", err)
        end
        local scale = TooltipDB.scale or 1.0
        tooltip:SetScale(scale)
        ET.Tooltip:ApplyMaxWidthAndWrap(tooltip)
    end
end

-- All tooltip mutations are deferred via C_Timer.After(0) to stay outside Blizzard's
-- secure tooltip processing chain. Modifying inside the chain taints the frame and
-- causes SetWatch() on GameTooltipStatusBar to fail with "Lua Taint: Tooltip".
function Tooltip.SetupUnifiedTooltipProcessor()
    if not TooltipDataProcessor or not TooltipDataProcessor.AddTooltipPostCall or not Enum.TooltipDataType then
        if ET.SetupBackupTooltipHooks then
            ET:SetupBackupTooltipHooks()
        end
        return
    end

    local function DeferTooltipWork(tooltip, workFunc)
        C_Timer.After(0, function()
            if not tooltip then return end
            local ok, err = pcall(workFunc)
            if not ok and TooltipDB and TooltipDB.debugMode then
                print("|cffff0000Tooltip Error:|r " .. tostring(err))
            end
        end)
    end

    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip)
        if isInRestrictedInstance then return end
        if not tooltip or not tooltip.GetUnit then return end
        if not TooltipDB or not TooltipDB.enabled then return end
        if IsWorldQuestTooltip(tooltip) then return end

        -- Blizzard just rebuilt the lines, so ours are gone: allow them to be added
        -- again. (Only touches our own state table, never the tooltip.)
        local wasProcessed = ET.TooltipState:Get(tooltip, "processedGuid")
        ET.TooltipState:Set(tooltip, "processedGuid", nil)

        -- Periodic refresh of the same unit (unit frames rebuild ~5x a second):
        -- re-apply our changes now, in the same frame, so Blizzard's plain version
        -- never reaches the screen. First shows stay deferred (status bar taint).
        if wasProcessed then
            local unit = SafeGetUnit(tooltip)
            local okG, guid = pcall(UnitGUID, unit or "none")
            if unit and okG and guid and not IsSecretValue(guid) and guid == wasProcessed then
                local ok, err = pcall(Tooltip.ProcessUnitTooltip, tooltip, unit, true)
                if ok then return end
                if TooltipDB.debugMode then print("|cffff0000Tooltip Error:|r " .. tostring(err)) end
            end
        end

        DeferTooltipWork(tooltip, function()
            local unit = SafeGetUnit(tooltip)
            if not unit or not UnitExists(unit) then return end
            Tooltip.ProcessUnitTooltip(tooltip, unit)
        end)
    end)

    -- Safety net for the immediate item pass below (same idea as EllesmereUI's tooltip skin):
    -- on the Show that follows an item postcall, re-apply fonts/wrap, re-Show once so the
    -- size is recalculated with our fonts, then clamp max width now that the width is
    -- measured. Only runs for tooltips flagged by the item postcall, never for units.
    -- Re-Show is pcall'd and reentrancy-guarded; it is optional polish.
    local itemShowPending = setmetatable({}, { __mode = "k" })
    local itemReshowing   = setmetatable({}, { __mode = "k" })

    -- Primary item tooltips get fonts + width/wrap; comparison ("Equipped") tooltips get
    -- fonts only, so they match the main tooltip without changing Blizzard's comparison layout.
    local primaryItemTips    = {}
    local comparisonItemTips = {}
    for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
        if tip then primaryItemTips[tip] = true end
    end
    for _, tip in ipairs({ _G.ShoppingTooltip1, _G.ShoppingTooltip2,
                           _G.ItemRefShoppingTooltip1, _G.ItemRefShoppingTooltip2 }) do
        if tip then comparisonItemTips[tip] = true end
    end

    local function ApplyItemFontsAndWrap(tip)
        if primaryItemTips[tip] and ET.Tooltip and ET.Tooltip.ApplyMaxWidthAndWrap then
            ET.Tooltip:ApplyMaxWidthAndWrap(tip)
        end
        ET.FontManager:ApplyFonts(tip)
    end

    local hookTips = {}
    for tip in pairs(primaryItemTips)    do hookTips[#hookTips + 1] = tip end
    for tip in pairs(comparisonItemTips) do hookTips[#hookTips + 1] = tip end

    for _, tip in ipairs(hookTips) do
        if tip and tip.HookScript then
            tip:HookScript("OnShow", function(self)
                if itemReshowing[self] or not itemShowPending[self] then return end
                itemShowPending[self] = nil
                if not TooltipDB or not TooltipDB.enabled then return end
                if self.IsForbidden and self:IsForbidden() then return end
                itemReshowing[self] = true
                pcall(function()
                    ApplyItemFontsAndWrap(self)
                    self:Show()
                    if primaryItemTips[self] and ET.Tooltip and ET.Tooltip.ApplyMaxWidthAndWrap then
                        ET.Tooltip:ApplyMaxWidthAndWrap(self)
                    end
                end)
                itemReshowing[self] = nil
            end)
            tip:HookScript("OnHide", function(self) itemShowPending[self] = nil end)
        end
    end

    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip)
        if not TooltipDB or not TooltipDB.enabled then return end
        if IsWorldQuestTooltip(tooltip) then return end
        if _G.WorldMapFrame and _G.WorldMapFrame:IsShown() then return end

        -- Some owners (Auction House rows, etc.) rebuild the tooltip every UpdateTooltip
        -- tick, which resets fonts/wrapping. If we only re-apply next frame, every rebuild
        -- shows one unstyled frame -> visible flicker. Fonts/wrap are plain FontString
        -- calls (no GetUnit / status bar involvement), so apply them immediately too.
        if primaryItemTips[tooltip] or comparisonItemTips[tooltip] then
            itemShowPending[tooltip] = true
            pcall(ApplyItemFontsAndWrap, tooltip)
        end

        DeferTooltipWork(tooltip, function()
            if not ET.TooltipStyling then return end
            ET.TooltipStyling:ApplyAdvancedStyling(tooltip, nil)
            -- Full processing only for primary tooltip frames
            if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
            local scale = TooltipDB.scale or 1.0
            tooltip:SetScale(scale)
            ET.Tooltip:ApplyMaxWidthAndWrap(tooltip)
            ET.FontManager:ApplyFonts(tooltip)
        end)
    end)

    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Spell, function(tooltip)
        if isInRestrictedInstance then return end
        if not TooltipDB or not TooltipDB.enabled then return end
        if IsWorldQuestTooltip(tooltip) then return end

        DeferTooltipWork(tooltip, function()
            ET.Tooltip:ApplyMaxWidthAndWrap(tooltip)
        end)
    end)
end

function Tooltip.OnInspectReady(guid)
    if ET.IlvlScanner then
        ET.IlvlScanner.OnInspectReady(guid)
        return
    end

    -- Classic: no slot scanner, just store spec/role for this GUID
    local unit = UnitTokenFromGUID and UnitTokenFromGUID(guid)
    if not unit then
        for _, u in ipairs({ "mouseover", "target", "focus" }) do
            if UnitExists(u) and UnitGUID(u) == guid then unit = u; break end
        end
    end
    if not unit or not ET.Utils then return end
    classicInspect[guid] = { specName = ET.Utils:GetSpec(unit), role = ET.Utils:GetRole(unit) }

    if GameTooltip:IsShown() and SafeGUID(SafeGetUnit(GameTooltip) or "none") == guid then
        ET.TooltipState:Clear(GameTooltip)
        pcall(GameTooltip.SetUnit, GameTooltip, unit)
    end
end

function Tooltip.Initialize()
    if not TooltipDB then return end

    -- Applies fonts up front so the very first tooltip already uses them
    if ET.FontManager and ET.FontManager.EnsureFontsCreated then
        pcall(ET.FontManager.EnsureFontsCreated, ET.FontManager)
    end

    -- Zone change tracking for restricted instance state.
    -- Only PLAYER_ENTERING_WORLD and ZONE_CHANGED_NEW_AREA can change instance type.
    UpdateRestrictedState()
    if not Tooltip.restrictedStateFrame then
        Tooltip.restrictedStateFrame = CreateFrame("Frame")
        Tooltip.restrictedStateFrame:SetScript("OnEvent", function()
            UpdateRestrictedState()
        end)
        Tooltip.restrictedStateFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
        Tooltip.restrictedStateFrame:RegisterEvent("PLAYER_LEAVING_WORLD")
        Tooltip.restrictedStateFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    end

    if ET.TextFiltering and ET.TextFiltering.Initialize then
        ET.TextFiltering.Initialize()
    end

    -- Migrate legacy anchorToMouse setting
    if TooltipDB.anchorToMouse and TooltipDB.anchoring == "default" then
        TooltipDB.anchoring    = "mouse"
        TooltipDB.anchorToMouse = false
    end

    if ET.TooltipAnchoring then
        ET.TooltipAnchoring:SetupAnchorHook()
    end

    if ET.TooltipStyling and ET.TooltipStyling.SkinHealthBar then
        ET.TooltipStyling:SkinHealthBar()
    end

    if GameTooltip then
        -- Re-hide health bar immediately if Blizzard re-shows it after our hook ran
        if not Tooltip.statusBarHooksInstalled and GameTooltipStatusBar and GameTooltipStatusBar.HookScript then
            Tooltip.statusBarHooksInstalled = true
            pcall(GameTooltipStatusBar.HookScript, GameTooltipStatusBar, "OnShow", function()
                if not TooltipDB or not TooltipDB.enabled then return end
                if isInRestrictedInstance then
                    pcall(ApplyRestrictedInstanceHealthBarVisibility)
                    return
                end
                local unit = UnitExists("mouseover") and "mouseover" or (UnitExists("target") and "target" or nil)
                if not unit then return end
                local shouldHide = (UnitIsPlayer(unit) and TooltipDB.hideHealthBar)
                               or (not UnitIsPlayer(unit) and TooltipDB.hideNPCHealthBar)
                if shouldHide then GameTooltipStatusBar:Hide() end
            end)
        end

        -- Styling cleanup is deferred one frame and skipped if the tooltip is shown again.
        -- Owners that refresh via SetOwner (Auction House rows, etc.) hide + re-show the
        -- tooltip every tick; an immediate cleanup removed our background/border on each
        -- refresh and it only came back a frame later -> visible flicker.
        GameTooltip:HookScript("OnHide", function(self)
            ET.TooltipState:Clear(self)
            if not ET.TooltipStyling then return end
            C_Timer.After(0, function()
                if not self:IsShown() then
                    ET.TooltipStyling:CleanupTooltipStyling(self)
                end
            end)
        end)

        -- Blizzard fades the tooltip over ~3 seconds when a target exists instead of hiding instantly.
        -- hooksecurefunc preserves the secure environment; overwriting the global directly would taint it.
        -- Hide Instantly: hide at once. Otherwise Hide Delay (seconds, 0 = WoW default fade)
        -- hides the tooltip after that long. A new tooltip (SetOwner) cancels a pending hide.
        local hideToken = 0

        local function OnTooltipLeave(tip)
            if not TooltipDB or not TooltipDB.enabled then return end
            if TooltipDB.instantHide ~= false then
                tip:Hide()
                return
            end
            local delay = tonumber(TooltipDB.hideDelay) or 0
            if delay <= 0 then return end
            hideToken = hideToken + 1
            local token = hideToken
            C_Timer.After(delay, function()
                if token == hideToken and tip:IsShown() then tip:Hide() end
            end)
        end

        hooksecurefunc(GameTooltip, "SetOwner", function() hideToken = hideToken + 1 end)

        hooksecurefunc("GameTooltip_Hide", function()
            OnTooltipLeave(GameTooltip)
        end)

        -- World-unit tooltips (players/NPCs under the cursor in the 3D world) are faded by the
        -- client via FadeOut rather than GameTooltip_Hide, so hook that too.
        if GameTooltip.FadeOut then
            hooksecurefunc(GameTooltip, "FadeOut", function(self)
                OnTooltipLeave(self)
            end)
        end

        -- Fallback for clients that fade world-unit tooltips internally without calling FadeOut:
        -- once the mouseover unit is gone, treat it as leaving.
        -- Armed from OnUpdate (not just OnShow): for some NPCs (innkeepers, vendors, other
        -- interactables) mouseover isn't set yet when OnShow fires, or the tooltip is refreshed
        -- in place without a new OnShow, so an OnShow-only check missed them.
        local worldUnitTip = false
        local function IsWorldOwner(owner)
            return owner == UIParent or owner == WorldFrame
        end
        hooksecurefunc(GameTooltip, "SetOwner", function() worldUnitTip = false end)
        GameTooltip:HookScript("OnHide", function() worldUnitTip = false end)
        GameTooltip:HookScript("OnUpdate", function(self)
            if not IsWorldOwner(self:GetOwner()) then
                worldUnitTip = false
                return
            end
            if UnitExists("mouseover") then
                worldUnitTip = true
            elseif worldUnitTip then
                worldUnitTip = false
                OnTooltipLeave(self)
            end
        end)

        GameTooltip:HookScript("OnShow", function(self)
            if TooltipDB and TooltipDB.enabled and TooltipDB.hideInCombat and InCombatLockdown() then
                self:Hide()
                return
            end
            -- Unstyled tooltips: drop any styling left over from the previous tooltip
            -- (cleanup on hide is deferred, see OnHide above)
            if IsWorldQuestTooltip(self) then
                if ET.TooltipStyling then ET.TooltipStyling:CleanupTooltipStyling(self) end
                return
            end

            -- Suppress Blizzard's NineSlice so our custom background renders cleanly
            local canRestyleBackground = TooltipDB
                and TooltipDB.enabled
                and not (_G.WorldMapFrame and _G.WorldMapFrame:IsShown())
            if not canRestyleBackground and ET.TooltipStyling then
                ET.TooltipStyling:CleanupTooltipStyling(self)
            end
            if canRestyleBackground and self.NineSlice then
                pcall(function()
                    self.NineSlice:SetAlpha(0)
                    self.NineSlice:Hide()
                end)
            end

            if isInRestrictedInstance then
                RestrictedPassNextFrame(self)
                return
            end

            if _G.WorldMapFrame and _G.WorldMapFrame:IsShown() then return end

            C_Timer.After(0, function()
                if isInRestrictedInstance then return end
                if _G.WorldMapFrame and _G.WorldMapFrame:IsShown() then return end
                if not self:IsShown() then return end
                pcall(function()
                    local unit = (not TooltipHasSpell(self)) and SafeGetUnit(self) or nil
                    if unit and UnitExists(unit) then
                        Tooltip.ProcessUnitTooltip(self, unit)
                    elseif TooltipDB and TooltipDB.enabled then
                        StyleNonUnitTooltip(self)
                    end
                end)
            end)
        end)

        if not Tooltip.hooksInstalled then
            Tooltip.hooksInstalled = true

            local function SafeHookScript(frame, scriptName, handler)
                if not frame or not frame.HookScript then return end
                if frame.HasScript and not frame:HasScript(scriptName) then return end
                pcall(frame.HookScript, frame, scriptName, handler)
            end

            SafeHookScript(GameTooltip, "OnTooltipSetUnit", function(self)
                if IsWorldQuestTooltip(self) then return end
                if not TooltipDB or not TooltipDB.enabled then return end
                if isInRestrictedInstance then
                    RestrictedPassNextFrame(self)
                    return
                end
                if TooltipHasSpell(self) then return end

                local unit = SafeGetUnit(self)
                if not unit or not UnitExists(unit) then return end

                C_Timer.After(0, function()
                    if isInRestrictedInstance then return end
                    if not self:IsShown() then return end
                    if TooltipHasSpell(self) then return end
                    local currentUnit = SafeGetUnit(self)
                    if currentUnit == unit and UnitExists(unit) then
                        Tooltip.ProcessUnitTooltip(self, unit)
                    end
                end)
            end)

            SafeHookScript(GameTooltip, "OnTooltipSetItem", function(self)
                if IsWorldQuestTooltip(self) then return end
                if isInRestrictedInstance then
                    RestrictedCosmeticsNextFrame(self)
                    return
                end
                if not TooltipDB or not TooltipDB.enabled then return end

                C_Timer.After(0, function()
                    if self:IsShown() then StyleNonUnitTooltip(self) end
                end)
            end)

            SafeHookScript(GameTooltip, "OnTooltipSetSpell", function(self)
                if IsWorldQuestTooltip(self) then return end
                if isInRestrictedInstance then
                    RestrictedCosmeticsNextFrame(self)
                    return
                end
                if not TooltipDB or not TooltipDB.enabled then return end

                C_Timer.After(0, function()
                    if not self:IsShown() then return end
                    ET.Tooltip:ApplyMaxWidthAndWrap(self)
                end)
            end)
        end
    end
end
