-- Plan stop rows for the fish window. The Skills addon owns the guide stop
-- text; this module only reads it and paints it.
local _, ns = ...

local PlanStop = {}
ns.PlanStop = PlanStop

-- Read the guide stop through the global the Skills addon exposes. Returns a
-- table with text, detail and canOpen, or nil when there is nothing usable.
-- The global is called at use time through _G so the lookup sees the real
-- state at refresh, not the state at load.
function PlanStop.Read()
    local fn = _G.MehloSkills_FishPlanStop
    if type(fn) ~= "function" then
        return nil
    end
    local ok, data = pcall(fn)
    if not ok or type(data) ~= "table" or type(data.text) ~= "string" then
        return nil
    end
    return {
        text = data.text,
        detail = type(data.detail) == "string" and data.detail or "",
        canOpen = _G.MehloSkills_OpenFishPlan ~= nil,
    }
end

-- Paint the rows from the guide stop. A missing global clears all three rows
-- and hides them; a present global fills and shows them. The button only shows
-- when the Skills addon can open the plan.
function PlanStop.Apply(w)
    if w == nil then
        return
    end
    local data = PlanStop.Read()
    if data == nil then
        if w.planStop ~= nil then
            w.planStop:SetText("")
            w.planStop:Hide()
        end
        if w.planDetail ~= nil then
            w.planDetail:SetText("")
            w.planDetail:Hide()
        end
        if w.planButton ~= nil then
            w.planButton:Hide()
        end
        return
    end
    if w.planStop ~= nil then
        w.planStop:SetText(data.text)
        w.planStop:Show()
    end
    if w.planDetail ~= nil then
        w.planDetail:SetText(data.detail)
        w.planDetail:Show()
    end
    if w.planButton ~= nil then
        if data.canOpen then
            w.planButton:Show()
        else
            w.planButton:Hide()
        end
    end
end

-- Ask the Skills addon to open its fish plan. Returns true when the opener
-- exists (even if it throws), false when it does not.
function PlanStop.Open()
    local fn = _G.MehloSkills_OpenFishPlan
    if fn == nil then
        return false
    end
    pcall(fn)
    return true
end

return PlanStop