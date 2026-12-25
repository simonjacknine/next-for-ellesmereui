local addonName, NS = ...
local Tracker = {}
NS.Tracker = Tracker

local active, driver
local installed = setmetatable({}, {__mode="k"})
local EPSILON = 0.001

local function object(value)
    return NS.Readable(value) and type(value) == "table"
end

local function visible(frame)
    if not object(frame) or type(frame.IsVisible) ~= "function" then return false end
    local shown = frame:IsVisible()
    return NS.Readable(shown) and shown == true
end

local registrations = setmetatable({}, {__mode="k"})
local strata = {BACKGROUND=true, LOW=true, MEDIUM=true, HIGH=true, DIALOG=true}

local function host()
    local api = _G.EllesmereUI
    if object(api) and NS.Readable(api.RegisterQuestTrackerRow)
        and type(api.RegisterQuestTrackerRow) == "function" then return api end
end

function Tracker.IsAvailable()
    local ok, api = pcall(host)
    return ok and api ~= nil
end

local function stop(state)
    if state and state.drag then
        state.drag = nil
        driver:SetScript("OnUpdate", nil)
    end
end

local function sync(state)
    if state == active and not state.combat and not InCombatLockdown() then
        state.ctx.SyncRows()
    end
end

-- Native moves have no per-position event. The sampler belongs to just
-- this gesture and activation, including when a release happens off-frame.
local function startDrag(frame)
    local state = active
    if not state or frame ~= state.holder or state.combat or InCombatLockdown() then return end
    local function step()
        if active ~= state or state.drag ~= step then return end
        if InCombatLockdown() or not visible(frame)
            or (IsMouseButtonDown and not IsMouseButtonDown()) then stop(state) end
        sync(state)
    end
    state.drag = step
    driver:SetScript("OnUpdate", step)
    sync(state)
end

local function stopDrag(frame)
    if active and active.holder == frame then
        stop(active)
        sync(active)
    end
end

local function events(state)
    driver = driver or CreateFrame("Frame", nil, UIParent)
    driver:SetScript("OnEvent", function() sync(state) end)
    driver:RegisterEvent("UI_SCALE_CHANGED")
    driver:RegisterEvent("DISPLAY_SIZE_CHANGED")
end

local function changed(frame)
    if active and active.watching[frame] then sync(active) end
end

local function scroll(view, value)
    local state = active
    if not state or not state.watching[view] or state.combat or InCombatLockdown() then return end
    state.scrolling, state.offset = view, value
    sync(state)
    state.offset = nil
end

local function watch(state, frame, kind)
    if not object(frame) or frame == UIParent then return end
    state.watching[frame] = true
    if installed[frame] then return end
    installed[frame] = true
    if type(frame.HookScript) == "function" then
        frame:HookScript("OnHide", kind == "holder" and stopDrag or changed)
        frame:HookScript("OnShow", changed)
        frame:HookScript("OnSizeChanged", changed)
        if kind == "view" then frame:HookScript("OnVerticalScroll", scroll) end
    end
    local function hook(name, fn)
        if type(hooksecurefunc) == "function" and type(frame[name]) == "function" then
            hooksecurefunc(frame, name, fn or changed)
        end
    end
    hook("SetPoint")
    hook("SetScale")
    if kind == "holder" then
        hook("SetPointBase")
        hook("SetScaleBase")
        hook("StartMoving", startDrag)
        hook("StartSizing", startDrag)
        hook("StopMovingOrSizing", stopDrag)
    elseif kind == "view" then
        hook("SetScrollChild")
    elseif kind == "slot" then
        hook("SetFrameLevel")
        hook("SetFrameStrata")
    end
end

-- A scroll event may arrive before the child frame reflects the offset.
-- Subtract movement already present in the measured coordinates.
local function bounds(state, view, child)
    if not visible(view) or not visible(child) or view:GetScrollChild() ~= child then return end
    local scale = NS.Scale(view)
    local top, bottom = view:GetTop(), view:GetBottom()
    if not scale or not NS.Number(top) or not NS.Number(bottom) or top <= bottom then return end
    local shift = 0
    if view.GetVerticalScroll then
        local offset = view:GetVerticalScroll()
        if state.scrolling == view and NS.Number(state.offset) then offset = state.offset end
        if not NS.Number(offset) then return end
        -- A resize can change the clip without moving the child. Only
        -- compensate for scrolling, including a reversal back to zero.
        if offset ~= 0 or state.scrolling == view then
            local childTop, childScale = child:GetTop(), NS.Scale(child)
            if not NS.Number(childTop) or not childScale then return end
            shift = (top + offset) * scale - childTop * childScale
            if math.abs(shift) <= EPSILON then state.scrolling = nil end
        end
    end
    return {top=top * scale, bottom=bottom * scale, shift=shift, child=child}
end

local function parent(f)
    if object(f) and f ~= UIParent and f.GetParent then return f:GetParent() end
end

local function spacing(ctx)
    local settings = ctx.GetSettings()
    if object(settings) and NS.Integer(settings.offset, -240, 240) then return settings.offset end
    return 0
end

local function measure(state, item, offset, areas)
    local slot, id = item.slot, item.id
    if not id or not visible(slot) or not state.ctx.HasTarget(id, false) then return end
    local line = parent(slot)
    if line ~= item.line then return end
    local area
    if object(line) and line ~= UIParent then
        if not visible(line) or not NS.Readable(line.kind) or not NS.Readable(line.id) then return end
        if line.kind ~= nil and (line.kind ~= "quest" or line.id ~= id) then return end
        local child = parent(line)
        local view = parent(child)
        if object(view) and view.GetScrollChild then
            if state.holder and parent(view) ~= state.holder then return end
            area = areas[view]
            if area == nil then
                area = bounds(state, view, child) or false
                areas[view] = area
            end
            if not area or area.child ~= child then return end
        elseif item.view or state.holder then return end
    elseif item.view or state.holder then return end
    local x, y = slot:GetCenter()
    local scale, level, layer = NS.Scale(slot), slot:GetFrameLevel(), slot:GetFrameStrata()
    if not scale or not NS.Number(x) or not NS.Number(y) or not NS.Integer(level, 0, 10000)
        or not NS.Readable(layer) or not strata[layer] then return end
    -- The historical button is 22 UIParent units. Spacing is in slot units.
    x, y = (x + offset) * scale, y * scale
    if area then
        y = y + area.shift
        if y + 11 > area.top + EPSILON or y - 11 < area.bottom - EPSILON then return end
    end
    if NS.InBounds(x, y, 22) then
        return {rowId=item.key, questID=id, x=x, y=y, size=22, level=level, strata=layer}
    end
end

local function observe(state, item)
    if item.assigned then
        item.line, item.assigned = parent(item.slot), nil
    end
    local line = item.line
    local child = parent(line)
    local view = parent(child)
    watch(state, item.slot, "slot")
    watch(state, line)
    if object(view) and view.GetScrollChild then
        item.view = view
        watch(state, child)
        watch(state, view, "view")
        -- During an objective fold a title can hang from the moving clip.
        if line.GetPoint then
            local _, anchor = line:GetPoint(1)
            if object(anchor) and parent(anchor) == child then watch(state, anchor) end
        end
    end
end

-- EUI has one permanent registration per addon ID. Capture only the token,
-- never a Connect context, in the callback retained by the host.
local function assign(token, slot, id)
    local state = active
    if not state or state.token ~= token or host() ~= state.api
        or state.api.RegisterQuestTrackerRow ~= token.register or not object(slot) then return end
    local item = state.bySlot[slot]
    if not item then
        item = {key="ellesmere:" .. (#state.items + 1), slot=slot}
        state.bySlot[slot] = item
        state.items[#state.items + 1] = item
    end
    item.id = NS.Integer(id) and id or nil
    item.assigned = true
    if not state.enabling then sync(state) end
end

local function attach(state, api)
    local register = api.RegisterQuestTrackerRow
    local token = registrations[api]
    local first = not token or token.register ~= register
    if first then token = {register=register} end
    state.api, state.token, state.enabling = api, token, true
    state.items, state.bySlot, state.watching = {}, {}, {}
    if first then
        local ok, accepted = pcall(register, addonName, function(...) assign(token, ...) end, 26)
        if not ok or not NS.Readable(accepted) or accepted ~= true then return false end
        registrations[api] = token
    elseif type(api.RefreshQuestTrackerRows) == "function" then
        if not pcall(api.RefreshQuestTrackerRows) then return false end
    end
    state.enabling = nil
    return active == state
end

function Tracker.OnEnable(ctx)
    local api = host()
    if not api or InCombatLockdown() or type(ctx.HasTarget) ~= "function" then return false end
    local state = {ctx=ctx}
    active = state
    if not attach(state, api) then active = nil; return false end
    events(state)
    return true
end

function Tracker.OnDisable()
    stop(active)
    active = nil
    if driver then
        driver:UnregisterAllEvents()
        driver:SetScript("OnEvent", nil)
    end
end

function Tracker.OnCombatStart()
    if active then
        active.combat, active.slots, active.scrolling = true, nil, nil
        stop(active)
    end
end

function Tracker.OnCombatEnd()
    if active then active.combat = nil end
end

function Tracker.OnTargetsChanged()
    if active then active.slots = nil end
end

function Tracker.GetRows()
    local state = active
    if not state or state.combat or InCombatLockdown() then return {} end
    state.slots, state.watching = nil, {}
    local api = host()
    if not api then
        stop(state)
        state.api, state.token = nil, nil
        return {}
    end
    if api ~= state.api or api.RegisterQuestTrackerRow ~= state.token.register then
        stop(state)
        if not attach(state, api) then
            state.api, state.token = nil, nil
            error("EllesmereUI registration failed")
        end
    end
    local holder = _G.EUI_CustomQuestTracker
    if not NS.Readable(holder) then return {} end
    if state.holder ~= holder then stop(state) end
    state.holder = holder
    watch(state, holder, "holder")
    local rows, slots, areas = {}, {}, {}
    local offset = spacing(state.ctx)
    for _, item in ipairs(state.items) do
        observe(state, item)
        local row = measure(state, item, offset, areas)
        if row then
            rows[#rows + 1] = row
            slots[item.key] = {item=item, questID=row.questID, x=row.x, y=row.y,
                level=row.level, size=row.size, strata=row.strata}
            if #rows == 32 then break end
        end
    end
    if active ~= state then return {} end
    state.slots = slots
    return rows
end

local function same(a, b)
    return b ~= nil and a.questID == b.questID and a.level == b.level
        and a.strata == b.strata and a.size == b.size
        and math.abs(a.x - b.x) <= EPSILON and math.abs(a.y - b.y) <= EPSILON
end

local function current(rowId, questID)
    local state = active
    if not state or state.combat or InCombatLockdown() or not state.slots
        or host() ~= state.api or state.api.RegisterQuestTrackerRow ~= state.token.register
        or state.holder ~= _G.EUI_CustomQuestTracker then return false end
    local slot = state.slots[rowId]
    if not slot or slot.questID ~= questID then return false end
    return same(slot, measure(state, slot.item, spacing(state.ctx), {}))
end

function Tracker.IsCurrent(rowId, questID)
    if not NS.Readable(rowId) or not NS.Integer(questID) then return false end
    local ok, result = pcall(current, rowId, questID)
    return ok and result == true
end
