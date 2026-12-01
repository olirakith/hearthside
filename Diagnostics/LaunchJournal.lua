local MS = _G.MS

-- The engine's launch journal, kept across /reload so a broken start can still be read after
-- the player fixed it: what the display said (physical size, UI size, scale) and where UIParent,
-- WorldFrame and the workspace stood at each engine signal. Numbers and state names only; the
-- last three sessions in MultiScreenForeverDB.launchJournal: the first 30 lines of each (the
-- start) and its latest 40 (what came last, a GPU crash an hour in). Post-hooks only:
-- it never changes what the engine does.
MS.LaunchJournal = { version = 1, keep = 3, head = 30, tail = 40, hooked = {} }
local J = MS.LaunchJournal

local function Read(object, method)
    if type(object) ~= "table" and type(object) ~= "userdata" then return nil end
    local fn = object[method]
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, object)
    return ok and tonumber(value) or nil
end

local function Clock()
    local ok, value = pcall(_G.GetTime)
    return ok and tonumber(value) or 0
end

local function Edges(frame)
    local left, right = Read(frame, "GetLeft"), Read(frame, "GetRight")
    if not left or not right then return "-" end
    return string.format("%.0f-%.0f", left, right)
end

function J:Geometry()
    local physical = "-"
    if type(_G.GetPhysicalScreenSize) == "function" then
        local ok, width, height = pcall(_G.GetPhysicalScreenSize)
        if ok and tonumber(width) then physical = string.format("%dx%d", width, height or 0) end
    end
    local ok, width = pcall(_G.GetScreenWidth)
    local okHeight, height = pcall(_G.GetScreenHeight)
    local screen = ok and okHeight and tonumber(width) and string.format("%.0fx%.0f", width, height or 0) or "-"
    local scale = Read(_G.UIParent, "GetEffectiveScale")
    local workspace = MS.Workspace and MS.Workspace.frame
    return string.format("phys=%s ui=%s s=%s UIP=%s WF=%s WS=%s rt=%s", physical, screen,
        scale and string.format("%.3f", scale) or "-", Edges(_G.UIParent), Edges(_G.WorldFrame),
        Edges(workspace), tostring(MS.Runtime and MS.Runtime.state or "-"))
end

-- The sessions live in the saved table once it exists; until then in memory.
function J:Session()
    if self.current and self.bound then return self.current end
    self.current = self.current or {}
    local db = _G.MultiScreenForeverDB
    if type(db) == "table" then
        local saved = db.launchJournal
        if type(saved) ~= "table" or saved.version ~= self.version or type(saved.sessions) ~= "table" then
            saved = { version = self.version, sessions = {} }
        end
        table.insert(saved.sessions, 1, self.current)
        while #saved.sessions > self.keep do table.remove(saved.sessions) end
        db.launchJournal = saved
        self.bound = true
    end
    return self.current
end

function J:Add(label, detail)
    local session = self:Session()
    -- Past the start, the oldest line after it gives way, and one marker says lines were dropped.
    if #session >= self.head + self.tail then
        table.remove(session, self.head + 2)
        session[self.head + 1] = "..."
    end
    session[#session + 1] = string.format("+%.1fs %s%s | %s", Clock() - (self.started or Clock()), tostring(label),
        detail and (" " .. tostring(detail)) or "", self:Geometry())
end

-- The same line a moment later, once the client has applied what it announced.
function J:Settle(label)
    local timer = _G.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        pcall(timer.After, .2, function() J:Add(label .. "+.2s") end)
    end
end

local function Short(value)
    if value == nil then return nil end
    local text = tostring(value)
    return #text > 40 and text:sub(1, 40) or text
end

function J:Hook(object, method, settle)
    if type(object) ~= "table" or type(object[method]) ~= "function" or type(_G.hooksecurefunc) ~= "function" then return end
    self.hooked[object] = self.hooked[object] or {}
    if self.hooked[object][method] then return end
    self.hooked[object][method] = pcall(_G.hooksecurefunc, object, method, function(_, first, second)
        pcall(J.Add, J, method, Short(first) and (Short(first) .. (Short(second) and ("," .. Short(second)) or "")))
        if settle then pcall(J.Settle, J, method) end
    end)
end

function J:Install()
    local runtime = MS.Runtime
    self:Hook(runtime, "CompleteEnable")
    self:Hook(runtime, "QueueRestore")
    self:Hook(runtime, "FailEnable")
    self:Hook(runtime, "RequestFailSafeDisable")
    self:Hook(runtime, "OnDisplayMetricsChanged", true)
    self:Hook(runtime, "RetryAfterMetrics")
    self:Hook(MS.UIParentViewport, "Apply")
    self:Hook(MS.UIParentViewport, "Restore")
    self:Hook(MS.UIParentMode, "Verify")
end

-- Lines for /ms diag: this session, then the earlier ones.
function J:Report()
    local db = _G.MultiScreenForeverDB
    local saved = type(db) == "table" and db.launchJournal
    local sessions = type(saved) == "table" and type(saved.sessions) == "table" and saved.sessions or { self.current or {} }
    local lines = {}
    for index, session in ipairs(sessions) do
        lines[#lines + 1] = index == 1 and "This session:" or string.format("Session -%d:", index - 1)
        for _, line in ipairs(session) do lines[#lines + 1] = "  " .. line end
        if #session == 0 then lines[#lines + 1] = "  -" end
    end
    return lines
end

if type(_G.CreateFrame) == "function" then
    local frame = _G.CreateFrame("Frame")
    for _, event in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "DISPLAY_SIZE_CHANGED",
        "UI_SCALE_CHANGED" }) do pcall(frame.RegisterEvent, frame, event) end
    frame:SetScript("OnEvent", function(_, event, name)
        if event == "ADDON_LOADED" then
            if name ~= "Hearthside" then return end
            J.started = J.started or Clock()
            J:Install()
            J:Add("LOADED")
            return
        end
        J:Install()
        J:Add(event)
        if event == "PLAYER_ENTERING_WORLD" then
            local timer = _G.C_Timer
            if type(timer) == "table" and type(timer.After) == "function" then
                pcall(timer.After, 3, function() J:Add("SETTLED") end)
            end
        elseif event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" then
            J:Settle(event)
        end
    end)
    J.frame = frame
end
