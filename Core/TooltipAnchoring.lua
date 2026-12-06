local addonName, ET = ...

-- Tooltip Anchoring Module - Extracted from bloated Tooltip.lua
-- Handles smart positioning, fixed positioning, and anchor logic following WoW 11.2 standards

ET.TooltipAnchoring = ET.TooltipAnchoring or {}
local TooltipAnchoring = ET.TooltipAnchoring

-- Smart anchor positioning based on cursor location
function TooltipAnchoring:SmartAnchor(tooltip, parent)
    if not tooltip or not parent then return end

    local screenWidth = GetScreenWidth() * UIParent:GetEffectiveScale()
    local screenHeight = GetScreenHeight() * UIParent:GetEffectiveScale()
    local cursorX, cursorY = GetCursorPosition()

    local anchor = "ANCHOR_BOTTOMRIGHT"
    local xOffset, yOffset = 0, 0

    -- Determine best position based on cursor location
    if cursorX > screenWidth / 2 then
        anchor = "ANCHOR_BOTTOMLEFT"
        xOffset = -10
    else
        anchor = "ANCHOR_BOTTOMRIGHT"
        xOffset = 10
    end

    if cursorY < screenHeight / 2 then
        -- Use Blizzard's native anchor constants when available
        if anchor == "ANCHOR_BOTTOMRIGHT" then
            anchor = "ANCHOR_TOPRIGHT"
        elseif anchor == "ANCHOR_BOTTOMLEFT" then
            anchor = "ANCHOR_TOPLEFT"
        end
        yOffset = 10
    else
        yOffset = -10
    end

    tooltip:SetOwner(parent, anchor, xOffset, yOffset)
end

-- Fixed anchor positioning at a user-chosen screen location
function TooltipAnchoring:FixedAnchor(tooltip, parent)
    if not tooltip or not parent then return end

    local anchorPoint = TooltipDB.fixedAnchorPoint or "BOTTOMRIGHT"
    local x = TooltipDB.fixedAnchorX or -50
    local y = TooltipDB.fixedAnchorY or 100

    tooltip:SetOwner(parent, "ANCHOR_NONE")
    tooltip:ClearAllPoints()
    tooltip:SetPoint(anchorPoint, UIParent, anchorPoint, x, y)
end

-- Draggable mover: a tooltip-sized box placed exactly where a Fixed Position
-- tooltip goes. Drag it and the anchor point / offsets are saved from where
-- it lands. Shares the tooltip's scale so the saved offsets match.
local MOVER_W, MOVER_H = 220, 80

local function PlaceAtSaved(frame)
    local anchorPoint = TooltipDB and TooltipDB.fixedAnchorPoint or "BOTTOMRIGHT"
    local x = TooltipDB and TooltipDB.fixedAnchorX or -50
    local y = TooltipDB and TooltipDB.fixedAnchorY or 100
    frame:SetScale((TooltipDB and TooltipDB.scale) or 1.0)
    frame:ClearAllPoints()
    frame:SetPoint(anchorPoint, UIParent, anchorPoint, x, y)
end

function TooltipAnchoring:CreateAnchorFrame()
    if self.anchorFrame then return self.anchorFrame end

    local template = (BackdropTemplateMixin or _G.BackdropTemplate) and "BackdropTemplate" or nil
    local frame = CreateFrame("Frame", "TooltipAnchorFrame", UIParent, template)
    frame:SetSize(MOVER_W, MOVER_H)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetClampedToScreen(true)
    frame:SetFrameStrata("FULLSCREEN_DIALOG")

    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 12,
            insets = { left = 2, right = 2, top = 2, bottom = 2 }
        })
        frame:SetBackdropColor(0.05, 0.15, 0.3, 0.85)
        frame:SetBackdropBorderColor(1, 0.82, 0, 1)
    else
        local bg = frame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.05, 0.15, 0.3, 0.85)
    end

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", 0, -12)
    title:SetText("|cFFFFD700Tooltip Position|r")

    local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOP", title, "BOTTOM", 0, -6)
    hint:SetText("Drag to move\n|cFF999999Right-click when done|r")

    -- Corner marker: the tooltip grows away from this point
    local corner = frame:CreateTexture(nil, "OVERLAY")
    corner:SetSize(10, 10)
    corner:SetColorTexture(1, 0.82, 0, 1)
    frame.corner = corner

    frame:SetScript("OnDragStart", function(f) f:StartMoving() end)
    frame:SetScript("OnDragStop", function(f)
        f:StopMovingOrSizing()
        if f.SetUserPlaced then f:SetUserPlaced(false) end
        self:SaveAnchorPosition(f)
        -- Update the anchor dropdown and X/Y sliders if the options are open
        if ET.ConfigManager and ET.ConfigManager.ClearCache then
            pcall(ET.ConfigManager.ClearCache)
        end
        ET.Preview.RequestRefresh()
    end)
    frame:SetScript("OnMouseUp", function(f, button)
        if button == "RightButton" then f:Hide() end
    end)

    frame:Hide()
    self.anchorFrame = frame
    return frame
end

function TooltipAnchoring:UpdateMoverCorner()
    local f = self.anchorFrame
    if not (f and f.corner) then return end
    local p = TooltipDB and TooltipDB.fixedAnchorPoint or "BOTTOMRIGHT"
    f.corner:ClearAllPoints()
    f.corner:SetPoint(p, f, p, 0, 0)
end

-- Re-sync the mover after the dropdown/sliders change
function TooltipAnchoring:RefreshMover()
    local f = self.anchorFrame
    if not (f and f:IsShown()) then return end
    PlaceAtSaved(f)
    self:UpdateMoverCorner()
end

-- Work out the nearest screen anchor for a frame and the offset that puts the
-- frame's matching point exactly where it is now. Used for both the anchor
-- crosshair and the draggable preview.
--
-- Offsets are returned in the frame's own scale, because SetPoint offsets are
-- interpreted in the scale of the frame being positioned. (The old code took
-- the frame's CENTER offset and then applied it to its CORNER point, so large
-- frames jumped after being dropped.)
function TooltipAnchoring:ComputeFixedAnchor(frame)
    if not frame then return nil end
    local left, right, top, bottom = frame:GetLeft(), frame:GetRight(), frame:GetTop(), frame:GetBottom()
    if not (left and right and top and bottom) then return nil end

    -- Convert the frame's edges into UIParent units
    local ratio = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    left, right, top, bottom = left * ratio, right * ratio, top * ratio, bottom * ratio

    local screenWidth  = GetScreenWidth()
    local screenHeight = GetScreenHeight()
    local centerX, centerY = (left + right) / 2, (top + bottom) / 2

    -- Which third of the screen the frame sits in (horizontal and vertical)
    local xZone = centerX < screenWidth / 3 and "LEFT" or centerX > screenWidth * 2 / 3 and "RIGHT" or ""
    local yZone = centerY < screenHeight / 3 and "BOTTOM" or centerY > screenHeight * 2 / 3 and "TOP" or ""

    local anchorPoint
    if yZone == "" and xZone == "" then
        anchorPoint = "CENTER"
    elseif yZone == "" then
        anchorPoint = xZone
    elseif xZone == "" then
        anchorPoint = yZone
    else
        anchorPoint = yZone .. xZone
    end

    -- The frame's own point that will be attached to the same screen point
    local fx = (xZone == "LEFT" and left) or (xZone == "RIGHT" and right) or centerX
    local fy = (yZone == "BOTTOM" and bottom) or (yZone == "TOP" and top) or centerY

    local refX, refY = self:GetAnchorCoordinates(anchorPoint, screenWidth, screenHeight)
    local offsetX = (fx - refX) / ratio
    local offsetY = (fy - refY) / ratio

    return anchorPoint, math.floor(offsetX + 0.5), math.floor(offsetY + 0.5)
end

-- Determine nearest anchor point from frame position
function TooltipAnchoring:SaveAnchorPosition(frame)
    if not frame or not TooltipDB then return end

    local anchorPoint, x, y = self:ComputeFixedAnchor(frame)
    if not anchorPoint then return end

    -- Save to DB
    TooltipDB.fixedAnchorPoint = anchorPoint
    TooltipDB.fixedAnchorX = x
    TooltipDB.fixedAnchorY = y

    -- Reposition frame cleanly to the computed anchor
    frame:ClearAllPoints()
    frame:SetPoint(anchorPoint, UIParent, anchorPoint, TooltipDB.fixedAnchorX, TooltipDB.fixedAnchorY)
    self:UpdateMoverCorner()
end

-- Get the screen coordinates of a named anchor point
function TooltipAnchoring:GetAnchorCoordinates(point, screenWidth, screenHeight)
    local coords = {
        TOPLEFT     = { 0, screenHeight },
        TOP         = { screenWidth / 2, screenHeight },
        TOPRIGHT    = { screenWidth, screenHeight },
        LEFT        = { 0, screenHeight / 2 },
        CENTER      = { screenWidth / 2, screenHeight / 2 },
        RIGHT       = { screenWidth, screenHeight / 2 },
        BOTTOMLEFT  = { 0, 0 },
        BOTTOM      = { screenWidth / 2, 0 },
        BOTTOMRIGHT = { screenWidth, 0 },
    }
    local c = coords[point] or coords["BOTTOMRIGHT"]
    return c[1], c[2]
end

function TooltipAnchoring:ToggleMover()
    local frame = self:CreateAnchorFrame()
    if frame:IsShown() then
        frame:Hide()
        return
    end
    PlaceAtSaved(frame)
    self:UpdateMoverCorner()
    frame:Show()
end
TooltipAnchoring.ShowAnchorFrame = TooltipAnchoring.ToggleMover

-- Follow Mouse with a chosen side
--
-- ANCHOR_CURSOR puts the tooltip right on the cursor and ignores offsets, so
-- it covers whatever is being hovered. For any side other than "cursor" we
-- take ownership with ANCHOR_NONE and re-place the tooltip every frame beside
-- the cursor, flipping to the opposite side if it would run off screen.

-- side -> { tooltip point, x direction, y direction }
local CURSOR_SIDES = {
    RIGHT       = { "LEFT",        1,  0 },
    LEFT        = { "RIGHT",      -1,  0 },
    TOP         = { "BOTTOM",      0,  1 },
    BOTTOM      = { "TOP",         0, -1 },
    TOPRIGHT    = { "BOTTOMLEFT",  1,  1 },
    BOTTOMRIGHT = { "TOPLEFT",     1, -1 },
    TOPLEFT     = { "BOTTOMRIGHT",-1,  1 },
    BOTTOMLEFT  = { "TOPRIGHT",   -1, -1 },
}

local function BuildPoint(dx, dy)
    local v = (dy > 0 and "BOTTOM") or (dy < 0 and "TOP") or ""
    local h = (dx > 0 and "LEFT") or (dx < 0 and "RIGHT") or ""
    local p = v .. h
    return p ~= "" and p or "CENTER"
end

local following = {}   -- [tooltip] = true while we are placing it at the cursor
local hooked = {}

function TooltipAnchoring:PlaceAtCursor(tooltip)
    local side = CURSOR_SIDES[TooltipDB and TooltipDB.cursorSide or "RIGHT"] or CURSOR_SIDES.RIGHT
    local dx, dy = side[2], side[3]

    local scale = tooltip:GetEffectiveScale()
    if not scale or scale == 0 then return end
    local x, y = GetCursorPosition()
    x, y = x / scale, y / scale

    -- Gap is given in UI pixels; convert to the tooltip's own scale
    local gap = ((TooltipDB and TooltipDB.cursorGap) or 20) * UIParent:GetEffectiveScale() / scale

    -- Flip to the other side when the tooltip would not fit on screen
    local w, h = tooltip:GetWidth() or 0, tooltip:GetHeight() or 0
    local uiToTip = UIParent:GetEffectiveScale() / scale
    local screenW, screenH = GetScreenWidth() * uiToTip, GetScreenHeight() * uiToTip
    if dx > 0 and x + gap + w > screenW then dx = -1
    elseif dx < 0 and x - gap - w < 0 then dx = 1 end
    if dy > 0 and y + gap + h > screenH then dy = -1
    elseif dy < 0 and y - gap - h < 0 then dy = 1 end

    tooltip:ClearAllPoints()
    tooltip:SetPoint(BuildPoint(dx, dy), UIParent, "BOTTOMLEFT", x + dx * gap, y + dy * gap)
end

function TooltipAnchoring:CursorAnchor(tooltip, parent)
    if not tooltip or not parent then return end

    local side = TooltipDB and TooltipDB.cursorSide or "RIGHT"
    if side == "cursor" or not CURSOR_SIDES[side] then
        tooltip:SetOwner(parent, "ANCHOR_CURSOR")
        return
    end

    if not hooked[tooltip] then
        hooked[tooltip] = true
        -- Anyone else taking ownership (another addon, Blizzard UI) ends our follow
        hooksecurefunc(tooltip, "SetOwner", function(t) following[t] = nil end)
        tooltip:HookScript("OnHide", function(t) following[t] = nil end)
        tooltip:HookScript("OnUpdate", function(t)
            if following[t] then TooltipAnchoring:PlaceAtCursor(t) end
        end)
    end

    tooltip:SetOwner(parent, "ANCHOR_NONE")
    following[tooltip] = true   -- after SetOwner, whose hook clears it
    self:PlaceAtCursor(tooltip)
end

-- Addons whose tooltips we leave where the addon put them (TipTac-style exclusion).
-- Matched case-insensitively against the owner frame's name and up to 5 of its parents.
-- Plus TooltipDB.anchorExcludeCustom: comma/space separated words (set via SavedVariables).
TooltipAnchoring.EXCLUDE_PRESETS = {
    { key = "anchorExcludeAuctionator", word = "auctionator", label = "Auctionator"      },
    { key = "anchorExcludeBaganator",   word = "baganator",   label = "Baganator"        },
    { key = "anchorExcludeTSM",         word = "tsm",         label = "TradeSkillMaster" },
    { key = "anchorExcludePlumber",     word = "plumber",     label = "Plumber"          },
}
local EXCLUDE_MAX_LEVELS = 6

local function GetExcludeWords()
    local words
    for _, preset in ipairs(TooltipAnchoring.EXCLUDE_PRESETS) do
        if TooltipDB[preset.key] then
            words = words or {}
            words[#words + 1] = preset.word
        end
    end
    local custom = TooltipDB.anchorExcludeCustom
    if type(custom) == "string" and custom ~= "" then
        for word in custom:gmatch("[^,;%s]+") do
            words = words or {}
            words[#words + 1] = word:lower()
        end
    end
    return words
end

function TooltipAnchoring:IsOwnerExcluded(owner)
    if not owner or not TooltipDB then return false end
    local words = GetExcludeWords()
    if not words then return false end

    local frame = owner
    for _ = 1, EXCLUDE_MAX_LEVELS do
        if not frame or type(frame) ~= "table" or not frame.GetName then break end
        local ok, name = pcall(frame.GetName, frame)
        if ok and type(name) == "string" then
            name = name:lower()
            for _, word in ipairs(words) do
                if name:find(word, 1, true) then return true end
            end
        end
        local okP, p = pcall(frame.GetParent, frame)
        frame = okP and p or nil
    end
    return false
end

-- Setup anchor hook system - part of tooltip event handling
function TooltipAnchoring:SetupAnchorHook()
    if not _G.GameTooltip_SetDefaultAnchor then
        return
    end

    hooksecurefunc("GameTooltip_SetDefaultAnchor", function(tooltip, parent)
        if not TooltipDB or not TooltipDB.enabled then return end

        -- Leave tooltips of excluded addons where Blizzard/the addon placed them
        if self:IsOwnerExcluded(parent) then return end

        -- Skip World Quest tooltips to prevent interference with World Quest display
        if ET.Tooltip.IsWorldQuestTooltip(tooltip) then return end

        local anchoring = TooltipDB.anchoring or "default"

        -- World tooltips (NPCs, players and objects under the mouse in the 3D world)
        -- are anchored to the whole screen rather than a button, so they can have
        -- their own placement, e.g. Smart for UI tooltips but a fixed spot for NPCs.
        local world = TooltipDB.worldAnchoring
        if world and world ~= "same" and (parent == UIParent or parent == WorldFrame) then
            anchoring = world
        end

        if anchoring == "mouse" then
            self:CursorAnchor(tooltip, parent)
        elseif anchoring == "smart" then
            self:SmartAnchor(tooltip, parent)
        elseif anchoring == "fixed" then
            self:FixedAnchor(tooltip, parent)
        end
    end)
end
