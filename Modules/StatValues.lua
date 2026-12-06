local addonName, ET = ...

-- True Stat Values (retail): extra lines on the character sheet's Crit / Haste /
-- Mastery / Versatility / Leech / Avoidance / Speed tooltips showing the effect of
-- diminishing returns, effective %, Vers damage/reduction split and the rating to
-- the next DR bracket.
--
-- Unlike a hard-coded rating table, the rating needed for 1% is worked out from the
-- game itself: GetCombatRatingBonus() gives the post-DR %, the DR curve is undone
-- to get the pre-DR %, and rating / pre-DR % is the real conversion at your level.

ET.StatValues = ET.StatValues or {}
local StatValues = ET.StatValues
local L = ET.L

-- Retail engine only (Retail + Forever). On Forever it shows whatever the
-- character sheet's stat hooks and combat-rating APIs report.
if not (ET.compat and ET.compat.modernEngine) then return end

local IsSecure = ET.IsSecure

local function Num(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v, v2 = pcall(fn, ...)
    if ok and type(v) == "number" and IsSecure(v) then return v, v2 end
    return nil
end

-- Diminishing returns brackets. `size` is the width of the bracket in pre-DR %,
-- `penalty` is how much of that bracket is lost.
local SECONDARY_BRACKETS = {
    { size = 30,     penalty = 0   },
    { size = 10,     penalty = 0.1 },
    { size = 10,     penalty = 0.2 },
    { size = 10,     penalty = 0.3 },
    { size = 20,     penalty = 0.4 },
    { size = 120,    penalty = 0.5 },
    { size = 100000, penalty = 1.0 },
}
local TERTIARY_BRACKETS = {
    { size = 10,     penalty = 0   },
    { size = 5,      penalty = 0.2 },
    { size = 5,      penalty = 0.4 },
    { size = 80,     penalty = 0.6 },
    { size = 100000, penalty = 1.0 },
}

local STATS = {
    crit      = { cr = "CR_CRIT_SPELL",              brackets = SECONDARY_BRACKETS },
    haste     = { cr = "CR_HASTE_SPELL",             brackets = SECONDARY_BRACKETS },
    mastery   = { cr = "CR_MASTERY",                 brackets = SECONDARY_BRACKETS },
    vers      = { cr = "CR_VERSATILITY_DAMAGE_DONE", brackets = SECONDARY_BRACKETS },
    leech     = { cr = "CR_LIFESTEAL",               brackets = TERTIARY_BRACKETS },
    avoidance = { cr = "CR_AVOIDANCE",               brackets = TERTIARY_BRACKETS },
    speed     = { cr = "CR_SPEED",                   brackets = TERTIARY_BRACKETS },
}

-- pre-DR % -> post-DR %, plus the penalty of the bracket you're in
local function ApplyDR(pre, brackets)
    local post, penalty = 0, 0
    for _, b in ipairs(brackets) do
        penalty = b.penalty
        if pre <= b.size then
            return post + pre * (1 - b.penalty), penalty
        end
        post = post + b.size * (1 - b.penalty)
        pre  = pre - b.size
    end
    return post, penalty
end

-- post-DR % -> pre-DR %
local function UndoDR(post, brackets)
    local pre = 0
    for _, b in ipairs(brackets) do
        local width = b.size * (1 - b.penalty)
        if b.penalty >= 1 or post <= width then
            if b.penalty >= 1 then return pre end
            return pre + post / (1 - b.penalty)
        end
        pre  = pre + b.size
        post = post - width
    end
    return pre
end

-- Pre-DR % where the next (worse) bracket starts, and its penalty
local function NextBracket(pre, brackets)
    local edge = 0
    for i, b in ipairs(brackets) do
        edge = edge + b.size
        if pre < edge then
            local nxt = brackets[i + 1]
            if not nxt or nxt.penalty >= 1 then return nil end
            return edge, nxt.penalty
        end
    end
    return nil
end

-- Last good rating-per-1% for each stat, so zero-rating stats can still show a breakpoint
local knownFactor = {}

function StatValues.GetInfo(statId)
    local def = STATS[statId]
    local cr = def and rawget(_G, def.cr)
    if not cr then return nil end

    local rating = Num(rawget(_G, "GetCombatRating"), cr)
    local post   = Num(rawget(_G, "GetCombatRatingBonus"), cr)
    if not rating or not post then return nil end

    local factor
    if rating > 0 and post > 0 then
        local pre = UndoDR(post, def.brackets)
        if pre > 0 then factor = rating / pre end
    end
    local level = UnitLevel("player")
    if factor then
        knownFactor[statId] = { level = level, factor = factor }
    elseif knownFactor[statId] and knownFactor[statId].level == level then
        factor = knownFactor[statId].factor
    end
    if not factor then return nil end

    local pre = rating / factor
    local postCalc, penalty = ApplyDR(pre, def.brackets)
    return {
        rating     = rating,
        factor     = factor,                 -- rating per 1% (before DR)
        prePct     = pre,
        postPct    = postCalc,
        trueRating = postCalc * factor,      -- rating that's actually working after DR
        penalty    = penalty,
        brackets   = def.brackets,
    }
end

local function Commas(n)
    local s = tostring(math.floor(n + 0.5))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

local function AddLines(tooltip, statId)
    local info = StatValues.GetInfo(statId)
    if not info then
        -- Usually low level / no rating on gear yet: say so rather than staying silent
        tooltip:AddLine(" ")
        tooltip:AddLine(L["True Stat Value"] or "True Stat Value", 1, 0.82, 0)
        tooltip:AddLine(L["No rating from gear yet. Details appear once your gear has this stat."]
            or "No rating from gear yet. Details appear once your gear has this stat.", 0.6, 0.6, 0.6, true)
        return true
    end

    tooltip:AddLine(" ")
    tooltip:AddLine(L["True Stat Value"] or "True Stat Value", 1, 0.82, 0)

    local trueText = "|cff00ff96" .. Commas(info.trueRating) .. "|r / " .. Commas(info.rating)
    if info.penalty > 0 then
        trueText = trueText .. string.format(" |cffff6666(-%d%% DR)|r", info.penalty * 100)
    end
    tooltip:AddDoubleLine(L["Effective Rating:"] or "Effective Rating:", trueText, 0.8, 0.8, 0.8, 1, 1, 1)

    -- Mastery % from rating scales with the spec's mastery coefficient
    local scale = 1
    if statId == "mastery" then
        local _, coef = Num(rawget(_G, "GetMasteryEffect"))
        if type(coef) == "number" and IsSecure(coef) and coef > 0 then scale = coef end
    end

    if statId == "vers" then
        local taken = Num(rawget(_G, "GetCombatRatingBonus"), rawget(_G, "CR_VERSATILITY_DAMAGE_TAKEN") or 0)
        tooltip:AddDoubleLine(L["Damage/Healing:"] or "Damage/Healing:",
            string.format("|cff68ccff%.2f%%|r", info.postPct), 0.8, 0.8, 0.8, 1, 1, 1)
        tooltip:AddDoubleLine(L["Damage Reduction:"] or "Damage Reduction:",
            string.format("|cff68ccff%.2f%%|r", taken or info.postPct / 2), 0.8, 0.8, 0.8, 1, 1, 1)
    else
        local pctText = string.format("|cff68ccff%.2f%%|r", info.postPct * scale)
        if info.penalty > 0 then
            pctText = pctText .. string.format(" |cff999999(%.2f%% without DR)|r", info.prePct * scale)
        end
        tooltip:AddDoubleLine(L["From Rating:"] or "From Rating:", pctText, 0.8, 0.8, 0.8, 1, 1, 1)
    end

    tooltip:AddDoubleLine(L["Rating per 1%:"] or "Rating per 1%:",
        string.format("%.1f", info.factor / scale), 0.8, 0.8, 0.8, 1, 1, 1)

    local edge, nextPenalty = NextBracket(info.prePct, info.brackets)
    if edge then
        local need = math.ceil(edge * info.factor - info.rating)
        if need > 0 then
            tooltip:AddLine(string.format(L["+%s rating until the next DR bracket (-%d%%)"]
                or "+%s rating until the next DR bracket (-%d%%)", Commas(need), nextPenalty * 100),
                1, 0.8, 0)
        end
    end
    return true
end

-- Character sheet hooks

-- Which stat each (pooled) stat frame currently shows. Kept here rather than on
-- the Blizzard frame so nothing is written to it.
local frameStat = setmetatable({}, { __mode = "k" })
local hookedFrames = setmetatable({}, { __mode = "k" })

local function LabelOf(frame)
    local fs = frame.Label
    if not fs or not fs.GetText then return nil end
    local ok, t = pcall(fs.GetText, fs)
    return (ok and type(t) == "string" and IsSecure(t)) and t or nil
end

local function OnStatEnter(frame)
    if not TooltipDB or not TooltipDB.enabled or TooltipDB.showTrueStatValues == false then return end
    local entry = frameStat[frame]
    if not entry then return end
    -- Stat frames are pooled; if this one now shows a different stat, ignore it
    if entry.label and LabelOf(frame) ~= entry.label then return end
    local statId = entry.id
    if not GameTooltip:IsShown() or GameTooltip:GetOwner() ~= frame then return end
    local ok, added = pcall(AddLines, GameTooltip, statId)
    if ok and added then GameTooltip:Show() end
end

local SETTERS = {
    PaperDollFrame_SetCritChance  = "crit",
    PaperDollFrame_SetHaste       = "haste",
    PaperDollFrame_SetMastery     = "mastery",
    PaperDollFrame_SetVersatility = "vers",
    PaperDollFrame_SetLifesteal   = "leech",
    PaperDollFrame_SetAvoidance   = "avoidance",
    PaperDollFrame_SetSpeed       = "speed",
}

local installed = false
local function Install()
    if installed then return end
    local any = false
    for fnName, statId in pairs(SETTERS) do
        if type(rawget(_G, fnName)) == "function" then
            any = true
            hooksecurefunc(fnName, function(statFrame)
                if type(statFrame) ~= "table" then return end
                frameStat[statFrame] = { id = statId, label = LabelOf(statFrame) }
                if not hookedFrames[statFrame] and statFrame.HookScript then
                    hookedFrames[statFrame] = true
                    statFrame:HookScript("OnEnter", OnStatEnter)
                end
            end)
        end
    end
    installed = any
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self)
    Install()
    if installed then self:UnregisterAllEvents() end
end)
