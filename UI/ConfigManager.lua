local addonName, ET = ...

if not ET then
    error("Tooltip ConfigManager.lua: addon namespace is nil.", 0)
end

ET.UI = ET.UI or {}
if not ET.ConfigManager then ET.ConfigManager = {} end
local ConfigManager = ET.ConfigManager

-- Theme (matches ChatterNatter's settings window: dark panels, gold accent)
local T = {
    bg         = { 0.05, 0.05, 0.05, 0.95 },
    sidebar    = { 0.10, 0.10, 0.10, 0.9  },
    accent     = { 1.00, 0.82, 0.00, 1    },  -- gold
    text       = { 0.92, 0.92, 0.92, 1    },
    textDim    = { 0.70, 0.70, 0.70, 1    },
    rowHover   = { 1.00, 1.00, 1.00, 0.06 },
    on         = { 0.25, 0.85, 0.35, 1    },  -- overview "on" dot
    off        = { 0.35, 0.35, 0.35, 1    },
}

-- Backdrops shared with ChatterNatter's look
local PANEL_BACKDROP = {
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
}
local BOX_BACKDROP = {
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 2, right = 2, top = 2, bottom = 2 },
}
local BUTTON_BACKDROP = {
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = false, edgeSize = 8,
    insets = { left = 2, right = 2, top = 2, bottom = 2 },
}

-- A ChatterNatter-style button: dark box, grey edge, brightens on hover.
local function StyledButton(parent, text, width, height)
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(width or 140, height or 24)
    btn:SetBackdrop(BUTTON_BACKDROP)
    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(); hl:SetColorTexture(0.3, 0.3, 0.3, 0.3)
    local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("CENTER")
    fs:SetText(text or "")
    btn.text = fs
    function btn:Paint(hover, disabled)
        local a = disabled and 0.4 or 1
        if hover and not disabled then
            self:SetBackdropColor(0.2, 0.2, 0.2, 1)
            self:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
            fs:SetTextColor(1, 1, 1, 1)
        else
            self:SetBackdropColor(0.15, 0.15, 0.15, 0.8)
            self:SetBackdropBorderColor(0.3, 0.3, 0.3, 0.8)
            fs:SetTextColor(0.8, 0.8, 0.8, a)
        end
    end
    btn:Paint(false, false)
    return btn
end

local function Line(parent, r, g, b, a, h)
    local f = parent:CreateTexture(nil, "ARTWORK")
    f:SetHeight(h or 1)
    f:SetColorTexture(r, g, b, a or 1)
    return f
end

-- GameTooltip hint on hover
local function AddTip(frame, tip)
    if not tip or tip == "" then return end
    frame:EnableMouse(true)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(tip, nil, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", GameTooltip_Hide)
end

-- Layout engine
local Layout = {}
Layout.__index = Layout

local function NewLayout(parent, width)
    return setmetatable({ parent = parent, y = -12, pad = 6, w = width or 520 }, Layout)
end

function Layout:Advance(h)    self.y = self.y - h - self.pad end
function Layout:TotalHeight() return math.abs(self.y) + 20  end

-- Every widget routes its setter through here so the live preview redraws
-- with the new value without each page having to know the preview exists.
local function WrapSetter(setFn)
    if type(setFn) ~= "function" then return setFn end
    return function(...)
        setFn(...)
        if ET.RefreshRuntime then ET:RefreshRuntime() end
        if ET.TooltipAnchoring and ET.TooltipAnchoring.RefreshMover then
            ET.TooltipAnchoring:RefreshMover()
        end
        ET.Preview.RequestRefresh()
    end
end

-- Section title, same as ChatterNatter's
function Layout:Header(text)
    if self.y < -12 then self:Advance(10) end  -- breathing room between sections
    local lbl = self.parent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    lbl:SetPoint("TOPLEFT", self.parent, "TOPLEFT", 10, self.y)
    lbl:SetText(text)
    self:Advance(18)
end

-- Checkbox row, same template ChatterNatter uses
function Layout:Toggle(label, getFn, setFn, disabledFn, tip)
    setFn = WrapSetter(setFn)
    local ROW_H = 26
    local row = CreateFrame("Frame", nil, self.parent)
    row:SetPoint("TOPLEFT",  self.parent, "TOPLEFT",  10, self.y)
    row:SetPoint("TOPRIGHT", self.parent, "TOPRIGHT", -10, self.y)
    row:SetHeight(ROW_H)

    local cb = CreateFrame("CheckButton", nil, row, "ChatConfigCheckButtonTemplate")
    cb:SetPoint("LEFT", 0, 0)
    local lbl = cb.Text
    lbl:SetText(label)
    lbl:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    lbl:SetJustifyH("LEFT")
    lbl:SetWordWrap(false)

    local function refreshToggle()
        local on = getFn and getFn() or false
        local dis = disabledFn and disabledFn() or false
        cb:SetChecked(on and true or false)
        cb:SetEnabled(not dis)
        lbl:SetAlpha(dis and 0.4 or 1)
    end

    local function toggle()
        if disabledFn and disabledFn() then refreshToggle(); return end
        if TooltipDB and setFn then setFn(not (getFn and getFn())) end
        refreshToggle()
    end
    cb:SetScript("OnClick", toggle)

    -- Clicking the label toggles too
    local hit = CreateFrame("Button", nil, row)
    hit:SetPoint("TOPLEFT", cb, "TOPRIGHT", 0, 0)
    hit:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
    hit:SetScript("OnClick", toggle)

    row:SetScript("OnShow", refreshToggle)
    refreshToggle()
    AddTip(row, tip)
    if tip and tip ~= "" then
        -- Tooltip hint also when hovering the box or the label
        for _, f in ipairs({ cb, hit }) do
            f:SetScript("OnEnter", row:GetScript("OnEnter"))
            f:SetScript("OnLeave", GameTooltip_Hide)
        end
    end
    self:Advance(ROW_H)
    return row
end

-- Plain push button: label left, button right
function Layout:Button(label, buttonText, onClick, disabledFn, tip)
    local ROW_H = 28
    local row = CreateFrame("Frame", nil, self.parent)
    row:SetPoint("TOPLEFT",  self.parent, "TOPLEFT",  10, self.y)
    row:SetPoint("TOPRIGHT", self.parent, "TOPRIGHT", -10, self.y)
    row:SetHeight(ROW_H)

    local lbl = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    lbl:SetPoint("LEFT", 4, 0)
    lbl:SetText(label)

    local btn = StyledButton(row, buttonText, 150, 24)
    btn:SetPoint("RIGHT", row, "RIGHT", -4, 0)

    local function refresh()
        local dis = disabledFn and disabledFn() or false
        btn:Paint(false, dis)
        lbl:SetTextColor(T.text[1], T.text[2], T.text[3], dis and 0.4 or 1)
    end
    btn:SetScript("OnEnter", function()
        btn:Paint(true, disabledFn and disabledFn())
    end)
    btn:SetScript("OnLeave", refresh)
    btn:SetScript("OnClick", function()
        if disabledFn and disabledFn() then return end
        if onClick then onClick() end
        refresh()
    end)
    row:SetScript("OnShow", refresh)
    refresh()
    AddTip(row, tip)
    self:Advance(ROW_H)
    return row
end

-- Blizzard slider laid out like ChatterNatter's: label above, value to the right
function Layout:Slider(label, min, max, step, getFn, setFn, disabledFn, tip)
    setFn = WrapSetter(setFn)
    step = step or 1
    local block = CreateFrame("Frame", nil, self.parent)
    block:SetPoint("TOPLEFT",  self.parent, "TOPLEFT",  10, self.y)
    block:SetPoint("TOPRIGHT", self.parent, "TOPRIGHT", -10, self.y)
    block:SetHeight(52)

    local lbl = block:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    lbl:SetPoint("TOPLEFT", 0, 0)
    lbl:SetText(label)

    local s = CreateFrame("Slider", nil, block, "OptionsSliderTemplate")
    s:SetOrientation("HORIZONTAL")
    s:SetWidth(200)
    s:SetPoint("TOPLEFT", 0, -18)
    s:SetMinMaxValues(min, max)
    s:SetValueStep(step)
    s:SetObeyStepOnDrag(true)

    local function fmt(v)
        if step < 1 then return ("%.2f"):format(v) end
        return tostring(math.floor(v + 0.5))
    end

    -- template puts the value over the middle where it hits the label
    local val = s.Text or s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    val:ClearAllPoints()
    val:SetPoint("LEFT", s, "RIGHT", 10, 0)
    val:SetJustifyH("LEFT")
    if s.Low  then s.Low:SetText(fmt(min)) end
    if s.High then s.High:SetText(fmt(max)) end

    local syncing
    s:SetScript("OnValueChanged", function(_, v)
        v = math.floor((v - min) / step + 0.5) * step + min
        val:SetText(fmt(v))
        if syncing or not TooltipDB then return end
        setFn(v)
    end)

    local function sync()
        local dis = disabledFn and disabledFn() or false
        local v = getFn and getFn() or min
        syncing = true
        s:SetValue(v)
        syncing = false
        val:SetText(fmt(v))
        if dis then s:Disable() else s:Enable() end
        lbl:SetAlpha(dis and 0.4 or 1)
        val:SetAlpha(dis and 0.4 or 1)
    end
    block:SetScript("OnShow", sync)
    sync()

    AddTip(block, tip)
    AddTip(s, tip)
    self:Advance(52)
    return block
end

-- Dropdown like ChatterNatter's: boxed button, list with a tick on the current one
local DROP_BACKDROP = {
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

function Layout:Dropdown(label, options, getFn, setFn, disabledFn, tip)
    setFn = WrapSetter(setFn)
    local W, ITEM_H = 250, 24
    local block = CreateFrame("Frame", nil, self.parent)
    block:SetPoint("TOPLEFT",  self.parent, "TOPLEFT",  10, self.y)
    block:SetPoint("TOPRIGHT", self.parent, "TOPRIGHT", -10, self.y)
    block:SetHeight(54)

    local lbl = block:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    lbl:SetPoint("TOPLEFT", 0, 0)
    lbl:SetText(label)

    local btn = CreateFrame("Button", nil, block, "BackdropTemplate")
    btn:SetSize(W, 32)
    btn:SetPoint("TOPLEFT", 0, -18)
    btn:SetBackdrop(DROP_BACKDROP)

    local txt = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    txt:SetPoint("LEFT", 8, 0)
    txt:SetPoint("RIGHT", -24, 0)
    txt:SetJustifyH("LEFT")
    txt:SetWordWrap(false)

    local arrow = btn:CreateTexture(nil, "ARTWORK")
    arrow:SetSize(16, 16)
    arrow:SetPoint("RIGHT", -8, 0)
    arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")

    local function paint(hover)
        local dis = disabledFn and disabledFn() or false
        if hover and not dis then
            btn:SetBackdropColor(0.15, 0.15, 0.15, 0.9)
            btn:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
        else
            btn:SetBackdropColor(0.1, 0.1, 0.1, 0.8)
            btn:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
        end
        btn:SetAlpha(dis and 0.5 or 1)
        lbl:SetAlpha(dis and 0.5 or 1)
    end

    local function refresh()
        local cur = getFn and getFn()
        local shown = options[1] and options[1].text or ""
        for _, o in ipairs(options) do
            if o.value == cur then shown = o.text break end
        end
        txt:SetText(shown)
        paint(false)
    end

    local menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetFrameLevel(1000)
    menu:SetBackdrop(DROP_BACKDROP)
    menu:SetBackdropColor(0.1, 0.1, 0.1, 0.95)
    menu:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
    menu:SetSize(W, math.min(#options * ITEM_H + 8, 200))
    menu:Hide()

    local sf = CreateFrame("ScrollFrame", nil, menu, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 4, -4)
    sf:SetPoint("BOTTOMRIGHT", -24, 4)
    local list = CreateFrame("Frame", nil, sf)
    list:SetSize(W - 28, #options * ITEM_H)
    sf:SetScrollChild(list)

    local closer = CreateFrame("Frame", nil, UIParent)
    closer:SetAllPoints()
    closer:EnableMouse(true)
    closer:SetFrameStrata("FULLSCREEN_DIALOG")
    closer:SetFrameLevel(999)
    closer:Hide()
    local function close() menu:Hide(); closer:Hide() end
    closer:SetScript("OnMouseDown", close)

    local ticks = {}
    for i, o in ipairs(options) do
        local it = CreateFrame("Button", nil, list)
        it:SetSize(W - 28, ITEM_H)
        it:SetPoint("TOPLEFT", 0, -(i - 1) * ITEM_H)
        local hl = it:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(0.2, 0.2, 0.2, 0.5)

        local tick = it:CreateTexture(nil, "ARTWORK")
        tick:SetSize(16, 16)
        tick:SetPoint("RIGHT", -4, 0)
        tick:SetTexture("Interface\\Common\\Indicator-Yellow")
        ticks[i] = tick

        local fs = it:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fs:SetPoint("LEFT", 8, 0)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        fs:SetText(o.text)

        if o.tex then -- little sample of the texture
            local sample = it:CreateTexture(nil, "ARTWORK")
            sample:SetTexture(o.tex)
            sample:SetVertexColor(0.18, 0.55, 0.18)
            sample:SetPoint("TOPRIGHT", tick, "TOPLEFT", -6, -1)
            sample:SetPoint("BOTTOMRIGHT", tick, "BOTTOMLEFT", -6, 1)
            sample:SetWidth(70)
            fs:SetPoint("RIGHT", sample, "LEFT", -6, 0)
        else
            fs:SetPoint("RIGHT", tick, "LEFT", -4, 0)
        end

        it:SetScript("OnClick", function()
            close()
            if TooltipDB and setFn then setFn(o.value) end
            -- re-show the page so widgets gated on this value update
            local page = self.parent
            if page:IsShown() then page:Hide(); page:Show() end
        end)
    end

    btn:SetScript("OnClick", function()
        if disabledFn and disabledFn() then return end
        if menu:IsShown() then close() return end
        local cur = getFn and getFn()
        for i, o in ipairs(options) do ticks[i]:SetShown(o.value == cur) end
        menu:ClearAllPoints()
        menu:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -2)
        menu:Show()
        closer:Show()
    end)

    block:SetScript("OnShow", refresh)
    block:SetScript("OnHide", close)
    refresh()

    AddTip(block, tip)
    local showTip = block:GetScript("OnEnter")
    btn:SetScript("OnEnter", function() paint(true); if showTip then showTip(btn) end end)
    btn:SetScript("OnLeave", function() paint(false); GameTooltip:Hide() end)

    self:Advance(54)
    return block
end

-- Color swatch (unchanged behavior, restyled)
function Layout:ColorSwatch(label, getRGBA, setRGBA, disabledFn, tip)
    setRGBA = WrapSetter(setRGBA)
    local ROW_H = 30
    local row = CreateFrame("Frame", nil, self.parent)
    row:SetPoint("TOPLEFT",  self.parent, "TOPLEFT",  10, self.y)
    row:SetPoint("TOPRIGHT", self.parent, "TOPRIGHT", -10, self.y)
    row:SetHeight(ROW_H)

    -- swatch as in ChatterNatter
    local swatch = CreateFrame("Button", nil, row, "BackdropTemplate")
    swatch:SetSize(20, 20); swatch:SetPoint("LEFT", 2, 0)
    swatch:SetBackdrop(BOX_BACKDROP)
    swatch:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)

    local lbl = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    lbl:SetPoint("LEFT", swatch, "RIGHT", 8, 0)
    lbl:SetText(label)

    local function readColor()
        if getRGBA then return getRGBA() end; return 0, 0, 0, 1
    end
    local function refreshSwatch()
        local r, g, b = readColor(); swatch:SetBackdropColor(r, g, b, 1)
    end
    swatch:SetScript("OnShow", function()
        refreshSwatch()
        local dis = disabledFn and disabledFn() or false
        if dis then swatch:Disable() else swatch:Enable() end
    end)
    swatch:SetScript("OnClick", function()
        local r, g, b, a = readColor()
        if ColorPickerFrame.SetupColorPickerAndShow then
            ColorPickerFrame:SetupColorPickerAndShow({
                r=r, g=g, b=b, hasOpacity=true, opacity=1-a,
                swatchFunc  = function()
                    local nr,ng,nb = ColorPickerFrame:GetColorRGB()
                    local na = 1 - ColorPickerFrame:GetColorAlpha()
                    if setRGBA then setRGBA(nr,ng,nb,na) end; swatch:SetBackdropColor(nr,ng,nb,1)
                end,
                opacityFunc = function()
                    local nr,ng,nb = ColorPickerFrame:GetColorRGB()
                    local na = 1 - ColorPickerFrame:GetColorAlpha()
                    if setRGBA then setRGBA(nr,ng,nb,na) end
                end,
                cancelFunc  = function()
                    if setRGBA then setRGBA(r,g,b,a) end; swatch:SetBackdropColor(r,g,b,1)
                end,
            })
        else
            ColorPickerFrame:SetColorRGB(r,g,b)
            ColorPickerFrame.hasOpacity=true; ColorPickerFrame.opacity=1-a
            ColorPickerFrame.func=function()
                local nr,ng,nb=ColorPickerFrame:GetColorRGB()
                local na=1-OpacitySliderFrame:GetValue()
                if setRGBA then setRGBA(nr,ng,nb,na) end; swatch:SetBackdropColor(nr,ng,nb,1)
            end
            ColorPickerFrame.opacityFunc=ColorPickerFrame.func
            ColorPickerFrame.cancelFunc=function()
                if setRGBA then setRGBA(r,g,b,a) end; swatch:SetBackdropColor(r,g,b,1)
            end
            ColorPickerFrame:Show()
        end
    end)
    refreshSwatch()
    AddTip(row, tip)
    self:Advance(ROW_H)
    return row
end

-- Page builders
local function enabled() return TooltipDB and TooltipDB.enabled end
local FONT_BASE = "Interface\\AddOns\\Tooltip\\Media\\fonts\\"

local Pages = {}

Pages.general = function(layout)
    layout:Header("General")
    layout:Toggle("Enable Tooltip",
        function() return TooltipDB and TooltipDB.enabled end,
        function(v)
            if TooltipDB then
                TooltipDB.enabled = v
                -- puts blizz's fonts back when turned off
                ET.FontManager:EnsureFontsCreated()
            end
        end,
        nil,
        "Master on/off switch for the entire addon.")
    layout:Slider("Tooltip Scale", 0.5, 2.0, 0.05,
        function() return TooltipDB and TooltipDB.scale or 1.0 end,
        function(v) if TooltipDB then TooltipDB.scale = v end end,
        function() return not enabled() end,
        "Scales the entire tooltip up or down. 1.0 is default WoW size.")
    layout:Toggle("Hide Tooltips in Combat",
        function() return TooltipDB and TooltipDB.hideInCombat end,
        function(v) if TooltipDB then TooltipDB.hideInCombat = v end end,
        function() return not enabled() end,
        "Suppresses enhanced tooltip processing during combat to reduce visual clutter in fights.")
    layout:Toggle("Hide Instantly",
        function() return TooltipDB and TooltipDB.instantHide ~= false end,
        function(v) if TooltipDB then TooltipDB.instantHide = v end end,
        function() return not enabled() end,
        "Hides the tooltip as soon as your mouse leaves a player, NPC, object or UI element.\n\nTurn off to use Hide Delay instead.")
    layout:Slider("Hide Delay", 0, 1.0, 0.1,
        function() return TooltipDB and TooltipDB.hideDelay or 0 end,
        function(v) if TooltipDB then TooltipDB.hideDelay = v end end,
        function() return not enabled() or (TooltipDB and TooltipDB.instantHide ~= false) end,
        "Seconds the tooltip stays after your mouse leaves, before it hides.\n\n0 = WoW's default linger and fade.\n\nOnly used when Hide Instantly is off.")
end

-- True when the main position or the World Tooltips override uses this mode
local function UsesMode(mode)
    if not TooltipDB then return false end
    return (TooltipDB.anchoring or "default") == mode or TooltipDB.worldAnchoring == mode
end

Pages.preview = function(layout)
    layout:Header("Preview")
    layout:Toggle("Show Live Preview",
        function() return ET.Preview and ET.Preview.IsEnabled() end,
        function(v)
            if ET.Preview then ET.Preview.SetEnabled(v) end
        end,
        nil,
        "Shows a sample tooltip beside this window using your current settings, so you can see styling and content changes as you make them.\n\nIn Fixed Position mode a gold crosshair marks the screen anchor your real tooltip uses.\n\nRemembered between sessions; hides when you close this window.")
end

Pages.positioning = function(layout)
    layout:Header("Positioning")
    layout:Dropdown("Tooltip Position",
        {
            { value = "default", text = "Default (WoW)"  },
            { value = "mouse",   text = "Follow Mouse"   },
            { value = "smart",   text = "Smart"          },
            { value = "fixed",   text = "Fixed Position" },
        },
        function() return TooltipDB and TooltipDB.anchoring or "default" end,
        function(v) if TooltipDB then TooltipDB.anchoring = v end end,
        function() return not enabled() end,
        "Default: WoW places it automatically.\nFollow Mouse: tracks your cursor.\nSmart: avoids screen edges.\nFixed: locked to the anchor point below.")
    layout:Dropdown("World Tooltips",
        {
            { value = "same",    text = "Same as Above"  },
            { value = "default", text = "Default (WoW)"  },
            { value = "mouse",   text = "Follow Mouse"   },
            { value = "fixed",   text = "Fixed Position" },
        },
        function() return TooltipDB and TooltipDB.worldAnchoring or "same" end,
        function(v) if TooltipDB then TooltipDB.worldAnchoring = v end end,
        function() return not enabled() end,
        "Where tooltips go for NPCs, players and objects you mouse over in the game world (not unit frames, action bars or bags).\n\nSame as Above: use Tooltip Position.\nFixed Position: use the anchor point and offsets below.\n\nExample: Smart for everything else, with NPC tooltips in a fixed spot.")
    layout:Dropdown("Cursor Side",
        {
            { value = "RIGHT",       text = "Right of Cursor"  },
            { value = "LEFT",        text = "Left of Cursor"   },
            { value = "TOP",         text = "Above Cursor"     },
            { value = "BOTTOM",      text = "Below Cursor"     },
            { value = "TOPRIGHT",    text = "Above Right"      },
            { value = "BOTTOMRIGHT", text = "Below Right"      },
            { value = "TOPLEFT",     text = "Above Left"       },
            { value = "BOTTOMLEFT",  text = "Below Left"       },
            { value = "cursor",      text = "On Cursor (WoW)"  },
        },
        function() return TooltipDB and TooltipDB.cursorSide or "RIGHT" end,
        function(v) if TooltipDB then TooltipDB.cursorSide = v end end,
        function() return not enabled() or not UsesMode("mouse") end,
        "Which side of the cursor the tooltip sits on when Position is set to Follow Mouse, so it doesn't cover what you're hovering. It flips to the other side near screen edges.\n\nOn Cursor uses WoW's standard cursor anchor.")
    layout:Slider("Cursor Gap", 0, 100, 1,
        function() return TooltipDB and TooltipDB.cursorGap or 20 end,
        function(v) if TooltipDB then TooltipDB.cursorGap = v end end,
        function() return not enabled() or not UsesMode("mouse")
            or (TooltipDB and TooltipDB.cursorSide == "cursor") end,
        "Distance in pixels between the cursor and the tooltip. Increase it if you use a large cursor.")
    layout:Dropdown("Fixed Anchor Point",
        {
            { value = "TOPLEFT",     text = "Top Left"     },
            { value = "TOP",         text = "Top"          },
            { value = "TOPRIGHT",    text = "Top Right"    },
            { value = "LEFT",        text = "Left"         },
            { value = "CENTER",      text = "Center"       },
            { value = "RIGHT",       text = "Right"        },
            { value = "BOTTOMLEFT",  text = "Bottom Left"  },
            { value = "BOTTOM",      text = "Bottom"       },
            { value = "BOTTOMRIGHT", text = "Bottom Right" },
        },
        function() return TooltipDB and TooltipDB.fixedAnchorPoint or "BOTTOMRIGHT" end,
        function(v) if TooltipDB then TooltipDB.fixedAnchorPoint = v end end,
        function() return not enabled() or not UsesMode("fixed") end,
        "Which screen corner or edge the tooltip snaps to when Position is set to Fixed.")
    layout:Button("Drag to Position", "Move Tooltip",
        function()
            if not ET.TooltipAnchoring then return end
            if not UsesMode("fixed") then
                TooltipDB.anchoring = "fixed"
                if ET.ConfigManager.ClearCache then ET.ConfigManager.ClearCache() end
            end
            ET.TooltipAnchoring:ToggleMover()
        end,
        function() return not enabled() end,
        "Shows a box where your tooltip will appear. Drag it anywhere on screen; the anchor point and offsets below update to match.\n\nRight-click the box or press this button again when you're done.\n\nSwitches Tooltip Position to Fixed if it isn't already. Also: /tooltip move")
    layout:Slider("X Offset", -800, 800, 1,
        function() return TooltipDB and TooltipDB.fixedAnchorX or -50 end,
        function(v) if TooltipDB then TooltipDB.fixedAnchorX = v end end,
        function() return not enabled() or not UsesMode("fixed") end,
        "Horizontal pixel offset from the anchor. Negative = left, positive = right.")
    layout:Slider("Y Offset", -800, 800, 1,
        function() return TooltipDB and TooltipDB.fixedAnchorY or 100 end,
        function(v) if TooltipDB then TooltipDB.fixedAnchorY = v end end,
        function() return not enabled() or not UsesMode("fixed") end,
        "Vertical pixel offset from the anchor. Negative = down, positive = up.")
end

Pages.exclude = function(layout)
    layout:Header("Don't Move Tooltips From These Addons")
    local presets = ET.TooltipAnchoring and ET.TooltipAnchoring.EXCLUDE_PRESETS or {}
    for _, preset in ipairs(presets) do
        layout:Toggle(preset.label,
            function() return TooltipDB and TooltipDB[preset.key] end,
            function(v) if TooltipDB then TooltipDB[preset.key] = v end end,
            function() return not enabled() or (TooltipDB and (TooltipDB.anchoring or "default") == "default") end,
            "Leaves tooltips shown by " .. preset.label .. " where that addon places them, instead of applying your Tooltip Position. Use this if its tooltips jump around or conflict with the addon's own positioning.\n\nStyling and fonts still apply.")
    end
end

-- Which game versions an option works on. Options that can't work on the
-- running client are greyed out with a short note instead of silently doing nothing.
local compat = ET.compat or {}
local NOT_HERE = {
    retail = not compat.isRetail and "Retail only" or nil,
    spec   = not (compat.hasSpec or compat.isForever) and "Needs specializations (Cataclysm Classic and later)" or nil,
    modern  = not compat.modernEngine and "Retail and Forever only" or nil,
    classic = compat.isRetail    and "Classic and Forever only (Retail has no resistances)" or nil,
}
local NOT_HERE_TAG = { retail = "Retail only", modern = "Retail & Forever only", classic = "Classic & Forever only" }

-- "Show X" toggle. Newer settings are show* keys where nil counts as on;
-- older ones are stored as hide* keys, so their value is inverted here.
-- `requires` is a NOT_HERE key; when that feature is missing the toggle is greyed out.
local function LineToggle(layout, label, key, tip, isHideKey, requires)
    local unavailable = requires and NOT_HERE[requires]
    if unavailable then
        label = label .. " |cff888888(" .. (NOT_HERE_TAG[requires] or "Not in this version") .. ")|r"
        tip = (tip or "") .. "\n\n|cffff6666Not available in this version of WoW: " .. unavailable .. ".|r"
    end
    layout:Toggle(label,
        function()
            if not TooltipDB then return true end
            if isHideKey then return not TooltipDB[key] end
            return TooltipDB[key] ~= false
        end,
        function(v)
            if not TooltipDB then return end
            if isHideKey then TooltipDB[key] = not v else TooltipDB[key] = v end
        end,
        function() return unavailable or not enabled() end,
        tip)
end

Pages.inspect = function(layout)
    layout:Header("Inspection")
    layout:Toggle("Enable Inspect",
        function() return TooltipDB and TooltipDB.enableInspect end,
        function(v) if TooltipDB then TooltipDB.enableInspect = v end end,
        function() return not enabled() end,
        "Sends inspect requests to nearby players to retrieve their spec and item level. Disable to avoid sending any inspect traffic.")
end

Pages.names = function(layout)
    layout:Header("Player Name")
    LineToggle(layout, "Show Class Icon", "showClassIcon",
        "Adds a small class icon next to the player's name.")
    LineToggle(layout, "Show Title", "showTitle",
        "Shows the player's title in their name, e.g. 'the Patient'.")
    LineToggle(layout, "Show Realm", "showRealm",
        "Shows the realm after the name for players from other realms, e.g. '-Silvermoon'.")
end

Pages.playerlines = function(layout)
    layout:Header("Player Lines")
    LineToggle(layout, "Show Guild", "hideGuildLine",
        "Shows the player's guild name. Turning this off also hides the Guild Rank line.", true)
    LineToggle(layout, "Show Level & Race", "showLevelLine",
        "Shows Blizzard's 'Level 60 Night Elf Druid' line.")
    LineToggle(layout, "Show Spec & Class Line", "hideSpecializationAndClassText",
        "Shows Blizzard's 'Restoration Druid' line. On Forever this line shows a spec even though vanilla talents have none, so you may want it off.", true, "modern")
    LineToggle(layout, "Show Faction", "hideFactionLine",
        "Shows the Alliance / Horde line.", true)
    LineToggle(layout, "Show PvP", "hidePvpText",
        "Shows the PvP line when a unit is flagged.", true)
    LineToggle(layout, "Show Right-Click Hint", "hideRightClickText",
        "Shows the 'Right-click for more options' hint Blizzard adds to some tooltips.", true)
end

Pages.extrainfo = function(layout)
    layout:Header("Extra Info")
    LineToggle(layout, "Show Guild Rank", "showGuildRank",
        "Adds the player's guild rank below their guild name.")
    LineToggle(layout, "Show Target", "showTarget",
        "Shows what the hovered unit is currently targeting.")
    LineToggle(layout, "Show Role", "showRoleIcon",
        "Shows a Tank, Healer, or DPS line when spec data is available.", nil, "spec")
    LineToggle(layout, "Show Specialization", "showSpec",
        "Shows the player's current spec (e.g. Restoration, Fury). Requires Inspect for other players.", nil, "spec")
    LineToggle(layout, "Show Power / Mana", "showPower",
        "Adds the unit's current and maximum power with a percentage. Shows whichever resource the unit actually uses: mana, rage, energy, focus and so on.")
end

Pages.npclines = function(layout)
    layout:Header("NPC Lines")
    LineToggle(layout, "Show NPC Subtitle", "showNPCTitle",
        "Shows the line under an NPC's name, such as '<Innkeeper>', or a pet's owner.")
    LineToggle(layout, "Show NPC Level & Type", "showNPCLevelLine",
        "Shows the 'Level 70 Beast (Elite)' line on NPCs and creatures.")
    LineToggle(layout, "Show NPC Faction", "showNPCFactionLine",
        "Shows the NPC's reputation faction, e.g. 'Valdrakken Accord'.")
end

Pages.barshow = function(layout)
    layout:Header("Visibility")
    LineToggle(layout, "Show Player Health Bar", "hideHealthBar",
        "Shows the health bar on player tooltips.", true)
    LineToggle(layout, "Show NPC Health Bar", "hideNPCHealthBar",
        "Shows the health bar on NPC and creature tooltips.", true)
end

Pages.barstyle = function(layout)
    layout:Header("Style")
    layout:Toggle("Extend Background Over Health Bar",
        function() return TooltipDB and TooltipDB.skinHealthBar end,
        function(v) if TooltipDB then TooltipDB.skinHealthBar = v end end,
        function() return not enabled() end,
        "Extends the tooltip background downward to visually enclose the health bar, making it appear as one unified element.")
    layout:Dropdown("Health Bar Texture", ET.TooltipStyling:BarTextureOptions(),
        function() return ET.TooltipStyling:CurrentBarTexture() end,
        function(v)
            if not TooltipDB then return end
            TooltipDB.healthBarTexture = v
            ET.TooltipStyling:ApplyBarTexture()
        end,
        function() return not enabled() end,
        "Texture for the tooltip health bar. Textures from SharedMedia are listed too if another addon provides them.")
end

Pages.playertips = function(layout)
    layout:Header("Player Tooltips")
    LineToggle(layout, "Show Item Level", "showIlvl",
        "Adds average equipped item level to player tooltips. Requires Inspect for other players.")
    LineToggle(layout, "Show Stats", "showStats",
        "Adds a secondary stats line. For yourself it shows your real percentages (including buffs). For other players it shows the total Crit / Haste / Mastery / Versatility rating on their gear, highest first, so you can see what they stack. Requires Inspect for other players.")
    LineToggle(layout, "Show Resistances", "showResists",
        "Adds a Resist line with Fire, Nature, Frost, Shadow and Arcane resistance (only schools above 0). For yourself it's your real total including buffs; for other players it's the resistance on their gear. Requires Inspect for other players.", nil, "classic")
end

Pages.itemtips = function(layout)
    layout:Header("Item Tooltips")
    LineToggle(layout, "Show Item Level vs Equipped", "showItemIlvlDiff",
        "On gear you could wear, shows how many item levels it is above or below what you have equipped in that slot. Rings, trinkets and one-hand weapons compare against your lower equipped piece.")
    LineToggle(layout, "Show Stat Comparison", "showItemStatDiff",
        "On gear you could wear, lists each stat it would gain or lose compared to your equipped item.")
    layout:Toggle("Only While Holding Shift",
        function() return TooltipDB and TooltipDB.itemStatDiffShiftOnly == true end,
        function(v) if TooltipDB then TooltipDB.itemStatDiffShiftOnly = v end end,
        function() return not enabled() or (TooltipDB and TooltipDB.showItemStatDiff == false) end,
        "Keeps item tooltips shorter: the stat comparison only appears while you hold Shift, with a reminder line otherwise.")
    if compat.isForever then
        LineToggle(layout, "Show What a Swap Does", "showUpgradeScore",
            "On gear you could wear, explains what swapping it in does for your character: mana regen (and how much of it continues while casting), max mana, attack power, spell damage, healing, hit against the raid cap, health and armour. Uses your actual talents and racials, e.g. Meditation, Bestial Discipline, Careful Aim, The Human Spirit.")
    else
        LineToggle(layout, "Show Upgrade / Downgrade %", "showUpgradeScore",
            "Scores gear with your current spec's stat weights (Ask Mr. Robot, via Pawn) and shows how much better or worse it is than what you have equipped. Weapon damage isn't included, and weights are a guide, not a sim.", nil, "modern")
    end
end

Pages.charsheet = function(layout)
    layout:Header("Character Sheet")
    LineToggle(layout, "Show True Stat Values", "showTrueStatValues",
        "Adds lines to the Crit, Haste, Mastery, Versatility, Leech, Avoidance and Speed tooltips on your character sheet: rating left after diminishing returns, effective %, Versatility damage/reduction split, rating per 1%, and rating to the next DR bracket.", nil, "modern")
end

Pages.background = function(layout)
    layout:Header("Background")
    layout:ColorSwatch("Background Color",
        function()
            local c = TooltipDB and TooltipDB.backgroundColor
            if not c then return 0,0,0,0.8 end
            return c.r or 0, c.g or 0, c.b or 0, c.a or 0.8
        end,
        function(r,g,b,a) if TooltipDB then TooltipDB.backgroundColor={r=r,g=g,b=b,a=a} end end,
        function() return not enabled() end,
        "Click to set the tooltip background color and alpha.")
    layout:Slider("Opacity", 0, 1, 0.05,
        function() return TooltipDB and TooltipDB.backgroundOpacity or 0.8 end,
        function(v) if TooltipDB then TooltipDB.backgroundOpacity = v end end,
        function() return not enabled() end,
        "Overall background transparency. 1.0 = fully opaque, 0 = invisible.")
    layout:Toggle("Fade Background",
        function() return TooltipDB and TooltipDB.backgroundFade end,
        function(v) if TooltipDB then TooltipDB.backgroundFade = v end end,
        function() return not enabled() end,
        "Applies a soft fade to background edges.")
    layout:Toggle("Reaction-Colored Background",
        function() return TooltipDB and TooltipDB.reactionColoredBackground end,
        function(v) if TooltipDB then TooltipDB.reactionColoredBackground = v end end,
        function() return not enabled() end,
        "Tints background green/yellow/red based on your reaction to the unit. Overrides the color setting.")
    layout:Toggle("Class-Colored Background",
        function() return TooltipDB and TooltipDB.classColoredBackground end,
        function(v) if TooltipDB then TooltipDB.classColoredBackground = v end end,
        function() return not enabled() end,
        "Tints the background with the hovered player's class color. Player tooltips only.")
end

Pages.border = function(layout)
    layout:Header("Border")
    layout:Dropdown("Border Style",
        {
            { value = "flat",    text = "Flat (Modern)"       },
            { value = "rounded", text = "Rounded (Blizzard)"  },
        },
        function() return TooltipDB and TooltipDB.borderStyle or "flat" end,
        function(v) if TooltipDB then TooltipDB.borderStyle = v end end,
        function() return not enabled() end,
        "Flat: sharp corners with an adjustable-width border.\nRounded: Blizzard's original tooltip edge with rounded corners. Border and background colors still apply.")
    layout:ColorSwatch("Border Color",
        function()
            local c = TooltipDB and TooltipDB.borderColor
            if not c then return 0.3,0.3,0.4,1 end
            return c.r or 0.3, c.g or 0.3, c.b or 0.4, c.a or 1
        end,
        function(r,g,b,a) if TooltipDB then TooltipDB.borderColor={r=r,g=g,b=b,a=a} end end,
        function() return not enabled() end,
        "Click to set the tooltip border color.")
    layout:Slider("Border Width", 1, 10, 1,
        function() return TooltipDB and TooltipDB.borderWidth or 2 end,
        function(v) if TooltipDB then TooltipDB.borderWidth = v end end,
        function() return not enabled() or (TooltipDB and TooltipDB.borderStyle == "rounded") end,
        "Thickness of the tooltip border in pixels. Flat border style only.")
    layout:Slider("Max Tooltip Width", 300, 900, 10,
        function() return TooltipDB and TooltipDB.maxTooltipWidth or 550 end,
        function(v) if TooltipDB then TooltipDB.maxTooltipWidth = v end end,
        function() return not enabled() end,
        "Maximum width before text wraps to the next line.")
    layout:Toggle("Class-Colored Border",
        function() return TooltipDB and TooltipDB.classColoredBorder end,
        function(v) if TooltipDB then TooltipDB.classColoredBorder = v end end,
        function() return not enabled() end,
        "Colors the border with the hovered player's class color. Player tooltips only.")
    layout:Toggle("Item-Quality Border",
        function() return TooltipDB and TooltipDB.itemQualityBorder end,
        function(v) if TooltipDB then TooltipDB.itemQualityBorder = v end end,
        function() return not enabled() end,
        "Colors item tooltip borders by item quality. Item tooltips only.")
end

Pages.textcolors = function(layout)
    layout:Header("Text Colors")
    layout:Toggle("Reaction-Colored Text",
        function() return TooltipDB and TooltipDB.useReactionColoring end,
        function(v) if TooltipDB then TooltipDB.useReactionColoring = v end end,
        function() return not enabled() end,
        "Colors tooltip text green/yellow/red based on your reaction to the unit.")
    layout:Toggle("Custom Class Colors",
        function() return TooltipDB and TooltipDB.enableCustomClassColors end,
        function(v) if TooltipDB then TooltipDB.enableCustomClassColors = v end end,
        function() return not enabled() end,
        "Uses the addon's class color definitions instead of Blizzard defaults.")
end

Pages.fonts = function(layout)
    layout:Header("Fonts")
    layout:Dropdown("Font Family",
        {
            { value = FONT_BASE.."BarlowCondensed-Bold.otf", text = "Barlow Condensed Bold (Default)" },
            { value = FONT_BASE.."Montserrat-Regular.ttf",   text = "Montserrat"                      },
            { value = FONT_BASE.."OpenSans-Regular.ttf",     text = "Open Sans"                       },
            { value = FONT_BASE.."Roboto-Regular.ttf",       text = "Roboto"                          },
            { value = "Fonts\\FRIZQT__.TTF",                 text = "Friz Quadrata (WoW Default)"     },
            { value = "Fonts\\ARIALN.TTF",                   text = "Arial Narrow"                    },
            { value = "Fonts\\MORPHEUS.TTF",                 text = "Morpheus"                        },
        },
        function() return TooltipDB and TooltipDB.fontFamily or (FONT_BASE.."BarlowCondensed-Bold.otf") end,
        function(v)
            if TooltipDB then
                TooltipDB.fontFamily = v
                if ET.FontManager then ET.FontManager.fontsInitialized = false end
            end
        end,
        function() return not enabled() end,
        "Font used for all tooltip text. Takes effect on the next tooltip you hover.")
    layout:Slider("Title Size", 8, 20, 1,
        function() return TooltipDB and TooltipDB.titleFontSize or 14 end,
        function(v) if TooltipDB then TooltipDB.titleFontSize=v; if ET.FontManager then ET.FontManager.fontsInitialized=false end end end,
        function() return not enabled() end,
        "Size for the first tooltip line — usually the unit or item name.")
    layout:Slider("Info Size", 8, 18, 1,
        function() return TooltipDB and TooltipDB.infoFontSize or 12 end,
        function(v) if TooltipDB then TooltipDB.infoFontSize=v; if ET.FontManager then ET.FontManager.fontsInitialized=false end end end,
        function() return not enabled() end,
        "Size for general info lines such as spec, item level, and target.")
    layout:Slider("Header Size", 8, 18, 1,
        function() return TooltipDB and TooltipDB.headerFontSize or 13 end,
        function(v) if TooltipDB then TooltipDB.headerFontSize=v; if ET.FontManager then ET.FontManager.fontsInitialized=false end end end,
        function() return not enabled() end,
        "Size for secondary heading lines (typically level and class, lines 2-3).")
    layout:Slider("Description Size", 8, 16, 1,
        function() return TooltipDB and TooltipDB.descriptionFontSize or 11 end,
        function(v) if TooltipDB then TooltipDB.descriptionFontSize=v; if ET.FontManager then ET.FontManager.fontsInitialized=false end end end,
        function() return not enabled() end,
        "Size for right-side text and description lines such as guild rank and stats.")
end

-- Overview: the front page. Every feature and whether it's on, grouped like
-- the sidebar. Each line opens the page where it's set. Built fresh each
-- time the page is shown, so it's never stale.
local RebuildPage  -- defined below; overview rows use it to jump to a page

local function DB(key) return TooltipDB and TooltipDB[key] end
local function On(key) return function() return DB(key) and true or false end end
-- Newer "show" keys count nil as on
local function Shown(key) return function() return DB(key) ~= false end end
-- Older keys are stored as "hide"
local function NotHidden(key) return function() return not DB(key) end end

local POSITION_TEXT = { default = "Default", mouse = "Follow mouse", smart = "Smart", fixed = "Fixed" }
local FONT_TEXT = {
    ["BarlowCondensed-Bold.otf"] = "Barlow Condensed", ["Montserrat-Regular.ttf"] = "Montserrat",
    ["OpenSans-Regular.ttf"] = "Open Sans", ["Roboto-Regular.ttf"] = "Roboto",
    ["FRIZQT__.TTF"] = "Friz Quadrata", ["ARIALN.TTF"] = "Arial Narrow", ["MORPHEUS.TTF"] = "Morpheus",
}

-- Each row: label, page id, state function returning on (bool) and an
-- optional detail shown instead of On/Off. info = true rows are settings
-- rather than features and aren't counted. requires = a NOT_HERE key.
local OVERVIEW = {
    { title = "General", rows = {
        { "Tooltip enhancements", "general", On("enabled"), always = true },
        { "Scale", "general", function()
            local s = tonumber(DB("scale")) or 1
            return s ~= 1, string.format("%.2fx", s)
        end, info = true },
        { "Hide in combat",       "general", On("hideInCombat") },
        { "Hide instantly",       "general", Shown("instantHide") },
    } },
    { title = "Positioning", rows = {
        { "Tooltip position", "positioning", function()
            local m = DB("anchoring") or "default"
            return m ~= "default", POSITION_TEXT[m] or m
        end, info = true },
        { "World tooltips", "positioning", function()
            local m = DB("worldAnchoring") or "same"
            if m == "same" then return false, "Same as above" end
            return true, POSITION_TEXT[m] or m
        end, info = true },
        { "Live preview", "preview", function()
            return ET.Preview and ET.Preview.IsEnabled and ET.Preview.IsEnabled() and true or false
        end },
    } },
    { title = "Player Info", rows = {
        { "Inspect players",   "inspect", On("enableInspect") },
        { "Class icon",        "names", Shown("showClassIcon") },
        { "Title",             "names", Shown("showTitle") },
        { "Realm",             "names", Shown("showRealm") },
        { "Guild",             "playerlines", NotHidden("hideGuildLine") },
        { "Guild rank",        "extrainfo", Shown("showGuildRank") },
        { "Level & race",      "playerlines", Shown("showLevelLine") },
        { "Spec & class line", "playerlines", NotHidden("hideSpecializationAndClassText"), requires = "modern" },
        { "Target",            "extrainfo", Shown("showTarget") },
        { "Role",              "extrainfo", Shown("showRoleIcon"), requires = "spec" },
        { "Specialization",    "extrainfo", Shown("showSpec"), requires = "spec" },
        { "Power / mana",      "extrainfo", Shown("showPower") },
        { "NPC subtitle",      "npclines", Shown("showNPCTitle") },
        { "NPC level & type",  "npclines", Shown("showNPCLevelLine") },
        { "Player health bar", "barshow", NotHidden("hideHealthBar") },
        { "NPC health bar",    "barshow", NotHidden("hideNPCHealthBar") },
    } },
    { title = "Items & Stats", rows = {
        { "Player item level",    "playertips", Shown("showIlvl") },
        { "Player stats",         "playertips", Shown("showStats") },
        { "Resistances",          "playertips", Shown("showResists"), requires = "classic" },
        { "Item level vs equipped","itemtips", Shown("showItemIlvlDiff") },
        { "Stat comparison",      "itemtips", function()
            local on = DB("showItemStatDiff") ~= false
            return on, on and DB("itemStatDiffShiftOnly") == true and "With Shift" or nil
        end },
        { compat.isForever and "What a swap does" or "Upgrade %", "itemtips", Shown("showUpgradeScore"),
            requires = not compat.isForever and "modern" or nil },
        { "True stat values",     "charsheet", Shown("showTrueStatValues"), requires = "modern" },
    } },
    { title = "Appearance", rows = {
        { "Border style", "border", function()
            return true, DB("borderStyle") == "rounded" and "Rounded" or "Flat"
        end, info = true },
        { "Fade background",       "background", On("backgroundFade") },
        { "Reaction background",   "background", On("reactionColoredBackground") },
        { "Class background",      "background", On("classColoredBackground") },
        { "Class border",          "border", On("classColoredBorder") },
        { "Item-quality border",   "border", On("itemQualityBorder") },
        { "Health bar background", "barstyle", On("skinHealthBar") },
        { "Health bar texture", "barstyle", function()
            return true, ET.TooltipStyling:CurrentBarTexture()
        end, info = true },
    } },
    { title = "Text & Fonts", rows = {
        { "Font", "fonts", function()
            local path = DB("fontFamily") or ""
            local file = path:match("([^\\/]+)$") or path
            return true, FONT_TEXT[file] or file
        end, info = true },
        { "Reaction-coloured text", "textcolors", On("useReactionColoring") },
        { "Custom class colours",   "textcolors", On("enableCustomClassColors") },
    } },
}

Pages.overview = function(layout)
    local sc = layout.parent
    local ROW_H, HEADER_H, GROUP_GAP, COL_GAP = 18, 22, 10, 16

    local title = sc:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 10, -10)
    title:SetText("Overview")

    local summary = sc:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    summary:SetPoint("LEFT", title, "RIGHT", 12, 0)

    local hint = sc:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    hint:SetPoint("RIGHT", sc, "RIGHT", -10, 0)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(T.textDim[1], T.textDim[2], T.textDim[3])
    hint:SetText("|cff66dd77Green|r is on, |cff888888grey|r is off. Click any line to go to its settings.")

    local master = DB("enabled")
    local colW = math.floor((layout.w - 20 - COL_GAP) / 2)
    local colY = { -58, -58 }
    if not master then
        local warn = sc:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        warn:SetPoint("TOPLEFT", 10, -58)
        warn:SetPoint("RIGHT", sc, "RIGHT", -10, 0)
        warn:SetJustifyH("LEFT")
        warn:SetText("|cffff6060Tooltip is turned off, so none of these apply. Turn it on under General.|r")
        colY = { -80, -80 }
    end

    local onCount, total = 0, 0
    for _, group in ipairs(OVERVIEW) do
        local col = (colY[1] >= colY[2]) and 1 or 2
        local x = 10 + (col - 1) * (colW + COL_GAP)
        local y = colY[col]

        local header = sc:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        header:SetPoint("TOPLEFT", x, y)
        header:SetText(group.title)
        local line = Line(sc, T.accent[1], T.accent[2], T.accent[3], 0.25)
        line:SetPoint("TOPLEFT", x, y - 16)
        line:SetWidth(colW)
        y = y - HEADER_H

        for _, def in ipairs(group.rows) do
            local unavailable = def.requires and NOT_HERE[def.requires]
            local ok, on, detail = pcall(def[3])
            if not ok then on, detail = false, nil end
            if unavailable then on, detail = false, "n/a" end

            local row = CreateFrame("Button", nil, sc)
            row:SetSize(colW, ROW_H)
            row:SetPoint("TOPLEFT", x, y)
            local hl = row:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(); hl:SetColorTexture(T.rowHover[1], T.rowHover[2], T.rowHover[3], T.rowHover[4])

            local dot = row:CreateTexture(nil, "ARTWORK")
            dot:SetSize(8, 8); dot:SetPoint("LEFT", 4, 0)
            local label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            label:SetPoint("LEFT", dot, "RIGHT", 8, 0)
            label:SetText(def[1])
            local state = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            state:SetPoint("RIGHT", -4, 0)

            -- Everything reads as off while the addon itself is off
            local lit = on and (master or def.always)
            if lit then
                dot:SetColorTexture(T.on[1], T.on[2], T.on[3], 1)
                label:SetTextColor(0.95, 0.95, 0.95)
                state:SetText("|cff66dd77" .. (detail or "On") .. "|r")
            else
                dot:SetColorTexture(T.off[1], T.off[2], T.off[3], 1)
                label:SetTextColor(0.55, 0.55, 0.55)
                state:SetText(detail and ("|cff777777" .. detail .. "|r") or "|cff666666Off|r")
            end

            local page = def[2]
            row:SetScript("OnClick", function() RebuildPage(page) end)
            row:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(def[1], T.accent[1], T.accent[2], T.accent[3])
                if unavailable then
                    GameTooltip:AddLine("Not available in this version of WoW: " .. unavailable .. ".", 1, 0.4, 0.4, true)
                end
                GameTooltip:AddLine("Click to open its settings.", 0.8, 0.8, 0.8)
                GameTooltip:Show()
            end)
            row:SetScript("OnLeave", GameTooltip_Hide)

            if not def.info and not unavailable then
                total = total + 1
                if lit then onCount = onCount + 1 end
            end
            y = y - ROW_H
        end
        colY[col] = y - GROUP_GAP
    end
    summary:SetText(("|cff66dd77%d|r of %d features on"):format(onCount, total))
    layout.y = math.min(colY[1], colY[2])
end

-- Nav, laid out like ChatterNatter's: categories with their pages indented
-- under them. A category opens its first page.
local NAV = {
    { id = "overview",    label = "Overview" },
    { id = "general",     label = "General" },
    { label = "Positioning",   open = "positioning" },
    { id = "positioning", label = "Position",          sub = true },
    { id = "exclude",     label = "Addon Exceptions",  sub = true },
    { id = "preview",     label = "Live Preview",      sub = true },
    { label = "Player Info",   open = "inspect" },
    { id = "inspect",     label = "Inspection",        sub = true },
    { id = "names",       label = "Player Name",       sub = true },
    { id = "playerlines", label = "Player Lines",      sub = true },
    { id = "extrainfo",   label = "Extra Info",        sub = true },
    { id = "npclines",    label = "NPC Lines",         sub = true },
    { label = "Items & Stats", open = "playertips" },
    { id = "playertips",  label = "Player Tooltips",   sub = true },
    { id = "itemtips",    label = "Item Tooltips",     sub = true },
    { id = "charsheet",   label = "Character Sheet",   sub = true },
    { label = "Health Bars",   open = "barshow" },
    { id = "barshow",     label = "Visibility",        sub = true },
    { id = "barstyle",    label = "Style",             sub = true },
    { label = "Appearance",    open = "background" },
    { id = "background",  label = "Background",        sub = true },
    { id = "border",      label = "Border",            sub = true },
    { label = "Text & Fonts",  open = "textcolors" },
    { id = "textcolors",  label = "Text Colors",       sub = true },
    { id = "fonts",       label = "Fonts",             sub = true },
}

-- Window
local configFrame     = nil
local rightPaneScroll = nil
local rightPaneChild  = nil
local sidebarButtons  = {}
local currentPageId   = nil

local FRAME_W, FRAME_H = 800, 600
local TITLE_H          = 40
local SIDEBAR_X, SIDEBAR_W = 10, 190
local CONTENT_X        = SIDEBAR_X + SIDEBAR_W + 10

-- Paint the sidebar like ChatterNatter's: the open page gets a gold edge,
-- gold text and a solid gold accent bar.
local function PaintSidebar()
    for _, b in ipairs(sidebarButtons) do
        if b.pageId and b.pageId == currentPageId then
            b:SetBackdropColor(0.2, 0.2, 0.2, 1)
            b:SetBackdropBorderColor(T.accent[1], T.accent[2], T.accent[3], 1)
            b.labelFs:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
            if b.accentBar then b.accentBar:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 1) end
        elseif b.isSub then
            b:SetBackdropColor(0.12, 0.12, 0.12, 0.7)
            b:SetBackdropBorderColor(0.25, 0.25, 0.25, 0.6)
            b.labelFs:SetTextColor(0.7, 0.7, 0.7)
        else
            b:SetBackdropColor(0.15, 0.15, 0.15, 0.8)
            b:SetBackdropBorderColor(0.35, 0.35, 0.35, 0.8)
            b.labelFs:SetTextColor(0.9, 0.9, 0.9)
            b.accentBar:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 0.4)
        end
    end
end

RebuildPage = function(pageId)
    if not rightPaneScroll then return end
    currentPageId = pageId

    -- Hide old child; SetParent(nil) is not valid in WoW and crashes
    if rightPaneChild then
        rightPaneChild:Hide()
        rightPaneChild:SetAllPoints(rightPaneScroll)  -- detach anchors safely
        rightPaneChild = nil
    end
    rightPaneChild = CreateFrame("Frame", nil, rightPaneScroll)
    -- GetWidth may return 0 before layout pass; use configFrame width as fallback
    local sw = rightPaneScroll:GetWidth()
    if not sw or sw < 10 then
        sw = (configFrame and configFrame:GetWidth() or FRAME_W) - CONTENT_X - 10 - 26
    end
    local w = math.max(sw - 6, 300)
    rightPaneChild:SetWidth(w)
    rightPaneChild:SetHeight(400)
    rightPaneScroll:SetScrollChild(rightPaneChild)
    rightPaneScroll:SetVerticalScroll(0)
    rightPaneChild:Show()

    PaintSidebar()

    local layout = NewLayout(rightPaneChild, w)
    local ok, err = pcall(function()
        local fn = Pages[pageId]
        if fn then fn(layout) end
    end)
    if not ok then
        print("|cffff4444Tooltip|r config error ["..tostring(pageId).."]: "..tostring(err))
    end

    rightPaneChild:SetHeight(math.max(layout:TotalHeight(), 200))
    rightPaneScroll:UpdateScrollChildRect()
end

local function EnsureConfigFrame()
    if configFrame then return end

    -- Main frame: dark bordered panel with a soft vertical gradient
    configFrame = CreateFrame("Frame", "TooltipAddonConfigFrame", UIParent, "BackdropTemplate")
    configFrame:SetSize(FRAME_W, FRAME_H)
    configFrame:SetPoint("CENTER")
    configFrame:SetFrameStrata("DIALOG")
    configFrame:SetFrameLevel(100)
    configFrame:SetMovable(true)
    configFrame:EnableMouse(true)
    configFrame:SetClampedToScreen(true)
    configFrame:SetBackdrop(PANEL_BACKDROP)
    configFrame:SetBackdropColor(T.bg[1], T.bg[2], T.bg[3], T.bg[4])
    configFrame:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
    configFrame:SetScript("OnMouseDown", function(self, button)
        if button == "LeftButton" then self:StartMoving() end
    end)
    configFrame:SetScript("OnMouseUp", function(self) self:StopMovingOrSizing() end)
    -- Never leave the preview stranded on screen once the options are gone
    configFrame:SetScript("OnHide", function(self)
        self:StopMovingOrSizing()
        if ET.Preview and ET.Preview.Hide then ET.Preview.Hide() end
    end)
    configFrame:Hide()
    -- Escape closes it
    if UISpecialFrames then tinsert(UISpecialFrames, "TooltipAddonConfigFrame") end

    local gradient = configFrame:CreateTexture(nil, "BACKGROUND")
    gradient:SetPoint("TOPLEFT", 4, -4)
    gradient:SetPoint("BOTTOMRIGHT", -4, 4)
    -- Same gradient as ChatterNatter; older clients without the colour-object
    -- form of SetGradient get a flat colour instead.
    local ok = CreateColor and pcall(gradient.SetGradient, gradient, "VERTICAL",
        CreateColor(0.1, 0.1, 0.15, 1), CreateColor(0.05, 0.05, 0.1, 1))
    if not ok then gradient:SetColorTexture(0.07, 0.07, 0.12, 1) end

    -- Title bar
    local titleBg = configFrame:CreateTexture(nil, "ARTWORK")
    titleBg:SetPoint("TOPLEFT", 4, -4)
    titleBg:SetPoint("TOPRIGHT", -4, -4)
    titleBg:SetHeight(TITLE_H)
    titleBg:SetColorTexture(0.15, 0.15, 0.15, 0.8)

    local titleRule = configFrame:CreateTexture(nil, "ARTWORK")
    titleRule:SetPoint("TOPLEFT", titleBg, "BOTTOMLEFT", 0, 0)
    titleRule:SetPoint("TOPRIGHT", titleBg, "BOTTOMRIGHT", 0, 0)
    titleRule:SetHeight(1)
    titleRule:SetColorTexture(0.5, 0.5, 0.5, 0.5)

    local titleText = configFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    titleText:SetPoint("LEFT", titleBg, "LEFT", 16, 0)
    titleText:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
    titleText:SetText("Tooltip")

    local verText = configFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    verText:SetPoint("RIGHT", titleBg, "RIGHT", -30, 0)
    verText:SetTextColor(0.6, 0.6, 0.6)
    verText:SetText("v" .. (ET.VERSION or "unknown"))

    local closeBtn = CreateFrame("Button", nil, configFrame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", -4, -4)
    closeBtn:SetScript("OnClick", function() configFrame:Hide() end)

    -- Sidebar: bordered box down the left
    local sidebar = CreateFrame("Frame", nil, configFrame, "BackdropTemplate")
    sidebar:SetPoint("TOPLEFT",    configFrame, "TOPLEFT",    SIDEBAR_X, -(TITLE_H + 10))
    sidebar:SetPoint("BOTTOMLEFT", configFrame, "BOTTOMLEFT", SIDEBAR_X, 10)
    sidebar:SetWidth(SIDEBAR_W)
    sidebar:SetBackdrop(BOX_BACKDROP)
    sidebar:SetBackdropColor(T.sidebar[1], T.sidebar[2], T.sidebar[3], T.sidebar[4])
    sidebar:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)

    -- scrolls like ChatterNatter's, the list is taller than the window
    local navScroll = CreateFrame("ScrollFrame", nil, sidebar, "UIPanelScrollFrameTemplate")
    navScroll:SetPoint("TOPLEFT", 4, -4)
    navScroll:SetPoint("BOTTOMRIGHT", -20, 4)
    local nav = CreateFrame("Frame", nil, navScroll)
    nav:SetWidth(SIDEBAR_W - 24)
    navScroll:SetScrollChild(nav)

    sidebarButtons = {}
    local CAT_H, SUB_H, SPACING, INDENT = 34, 28, 2, 14
    local btnY = -4
    for _, entry in ipairs(NAV) do
        local h = entry.sub and SUB_H or CAT_H
        local x = entry.sub and 4 + INDENT or 4
        local b = CreateFrame("Button", nil, nav, "BackdropTemplate")
        b:SetSize(SIDEBAR_W - 32 - x, h)
        b:SetPoint("TOPLEFT", nav, "TOPLEFT", x, btnY)
        b:SetBackdrop(BUTTON_BACKDROP)
        b.pageId = entry.id
        b.isSub = entry.sub

        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(); hl:SetColorTexture(0.3, 0.3, 0.3, 0.3)

        if not entry.sub then
            local accent = b:CreateTexture(nil, "ARTWORK")
            accent:SetSize(3, h - 6)
            accent:SetPoint("LEFT", b, "LEFT", 2, 0)
            b.accentBar = accent
        end

        local labelFs = b:CreateFontString(nil, "OVERLAY", entry.sub and "GameFontNormalSmall" or "GameFontNormal")
        labelFs:SetPoint("LEFT", b, "LEFT", 10, 0)
        labelFs:SetPoint("RIGHT", b, "RIGHT", -4, 0)
        labelFs:SetJustifyH("LEFT")
        labelFs:SetWordWrap(false)
        labelFs:SetText(entry.label)
        b.labelFs = labelFs

        local page = entry.id or entry.open
        b:SetScript("OnClick", function() RebuildPage(page) end)
        sidebarButtons[#sidebarButtons + 1] = b
        btnY = btnY - (h + SPACING)
    end
    nav:SetHeight(-btnY + 4)
    PaintSidebar()

    -- Content: scroll pane to the right of the sidebar
    rightPaneScroll = CreateFrame("ScrollFrame", nil, configFrame, "UIPanelScrollFrameTemplate")
    rightPaneScroll:SetPoint("TOPLEFT",     configFrame, "TOPLEFT",     CONTENT_X, -(TITLE_H + 10))
    rightPaneScroll:SetPoint("BOTTOMRIGHT", configFrame, "BOTTOMRIGHT", -32,       10)
end

-- Interface Options launcher (retail 10+)
local function RegisterInterfaceOptionsLauncher()
    if not Settings or not Settings.RegisterCanvasLayoutCategory then return end

    -- Same layout as ChatterNatter's launcher page
    local panel = CreateFrame("Frame")
    panel:SetSize(400, 100)

    local t = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    t:SetPoint("TOPLEFT", 16, -16)
    t:SetText("Tooltip")

    local desc = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    desc:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -8)
    desc:SetWidth(520)
    desc:SetJustifyH("LEFT")
    desc:SetText("Tooltip has its own settings window. You can also open it by typing /tooltip.")

    local btn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    btn:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -16)
    btn:SetSize(200, 26)
    btn:SetText("Open Tooltip Settings")
    btn:SetScript("OnClick", function()
        -- Close Blizzard's options first so our window isn't hidden behind it.
        local sp = _G.SettingsPanel or _G.InterfaceOptionsFrame
        if sp and sp:IsShown() then pcall(HideUIPanel, sp) end
        if _G.GameMenuFrame and _G.GameMenuFrame:IsShown() then pcall(HideUIPanel, _G.GameMenuFrame) end
        ConfigManager.OpenConfigDialog()
    end)

    local category = Settings.RegisterCanvasLayoutCategory(panel, "Tooltip")
    Settings.RegisterAddOnCategory(category)
end

-- Public API
function ConfigManager.Initialize()
    ET.UI        = ET.UI or {}
    ET.UI.Config = ET.UI.Config or {}
    RegisterInterfaceOptionsLauncher()
end

function ConfigManager.ClearCache()
    if configFrame and configFrame:IsShown() and currentPageId then
        RebuildPage(currentPageId)
    end
end

function ConfigManager.OpenConfigDialog()
    if not TooltipDB and ET and ET.db and ET.db.profile then
        TooltipDB = ET.db.profile
    end
    if not TooltipDB then return false end
    EnsureConfigFrame()
    configFrame:Show()
    RebuildPage(currentPageId or "overview")
    -- Preview is on by default whenever the options are open
    if ET.Preview and ET.Preview.SyncWithConfig then ET.Preview.SyncWithConfig() end
    return true
end

function ConfigManager.ShowPage(pageId)
    if configFrame and configFrame:IsShown() then
        RebuildPage(pageId or "overview")
    end
end

function ConfigManager.GetOptionsTable()        return { name="|cFFFFD100Tooltip|r", type="group", args={} } end
function ConfigManager.GetCachedOptionsTable()  return ConfigManager.GetOptionsTable() end
function ConfigManager.InitializeBlizzardOptions() RegisterInterfaceOptionsLauncher(); return true end

local function BindConfigManagerAPI(target)
    if not target or type(target) ~= "table" then return end
    if type(target.ConfigManager) ~= "table" then target.ConfigManager = {} end
    local d = target.ConfigManager
    d.Initialize              = ConfigManager.Initialize
    d.GetOptionsTable         = ConfigManager.GetOptionsTable
    d.GetCachedOptionsTable   = ConfigManager.GetCachedOptionsTable
    d.ClearCache              = ConfigManager.ClearCache
    d.OpenConfigDialog        = ConfigManager.OpenConfigDialog
    d.InitializeBlizzardOptions = ConfigManager.InitializeBlizzardOptions
    d.ShowPage                = ConfigManager.ShowPage
end

ET.UI.BindConfigManagerAPI = BindConfigManagerAPI
BindConfigManagerAPI(ET)
