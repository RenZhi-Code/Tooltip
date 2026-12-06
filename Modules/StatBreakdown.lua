local addonName, ET = ...

-- Stat Breakdown (WoW Forever): instead of one Pawn-style percentage, item
-- tooltips explain what the swap actually does for THIS character - mana regen
-- (and whether it survives casting), attack power, spell power, health, armour,
-- hit vs cap - using the character's real talents and racials.
--
-- Rules measured in game with /tooltip probe (build 1.60.1, Nov 2026):
--   * Mana regen per second (not casting) = Spirit / 4, every mana class.
--   * While casting it is 0 unless a talent keeps a share (Meditation etc.).
--   * AP / RAP per Str / Agi per class as below (vanilla, except Warrior/Rogue RAP = 2 per Agi).
-- Talent values come from the talents' own tooltips (rank 1 -> max rank).

if not (ET.compat and ET.compat.isForever) then return end

ET.StatBreakdown = ET.StatBreakdown or {}
local SB = ET.StatBreakdown
local L = ET.L or {}

local function T(s) return L[s] or s end

local IsSecret = ET.IsSecret

local GetItemStats = (C_Item and C_Item.GetItemStats) or rawget(_G, "GetItemStats")

-- Game rules

-- Mana per second per Spirit while not casting. Spirit/4 was measured on every
-- mana class at levels 1-12; wowsims/forever models 6.25 + Spirit/8 instead.
-- BuildModel checks the character's own regen and falls back to 1/8 if Spirit/4
-- doesn't hold at their level.
local MANA_PER_SPIRIT_MEASURED, MANA_PER_SPIRIT_SIM = 0.25, 0.125
local HEALTH_PER_STA      = 10
local MANA_PER_INT        = 15
local ARMOR_PER_AGI       = 2
local AP_PER_DPS          = 14
-- Raid-boss (level 63) hit caps. Spells miss 17%; whether a permanent 1% miss
-- remains is disputed (wowsims/gunba: no floor -> cap 17; MythicSim: "never less
-- than 1%" -> cap 16), so spells show the range and only count hit as wasted past 17.
local HIT_CAP_PHYS, HIT_CAP_SPELL_LOW, HIT_CAP_SPELL = 8, 16, 17
-- Gear stores hit/crit/expertise as ratings (10 / 14 / 10 per 1% at 60, wowsims); tooltips show %
local HIT_RATING_PER_PCT, CRIT_RATING_PER_PCT = 10, 14

-- Level 60 conversions (wowsims/forever base_stats_auto_gen.go). They change
-- with level and the lower-level rates aren't known, so they are only used at 60.
local CRIT_PER_AGI = { WARRIOR = 0.05, PALADIN = 0.0506, HUNTER = 0.0189, ROGUE = 0.0345, PRIEST = 0.05,
                       SHAMAN = 0.0508, MAGE = 0.0514, WARLOCK = 0.05, DRUID = 0.05 }
local SPELLCRIT_PER_INT = { PALADIN = 0.0167, HUNTER = 0.0165, PRIEST = 0.0168, SHAMAN = 0.0169,
                            MAGE = 0.0168, WARLOCK = 0.0165, DRUID = 0.0167 }
local DODGE_AGI_FACTOR = { ROGUE = 2, HUNTER = 2 }   -- dodge per Agi = crit per Agi x this

-- Per class: melee AP per Str/Agi, ranged AP per Agi, and which numbers matter
local CLASS = {
    WARRIOR = { str = 2, agi = 0, rap = 2, melee = true },
    PALADIN = { str = 2, agi = 0, rap = 0, melee = true, spell = true, heal = true, mana = true },
    HUNTER  = { str = 1, agi = 1, rap = 2, ranged = true, mana = true },
    ROGUE   = { str = 1, agi = 1, rap = 2, melee = true },
    PRIEST  = { str = 1, agi = 0, rap = 0, spell = true, heal = true, mana = true },
    SHAMAN  = { str = 2, agi = 0, rap = 0, melee = true, spell = true, heal = true, mana = true },
    MAGE    = { str = 1, agi = 0, rap = 0, spell = true, mana = true },
    WARLOCK = { str = 1, agi = 0, rap = 0, spell = true, mana = true },
    DRUID   = { str = 2, agi = 0, rap = 0, melee = true, spell = true, heal = true, mana = true },
}

-- Talents that let mana regen continue while casting: spellID -> % at max rank
local CASTING_REGEN = {
    [14521]   = { pct = 50, name = "Meditation" },
    [17106]   = { pct = 50, name = "Reflection" },
    [1223033] = { pct = 50, name = "Mindfulness" },
    [18462]   = { pct = 50, name = "Arcane Meditation" },
    [19590]   = { pct = 50, name = "Bestial Discipline" },
    [1310899] = { pct = 30, name = "Reverence" },
}
-- Suggested talent per class when Spirit does nothing in combat
local REGEN_TALENT_FOR = {
    PRIEST = 14521, DRUID = 17106, SHAMAN = 1223033, MAGE = 18462, HUNTER = 19590, PALADIN = 1310899,
}
-- Temporary in-combat regen (mentioned, not counted)
local PROC_REGEN = {
    [1223987] = "Rapid Recuperation: 50-100% after Serpent Sting",
    [440529]  = "Resourcefulness: 50% after crits",
    [15270]   = "Spirit Tap: 50% after kills",
    [1223031] = "Improved Stormstrike: 50% after Stormstrike",
}

-- Talents that raise a whole stat by %: spellID -> stat, % at max rank
local STAT_PCT = {
    [1309631] = { stat = "spi", pct = 15 },   -- Living Spirit
    [18551]   = { stat = "int", pct = 10 },   -- Mental Strength
    [11232]   = { stat = "int", pct = 10 },   -- Arcane Mind
    [20257]   = { stat = "int", pct = 10 },   -- Divine Intellect
    [17485]   = { stat = "int", pct = 10 },   -- Ancestral Knowledge
    [17003]   = { stat = "int", pct = 10 },   -- Heart of the Wild
    [20262]   = { stat = "str", pct = 10 },   -- Divine Strength
    [19168]   = { stat = "agi", pct = 15 },   -- Lightning Reflexes (Hunter)
    [16252]   = { stat = "sta", pct = 10 },   -- Toughness (Shaman)
}
-- Racials (checked with IsPlayerSpell): spellID -> effect
local RACIAL_PCT = {
    [20598] = { stat = "spi", pct = 10 },     -- The Human Spirit
    [20550] = { stat = "hp",  pct = 5 },      -- Tauren Endurance
    [20591] = { stat = "mana", pct = 5 },     -- Gnome Expansive Mind
}

-- Talents that turn one stat into another: spellID -> from, to, % at max rank
local CONVERT = {
    [1223984] = { from = "int", to = "ap",    pct = 100, name = "Careful Aim" },
    [415140]  = { from = "int", to = "ap",    pct = 100, name = "Mental Dexterity" },
    [30812]   = { from = "int", to = "sp",    pct = 30,  name = "Mental Quickness", heal = true },
    [1311084] = { from = "int", to = "sp",    pct = 60,  name = "Champion of the Light" },
    [1223242] = { from = "int", to = "heal",  pct = 25,  name = "Natural Instinct" },
    [28574]   = { from = "int", to = "armor", pct = 75,  name = "Arcane Resilience" },
    [14901]   = { from = "spi", to = "heal",  pct = 25,  name = "Spiritual Guidance", alsoSp = 8 },
}
local BLOOM = 1328621   -- heals for 100% of Spirit when Rejuvenation/Regrowth expire

-- GetItemStats key -> our stat
local ITEM_KEYS = {
    ITEM_MOD_STRENGTH_SHORT  = "str", ITEM_MOD_AGILITY_SHORT = "agi",
    ITEM_MOD_STAMINA_SHORT   = "sta", ITEM_MOD_INTELLECT_SHORT = "int",
    ITEM_MOD_SPIRIT_SHORT    = "spi",
    RESISTANCE0_NAME         = "armor",
    ITEM_MOD_ATTACK_POWER_SHORT        = "ap",
    ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "rap",
    ITEM_MOD_SPELL_POWER_SHORT         = "spBoth",
    ITEM_MOD_SPELL_DAMAGE_DONE_SHORT   = "sp",
    ITEM_MOD_SPELL_HEALING_DONE_SHORT  = "heal",
    ITEM_MOD_MANA_REGENERATION_SHORT   = "mp5",
    ITEM_MOD_DAMAGE_PER_SECOND_SHORT   = "dps",
    ITEM_MOD_HIT_RATING_SHORT          = "hitRating",
    ITEM_MOD_HIT_SPELL_RATING_SHORT    = "hitRating",
    ITEM_MOD_CRIT_RATING_SHORT         = "critRating",
    ITEM_MOD_CRIT_SPELL_RATING_SHORT   = "critRating",
    ITEM_MOD_EXPERTISE_RATING_SHORT    = "expRating",
}

-- Character model (talents, racials) - rebuilt when talents/level/spells change

local model

local function TalentRanks()
    local ranks = {}
    local CT, CC = rawget(_G, "C_Traits"), rawget(_G, "C_ClassTalents")
    if not (CT and CC and CC.GetActiveConfigID) then return ranks end
    local ok, configID = pcall(CC.GetActiveConfigID)
    if not ok or not configID then return ranks end
    local okI, config = pcall(CT.GetConfigInfo, configID)
    if not okI or type(config) ~= "table" then return ranks end
    for _, treeID in ipairs(config.treeIDs or {}) do
        local okN, nodeIDs = pcall(CT.GetTreeNodes, treeID)
        for _, nodeID in ipairs(okN and nodeIDs or {}) do
            local okNode, node = pcall(CT.GetNodeInfo, configID, nodeID)
            local rank = okNode and type(node) == "table" and (node.currentRank or node.ranksPurchased) or 0
            if type(rank) == "number" and rank > 0 and not IsSecret(rank) then
                for _, entryID in ipairs(node.entryIDs or {}) do
                    local okE, entry = pcall(CT.GetEntryInfo, configID, entryID)
                    local def = okE and entry and entry.definitionID and select(2, pcall(CT.GetDefinitionInfo, entry.definitionID))
                    if type(def) == "table" and def.spellID then
                        ranks[def.spellID] = { rank = rank, max = node.maxRanks or rank }
                    end
                end
            end
        end
    end
    return ranks
end

local function Known(spellID)
    local fn = rawget(_G, "IsPlayerSpell")
    if not fn then return false end
    local ok, v = pcall(fn, spellID)
    return ok and v == true
end

-- Value of a talent at the player's rank (linear from max-rank value)
local function AtRank(ranks, spellID, maxPct)
    local r = ranks[spellID]
    if not r or r.rank <= 0 then return 0, nil end
    return maxPct * r.rank / math.max(r.max, 1), r
end

local function BuildModel()
    local _, classFile = UnitClass("player")
    local m = {
        class = classFile, rules = CLASS[classFile] or CLASS.WARRIOR,
        level = UnitLevel("player") or 1,
        mult = { str = 1, agi = 1, sta = 1, int = 1, spi = 1, hp = 1, mana = 1 },
        convert = {}, castingPct = 0, notes = {},
    }
    local ranks = TalentRanks()

    for id, def in pairs(STAT_PCT) do
        local v = AtRank(ranks, id, def.pct)
        if v > 0 then m.mult[def.stat] = m.mult[def.stat] * (1 + v / 100) end
    end
    for id, def in pairs(RACIAL_PCT) do
        if Known(id) then m.mult[def.stat] = m.mult[def.stat] * (1 + def.pct / 100) end
    end
    for id, def in pairs(CASTING_REGEN) do
        local v, r = AtRank(ranks, id, def.pct)
        if v > m.castingPct then
            m.castingPct = v
            m.castingSource = string.format("%s %d/%d", T(def.name), r.rank, r.max)
        end
    end
    for id, text in pairs(PROC_REGEN) do
        if ranks[id] then m.notes[#m.notes + 1] = T(text) end
    end
    for id, def in pairs(CONVERT) do
        local v, r = AtRank(ranks, id, def.pct)
        if v > 0 then
            m.convert[#m.convert + 1] = { from = def.from, to = def.to, pct = v, heal = def.heal,
                alsoSp = def.alsoSp and def.alsoSp * r.rank / math.max(r.max, 1),
                label = string.format("%s %d/%d", T(def.name), r.rank, r.max) }
        end
    end
    m.bloom = ranks[BLOOM] ~= nil

    -- Which Spirit rate applies at this level: check the live regen against Spirit/4
    m.perSpirit, m.regenVerified = MANA_PER_SPIRIT_SIM, false
    if m.rules.mana and SB.ItemStatsFor then
        local _, spirit = UnitStat("player", 5)
        local okR, base = pcall(rawget(_G, "GetManaRegen") or error)
        if okR and type(base) == "number" and type(spirit) == "number" and spirit > 0
            and not IsSecret(base) and not IsSecret(spirit) then
            local mp5 = 0
            for slot = 1, 19 do
                local link = GetInventoryItemLink("player", slot)
                if link then mp5 = mp5 + (SB.ItemStatsFor(link).mp5 or 0) end
            end
            if math.abs(base - mp5 / 5 - spirit * MANA_PER_SPIRIT_MEASURED) < 0.05 then
                m.perSpirit, m.regenVerified = MANA_PER_SPIRIT_MEASURED, true
            end
        end
    end
    m.atCap = m.level >= 60
    model = m
    return m
end

local function GetModel() return model or BuildModel() end

do
    local f = CreateFrame("Frame")
    for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "SPELLS_CHANGED",
                          "TRAIT_CONFIG_UPDATED", "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED",
                          "PLAYER_EQUIPMENT_CHANGED" }) do
        pcall(f.RegisterEvent, f, ev)
    end
    f:SetScript("OnEvent", function() model = nil end)
end

-- Item maths

-- Reading item text
-- Forever writes most secondary stats as sentences ("Equip: Improves your chance
-- to hit by 1%.") and a few as "+20 Hit" lines (ratings), none of which
-- GetItemStats reports. They are read from the item's tooltip DATA (never from
-- live tooltip font strings). English wording only; other locales still get the
-- API stats. Written for this addon from the game's own wording.

local PARSE_EQUIP = (GetLocale and (GetLocale() == "enUS" or GetLocale() == "enGB")) or false
local N = "(%d+%.?%d*)"
local SCHOOLS = { arcane = true, fire = true, frost = true, nature = true, shadow = true, holy = true }

local function add(d, key, v) d[key] = (d[key] or 0) + v end
local function stat(key) return function(d, s, a) add(d, key, s * tonumber(a)) end end
local function both(k1, k2) return function(d, s, a, b) add(d, k1, s * tonumber(a)); add(d, k2, s * tonumber(b or a)) end end
-- Healing-only gear also gives a third as much spell damage, but only when the
-- item has no spell damage of its own (resolved per item in ItemStatsFor)
local function healing(d, s, a) local v = s * tonumber(a); add(d, "heal", v); add(d, "implied", v / 3) end
local function schoolDamage(d, s, name, a)
    local v = s * tonumber(a)
    if name == "magical" then add(d, "sp", v)
    elseif SCHOOLS[name] then add(d, "sp_" .. name, v)
    else return false end
end

local IGNORE = false   -- understood, but not a plain stat (procs, conditions, one ability)
-- First match wins, so specific wordings come before general ones. `pos` marks
-- sentences that start with "Reduces" but are good things.
local RULES = {
    { "when fighting", IGNORE }, { " against ", IGNORE }, { " for %d+ sec", IGNORE },
    { "has a chance", IGNORE }, { "a chance to ", IGNORE }, { "chance on ", IGNORE },
    { "movement speed", IGNORE }, { "run speed", IGNORE }, { "speed of your mount", IGNORE },
    { " in cat", IGNORE }, { " in bear", IGNORE },
    { "increased defense %+" .. N, stat("defense") },
    { "defense.-by " .. N, stat("defense") },
    { "^increased [%a%- ]+ %+%d+", IGNORE },                      -- weapon skills (Swords +3)
    { "block value.-by " .. N, stat("blockValue") },
    { "resistances of your spell targets by " .. N, stat("spellPen"), pos = true },
    { "spell penetration.-by " .. N, stat("spellPen") },
    { " of your ", IGNORE },                                      -- one named ability or school
    { "critical strike.-" .. N .. "%%", stat("critPct") },
    { "critical hit.-" .. N .. "%%", stat("critPct") },
    { "chance to hit.-" .. N .. "%%", stat("hitPct") },
    { "hit chance.-" .. N .. "%%", stat("hitPct") },
    { "dodged or parried.-" .. N .. "%%", stat("expPct"), pos = true },
    { "parried or dodged.-" .. N .. "%%", stat("expPct"), pos = true },
    { "chance to dodge.-" .. N .. "%%", stat("dodgePct") },
    { "chance to parry.-" .. N .. "%%", stat("parryPct") },
    { "chance to block.-" .. N .. "%%", stat("blockPct") },
    { "healing done by up to " .. N .. " and damage done by up to " .. N,
        function(d, s, h, dm) healing(d, s, h); add(d, "sp", s * tonumber(dm)) end },
    { "damage and healing done by magical spells and effects by up to " .. N, both("sp", "heal") },
    { "spell damage and healing by up to " .. N, both("sp", "heal") },
    { "damage done by (%a+) spells and effects by up to " .. N, schoolDamage },
    { "healing done by .-up to " .. N, healing },
    { "healing power by " .. N, healing },
    { "bonus healing by " .. N, healing },
    { "spell power by " .. N, both("sp", "heal") },
    { "spell damage by up to " .. N, stat("sp") },
    { "(%a+) spell damage by " .. N, schoolDamage },
    { "(%a+) spell power by " .. N, schoolDamage },
    { N .. " mana per 5 sec", stat("mp5") },
    { N .. " mana every 5 sec", stat("mp5") },
    { N .. " health per 5 sec", stat("hp5") },
    { N .. " health every 5 sec", stat("hp5") },
    { "ranged attack power by " .. N, stat("rap") },
    { N .. " ranged attack power", stat("rap") },
    { "attack power by " .. N, stat("ap") },
    { "attack and casting speed by " .. N .. "%%", stat("hastePct") },
    { "casting speed by " .. N .. "%%", stat("hastePct") },
    { "attack speed by " .. N .. "%%", stat("hastePct") },
    { "haste.-by " .. N .. "%%", stat("hastePct") },
}

-- One sentence, possibly with two bonuses joined by "and your". Returns true
-- only if every part was understood (or deliberately ignored).
local function ParseBody(body, into)
    local negative = body:find("^reduces") or body:find("^decreases") or body:find("^lowers")
    local allOk = true
    for clause in (body .. " and your "):gmatch("(.-) and your ") do
        local understood = false
        for _, rule in ipairs(RULES) do
            local a, b = clause:match(rule[1])
            if a then
                if rule[2] == IGNORE then
                    understood = true
                else
                    local sign = (negative and not rule.pos) and -1 or 1
                    understood = rule[2](into, sign, a, b) ~= false
                end
                break
            end
        end
        allOk = allOk and understood
    end
    return allOk
end

-- "+5 Spell Power", "+20 Hit" (a rating), "+1% Crit": stats the API does not list.
-- Primaries, armour and resistances come from GetItemStats, so they're skipped.
local API_PIECES = { strength = true, agility = true, stamina = true, intellect = true, spirit = true,
                     armor = true, ["all resistances"] = true }
local function rated(key, per) return function(d, s, a, isPct) add(d, key, s * tonumber(a) / (isPct and 1 or per)) end end
local PIECES = {
    ["spell power"] = both("sp", "heal"), ["spell damage"] = stat("sp"),
    ["damage and healing spells"] = both("sp", "heal"), ["spell damage and healing"] = both("sp", "heal"),
    ["healing"] = healing, ["healing power"] = healing, ["bonus healing"] = healing, ["healing spells"] = healing,
    ["mana per 5 sec"] = stat("mp5"), ["mana per 5 seconds"] = stat("mp5"), ["mp5"] = stat("mp5"),
    ["health per 5 sec"] = stat("hp5"), ["attack power"] = stat("ap"), ["ranged attack power"] = stat("rap"),
    ["hit"] = rated("hitPct", HIT_RATING_PER_PCT), ["critical strike"] = rated("critPct", CRIT_RATING_PER_PCT),
    ["crit"] = rated("critPct", CRIT_RATING_PER_PCT), ["expertise"] = rated("expPct", HIT_RATING_PER_PCT),
    ["haste"] = rated("hastePct", HIT_RATING_PER_PCT),
    ["defense"] = stat("defense"), ["dodge"] = stat("dodgePct"), ["parry"] = stat("parryPct"),
    ["block"] = stat("blockPct"), ["block value"] = stat("blockValue"), ["spell penetration"] = stat("spellPen"),
}
for school in pairs(SCHOOLS) do
    local fn = function(d, s, a) return schoolDamage(d, s, school, a) end
    PIECES[school .. " damage"], PIECES[school .. " spell damage"], PIECES[school .. " spell power"] = fn, fn, fn
end

local function ParsePiece(piece, into)
    local sign, v, pct, name = piece:match("^%s*([+-]?)" .. N .. "(%%?) (.-)%s*$")
    if not v then return false end
    if API_PIECES[name] or name:find(" resistance$") then return true end
    local fn = PIECES[name]
    if not fn then return false end
    return fn(into, sign == "-" and -1 or 1, v, pct == "%") ~= false
end

local function ParsePieces(text, into)
    text = text:gsub("%.$", "")
    if ParsePiece(text, into) then return true end
    local allOk, any = true, false
    for piece in (text:gsub(" and ", ",")):gmatch("[^,]+") do
        any = true
        allOk = ParsePiece(piece, into) and allOk
    end
    return any and allOk
end

local function CleanLine(text)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
    text = text:gsub("(%d),(%d%d%d)", "%1%2"):lower()
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- true = understood, false = looks like a stat but wasn't understood, nil = not a stat line
local function ReadLine(text, into)
    text = CleanLine(text)
    local body = text:match("^equip: (.+)$")
    if body then return ParseBody(body, into) end
    if text:find("^increased ") then return ParseBody(text, into) end
    if text:find("^[+-]%d") then return ParsePieces(text, into) end
    return nil
end

-- Reads every stat line of an item into `into`. `report(text, status)` is optional
-- (used by the debug command). Returns false when the item data isn't loaded yet.
local function ParseEquipLines(link, into, report)
    if not PARSE_EQUIP or not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then return true end
    local ok, data = pcall(C_TooltipInfo.GetHyperlink, link)
    if not ok or type(data) ~= "table" or type(data.lines) ~= "table" or #data.lines == 0 then return false end
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        if type(text) == "string" and not IsSecret(text) then
            local status = ReadLine(text, into)
            if report and status ~= nil then report(text, status) end
        end
    end
    return true
end

local itemCache = {}
local cacheCount = 0

-- All stats on one item: API stats, plus the sentences the API missed
local function ItemStatsFor(link)
    local cached = itemCache[link]
    if cached then return cached end
    local api, parsed = {}, {}
    if GetItemStats then
        local ok, stats = pcall(GetItemStats, link)
        if ok and type(stats) == "table" then
            for key, value in pairs(stats) do
                local stat = ITEM_KEYS[key]
                if stat and type(value) == "number" and not IsSecret(value) then
                    api[stat] = (api[stat] or 0) + value
                end
            end
        end
    end
    local complete = ParseEquipLines(link, parsed) or not PARSE_EQUIP
    -- Ratings from the API become %, unless a sentence already gave the %
    if api.hitRating  and not parsed.hitPct  then parsed.hitPct  = api.hitRating / HIT_RATING_PER_PCT end
    if api.critRating and not parsed.critPct then parsed.critPct = api.critRating / CRIT_RATING_PER_PCT end
    if api.expRating  and not parsed.expPct  then parsed.expPct  = api.expRating / HIT_RATING_PER_PCT end
    api.hitRating, api.critRating, api.expRating = nil, nil, nil
    -- "Spell power" from the API counts as damage and healing
    if api.spBoth then api.sp = (api.sp or 0) + api.spBoth; api.heal = (api.heal or 0) + api.spBoth; api.spBoth = nil end
    for key, v in pairs(parsed) do
        if api[key] == nil then api[key] = v end
    end
    if api.implied then
        if (api.sp or 0) == 0 then api.sp = api.implied end
        api.implied = nil
    end
    -- Item data can arrive late; only cache once the tooltip data had lines
    if complete then
        cacheCount = cacheCount + 1
        if cacheCount > 500 then wipe(itemCache); cacheCount = 0 end
        itemCache[link] = api
    end
    return api
end

-- Stat change from swapping `oldLinks` for `newLink`
local function Delta(newLink, oldLinks)
    local d = {}
    for stat, v in pairs(ItemStatsFor(newLink)) do d[stat] = (d[stat] or 0) + v end
    for _, l in ipairs(oldLinks) do
        for stat, v in pairs(ItemStatsFor(l)) do d[stat] = (d[stat] or 0) - v end
    end
    return d
end
SB.ItemStatsFor = ItemStatsFor

-- /tooltip itemdebug [item link]: shows what was and wasn't understood on an item
-- (no link = every equipped item), so unfamiliar wording can be reported and added.
function SB.DebugItem(link)
    local prefix = ET.CHAT_PREFIX or "Tooltip:"
    local links = {}
    if link and link ~= "" then
        links[1] = link
    else
        for slot = 1, 19 do
            local l = GetInventoryItemLink("player", slot)
            if l then links[#links + 1] = l end
        end
    end
    local unread = 0
    for _, l in ipairs(links) do
        local into = {}
        local lines = {}
        local ok = ParseEquipLines(l, into, function(text, status)
            if status == false then lines[#lines + 1] = "   |cffff6060NOT READ:|r " .. CleanLine(text) end
        end)
        itemCache[l] = nil
        local stats = ItemStatsFor(l)
        -- Raw API keys too: shows whether the API lists spell power AND healing
        -- separately (which could double-count) and which hit/crit keys exist
        local rawParts = {}
        if GetItemStats then
            local okA, rawApi = pcall(GetItemStats, l)
            if okA and type(rawApi) == "table" then
                for k, v in pairs(rawApi) do
                    if not IsSecret(v) then rawParts[#rawParts + 1] = tostring(k):gsub("^ITEM_MOD_", ""):gsub("_SHORT$", "") .. "=" .. tostring(v) end
                end
                table.sort(rawParts)
            end
        end
        print("   API: " .. (#rawParts > 0 and table.concat(rawParts, "  ") or "(none)"))
        local parts = {}
        for k, v in pairs(stats) do
            local num = string.format("%.2f", v):gsub("%.?0+$", "")
            parts[#parts + 1] = k .. "=" .. num
        end
        table.sort(parts)
        print(string.format("%s %s%s", prefix, l, ok and "" or " (item data not loaded yet, try again)"))
        print("   " .. (#parts > 0 and table.concat(parts, "  ") or "no stats found"))
        for _, text in ipairs(lines) do print(text); unread = unread + 1 end
    end
    print(string.format("%s %d item(s) checked, %d line(s) not read.", prefix, #links, unread))
end

-- Turn raw item stats into what they do for this character
local function Effects(d, m)
    local r = m.rules
    local e = {}
    local str = (d.str or 0) * m.mult.str
    local agi = (d.agi or 0) * m.mult.agi
    local sta = (d.sta or 0) * m.mult.sta
    local int = (d.int or 0) * m.mult.int
    local spi = (d.spi or 0) * m.mult.spi
    e.spi, e.int = spi, int

    e.regenRest = spi * m.perSpirit + (d.mp5 or 0) / 5
    e.regenCast = spi * m.perSpirit * m.castingPct / 100 + (d.mp5 or 0) / 5
    e.mana      = int * MANA_PER_INT * m.mult.mana
    e.health    = sta * HEALTH_PER_STA * m.mult.hp
    e.armor     = (d.armor or 0) + agi * ARMOR_PER_AGI
    e.ap        = str * r.str + agi * r.agi + (d.ap or 0)
    e.rap       = agi * r.rap + (d.ap or 0) + (d.rap or 0)
    e.sp        = d.sp or 0      -- healing-only gear's implied spell damage is resolved per item
    e.heal      = d.heal or 0
    e.school    = {}
    for key, v in pairs(d) do
        local school = key:match("^sp_(%a+)$")
        if school then e.school[school] = v end
    end
    e.blockValue, e.hp5, e.spellPen = d.blockValue or 0, d.hp5 or 0, d.spellPen or 0
    e.dps       = d.dps or 0
    e.why       = {}

    for _, c in ipairs(m.convert) do
        local base = (c.from == "int") and int or spi
        local v = base * c.pct / 100
        if v ~= 0 then
            if c.to == "ap" then e.ap = e.ap + v; e.rap = e.rap + v
            elseif c.to == "sp" then e.sp = e.sp + v; if c.heal then e.heal = e.heal + v end
            elseif c.to == "heal" then e.heal = e.heal + v
            elseif c.to == "armor" then e.armor = e.armor + v end
            if c.alsoSp then e.sp = e.sp + base * c.alsoSp / 100 end
            e.why[#e.why + 1] = c.label
        end
    end
    if m.bloom and spi ~= 0 then e.bloom = spi end

    e.hitPct   = d.hitPct or 0
    e.expPct   = d.expPct or 0
    e.hastePct = d.hastePct or 0
    e.physCrit  = d.critPct or 0
    e.spellCrit = d.critPct or 0
    e.dodge, e.parry, e.block, e.defense = d.dodgePct or 0, d.parryPct or 0, d.blockPct or 0, d.defense or 0
    if m.atCap then
        local c = CRIT_PER_AGI[m.class] or 0
        e.physCrit  = e.physCrit + agi * c
        e.dodge     = e.dodge + agi * c * (DODGE_AGI_FACTOR[m.class] or 1)
        e.spellCrit = e.spellCrit + int * (SPELLCRIT_PER_INT[m.class] or 0)
    end
    return e
end

-- Tooltip lines

local GREY = "|cff999999"
local function Signed(n, fmt)
    if math.abs(n) < 0.05 then return nil end
    local a = math.abs(n)
    local s = fmt and string.format(fmt, a) or tostring(math.floor(a + 0.5))
    return (n > 0 and "+" or "-") .. s
end
local function Color(n) if n > 0 then return 0.1, 1, 0.25 end return 1, 0.25, 0.25 end

local function Line(tooltip, label, n, text)
    if not text then return false end
    local r, g, b = Color(n)
    tooltip:AddDoubleLine("  " .. label, text, 0.8, 0.8, 0.8, r, g, b)
    return true
end

local function Num(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if ok and type(v) == "number" and not IsSecret(v) then return v end
    return nil
end

function SB.AddLines(tooltip, newLink, oldLinks)
    local m = GetModel()
    local r = m.rules
    local e = Effects(Delta(newLink, oldLinks), m)
    local any = false
    local function header()
        if any then return end
        any = true
        tooltip:AddLine(" ")
        tooltip:AddLine(T("What this swap does for you:"), 1, 0.82, 0)
    end

    -- Mana
    if r.mana and (math.abs(e.regenRest) >= 0.05 or math.abs(e.mana) >= 1) then
        header()
        if math.abs(e.regenRest) >= 0.05 then
            local rest = Signed(e.regenRest, "%.1f")
            local cast = Signed(e.regenCast, "%.1f") or "0"
            Line(tooltip, T("Mana regen"),
                e.regenRest, string.format(T("%s/s resting, %s/s casting"), rest, cast))
            if e.spi ~= 0 then
                if m.castingPct > 0 then
                    tooltip:AddLine(GREY .. "    " .. string.format(T("%d%% of Spirit regen kept while casting (%s)"),
                        math.floor(m.castingPct + 0.5), m.castingSource) .. "|r")
                elseif REGEN_TALENT_FOR[m.class] then
                    local talent = CASTING_REGEN[REGEN_TALENT_FOR[m.class]]
                    tooltip:AddLine(GREY .. "    " .. string.format(T("Spirit stops while casting; %s keeps %d%%"),
                        T(talent.name), talent.pct) .. "|r")
                end
                for _, note in ipairs(m.notes) do
                    tooltip:AddLine(GREY .. "    + " .. note .. "|r")
                end
                if not m.regenVerified then
                    tooltip:AddLine(GREY .. "    " .. T("Spirit rate unconfirmed at your level (using Spirit/8)") .. "|r")
                end
            end
        end
        Line(tooltip, T("Max mana"), e.mana, Signed(e.mana))
    end

    -- Damage / healing
    local function dpsText(ap) return string.format(" " .. GREY .. "(%s DPS)|r", Signed(ap / AP_PER_DPS, "%.1f") or "0") end
    if r.ranged and math.abs(e.rap) >= 0.5 then
        header(); Line(tooltip, T("Ranged attack power"), e.rap, Signed(e.rap) .. dpsText(e.rap))
    end
    if r.melee and math.abs(e.ap) >= 0.5 then
        header(); Line(tooltip, T("Attack power"), e.ap, Signed(e.ap) .. dpsText(e.ap))
    end
    if math.abs(e.dps) >= 0.05 then
        header(); Line(tooltip, T("Weapon DPS"), e.dps, Signed(e.dps, "%.1f"))
    end
    if r.spell and math.abs(e.sp) >= 0.5 then
        header(); Line(tooltip, T("Spell damage"), e.sp, Signed(e.sp))
    end
    if r.heal and math.abs(e.heal) >= 0.5 then
        header(); Line(tooltip, T("Healing"), e.heal, Signed(e.heal))
    end
    for _, school in ipairs({ "arcane", "fire", "frost", "nature", "shadow", "holy" }) do
        local v = e.school[school]
        if r.spell and v and math.abs(v) >= 0.5 then
            header(); Line(tooltip, T((school:gsub("^%l", string.upper))) .. " " .. T("spell damage"), v, Signed(v))
        end
    end
    if r.spell and math.abs(e.spellPen) >= 0.5 then
        header(); Line(tooltip, T("Spell penetration"), e.spellPen, Signed(e.spellPen))
    end
    if e.bloom then
        header(); Line(tooltip, T("Bloom heal"), e.bloom, Signed(e.bloom))
    end
    if #e.why > 0 then
        tooltip:AddLine(GREY .. "    " .. T("Includes: ") .. table.concat(e.why, ", ") .. "|r")
    end

    -- Hit vs cap
    if math.abs(e.hitPct) >= 0.05 then
        header()
        local casterOnly = r.spell and not r.melee and not r.ranged
        local now = casterOnly and Num(rawget(_G, "GetSpellHitModifier")) or Num(rawget(_G, "GetHitModifier")) or 0
        local cap = casterOnly and HIT_CAP_SPELL or HIT_CAP_PHYS
        local after = now + e.hitPct
        local capText = casterOnly and string.format("%d-%d", HIT_CAP_SPELL_LOW, HIT_CAP_SPELL) or tostring(cap)
        local text = string.format("%s%% " .. GREY .. "(%.1f%% -> %.1f%%, raid cap %s%%)|r",
            Signed(e.hitPct, "%.1f"), now, after, capText)
        if e.hitPct > 0 and now >= cap then
            text = Signed(e.hitPct, "%.1f") .. "% " .. GREY .. "(already capped, wasted)|r"
        end
        Line(tooltip, T("Hit"), e.hitPct, text)
    end
    local physical = r.melee or r.ranged
    if physical and math.abs(e.physCrit) >= 0.05 then
        header(); Line(tooltip, T("Crit"), e.physCrit, Signed(e.physCrit, "%.2f") .. "%")
    end
    if r.spell and math.abs(e.spellCrit) >= 0.05 and (not physical or math.abs(e.spellCrit - e.physCrit) >= 0.05) then
        header(); Line(tooltip, T("Spell crit"), e.spellCrit, Signed(e.spellCrit, "%.2f") .. "%")
    end
    if math.abs(e.hastePct) >= 0.05 then
        header(); Line(tooltip, T("Haste"), e.hastePct, Signed(e.hastePct, "%.1f") .. "%")
    end
    if r.melee and math.abs(e.expPct) >= 0.05 then
        header(); Line(tooltip, T("Expertise"), e.expPct, Signed(e.expPct, "%.1f") .. "%")
    end

    -- Survival
    if math.abs(e.health) >= 1 then header(); Line(tooltip, T("Health"), e.health, Signed(e.health)) end
    if math.abs(e.armor) >= 1 then header(); Line(tooltip, T("Armor"), e.armor, Signed(e.armor)) end
    if math.abs(e.blockValue) >= 0.5 then header(); Line(tooltip, T("Block value"), e.blockValue, Signed(e.blockValue)) end
    if math.abs(e.hp5) >= 0.5 then header(); Line(tooltip, T("Health per 5 sec"), e.hp5, Signed(e.hp5)) end
    if math.abs(e.defense) >= 0.5 then header(); Line(tooltip, T("Defense"), e.defense, Signed(e.defense)) end
    if math.abs(e.dodge) >= 0.05 then header(); Line(tooltip, T("Dodge"), e.dodge, Signed(e.dodge, "%.2f") .. "%") end
    if math.abs(e.parry) >= 0.05 then header(); Line(tooltip, T("Parry"), e.parry, Signed(e.parry, "%.1f") .. "%") end
    if math.abs(e.block) >= 0.05 then header(); Line(tooltip, T("Block"), e.block, Signed(e.block, "%.1f") .. "%") end

end
