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
    bgAlt      = { 0.15, 0.15, 0.15, 0.8  },
    sidebar    = { 0.10, 0.10, 0.10, 0.9  },
    accent     = { 1.00, 0.82, 0.00, 1    },  -- gold
    accentDim  = { 0.60, 0.49, 0.00, 1    },
    border     = { 0.30, 0.30, 0.30, 1    },
    text       = { 0.92, 0.92, 0.92, 1    },
    textDim    = { 0.70, 0.70, 0.70, 1    },
    textHead   = { 1.00, 0.82, 0.00, 1    },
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

local function Tex(frame, r, g, b, a)
    local t = frame:CreateTexture(nil, "BACKGROUND")
    t:SetAllPoints()
    t:SetColorTexture(r, g, b, a or 1)
    return t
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

-- Section header: large gold title with a faint gold rule under it
function Layout:Header(text)
    if self.y < -12 then self:Advance(6) end  -- breathing room between sections
    local lbl = self.parent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    lbl:SetPoint("TOPLEFT", self.parent, "TOPLEFT", 10, self.y)
    lbl:SetTextColor(T.textHead[1], T.textHead[2], T.textHead[3])
    lbl:SetText(text)
    self:Advance(18)

    local rule = Line(self.parent, T.accent[1], T.accent[2], T.accent[3], 0.25)
    rule:SetPoint("TOPLEFT",  self.parent, "TOPLEFT",  10, self.y + self.pad - 2)
    rule:SetPoint("TOPRIGHT", self.parent, "TOPRIGHT", -10, self.y + self.pad - 2)
    self:Advance(2)
end

-- Checkbox row (Blizzard check button, as in ChatterNatter)
function Layout:Toggle(label, getFn, setFn, disabledFn, tip)
    setFn = WrapSetter(setFn)
    local ROW_H = 26
    local row = CreateFrame("Frame", nil, self.parent)
    row:SetPoint("TOPLEFT",  self.parent, "TOPLEFT",  10, self.y)
    row:SetPoint("TOPRIGHT", self.parent, "TOPRIGHT", -10, self.y)
    row:SetHeight(ROW_H)

    local cb = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("LEFT", 0, 0)
    -- The template's own label is named differently across clients; use ours.
    local tmplText = cb.Text or cb.text
    if tmplText then tmplText:SetText("") end

    local lbl = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    lbl:SetPoint("LEFT", cb, "RIGHT", 4, 1)
    lbl:SetPoint("RIGHT", row, "RIGHT", -4, 1)
    lbl:SetJustifyH("LEFT")
    lbl:SetWordWrap(false)
    lbl:SetText(label)

    local function refreshToggle()
        local on = getFn and getFn() or false
        local dis = disabledFn and disabledFn() or false
        cb:SetChecked(on and true or false)
        cb:SetEnabled(not dis)
        lbl:SetTextColor(T.text[1], T.text[2], T.text[3], dis and 0.4 or 1)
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

-- Slim custom slider (pure mouse drag - no WoW Slider widget, no quantization jitter)
function Layout:Slider(label, min, max, step, getFn, setFn, disabledFn, tip)
    setFn = WrapSetter(setFn)
    local BLOCK_H  = 52
    local TRACK_H  = 6
    local THUMB_W  = 14
    local THUMB_H  = 20
    local TRACK_Y  = -30   -- fixed px from block top — identical for every slider
    local TRACK_PAD = 8    -- inset from block left/right edges

    local block = CreateFrame("Frame", nil, self.parent)
    block:SetPoint("TOPLEFT",  self.parent, "TOPLEFT",  10, self.y)
    block:SetPoint("TOPRIGHT", self.parent, "TOPRIGHT", -10, self.y)
    block:SetHeight(BLOCK_H)

    local lbl = block:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    lbl:SetPoint("TOPLEFT", 2, -4)
    lbl:SetTextColor(T.text[1], T.text[2], T.text[3])
    lbl:SetText(label)

    local valLbl = block:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    valLbl:SetPoint("TOPRIGHT", -2, -4)
    valLbl:SetJustifyH("RIGHT")
    valLbl:SetTextColor(T.accent[1], T.accent[2], T.accent[3])

    -- Track: anchored purely to block with integer constants - no font string involvement
    local track = CreateFrame("Frame", nil, block)
    track:SetPoint("TOPLEFT",  block, "TOPLEFT",  TRACK_PAD,  TRACK_Y)
    track:SetPoint("TOPRIGHT", block, "TOPRIGHT", -TRACK_PAD, TRACK_Y)
    track:SetHeight(TRACK_H)
    Tex(track, T.border[1], T.border[2], T.border[3])

    -- Filled portion
    local fillFrame = CreateFrame("Frame", nil, track)
    fillFrame:SetPoint("TOPLEFT",    track, "TOPLEFT")
    fillFrame:SetPoint("BOTTOMLEFT", track, "BOTTOMLEFT")
    fillFrame:SetWidth(1)
    local fillTex = fillFrame:CreateTexture(nil, "ARTWORK")
    fillTex:SetAllPoints()
    fillTex:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 1)

    -- Thumb (draggable handle)
    local thumb = CreateFrame("Frame", nil, block)
    thumb:SetSize(THUMB_W, THUMB_H)
    local thumbTex = thumb:CreateTexture(nil, "ARTWORK")
    thumbTex:SetAllPoints()
    thumbTex:SetColorTexture(0.85, 0.85, 0.90, 1)

    local currentValue = getFn and getFn() or min
    local dragging = false

    -- Round to step
    local function snap(v)
        if step and step > 0 then
            v = math.floor((v - min) / step + 0.5) * step + min
        end
        return math.max(min, math.min(max, v))
    end

    local function fmt(v)
        -- show decimals only when step is fractional
        if step and step < 1 then
            return string.format("%.2f", v)
        end
        return tostring(math.floor(v + 0.5))
    end

    local function setVisual(v)
        local tw = track:GetWidth()
        if not tw or tw < 2 then return end
        local range = max - min
        local frac  = range > 0 and ((v - min) / range) or 0
        frac = math.max(0, math.min(1, frac))
        local px = frac * tw
        fillFrame:SetWidth(math.max(px, 1))
        thumb:ClearAllPoints()
        thumb:SetPoint("CENTER", track, "LEFT", px, 0)
        valLbl:SetText(fmt(v))
    end

    local function setValue(v)
        v = snap(v)
        currentValue = v
        setVisual(v)
        if TooltipDB and setFn then setFn(v) end
    end

    -- Re-sync when track width is known after first layout pass
    track:SetScript("OnSizeChanged", function()
        setVisual(currentValue)
    end)

    -- Hit area covers the full track + thumb overhang
    local hitArea = CreateFrame("Frame", nil, block)
    hitArea:SetPoint("TOPLEFT",     track, "TOPLEFT",     -7, 10)
    hitArea:SetPoint("BOTTOMRIGHT", track, "BOTTOMRIGHT",  7, -10)
    hitArea:EnableMouse(true)

    local function valueFromX(x)
        local left  = track:GetLeft()
        local right = track:GetRight()
        if not left or not right or right <= left then return currentValue end
        local frac = (x - left) / (right - left)
        return snap(min + frac * (max - min))
    end

    hitArea:SetScript("OnMouseDown", function(self, btn)
        if btn ~= "LeftButton" then return end
        local dis = disabledFn and disabledFn() or false
        if dis then return end
        dragging = true
        local cx, _ = GetCursorPosition()
        local scale = block:GetEffectiveScale()
        setValue(valueFromX(cx / scale))
        self:SetScript("OnUpdate", function()
            if not dragging then self:SetScript("OnUpdate", nil); return end
            local mx, _ = GetCursorPosition()
            setValue(valueFromX(mx / scale))
        end)
    end)
    hitArea:SetScript("OnMouseUp", function(self)
        dragging = false
        self:SetScript("OnUpdate", nil)
    end)

    -- Mousewheel fine adjustment
    hitArea:EnableMouseWheel(true)
    hitArea:SetScript("OnMouseWheel", function(self, delta)
        local dis = disabledFn and disabledFn() or false
        if dis then return end
        setValue(currentValue + delta * (step or 1))
    end)

    -- Disabled state
    block:SetScript("OnShow", function()
        local dis = disabledFn and disabledFn() or false
        local a = dis and 0.35 or 1
        lbl:SetTextColor(T.text[1], T.text[2], T.text[3], a)
        valLbl:SetTextColor(T.accent[1], T.accent[2], T.accent[3], a)
        thumbTex:SetVertexColor(0.85, 0.85, 0.90, a)
        fillTex:SetVertexColor(T.accent[1], T.accent[2], T.accent[3], a)
        hitArea:EnableMouse(not dis)
        -- Sync value from DB on page open
        local v = getFn and getFn() or min
        currentValue = v
        setVisual(v)
    end)

    -- Initial value (visual synced via OnSizeChanged once width is known)
    currentValue = getFn and getFn() or min
    valLbl:SetText(fmt(currentValue))

    AddTip(block, tip)
    self:Advance(BLOCK_H)
    return block
end

-- Custom dropdown (button + popup list, no UIDropDownMenu)
function Layout:Dropdown(label, options, getFn, setFn, disabledFn, tip)
    setFn = WrapSetter(setFn)
    local BLOCK_H = 50
    local block = CreateFrame("Frame", nil, self.parent)
    block:SetPoint("TOPLEFT",  self.parent, "TOPLEFT",  10, self.y)
    block:SetPoint("TOPRIGHT", self.parent, "TOPRIGHT", -10, self.y)
    block:SetHeight(BLOCK_H)

    local lbl = block:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("TOPLEFT", 2, 0)
    lbl:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
    lbl:SetText(label)

    -- button
    local btn = CreateFrame("Button", nil, block)
    btn:SetPoint("TOPLEFT",  block, "TOPLEFT",  0, -(lbl:GetStringHeight() + 5))
    btn:SetPoint("TOPRIGHT", block, "TOPRIGHT", 0, -(lbl:GetStringHeight() + 5))
    btn:SetHeight(26)
    Tex(btn, T.bgAlt[1], T.bgAlt[2], T.bgAlt[3])

    -- full border via 4 textures
    local bTop = btn:CreateTexture(nil,"OVERLAY"); bTop:SetHeight(1)
    bTop:SetPoint("TOPLEFT",btn,"TOPLEFT",0,0); bTop:SetPoint("TOPRIGHT",btn,"TOPRIGHT",0,0)
    bTop:SetColorTexture(T.border[1],T.border[2],T.border[3],1)
    local bBot = btn:CreateTexture(nil,"OVERLAY"); bBot:SetHeight(1)
    bBot:SetPoint("BOTTOMLEFT",btn,"BOTTOMLEFT",0,0); bBot:SetPoint("BOTTOMRIGHT",btn,"BOTTOMRIGHT",0,0)
    bBot:SetColorTexture(T.border[1],T.border[2],T.border[3],1)
    local bL = btn:CreateTexture(nil,"OVERLAY"); bL:SetWidth(1)
    bL:SetPoint("TOPLEFT",btn,"TOPLEFT",0,0); bL:SetPoint("BOTTOMLEFT",btn,"BOTTOMLEFT",0,0)
    bL:SetColorTexture(T.border[1],T.border[2],T.border[3],1)
    local bR = btn:CreateTexture(nil,"OVERLAY"); bR:SetWidth(1)
    bR:SetPoint("TOPRIGHT",btn,"TOPRIGHT",0,0); bR:SetPoint("BOTTOMRIGHT",btn,"BOTTOMRIGHT",0,0)
    bR:SetColorTexture(T.border[1],T.border[2],T.border[3],1)

    local btnLbl = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    btnLbl:SetPoint("LEFT", btn, "LEFT", 10, 0)
    btnLbl:SetPoint("RIGHT", btn, "RIGHT", -24, 0)
    btnLbl:SetJustifyH("LEFT")
    btnLbl:SetTextColor(T.text[1], T.text[2], T.text[3])

    -- chevron
    local arrow = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    arrow:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
    arrow:SetTextColor(T.textDim[1], T.textDim[2], T.textDim[3])
    arrow:SetText("v")

    local function getCurrentText()
        local cur = getFn and getFn()
        for _, opt in ipairs(options) do
            if opt.value == cur then return opt.text end
        end
        return options[1] and options[1].text or ""
    end

    local function refreshBtn()
        local dis = disabledFn and disabledFn() or false
        btnLbl:SetText(getCurrentText())
        btnLbl:SetTextColor(T.text[1], T.text[2], T.text[3], dis and 0.4 or 1)
        arrow:SetTextColor(T.textDim[1], T.textDim[2], T.textDim[3], dis and 0.4 or 1)
    end

    block:SetScript("OnShow", refreshBtn)
    refreshBtn()

    -- popup
    local popup = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    popup:SetFrameStrata("TOOLTIP")
    popup:SetFrameLevel(200)
    popup:Hide()
    Tex(popup, T.sidebar[1], T.sidebar[2], T.sidebar[3])
    local pTop = popup:CreateTexture(nil,"OVERLAY"); pTop:SetHeight(1)
    pTop:SetPoint("TOPLEFT",popup,"TOPLEFT"); pTop:SetPoint("TOPRIGHT",popup,"TOPRIGHT")
    pTop:SetColorTexture(T.accent[1],T.accent[2],T.accent[3],0.7)
    local pBot = popup:CreateTexture(nil,"OVERLAY"); pBot:SetHeight(1)
    pBot:SetPoint("BOTTOMLEFT",popup,"BOTTOMLEFT"); pBot:SetPoint("BOTTOMRIGHT",popup,"BOTTOMRIGHT")
    pBot:SetColorTexture(T.border[1],T.border[2],T.border[3],1)
    local pL = popup:CreateTexture(nil,"OVERLAY"); pL:SetWidth(1)
    pL:SetPoint("TOPLEFT",popup,"TOPLEFT"); pL:SetPoint("BOTTOMLEFT",popup,"BOTTOMLEFT")
    pL:SetColorTexture(T.border[1],T.border[2],T.border[3],1)
    local pR = popup:CreateTexture(nil,"OVERLAY"); pR:SetWidth(1)
    pR:SetPoint("TOPRIGHT",popup,"TOPRIGHT"); pR:SetPoint("BOTTOMRIGHT",popup,"BOTTOMRIGHT")
    pR:SetColorTexture(T.border[1],T.border[2],T.border[3],1)

    local ITEM_H = 24
    popup:SetWidth(300)
    popup:SetHeight(#options * ITEM_H + 2)

    for i, opt in ipairs(options) do
        local item = CreateFrame("Button", nil, popup)
        item:SetPoint("TOPLEFT",  popup, "TOPLEFT",  1, -(i-1)*ITEM_H - 1)
        item:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -1, -(i-1)*ITEM_H - 1)
        item:SetHeight(ITEM_H)

        local itemBg = item:CreateTexture(nil, "BACKGROUND")
        itemBg:SetAllPoints(); itemBg:SetColorTexture(0,0,0,0)

        local itemLbl = item:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        itemLbl:SetPoint("LEFT", item, "LEFT", 10, 0)
        itemLbl:SetTextColor(T.text[1], T.text[2], T.text[3])
        itemLbl:SetText(opt.text)

        item:SetScript("OnEnter", function()
            itemBg:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 0.18)
        end)
        item:SetScript("OnLeave", function()
            local cur = getFn and getFn()
            itemBg:SetColorTexture(T.accent[1], T.accent[2], T.accent[3],
                cur == opt.value and 0.12 or 0)
        end)
        item:SetScript("OnClick", function()
            if TooltipDB and setFn then setFn(opt.value) end
            refreshBtn()
            popup:Hide()
            -- Re-fire OnShow on sibling widgets so ones gated on this value
            -- (e.g. Border Width under Rounded) update their disabled state now
            local page = self.parent
            if page and page:IsShown() then page:Hide(); page:Show() end
        end)

        -- show active item tinted
        item:SetScript("OnShow", function()
            local cur = getFn and getFn()
            itemBg:SetColorTexture(T.accent[1], T.accent[2], T.accent[3],
                cur == opt.value and 0.12 or 0)
        end)
    end

    -- close popup when clicking outside
    popup:SetScript("OnHide", function() end)
    local closer = CreateFrame("Frame", nil, UIParent)
    closer:SetAllPoints()
    closer:SetFrameStrata("DIALOG")
    closer:EnableMouse(true)
    closer:Hide()
    closer:SetScript("OnMouseDown", function()
        popup:Hide(); closer:Hide()
    end)

    btn:SetScript("OnClick", function()
        local dis = disabledFn and disabledFn() or false
        if dis then return end
        if popup:IsShown() then
            popup:Hide(); closer:Hide()
        else
            popup:SetWidth(btn:GetWidth())
            popup:ClearAllPoints()
            popup:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -1)
            popup:Show(); closer:Show()
        end
    end)

    btn:SetScript("OnEnter", function()
        bTop:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 0.7)
        bBot:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 0.7)
        bL:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 0.7)
        bR:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 0.7)
    end)
    btn:SetScript("OnLeave", function()
        bTop:SetColorTexture(T.border[1], T.border[2], T.border[3], 1)
        bBot:SetColorTexture(T.border[1], T.border[2], T.border[3], 1)
        bL:SetColorTexture(T.border[1], T.border[2], T.border[3], 1)
        bR:SetColorTexture(T.border[1], T.border[2], T.border[3], 1)
    end)

    AddTip(block, tip)
    self:Advance(BLOCK_H)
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

    local swatch = CreateFrame("Button", nil, row)
    swatch:SetSize(22, 22); swatch:SetPoint("LEFT", 2, 0)
    -- border around swatch
    local swBg = swatch:CreateTexture(nil, "BACKGROUND")
    swBg:SetAllPoints(); swBg:SetColorTexture(T.border[1], T.border[2], T.border[3])
    local swTex = swatch:CreateTexture(nil, "OVERLAY")
    swTex:SetPoint("TOPLEFT", 1, -1); swTex:SetPoint("BOTTOMRIGHT", -1, 1)

    local lbl = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    lbl:SetPoint("LEFT", swatch, "RIGHT", 8, 0)
    lbl:SetTextColor(T.text[1], T.text[2], T.text[3])
    lbl:SetText(label)

    local function readColor()
        if getRGBA then return getRGBA() end; return 0, 0, 0, 1
    end
    local function refreshSwatch()
        local r, g, b = readColor(); swTex:SetColorTexture(r, g, b, 1)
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
                    if setRGBA then setRGBA(nr,ng,nb,na) end; swTex:SetColorTexture(nr,ng,nb,1)
                end,
                opacityFunc = function()
                    local nr,ng,nb = ColorPickerFrame:GetColorRGB()
                    local na = 1 - ColorPickerFrame:GetColorAlpha()
                    if setRGBA then setRGBA(nr,ng,nb,na) end
                end,
                cancelFunc  = function()
                    if setRGBA then setRGBA(r,g,b,a) end; swTex:SetColorTexture(r,g,b,1)
                end,
            })
        else
            ColorPickerFrame:SetColorRGB(r,g,b)
            ColorPickerFrame.hasOpacity=true; ColorPickerFrame.opacity=1-a
            ColorPickerFrame.func=function()
                local nr,ng,nb=ColorPickerFrame:GetColorRGB()
                local na=1-OpacitySliderFrame:GetValue()
                if setRGBA then setRGBA(nr,ng,nb,na) end; swTex:SetColorTexture(nr,ng,nb,1)
            end
            ColorPickerFrame.opacityFunc=ColorPickerFrame.func
            ColorPickerFrame.cancelFunc=function()
                if setRGBA then setRGBA(r,g,b,a) end; swTex:SetColorTexture(r,g,b,1)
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

Pages.positioning = function(layout)
    layout:Header("Preview")
    layout:Toggle("Show Live Preview",
        function() return ET.Preview and ET.Preview.IsEnabled() end,
        function(v)
            if ET.Preview then ET.Preview.SetEnabled(v) end
        end,
        nil,
        "Shows a sample tooltip beside this window using your current settings, so you can see styling and content changes as you make them.\n\nIn Fixed Position mode a gold crosshair marks the screen anchor your real tooltip uses.\n\nRemembered between sessions; hides when you close this window.")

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

Pages.player = function(layout)
    layout:Header("Inspection")
    layout:Toggle("Enable Inspect",
        function() return TooltipDB and TooltipDB.enableInspect end,
        function(v) if TooltipDB then TooltipDB.enableInspect = v end end,
        function() return not enabled() end,
        "Sends inspect requests to nearby players to retrieve their spec and item level. Disable to avoid sending any inspect traffic.")

    layout:Header("Player Name")
    LineToggle(layout, "Show Class Icon", "showClassIcon",
        "Adds a small class icon next to the player's name.")
    LineToggle(layout, "Show Title", "showTitle",
        "Shows the player's title in their name, e.g. 'the Patient'.")
    LineToggle(layout, "Show Realm", "showRealm",
        "Shows the realm after the name for players from other realms, e.g. '-Silvermoon'.")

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

    layout:Header("NPC Lines")
    LineToggle(layout, "Show NPC Subtitle", "showNPCTitle",
        "Shows the line under an NPC's name, such as '<Innkeeper>', or a pet's owner.")
    LineToggle(layout, "Show NPC Level & Type", "showNPCLevelLine",
        "Shows the 'Level 70 Beast (Elite)' line on NPCs and creatures.")
    LineToggle(layout, "Show NPC Faction", "showNPCFactionLine",
        "Shows the NPC's reputation faction, e.g. 'Valdrakken Accord'.")

    layout:Header("Health Bars")
    layout:Toggle("Extend Background Over Health Bar",
        function() return TooltipDB and TooltipDB.skinHealthBar end,
        function(v) if TooltipDB then TooltipDB.skinHealthBar = v end end,
        function() return not enabled() end,
        "Extends the tooltip background downward to visually enclose the health bar, making it appear as one unified element.")
    LineToggle(layout, "Show Player Health Bar", "hideHealthBar",
        "Shows the health bar on player tooltips.", true)
    LineToggle(layout, "Show NPC Health Bar", "hideNPCHealthBar",
        "Shows the health bar on NPC and creature tooltips.", true)
end

Pages.items = function(layout)
    layout:Header("Player Tooltips")
    LineToggle(layout, "Show Item Level", "showIlvl",
        "Adds average equipped item level to player tooltips. Requires Inspect for other players.")
    LineToggle(layout, "Show Stats", "showStats",
        "Adds a secondary stats line. For yourself it shows your real percentages (including buffs). For other players it shows the total Crit / Haste / Mastery / Versatility rating on their gear, highest first, so you can see what they stack. Requires Inspect for other players.")
    LineToggle(layout, "Show Resistances", "showResists",
        "Adds a Resist line with Fire, Nature, Frost, Shadow and Arcane resistance (only schools above 0). For yourself it's your real total including buffs; for other players it's the resistance on their gear. Requires Inspect for other players.", nil, "classic")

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

    layout:Header("Character Sheet")
    LineToggle(layout, "Show True Stat Values", "showTrueStatValues",
        "Adds lines to the Crit, Haste, Mastery, Versatility, Leech, Avoidance and Speed tooltips on your character sheet: rating left after diminishing returns, effective %, Versatility damage/reduction split, rating per 1%, and rating to the next DR bracket.", nil, "modern")
end

Pages.appearance = function(layout)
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

Pages.text = function(layout)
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
        { "Live preview", "positioning", function()
            return ET.Preview and ET.Preview.IsEnabled and ET.Preview.IsEnabled() and true or false
        end },
    } },
    { title = "Player Info", rows = {
        { "Inspect players",   "player", On("enableInspect") },
        { "Class icon",        "player", Shown("showClassIcon") },
        { "Title",             "player", Shown("showTitle") },
        { "Realm",             "player", Shown("showRealm") },
        { "Guild",             "player", NotHidden("hideGuildLine") },
        { "Guild rank",        "player", Shown("showGuildRank") },
        { "Level & race",      "player", Shown("showLevelLine") },
        { "Spec & class line", "player", NotHidden("hideSpecializationAndClassText"), requires = "modern" },
        { "Target",            "player", Shown("showTarget") },
        { "Role",              "player", Shown("showRoleIcon"), requires = "spec" },
        { "Specialization",    "player", Shown("showSpec"), requires = "spec" },
        { "Power / mana",      "player", Shown("showPower") },
        { "NPC subtitle",      "player", Shown("showNPCTitle") },
        { "NPC level & type",  "player", Shown("showNPCLevelLine") },
        { "Player health bar", "player", NotHidden("hideHealthBar") },
        { "NPC health bar",    "player", NotHidden("hideNPCHealthBar") },
    } },
    { title = "Items & Stats", rows = {
        { "Player item level",    "items", Shown("showIlvl") },
        { "Player stats",         "items", Shown("showStats") },
        { "Resistances",          "items", Shown("showResists"), requires = "classic" },
        { "Item level vs equipped","items", Shown("showItemIlvlDiff") },
        { "Stat comparison",      "items", function()
            local on = DB("showItemStatDiff") ~= false
            return on, on and DB("itemStatDiffShiftOnly") == true and "With Shift" or nil
        end },
        { compat.isForever and "What a swap does" or "Upgrade %", "items", Shown("showUpgradeScore"),
            requires = not compat.isForever and "modern" or nil },
        { "True stat values",     "items", Shown("showTrueStatValues"), requires = "modern" },
    } },
    { title = "Appearance", rows = {
        { "Border style", "appearance", function()
            return true, DB("borderStyle") == "rounded" and "Rounded" or "Flat"
        end, info = true },
        { "Fade background",       "appearance", On("backgroundFade") },
        { "Reaction background",   "appearance", On("reactionColoredBackground") },
        { "Class background",      "appearance", On("classColoredBackground") },
        { "Class border",          "appearance", On("classColoredBorder") },
        { "Item-quality border",   "appearance", On("itemQualityBorder") },
        { "Health bar background", "appearance", On("skinHealthBar"), page = "player" },
    } },
    { title = "Text & Fonts", rows = {
        { "Font", "text", function()
            local path = DB("fontFamily") or ""
            local file = path:match("([^\\/]+)$") or path
            return true, FONT_TEXT[file] or file
        end, info = true },
        { "Reaction-coloured text", "text", On("useReactionColoring") },
        { "Custom class colours",   "text", On("enableCustomClassColors") },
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

            local page = def.page or def[2]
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

-- Nav
local NAV = {
    { id = "overview",    label = "Overview"     },
    { id = "general",     label = "General"      },
    { id = "positioning", label = "Positioning"  },
    { id = "player",      label = "Player Info"  },
    { id = "items",       label = "Items & Stats" },
    { id = "appearance",  label = "Appearance"   },
    { id = "text",        label = "Text & Fonts" },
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
        if b.pageId == currentPageId then
            b:SetBackdropColor(0.2, 0.2, 0.2, 1)
            b:SetBackdropBorderColor(T.accent[1], T.accent[2], T.accent[3], 1)
            b.labelFs:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
            b.accentBar:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 1)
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

    sidebarButtons = {}
    local BTN_H, SPACING = 34, 2
    local btnY = -8
    for _, entry in ipairs(NAV) do
        local b = CreateFrame("Button", nil, sidebar, "BackdropTemplate")
        b:SetSize(SIDEBAR_W - 16, BTN_H)
        b:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 8, btnY)
        b:SetBackdrop(BUTTON_BACKDROP)
        b.pageId = entry.id

        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(); hl:SetColorTexture(0.3, 0.3, 0.3, 0.3)

        local accent = b:CreateTexture(nil, "ARTWORK")
        accent:SetSize(3, BTN_H - 6)
        accent:SetPoint("LEFT", b, "LEFT", 2, 0)
        b.accentBar = accent

        local labelFs = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        labelFs:SetPoint("LEFT", b, "LEFT", 10, 0)
        labelFs:SetPoint("RIGHT", b, "RIGHT", -4, 0)
        labelFs:SetJustifyH("LEFT")
        labelFs:SetWordWrap(false)
        labelFs:SetText(entry.label)
        b.labelFs = labelFs

        b:SetScript("OnClick", function(self) RebuildPage(self.pageId) end)
        sidebarButtons[#sidebarButtons + 1] = b
        btnY = btnY - (BTN_H + SPACING)
    end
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
