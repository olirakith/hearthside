local MS = _G.MS
local Style = MS.JourneyUIStyle

-- The search bar of the Journey map: under the map when it leaves room, in the top band
-- otherwise. Typing lists places, quests, NPCs, items and objects (MS.JourneySearch) in groups,
-- with filters; choosing one opens its map, marks the nearest spot and shows every other spot
-- on the map. An item opens its sources instead: who sells it, who drops it.
MS.JourneyMapSearch = { items = {}, buttons = {}, chips = {}, selected = 1, offset = 0,
    filter = "ALL", spots = {}, WIDTH = 260, UNDER_WIDTH = 470, BAR = 32, BAR_TOP = 28, LIST_WIDTH = 360, ROW = 34, HEADER = 22,
    CHIPS = 26, VISIBLE = 10, DELAY = .15, PER_GROUP = 4, PER_FILTER = 40, MAX_SPOTS = 80, UNDER_GAP = 6 }
local V = MS.JourneyMapSearch

V.FILTERS = {
    { key = "ALL" },
    { key = "PLACE", kinds = { PLACE = true } },
    { key = "QUEST", kinds = { QUEST = true } },
    { key = "NPC", kinds = { NPC = true } },
    { key = "ITEM", kinds = { ITEM = true, OBJECT = true } },
}

local function L() return MS.L end
local function Now() return type(_G.GetTime) == "function" and GetTime() or 0 end
local function Scale() return MS.JourneySettings and MS.JourneySettings:Get("textScale") or 1 end
local function Gold()
    local c = Style.colors.gold or { .83, .63, .29 }
    return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255))
end

function V:Create(map)
    if self.box or not map or not map.frame then return end
    self.map = map
    local box = CreateFrame("EditBox", nil, map.frame)
    box:SetAutoFocus(false)
    box:SetMaxLetters(60)
    box:SetHeight(self.BAR_TOP)
    Style:Body(box, "BODY_LARGE", "textPrimary")
    box:SetTextInsets(30, 28, 0, 0)
    -- A lighter brown than the frame around it, with a gold edge, so the field stands out.
    box.back = box:CreateTexture(nil, "BACKGROUND")
    box.back:SetAllPoints(box)
    Style:Color(box.back, "parchmentDark")
    box.edges = {}
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local edge = box:CreateTexture(nil, "BORDER")
        edge:SetPoint(side[1], box, side[1], 0, 0)
        edge:SetPoint(side[2], box, side[2], 0, 0)
        if side[1] == "TOPLEFT" and side[2] == "BOTTOMLEFT" or side[1] == "TOPRIGHT" then edge:SetWidth(1) else edge:SetHeight(1) end
        Style:Color(edge, "borderActive")
        box.edges[#box.edges + 1] = edge
    end
    box.glass = box:CreateTexture(nil, "ARTWORK")
    box.glass:SetSize(18, 18)
    box.glass:SetPoint("LEFT", box, "LEFT", 8, 0)
    box.glass:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
    box.glass:SetVertexColor(.95, .87, .68)
    box.hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    box.hint:SetPoint("LEFT", box, "LEFT", 30, 0)
    box.hint:SetPoint("RIGHT", box, "RIGHT", -28, 0)
    box.hint:SetJustifyH("LEFT")
    box.hint:SetWordWrap(false)
    Style:Body(box.hint, "BODY", "textSecondary")
    box.hint:SetText(L().SEARCH_PLACEHOLDER)
    box.clear = CreateFrame("Button", nil, box)
    box.clear:SetSize(22, 22)
    box.clear:SetPoint("RIGHT", box, "RIGHT", -4, 0)
    box.clear.icon = box.clear:CreateTexture(nil, "ARTWORK")
    box.clear.icon:SetAllPoints(box.clear)
    box.clear.icon:SetTexture("Interface\\FriendsFrame\\ClearBroadcastIcon")
    box.clear.icon:SetVertexColor(.95, .87, .68)
    box.clear.icon:SetAlpha(.7)
    box.clear:SetScript("OnEnter", function(owner) owner.icon:SetAlpha(1) end)
    box.clear:SetScript("OnLeave", function(owner) owner.icon:SetAlpha(.7) end)
    box.clear:SetScript("OnClick", function() V:Clear() end)
    box.clear:Hide()
    box:SetScript("OnEditFocusGained", function() V:Open() end)
    box:SetScript("OnEditFocusLost", function() V:Blur() end)
    box:SetScript("OnTextChanged", function(owner, typed)
        V:UpdateHint()
        owner.clear:SetShown(owner:GetText() ~= "")
        if typed then V.dueAt = Now() + V.DELAY; V.selected, V.offset = 1, 0 end
    end)
    box:SetScript("OnEscapePressed", function(owner)
        if owner:GetText() ~= "" then V:Clear() else owner:ClearFocus() end
    end)
    box:SetScript("OnEnterPressed", function() V:Choose(V.selected) end)
    box:SetScript("OnArrowPressed", function(_, key)
        if key == "DOWN" then V:Move(1) elseif key == "UP" then V:Move(-1) end
    end)
    box:SetScript("OnUpdate", function() V:Tick() end)
    self.box = box

    local list = CreateFrame("Frame", nil, map.frame)
    list:SetFrameLevel(map.frame:GetFrameLevel() + 80)
    list:EnableMouse(true)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta) V:Scroll(-delta) end)
    list.back = list:CreateTexture(nil, "BACKGROUND")
    list.back:SetAllPoints(list)
    Style:Color(list.back, "backgroundRaised")
    list.edge = list:CreateTexture(nil, "BORDER")
    list.edge:SetPoint("TOPLEFT", list, "TOPLEFT", 0, 0)
    list.edge:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, 0)
    list.edge:SetHeight(1)
    Style:Color(list.edge, "borderActive")
    list.status = list:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    list.status:SetJustifyH("LEFT")
    Style:Body(list.status, "SMALL", "textSecondary")
    for index, filter in ipairs(self.FILTERS) do
        local chip = CreateFrame("Button", nil, list)
        chip:SetHeight(20)
        chip.back = chip:CreateTexture(nil, "BACKGROUND")
        chip.back:SetAllPoints(chip)
        chip.label = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        chip.label:SetPoint("CENTER", chip, "CENTER")
        Style:Body(chip.label, "SMALL", "textSecondary")
        chip.label:SetText(L()["SEARCH_FILTER_" .. filter.key])
        chip.key = filter.key
        chip:SetScript("OnClick", function(owner) V:SetFilter(owner.key) end)
        self.chips[index] = chip
    end
    list:Hide()
    self.list = list
    self:UpdateHint()
end

-- In the top band beside the player-map button; returns the room taken from the breadcrumb.
function V:Layout(width)
    if not self.box then return 0 end
    self.topWidth = math.max(150, math.min(self.WIDTH, math.floor(width * .32)))
    if self.under then return 0 end
    self:PlaceTop()
    return self.topWidth + 8
end

function V:PlaceTop()
    local box, list = self.box, self.list
    box:ClearAllPoints()
    box:SetPoint("TOPRIGHT", self.map.playerButton, "TOPLEFT", -8, 2)
    box:SetWidth(self.topWidth or self.WIDTH)
    list:ClearAllPoints()
    list:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", 0, -2)
    list:SetWidth(math.max(box:GetWidth(), self.LIST_WIDTH))
end

-- Room the bar takes under the zone line, read by the page under the map (JourneyRoadNote).
function V:RoomUnderMap()
    return self.under and (self.UNDER_GAP + self.BAR * Scale() + 4) or 0
end

-- Called with the zone line: under the map when the space below it fits the bar, the list
-- opening upward over the map; back to the top band otherwise.
function V:Place(map, spare)
    if not self.box then return end
    local scale = Scale()
    local strip = 8 + 24 * scale
    local fits = map.zoneStrip and map.zoneStrip:IsShown() and spare - strip >= self.UNDER_GAP + self.BAR * scale + 8
    local was = self.under
    self.under = fits and true or false
    if self.under then
        local box, list = self.box, self.list
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", map.canvas, "BOTTOMLEFT", 0, -(strip + self.UNDER_GAP))
        box:SetWidth(math.max(160, math.min(self.UNDER_WIDTH, map.canvas:GetWidth())))
        box:SetHeight(self.BAR * scale)
        list:ClearAllPoints()
        list:SetPoint("BOTTOMLEFT", box, "TOPLEFT", 0, 2)
        list:SetWidth(math.max(box:GetWidth(), math.min(self.LIST_WIDTH, map.canvas:GetWidth())))
    else
        self.box:SetHeight(self.BAR_TOP)
        self:PlaceTop()
    end
    if was ~= self.under and map.breadcrumb then
        local width = map.frame:GetWidth()
        map.breadcrumb:SetWidth(math.max(100, width - 140 - (self.under and 0 or (self.topWidth or self.WIDTH) + 8)))
        map:RefreshBreadcrumb()
    end
end

function V:UpdateHint()
    if not self.box then return end
    self.box.hint:SetShown(self.box:GetText() == "" and not self.box:HasFocus())
end

function V:Open()
    self:UpdateHint()
    MS.JourneySearch:Start()
    self.dueAt = Now()
end

-- A click on a row takes the focus from the box: the list waits a moment before closing.
function V:Blur()
    self:UpdateHint()
    local function Close()
        if V.box and not V.box:HasFocus() and not V.list:IsMouseOver() then V.list:Hide() end
    end
    if type(_G.C_Timer) == "table" and type(C_Timer.After) == "function" then C_Timer.After(.2, Close) else Close() end
end

-- Empties the box and takes the found spots off the map.
function V:Clear()
    self.box:SetText("")
    self.box.clear:Hide()
    self:SetSpots(nil)
    if MS.JourneySearchCard then MS.JourneySearchCard:Hide() end
    self:Refresh()
end

function V:Tick()
    local search = MS.JourneySearch
    if search.state == "BUILDING" and search:Step() ~= "BUILDING" then self.dueAt = Now() end
    if self.dueAt and Now() >= self.dueAt then
        self.dueAt = nil
        self:Refresh()
    end
end

function V:SetFilter(key)
    self.filter = key
    self.selected, self.offset = 1, 0
    self:Refresh()
    if self.box then self.box:SetFocus() end
end

function V:Refresh()
    local search, text = MS.JourneySearch, self.box:GetText() or ""
    self.query, self.found, self.notice = text, nil, nil
    if text ~= "" and search.state ~= "BUILDING" then
        local only
        for _, filter in ipairs(self.FILTERS) do if filter.key == self.filter then only = filter.kinds end end
        self.found = search:Find(text, only and self.PER_FILTER or self.PER_GROUP, only)
    end
    self:Render()
end

local GROUP = { PLACE = "SEARCH_GROUP_PLACE", QUEST = "SEARCH_GROUP_QUEST", NPC = "SEARCH_GROUP_NPC",
    ITEM = "SEARCH_GROUP_ITEM", OBJECT = "SEARCH_GROUP_OBJECT" }

-- The flat list on screen: a title per group, found rows, an item's sources under it when open.
function V:Flatten()
    local items, kind = {}, nil
    for _, row in ipairs(self.found or {}) do
        if row.kind ~= kind then
            kind = row.kind
            items[#items + 1] = { header = true, name = L()[GROUP[kind]] }
        end
        items[#items + 1] = row
    end
    self.items = items
    return items
end

local function Selectable(item) return item and not item.header and not item.empty end

function V:Status()
    local search, text = MS.JourneySearch, self.query or ""
    if text == "" then return nil end
    if search.state == "BUILDING" then return L().SEARCH_BUILDING end
    if #MS.JourneySearch.Normalize(text) < 2 then return L().SEARCH_SHORT end
    if #(self.found or {}) == 0 then
        return search.state == "PLACES_ONLY" and L().SEARCH_NO_QUESTIEDB or L().SEARCH_NONE
    end
    return self.notice
end

function V:Button(index)
    local button = self.buttons[index]
    if button then return button end
    button = CreateFrame("Button", nil, self.list)
    button.hover = button:CreateTexture(nil, "BACKGROUND")
    button.hover:SetAllPoints(button)
    Style:Color(button.hover, "backgroundPanel")
    button.hover:Hide()
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetSize(20, 20)
    button.icon:SetPoint("LEFT", button, "LEFT", 8, 0)
    button.name = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    button.name:SetJustifyH("LEFT")
    button.name:SetWordWrap(false)
    button.detail = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    button.detail:SetJustifyH("LEFT")
    button.detail:SetWordWrap(false)
    Style:Body(button.detail, "SMALL", "textSecondary")
    button:SetScript("OnEnter", function(owner)
        if Selectable(V.items[owner.index]) then V.selected = owner.index; V:Paint() end
    end)
    button:SetScript("OnClick", function(owner) V:Choose(owner.index) end)
    self.buttons[index] = button
    return button
end

function V:Detail(item)
    if item.empty then return "" end
    local detail = MS.JourneySearch:Detail(item) or ""
    if item.role then return L()["SEARCH_ROLE_" .. item.role] .. " · " .. detail end
    if item.kind == "ITEM" then detail = detail .. " · " .. L().SEARCH_ITEM_SOURCES end
    return detail
end

function V:Draw(button, item, top, indent)
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", self.list, "TOPLEFT", indent, -top)
    button:SetPoint("TOPRIGHT", self.list, "TOPRIGHT", 0, -top)
    button.name:ClearAllPoints()
    button.detail:ClearAllPoints()
    if item.header then
        button:SetHeight(self.HEADER)
        button.icon:Hide()
        button.detail:Hide()
        button.name:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 10, 3)
        button.name:SetPoint("RIGHT", button, "RIGHT", -10, 0)
        Style:Body(button.name, "SMALL", "gold")
        button.name:SetText(item.name)
        button:EnableMouse(false)
        return self.HEADER
    end
    button:SetHeight(self.ROW)
    button:EnableMouse(not item.empty)
    local look = not item.empty and MS.JourneySearch:Icon(item)
    if look then
        if look.atlas then button.icon:SetAtlas(look.atlas) else button.icon:SetTexture(look.file) end
        if look.square then button.icon:SetTexCoord(.08, .92, .08, .92) else button.icon:SetTexCoord(0, 1, 0, 1) end
        button.icon:Show()
    else
        button.icon:Hide()
    end
    local left = look and 34 or 10
    button.name:SetPoint("TOPLEFT", button, "TOPLEFT", left, -4)
    button.name:SetPoint("TOPRIGHT", button, "TOPRIGHT", -10, -4)
    button.detail:SetPoint("TOPLEFT", button.name, "BOTTOMLEFT", 0, -2)
    button.detail:SetPoint("TOPRIGHT", button.name, "BOTTOMRIGHT", 0, -2)
    Style:Body(button.name, "BODY", item.empty and "textSecondary" or "textPrimary")
    local name = item.name
    if not item.empty and not item.role then name = MS.JourneySearch.Highlight(name, self.query, Gold(), "|r") end
    button.name:SetText(name)
    button.detail:SetText(self:Detail(item))
    button.detail:Show()
    return self.ROW
end

function V:RenderChips(width)
    local x, gap = 8, 4
    for _, chip in ipairs(self.chips) do
        local w = math.max(40, (chip.label:GetStringWidth() or 30) + 16)
        chip:SetWidth(w)
        chip:ClearAllPoints()
        chip:SetPoint("TOPLEFT", self.list, "TOPLEFT", x, -4)
        local on = chip.key == self.filter
        Style:Color(chip.back, on and "parchmentDark" or "backgroundPanel")
        Style:Text(chip.label, on and "textPrimary" or "textSecondary")
        chip:SetShown(x + w <= width)
        x = x + w + gap
    end
end

function V:Render()
    local list, items = self.list, self:Flatten()
    local status = self:Status()
    self:RenderChips(list:GetWidth())
    local top = self.CHIPS + 2
    list.status:ClearAllPoints()
    list.status:SetPoint("TOPLEFT", list, "TOPLEFT", 10, -(top + 4))
    list.status:SetPoint("TOPRIGHT", list, "TOPRIGHT", -10, -(top + 4))
    list.status:SetText(status or "")
    list.status:SetShown(status ~= nil)
    if status then top = top + 22 end
    if self.offset > 0 and not Selectable(items[self.offset]) and items[self.offset] then self.offset = self.offset - 1 end
    local drawn = 0
    for index = 1, self.VISIBLE do
        local item = items[self.offset + index]
        if not item then break end
        local button = self:Button(index)
        button.index = self.offset + index
        top = top + self:Draw(button, item, top, item.role and 14 or 0)
        button:Show()
        drawn = index
    end
    for index = drawn + 1, #self.buttons do self.buttons[index]:Hide() end
    list:SetHeight(top + 4)
    list:SetShown((self.query or "") ~= "")
    if not Selectable(items[self.selected]) then self:Move(1, true) end
    self:Paint()
end

function V:Paint()
    for _, button in ipairs(self.buttons) do
        if button:IsShown() then button.hover:SetShown(button.index == self.selected) end
    end
end

-- Next selectable row in that direction; headers are skipped.
function V:Move(step, quiet)
    local count = #self.items
    if count == 0 then return end
    local index = self.selected
    repeat index = index + step until index < 1 or index > count or Selectable(self.items[index])
    if index < 1 or index > count then
        if not Selectable(self.items[self.selected]) and step < 0 then return self:Move(1, quiet) end
        return
    end
    self.selected = index
    if self.selected <= self.offset then self.offset = math.max(0, self.selected - 2)
    elseif self.selected > self.offset + self.VISIBLE then self.offset = self.selected - self.VISIBLE end
    if not quiet then self:Render() end
end

function V:Scroll(step)
    local most = math.max(0, #self.items - self.VISIBLE)
    self.offset = math.max(0, math.min(most, self.offset + step))
    self:Render()
end

-- Every spot of the choice, drawn by the map's comfort layer (JourneyMapExtras) as small marks.
function V:SetSpots(item, points)
    self.spots = {}
    if item and points then
        for index = 1, math.min(#points, self.MAX_SPOTS) do
            local point = points[index]
            if point.x then
                self.spots[#self.spots + 1] = { mapID = point.mapID, x = point.x, y = point.y, name = item.name,
                    detail = MS.JourneySearch:Detail(item) }
            end
        end
    end
    if MS.JourneyMapExtras and MS.JourneyMapExtras.map then MS.JourneyMapExtras:Draw() end
end

function V:SpotsOn(mapID)
    local out = {}
    for _, spot in ipairs(self.spots) do
        if spot.mapID == mapID then out[#out + 1] = spot end
    end
    return out
end

function V:Choose(index)
    local item = self.items[index]
    if Selectable(item) then self:Go(item) end
end

-- Opens the card of the choice in the map's right column, then its map: the marker on the
-- nearest spot, every other spot as a small mark; a dungeon's plan for a door or what lives behind it. An item has no spot of its own: its card
-- lists who sells and who drops it. Cards call this too, for the lines naming something.
function V:Go(item)
    self.notice = nil
    local card = MS.JourneySearchCard
    if item.kind ~= "PLACE" and card then card:Show(self.map, item) end
    if item.kind ~= "ITEM" then
        local search = MS.JourneySearch
        local points = search:Points(item)
        local target = search:Nearest(points)
        local map = self.map
        local opened = target and map and (map:Navigate(target.mapID) ~= nil or map.mapID == target.mapID)
        if not opened then
            self:SetSpots(nil)
            if not (card and card:IsShown()) then
                self.notice = L().SEARCH_NO_PLACE
                return self:Render()
            end
        else
            if target.x and MS.JourneyMarker then MS.JourneyMarker:Set(target.mapID, target.x, target.y, time()) end
            self:SetSpots(item, points)
            -- A door, or a creature living behind one: the dungeon's plan opens, as a click on the door does.
            local plan, dungeons = MS.JourneyDungeonMap, MS.JourneyDungeons
            local behind = target.dungeons or (target.entry and dungeons and dungeons:Behind(target.entry))
            if plan and behind and #behind > 0 then plan:Prepare(behind) end
        end
    end
    self.list:Hide()
    self.box:ClearFocus()
end
