local addonName, ET = ...

-- Item level and stat information:
--   * Player tooltips: a secondary-stats line (real % for yourself, gear ratings for others)
--   * Item tooltips:   item level difference vs. what you have equipped, and a
--                      stat-by-stat comparison while Shift is held
-- Only reads data and appends lines; never writes to Blizzard frames.

ET.ItemStats = ET.ItemStats or {}
local ItemStats = ET.ItemStats
local L = ET.L

local function pick(namespace, member)
    local ns = rawget(_G, namespace)
    local fn = ns and ns[member]
    if type(fn) == "function" then return fn end
    return rawget(_G, member)
end

local GetItemStats             = pick("C_Item", "GetItemStats")
local GetItemInfoInstant       = ET.API and ET.API.GetItemInfoInstant
local GetDetailedItemLevelInfo = ET.API and ET.API.GetDetailedItemLevelInfo
local IsEquippableItem         = pick("C_Item", "IsEquippableItem")

-- Modern stat rules (ratings, Mastery/Vers, DR). False on Classic and on Forever,
-- which runs the Retail engine but vanilla content.
local IS_RETAIL = ET.compat and ET.compat.isRetail or false
-- Retail engine (Retail + Forever): Upgrade % is offered on both
local HAS_MODERN = ET.compat and ET.compat.modernEngine or false

local IsSecure = ET.IsSecure

local function Enabled(key)
    return TooltipDB and TooltipDB.enabled and TooltipDB[key] ~= false
end

-- Stat definitions

-- Secondary stats shown on player tooltips. `keys` are GetItemStats() keys;
-- `cr` is the combat rating used for the player's own live percentage.
local SECONDARIES = {
    { id = "crit",    short = "Crit",    color = "ffe04848", keys = { "ITEM_MOD_CRIT_RATING_SHORT" },    cr = "CR_CRIT_SPELL" },
    { id = "haste",   short = "Haste",   color = "ff3fc7eb", keys = { "ITEM_MOD_HASTE_RATING_SHORT" },   cr = "CR_HASTE_SPELL" },
    { id = "mastery", short = "Mastery", color = "ffaa66ff", keys = { "ITEM_MOD_MASTERY_RATING_SHORT" }, cr = "CR_MASTERY" },
    { id = "vers",    short = "Vers",    color = "ff40d080", keys = { "ITEM_MOD_VERSATILITY" },          cr = "CR_VERSATILITY_DAMAGE_DONE" },
}

-- Classic-era secondaries (no mastery/versatility on older clients)
if not IS_RETAIL then
    SECONDARIES = {
        { id = "crit",  short = "Crit",  color = "ffe04848", keys = { "ITEM_MOD_CRIT_RATING_SHORT", "ITEM_MOD_CRIT_RATING" } },
        { id = "haste", short = "Haste", color = "ff3fc7eb", keys = { "ITEM_MOD_HASTE_RATING_SHORT", "ITEM_MOD_HASTE_RATING" } },
        { id = "hit",   short = "Hit",   color = "ffffd100", keys = { "ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_HIT_RATING" } },
        { id = "exp",   short = "Exp",   color = "ffff8040", keys = { "ITEM_MOD_EXPERTISE_RATING_SHORT" } },
        { id = "mastery", short = "Mastery", color = "ffaa66ff", keys = { "ITEM_MOD_MASTERY_RATING_SHORT" } },
    }
end

-- Magic resistances (Classic / Forever). `index` is the UnitResistance() school;
-- `key` is the GetItemStats() key for the same school.
local RESISTS = {
    { id = "fire",   index = 2, key = "RESISTANCE2_NAME", short = "Fire",   color = "ffff6a33" },
    { id = "nature", index = 3, key = "RESISTANCE3_NAME", short = "Nature", color = "ff4cd94c" },
    { id = "frost",  index = 4, key = "RESISTANCE4_NAME", short = "Frost",  color = "ff69ccf0" },
    { id = "shadow", index = 5, key = "RESISTANCE5_NAME", short = "Shadow", color = "ffaa66ff" },
    { id = "arcane", index = 6, key = "RESISTANCE6_NAME", short = "Arcane", color = "fff0e0ff" },
}

-- Display order for the Shift comparison; anything not listed sorts after, alphabetically.
local COMPARE_ORDER = {
    ITEM_MOD_STRENGTH_SHORT = 1, ITEM_MOD_AGILITY_SHORT = 2, ITEM_MOD_INTELLECT_SHORT = 3,
    ITEM_MOD_STAMINA_SHORT = 4,
    ITEM_MOD_CRIT_RATING_SHORT = 10, ITEM_MOD_HASTE_RATING_SHORT = 11,
    ITEM_MOD_MASTERY_RATING_SHORT = 12, ITEM_MOD_VERSATILITY = 13,
    ITEM_MOD_CR_LIFESTEAL_SHORT = 20, ITEM_MOD_CR_AVOIDANCE_SHORT = 21, ITEM_MOD_CR_SPEED_SHORT = 22,
}

-- Keys that are not real stats and should never be compared
local IGNORE_KEYS = {
    ITEM_MOD_ITEM_LEVEL = true,
}

local function StatLabel(key)
    local s = rawget(_G, key)
    if type(s) == "string" and s ~= "" and not s:find("%%") then return s end
    local label = key:gsub("^ITEM_MOD_", ""):gsub("_SHORT$", ""):gsub("_", " "):lower()
    return (label:gsub("^%l", string.upper))
end

local function FormatRating(n)
    n = math.floor(n + 0.5)
    if n >= 10000 then return string.format("%.1fk", n / 1000) end
    if n >= 1000 then
        local s = tostring(n)
        return s:sub(1, -4) .. "," .. s:sub(-3)
    end
    return tostring(n)
end

local function SafeItemStats(link)
    if not GetItemStats or not link then return nil end
    local ok, stats = pcall(GetItemStats, link)
    if ok and type(stats) == "table" then return stats end
    return nil
end

-- Player tooltips

-- Sum secondary ratings across a set of equipped item links.
-- Returns { crit = n, haste = n, ... } or nil when nothing could be read
-- (e.g. item data not yet cached).
function ItemStats.ComputeGearStats(links)
    if not links then return nil end
    local totals, any = {}, false
    for _, link in pairs(links) do
        local stats = SafeItemStats(link)
        if stats then
            for _, def in ipairs(SECONDARIES) do
                for _, key in ipairs(def.keys) do
                    local v = stats[key]
                    if type(v) == "number" and v > 0 then
                        totals[def.id] = (totals[def.id] or 0) + v
                        any = true
                    end
                end
            end
            if not IS_RETAIL then
                for _, def in ipairs(RESISTS) do
                    local v = stats[def.key]
                    if type(v) == "number" and v > 0 then
                        totals[def.id] = (totals[def.id] or 0) + v
                        any = true
                    end
                end
            end
        end
    end
    return any and totals or nil
end

-- Live percentages for the player (includes buffs)
local function GetPlayerPercents()
    local out = {}
    local function read(fn, ...)
        if type(fn) ~= "function" then return nil end
        local ok, v = pcall(fn, ...)
        if ok and type(v) == "number" and IsSecure(v) then return v end
        return nil
    end
    if not IS_RETAIL then
        -- Classic / Forever: crit and +hit are plain percentages
        out.crit = read(rawget(_G, "GetCritChance"))
        out.hit  = read(rawget(_G, "GetHitModifier"))
        return next(out) and out or nil
    end
    out.crit    = read(rawget(_G, "GetCritChance"))
    out.haste   = read(rawget(_G, "GetHaste"))
    out.mastery = read(rawget(_G, "GetMasteryEffect"))
    local cr = rawget(_G, "CR_VERSATILITY_DAMAGE_DONE")
    if cr then
        local a = read(rawget(_G, "GetCombatRatingBonus"), cr)
        local b = read(rawget(_G, "GetVersatilityBonus"), cr)
        if a then out.vers = a + (b or 0) end
    end
    return next(out) and out or nil
end

local function GetPlayerRatings()
    local getRating = rawget(_G, "GetCombatRating")
    if type(getRating) ~= "function" then return nil end
    local out, any = {}, false
    for _, def in ipairs(SECONDARIES) do
        local cr = def.cr and rawget(_G, def.cr)
        if cr then
            local ok, v = pcall(getRating, cr)
            if ok and type(v) == "number" and IsSecure(v) and v > 0 then
                out[def.id] = v
                any = true
            end
        end
    end
    return any and out or nil
end

-- Builds "Haste 6,880  Crit 4,210 ..." sorted highest first, so the line
-- doubles as the player's stat priority at a glance.
local function BuildStatsText(values, isPercent)
    local list = {}
    for _, def in ipairs(SECONDARIES) do
        local v = values[def.id]
        if v and v > 0 then tinsert(list, { def = def, v = v }) end
    end
    if #list == 0 then return nil end
    if not isPercent then
        table.sort(list, function(a, b) return a.v > b.v end)
    end
    local parts = {}
    for _, e in ipairs(list) do
        local val = isPercent and string.format("%.1f%%", e.v) or FormatRating(e.v)
        tinsert(parts, "|c" .. e.def.color .. (L[e.def.short] or e.def.short) .. "|r " .. val)
    end
    return table.concat(parts, "  ")
end

-- Hidden while every school is 0; once any school is above 0, all five are
-- shown on one line (zeros included) so they're easy to compare.
local function BuildResistText(values)
    local any = false
    for _, def in ipairs(RESISTS) do
        local v = values[def.id]
        if v and v > 0 then any = true break end
    end
    if not any then return nil end

    local parts = {}
    for _, def in ipairs(RESISTS) do
        local v = math.floor((values[def.id] or 0) + 0.5)
        local num = v > 0 and tostring(v) or "|cff808080" .. v .. "|r"
        tinsert(parts, "|c" .. def.color .. (L[def.short] or def.short) .. "|r " .. num)
    end
    return table.concat(parts, "  ")
end

local function GetPlayerResists()
    local fn = rawget(_G, "UnitResistance")
    if type(fn) ~= "function" then return nil end
    local out = {}
    for _, def in ipairs(RESISTS) do
        local ok, _, total = pcall(fn, "player", def.index)
        if ok and type(total) == "number" and IsSecure(total) then out[def.id] = total end
    end
    return out
end

-- Gear stat totals from this unit's own inspect entry
local function InspectedStats(unit)
    local guid = UnitGUID(unit)
    if not guid or not IsSecure(guid) or not ET.Tooltip or not ET.Tooltip.GetInspectInfo then return nil end
    local c = ET.Tooltip.GetInspectInfo(guid)
    return c and c.stats
end

local function AddResistLine(add, unit)
    if IS_RETAIL or not Enabled("showResists") then return end
    local values
    if UnitIsUnit(unit, "player") then
        values = GetPlayerResists()
    else
        values = InspectedStats(unit)
    end
    local text = values and BuildResistText(values)
    if text then add(L["Resist:"] or "Resist:", text) end
end

-- Called from Tooltip.InsertCustomInfo after the item level line.
-- add(label, value) is its duplicate-safe line adder.
function ItemStats.AddPlayerLines(tooltip, unit, add)
    if not tooltip or not unit then return end
    add = add or function(label, value) tooltip:AddDoubleLine(label, value, 1, 1, 0, 1, 1, 1) end
    pcall(AddResistLine, add, unit)
    if not Enabled("showStats") then return end

    local text
    if UnitIsUnit(unit, "player") then
        local pct = GetPlayerPercents()
        text = pct and BuildStatsText(pct, true)
        if not text then
            local ratings = GetPlayerRatings()
            text = ratings and BuildStatsText(ratings, false)
        end
    else
        local stats = InspectedStats(unit)
        text = stats and BuildStatsText(stats, false)
    end

    if text then add(L["Stats:"] or "Stats:", text) end
end

-- Item tooltips

local EQUIP_SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 },
    INVTYPE_BODY = { 4 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 16, 18 }, INVTYPE_RANGEDRIGHT = { 16, 18 },
    INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

local function ItemLevelOf(link)
    if not GetDetailedItemLevelInfo or not link then return nil end
    local ok, lvl = pcall(GetDetailedItemLevelInfo, link)
    if ok and type(lvl) == "number" and lvl > 0 then return lvl end
    return nil
end

-- For multi-slot items (rings, trinkets, 1H weapons) compare against the
-- lowest equipped one - that's the piece you'd replace.
local function GetEquippedForSlot(equipLoc)
    local slots = EQUIP_SLOTS[equipLoc]
    if not slots then return nil end
    local bestLink, bestLevel
    for _, slot in ipairs(slots) do
        local link = GetInventoryItemLink("player", slot)
        if link then
            local lvl = ItemLevelOf(link)
            if lvl and (not bestLevel or lvl < bestLevel) then
                bestLink, bestLevel = link, lvl
            end
        end
    end
    return bestLink, bestLevel
end

local function IsEquippedLink(link, equipLoc)
    local slots = EQUIP_SLOTS[equipLoc]
    if not slots then return false end
    for _, slot in ipairs(slots) do
        if GetInventoryItemLink("player", slot) == link then return true end
    end
    return false
end

local function AddStatComparison(tooltip, newLink, oldLink)
    local newStats = SafeItemStats(newLink)
    local oldStats = SafeItemStats(oldLink)
    if not newStats or not oldStats then return end

    local keys, seen = {}, {}
    for k in pairs(newStats) do if not IGNORE_KEYS[k] and not seen[k] then seen[k] = true; tinsert(keys, k) end end
    for k in pairs(oldStats) do if not IGNORE_KEYS[k] and not seen[k] then seen[k] = true; tinsert(keys, k) end end
    table.sort(keys, function(a, b)
        local oa, ob = COMPARE_ORDER[a] or 100, COMPARE_ORDER[b] or 100
        if oa ~= ob then return oa < ob end
        return a < b
    end)

    local header = false
    for _, k in ipairs(keys) do
        local a, b = newStats[k], oldStats[k]
        if (a == nil or type(a) == "number") and (b == nil or type(b) == "number") then
            local diff = (a or 0) - (b or 0)
            if diff ~= 0 then
                if not header then
                    tooltip:AddLine(" ")
                    tooltip:AddLine(L["Compared to equipped:"] or "Compared to equipped:", 1, 0.82, 0)
                    header = true
                end
                local r, g = diff > 0 and 0.1 or 1, diff > 0 and 1 or 0.25
                local valueText = (diff > 0 and "+" or "-") .. FormatRating(math.abs(diff))
                tooltip:AddDoubleLine(StatLabel(k), valueText, 0.8, 0.8, 0.8, r, g, 0.25)
            end
        end
    end
    if not header then
        tooltip:AddLine(" ")
        tooltip:AddLine(L["No stat differences"] or "No stat differences", 0.6, 0.6, 0.6)
    end
end

-- Upgrade score (per-spec weights from Data/StatWeights.lua)

-- GetItemStats key -> Pawn stat name
local WEIGHT_KEYS = {
    ITEM_MOD_STRENGTH_SHORT       = "Strength",
    ITEM_MOD_AGILITY_SHORT        = "Agility",
    ITEM_MOD_INTELLECT_SHORT      = "Intellect",
    ITEM_MOD_STAMINA_SHORT        = "Stamina",
    ITEM_MOD_CRIT_RATING_SHORT    = "CritRating",
    ITEM_MOD_HASTE_RATING_SHORT   = "HasteRating",
    ITEM_MOD_MASTERY_RATING_SHORT = "MasteryRating",
    ITEM_MOD_VERSATILITY          = "Versatility",
    ITEM_MOD_CR_LIFESTEAL_SHORT   = "Leech",
    ITEM_MOD_CR_AVOIDANCE_SHORT   = "Avoidance",
    ITEM_MOD_CR_SPEED_SHORT       = "MovementSpeed",
    RESISTANCE0_NAME              = "Armor",
}
local PRIMARY_WORD = { Strength = "STRENGTH", Agility = "AGILITY", Intellect = "INTELLECT" }

local function GetSpecWeights()
    -- Weights are Retail (AMR). Forever's C_SpecializationInfo.GetSpecialization()
    -- returns 1 despite having no specs, which would score vanilla gear with Retail
    -- weights (no Spirit, MP5, AP, hit...). Stay silent until Forever has its own.
    if not (ET.compat and ET.compat.isRetail) then return nil end
    local data = ET.StatWeights and ET.StatWeights.weights
    if not data then return nil end
    local _, _, classID = UnitClass("player")
    local getSpec = ET.API and ET.API.GetSpecialization
    local specIndex = getSpec and getSpec()
    if not classID or not specIndex then return nil end
    local w = data[classID] and data[classID][specIndex]
    if not w then return nil end
    local primary
    for name in pairs(PRIMARY_WORD) do if w[name] then primary = name end end
    return w, primary, specIndex
end

local function ScoreItem(link, weights, primary)
    local stats = SafeItemStats(link)
    if not stats then return nil end
    local score = 0
    for key, value in pairs(stats) do
        if type(value) == "number" then
            local name = WEIGHT_KEYS[key]
            if name then
                score = score + value * (weights[name] or 0)
            elseif primary and key:find("^ITEM_MOD_") and not key:find("RATING")
                and key:find(PRIMARY_WORD[primary]) then
                -- Combined primaries, e.g. "Agility or Intellect" items
                score = score + value * weights[primary]
            end
        end
    end
    return score
end

local function AddUpgradeLine(tooltip, link, equipLoc)
    local weights, primary, specIndex = GetSpecWeights()
    if not weights then return end

    local newScore = ScoreItem(link, weights, primary)
    if not newScore or newScore <= 0 then return end

    -- What this item would replace
    local oldScore
    if equipLoc == "INVTYPE_2HWEAPON" then
        local mh = GetInventoryItemLink("player", 16)
        local oh = GetInventoryItemLink("player", 17)
        if mh then oldScore = (ScoreItem(mh, weights, primary) or 0) + (oh and ScoreItem(oh, weights, primary) or 0) end
    else
        for _, slot in ipairs(EQUIP_SLOTS[equipLoc] or {}) do
            local eq = GetInventoryItemLink("player", slot)
            local s = eq and ScoreItem(eq, weights, primary)
            if s and (not oldScore or s < oldScore) then oldScore = s end
        end
    end
    if not oldScore or oldScore <= 0 then return end

    local pct = (newScore - oldScore) / oldScore * 100
    if math.abs(pct) < 0.1 then return end

    local specLabel = ""
    local getInfo = ET.API and ET.API.GetSpecializationInfo
    if getInfo then
        local ok, _, specName = pcall(getInfo, specIndex)
        if ok and type(specName) == "string" then specLabel = " |cff999999(" .. specName .. ")|r" end
    end

    if pct > 0 then
        tooltip:AddLine(string.format(L["Upgrade: +%.1f%%"] or "Upgrade: +%.1f%%", pct) .. specLabel, 0.1, 1, 0.25)
    else
        tooltip:AddLine(string.format(L["Downgrade: %.1f%%"] or "Downgrade: %.1f%%", pct) .. specLabel, 1, 0.25, 0.25)
    end
end

-- Blizzard colours the armour/weapon type (right side, e.g. "Mail") and the
-- "Classes:" line red when you can't use the item. Reading that colour works on
-- every client and covers armour types, weapon skills, shields and class-locked gear.
-- Level requirements are ignored on purpose: that gear is still a future upgrade.
local function IsRed(fs)
    if not fs or not fs:IsShown() then return false end
    local ok, r, g, b = pcall(fs.GetTextColor, fs)
    return ok and type(r) == "number" and IsSecure(r) and r > 0.9 and g < 0.25 and b < 0.25
end

local CLASSES_PREFIX = type(ITEM_CLASSES_ALLOWED) == "string" and ITEM_CLASSES_ALLOWED:match("^([^%%]+)") or nil

local function CannotEquip(tooltip)
    local name = tooltip.GetName and tooltip:GetName()
    if not name then return false end
    local n = math.min(tooltip:NumLines() or 0, 12)
    for i = 2, n do
        local right = _G[name .. "TextRight" .. i]
        if IsRed(right) then
            local ok, t = pcall(right.GetText, right)
            if ok and type(t) == "string" and IsSecure(t) and t ~= "" then return true, t end
        end
        if CLASSES_PREFIX then
            local left = _G[name .. "TextLeft" .. i]
            if IsRed(left) then
                local ok, t = pcall(left.GetText, left)
                if ok and type(t) == "string" and IsSecure(t) and t:find(CLASSES_PREFIX, 1, true) then
                    return true
                end
            end
        end
    end
    return false
end

function ItemStats.ProcessItemTooltip(tooltip)
    if not TooltipDB or not TooltipDB.enabled then return end
    local showIlvl = TooltipDB.showItemIlvlDiff ~= false
    local showDiff = TooltipDB.showItemStatDiff ~= false
    local showScore = HAS_MODERN and TooltipDB.showUpgradeScore ~= false
    if not showIlvl and not showDiff and not showScore then return end
    if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end

    local ok, _, link = pcall(tooltip.GetItem, tooltip)
    if not ok or type(link) ~= "string" or not IsSecure(link) then return end
    if not GetItemInfoInstant then return end

    local okInfo, _, _, _, equipLoc = pcall(GetItemInfoInstant, link)
    if not okInfo or not equipLoc or equipLoc == "" or not EQUIP_SLOTS[equipLoc] then return end
    if IsEquippableItem then
        local okEq, eq = pcall(IsEquippableItem, link)
        if okEq and eq == false then return end
    end

    -- Hovering something you're already wearing: nothing to compare
    if IsEquippedLink(link, equipLoc) then return end

    -- Gear your character can't wear: one clear line instead of a misleading comparison
    local blocked, what = CannotEquip(tooltip)
    if blocked then
        local text = L["Can't be equipped by your character"] or "Can't be equipped by your character"
        if what then text = text .. " (" .. what .. ")" end
        tooltip:AddLine(text, 1, 0.25, 0.25)
        return
    end

    local equippedLink, equippedLevel = GetEquippedForSlot(equipLoc)

    if showIlvl and equippedLink then
        local lvl = ItemLevelOf(link)
        if lvl and equippedLevel then
            local diff = math.floor(lvl + 0.5) - math.floor(equippedLevel + 0.5)
            local text, r, g, b
            if diff > 0 then
                text, r, g, b = "+" .. diff, 0.1, 1, 0.25
            elseif diff < 0 then
                text, r, g, b = tostring(diff), 1, 0.25, 0.25
            else
                text, r, g, b = "=", 1, 1, 0
            end
            tooltip:AddDoubleLine(L["Item Level vs Equipped:"] or "Item Level vs Equipped:",
                text .. " |cff999999(" .. math.floor(equippedLevel + 0.5) .. ")|r", 0.8, 0.8, 1, r, g, b)
        end
    end

    -- Forever: explain the swap (mana, AP, spell power, hit, health...) using the
    -- character's real talents and racials. Works against an empty slot too.
    if showScore and ET.StatBreakdown and ET.StatBreakdown.AddLines then
        local old = {}
        if equippedLink then old[1] = equippedLink end
        if equipLoc == "INVTYPE_2HWEAPON" then
            local oh = GetInventoryItemLink("player", 17)
            if oh then old[#old + 1] = oh end
        end
        pcall(ET.StatBreakdown.AddLines, tooltip, link, old)
    end

    if not equippedLink then return end

    if showScore then
        pcall(AddUpgradeLine, tooltip, link, equipLoc)
    end

    if showDiff then
        if not TooltipDB.itemStatDiffShiftOnly or IsShiftKeyDown() then
            AddStatComparison(tooltip, link, equippedLink)
        else
            tooltip:AddLine(L["Hold Shift to compare stats"] or "Hold Shift to compare stats", 0.6, 0.6, 0.6)
        end
    end
end

-- Lines must be added in the same frame the tooltip is built, or they are
-- dropped when the tooltip moves on to the next item.
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip)
        pcall(ItemStats.ProcessItemTooltip, tooltip)
    end)
elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", function(tip)
        pcall(ItemStats.ProcessItemTooltip, tip)
    end)
    if ItemRefTooltip then
        pcall(ItemRefTooltip.HookScript, ItemRefTooltip, "OnTooltipSetItem", function(tip)
            pcall(ItemStats.ProcessItemTooltip, tip)
        end)
    end
end
