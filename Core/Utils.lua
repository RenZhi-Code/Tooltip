local addonName, ET = ...

-- Shared guards for 12.0+ secret values. Every file aliases these instead of
-- keeping its own copy (local IsSecret = ET.IsSecret).
local issecretvalue = issecretvalue

function ET.IsSecret(v)
    if not issecretvalue then return false end
    local ok, secret = pcall(issecretvalue, v)
    return (ok and secret) and true or false
end
local IsSecret = ET.IsSecret

function ET.IsSecure(v)
    return not IsSecret(v)
end

-- Non-empty string we're allowed to read
function ET.UsableString(v)
    return type(v) == "string" and v ~= "" and not IsSecret(v)
end

-- only there if another addon loaded it
function ET.LSM()
    return LibStub("LibSharedMedia-3.0", true)
end

-- The unit token a tooltip is showing, or nil
function ET.SafeGetUnit(tooltip)
    if not tooltip or not tooltip.GetUnit then return nil end
    local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
    if not ok or IsSecret(unit) or type(unit) ~= "string" or unit == "" then return nil end
    return unit
end

-- The item link a tooltip is showing, or nil
function ET.SafeGetItemLink(tooltip)
    if not tooltip or not tooltip.GetItem then return nil end
    local ok, _, itemLink = pcall(tooltip.GetItem, tooltip)
    if not ok or not itemLink or IsSecret(itemLink) then return nil end
    return itemLink
end

function ET.TooltipHasSpell(tooltip)
    if not tooltip or not tooltip.GetSpell then return false end
    local ok, spellName, _, spellId = pcall(tooltip.GetSpell, tooltip)
    if not ok then return false end
    if spellId   and not IsSecret(spellId)   then return true end
    if spellName and not IsSecret(spellName) then return true end
    return false
end

do
    local build = select(4, GetBuildInfo())
    -- WoW Forever reports 1.60.x (interface 16001): the Retail 12.x ENGINE with
    -- VANILLA game content. So engine/API flags (hasC_Item) follow Retail, while
    -- game-rule flags (isRetail = modern stats/ratings/DR, hasSpec) do not.
    local isForever = build >= 16000 and build < 20000
    ET.compat = {
        isRetail     = build >= 100000,               -- modern game rules (ratings, DR, specs)
        modernEngine = build >= 100000 or isForever,  -- Retail engine: Retail + Forever
        isForever    = isForever,
        isCata       = build >= 40000 and build < 50000,
        isWrath      = build >= 30000 and build < 40000,
        isClassicEra = build < 20000 and not isForever,
        hasSpec      = build >= 40000,                -- Forever uses vanilla talent trees
        hasC_Item    = build >= 80000 or isForever,   -- Retail engine APIs
    }
end

-- Namespaced API resolvers.
-- Patch 12.1.5 removes Blizzard_DeprecatedItemScript, deleting the global item
-- functions outright. Prefer the C_* member, fall back to the global so the
-- pre-8.0 clients in our TOC keep working.
do
    local function pick(namespace, member, globalName)
        local ns = rawget(_G, namespace)
        local fn = ns and ns[member]
        if type(fn) == "function" then
            return function(...) return fn(...) end
        end
        return rawget(_G, globalName or member)
    end

    ET.API = {
        GetItemInfo              = pick("C_Item", "GetItemInfo"),
        GetItemInfoInstant       = pick("C_Item", "GetItemInfoInstant"),
        GetItemQualityColor      = pick("C_Item", "GetItemQualityColor"),
        GetDetailedItemLevelInfo = pick("C_Item", "GetDetailedItemLevelInfo"),

        -- Globals deprecated in 11.2.0, slated for removal
        GetSpecialization        = pick("C_SpecializationInfo", "GetSpecialization"),
        GetSpecializationInfo    = pick("C_SpecializationInfo", "GetSpecializationInfo"),
        -- Deprecated in 12.1.0; fallback disappears next expansion
        GetInspectSpecialization = pick("C_SpecializationInfo", "GetInspectSpecialization"),
    }
end

TooltipUtilsMixin = {}

-- Forever talents
--
-- Forever reports one placeholder spec per class (e.g. "Priest", DAMAGER), so
-- the spec API is useless there. Its vanilla talent trees run on the Retail
-- trait system as ONE trait tree with the three vanilla trees laid out side by
-- side: node posX ~1000-2800 = tab 1, ~5000-6800 = tab 2, ~9000-10900 = tab 3
-- (checked on all 9 classes). Points per tab give the vanilla "spec".
local FOREVER_TABS = {
    WARRIOR = { "Arms", "Fury", "Protection" },
    PALADIN = { "Holy", "Protection", "Retribution" },
    HUNTER  = { "Beast Mastery", "Marksmanship", "Survival" },
    ROGUE   = { "Assassination", "Combat", "Subtlety" },
    PRIEST  = { "Discipline", "Holy", "Shadow" },
    SHAMAN  = { "Elemental", "Enhancement", "Restoration" },
    MAGE    = { "Arcane", "Fire", "Frost" },
    WARLOCK = { "Affliction", "Demonology", "Destruction" },
    DRUID   = { "Balance", "Feral", "Restoration" },
}
-- Best guess from talents; the group-finder role overrides it when set.
-- Feral is DPS unless the player queued as tank.
local FOREVER_TAB_ROLES = {
    WARRIOR = { "DPS", "DPS", "Tank" },
    PALADIN = { "Healer", "Tank", "DPS" },
    PRIEST  = { "Healer", "Healer", "DPS" },
    SHAMAN  = { "DPS", "DPS", "Healer" },
    DRUID   = { "DPS", "DPS", "Healer" },
}
local INSPECT_CONFIG_ID = (Constants and Constants.TraitConsts
    and Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID) or -1

local tabOfNode = {}   -- [nodeID] = 1..3; layout never changes

local function TabForX(x)
    if type(x) ~= "number" then return nil end
    return (x < 4000 and 1) or (x < 8000 and 2) or 3
end

local function PlainNumber(v)
    if type(v) ~= "number" then return 0 end
    if IsSecret(v) then return 0 end
    return v
end

-- Returns points spent in tabs 1..3, or nil when the talents can't be read.
local function ForeverTalentPoints(unit)
    local CT, CC = rawget(_G, "C_Traits"), rawget(_G, "C_ClassTalents")
    if not (CT and CT.GetConfigInfo and CT.GetTreeNodes and CT.GetNodeInfo) then return nil end

    local configID
    if UnitIsUnit(unit, "player") then
        local ok, id = pcall(CC and CC.GetActiveConfigID)
        configID = ok and id or nil
    else
        configID = INSPECT_CONFIG_ID   -- valid after INSPECT_READY for this unit
    end
    if not configID then return nil end

    local okC, config = pcall(CT.GetConfigInfo, configID)
    if not okC or type(config) ~= "table" or not config.treeIDs then return nil end

    local pts, any = { 0, 0, 0 }, false
    for _, treeID in ipairs(config.treeIDs) do
        local okN, nodeIDs = pcall(CT.GetTreeNodes, treeID)
        for _, nodeID in ipairs(okN and nodeIDs or {}) do
            local okI, node = pcall(CT.GetNodeInfo, configID, nodeID)
            if okI and type(node) == "table" and node.ID and node.ID ~= 0 then
                any = true
                local tab = tabOfNode[nodeID]
                if not tab then
                    tab = TabForX(node.posX)
                    tabOfNode[nodeID] = tab
                end
                if tab then
                    pts[tab] = pts[tab] + PlainNumber(node.ranksPurchased or node.currentRank or node.activeRank)
                end
            end
        end
    end
    return any and pts or nil
end

-- Your own points are cached: the tooltip on your unit frame refreshes ~5x a
-- second and each read walks the whole talent tree. Any talent event clears it.
-- A failed read (talents not loaded yet) isn't cached, so it is retried.
local ReadTalentPoints = ForeverTalentPoints
local playerPoints
local talentEvents = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "TRAIT_CONFIG_UPDATED", "TRAIT_CONFIG_LIST_UPDATED",
                     "TRAIT_NODE_CHANGED", "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED",
                     "ACTIVE_PLAYER_SPECIALIZATION_CHANGED" }) do
    pcall(talentEvents.RegisterEvent, talentEvents, e)   -- not every client has every event
end
talentEvents:SetScript("OnEvent", function() playerPoints = nil end)

ForeverTalentPoints = function(unit)
    if not UnitIsUnit(unit, "player") then return ReadTalentPoints(unit) end
    if not playerPoints then playerPoints = ReadTalentPoints(unit) end
    return playerPoints
end

-- Returns tab index (1..3) with the most points, plus the points table.
local function ForeverMainTab(unit)
    local pts = ForeverTalentPoints(unit)
    if not pts then return nil end
    local best = 1
    for i = 2, 3 do if pts[i] > pts[best] then best = i end end
    if pts[best] == 0 then return nil, pts end
    return best, pts
end

local function ForeverSpec(unit)
    local _, classFile = UnitClass(unit)
    local names = classFile and FOREVER_TABS[classFile]
    if not names then return "" end
    local tab, pts = ForeverMainTab(unit)
    if not tab then return "" end
    return string.format("%s (%d/%d/%d)", names[tab], pts[1], pts[2], pts[3])
end

local GROUP_ROLES = { TANK = "Tank", HEALER = "Healer", DAMAGER = "DPS" }

local function ForeverRole(unit)
    -- The role picked in the group finder is what the player says they are
    local getRole = rawget(_G, "UnitGroupRolesAssigned")
    if getRole then
        local ok, r = pcall(getRole, unit)
        if ok and type(r) == "string" and GROUP_ROLES[r] then return GROUP_ROLES[r] end
    end
    local _, classFile = UnitClass(unit)
    if not classFile or not FOREVER_TABS[classFile] then return "" end
    local tab = ForeverMainTab(unit)
    if not tab then return "" end
    local roles = FOREVER_TAB_ROLES[classFile]
    return roles and roles[tab] or "DPS"
end

-- Spec name and role from the spec API (inspect data for others, own spec for
-- the player). Returns nothing where specs don't exist.
local function SpecInfo(unit)
    if not unit or not ET.compat.hasSpec or not GetSpecializationInfoByID then return end
    local getInspectSpec = ET.API.GetInspectSpecialization
    local specID = getInspectSpec and getInspectSpec(unit)
    if (not specID or specID == 0) and UnitIsUnit(unit, "player") then
        local getSpec, getSpecInfo = ET.API.GetSpecialization, ET.API.GetSpecializationInfo
        local idx = getSpec and getSpec()
        specID = idx and getSpecInfo and getSpecInfo(idx)
    end
    if not specID or specID == 0 then return end
    -- returns: id, name, description, icon, role, classFile, className
    local _, name, _, _, role = GetSpecializationInfoByID(specID)
    return name, role
end

function TooltipUtilsMixin:GetSpec(unit)
    if unit and ET.compat.isForever then return ForeverSpec(unit) end
    local name = SpecInfo(unit)
    return name or ""
end

function TooltipUtilsMixin:GetRole(unit)
    if unit and ET.compat.isForever then return ForeverRole(unit) end
    local _, role = SpecInfo(unit)
    return role and GROUP_ROLES[role] or ""
end

function TooltipUtilsMixin:GetClassIcon(classFileName)
    if not classFileName or classFileName == "" then
        return "|TInterface\\Icons\\INV_Misc_QuestionMark:16:16:0:0:64:64:4:60:4:60|t"
    end

    local getClassIcon = rawget(_G, "GetClassIcon")
    if getClassIcon then
        local icon = getClassIcon(classFileName)
        if icon then
            return string.format("|T%s:16:16:0:0:64:64:4:60:4:60|t", icon)
        end
    end

    if classFileName == "DEATHKNIGHT" then
        return "|TInterface\\Icons\\ClassIcon_DeathKnight:16:16:0:0:64:64:4:60:4:60|t"
    elseif classFileName == "DEMONHUNTER" then
        return "|TInterface\\Icons\\ClassIcon_DemonHunter:16:16:0:0:64:64:4:60:4:60|t"
    end

    local name = classFileName:sub(1,1):upper() .. classFileName:sub(2):lower()
    return string.format("|TInterface\\Icons\\ClassIcon_%s:16:16:0:0:64:64:4:60:4:60|t", name)
end

function TooltipUtilsMixin:GetRoleIcon(role)
    if role == "Tank" then
        return "|TInterface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES:16:16:0:0:64:64:0:19:22:41|t"
    elseif role == "Healer" then
        return "|TInterface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES:16:16:0:0:64:64:20:39:1:20|t"
    elseif role == "DPS" then
        return "|TInterface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES:16:16:0:0:64:64:20:39:22:41|t"
    end
    return ""
end

ET.Utils = Mixin({}, TooltipUtilsMixin)
