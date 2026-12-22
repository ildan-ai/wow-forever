local _, ns = ...

-- Keeping Blizzard's bags out of the way without ever running Blizzard's
-- bag code: running bag functions from addon code taints Blizzard's bag
-- fields, and the next bank visit copies that taint to BankPanel.bankType,
-- after which the game blocks every item right click. So nothing here
-- calls Blizzard's bag functions, sets a script on a Blizzard bag frame
-- or writes a field on one. Parking hides the frames by moving them off
-- screen, and thin covers over the bag bar buttons make left clicks open
-- Mehlo Bags while leaving Blizzard's buttons underneath untouched.

local BlizzardBags = {}
ns.BlizzardBags = BlizzardBags

-- The combined bag frame of the modern client and the seven per bag
-- frames of the older layout. Missing names are skipped.
local PARK_FRAMES = {
    "ContainerFrameCombinedBags",
    "ContainerFrame1",
    "ContainerFrame2",
    "ContainerFrame3",
    "ContainerFrame4",
    "ContainerFrame5",
    "ContainerFrame6",
    "ContainerFrame7",
}

-- The buttons on the bag bar. Missing names are skipped.
local BAR_BUTTONS = {
    "MainMenuBarBackpackButton",
    "CharacterBag0Slot",
    "CharacterBag1Slot",
    "CharacterBag2Slot",
    "CharacterBag3Slot",
    "CharacterReagentBag0Slot",
    "KeyRingButton",
}

-- The anchor a parked frame is moved to.
local PARK_OFFSET_X = 100
local PARK_OFFSET_Y = 0

local parkedFor = nil
local savedPoints = {}

-- Pure-ish: is Shift held? Wrapped so a missing global is not an error.
local function shiftDown()
    return _G.IsShiftKeyDown ~= nil and _G.IsShiftKeyDown() == true
end

-- Pure-ish: are the parked bags visible somewhere on screen? Parked bags
-- are off screen, so a shown one means Blizzard has just opened its bags
-- and the park hook has not run for the new frames yet.
local function parkedBagShown()
    if parkedFor == nil then
        return false
    end
    for index = 1, #PARK_FRAMES do
        local frame = _G[PARK_FRAMES[index]]
        if frame ~= nil and frame.IsShown ~= nil and frame:IsShown() then
            return true
        end
    end
    return false
end

-- Pure-ish: is the frame's only point the parked anchor? Comparing the
-- relative point and the offsets is enough; a real parked frame is the
-- only thing parked there.
local function atParkedAnchor(frame)
    if frame.GetNumPoints == nil or frame.GetPoint == nil then
        return false
    end
    if frame:GetNumPoints() ~= 1 then
        return false
    end
    local point, relativeTo, relativePoint, offsetX, offsetY = frame:GetPoint(1)
    return point == "TOPLEFT"
        and relativePoint == "TOPRIGHT"
        and offsetX == PARK_OFFSET_X
        and offsetY == PARK_OFFSET_Y
        and (relativeTo == _G.UIParent or relativeTo == nil)
end

-- Park one shown frame: remember its real points once, then move it off
-- screen. A frame already at the parked anchor keeps its saved points, so
-- parking again while parked cannot overwrite the real anchor with the
-- parked one.
local function parkFrame(frame)
    if frame.IsShown == nil or not frame:IsShown() then
        return
    end
    if atParkedAnchor(frame) then
        return
    end
    local points = {}
    local count = frame.GetNumPoints ~= nil and frame:GetNumPoints() or 0
    for index = 1, count do
        points[#points + 1] = { frame:GetPoint(index) }
    end
    savedPoints[frame] = points
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", _G.UIParent, "TOPRIGHT", PARK_OFFSET_X, PARK_OFFSET_Y)
end

-- Park every shown Blizzard bag frame for the given reason.
function BlizzardBags.Park(reason)
    parkedFor = reason
    for index = 1, #PARK_FRAMES do
        local frame = _G[PARK_FRAMES[index]]
        if frame ~= nil then
            parkFrame(frame)
        end
    end
end

-- Pure: return the reason the bags are parked for, or nil.
function BlizzardBags.ParkedFor()
    return parkedFor
end

-- Shared restore loop: forget every saved point and, for each shown
-- frame that passes the check, put the saved points back. Unpark trusts
-- whatever points the frame has, while release only touches frames that
-- still sit at the parked anchor, because a frame Blizzard has re-placed
-- itself already carries its fresh, correct points.
local function restorePoints(onlyIfParked)
    for frame, points in pairs(savedPoints) do
        savedPoints[frame] = nil
        if frame.IsShown ~= nil and frame:IsShown()
            and (not onlyIfParked or atParkedAnchor(frame))
            and frame.ClearAllPoints ~= nil and frame.SetPoint ~= nil then
            frame:ClearAllPoints()
            for index = 1, #points do
                frame:SetPoint(unpack(points[index]))
            end
        end
    end
end

-- Put the real points back on the frames parked for the same reason and
-- forget them. Closed bags are left alone: Blizzard re-places its bags
-- itself the next time they open.
function BlizzardBags.Unpark(reason)
    if parkedFor ~= reason then
        return
    end
    parkedFor = nil
    restorePoints(false)
end

-- Drop the park entirely: forget the reason and restore the points of
-- shown frames that still sit at the parked anchor. Frames Blizzard has
-- re-placed since parking keep their fresh points, so they are skipped.
function release()
    parkedFor = nil
    restorePoints(true)
end

-- Pure-ish: is the cursor over one of Blizzard's bag bar buttons? The
-- covers take no mouse motion, so IsMouseOver on the buttons underneath
-- still reports the cursor.
local function mouseOverBar()
    for index = 1, #BAR_BUTTONS do
        local button = _G[BAR_BUTTONS[index]]
        if button ~= nil and button.IsMouseOver ~= nil
            and button:IsMouseOver() then
            return true
        end
    end
    return false
end

if _G.hooksecurefunc ~= nil and _G.UpdateContainerFrameAnchors ~= nil then
    -- Blizzard re-places its bags in UpdateContainerFrameAnchors, so the
    -- fresh points that function just set replace the saved ones. This is
    -- a post-hook on a global function, not a script on a bag frame.
    _G.hooksecurefunc("UpdateContainerFrameAnchors", function()
        if parkedFor == nil then
            return
        end
        -- Shift over the bag bar means the player is opening the default
        -- bags from the bar while they are parked. The park hook runs
        -- during Blizzard's open, so releasing here stops the next park
        -- from moving the just-shown bags off screen again.
        if shiftDown() and mouseOverBar() then
            release()
            return
        end
        for index = 1, #PARK_FRAMES do
            local frame = _G[PARK_FRAMES[index]]
            if frame ~= nil then
                parkFrame(frame)
            end
        end
    end)
end

-- Pure: decide whether a cover over a bag bar button is wanted. False for
-- anything that must not act.
function BlizzardBags.CoverWanted(ctx)
    if type(ctx) ~= "table" then
        return false
    end
    return ctx.replace == true and ctx.available == true
        and ctx.cursorBusy ~= true and ctx.shift ~= true
end

local covers = nil

-- Build one cover per present bag bar button, once. The cover is a new
-- frame parented to Blizzard's button; nothing is hooked or set on the
-- button itself, and hover and tooltips reach it because the cover takes
-- no mouse motion. Parenting to a protected frame needs to be out of
-- combat.
local function buildCovers()
    if covers ~= nil or _G.CreateFrame == nil then
        return
    end
    covers = {}
    for index = 1, #BAR_BUTTONS do
        local bagButton = _G[BAR_BUTTONS[index]]
        if bagButton ~= nil then
            local cover = _G.CreateFrame("Button", nil, bagButton)
            cover:SetAllPoints(bagButton)
            cover:SetFrameLevel(bagButton:GetFrameLevel() + 10)
            cover:RegisterForClicks("LeftButtonUp")
            cover:SetMouseMotionEnabled(false)
            cover:SetScript("OnClick", function()
                -- Shift on a cover while the bags are parked releases
                -- them: the bags are already open but off screen, so
                -- Blizzard's own button would only toggle them closed.
                if shiftDown() and parkedBagShown() then
                    release()
                    BlizzardBags.RefreshBar()
                    return
                end
                if ns.UI ~= nil then
                    ns.UI.Toggle()
                end
            end)
            covers[#covers + 1] = cover
        end
    end
end

-- Show or hide the covers to match the current context. Covers are
-- ordinary unprotected frames, so showing and hiding them in combat is
-- allowed. A cover is out of the way while the cursor holds something,
-- so a bag or item can be dropped on Blizzard's button. While Shift is
-- held with the bags parked, the cover stays up so the click releases
-- the park; otherwise Shift hides the cover so Shift reaches Blizzard's
-- own button. This runs on frequent events, so it only recomputes the
-- four context flags.
function BlizzardBags.RefreshBar()
    if covers == nil then
        if _G.InCombatLockdown ~= nil and _G.InCombatLockdown() then
            return
        end
        buildCovers()
        if covers == nil then
            return
        end
    end
    local replace = ns.db ~= nil and type(ns.db.settings) == "table"
        and ns.db.settings.replaceBags == true
    local available = ns.Secure ~= nil and ns.Secure.Available() == true
    local cursorBusy = _G.GetCursorInfo ~= nil and _G.GetCursorInfo() ~= nil
    -- While the parked bags are shown, the cover must stay up so the
    -- Shift click lands on it and releases the park, instead of falling
    -- through to Blizzard's button and toggling the open bags closed.
    local shift = shiftDown() and not parkedBagShown()
    local wanted = BlizzardBags.CoverWanted({
        replace = replace,
        available = available,
        cursorBusy = cursorBusy,
        shift = shift,
    })
    for index = 1, #covers do
        covers[index]:SetShown(wanted)
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterEvent("CURSOR_CHANGED")
frame:RegisterEvent("MODIFIER_STATE_CHANGED")
frame:SetScript("OnEvent", function()
    BlizzardBags.RefreshBar()
end)
