local addonName, ET = ...

local IsSecretValue = ET.IsSecret

local SafeGetUnit = ET.SafeGetUnit

local SafeGetItemLink = ET.SafeGetItemLink

local TooltipHasSpell = ET.TooltipHasSpell

function ET:INSPECT_READY(event, guid)
    if not TooltipDB or not TooltipDB.enabled or TooltipDB.enableInspect == false then return end
    if not guid then return end
    if ET.Tooltip and ET.Tooltip.OnInspectReady then
        ET.Tooltip.OnInspectReady(guid)
    end
end

function ET:UPDATE_MOUSEOVER_UNIT()
    if not TooltipDB or not TooltipDB.enabled then return end
    if not GameTooltip:IsShown() then return end

    local unit = SafeGetUnit(GameTooltip)
    if not unit or not UnitExists(unit) or not UnitIsPlayer(unit) then return end

    -- Check if the name line already has our class icon to avoid re-processing
    local nameLine = _G["GameTooltipTextLeft1"]
    if nameLine then
        local ok, nameText = pcall(nameLine.GetText, nameLine)
        if ok and nameText and not IsSecretValue(nameText) and not nameText:find("Interface\\Icons\\ClassIcon_") then
            C_Timer.After(0, function()
                if not TooltipDB or not TooltipDB.enabled then return end
                if not GameTooltip:IsShown() then return end
                local currentUnit = SafeGetUnit(GameTooltip)
                if currentUnit == unit and UnitIsPlayer(unit) then
                    ET.Tooltip.ProcessUnitTooltip(GameTooltip, unit)
                end
            end)
        end
    end
end

function ET:MODIFIER_STATE_CHANGED(key, down)
    if not TooltipDB or not TooltipDB.enabled then return end
    if key ~= "LSHIFT" and key ~= "RSHIFT" and key ~= "LCTRL" and key ~= "RCTRL" then return end
    if not GameTooltip:IsShown() then return end

    local unit = SafeGetUnit(GameTooltip)
    if unit and UnitExists(unit) then
        pcall(GameTooltip.SetUnit, GameTooltip, unit)
        return
    end

    -- Refresh visible item tooltips on modifier change
    for _, tooltip in ipairs({ GameTooltip, ItemRefTooltip, ShoppingTooltip1, ShoppingTooltip2 }) do
        if tooltip and tooltip:IsShown() then
            local itemLink = SafeGetItemLink(tooltip)
            if itemLink then
                pcall(tooltip.ClearLines, tooltip)
                pcall(tooltip.SetHyperlink, tooltip, itemLink)
                pcall(tooltip.Show, tooltip)
            end
        end
    end
end

function ET:SetupBackupTooltipHooks()
    if not GameTooltip then return end

    GameTooltip:HookScript("OnShow", function(self)
        if not TooltipDB or not TooltipDB.enabled then return end
        if ET.Tooltip.IsWorldQuestTooltip(self) then return end

        C_Timer.After(0, function()
            if not TooltipDB or not TooltipDB.enabled then return end
            if not self:IsShown() then return end
            pcall(function()
                local isSpellTooltip = TooltipHasSpell(self)
                local unit = (not isSpellTooltip) and SafeGetUnit(self) or nil

                local scale = TooltipDB.scale or 1.0
                self:SetScale(scale)

                if ET.TooltipStyling then
                    ET.TooltipStyling:ApplyAdvancedStyling(self, unit)
                end
                ET.FontManager:ApplyFonts(self)
                ET.Tooltip:ApplyMaxWidthAndWrap(self)
                if unit and UnitExists(unit) and not isSpellTooltip then
                    ET.Tooltip.ProcessUnitTooltip(self, unit)
                end
            end)
        end)
    end)

    if GameTooltip_SetDefaultAnchor then
        hooksecurefunc("GameTooltip_SetDefaultAnchor", function(tooltip, parent)
            if tooltip ~= GameTooltip then return end
            if not TooltipDB or not TooltipDB.enabled then return end
            if ET.Tooltip.IsWorldQuestTooltip(tooltip) then return end

            C_Timer.After(0.05, function()
                if not TooltipDB or not TooltipDB.enabled then return end
                if not tooltip:IsShown() then return end
                if TooltipHasSpell(tooltip) then return end
                local unit = SafeGetUnit(tooltip)
                if not unit or not UnitExists(unit) or not UnitIsPlayer(unit) then return end

                local nameLine = _G["GameTooltipTextLeft1"]
                if nameLine then
                    local ok, nameText = pcall(nameLine.GetText, nameLine)
                    if ok and nameText and not IsSecretValue(nameText) and not nameText:find("Interface\\Icons\\ClassIcon_") then
                        ET.Tooltip.ProcessUnitTooltip(tooltip, unit)
                    end
                end
            end)
        end)
    end
end
