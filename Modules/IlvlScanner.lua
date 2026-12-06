local addonName, ET = ...

if not TooltipDataProcessor or not Enum or not Enum.TooltipDataType then return end

ET.IlvlScanner = ET.IlvlScanner or {}
local Scanner = ET.IlvlScanner

-- Resolved through ET.API so we survive the 12.1.5 removal of the global forms
local GetDetailedItemLevelInfo = ET.API and ET.API.GetDetailedItemLevelInfo
local GetItemInfoInstant       = ET.API and ET.API.GetItemInfoInstant

local CACHE_TIMEOUT       = 5
local INSPECT_TIMEOUT     = 1.5
local FINALIZE_DELAY      = 0.75

local GuidCache        = {}
local ScannedGUID      = nil
local ActiveGUID       = nil
local LastInspect      = 0
local ShouldInspect    = false
local InspectRetryGUID = nil
local InspectRetries   = 0
local WatchdogGUID     = nil

function Scanner.IsEnabled()
    local db = TooltipDB
    return db and db.enabled and db.enableInspect ~= false
        and (db.showIlvl or db.showSpec or db.showRoleIcon or db.showStats or db.showResists)
end

local SlotCache = {}
local ItemCache = {}

local InventorySlots = {}
for i = 1, 17 do
    if i ~= 4 then tinsert(InventorySlots, i) end
end

local TwoHanders = {
    INVTYPE_RANGED      = true,
    INVTYPE_RANGEDRIGHT = true,
    INVTYPE_2HWEAPON    = true,
}

local IlvlPattern1, IlvlPattern2

local function BuildPatterns()
    if IlvlPattern1 then return end
    if ITEM_LEVEL     then IlvlPattern1 = ITEM_LEVEL:gsub("%%d", "(%%d+)") end
    if ITEM_LEVEL_ALT then IlvlPattern2 = ITEM_LEVEL_ALT:gsub("([()])", "%%%1"):gsub("%%d", "(%%d+)") end
end

local IsSecure = ET.IsSecure

local function IsArtifact(link) return link and link:find("|cffe6cc80") end

local function IsCached(itemLink)
    if not GetDetailedItemLevelInfo then return false end
    local _, itemID, _, r1, r2, r3 = strsplit(":", itemLink)
    if not GetDetailedItemLevelInfo(itemID) then return false end
    if IsArtifact(itemLink) then
        if r1 and r1 ~= "" and not GetDetailedItemLevelInfo(r1) then return false end
        if r2 and r2 ~= "" and not GetDetailedItemLevelInfo(r2) then return false end
        if r3 and r3 ~= "" and not GetDetailedItemLevelInfo(r3) then return false end
    end
    return true
end

local function SafeText(fs)
    if not fs or not fs:IsShown() then return nil end
    local t = fs:GetText()
    return (t and IsSecure(t)) and t or nil
end

local ScanTips     = {}
local ScanTipSlots = {}
local function EnsureScanTips()
    if next(ScanTips) then return end
    for _, slot in ipairs(InventorySlots) do
        local tip = CreateFrame("GameTooltip", "ETIlvlScan" .. slot, nil, "GameTooltipTemplate")
        tip:SetOwner(WorldFrame, "ANCHOR_NONE")
        tip.slot       = slot
        ScanTips[slot] = tip
        ScanTipSlots[tip] = slot
    end
end

-- Inspect results are kept per GUID; the tooltip looks them up for the unit it
-- is showing, so one player's data can never appear on another's tooltip.
function Scanner.GetInfo(guid)
    return guid and GuidCache[guid]
end

local function NewEntry(guid)
    local c = GuidCache[guid]
    if not c then
        c = { ilevel = 0, timestamp = 0 }
        GuidCache[guid] = c
    end
    return c
end

local function RefreshTooltip(guid)
    C_Timer.After(0, function()
        if not Scanner.IsEnabled() then return end
        if not GameTooltip:IsShown() then return end
        local ok, _, unit = pcall(GameTooltip.GetUnit, GameTooltip)
        if not ok or not unit or not IsSecure(unit) then return end
        local tguid = UnitGUID(unit)
        if not tguid or not IsSecure(tguid) or tguid ~= guid then return end
        -- Clear the dedup guard so InsertCustomInfo runs again after SetUnit rebuilds the lines
        if ET.TooltipState then ET.TooltipState:Clear(GameTooltip) end
        local refresh = GameTooltip.RefreshData
        if type(refresh) == "function" then
            refresh(GameTooltip)
        else
            pcall(GameTooltip.SetUnit, GameTooltip, unit)
        end
    end)
end

-- Secondary stat totals from the inspected gear (see ItemStats.lua)
local function ComputeStats(c)
    if not c.links or not ET.ItemStats or not ET.ItemStats.ComputeGearStats then return nil end
    local ok, stats = pcall(ET.ItemStats.ComputeGearStats, c.links)
    return ok and stats or nil
end

local function FinalizeScan(guid)
    if guid ~= ScannedGUID or guid ~= WatchdogGUID then return end
    local c = GuidCache[guid]
    if not c then return end

    for _, v in pairs(SlotCache) do
        if v == false then
            -- some slots didn't report; use C_PaperDollInfo if we can
            if C_PaperDollInfo and C_PaperDollInfo.GetInspectItemLevel then
                local unit = UnitTokenFromGUID and UnitTokenFromGUID(guid) or "target"
                local ok, val = pcall(C_PaperDollInfo.GetInspectItemLevel, unit)
                if ok and val and IsSecure(val) then
                    local ok2, v2 = pcall(math.floor, val + 0.5)
                    if ok2 and v2 and v2 > 0 then c.ilevel = v2 end
                end
            end
            break
        end
    end

    c.stats       = ComputeStats(c)
    c.timestamp   = GetTime()
    ScannedGUID   = nil
    WatchdogGUID  = nil
    RefreshTooltip(guid)
end

local function ScanComplete(guid)
    local c = GuidCache[guid]
    if not c then return end

    local total  = 0
    local weapon = 0

    for slot, ilvl in pairs(SlotCache) do
        if slot ~= 16 and slot ~= 17 then
            total = total + ilvl
        end
    end

    local main, off = SlotCache[16], SlotCache[17]
    if main and off then
        if IsArtifact(ItemCache[16]) or IsArtifact(ItemCache[17]) then
            weapon = main > off and main or off
            total  = total + weapon * 2
        else
            total  = total + main + off
            weapon = main > off and main or off
        end
    elseif main then
        local wtype = GetItemInfoInstant and select(4, GetItemInfoInstant(ItemCache[16]))
        weapon = main
        total  = total + (TwoHanders[wtype] and main * 2 or main)
    elseif off then
        weapon = off
        total  = total + off
    end

    -- legion artifact relic bonus
    if weapon >= 900 and guid ~= UnitGUID("player") then
        if main and off then
            total  = total + 15
            weapon = weapon + 15
        else
            total = total + 30
        end
    end

    c.ilevel    = total / 16
    c.stats      = ComputeStats(c)
    c.timestamp  = GetTime()
    ScannedGUID  = nil
    WatchdogGUID = nil
    RefreshTooltip(guid)
end

TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(self)
    if not ScanTipSlots[self] then return end
    BuildPatterns()

    local slot = self.slot
    local _, link = self:GetItem()
    if self.itemLink then link = self.itemLink end
    if not link then return end

    if IsCached(link) then
        local name = self:GetName()
        for i = 2, self:NumLines() do
            local text = SafeText(_G[name .. "TextLeft" .. i])
            if text then
                local ilvl = (IlvlPattern1 and text:match(IlvlPattern1))
                          or (IlvlPattern2 and text:match(IlvlPattern2))
                if ilvl then
                    SlotCache[slot] = tonumber(ilvl)
                    ItemCache[slot] = link
                    break
                end
            end
        end
    end

    for _, v in pairs(SlotCache) do
        if not v then return end
    end
    if ScannedGUID then ScanComplete(ScannedGUID) end
end)

local function ScanUnit(unitID)
    if not Scanner.IsEnabled() then return end
    EnsureScanTips()
    local guid = UnitGUID(unitID)
    if not guid or not IsSecure(guid) then return end

    ScannedGUID  = guid
    WatchdogGUID = guid
    wipe(SlotCache)
    wipe(ItemCache)

    local entry = NewEntry(guid)
    local links = {}
    entry.links = links

    local count = 0
    for _, slot in ipairs(InventorySlots) do
        if GetInventoryItemTexture(unitID, slot) then
            SlotCache[slot] = false
            count = count + 1
            local link = GetInventoryItemLink(unitID, slot)
            if link and IsSecure(link) then links[slot] = link end
        end
    end

    if count == 0 then
        entry.ilevel    = 0
        entry.timestamp = GetTime()
        ScannedGUID  = nil
        WatchdogGUID = nil
        RefreshTooltip(guid)
        return
    end

    C_Timer.After(FINALIZE_DELAY, function() FinalizeScan(guid) end)

    for slot in pairs(SlotCache) do
        ScanTips[slot].itemLink = GetInventoryItemLink(unitID, slot)
        ScanTips[slot]:SetOwner(WorldFrame, "ANCHOR_NONE")
        ScanTips[slot]:SetInventoryItem(unitID, slot)
    end
end

function Scanner.OnInspectReady(guid)
    if not Scanner.IsEnabled() or not guid or not IsSecure(guid) then return end
    BuildPatterns()

    local unitID  = UnitTokenFromGUID and UnitTokenFromGUID(guid)
    local unitGUID = unitID and UnitGUID(unitID)

    if not unitID or not unitGUID or not IsSecure(unitGUID) then
        if InspectRetryGUID == guid then
            InspectRetries = InspectRetries + 1
        else
            InspectRetryGUID = guid
            InspectRetries   = 1
        end
        if InspectRetries <= 4 then
            C_Timer.After(0.05, function()
                if InspectRetryGUID == guid then Scanner.OnInspectReady(guid) end
            end)
        else
            InspectRetryGUID = nil
            InspectRetries   = 0
        end
        return
    end

    InspectRetryGUID = nil
    InspectRetries   = 0

    -- GetSpec/GetRole read the inspect data that is valid right now (spec API
    -- on Retail, inspected talent points on Forever).
    local specName = ET.Utils and ET.Utils:GetSpec(unitID) or ""
    local role     = ET.Utils and ET.Utils:GetRole(unitID) or ""
    if specName ~= "" then
        local _, classFile = UnitClass(unitID)
        local color = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
        if color then specName = "|c" .. color.colorStr .. specName .. "|r" end
    end

    local quickIlvl
    if C_PaperDollInfo and C_PaperDollInfo.GetInspectItemLevel then
        local ok, val = pcall(C_PaperDollInfo.GetInspectItemLevel, unitID)
        if ok and val and IsSecure(val) then
            local ok2, floored = pcall(math.floor, val + 0.5)
            if ok2 and floored and floored > 0 then quickIlvl = floored end
        end
    end

    local c = NewEntry(guid)
    c.specName   = specName
    c.role       = role
    c.ilevel     = quickIlvl or c.ilevel or 0

    RefreshTooltip(guid)
    ScanUnit(unitID)
end

-- Any line that needs inspect data keeps the driver running, not just item level
-- Polled 10x a second, and only while a tooltip is up: inspects are rate
-- limited to one per INSPECT_TIMEOUT anyway.
local DRIVER_INTERVAL = 0.1
local driverElapsed = 0
local driver = CreateFrame("Frame")
driver:Hide()

function Scanner.RefreshEnabled()
    local enabled = Scanner.IsEnabled()
    if enabled and GameTooltip:IsShown() then
        driver:Show()
    else
        driver:Hide()
        driverElapsed = 0
        ShouldInspect = false
    end
    if not enabled then
        ActiveGUID, ScannedGUID, WatchdogGUID, InspectRetryGUID = nil, nil, nil, nil
        InspectRetries = 0
    end
end

GameTooltip:HookScript("OnShow", Scanner.RefreshEnabled)
GameTooltip:HookScript("OnHide", function()
    driver:Hide()
    driverElapsed = 0
    ShouldInspect = false
end)
driver:SetScript("OnUpdate", function(_, elapsed)
    driverElapsed = driverElapsed + elapsed
    if driverElapsed < DRIVER_INTERVAL then return end
    driverElapsed = 0
    if not GameTooltip:IsShown() then return end
    if not Scanner.IsEnabled() then Scanner.RefreshEnabled(); return end
    if InCombatLockdown() then return end

    local ok, _, unit = pcall(GameTooltip.GetUnit, GameTooltip)
    if not ok or not unit or not IsSecure(unit) then return end
    if not UnitIsPlayer(unit) or not CanInspect(unit) then return end
    -- Never inspect yourself: your data is read directly, and each inspect
    -- forces tooltip rebuilds that make your own tooltip flicker.
    if UnitIsUnit(unit, "player") then return end

    local guid = UnitGUID(unit)
    if not guid or not IsSecure(guid) then return end
    if InspectFrame and InspectFrame:IsVisible() then return end

    local now    = GetTime()
    local c      = GuidCache[guid]
    local fresh  = c and (now - (c.timestamp or 0) <= CACHE_TIMEOUT)
    local canFire = (now - LastInspect) >= INSPECT_TIMEOUT

    if fresh then
        if ActiveGUID == guid then ActiveGUID = nil end
        return
    end

    if ShouldInspect and canFire then
        ShouldInspect = false
        if ActiveGUID ~= guid and CanInspect(unit) then
            NotifyInspect(unit)
            ActiveGUID    = guid
            LastInspect   = now
        end
    elseif not ShouldInspect then
        ShouldInspect = true
    end
end)

hooksecurefunc("NotifyInspect", function(unit)
    if not Scanner.IsEnabled() then return end
    if not unit or not IsSecure(unit) then return end
    local guid = UnitGUID(unit)
    if guid and not GuidCache[guid] then ActiveGUID = guid end
    LastInspect = GetTime()
end)

hooksecurefunc("ClearInspectPlayer", function()
    if not Scanner.IsEnabled() then return end
    ActiveGUID = nil
end)
