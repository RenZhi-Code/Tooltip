local addonName, ET = ...

-- Stat probe: research tool for the planned "why is this an upgrade" feature.
-- `/tooltip probe` collects what the game reports about the player's stats,
-- regen, equipped items and talents, and saves it to the SavedVariables file
-- (TooltipSettings.global.statProbe["Name-Realm"]) so it can be sent for analysis.
--
-- Read-only: every call is pcall-wrapped, secret values are recorded as
-- "<secret>", and it refuses to run in combat.

ET.StatProbe = ET.StatProbe or {}
local Probe = ET.StatProbe

local SECRET = "<secret>"
local SPELL_SCAN_MAX   = 1500000   -- highest spell ID to test with IsPlayerSpell
local SPELL_SCAN_CHUNK = 25000     -- IDs tested per frame

local IsSecret = ET.IsSecret

local function Clean(v, depth)
    depth = depth or 0
    if IsSecret(v) then return SECRET end
    local t = type(v)
    if t == "number" or t == "string" or t == "boolean" or t == "nil" then return v end
    if t == "table" and depth < 4 then
        local out = {}
        for k, val in pairs(v) do
            if not IsSecret(k) and (type(k) == "string" or type(k) == "number") then
                out[k] = Clean(val, depth + 1)
            end
        end
        return out
    end
    return "<" .. t .. ">"
end

-- Call a global or "Namespace.Func" by name. Returns a list of cleaned results,
-- "missing" when it doesn't exist, or "error: ..." when it throws.
local function Resolve(name)
    local ns, member = name:match("^([%w_]+)%.([%w_]+)$")
    if ns then
        local t = rawget(_G, ns)
        return type(t) == "table" and t[member] or nil
    end
    return rawget(_G, name)
end

local function Call(name, ...)
    local fn = Resolve(name)
    if type(fn) ~= "function" then return "missing" end
    local res = { pcall(fn, ...) }
    if not res[1] then return "error: " .. tostring(res[2]) end
    local out = {}
    for i = 2, #res do out[i - 1] = Clean(res[i]) end
    if #out == 0 then return "nil" end
    return out
end

-- Spell text is loaded on demand: ask for it early, read it after the spell scan.
local function RequestSpell(spellID)
    local fn = C_Spell and C_Spell.RequestLoadSpellData
    if fn and spellID then pcall(fn, spellID) end
end

-- Spell tooltip text (racial / talent effects with their numbers)
local function SpellDesc(spellID)
    local fn = (C_Spell and C_Spell.GetSpellDescription) or rawget(_G, "GetSpellDescription")
    if not fn or not spellID then return nil end
    local ok, text = pcall(fn, spellID)
    if ok and type(text) == "string" and text ~= "" and not IsSecret(text) then return text end
    return nil
end

local function TraitDesc(entryID, rank)
    local CT = rawget(_G, "C_Traits")
    if not (CT and CT.GetTraitDescription) then return nil end
    local ok, text = pcall(CT.GetTraitDescription, entryID, rank)
    if ok and type(text) == "string" and text ~= "" and not IsSecret(text) then return text end
    return nil
end

local function ListNamespace(name)
    local t = rawget(_G, name)
    if type(t) ~= "table" then return "missing" end
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    return keys
end

-- Sections

local function CollectMeta()
    local version, build, date, iface = GetBuildInfo()
    local _, classFile, classID = UnitClass("player")
    local _, raceFile = UnitRace("player")
    return {
        name = UnitName("player"), realm = GetRealmName(),
        class = classFile, classID = classID, race = raceFile,
        level = UnitLevel("player"),
        build = version .. "." .. tostring(build), interface = iface, buildDate = date,
        addonVersion = ET.VERSION,
        time = time(),
        inCombat = InCombatLockdown(),
    }
end

local function CollectStats()
    local s = {}
    -- UnitStat: base, effective, posBuff, negBuff
    s.unitStat = {}
    for i = 1, 5 do s.unitStat[i] = Call("UnitStat", "player", i) end

    s.health      = Call("UnitHealthMax", "player")
    s.mana        = Call("UnitPowerMax", "player", 0)
    s.armor       = Call("UnitArmor", "player")
    s.attackPower = Call("UnitAttackPower", "player")       -- base, posBuff, negBuff
    s.rangedAP    = Call("UnitRangedAttackPower", "player")
    s.manaRegen   = Call("GetManaRegen")                    -- per second: not casting, casting
    s.powerRegen  = Call("GetPowerRegen")

    s.meleeCrit   = Call("GetCritChance")
    s.rangedCrit  = Call("GetRangedCritChance")
    s.spellCrit   = {}
    for school = 1, 7 do s.spellCrit[school] = Call("GetSpellCritChance", school) end
    s.dodge       = Call("GetDodgeChance")
    s.parry       = Call("GetParryChance")
    s.block       = Call("GetBlockChance")
    s.hitMelee    = Call("GetHitModifier")
    s.hitSpell    = Call("GetSpellHitModifier")
    s.spellDamage = {}
    for school = 1, 7 do s.spellDamage[school] = Call("GetSpellBonusDamage", school) end
    s.spellHealing = Call("GetSpellBonusHealing")
    s.defense     = Call("UnitDefense", "player")
    s.mp5         = Call("GetManaRegenFromMP5")   -- may not exist

    -- Conversion helpers (the game's own per-stat answers, if they exist here)
    s.conv = {
        critFromAgi       = Call("GetCritChanceFromAgility", "player"),
        spellCritFromInt  = Call("GetSpellCritChanceFromIntellect", "player"),
        manaRegenFromSpi  = Call("GetUnitManaRegenRateFromSpirit", "player"),
        healthRegenFromSpi= Call("GetUnitHealthRegenRateFromSpirit", "player"),
        apForStr100       = Call("GetAttackPowerForStat", 1, 100),
        apForAgi100       = Call("GetAttackPowerForStat", 2, 100),
    }

    -- Buffs skew everything above, so record them (names + spell IDs)
    s.auras = {}
    local getAura = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    if getAura then
        for i = 1, 60 do
            local ok, a = pcall(getAura, "player", i, "HELPFUL")
            if not ok or not a then break end
            s.auras[#s.auras + 1] = { name = Clean(a.name), spellId = Clean(a.spellId) }
        end
    end
    return s
end

local function TooltipLines(data)
    if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    local out = {}
    for _, line in ipairs(data.lines) do
        local l, r = line.leftText, line.rightText
        if IsSecret(l) then l = SECRET end
        if IsSecret(r) then r = SECRET end
        if type(l) == "string" and l ~= "" then
            out[#out + 1] = (type(r) == "string" and r ~= "") and (l .. "  ||  " .. r) or l
        end
    end
    return out
end

local function CollectItems()
    local items = {}
    local getStats = (C_Item and C_Item.GetItemStats) or rawget(_G, "GetItemStats")
    for slot = 1, 19 do
        local link = GetInventoryItemLink("player", slot)
        if link then
            local entry = { link = Clean(link) }
            if getStats then
                local ok, stats = pcall(getStats, link)
                entry.stats = ok and Clean(stats) or ("error: " .. tostring(stats))
            end
            if C_TooltipInfo and C_TooltipInfo.GetInventoryItem then
                local ok, data = pcall(C_TooltipInfo.GetInventoryItem, "player", slot)
                entry.lines = ok and TooltipLines(data) or nil
            end
            items[slot] = entry
        end
    end
    return items
end

local function CollectTalents()
    local t = {}
    t.numTabs = Call("GetNumTalentTabs")
    t.activeGroup = Call("GetActiveTalentGroup")
    t.tabs = {}
    for tab = 1, 3 do
        t.tabs[tab] = { info = Call("GetTalentTabInfo", tab) }
        local talents = {}
        for i = 1, 30 do
            -- Try the plain form, then the (isInspect, isPet, group) form
            local r = Call("GetTalentInfo", tab, i)
            if type(r) ~= "table" then r = Call("GetTalentInfo", tab, i, false, false, 1) end
            if type(r) == "table" then talents[i] = r end
        end
        t.tabs[tab].talents = talents
    end
    -- Modern namespaces: record which functions exist
    t.namespaces = {
        C_SpecializationInfo = ListNamespace("C_SpecializationInfo"),
        C_ClassTalents       = ListNamespace("C_ClassTalents"),
        C_Traits             = ListNamespace("C_Traits"),
        C_SpellBook          = ListNamespace("C_SpellBook"),
    }
    t.activeConfigID = Call("C_ClassTalents.GetActiveConfigID")
    t.selectedTalentIDs = Call("C_SpecializationInfo.GetAllSelectedTalentIDs")
    t.specialization = Call("C_SpecializationInfo.GetSpecialization")
    t.traits = Probe.CollectTraits()
    return t
end

-- Forever's vanilla talent trees run on the Retail trait system:
-- config -> trees -> nodes -> entries -> definitions -> spellID.
-- Records every node (name, spell, rank, max rank) so talent IDs can be mapped.
function Probe.CollectTraits()
    local CT, CC = rawget(_G, "C_Traits"), rawget(_G, "C_ClassTalents")
    if not (CT and CC and CC.GetActiveConfigID) then return "missing" end
    local okC, configID = pcall(CC.GetActiveConfigID)
    if not okC or not configID then return "no active config" end

    local getName = (C_Spell and C_Spell.GetSpellName) or rawget(_G, "GetSpellInfo")
    local out = { configID = configID, trees = {} }
    local okI, config = pcall(CT.GetConfigInfo, configID)
    if not okI or type(config) ~= "table" then return "GetConfigInfo failed" end
    out.configType = Clean(config.type)

    for _, treeID in ipairs(config.treeIDs or {}) do
        local tree = { treeID = treeID, nodes = {} }
        local okN, nodeIDs = pcall(CT.GetTreeNodes, treeID)
        for _, nodeID in ipairs(okN and nodeIDs or {}) do
            local okNode, node = pcall(CT.GetNodeInfo, configID, nodeID)
            if okNode and type(node) == "table" and node.ID and node.ID ~= 0 then
                local rec = {
                    nodeID   = nodeID,
                    rank     = Clean(node.currentRank or node.activeRank),
                    ranksPurchased = Clean(node.ranksPurchased),
                    maxRanks = Clean(node.maxRanks),
                    posX = Clean(node.posX), posY = Clean(node.posY),
                    entries = {},
                }
                for _, entryID in ipairs(node.entryIDs or {}) do
                    local okE, entry = pcall(CT.GetEntryInfo, configID, entryID)
                    local e = { entryID = entryID }
                    if okE and type(entry) == "table" and entry.definitionID then
                        local okD, def = pcall(CT.GetDefinitionInfo, entry.definitionID)
                        if okD and type(def) == "table" then
                            e.spellID = Clean(def.spellID)
                            e.overrideName = Clean(def.overrideName)
                            if def.spellID and getName then
                                local okS, name = pcall(getName, def.spellID)
                                e.name = okS and Clean(name) or nil
                            end
                        end
                        e.maxRanks = Clean(entry.maxRanks)
                        RequestSpell(def and def.spellID)   -- text read in FillDescriptions
                    end
                    rec.entries[#rec.entries + 1] = e
                end
                tree.nodes[#tree.nodes + 1] = rec
            end
        end
        out.trees[#out.trees + 1] = tree
    end
    return out
end

-- Forever's reworked racials sit together in one ID block (seen so far:
-- 1259416 Walk on Air .. 1260270 Rapid Regeneration). Spell names and text can be
-- read for any ID, known or not, so every race's racials come from one character.
local RACIAL_RANGE = { 1259000, 1261000 }
local CLASSIC_RACIALS = {
    20598, 20599, 20864, 20597,          -- Human: The Human Spirit, Diplomacy, Mace/Sword Spec
    20594, 20595, 20596, 20573, 2481,    -- Dwarf: Stoneform, Gun Spec, Frost Res, ...
    20589, 20591, 20592, 20593,          -- Gnome: Escape Artist, Expansive Mind, Arcane Res, Engineering
    20582, 20583, 20585, 21009, 20580,   -- Night Elf: Quickness, Nature Res, Wisp Spirit, Shadowmeld
    20572, 20573, 20574, 20575, 20576,   -- Orc: Blood Fury, Hardiness, Axe Spec, Command
    20549, 20550, 20551, 20552,          -- Tauren: War Stomp, Endurance, Nature Res, Cultivation
    20554, 20555, 20557, 20558, 26290, 26297, -- Troll: Berserking, Regeneration, Beast Slaying, Throwing/Bow Spec
    7744, 20577, 20579, 5227,            -- Undead: Will of the Forsaken, Cannibalize, Shadow Res, Underwater
}

local function CollectRacialBlock()
    local getName = (C_Spell and C_Spell.GetSpellName) or rawget(_G, "GetSpellInfo")
    if not getName then return "missing" end
    local out = {}
    for id = RACIAL_RANGE[1], RACIAL_RANGE[2] do
        local ok, name = pcall(getName, id)
        if ok and type(name) == "string" and name ~= "" and not IsSecret(name) then
            RequestSpell(id)
            out[#out + 1] = { id = id, name = name }
        end
    end
    -- Racials that kept their vanilla IDs (Forever may have changed their values)
    for _, id in ipairs(CLASSIC_RACIALS) do
        local ok, name = pcall(getName, id)
        if ok and type(name) == "string" and name ~= "" and not IsSecret(name) then
            RequestSpell(id)
            out[#out + 1] = { id = id, name = name }
        end
    end
    return out
end

-- Every spell the player knows (talent ranks are hidden passive spells), found by
-- testing IDs with IsPlayerSpell over several frames so the game doesn't stall.
local function ScanKnownSpells(onDone)
    local isPlayerSpell = rawget(_G, "IsPlayerSpell")
    local getName = (C_Spell and C_Spell.GetSpellName) or rawget(_G, "GetSpellInfo")
    local isPassive = (C_Spell and C_Spell.IsSpellPassive) or rawget(_G, "IsPassiveSpell")
    if type(isPlayerSpell) ~= "function" then onDone("missing IsPlayerSpell") return end

    local known, id = {}, 1
    local function step()
        local last = math.min(id + SPELL_SCAN_CHUNK - 1, SPELL_SCAN_MAX)
        for spellID = id, last do
            local ok, has = pcall(isPlayerSpell, spellID)
            if ok and has == true then
                local okN, name = pcall(getName, spellID)
                local okP, passive = false, nil
                if isPassive then okP, passive = pcall(isPassive, spellID) end
                local rec = {
                    id = spellID,
                    name = okN and Clean(name) or nil,
                    passive = okP and Clean(passive) or nil,
                }
                -- Passives (racials, proficiencies, talents) carry the stat effects
                if rec.passive == true then RequestSpell(spellID) end
                known[#known + 1] = rec
            end
        end
        id = last + 1
        if id <= SPELL_SCAN_MAX then
            C_Timer.After(0, step)
        else
            onDone(known)
        end
    end
    step()
end

-- Entry point

local running = false
local DESC_DELAY = 1.5   -- seconds after the scan for requested spell text to arrive

-- Second pass: spell text was requested during collection; read it now.
local function FillDescriptions(report)
    local filled, missing = 0, 0
    local function note(text) if text then filled = filled + 1 else missing = missing + 1 end return text end

    local traits = report.talents and report.talents.traits
    if type(traits) == "table" then
        for _, tree in ipairs(traits.trees or {}) do
            for _, node in ipairs(tree.nodes or {}) do
                for _, e in ipairs(node.entries or {}) do
                    -- Text at rank 1 and at max rank, so per-rank values can be read off
                    e.desc1 = note(TraitDesc(e.entryID, 1) or SpellDesc(e.spellID))
                    if type(e.maxRanks) == "number" and e.maxRanks > 1 then
                        e.descMax = TraitDesc(e.entryID, e.maxRanks)
                    end
                end
            end
        end
    end
    if type(report.racialBlock) == "table" then
        for _, s in ipairs(report.racialBlock) do s.desc = note(SpellDesc(s.id)) end
    end
    if type(report.knownSpells) == "table" then
        for _, s in ipairs(report.knownSpells) do
            if s.passive == true then s.desc = note(SpellDesc(s.id)) end
        end
    end
    return filled, missing
end

function Probe.Run()
    local prefix = ET.CHAT_PREFIX or "Tooltip:"
    if running then print(prefix .. " Probe already running...") return end
    if InCombatLockdown() then print(prefix .. " Leave combat first, then run /tooltip probe again.") return end
    if not (ET.db and ET.db.global) then print(prefix .. " Settings not ready, try /reload.") return end

    running = true
    print(prefix .. " Probing stats, items and talents... scanning known spells (a few seconds).")

    local key = (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
    local report = {
        meta    = CollectMeta(),
        stats   = CollectStats(),
        items   = CollectItems(),
        talents = CollectTalents(),
        racialBlock = CollectRacialBlock(),
    }

    ScanKnownSpells(function(spells)
        report.knownSpells = spells
        C_Timer.After(DESC_DELAY, function() Probe.Finish(key, report, prefix) end)
    end)
end

function Probe.Finish(key, report, prefix)
    do
        local spells = report.knownSpells
        local filled, missing = FillDescriptions(report)
        ET.db.global.statProbe = ET.db.global.statProbe or {}
        ET.db.global.statProbe[key] = report
        running = false

        local s = report.stats
        local regen = type(s.manaRegen) == "table" and s.manaRegen or {}
        print(string.format("%s Probe saved for %s (%s, level %s).", prefix, key,
            tostring(report.meta.class), tostring(report.meta.level)))
        print(string.format("  Mana regen /sec: %s out of casting, %s while casting",
            tostring(regen[1]), tostring(regen[2])))
        print(string.format("  Known spells found: %s", type(spells) == "table" and #spells or tostring(spells)))
        print(string.format("  Racial block: %s spells. Descriptions: %d read, %d still loading%s",
            type(report.racialBlock) == "table" and #report.racialBlock or tostring(report.racialBlock),
            filled, missing, missing > 0 and " (run the probe again to fill them)" or ""))
        print("  Log out (or /reload), then send: WTF\\Account\\<account>\\SavedVariables\\Tooltip.lua")
    end
end
