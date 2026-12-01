local MS = _G.MS

-- Search over places, quests, NPCs, items and objects. Names come from QuestieDB (already in the
-- client's language) and from the game's own list of maps. The index is built the first time the
-- search is used, a few hundred names per frame and never in combat. Each kind keeps its names in
-- one long string, so a search is a handful of plain finds and leaves almost no garbage.
local S = {
    KINDS = { "PLACE", "QUEST", "NPC", "ITEM", "OBJECT" },
    RANK = { PLACE = 1, QUEST = 2, NPC = 3, ITEM = 4, OBJECT = 5 },
    BATCH = 400, BUDGET_MS = 6, LIMIT = 40, PER_KIND = 150, SOURCES = 8,
    TOPS = { 947, 1414, 1415, 1945 },
    state = "IDLE", stats = {},
}
MS.JourneySearch = S

-- Accented letters (UTF-8, Latin-1 range, oe and ae) fold to plain ones: "foret" finds "Forêt".
local FOLD = {}
do
    local groups = { a = "ÀÁÂÃÄÅàáâãäå", c = "Çç", e = "ÈÉÊËèéêë", i = "ÌÍÎÏìíîï", n = "Ññ",
        o = "ÒÓÔÕÖØòóôõöø", u = "ÙÚÛÜùúûü", y = "Ýýÿ" }
    for plain, letters in pairs(groups) do
        for char in letters:gmatch("[\192-\223][\128-\191]") do FOLD[char] = plain end
    end
    FOLD["Œ"], FOLD["œ"], FOLD["Æ"], FOLD["æ"], FOLD["ß"] = "oe", "oe", "ae", "ae", "ss"
end

-- Lower case, no accents; apostrophes, dashes and runs of spaces as one space, so "l ouest"
-- finds "l'Ouest" and "marche pierre" finds "Marche-Pierre".
function S.Normalize(text)
    if type(text) ~= "string" then return "" end
    text = text:gsub("\226\128[\152\153]", " ")
    text = text:gsub("[\192-\223][\128-\191]", FOLD)
    text = text:lower():gsub("[%-_']", " "):gsub("%s+", " ")
    return (text:match("^ ?(.-) ?$"))
end

local function Get(entity, id, key)
    local ok, value = pcall(entity.Get, id, key)
    if ok then return value end
end

local function Now()
    return type(_G.debugprofilestop) == "function" and debugprofilestop() or 0
end

local function InCombat()
    return type(_G.InCombatLockdown) == "function" and InCombatLockdown() == true
end

-- One bucket per kind: ids in order, where each name starts in the long text, and the text.
local function Bucket() return { parts = {}, starts = {}, ids = {}, size = 1 } end

local function Add(bucket, id, text)
    if text == "" then return end
    local n = #bucket.ids + 1
    bucket.ids[n], bucket.starts[n], bucket.parts[n] = id, bucket.size, text
    bucket.size = bucket.size + #text + 1
end

local function Seal(bucket)
    bucket.parts[#bucket.parts + 1] = ""
    bucket.text = table.concat(bucket.parts, "\n")
    bucket.parts = nil
    bucket.starts[#bucket.starts + 1] = bucket.size
end

-- Zones and continents from the game, dungeon and raid doors from QuestieDB's zone table.
function S:CollectPlaces(bucket)
    local map, places, seen = _G.C_Map, {}, {}
    local types = _G.Enum and Enum.UIMapType or {}
    local zone, continent = types.Zone or 3, types.Continent or 2
    if type(map) == "table" and type(map.GetMapChildrenInfo) == "function" then
        for _, top in ipairs(self.TOPS) do
            local ok, children = pcall(map.GetMapChildrenInfo, top, nil, true)
            for _, child in ipairs(ok and type(children) == "table" and children or {}) do
                local id, name = child.mapID, child.name
                if type(id) == "number" and type(name) == "string" and name ~= "" and not seen[id]
                    and (child.mapType == zone or child.mapType == continent) then
                    seen[id] = true
                    places[#places + 1] = { name = name, mapID = id, kind = child.mapType == continent and "CONTINENT" or "ZONE" }
                end
            end
        end
    end
    local entrances = MS.JourneyMapEntrances
    local byMap = entrances and entrances:Build()
    local doors = {}
    for mapID, list in pairs(byMap or {}) do
        for _, door in ipairs(list) do
            if type(door.name) == "string" and not doors[door.areaID or door.name] then
                doors[door.areaID or door.name] = true
                places[#places + 1] = { name = door.name, mapID = mapID, x = door.x, y = door.y,
                    kind = door.raid and "RAID" or "DUNGEON", entry = door }
            end
        end
    end
    table.sort(places, function(a, b) return a.name < b.name end)
    for index, place in ipairs(places) do Add(bucket, index, S.Normalize(place.name)) end
    self.places = places
end

-- The build, as a coroutine: it yields between batches so the UI can spread it over frames.
function S:Build()
    local offers = MS.JourneyQuestieOffers
    local lib = offers and offers:Library()
    local buckets = { PLACE = Bucket() }
    self:CollectPlaces(buckets.PLACE)
    Seal(buckets.PLACE)
    self.buckets = buckets
    if lib then
        self.lib, self.areaToUi = lib, offers:AreaToUiMap(lib)
        offers.lib = offers.lib or lib
        local player = offers:Player()
        local entities = { QUEST = lib.Quest, NPC = lib.Npc, ITEM = lib.Item, OBJECT = lib.Object }
        for _, kind in ipairs(self.KINDS) do
            local entity = entities[kind]
            if kind ~= "PLACE" and type(entity) == "table" and type(entity.GetAllIds) == "function" then
                local bucket = Bucket()
                local ok, ids = pcall(entity.GetAllIds)
                ids = ok and type(ids) == "table" and ids or {}
                for index = 1, #ids do
                    local id = ids[index]
                    local name = Get(entity, id, "name")
                    if type(name) == "string" and name ~= "" then
                        -- A quest this character can never take (race, class) is left out.
                        local keep = kind ~= "QUEST" or not player.raceMask or offers:Fits(id, player)
                        if keep then
                            local text = S.Normalize(name)
                            if kind == "NPC" then
                                local sub = Get(entity, id, "subName")
                                if type(sub) == "string" and sub ~= "" then text = text .. " <" .. S.Normalize(sub) .. ">" end
                            end
                            Add(bucket, id, text)
                        end
                    end
                    if index % self.BATCH == 0 then coroutine.yield() end
                end
                Seal(bucket)
                buckets[kind] = bucket
                self.stats[kind] = #bucket.ids
            end
        end
    end
    self.stats.PLACE = #buckets.PLACE.ids
    self.state = lib and "READY" or "PLACES_ONLY"
end

-- Starts the build if needed; returns the state: IDLE, BUILDING, READY or PLACES_ONLY.
function S:Start()
    if self.state == "IDLE" then
        self.state = "BUILDING"
        self.started = Now()
        self.job = coroutine.create(function() S:Build() end)
    end
    return self.state
end

-- Runs the build for a few milliseconds; the search view calls it every frame while it is open.
function S:Step()
    if self.state ~= "BUILDING" or not self.job or InCombat() then return self.state end
    local stop = Now() + self.BUDGET_MS
    repeat
        local ok, err = coroutine.resume(self.job)
        if not ok then
            self.state, self.error, self.job = "PLACES_ONLY", tostring(err), nil
            if not self.buckets then self.buckets = {} end
            break
        end
        if coroutine.status(self.job) == "dead" then
            self.job = nil
            self.stats.buildMs = Now() - (self.started or 0)
            break
        end
    until Now() >= stop
    return self.state
end

local function Locate(starts, position)
    local low, high = 1, #starts - 1
    while low < high do
        local middle = math.floor((low + high + 1) / 2)
        if starts[middle] <= position then low = middle else high = middle - 1 end
    end
    return low
end

local function Order(a, b)
    if a.score ~= b.score then return a.score < b.score end
    if a.rank ~= b.rank then return a.rank < b.rank end
    if a.length ~= b.length then return a.length < b.length end
    return a.id < b.id
end

-- Rows for a query, grouped by kind (places, quests, NPCs, items, objects) and best first in
-- each: names starting with the query, then words starting with it, then the rest. Same-name
-- entries (a quest chain, an NPC with several entries) share one row. `perKind` caps each group;
-- `only`, a set of kinds, keeps those groups alone.
function S:Find(query, perKind, only)
    local wanted = S.Normalize(query)
    local rows = {}
    if #wanted < 2 or not self.buckets then return rows, wanted end
    perKind = perKind or self.LIMIT
    for _, kind in ipairs(self.KINDS) do
        local bucket = self.buckets[kind]
        local text = bucket and bucket.text
        if text and (not only or only[kind]) then
            local hits, from = {}, 1
            while #hits < self.PER_KIND do
                local at = string.find(text, wanted, from, true)
                if not at then break end
                local index = Locate(bucket.starts, at)
                local start, after = bucket.starts[index], bucket.starts[index + 1]
                local score = at == start and 0 or (string.byte(text, at - 1) == 32 and 1 or 2)
                hits[#hits + 1] = { id = bucket.ids[index], score = score, rank = 0, length = after - start }
                from = after
            end
            table.sort(hits, Order)
            -- Names are read only until the group is full: same-name entries sort side by side.
            local byName, count = {}, 0
            for _, hit in ipairs(hits) do
                if count >= perKind then break end
                local name = self:Name(kind, hit.id)
                if name then
                    local row = byName[name]
                    if row then
                        row.ids[#row.ids + 1] = hit.id
                    else
                        row = { kind = kind, ids = { hit.id }, name = name }
                        if kind == "PLACE" then row.place = self.places[hit.id] end
                        byName[name] = row
                        rows[#rows + 1] = row
                        count = count + 1
                    end
                end
            end
        end
    end
    return rows, wanted
end

-- The name with the part matching the query wrapped in `open` and `close` (colour codes), found
-- the way the search finds it: accents, case, apostrophes and dashes folded.
function S.Highlight(name, query, open, close)
    local wanted = S.Normalize(query)
    if type(name) ~= "string" or wanted == "" then return name end
    local folded, from, to = {}, {}, {}
    local index, length, last = 1, #name, " "
    while index <= length do
        local byte = string.byte(name, index)
        local size = byte >= 240 and 4 or byte >= 224 and 3 or byte >= 192 and 2 or 1
        local char = string.sub(name, index, index + size - 1)
        local plain
        if char == "\226\128\152" or char == "\226\128\153" or char == "'" or char == "-" or char == "_" or char:find("^%s$") then
            plain = " "
        else
            plain = string.lower(FOLD[char] or char)
        end
        if not (plain == " " and last == " ") then
            for k = 1, #plain do
                local n = #folded + 1
                folded[n], from[n], to[n] = string.sub(plain, k, k), index, index + size - 1
            end
            last = string.sub(plain, -1)
        end
        index = index + size
    end
    local first, final = string.find(table.concat(folded), wanted, 1, true)
    if not first then return name end
    return string.sub(name, 1, from[first] - 1) .. open .. string.sub(name, from[first], to[final]) .. close
        .. string.sub(name, to[final] + 1)
end

-- The small picture of a row: an item's own icon, a quest mark, a door, a map.
local GOSSIP = "Interface\\GossipFrame\\"
S.ICONS = {
    QUEST = { file = GOSSIP .. "AvailableQuestIcon" },
    NPC = { file = GOSSIP .. "GossipGossipIcon" },
    ENEMY = { file = "Interface\\CURSOR\\Attack" },
    ITEM = { file = "Interface\\Icons\\INV_Misc_QuestionMark", square = true },
    OBJECT = { file = "Interface\\Icons\\INV_Box_01", square = true },
    ZONE = { file = "Interface\\Icons\\INV_Misc_Map_01", square = true },
    CONTINENT = { file = "Interface\\Icons\\INV_Misc_Map_01", square = true },
    DUNGEON = { atlas = "dungeon", file = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull" },
    RAID = { atlas = "raid", file = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull" },
}

local function HasAtlas(name)
    local texture = _G.C_Texture
    if type(texture) ~= "table" or type(texture.GetAtlasInfo) ~= "function" then return false end
    local ok, info = pcall(texture.GetAtlasInfo, name)
    return ok and info ~= nil
end

-- { file = path or fileID, atlas = name or nil, square = true for icons to crop }.
function S:Icon(row)
    if row.kind == "ITEM" then
        local item, id = _G.C_Item, row.ids[1]
        local get = item and item.GetItemIconByID or _G.GetItemIcon
        local ok, icon = false, nil
        if type(get) == "function" then ok, icon = pcall(get, id) end
        if ok and icon then return { file = icon, square = true } end
        return self.ICONS.ITEM
    end
    local key = row.kind
    if row.kind == "PLACE" then key = row.place and row.place.kind or "ZONE" end
    if row.kind == "NPC" and self.lib then
        local friendly = Get(self.lib.Npc, row.ids[1], "friendlyToFaction")
        local sub = Get(self.lib.Npc, row.ids[1], "subName")
        if (type(friendly) ~= "string" or friendly == "") and (type(sub) ~= "string" or sub == "") then key = "ENEMY" end
    end
    local look = self.ICONS[key] or self.ICONS.ZONE
    if look.atlas and HasAtlas(look.atlas) then return { atlas = look.atlas } end
    return look
end

local ENTITY = { QUEST = "Quest", NPC = "Npc", ITEM = "Item", OBJECT = "Object" }

function S:Entity(kind)
    return self.lib and ENTITY[kind] and self.lib[ENTITY[kind]]
end

function S:Name(kind, id)
    if kind == "PLACE" then return self.places and self.places[id] and self.places[id].name end
    local entity = self:Entity(kind)
    local name = entity and Get(entity, id, "name")
    return type(name) == "string" and name ~= "" and name or nil
end

function S:MapName(areaID)
    local uiMapID = type(areaID) == "number" and areaID > 0 and self.areaToUi and self.areaToUi[areaID]
    local info = uiMapID and MS.JourneyMapData and MS.JourneyMapData:Info(uiMapID)
    if info then return info.name end
    -- A dungeon has no map of its own: its name, from the dungeon list.
    local dungeons = MS.JourneyDungeons
    local dungeon = type(areaID) == "number" and dungeons and dungeons.ByArea and dungeons:ByArea(areaID)
    return dungeon and dungeon.name ~= "" and dungeon.name or nil
end

-- The grey line under a row: a quest's level and zone, an NPC's title or zone, a place's kind.
function S:Detail(row)
    local L, id = MS.L, row.ids[1]
    if row.kind == "PLACE" then
        local place = row.place or {}
        local kind = L["SEARCH_PLACE_" .. tostring(place.kind)] or ""
        if place.x then
            local info = MS.JourneyMapData and MS.JourneyMapData:Info(place.mapID)
            if info then return kind .. " · " .. info.name end
        end
        return kind
    end
    local entity = self:Entity(row.kind)
    if not entity then return L["SEARCH_KIND_" .. row.kind] end
    if row.kind == "QUEST" then
        local level, zone = Get(entity, id, "questLevel"), self:MapName(Get(entity, id, "zoneOrSort"))
        local parts = { L.SEARCH_KIND_QUEST }
        if type(level) == "number" and level > 0 then parts[#parts + 1] = string.format(L.SEARCH_LEVEL, level) end
        if zone then parts[#parts + 1] = zone end
        return table.concat(parts, " · ")
    elseif row.kind == "NPC" then
        local sub, zone = Get(entity, id, "subName"), self:MapName(Get(entity, id, "zoneID"))
        local parts = { L.SEARCH_KIND_NPC }
        if type(sub) == "string" and sub ~= "" then parts[#parts + 1] = sub end
        if zone then parts[#parts + 1] = zone end
        return table.concat(parts, " · ")
    elseif row.kind == "OBJECT" then
        local zone = self:MapName(Get(entity, id, "zoneID"))
        return zone and (L.SEARCH_KIND_OBJECT .. " · " .. zone) or L.SEARCH_KIND_OBJECT
    end
    return L["SEARCH_KIND_" .. row.kind]
end

-- Map points of an NPC's or object's spawns, appended to `out` as { mapID, x, y } (x, y in 0-1).
function S:Spawns(kind, id, out)
    local entity = self:Entity(kind)
    local spawns = entity and Get(entity, id, "spawns")
    if type(spawns) ~= "table" or not self.areaToUi then return out end
    for areaID, points in pairs(spawns) do
        local uiMapID = self.areaToUi[areaID]
        if uiMapID and type(points) == "table" then
            for _, point in ipairs(points) do
                if type(point[1]) == "number" and type(point[2]) == "number" and point[1] >= 0 and point[2] >= 0 then
                    out[#out + 1] = { mapID = uiMapID, x = point[1] / 100, y = point[2] / 100 }
                end
            end
        end
    end
    return out
end

-- The doors of the dungeons where an NPC or object lives, when its spawns have no map of their own
-- (inside a dungeon, QuestieDB gives an area and no usable spot). Each point names its dungeon.
function S:Doors(kind, id, out)
    local entity, dungeons = self:Entity(kind), MS.JourneyDungeons
    local spawns = entity and Get(entity, id, "spawns")
    if type(spawns) ~= "table" or not dungeons or type(dungeons.ByArea) ~= "function" or type(dungeons.Behind) ~= "function"
        or not self.places then return out end
    local seen = {}
    for areaID in pairs(spawns) do
        local dungeon = not (self.areaToUi and self.areaToUi[areaID]) and dungeons:ByArea(areaID) or nil
        if dungeon and not seen[dungeon.id] then
            seen[dungeon.id] = true
            for _, place in ipairs(self.places) do
                if place.entry and place.x then
                    for _, behind in ipairs(dungeons:Behind(place.entry)) do
                        if behind.id == dungeon.id then
                            out[#out + 1] = { mapID = place.mapID, x = place.x, y = place.y, dungeons = { dungeon } }
                            break
                        end
                    end
                end
            end
        end
    end
    return out
end

local function Starters(self, list, out)
    if type(list) ~= "table" then return end
    for _, id in ipairs(type(list[1]) == "table" and list[1] or {}) do self:Spawns("NPC", id, out) end
    for _, id in ipairs(type(list[2]) == "table" and list[2] or {}) do self:Spawns("OBJECT", id, out) end
end

-- Where a row can be found on a map. A quest: where it is taken, or where it is handed in when it
-- starts from an item. A zone has no point, only its map.
function S:Points(row)
    local out = {}
    if row.kind == "PLACE" then
        local place = row.place
        if place then out[1] = { mapID = place.mapID, x = place.x, y = place.y, entry = place.entry } end
    elseif row.kind == "NPC" or row.kind == "OBJECT" then
        for _, id in ipairs(row.ids) do self:Spawns(row.kind, id, out) end
        if #out == 0 then
            for _, id in ipairs(row.ids) do self:Doors(row.kind, id, out) end
        end
    elseif row.kind == "QUEST" then
        local entity = self:Entity("QUEST")
        for _, id in ipairs(row.ids) do Starters(self, entity and Get(entity, id, "startedBy"), out) end
        if #out == 0 then
            for _, id in ipairs(row.ids) do Starters(self, entity and Get(entity, id, "finishedBy"), out) end
        end
    end
    return out
end

local function Friendly(self, npcID)
    local faction = type(_G.UnitFactionGroup) == "function" and UnitFactionGroup("player")
    local friendly = Get(self.lib.Npc, npcID, "friendlyToFaction")
    if type(friendly) ~= "string" or friendly == "" or friendly == "AH" then return true end
    return faction == "Alliance" and friendly:find("A", 1, true) ~= nil or faction == "Horde" and friendly:find("H", 1, true) ~= nil
end

-- An item's sources as NPC rows: the vendors of the player's side first, then who drops it.
function S:Sources(row)
    local out, seen = {}, {}
    local item, npc = self:Entity("ITEM"), self:Entity("NPC")
    if not item or not npc then return out end
    local function Push(npcID, role)
        if #out >= self.SOURCES or type(npcID) ~= "number" then return end
        local name = self:Name("NPC", npcID)
        if not name then return end
        local key = role .. "\n" .. name
        local existing = seen[key]
        if existing then existing.ids[#existing.ids + 1] = npcID; return end
        local source = { kind = "NPC", ids = { npcID }, name = name, role = role }
        seen[key] = source
        out[#out + 1] = source
    end
    for _, id in ipairs(row.ids) do
        for _, npcID in ipairs(Get(item, id, "vendors") or {}) do
            if Friendly(self, npcID) then Push(npcID, "VENDOR") end
        end
    end
    for _, id in ipairs(row.ids) do
        for _, npcID in ipairs(Get(item, id, "npcDrops") or {}) do Push(npcID, "DROP") end
    end
    for _, id in ipairs(row.ids) do
        for _, objectID in ipairs(Get(item, id, "objectDrops") or {}) do
            if #out < self.SOURCES then
                local name = self:Name("OBJECT", objectID)
                if name and not seen["OBJECT\n" .. name] then
                    local source = { kind = "OBJECT", ids = { objectID }, name = name, role = "CONTAINER" }
                    seen["OBJECT\n" .. name] = source
                    out[#out + 1] = source
                end
            end
        end
    end
    return out
end

-- World position of a map point, { continent, x, y }, or nil when the client cannot say.
local function World(mapID, x, y)
    local map, vector = _G.C_Map, _G.CreateVector2D
    if type(map) ~= "table" or type(map.GetWorldPosFromMapPos) ~= "function" or type(vector) ~= "function" then return nil end
    local ok, continent, position = pcall(map.GetWorldPosFromMapPos, mapID, vector(x, y))
    if not ok or not continent or type(position) ~= "table" or type(position.GetXY) ~= "function" then return nil end
    local wx, wy = position:GetXY()
    if type(wx) ~= "number" or type(wy) ~= "number" then return nil end
    return continent, wx, wy
end

-- The point closest to the player: on the player's map by map distance, else on the same
-- continent by world distance, else the first one.
function S:Nearest(points)
    if #points <= 1 then return points[1] end
    local Data = MS.JourneyMapData
    local here = Data and Data:PlayerMapID()
    local px, py
    if here then px, py = Data:PlayerPosition(here) end
    if not px then return points[1] end
    local best, bestDistance
    for _, point in ipairs(points) do
        if point.mapID == here and point.x then
            local distance = (point.x - px) ^ 2 + ((point.y - py) * 2 / 3) ^ 2
            if not bestDistance or distance < bestDistance then best, bestDistance = point, distance end
        end
    end
    if best then return best end
    local continent, wx, wy = World(here, px, py)
    if not continent then return points[1] end
    for _, point in ipairs(points) do
        if point.x then
            local c, x, y = World(point.mapID, point.x, point.y)
            if c == continent then
                local distance = (x - wx) ^ 2 + (y - wy) ^ 2
                if not bestDistance or distance < bestDistance then best, bestDistance = point, distance end
            end
        end
    end
    return best or points[1]
end

local function Thousands(value)
    local text = tostring(math.floor(value))
    local sep = MS.L.SEARCH_THOUSANDS or " "
    local out = text:reverse():gsub("(%d%d%d)", "%1" .. sep:reverse()):reverse()
    return (out:gsub("^" .. sep:gsub("%p", "%%%0"), ""))
end

-- The quests that ask to slay or meet a creature, from QuestieDB's objectives, indexed once.
function S:SlainFor(npcID)
    if not self.slainIndex then
        local index, quest = {}, self:Entity("QUEST")
        local ok, ids = false, nil
        if quest and type(quest.GetAllIds) == "function" then ok, ids = pcall(quest.GetAllIds) end
        for _, questID in ipairs(ok and type(ids) == "table" and ids or {}) do
            local objectives = Get(quest, questID, "objectives")
            local creatures = type(objectives) == "table" and objectives[1]
            if type(creatures) == "table" then
                for _, creature in ipairs(creatures) do
                    local target = type(creature) == "table" and creature[1]
                    if type(target) == "number" then
                        index[target] = index[target] or {}
                        table.insert(index[target], questID)
                    end
                end
            end
        end
        self.slainIndex = index
    end
    return self.slainIndex[npcID] or {}
end

-- A card for the right column of the map: { title, detail, icon, npcID (for the 3D model),
-- sections = { { title, lines = { { text, row? } } } } }. A line with a row opens that row.
function S:Card(row)
    local L, id = MS.L, row.ids[1]
    local card = { title = row.name, detail = self:Detail(row), icon = self:Icon(row), sections = {} }
    local function Section(title)
        local section = { title = title, lines = {} }
        card.sections[#card.sections + 1] = section
        return section
    end
    local function Row(kind, entityID)
        local name = self:Name(kind, entityID)
        return name and { kind = kind, ids = { entityID }, name = name } or nil
    end
    local function Place(kind, entityID)
        local entity = self:Entity(kind)
        return entity and self:MapName(Get(entity, entityID, "zoneID"))
    end
    local function Quests(title, key)
        local section, seen = nil, {}
        local entity, quest = self:Entity(row.kind), self:Entity("QUEST")
        local offers, player = MS.JourneyQuestieOffers, nil
        if offers and offers.lib then player = offers:Player() end
        for _, ownID in ipairs(row.ids) do
            for _, questID in ipairs(Get(entity, ownID, key) or {}) do
                local fits = not player or not player.raceMask or offers:Fits(questID, player)
                local line = not seen[questID] and fits and Row("QUEST", questID)
                if line and (not section or #section.lines < 8) then
                    seen[questID] = true
                    section = section or Section(title)
                    local level = Get(quest, questID, "questLevel")
                    local text = type(level) == "number" and level > 0 and string.format("[%d] %s", level, line.name) or line.name
                    section.lines[#section.lines + 1] = { text = text, row = line }
                end
            end
        end
    end
    local function Givers(title, list)
        if type(list) ~= "table" then return end
        local section
        for slot, kind in ipairs({ "NPC", "OBJECT" }) do
            for _, entityID in ipairs(type(list[slot]) == "table" and list[slot] or {}) do
                local line = Row(kind, entityID)
                if line then
                    section = section or Section(title)
                    local zone = Place(kind, entityID)
                    section.lines[#section.lines + 1] = { text = zone and (line.name .. " · " .. zone) or line.name, row = line }
                    if kind == "NPC" and not card.npcID then card.npcID = entityID end
                end
            end
        end
        for _, itemID in ipairs(type(list[3]) == "table" and list[3] or {}) do
            local line = Row("ITEM", itemID)
            if line then
                section = section or Section(title)
                section.lines[#section.lines + 1] = { text = string.format(L.SEARCH_CARD_STARTED_BY_ITEM, line.name), row = line }
            end
        end
    end
    local entity = self:Entity(row.kind)
    if row.kind == "NPC" then
        card.npcID = id
        local low, high = Get(entity, id, "minLevel"), Get(entity, id, "maxLevel")
        if type(low) == "number" and low > 0 then
            card.level = (type(high) == "number" and high > low) and string.format(L.SEARCH_CARD_LEVEL_RANGE, low, high)
                or string.format(L.SEARCH_CARD_LEVEL, low)
        end
        -- What to know before meeting it, as chips on its stage: level, rank, whether it fights
        -- the player, health. { text, tone }: tone is GOLD, HOSTILE, FRIENDLY or nil.
        card.chips = {}
        local function Chip(text, tone) card.chips[#card.chips + 1] = { text = text, tone = tone } end
        if card.level then Chip(card.level); card.level = nil end
        local rank = Get(entity, id, "rank")
        if type(rank) == "number" and rank > 0 and L["SEARCH_RANK_" .. rank] then Chip(L["SEARCH_RANK_" .. rank], "GOLD") end
        local friendly = Get(entity, id, "friendlyToFaction")
        local faction = type(_G.UnitFactionGroup) == "function" and UnitFactionGroup("player")
        local letter = faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
        if letter then
            local ally = type(friendly) == "string" and friendly:find(letter, 1, true) ~= nil
            Chip(ally and L.SEARCH_CARD_FRIENDLY or L.SEARCH_CARD_HOSTILE, ally and "FRIENDLY" or "HOSTILE")
        end
        local least, most = Get(entity, id, "minLevelHealth"), Get(entity, id, "maxLevelHealth")
        if type(least) == "number" and least > 0 then
            local health = (type(most) == "number" and most > least) and (Thousands(least) .. " – " .. Thousands(most)) or Thousands(least)
            Chip(string.format(L.SEARCH_CARD_HEALTH_CHIP, health))
        end
        Quests(L.SEARCH_CARD_GIVES, "questStarts")
        Quests(L.SEARCH_CARD_ENDS, "questEnds")
        -- The quests that send the player after it.
        local section, quest = nil, self:Entity("QUEST")
        local offers, player = MS.JourneyQuestieOffers, nil
        if offers and offers.lib then player = offers:Player() end
        for _, ownID in ipairs(row.ids) do
            for _, questID in ipairs(self:SlainFor(ownID)) do
                local fits = not player or not player.raceMask or offers:Fits(questID, player)
                local line = fits and Row("QUEST", questID)
                if line and (not section or #section.lines < 8) then
                    section = section or Section(L.SEARCH_CARD_SLAIN_FOR)
                    local level = Get(quest, questID, "questLevel")
                    local text = type(level) == "number" and level > 0 and string.format("[%d] %s", level, line.name) or line.name
                    section.lines[#section.lines + 1] = { text = text, row = line }
                end
            end
        end
    elseif row.kind == "OBJECT" then
        Quests(L.SEARCH_CARD_GIVES, "questStarts")
        Quests(L.SEARCH_CARD_ENDS, "questEnds")
    elseif row.kind == "QUEST" then
        local level, required = Get(entity, id, "questLevel"), Get(entity, id, "requiredLevel")
        if type(level) == "number" and level > 0 then
            card.level = string.format(L.SEARCH_CARD_LEVEL, level)
            if type(required) == "number" and required > 0 and required ~= level then
                card.level = card.level .. " · " .. string.format(L.SEARCH_CARD_REQUIRED, required)
            end
        end
        local objectives = Get(entity, id, "objectivesText")
        if type(objectives) == "table" and #objectives > 0 then
            local section = Section(L.SEARCH_CARD_OBJECTIVES)
            for _, text in ipairs(objectives) do
                if type(text) == "string" and text ~= "" then section.lines[#section.lines + 1] = { text = text } end
            end
        end
        Givers(L.SEARCH_CARD_STARTED_BY, Get(entity, id, "startedBy"))
        Givers(L.SEARCH_CARD_ENDED_BY, Get(entity, id, "finishedBy"))
        local nextID = Get(entity, id, "nextQuestInChain")
        local nextRow = type(nextID) == "number" and nextID > 0 and Row("QUEST", nextID)
        if nextRow then Section(L.SEARCH_CARD_NEXT).lines[1] = { text = nextRow.name, row = nextRow } end
    elseif row.kind == "ITEM" then
        local sources = self:Sources(row)
        if #sources > 0 then
            local section = Section(L.SEARCH_CARD_SOURCES)
            for _, source in ipairs(sources) do
                local zone = Place(source.kind, source.ids[1])
                local text = L["SEARCH_ROLE_" .. source.role] .. " " .. source.name .. (zone and (" · " .. zone) or "")
                section.lines[#section.lines + 1] = { text = text, row = source }
            end
        end
        local starts = Get(entity, id, "startQuest")
        local questRow = type(starts) == "number" and starts > 0 and Row("QUEST", starts)
        if questRow then Section(L.SEARCH_CARD_STARTS_QUEST).lines[1] = { text = questRow.name, row = questRow } end
    end
    if row.kind == "NPC" or row.kind == "OBJECT" then
        local points, zones, names = self:Points(row), {}, {}
        for _, point in ipairs(points) do
            if not zones[point.mapID] then
                zones[point.mapID] = true
                local info = MS.JourneyMapData and MS.JourneyMapData:Info(point.mapID)
                if info then names[#names + 1] = info.name end
            end
        end
        if #points > 0 then
            local count = #points == 1 and L.SEARCH_CARD_SPOTS_ONE or string.format(L.SEARCH_CARD_SPOTS, #points)
            card.spots = #names > 0 and (count .. " · " .. table.concat(names, ", ", 1, math.min(#names, 3))) or count
        end
    end
    return card
end

function S:Report()
    local s = self.stats
    return string.format("search state=%s places=%s quests=%s npcs=%s items=%s objects=%s buildMs=%s%s", self.state,
        tostring(s.PLACE), tostring(s.QUEST), tostring(s.NPC), tostring(s.ITEM), tostring(s.OBJECT),
        s.buildMs and string.format("%.0f", s.buildMs) or "-", self.error and (" error=" .. self.error) or "")
end
