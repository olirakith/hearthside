local MS = _G.MS
local Style = MS.JourneyUIStyle

-- The bosses of the dungeon beside its plan, each in a round portrait: beaten ones dimmed and
-- ticked, the next one lit. Inside, a line below counts the visit: time since the door, experience
-- from monsters, money gained. The boss is found in QuestieDB by its name, its face drawn by
-- JourneyFaces; a boss neither knows keeps a skull.
MS.JourneyDungeonTracker = { rows = {}, npcIDs = {}, warmed = {}, warmQueue = {}, ROW = 40, PORTRAIT = 32, SUMMARY = 46,
    SCAN_STEP = 1500, WARM_WAIT = 1 }
local T = MS.JourneyDungeonTracker

local SKULL = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
local CHECK = "Interface\\RaidFrame\\ReadyCheck-Ready"

local function L() return MS.L end
local function Now() return type(_G.time) == "function" and time() or 0 end
local function Plain(text)
    local search = MS.JourneySearch
    if search and search.Normalize then return search.Normalize(text) end
    return type(text) == "string" and text:lower() or ""
end

local function Label(parent, token, color)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    Style:Body(label, token, color)
    label:SetJustifyH("LEFT")
    return label
end

function T:Create(map)
    if self.block then return end
    local block = CreateFrame("Frame", nil, map.scrollChild)
    block:Hide()
    self.block, self.map = block, map
    local summary = CreateFrame("Frame", nil, block)
    summary:SetHeight(self.SUMMARY)
    summary.rule = summary:CreateTexture(nil, "ARTWORK")
    summary.rule:SetPoint("TOPLEFT", summary, "TOPLEFT", 4, 0)
    summary.rule:SetPoint("TOPRIGHT", summary, "TOPRIGHT", -4, 0)
    summary.rule:SetHeight(1)
    Style:Color(summary.rule, "borderMuted")
    summary.cells = {}
    for index, key in ipairs({ "JOURNEY_DUNGEON_TIME", "JOURNEY_DUNGEON_XP", "JOURNEY_DUNGEON_MONEY" }) do
        local cell = { index = index, title = Label(summary, "SMALL", "textSecondary"), value = Label(summary, "BODY_LARGE", "textPrimary") }
        cell.title:SetText(L()[key])
        summary.cells[index] = cell
    end
    -- The clock moves while the column shows it.
    summary:SetScript("OnUpdate", function(owner, elapsed)
        owner.wait = (owner.wait or 0) - elapsed
        if owner.wait > 0 then return end
        owner.wait = 1
        T:Refresh()
    end)
    self.summary = summary
    -- A portrait drawn before the client has loaded the creature comes out blank: each boss is
    -- first loaded on this model, shown at zero alpha (a hidden model loads nothing), then drawn.
    local warm = CreateFrame("PlayerModel", nil, block)
    warm:SetSize(64, 64)
    warm:SetPoint("TOPLEFT", block, "TOPLEFT", 0, 0)
    warm:SetAlpha(0)
    warm:EnableMouse(false)
    self.warm = warm
end

function T:Warm(npcID)
    if self.warmed[npcID] then return true end
    for _, waiting in ipairs(self.warmQueue) do if waiting == npcID then return false end end
    self.warmQueue[#self.warmQueue + 1] = npcID
    if #self.warmQueue == 1 then self:NextWarm() end
    return false
end

function T:NextWarm()
    local npcID, model = self.warmQueue[1], self.warm
    if not npcID then return end
    local function Done()
        if self.warmQueue[1] ~= npcID then return end
        table.remove(self.warmQueue, 1)
        self.warmed[npcID] = true
        self:Paint()
        if #self.warmQueue > 0 then self:NextWarm() else pcall(model.ClearModel, model) end
    end
    if not model or type(model.SetCreature) ~= "function" then return Done() end
    model:Show()
    pcall(model.ClearModel, model)
    pcall(model.SetCreature, model, npcID)
    if type(_G.C_Timer) == "table" and type(C_Timer.After) == "function" then C_Timer.After(self.WARM_WAIT, Done) else Done() end
end

-- The creature ID of a boss: the table's own, or the one QuestieDB gives its name in either language.
function T:NpcOf(boss)
    if boss.npcID then return boss.npcID end
    local id = self.npcIDs[Plain(boss.name)]
    if not id and boss.english then id = self.npcIDs[Plain(boss.english)] end
    return id
end

function T:Row(index)
    local row = self.rows[index]
    if row then return row end
    row = CreateFrame("Frame", nil, self.block)
    row:SetHeight(self.ROW)
    row.rule = row:CreateTexture(nil, "ARTWORK")
    row.rule:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -2)
    row.rule:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 2)
    row.rule:SetWidth(3)
    Style:Color(row.rule, "borderActive")
    row.face = MS.JourneyFaces:NewPortrait(row, self.PORTRAIT)
    row.ring = row.face.frame
    row.ring:SetPoint("LEFT", row, "LEFT", 10, 0)
    row.check = row:CreateTexture(nil, "OVERLAY")
    row.check:SetSize(16, 16)
    row.check:SetPoint("BOTTOMRIGHT", row.ring, "BOTTOMRIGHT", 3, -2)
    row.check:SetTexture(CHECK)
    row.name = Label(row, "BODY", "textPrimary")
    row.name:SetPoint("LEFT", row.ring, "RIGHT", 10, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.name:SetWordWrap(false)
    self.rows[index] = row
    return row
end

-- The creature IDs of the bosses, by name, from QuestieDB: one pass over its NPCs, a slice a frame.
-- A boss standing in the dungeon wins over a namesake elsewhere.
function T:Resolve(dungeon, bosses)
    local lib = MS.JourneyQuestieOffers and MS.JourneyQuestieOffers.lib
    local npc = lib and lib.Npc
    if type(npc) ~= "table" or type(npc.GetAllIds) ~= "function" or self.scanning then return end
    local wanted, missing = {}, false
    for _, boss in ipairs(bosses) do
        if not boss.npcID then
            for _, name in ipairs({ boss.name, boss.english }) do
                local key = Plain(name)
                if key ~= "" and self.npcIDs[key] == nil then wanted[key] = true; missing = true end
            end
        end
    end
    if not missing then return end
    local ok, ids = pcall(npc.GetAllIds)
    if not ok or type(ids) ~= "table" then return end
    local areas = {}
    for _, area in ipairs(dungeon.areas or {}) do areas[area] = true end
    local function Inside(id)
        local fine, spawns = pcall(npc.Get, id, "spawns")
        if not fine or type(spawns) ~= "table" then return false end
        for area in pairs(spawns) do if areas[area] then return true end end
        return false
    end
    self.scanning = true
    local found, index = {}, 1
    local function Step()
        local last = math.min(#ids, index + self.SCAN_STEP - 1)
        for i = index, last do
            local id = ids[i]
            local fine, name = pcall(npc.Get, id, "name")
            local key = fine and type(name) == "string" and Plain(name)
            if key and wanted[key] then
                local best = found[key]
                if not best then found[key] = { id = id, inside = Inside(id) }
                elseif not best.inside and Inside(id) then found[key] = { id = id, inside = true } end
            end
        end
        index = last + 1
        if index <= #ids and type(_G.C_Timer) == "table" and type(C_Timer.After) == "function" then
            return C_Timer.After(0, Step)
        end
        if index <= #ids then return Step() end
        for key in pairs(wanted) do self.npcIDs[key] = found[key] and found[key].id or false end
        self.scanning = nil
        self:Paint()
    end
    Step()
end

function T:Hide()
    if self.block then self.block:Hide() end
    self.shown = nil
end

-- Draws the bosses at the map column's current height and moves the column below them.
function T:Render(map, dungeon, bosses)
    self:Create(map)
    local block, width = self.block, map.scrollChild:GetWidth()
    self.dungeon, self.bosses, self.shown = dungeon, bosses, true
    self.next = nil
    for index, boss in ipairs(bosses) do
        if not boss.beaten then self.next = index; break end
    end
    local y = 0
    for index in ipairs(bosses) do
        local row = self:Row(index)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", block, "TOPLEFT", 0, -y)
        row:SetWidth(width)
        row:Show()
        y = y + self.ROW + 2
    end
    for index = #bosses + 1, #self.rows do self.rows[index]:Hide() end
    local run = MS.JourneyDungeonRun:Get(dungeon)
    local current = MS.JourneyDungeons:Current()
    local inside = run ~= nil and current ~= nil and current.id == dungeon.id
    self.run = inside and run or nil
    self.summary:SetShown(inside)
    if inside then
        self.summary:ClearAllPoints()
        self.summary:SetPoint("TOPLEFT", block, "TOPLEFT", 0, -(y + 6))
        self.summary:SetWidth(width)
        local column = (width - 8) / 3
        for _, cell in ipairs(self.summary.cells) do
            local x = 6 + (cell.index - 1) * column
            cell.title:ClearAllPoints(); cell.title:SetPoint("TOPLEFT", self.summary, "TOPLEFT", x, -8)
            cell.value:ClearAllPoints(); cell.value:SetPoint("TOPLEFT", cell.title, "BOTTOMLEFT", 0, -2)
            cell.title:SetWidth(column - 4); cell.value:SetWidth(column - 4)
        end
        y = y + 6 + self.SUMMARY
    end
    block:ClearAllPoints()
    block:SetPoint("TOPLEFT", map.scrollChild, "TOPLEFT", 0, -map.rowY)
    block:SetSize(width, math.max(1, y))
    block:Show()
    map.rowY = map.rowY + y + Style.space.xs
    self:Resolve(dungeon, bosses)
    self:Paint()
    self:Refresh()
end

function T:Paint()
    if not self.shown or not self.bosses then return end
    for index, boss in ipairs(self.bosses) do
        local row = self.rows[index]
        local npcID = self:NpcOf(boss)
        local ready = npcID and self:Warm(npcID)
        if ready then
            if row.npcID ~= npcID then row.face:SetNPC(npcID) end
            row.npcID = npcID
        elseif row.npcID ~= false then
            row.face:SetIcon(SKULL)
            row.npcID = false
        end
        local lit = index == self.next
        row.face:SetBeaten(boss.beaten == true)
        row.face:SetRing(unpack(lit and Style.colors.borderActive or Style.colors.borderMuted))
        row.check:SetShown(boss.beaten == true)
        row.rule:SetShown(lit)
        row.name:SetText(boss.name)
        Style:Text(row.name, boss.beaten and "textSecondary" or lit and "gold" or "textPrimary")
    end
end

local function Duration(seconds)
    seconds = math.max(0, math.floor(seconds))
    local hours, minutes = math.floor(seconds / 3600), math.floor(seconds % 3600 / 60)
    if hours > 0 then return string.format("%d:%02d:%02d", hours, minutes, seconds % 60) end
    return string.format("%d:%02d", minutes, seconds % 60)
end

local function Money(copper)
    copper = math.max(0, math.floor(copper or 0))
    if type(_G.GetCoinTextureString) == "function" then
        local ok, text = pcall(GetCoinTextureString, copper)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    -- The client's own words for each coin.
    local gold, silver = math.floor(copper / 10000), math.floor(copper % 10000 / 100)
    local parts = {}
    if gold > 0 then parts[#parts + 1] = string.format(_G.GOLD_AMOUNT or "%dg", gold) end
    if silver > 0 then parts[#parts + 1] = string.format(_G.SILVER_AMOUNT or "%ds", silver) end
    if copper % 100 > 0 or #parts == 0 then parts[#parts + 1] = string.format(_G.COPPER_AMOUNT or "%dc", copper % 100) end
    return table.concat(parts, " ")
end

function T:Refresh()
    local run = self.shown and self.run
    if not run or not self.summary:IsShown() then return end
    local cells = self.summary.cells
    cells[1].value:SetText(Duration(Now() - (run.since or Now())))
    cells[2].value:SetText(tostring(run.xp or 0))
    cells[3].value:SetText(Money(run.money))
end

T.Duration, T.Money = Duration, Money
