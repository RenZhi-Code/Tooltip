local addonName, ET = ...
local runtimeName = addonName or "Tooltip"

if not LibStub then return end

local AceAddon = LibStub:GetLibrary("AceAddon-3.0", true)
if not AceAddon then return end

if not ET then return end

ET = LibStub("AceAddon-3.0"):NewAddon(ET, runtimeName, "AceConsole-3.0", "AceEvent-3.0")

ET.L = ET.L or {}
ET.ADDON_NAME = runtimeName
ET.VERSION = "08.12.26.1"
ET.COLORED_TITLE = "|cFFFFD100Tooltip|r"
ET.CHAT_PREFIX = "|cFFFFD100Tooltip|r:"

local defaults = {
    profile = {
        enabled = true,
        showIlvl = true,
        worldAnchoring = "same",
        showStats = true,
        showResists = true,
        showItemIlvlDiff = true,
        showItemStatDiff = true,
        showUpgradeScore = true,
        itemStatDiffShiftOnly = false,
        showTrueStatValues = true,
        showPower = false,
        showTarget = true,
        showSpec = true,
        showClassIcon = true,
        showRoleIcon = true,
        hideHealthBar = false,
        hideNPCHealthBar = false,
        skinHealthBar = true,
        hideInCombat = false,
        instantHide = true,
        hideDelay = 0,
        enableInspect = true,
        showGuildRank = true,
        scale = 1.0,
        anchoring = "default",
        fixedAnchorPoint = "BOTTOMRIGHT",
        fixedAnchorX = -50,
        fixedAnchorY = 100,
        cursorSide = "RIGHT",
        cursorGap = 20,
        debugMode = false,

        backgroundColor = { r = 0, g = 0, b = 0, a = 0.8 },
        borderColor = { r = 0.3, g = 0.3, b = 0.4, a = 1.0 },
        backgroundOpacity = 0.8,
        borderWidth = 2,
        borderStyle = "flat",
        maxTooltipWidth = 550,
        reactionColoredBackground = false,
        classColoredBackground = false,
        classColoredBorder = false,
        itemQualityBorder = false,
        backgroundFade = false,

        hideSpecializationAndClassText = false,
        showTitle = true,
        showRealm = true,
        showLevelLine = true,
        showNPCTitle = true,
        showNPCLevelLine = true,
        showNPCFactionLine = true,
        hideGuildLine = false,
        hideFactionLine = false,
        hidePvpText = false,
        hideRightClickText = false,
        useReactionColoring = false,
        enableCustomClassColors = false,
        fontFamily = "Interface\\AddOns\\Tooltip\\Media\\fonts\\BarlowCondensed-Bold.otf",
        titleFontSize = 14,
        infoFontSize = 12,
        headerFontSize = 13,
        descriptionFontSize = 11,

        anchorExcludeAuctionator = false,
        anchorExcludeBaganator   = false,
        anchorExcludeTSM         = false,
        anchorExcludePlumber     = false,
        anchorExcludeCustom      = "",
    }
}

function ET:RefreshConfig()
    TooltipDB = self.db.profile

    ET.ConfigManager.ClearCache()

    ET.FontManager:EnsureFontsCreated()
    ET.TooltipStyling:ApplyBarTexture()
    self:RefreshRuntime()

    if TooltipDB and TooltipDB.debugMode then
        print("Tooltip: Profile changed to '" .. (self.db:GetCurrentProfile() or "Unknown") .. "'")
    end
end

function ET:OnInitialize()
    self.db = LibStub("AceDB-3.0"):New("TooltipSettings", defaults, true)
    TooltipDB = self.db.profile

    self.db.RegisterCallback(self, "OnProfileChanged", "RefreshConfig")
    self.db.RegisterCallback(self, "OnProfileCopied",  "RefreshConfig")
    self.db.RegisterCallback(self, "OnProfileReset",   "RefreshConfig")

    SLASH_TOOLTIP1 = "/tooltip"
    SlashCmdList["TOOLTIP"] = function(input)
        self:SlashCommand(input)
    end
end

function ET:RefreshRuntime()
    local enabled = TooltipDB and TooltipDB.enabled
    if enabled then
        self:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
    else
        self:UnregisterEvent("UPDATE_MOUSEOVER_UNIT")
    end
    local inspect = enabled and TooltipDB.enableInspect ~= false
        and (TooltipDB.showIlvl or TooltipDB.showSpec or TooltipDB.showRoleIcon
            or TooltipDB.showStats or TooltipDB.showResists)
    if inspect then self:RegisterEvent("INSPECT_READY")
    else self:UnregisterEvent("INSPECT_READY") end
    if ET.IlvlScanner then ET.IlvlScanner.RefreshEnabled() end
end

function ET:OnEnable()
    if ET.Tooltip and ET.Tooltip.Initialize then
        ET.Tooltip.Initialize()
    end

    if ET.UI and ET.UI.BindConfigManagerAPI then
        ET.UI.BindConfigManagerAPI(self)
    end

    if ET.ConfigManager and ET.ConfigManager.Initialize then
        ET.ConfigManager.Initialize()
    end

    if ET.Tooltip and ET.Tooltip.SetupUnifiedTooltipProcessor then
        ET.Tooltip.SetupUnifiedTooltipProcessor()
    end

    self:RefreshRuntime()
end

local function ResolveConfigManager(addon)
    if addon and addon.ConfigManager and type(addon.ConfigManager.OpenConfigDialog) == "function" then
        return addon.ConfigManager
    end
    return nil
end

function ET:SlashCommand(input)
    input = strtrim(input or "")
    local cmd, rest = strsplit(" ", input, 2)
    cmd = strlower(cmd or input or "")

    if cmd == "debug" then
        self.db.profile.debugMode = not self.db.profile.debugMode
        TooltipDB.debugMode = self.db.profile.debugMode
        print(string.format("%s Debug mode %s", ET.CHAT_PREFIX,
              self.db.profile.debugMode and "enabled" or "disabled"))

    elseif cmd == "" or cmd == "config" or cmd == "options" then
        local CM = ResolveConfigManager(self)
        if CM and CM.OpenConfigDialog then
            if not CM.OpenConfigDialog() then
                print(ET.CHAT_PREFIX .. " Could not open options. Try /reload")
            end
        else
            print(ET.CHAT_PREFIX .. " Options are not available right now. Try /reload")
        end

    elseif cmd == "anchor" or cmd == "anchoring" then
        local current = self.db.profile.anchoring or "default"
        local cycle  = { default = "mouse", mouse = "smart", smart = "fixed", fixed = "default" }
        local labels = { default = "Default Position", mouse = "Follow Mouse", smart = "Smart Positioning", fixed = "Fixed Position" }
        local new = cycle[current] or "default"
        self.db.profile.anchoring = new
        TooltipDB.anchoring = new
        print(string.format("%s Tooltip positioning: %s", ET.CHAT_PREFIX, labels[new] or new))

    elseif cmd == "move" or cmd == "unlock" then
        if not TooltipDB.anchoring or TooltipDB.anchoring ~= "fixed" then
            self.db.profile.anchoring = "fixed"
            TooltipDB.anchoring = "fixed"
            print(ET.CHAT_PREFIX .. " Tooltip positioning: Fixed Position")
        end
        if ET.TooltipAnchoring and ET.TooltipAnchoring.ToggleMover then
            ET.TooltipAnchoring:ToggleMover()
        end

    elseif cmd == "enable" then
        self.db.profile.enabled = true
        TooltipDB.enabled = true
        self:RefreshRuntime()
        ET.FontManager:EnsureFontsCreated()
        print(ET.CHAT_PREFIX .. " Enabled")

    elseif cmd == "disable" then
        self.db.profile.enabled = false
        TooltipDB.enabled = false
        self:RefreshRuntime()
        ET.FontManager:EnsureFontsCreated()
        print(ET.CHAT_PREFIX .. " Disabled")

    elseif cmd == "status" then
        print(ET.CHAT_PREFIX .. " Status:")
        print("  Enabled: " .. (TooltipDB.enabled and "Yes" or "No"))
        print("  Debug: "   .. (TooltipDB.debugMode and "Yes" or "No"))
        print("  Version: " .. ET.VERSION)

    elseif cmd == "itemdebug" then
        if ET.StatBreakdown and ET.StatBreakdown.DebugItem then
            ET.StatBreakdown.DebugItem(rest)
        else
            print(ET.CHAT_PREFIX .. " Item debug is only available on WoW Forever.")
        end

    elseif cmd == "probe" then
        if ET.StatProbe and ET.StatProbe.Run then
            ET.StatProbe.Run()
        else
            print(ET.CHAT_PREFIX .. " Probe module not loaded (restart the game after updating).")
        end

    elseif cmd == "reload" then
        print(ET.CHAT_PREFIX .. " Reloading...")
        ReloadUI()

    elseif cmd == "test" then
        local unit = UnitExists("target") and "target" or (UnitExists("mouseover") and "mouseover" or nil)
        if unit then
            print(ET.CHAT_PREFIX .. " Testing tooltip on " .. (UnitName(unit) or "Unknown"))
            ET.Tooltip.ProcessUnitTooltip(GameTooltip, unit)
        else
            print(ET.CHAT_PREFIX .. " No valid target or mouseover unit found")
        end

    else
        print(ET.CHAT_PREFIX .. " Commands:")
        print("  /tooltip - Open configuration")
        print("  /tooltip enable/disable - Enable/disable addon")
        print("  /tooltip move - Drag the tooltip to a fixed spot")
        print("  /tooltip status - Show current status")
        print("  /tooltip test - Test tooltip on target/mouseover")
        print("  /tooltip reload - Reload UI")
        if TooltipDB and TooltipDB.debugMode then
            print("  /tooltip debug - Toggle debug mode")
            print("  /tooltip anchor - Cycle tooltip positioning")
        end
    end
end

print(string.format("%s v%s loaded. Type /tooltip for commands.", ET.COLORED_TITLE, ET.VERSION))
