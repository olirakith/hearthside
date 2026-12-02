local MS = _G.MS

-- The people of the Contacts tab: friends, Battle.net friends on Forever and the guild, as one
-- list grouped for playing (near you, online elsewhere, offline). Nothing is sent: everything
-- comes from the game's own lists. Hearthside keeps, per person, the last character it saw them
-- play and the player's own note, so an offline friend still says who they are.
-- Battle.net friends who are not on Forever (in the app, another game, never seen here) are
-- hidden unless the player asks for them.
MS.JourneyContacts = { version = 0, stale = 5, keep = 400, noteMax = 500, levelSpan = 3 }
local C = MS.JourneyContacts

local function Readable(value)
    if value == nil then return nil end
    local check = _G.canaccessvalue
    if type(check) == "function" then
        local ok, accessible = pcall(check, value)
        if not ok or not accessible then return nil end
    end
    return value
end
local function First(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    if ok then return Readable(value) end
end
local function Text(value) value = Readable(value); return type(value) == "string" and value ~= "" and value or nil end
local function Now() return tonumber(First(_G.time)) or 0 end
C.Now = Now
local function Fellows() return MS.JourneyFellows end

-- Battle.net names a friend's zone in their own client's language, mostly English: the uiMapID
-- of each zone by its English name, so the zone is drawn in the player's language and found on
-- the map.
C.ENGLISH = {
    ["Durotar"] = 1411, ["Mulgore"] = 1412, ["The Barrens"] = 1413, ["Alterac Mountains"] = 1416,
    ["Arathi Highlands"] = 1417, ["Badlands"] = 1418, ["Blasted Lands"] = 1419, ["Tirisfal Glades"] = 1420,
    ["Silverpine Forest"] = 1421, ["Western Plaguelands"] = 1422, ["Eastern Plaguelands"] = 1423,
    ["Hillsbrad Foothills"] = 1424, ["The Hinterlands"] = 1425, ["Dun Morogh"] = 1426, ["Searing Gorge"] = 1427,
    ["Burning Steppes"] = 1428, ["Elwynn Forest"] = 1429, ["Deadwind Pass"] = 1430, ["Duskwood"] = 1431,
    ["Loch Modan"] = 1432, ["Redridge Mountains"] = 1433, ["Stranglethorn Vale"] = 1434, ["Swamp of Sorrows"] = 1435,
    ["Westfall"] = 1436, ["Wetlands"] = 1437, ["Teldrassil"] = 1438, ["Darkshore"] = 1439, ["Ashenvale"] = 1440,
    ["Thousand Needles"] = 1441, ["Stonetalon Mountains"] = 1442, ["Desolace"] = 1443, ["Feralas"] = 1444,
    ["Dustwallow Marsh"] = 1445, ["Tanaris"] = 1446, ["Azshara"] = 1447, ["Felwood"] = 1448,
    ["Un'Goro Crater"] = 1449, ["Moonglade"] = 1450, ["Silithus"] = 1451, ["Winterspring"] = 1452,
    ["Stormwind City"] = 1453, ["Orgrimmar"] = 1454, ["Ironforge"] = 1455, ["Thunder Bluff"] = 1456,
    ["Darnassus"] = 1457, ["Undercity"] = 1458,
    ["Eversong Woods"] = 1941, ["Ghostlands"] = 1942, ["Azuremyst Isle"] = 1943, ["Hellfire Peninsula"] = 1944,
    ["Zangarmarsh"] = 1946, ["The Exodar"] = 1947, ["Shadowmoon Valley"] = 1948, ["Blade's Edge Mountains"] = 1949,
    ["Bloodmyst Isle"] = 1950, ["Nagrand"] = 1951, ["Terokkar Forest"] = 1952, ["Netherstorm"] = 1953,
    ["Silvermoon City"] = 1954, ["Shattrath City"] = 1955,
}

local function MapName(mapID)
    local map = _G.C_Map
    local info = type(map) == "table" and First(map.GetMapInfo, mapID)
    return type(info) == "table" and Text(info.name) or nil
end

-- A zone as any list writes it: its map and its name in the player's language.
function C:Zone(name)
    name = Text(name)
    if not name then return nil, nil end
    local fellows = Fellows()
    local mapID = fellows and fellows.ZoneMap and fellows:ZoneMap(name) or self.ENGLISH[name]
    return mapID, mapID and MapName(mapID) or name
end

local function ClassFile(localized, file)
    file = Text(file)
    if file then return file:upper() end
    localized = Text(localized)
    if not localized then return nil end
    for _, list in ipairs({ _G.LOCALIZED_CLASS_NAMES_MALE, _G.LOCALIZED_CLASS_NAMES_FEMALE }) do
        for key, value in pairs(type(list) == "table" and list or {}) do
            if value == localized then return key end
        end
    end
end

-- What Hearthside keeps, account-wide: { version, people = { [key] = { name, class, level, zone,
-- seen, note, char } } }. A Battle.net friend's key is "bn:" and their BattleTag; their entry
-- names the last character seen ("char"), whose own entry holds the details.
function C:Store()
    local db = MS.Database and MS.Database.Get and MS.Database:Get()
    if type(db) ~= "table" then
        self.scratch = self.scratch or { version = 1, people = {} }
        return self.scratch
    end
    db.journey = type(db.journey) == "table" and db.journey or {}
    local store = db.journey.contacts
    if type(store) ~= "table" or store.version ~= 1 then store = { version = 1, people = {} } end
    if type(store.people) ~= "table" then store.people = {} end
    db.journey.contacts = store
    return store
end

function C:Person(key, create)
    if type(key) ~= "string" then return nil end
    local people = self:Store().people
    local person = people[key]
    if type(person) ~= "table" then
        if not create then return nil end
        person = {}
        people[key] = person
    end
    return person
end

-- Oldest first goes, but never a note.
function C:Prune()
    local people, list = self:Store().people, {}
    for key, person in pairs(people) do
        if type(person) ~= "table" then people[key] = nil
        elseif not person.note and not person.aside then list[#list + 1] = { key = key, seen = tonumber(person.seen) or 0 } end
    end
    local extra = 0
    for _ in pairs(people) do extra = extra + 1 end
    extra = extra - self.keep
    if extra <= 0 then return end
    table.sort(list, function(a, b) return a.seen < b.seen end)
    for index = 1, math.min(extra, #list) do people[list[index].key] = nil end
end

function C:Note(contact)
    local person = contact and self:Person(contact.noteKey)
    return person and person.note or nil
end

function C:SetNote(contact, text)
    if not contact or not contact.noteKey then return false end
    text = type(text) == "string" and text:gsub("^%s+", ""):gsub("%s+$", "") or ""
    if #text > self.noteMax then text = text:sub(1, self.noteMax) end
    local person = self:Person(contact.noteKey, true)
    person.note = text ~= "" and text or nil
    if not person.note and not person.seen and not person.char then self:Store().people[contact.noteKey] = nil end
    contact.note = person.note
    self.version = self.version + 1
    return true
end

-- Reading the game's lists -------------------------------------------------------------------

local function MyZone()
    return Text(First(_G.GetRealZoneText)) or Text(First(_G.GetZoneText))
end

function C:Collect()
    if not self.harvestedAt or Now() - self.harvestedAt >= 60 then self:Harvest() end
    self.session = self.session or { online = {} }
    local fellows = Fellows()
    local Key = fellows and fellows.Key or function(name) return Text(name) and Text(name):lower() end
    local Display = fellows and fellows.Display or Text
    local Address = fellows and fellows.Address or Text
    local mine = fellows and fellows.MyKey and fellows:MyKey()
    local now = Now()
    local byKey, hidden = {}, {}

    local function Entry(key)
        local entry = byKey[key]
        if not entry then entry = { key = key, noteKey = key }; byKey[key] = entry end
        return entry
    end
    local function Character(name, class, level, zone, online)
        local key = Key(name)
        if not key or key == mine then return nil end
        local entry = Entry(key)
        entry.name = entry.name or Display(name)
        entry.address = entry.address or Address(name)
        entry.class = entry.class or class
        entry.level = entry.level or tonumber(level)
        if online then
            entry.online = true
            if not entry.mapID then entry.mapID, entry.zone = self:Zone(zone) end
        end
        return entry
    end

    -- Friends list.
    local list = _G.C_FriendList
    local count = type(list) == "table" and tonumber(First(list.GetNumFriends)) or 0
    for index = 1, math.min(count, 100) do
        local info = First(list.GetFriendInfoByIndex, index)
        if type(info) == "table" then
            local online = Readable(info.connected) == true
            local entry = Character(Readable(info.name), ClassFile(Readable(info.className)), Readable(info.level),
                Readable(info.area), online)
            if entry then
                entry.friend = true
                entry.afk, entry.dnd = Readable(info.afk) == true or nil, Readable(info.dnd) == true or nil
            end
        end
    end

    -- Battle.net: the Forever account of each friend, whichever one has the focus.
    local bnet = _G.C_BattleNet
    local project = Readable(_G.WOW_PROJECT_ID)
    local total = tonumber(First(_G.BNGetNumFriends)) or 0
    for index = 1, math.min(total, 200) do
        local account = type(bnet) == "table" and First(bnet.GetFriendAccountInfo, index)
        if type(account) == "table" then
            local tag = Text(account.battleTag)
            local game
            local games = tonumber(First(bnet.GetFriendNumGameAccounts, index)) or 0
            for slot = 1, math.min(games, 10) do
                local candidate = First(bnet.GetFriendGameAccountInfo, index, slot)
                if type(candidate) == "table" and Readable(candidate.isOnline) == true and Readable(candidate.clientProgram) == "WoW"
                    and (project == nil or Readable(candidate.wowProjectID) == project) then game = candidate; break end
            end
            local focus = Readable(account.gameAccountInfo)
            if not game and type(focus) == "table" and Readable(focus.isOnline) == true and Readable(focus.clientProgram) == "WoW"
                and (project == nil or Readable(focus.wowProjectID) == project) then game = focus end
            local personKey = tag and "bn:" .. tag
            local person = personKey and self:Person(personKey)
            local entry
            if game then
                entry = Character(Readable(game.characterName), ClassFile(Readable(game.className), Readable(game.classFilename)),
                    Readable(game.characterLevel), Readable(game.areaName), true)
                if entry then
                    entry.gameAccountID = Readable(game.gameAccountID)
                    entry.afk = Readable(account.isAFK) == true or Readable(game.isGameAFK) == true or nil
                    entry.dnd = Readable(account.isDND) == true or Readable(game.isGameBusy) == true or nil
                    if personKey then
                        person = self:Person(personKey, true)
                        person.char, person.seen = entry.key, now
                    end
                end
            elseif person and person.char and person.char ~= mine then
                local known = self:Person(person.char)
                entry = Entry(person.char)
                if known then
                    entry.name = entry.name or known.name
                    entry.address = entry.address or Address(known.name)
                    entry.class, entry.level = entry.class or known.class, entry.level or known.level
                    entry.lastZone = entry.lastZone or known.zone
                end
            end
            if entry then
                entry.bnet, entry.bnID, entry.accountName = true, Readable(account.bnetAccountID), Readable(account.accountName)
                entry.noteKey = personKey or entry.key
                entry.lastOnline = entry.online and now or tonumber(Readable(account.lastOnlineTime)) or entry.lastOnline
            else
                -- In the app, another game, or never seen on Forever.
                local online = type(focus) == "table" and Readable(focus.isOnline) == true
                hidden[#hidden + 1] = { key = personKey or ("bn#" .. index), noteKey = personKey, bnet = true, other = true,
                    bnID = Readable(account.bnetAccountID), accountName = Readable(account.accountName),
                    online = online or nil, program = type(focus) == "table" and Text(focus.clientProgram) or nil,
                    lastOnline = online and now or tonumber(Readable(account.lastOnlineTime)) }
            end
        end
    end

    -- The guild.
    if First(_G.IsInGuild) then
        local members = tonumber(First(_G.GetNumGuildMembers)) or 0
        local info = _G.GetGuildRosterInfo
        for index = 1, type(info) == "function" and math.min(members, 1000) or 0 do
            local ok, name, rank, _, level, _, zone, _, _, online, _, class = pcall(info, index)
            if ok then
                online = Readable(online) == true
                local entry = Character(Readable(name), ClassFile(nil, Readable(class)), Readable(level), Readable(zone), online)
                if entry then
                    entry.guild, entry.rank = true, Text(rank)
                    if not online and not entry.lastOnline then
                        local years, months, days, hours = 0, 0, 0, 0
                        local got = { pcall(_G.GetGuildRosterLastOnline, index) }
                        if got[1] then years, months, days, hours = tonumber(Readable(got[2])) or 0,
                            tonumber(Readable(got[3])) or 0, tonumber(Readable(got[4])) or 0, tonumber(Readable(got[5])) or 0 end
                        local ago = (((years * 365 + months * 30 + days) * 24) + hours) * 3600
                        if ago > 0 then entry.lastOnline = now - ago end
                    end
                end
            end
        end
    end

    -- Remember every character seen online; fill the offline ones from memory.
    local here = MyZone()
    local contacts = {}
    for key, entry in pairs(byKey) do
        local known = self:Person(key)
        if entry.online then
            known = self:Person(key, true)
            self:Notice(entry, known)
            known.name, known.class, known.level = entry.name or known.name, entry.class or known.class, entry.level or known.level
            known.zone, known.seen = entry.zone or known.zone, now
            entry.near = here ~= nil and entry.zone == here or nil
        elseif known then
            entry.name = entry.name or known.name
            entry.class, entry.level = entry.class or known.class, entry.level or known.level
            entry.lastZone = entry.lastZone or known.zone
            entry.lastOnline = entry.lastOnline or tonumber(known.seen)
        end
        entry.note = self:Note(entry)
        entry.tags = self:Tags(entry)
        entry.route = self:Route(key)
        entry.aside = self:Aside(entry) or nil
        if entry.name then contacts[#contacts + 1] = entry end
    end
    -- Companions of the road in none of the lists: the most recent ones.
    local mates = {}
    for key, person in pairs(self:Store().people) do
        if not byKey[key] and key ~= mine and type(person) == "table" and person.mate and Text(person.name) then
            local route = self:Route(key)
            if route and (route.seconds >= self.mateMinimum or #route.runs > 0) then
                mates[#mates + 1] = { key = key, noteKey = key, name = person.name, class = person.class,
                    level = tonumber(person.level), address = Address(person.name), companion = true, route = route }
            end
        end
    end
    table.sort(mates, function(a, b) return (a.route.last or 0) > (b.route.last or 0) end)
    local listed = {}
    for index, mate in ipairs(mates) do
        mate.aside = self:Aside(mate) or nil
        -- Set aside ones always stay listed: bringing them back must remain possible.
        if index <= self.mateShown or mate.aside then
            mate.note = self:Note(mate)
            mate.tags = self:Tags(mate)
            contacts[#contacts + 1] = mate
            listed[mate.key] = true
        end
    end
    -- Characters set aside that no list shows any more (left the guild, removed as a friend).
    for key, person in pairs(self:Store().people) do
        if type(person) == "table" and person.aside and not byKey[key] and not listed[key] and key ~= mine
            and not key:find("^bn:") and Text(person.name) then
            contacts[#contacts + 1] = { key = key, noteKey = key, name = person.name, class = person.class,
                level = tonumber(person.level), address = Address(person.name), aside = true,
                note = person.note, tags = self:Tags({ noteKey = key }) }
        end
    end
    for _, entry in ipairs(hidden) do
        entry.note, entry.tags, entry.aside = self:Note(entry), self:Tags(entry), self:Aside(entry) or nil
    end
    -- What this session saw, for the next comparison.
    local session = self.session
    session.online, session.seeded = {}, true
    for key, entry in pairs(byKey) do
        if entry.online then session.online[key] = true end
    end
    self:Prune()
    return contacts, hidden
end

-- News of your people ------------------------------------------------------------------------
-- Read from the game's lists as they change, tab open or not: a level gained, back online.
-- Where people go is theirs: no news of it. Nothing the game's own list does not show; nothing
-- sent. Kept two weeks, 80 at most.
C.newsKeep, C.newsDays, C.onlineQuiet, C.observeEvery = 80, 14, 1800, 15
local KINDS = { LEVEL = true, ONLINE = true }

function C:NewsOff() return self:Store().newsOff == true end

function C:SetNewsOff(off)
    self:Store().newsOff = off == true or nil
    self.version = self.version + 1
end

function C:News()
    local store = self:Store()
    if type(store.news) ~= "table" then store.news = {} end
    -- Zone news kept by the first version of this tab goes.
    for index = #store.news, 1, -1 do
        if type(store.news[index]) ~= "table" or not KINDS[store.news[index].kind] then table.remove(store.news, index) end
    end
    return store.news
end

function C:AddNews(entry, kind, at)
    local news, now = self:News(), at or Now()
    for _, item in ipairs(news) do
        if item.key == entry.key and item.kind == kind then
            if kind == "ONLINE" and now - (item.at or 0) < self.onlineQuiet then return nil end
            break
        end
    end
    local item = { at = now, key = entry.key, name = entry.name, class = entry.class, kind = kind,
        level = entry.level, zone = entry.zone }
    table.insert(news, 1, item)
    for index = #news, 1, -1 do
        if index > self.newsKeep or now - (tonumber(news[index].at) or 0) > self.newsDays * 86400 then table.remove(news, index) end
    end
    self.version = self.version + 1
    return item
end

-- Called for each online contact before the memory of them is updated.
function C:Notice(entry, known)
    if self:NewsOff() or self:Aside(entry) then return end
    local session = self.session
    if entry.level and tonumber(known.level) and entry.level > tonumber(known.level) then self:AddNews(entry, "LEVEL") end
    if session.seeded and not session.online[entry.key] then self:AddNews(entry, "ONLINE") end
end

function C:Unread()
    local seen, count = tonumber(self:Store().newsSeenAt) or 0, 0
    for _, item in ipairs(self:News()) do if (item.at or 0) > seen then count = count + 1 end end
    return count
end

function C:MarkRead() self:Store().newsSeenAt = Now() end

-- The tab shut: the lists are read at most every fifteen seconds, for the news only.
function C:Observe()
    if self.observing then return end
    local timer = _G.C_Timer
    if type(timer) ~= "table" or type(timer.After) ~= "function" then return end
    self.observing = true
    local wait = math.max(1, self.observeEvery - (Now() - (self.observedAt or 0)))
    timer.After(wait, function()
        C.observing = false
        C.observedAt = Now()
        pcall(C.Collect, C)
    end)
end

-- "Niveau 36 atteint", "Connexion": what happened, without the name.
function C.Sentence(item)
    local L = MS.L
    if item.kind == "LEVEL" then
        local top = tonumber(type(_G.GetMaxPlayerLevel) == "function" and First(_G.GetMaxPlayerLevel) or _G.MAX_PLAYER_LEVEL) or 60
        return string.format((item.level or 0) >= top and L.CONTACTS_NEWS_LEVEL_TOP or L.CONTACTS_NEWS_LEVEL, item.level or 0)
    end
    return L.CONTACTS_NEWS_ONLINE
end

-- Set aside ------------------------------------------------------------------------------------
-- People the player would rather not see ("ça ne matche pas"): they leave the groups for a folded
-- group of their own and bring no news. A character (not a Battle.net friend, whom the game
-- cannot ignore by name) also goes on the game's ignore list, and comes off it when brought back,
-- unless the player had ignored them before.

function C:Aside(contact)
    local person = contact and self:Person(contact.noteKey)
    return person ~= nil and person.aside ~= nil
end

function C:CanIgnore(contact)
    local list = _G.C_FriendList
    return contact ~= nil and not contact.bnet and not contact.other and contact.address ~= nil
        and type(list) == "table" and type(list.AddIgnore) == "function"
end

-- Where a character sits on the game's ignore list: its index and the name as the game wrote
-- it, false when absent, nil when the list cannot be read. The game keeps "First Surname" where
-- Hearthside ignores "First-Surname", so names are compared by key, never as typed.
local function IgnoreEntry(contact)
    local list = _G.C_FriendList
    if type(list) ~= "table" or type(list.GetNumIgnores) ~= "function" or type(list.GetIgnoreName) ~= "function" then
        return nil
    end
    local fellows = Fellows()
    local Key = fellows and fellows.Key or function(name) return Text(name) and Text(name):lower() end
    local wanted = Key(contact.address or contact.name)
    local count = tonumber(First(list.GetNumIgnores)) or 0
    for index = 1, math.min(count, 200) do
        local name = Text(First(list.GetIgnoreName, index))
        if name and Key(name) == wanted then return index, name end
    end
    return false
end

function C:SetAside(contact, on)
    if not contact or not contact.noteKey then return false end
    on = on == true
    local key = contact.noteKey
    local person = self:Person(key, on)
    if not person then return false end
    local list = _G.C_FriendList
    if on then
        person.aside = Now()
        -- A character's entry keeps who they are, to list them once no game list does.
        if not key:find("^bn:") then person.name, person.class = person.name or contact.name, person.class or contact.class end
        -- Someone the player ignored already stays theirs: never taken off when brought back.
        if self:CanIgnore(contact) and not IgnoreEntry(contact) and pcall(list.AddIgnore, contact.address) then
            person.ignored = true
        end
        -- Their news go with them.
        local news = self:News()
        for index = #news, 1, -1 do
            if news[index].key == contact.key then table.remove(news, index) end
        end
    else
        if person.ignored and contact.address and type(list) == "table" then
            local index, name = IgnoreEntry(contact)
            if index and type(list.DelIgnoreByIndex) == "function" then pcall(list.DelIgnoreByIndex, index)
            elseif index ~= false and type(list.DelIgnore) == "function" then pcall(list.DelIgnore, name or contact.address) end
        end
        person.aside, person.ignored = nil, nil
        if not person.note and not person.tags and not person.seen and not person.char and not person.mate then
            self:Store().people[key] = nil
        end
    end
    contact.aside = on or nil
    self.version = self.version + 1
    return true
end

-- Ignored on the game's list because Hearthside put them there.
function C:IgnoredByAside(contact)
    local person = contact and self:Person(contact.noteKey)
    return person ~= nil and person.aside ~= nil and person.ignored == true
end

-- Tags: the player's own words for a person, comma separated ("groupe du jeudi, forgeron").
function C:Tags(contact)
    local person = contact and self:Person(contact.noteKey)
    return person and type(person.tags) == "table" and person.tags or nil
end

function C:SetTags(contact, text)
    if not contact or not contact.noteKey then return false end
    local tags, seen = {}, {}
    for word in tostring(text or ""):gmatch("[^,]+") do
        word = word:gsub("^%s+", ""):gsub("%s+$", "")
        if word ~= "" and #tags < 6 and not seen[word:lower()] then
            seen[word:lower()] = true
            tags[#tags + 1] = word:sub(1, 30)
        end
    end
    local person = self:Person(contact.noteKey, true)
    person.tags = #tags > 0 and tags or nil
    if not person.tags and not person.note and not person.seen and not person.char then self:Store().people[contact.noteKey] = nil end
    contact.tags = person.tags
    self.version = self.version + 1
    return true
end

-- Companions of the road -----------------------------------------------------------------------
-- Parcours keeps fourteen days. The time spent with each group mate and the dungeons done
-- together are copied here, per day and per character of the player, so they last; reading a
-- day again only overwrites what it gave before. Old days fold into one number.
C.mateDays, C.mateDungeons, C.mateShown, C.mateMinimum = 90, 8, 30, 120

local function Mate(person)
    local mate = type(person.mate) == "table" and person.mate or { past = 0 }
    mate.daily = type(mate.daily) == "table" and mate.daily or {}
    mate.dungeons = type(mate.dungeons) == "table" and mate.dungeons or {}
    mate.past = tonumber(mate.past) or 0
    person.mate = mate
    return mate
end

function C:Harvest()
    local db = MS.Database and MS.Database.Get and MS.Database:Get()
    local logs = type(db) == "table" and type(db.journey) == "table" and db.journey.dayLog
    local fellows = Fellows()
    local Key = fellows and fellows.Key
    if type(logs) ~= "table" or not Key then return 0 end
    local Display = fellows.Display or Text
    local mine = fellows.MyKey and fellows:MyKey()
    local touched = {}
    for owner, log in pairs(logs) do
        local days = type(log) == "table" and log.days
        for dayKey, day in pairs(type(days) == "table" and days or {}) do
            if type(day) == "table" then
                local slot = tostring(dayKey) .. "|" .. tostring(owner)
                local lastAt = tonumber(day.lastAt)
                for name, data in pairs(type(day.companions) == "table" and day.companions or {}) do
                    local key = Key(name)
                    local seconds = type(data) == "table" and tonumber(data.seconds)
                    if key and key ~= mine and seconds and seconds > 0 then
                        local person = self:Person(key, true)
                        local mate = Mate(person)
                        mate.daily[slot] = seconds
                        if lastAt and lastAt >= (mate.last or 0) then
                            mate.last = lastAt
                            person.class = Text(data.class) or person.class
                            person.level = tonumber(data.level) or person.level
                        end
                        person.name = person.name or Display(name)
                        person.seen = math.max(tonumber(person.seen) or 0, lastAt or 0)
                        touched[key] = true
                    end
                end
                for _, e in ipairs(type(day.entries) == "table" and day.entries or {}) do
                    if type(e) == "table" and e.kind == "DUNGEON" and type(e.companions) == "table" then
                        local since = tonumber(e.since) or tonumber(e.at)
                        for _, name in ipairs(e.companions) do
                            local key = Key(name)
                            if key and key ~= mine and since then
                                local person = self:Person(key, true)
                                person.name = person.name or Display(name)
                                Mate(person).dungeons[tostring(since) .. "|" .. tostring(owner)] = { id = tonumber(e.id),
                                    name = Text(e.name), since = since, at = tonumber(e.at), done = e.done == true or nil,
                                    bosses = type(e.bosses) == "table" and #e.bosses or 0, total = tonumber(e.total) }
                                touched[key] = true
                            end
                        end
                    end
                end
            end
        end
    end
    local count = 0
    for key in pairs(touched) do
        count = count + 1
        local mate = Mate(self:Person(key))
        local slots = {}
        for slot in pairs(mate.daily) do slots[#slots + 1] = slot end
        table.sort(slots)
        for index = 1, #slots - self.mateDays do
            mate.past = mate.past + (tonumber(mate.daily[slots[index]]) or 0)
            mate.daily[slots[index]] = nil
        end
        local runs = {}
        for id, run in pairs(mate.dungeons) do runs[#runs + 1] = { id = id, since = type(run) == "table" and tonumber(run.since) or 0 } end
        table.sort(runs, function(a, b) return a.since > b.since end)
        for index = self.mateDungeons + 1, #runs do mate.dungeons[runs[index].id] = nil end
    end
    self.harvestedAt = Now()
    return count
end

-- { seconds, last, runs = { newest dungeon first } } or nil.
function C:Route(key)
    local person = self:Person(key)
    local mate = person and type(person.mate) == "table" and person.mate
    if not mate then return nil end
    local seconds = tonumber(mate.past) or 0
    for _, value in pairs(type(mate.daily) == "table" and mate.daily or {}) do seconds = seconds + (tonumber(value) or 0) end
    local runs = {}
    for _, run in pairs(type(mate.dungeons) == "table" and mate.dungeons or {}) do
        if type(run) == "table" and tonumber(run.since) then runs[#runs + 1] = run end
    end
    table.sort(runs, function(a, b) return a.since > b.since end)
    if seconds <= 0 and #runs == 0 then return nil end
    return { seconds = seconds, last = tonumber(mate.last) or (runs[1] and (runs[1].at or runs[1].since)), runs = runs }
end

-- "3 h 40", "25 min".
function C.Duration(seconds)
    seconds = tonumber(seconds)
    if not seconds or seconds < 60 then return nil end
    local L = MS.L
    if seconds < 3600 then return string.format(L.CONTACTS_DURATION_MIN, math.floor(seconds / 60)) end
    return string.format(L.CONTACTS_DURATION_HOURS, math.floor(seconds / 3600), math.floor(seconds % 3600 / 60))
end

-- Grouping, search and filters ---------------------------------------------------------------

C.GROUPS = { "NEAR", "ONLINE", "MATES", "OFFLINE", "OTHER", "ASIDE" }

function C.GroupOf(contact)
    if contact.aside then return "ASIDE" end
    if contact.other then return "OTHER" end
    if contact.companion then return "MATES" end
    if not contact.online then return "OFFLINE" end
    return contact.near and "NEAR" or "ONLINE"
end

local function Lower(text) return type(text) == "string" and text:lower() or "" end

function C:Matches(contact, filter, query, myLevel)
    if filter == "FRIENDS" and not (contact.friend or contact.bnet) then return false end
    if filter == "GUILD" and not contact.guild then return false end
    if filter == "MATES" and not contact.route then return false end
    if filter == "LEVEL" then
        if not (contact.online and contact.level and myLevel) then return false end
        if math.abs(contact.level - myLevel) > self.levelSpan then return false end
    end
    query = Lower(query)
    if query == "" then return true end
    -- Fields may be missing: no ipairs over them.
    local fields = { contact.name, contact.zone, contact.lastZone, contact.note, contact.rank,
        type(contact.tags) == "table" and table.concat(contact.tags, ",") or nil }
    for index = 1, 6 do
        if Lower(fields[index]):find(query, 1, true) then return true end
    end
    return false
end

-- { { group = "NEAR", list = { ... } }, ... } in the order of C.GROUPS, empty groups left out.
function C:Groups(contacts, hidden, options)
    options = options or {}
    local myLevel = tonumber(First(_G.UnitLevel, "player"))
    local buckets = {}
    local function Put(contact)
        if not self:Matches(contact, options.filter, options.query, myLevel) then return end
        local group = C.GroupOf(contact)
        buckets[group] = buckets[group] or {}
        table.insert(buckets[group], contact)
    end
    for _, contact in ipairs(contacts or {}) do Put(contact) end
    if options.others then
        for _, contact in ipairs(hidden or {}) do Put(contact) end
    end
    local result = {}
    for _, group in ipairs(self.GROUPS) do
        local list = buckets[group]
        if list then
            table.sort(list, function(a, b)
                if group == "MATES" then
                    local at, bt = a.route.last or 0, b.route.last or 0
                    if at ~= bt then return at > bt end
                elseif group == "OFFLINE" or group == "OTHER" then
                    local at, bt = a.lastOnline or 0, b.lastOnline or 0
                    if at ~= bt then return at > bt end
                elseif (a.friend or a.bnet) ~= (b.friend or b.bnet) then return (a.friend or a.bnet) == true end
                return Lower(a.name or a.accountName) < Lower(b.name or b.accountName)
            end)
            result[#result + 1] = { group = group, list = list }
        end
    end
    return result
end

-- "il y a 3 j": the coarsest unit that is not zero.
function C.Ago(seconds)
    seconds = tonumber(seconds)
    if not seconds or seconds < 0 then return nil end
    local L = MS.L
    if seconds < 3600 then return string.format(L.CONTACTS_AGO_MINUTES, math.max(1, math.floor(seconds / 60))) end
    if seconds < 86400 then return string.format(L.CONTACTS_AGO_HOURS, math.floor(seconds / 3600)) end
    if seconds < 86400 * 2 then return L.CONTACTS_AGO_DAY end
    if seconds < 86400 * 60 then return string.format(L.CONTACTS_AGO_DAYS, math.floor(seconds / 86400)) end
    return string.format(L.CONTACTS_AGO_MONTHS, math.floor(seconds / (86400 * 30)))
end

function C:Since(contact)
    return contact and contact.lastOnline and C.Ago(Now() - contact.lastOnline) or nil
end

-- Actions ------------------------------------------------------------------------------------

-- Battle.net friends get a Battle.net whisper (it crosses factions); others a character one.
function C:Whisper(contact)
    if not contact then return false end
    local open = _G.SetItemRef
    if contact.bnID and contact.accountName and type(open) == "function" then
        local link = string.format("BNplayer:%s:%s:0:BN_WHISPER:%s", contact.accountName, tostring(contact.bnID), contact.accountName)
        return pcall(open, link, "", "LeftButton", _G.DEFAULT_CHAT_FRAME) == true
    end
    if contact.address then
        if type(_G.ChatFrame_SendTell) == "function" then return pcall(_G.ChatFrame_SendTell, contact.address) == true end
        if type(open) == "function" then return pcall(open, "player:" .. contact.address, "", "LeftButton", _G.DEFAULT_CHAT_FRAME) == true end
    end
    return false
end

function C:CanInvite(contact)
    -- A companion's presence is unknown: the game answers if they are not there.
    return contact ~= nil and (contact.online == true or contact.companion == true) and not contact.other
        and ((contact.gameAccountID and type(_G.BNInviteFriend) == "function") or contact.address ~= nil)
end

function C:Invite(contact)
    if not self:CanInvite(contact) then return false end
    if contact.gameAccountID and type(_G.BNInviteFriend) == "function" then
        return pcall(_G.BNInviteFriend, contact.gameAccountID) == true
    end
    local party = _G.C_PartyInfo
    local invite = type(party) == "table" and party.InviteUnit or _G.InviteUnit
    return type(invite) == "function" and pcall(invite, contact.address) == true
end

function C:CanAddFriend(contact)
    local list = _G.C_FriendList
    return contact ~= nil and not contact.friend and not contact.bnet and contact.address ~= nil
        and type(list) == "table" and type(list.AddFriend) == "function"
end

function C:AddFriend(contact)
    if not self:CanAddFriend(contact) then return false end
    return pcall(_G.C_FriendList.AddFriend, contact.address) == true
end

function C:MapOf(contact)
    if not contact or not contact.online then return nil end
    if contact.mapID then return contact.mapID end
    -- Same zone as the player, unnamed on the maps: the player's own map.
    local map = _G.C_Map
    return contact.near and type(map) == "table" and First(map.GetBestMapForUnit, "player") or nil
end

function C:ShowOnMap(contact)
    local mapID = self:MapOf(contact)
    local journey, map = MS.JourneyWorkspace, MS.MapView
    if not mapID or not journey or not map then return false end
    journey:SelectView("MAP")
    return map.Navigate and map:Navigate(mapID) ~= nil
end
