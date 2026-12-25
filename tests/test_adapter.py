"""EllesmereUI Custom Quest Tracker callbacks and live slot measurements."""
from pathlib import Path

import pytest
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]

CLIENT_LUA = """
NS, calls, rows, blocked = {}, 0, {}, {}
combat, held = false, false
secret = setmetatable({}, {__index=function() error("secret read") end})
function issecretvalue(v) return rawequal(v, secret) or v == 999 end
function InCombatLockdown() return combat end
function IsMouseButtonDown() return held end
function hooksecurefunc(obj, name, cb)
    assert(not obj.readOnly and not combat)
    local f = assert(obj[name])
    obj[name] = function(...) f(...); cb(...) end
end
function CreateFrame(kind, name, parent, template)
    assert(kind=="Frame" and not template and not combat)
    driver = {events={}}
    function driver:SetScript(event, fn) self[event] = fn end
    function driver:RegisterEvent(event) self.events[event] = true end
    function driver:UnregisterAllEvents() self.events = {} end
    return driver
end
function frame(parent)
    local f = {parent=parent, hooks={}, scale=1, level=4, height=22, top=400, left=120}
    function f:GetParent() return self.parent end
    function f:IsVisible() return not self.hidden and (not self.parent or self.parent:IsVisible()) end
    function f:GetFrameLevel() return self.level end
    function f:GetFrameStrata() return "HIGH" end
    function f:GetEffectiveScale() return self.scale end
    function f:GetHeight() return self.height end
    function f:GetTop() return self.top end
    function f:GetBottom() return self.top - self.height end
    function f:GetLeft() return self.left end
    function f:GetRight() return self.left + 300 end
    function f:GetCenter() return self.x, self.y end
    function f:SetPoint() end
    function f:SetScale(scale) self.scale = scale end
    function f:StartMoving() end
    function f:StartSizing() end
    function f:StopMovingOrSizing() end
    function f:HookScript(name, fn)
        assert(not self.readOnly and not combat and not self.hooks[name])
        self.hooks[name] = fn
    end
    function f:fire(name, ...)
        if self.hooks[name] then self.hooks[name](self, ...) end
    end
    function f:hide() self.hidden = true; self:fire("OnHide") end
    function f:show() self.hidden = false; self:fire("OnShow") end
    return f
end
UIParent = frame()
UIParent.height = 800
function UIParent:GetWidth() return 1000 end
function layout()
    holder = frame(UIParent)
    holder.height = 200
    view = frame(holder)
    view.offset, view.height = 0, 100
    child = frame(view)
    view.child = child
    function view:GetScrollChild() return self.child end
    function view:GetVerticalScroll() return self.offset end
    function view:SetScrollChild(c) self.child = c end
    line = frame(child)
end
function sync()
    assert(not combat)
    calls = calls + 1
    rows = T.GetRows()
    return true
end
ctx = {SyncRows=sync, GetSettings=function() return {offset=offset} end,
    HasTarget=function(id, turnIn)
        assert(turnIn == false and not issecretvalue(id))
        return not blocked[id]
    end}
function start()
    assert(T.IsAvailable() == true)
    assert(T.OnEnable(ctx) == true)
    sync()
end
"""

HOST_LUA = """
registrations = 0
function install()
    layout()
    EUI_CustomQuestTracker = holder
    line.kind, line.id = "quest", 17
    slot = frame(line)
    slot.x, slot.y, slot.level = 320, 350, 12
    EllesmereUI = {
        RegisterQuestTrackerRow=function(id, fn, width)
            assert(id == "NextEllesmere" and width == 26 and not combat)
            registrations = registrations + 1
            notify = fn
            return true
        end,
        RefreshQuestTrackerRows=function() notify(slot, line.id) end,
    }
end
function publish(id)
    line.id = id
    notify(slot, id)
end
"""

@pytest.fixture
def lua():
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(CLIENT_LUA)
    lua.execute('setmetatable(_G, {__index=function(_, k) assert(k ~= "EllesmereUI", "early host access") end})')
    for file in ("Common.lua", "Adapter.lua"):
        lua.execute('assert(loadstring(...))("NextEllesmere", NS)', (ROOT / file).read_text(), file)
    lua.execute("setmetatable(_G, nil); T = NS.Tracker")
    lua.execute(HOST_LUA)
    return lua


def test_late_load_recycle_and_toggle_without_duplicate_registration(lua):
    lua.execute("""
        assert(T.IsAvailable() == false and T.OnEnable(ctx) == false)
        install()
        start()
        publish(17)
        local id = rows[1].rowId
        assert(T.IsCurrent(id, 17) == true and rows[1].level == 12 and rows[1].strata == "HIGH")
        assert(rows[1].x == 320 and rows[1].y == 350 and rows[1].size == 22)
        assert(not rows[1].slot and not rows[1].line)
        line.id = 19
        assert(T.IsCurrent(id, 17) == false)
        notify(slot, 19)
        assert(rows[1].questID == 19 and rows[1].rowId == id)
        assert(T.IsCurrent(id, 19) == true and T.IsCurrent(id, 17) == false)
        T.OnDisable()
        local before = calls
        publish(23)
        slot:hide(); slot:show()
        assert(calls == before and not T.IsCurrent(id, 19) and #T.GetRows() == 0)
        start()
        assert(registrations == 1 and rows[1].questID == 23)
        local old, oldSlot = notify, slot
        T.OnDisable()
        install()
        start()
        publish(17)
        before = calls
        old(oldSlot, 44)
        oldSlot:hide()
        assert(calls == before and rows[1].questID == 17)
    """)


@pytest.mark.parametrize("failure", ["return false", "error('failed')"])
def test_failed_registration_cannot_leave_live_callback(lua, failure):
    lua.execute("install(); EllesmereUI.RegisterQuestTrackerRow=function(_,fn) late=fn; " + failure + " end")
    lua.execute("""
        assert(T.OnEnable(ctx) == false)
        late(slot, 17)
        assert(calls == 0 and #T.GetRows() == 0)
    """)


def test_offset_scale_and_visibility_are_live_without_timer(lua):
    lua.execute("""
        install()
        start()
        publish(17)
        local id = rows[1].rowId
        offset = 20
        assert(not T.IsCurrent(id, 17))
        sync()
        assert(rows[1].x == 340)
        offset = -40
        slot.x, slot.y = 400, 440
        slot:SetScale(0.8)
        assert(rows[1].x == 288 and rows[1].y == 352)
        slot.x = 401
        assert(not T.IsCurrent(id, 17))
        holder:SetPoint()
        assert(math.abs(rows[1].x - 288.8) < 0.001)
        line:hide()
        assert(#rows == 0 and not T.IsCurrent(id, 17))
        line:show()
        assert(#rows == 1)
        slot:hide(); assert(#rows == 0)
        slot:show(); assert(#rows == 1)
        slot.x = 2000
        slot:fire("OnSizeChanged")
        assert(#rows == 0)
    """)


def test_scroll_before_and_after_child_moves_clips_both_edges(lua):
    lua.execute("""
        install()
        start()
        publish(17)
        local id = rows[1].rowId
        view.offset = 15
        view:fire("OnVerticalScroll", 15)
        assert(rows[1].y == 365 and T.IsCurrent(id, 17))
        child.top, slot.y = 415, 365
        view:fire("OnVerticalScroll", 15)
        assert(rows[1].y == 365)
        view.offset = 40
        view:fire("OnVerticalScroll", 40)
        assert(#rows == 0)
        view.offset = 0
        view:fire("OnVerticalScroll", 0)
        assert(rows[1].y == 350)
        child.top, slot.y = 400, 310
        view:fire("OnVerticalScroll", 0)
        assert(#rows == 0)
        slot.y = 311
        view:fire("OnSizeChanged")
        assert(rows[1].y == 311)
        view:SetScrollChild(frame(view))
        assert(#rows == 0 and not T.IsCurrent(id, 17))
    """)


def test_intermediate_movement_stops_on_release_and_combat_rebinds(lua):
    lua.execute("""
        install()
        start()
        publish(17)
        local id = rows[1].rowId
        held = true
        holder:StartMoving()
        local stale = driver.OnUpdate
        slot.x = 323
        driver:OnUpdate()
        assert(rows[1].x == 323)
        slot.x, held = 336, false
        driver:OnUpdate()
        assert(not driver.OnUpdate and rows[1].x == 336)
        held = true
        holder:StartSizing()
        combat = true
        T.OnCombatStart()
        assert(not driver.OnUpdate and not T.IsCurrent(id, 17))
        local before = calls
        publish(23)
        slot.x = 343
        slot:fire("OnSizeChanged")
        assert(calls == before)
        combat = false
        T.OnCombatEnd()
        sync()
        assert(rows[1].questID == 23 and rows[1].x == 343)
        before = calls
        stale()
        assert(calls == before and not driver.OnUpdate)
    """)


def test_filters_invalid_ineligible_and_secret_assignments_before_limit(lua):
    lua.execute("""
        install()
        start()
        publish(17)
        local id = rows[1].rowId
        rows[1].x = 0
        assert(T.IsCurrent(id, 17) and T.GetRows()[1].x == 320)
        publish(999); assert(#rows == 0)
        publish(1.5); assert(#rows == 0)
        publish(17)
        slot.x = secret
        publish(17); assert(#rows == 0)
        slot.x = 320
        blocked[17] = true
        T.OnTargetsChanged(); sync()
        assert(#rows == 0)
        local seen = {}
        for i=1,35 do
            local parent = frame(child)
            parent.kind, parent.id = "quest", i
            local s = frame(parent)
            s.x, s.y = 200, 350
            notify(s, i)
        end
        assert(#rows == 32)
        for _, row in ipairs(rows) do
            assert(row.questID ~= 17 and not seen[row.rowId])
            seen[row.rowId] = true
        end
    """)


def test_host_replacement_retires_hooks_and_recovers_without_reloading_plugin(lua):
    lua.execute("""
        install()
        start()
        publish(17)
        local old, oldSlot, oldView = notify, slot, view
        install()
        sync()
        assert(#rows == 0 and registrations == 2)
        publish(42)
        assert(#rows == 1 and rows[1].questID == 42)
        local before = calls
        old(oldSlot, 12)
        oldView:fire("OnVerticalScroll", 4)
        oldSlot:hide()
        assert(calls == before)
    """)


def test_unlock_base_methods_and_objective_fold_follow_each_intermediate_step(lua):
    lua.execute("""
        install()
        local clip = frame(child)
        function line:GetPoint() return "TOPLEFT", clip end
        holder.SetPointBase, holder.SetScaleBase = holder.SetPoint, holder.SetScale
        start()
        publish(17)
        slot.x = 322
        holder:SetPointBase()
        assert(rows[1].x == 322)
        slot.scale, slot.y = 0.8, 430
        holder:SetScaleBase(0.8)
        assert(rows[1].y == 344)
        slot.y = 450
        clip:fire("OnSizeChanged")
        assert(rows[1].y == 360)
        assert(not driver.OnUpdate)
    """)
