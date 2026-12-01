local MS = _G.MS

-- The bosses beaten during this visit of a dungeon, from what the game announces while the player
-- is there, with the time spent, the experience from monsters and the money gained since the door.
-- Kept in the saved data, so a reload or a disconnection does not lose them.
MS.JourneyDungeonRun = { SAME_KILL = 120, KEEP = { party = 30 * 60, raid = 24 * 3600 } }
local Run = MS.JourneyDungeonRun
local Dungeons = MS.JourneyDungeons

local function Now() return type(_G.time) == "function" and time() or 0 end
local function Me() return type(_G.UnitGUID) == "function" and UnitGUID("player") or nil end
-- The client writes a curly apostrophe, the table a straight one.
local function Plain(name) return type(name) == "string" and (name:gsub("\226\128\153", "'")) or nil end
local function Hidden(value) return type(_G.issecretvalue) == "function" and issecretvalue(value) end

local function Store()
    local db = MS.Database and MS.Database:Get()
    return db and type(db.journey) == "table" and db.journey or nil
end

-- The visit in progress, if it is of this dungeon and by this character.
function Run:Get(dungeon)
    local store = Store()
    local run = store and store.dungeonRun
    if type(run) ~= "table" or type(run.kills) ~= "table" or not dungeon then return nil end
    if run.id ~= dungeon.id or run.who ~= Me() then return nil end
    return run
end

function Run:Drop()
    local store = Store()
    if store then store.dungeonRun = nil end
end

function Run:Record(encounterID, name)
    if Hidden(encounterID) or Hidden(name) then return end
    local dungeon, store = Dungeons:Current(), Store()
    if not dungeon or not store or type(encounterID) ~= "number" then return end
    local run, now = self:Get(dungeon), Now()
    local before = run and run.kills[encounterID]
    if before and math.abs(now - before.at) < self.SAME_KILL then return end -- announced twice
    -- A boss beaten again is a new visit.
    if not run or before then
        run = self:New(dungeon)
        store.dungeonRun = run
    end
    run.at = now
    run.kills[encounterID] = { at = now, name = type(name) == "string" and name or nil }
    -- A boss of one wing tells which wing the player is in: its plan and its bosses come up.
    local wing = Dungeons:Wing(dungeon.id, encounterID)
    local plan = MS.JourneyDungeonMap
    if wing and plan then
        plan.floors[dungeon.id] = wing
        if plan.drawn == dungeon then plan:SetFloor(wing) end
    end
    local map = MS.MapView
    if map and map.active and map.RenderSidebar then pcall(map.RenderSidebar, map) end
end

function Run:New(dungeon)
    local now = Now()
    return { id = dungeon.id, name = dungeon.name, who = Me(), raid = dungeon.raid, kills = {}, since = now, at = now,
        xp = 0, money = 0 }
end

-- On the way in: a visit of another dungeon, or one left too long ago, is over; a new one starts.
function Run:Enter()
    local dungeon, store = Dungeons:Current(), Store()
    self.money = self:Money()
    self.insideID = dungeon and dungeon.id or nil
    if not dungeon or not store then return end
    local run = store.dungeonRun
    if type(run) == "table" and (not self:Get(dungeon) or Now() - (run.at or 0) > (run.raid and self.KEEP.raid or self.KEEP.party)) then
        self:Drop()
    end
    if not self:Get(dungeon) then store.dungeonRun = self:New(dungeon) end
end

function Run:Money()
    local ok, money = false, nil
    if type(_G.GetMoney) == "function" then ok, money = pcall(GetMoney) end
    return ok and type(money) == "number" and money or nil
end

-- Money gained inside counts; money spent does not take it back.
function Run:OnMoney()
    local before, now = self.money, self:Money()
    self.money = now
    local run = self:Get(Dungeons:Current())
    if not run or not before or not now or now <= before then return end
    run.money = (run.money or 0) + now - before
    self:Changed()
end

-- "X dies, you gain N experience" in the client's words; a kill's line, never a quest's.
function Run:ExperienceOf(text)
    if Hidden(text) or type(text) ~= "string" then return nil end
    for _, key in ipairs({ "COMBATLOG_XPGAIN_FIRSTPERSON", "COMBATLOG_XPGAIN_FIRSTPERSON_UNNAMED" }) do
        local format = _G[key]
        if type(format) == "string" then
            local pattern = "^" .. format:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", ".-"):gsub("%%d", "(%%d+)")
            local value = text:match(pattern)
            if value then return tonumber(value) end
        end
    end
    local value = text:match("(%d+)")
    return value and tonumber(value) or nil
end

function Run:OnExperience(text)
    local run = self:Get(Dungeons:Current())
    local gained = run and self:ExperienceOf(text)
    if not gained then return end
    run.xp = (run.xp or 0) + gained
    self:Changed()
end

function Run:Changed()
    local tracker = MS.JourneyDungeonTracker
    if tracker and tracker.Refresh then pcall(tracker.Refresh, tracker) end
end

-- On the way out, by the door, a reload or a disconnection: the visit stays open from now on.
function Run:Leave()
    local run = self:Get(Dungeons:Current())
    if run then run.at = Now() end
end

-- Which copy of the dungeon a creature belongs to, from its GUID
-- ("Creature-0-server-instance-copy-npc-spawn"): the instance and the copy, else nil.
function Run:Copy(unit)
    if type(_G.UnitGUID) ~= "function" then return nil end
    local ok, guid = pcall(UnitGUID, unit)
    if not ok or Hidden(guid) or type(guid) ~= "string" then return nil end
    local kind, instance, copy = guid:match("^(%a+)%-%d+%-%d+%-(%d+)%-(%d+)%-")
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    return tonumber(instance), copy
end

-- A visit kept from before (half an hour out, a reload) ends as soon as a creature around belongs
-- to another copy of the dungeon: it was reset, by the game or by the group leader.
function Run:Seen(unit)
    if not self.insideID then return end
    local instance, copy = self:Copy(unit)
    if instance ~= self.insideID or not copy then return end
    local dungeon, store = Dungeons:Current(), Store()
    local run = dungeon and dungeon.id == instance and self:Get(dungeon)
    if not run or run.copy == copy then return end
    if run.copy == nil then run.copy = copy; return end
    store.dungeonRun = self:New(dungeon)
    store.dungeonRun.copy = copy
    self:Changed()
    local map = MS.MapView
    if map and map.active and map.RenderSidebar then pcall(map.RenderSidebar, map) end
end

-- The game's own words for "this dungeon has been reset".
function Run:OnSystemMessage(text)
    if Hidden(text) or type(text) ~= "string" then return end
    local store = Store()
    local run = store and store.dungeonRun
    local format = _G.INSTANCE_RESET_SUCCESS
    if type(run) ~= "table" or type(run.name) ~= "string" or type(format) ~= "string" then return end
    if text == format:gsub("%%s", (run.name:gsub("%%", "%%%%"))) then self:Drop() end
end

-- The list to show: { id, name, beaten }, the known encounters then any other the game announced.
-- Beaten only inside: seen from elsewhere, the plan shows every boss of a visit yet to come.
function Run:Bosses(dungeon, wing)
    local current = Dungeons:Current()
    local run = current and current.id == dungeon.id and self:Get(dungeon) or nil
    local kills, list, used, done = run and run.kills or {}, {}, {}, 0
    local french = type(_G.GetLocale) == "function" and GetLocale() == "frFR"
    local function Beaten(id, english, name)
        if kills[id] then return id end
        for other, kill in pairs(kills) do -- another ID for the same encounter
            local known = Plain(kill.name)
            if known and (known == english or known == name) then return other end
        end
    end
    local shown = {}
    for _, boss in ipairs(Dungeons:Encounters(dungeon.id, wing)) do shown[boss] = true end
    -- Every known encounter claims its kill, so another wing's boss is not listed as unknown.
    for _, boss in ipairs(Dungeons:Encounters(dungeon.id)) do
        local name = french and boss[3] or boss[2]
        local kill = Beaten(boss[1], boss[2], name)
        if kill then used[kill] = true; name = kills[kill].name or name end
        if shown[boss] then
            if kill then done = done + 1 end
            list[#list + 1] = { id = boss[1], name = name, english = boss[2], npcID = boss[5], beaten = kill ~= nil }
        end
    end
    local others = {}
    for id, kill in pairs(kills) do
        if not used[id] and kill.name then others[#others + 1] = { id = id, name = kill.name, beaten = true } end
    end
    table.sort(others, function(a, b) return a.id < b.id end)
    for _, boss in ipairs(others) do list[#list + 1] = boss; done = done + 1 end
    return list, done
end

Run.events = CreateFrame("Frame")
for _, event in ipairs({ "ENCOUNTER_END", "BOSS_KILL", "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD", "CHAT_MSG_SYSTEM",
    "PLAYER_MONEY", "CHAT_MSG_COMBAT_XP_GAIN", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED" }) do
    pcall(Run.events.RegisterEvent, Run.events, event)
end
Run.events:SetScript("OnEvent", function(_, event, id, name, _, _, success)
    if event == "ENCOUNTER_END" then
        if not Hidden(success) and success == 1 then Run:Record(id, name) end
    elseif event == "BOSS_KILL" then
        Run:Record(id, name)
    elseif event == "PLAYER_ENTERING_WORLD" then
        Run:Enter()
    elseif event == "PLAYER_LEAVING_WORLD" then
        Run:Leave()
    elseif event == "PLAYER_MONEY" then
        Run:OnMoney()
    elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
        Run:OnExperience(id)
    elseif event == "PLAYER_TARGET_CHANGED" then
        Run:Seen("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        Run:Seen("mouseover")
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        Run:Seen(id)
    else
        Run:OnSystemMessage(id)
    end
end)
