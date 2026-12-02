local MS = _G.MS

-- The Contacts tab: on the left one list grouped for playing (near you, online elsewhere,
-- offline, other Battle.net friends folded away), with a search and four filters; on the right
-- the card of the chosen player: who they are, where, and what to do with them, and the
-- player's own note. Hidden, it only notes that its data went stale; shown, it reads the lists.
MS.JourneyContactsView = { visible = false, dirty = true, filter = "ALL", query = "", ROW = 46, HEAD = 30,
    folded = { OFFLINE = true, OTHER = true }, refreshCount = 0, MATES_SHOWN = 8 }
local FOLDABLE = { OFFLINE = true, OTHER = true, MATES = true, ASIDE = true }
local View = MS.JourneyContactsView
local Style = MS.JourneyUIStyle
local Contacts = MS.JourneyContacts

local FILTERS = { "ALL", "FRIENDS", "GUILD", "MATES", "LEVEL" }
local CIRCLES = "Interface\\TargetingFrame\\UI-Classes-Circles"
local UNKNOWN = "Interface\\Icons\\INV_Misc_QuestionMark"
local EVENTS = { "FRIENDLIST_UPDATE", "BN_FRIEND_INFO_CHANGED", "BN_FRIEND_ACCOUNT_ONLINE", "BN_FRIEND_ACCOUNT_OFFLINE",
    "GUILD_ROSTER_UPDATE", "ZONE_CHANGED_NEW_AREA", "PLAYER_LEVEL_UP", "PLAYER_LOGOUT" }

local function L() return MS.L end

local function Label(parent, token, color, heading)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    if heading then Style:Heading(label, token, color) else Style:Body(label, token, color) end
    label:SetJustifyH("LEFT")
    return label
end

local function Fill(parent, token, layer)
    local texture = parent:CreateTexture(nil, layer or "BACKGROUND")
    Style:Color(texture, token)
    return texture
end

local function ClassIcon(texture, class)
    local coords = type(_G.CLASS_ICON_TCOORDS) == "table" and class and _G.CLASS_ICON_TCOORDS[class]
    if coords then
        texture:SetTexture(CIRCLES)
        texture:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
    else
        texture:SetTexture(UNKNOWN)
        texture:SetTexCoord(.08, .92, .08, .92)
    end
end

local function ClassColor(class)
    local colors = _G.RAID_CLASS_COLORS
    local color = type(colors) == "table" and class and colors[class]
    if type(color) == "table" and color.r then return color.r, color.g, color.b end
    local text = Style.colors.textPrimary
    return text[1], text[2], text[3]
end

local function ClassName(class)
    local names = _G.LOCALIZED_CLASS_NAMES_MALE
    return type(names) == "table" and class and names[class] or nil
end

-- News: one icon per kind, as in Parcours; the level in blue, coming online in green.
local NEWS_ICONS = { LEVEL = "Interface\\Icons\\Spell_ChargePositive",
    ONLINE = "Interface\\Icons\\INV_Misc_Rune_01" }
local NEWS_HEX = { LEVEL = "ff8fb4f0", ONLINE = "ff7ed36f" }
local GOLD = "ffe8b65a"

local function Paint(text, hex) return "|c" .. hex .. text .. "|r" end

local function ClassHex(class)
    local r, g, b = ClassColor(class)
    return string.format("ff%02x%02x%02x", math.floor(r * 255), math.floor(g * 255), math.floor(b * 255))
end

local function DateText(format, stamp)
    if type(_G.date) ~= "function" or type(stamp) ~= "number" then return nil end
    local ok, text = pcall(_G.date, format, stamp)
    return ok and text or nil
end

local function Button(parent, callback)
    local button = CreateFrame("Button", nil, parent)
    button.back = Fill(button, "ink"); button.back:SetAllPoints(button)
    button.label = Label(button, "BODY", "textPrimary")
    button.label:SetPoint("CENTER", button, "CENTER")
    button.label:SetJustifyH("CENTER")
    button:SetScript("OnClick", function() if button.enabled ~= false then callback() end end)
    Style:Action(button, button.label)
    return button
end

-- Creation -----------------------------------------------------------------------------------

function View:Create(parent)
    if self.frame then return end
    local frame = CreateFrame("Frame", nil, parent)
    self.frame = frame
    self.page = Fill(frame, "backgroundPanel"); self.page:SetAllPoints(frame)
    Style:Material(self.page, "backgroundPanel")
    self.title = Label(frame, "PAGE_TITLE", "gold", true)
    self.title:SetText(L().CONTACTS_TITLE)
    self.summary = Label(frame, "BODY", "textSecondary")
    self.notice = Label(frame, "BODY_LARGE", "textSecondary")
    self.notice:SetJustifyH("CENTER")

    local box = CreateFrame("EditBox", nil, frame)
    box:SetAutoFocus(false); box:SetMaxLetters(40); box:SetHeight(30)
    Style:Body(box, "BODY", "textPrimary")
    box:SetTextInsets(10, 26, 0, 0)
    box.back = Fill(box, "parchmentDark"); box.back:SetAllPoints(box)
    box.edge = Fill(box, "borderActive", "BORDER")
    box.edge:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT"); box.edge:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT"); box.edge:SetHeight(1)
    box.hint = Label(box, "BODY", "textSecondary")
    box.hint:SetPoint("LEFT", box, "LEFT", 10, 0); box.hint:SetPoint("RIGHT", box, "RIGHT", -26, 0)
    box.hint:SetWordWrap(false); box.hint:SetText(L().CONTACTS_SEARCH_HINT)
    box:SetScript("OnTextChanged", function(owner)
        local text = owner:GetText() or ""
        owner.hint:SetShown(text == "")
        if text ~= View.query then View.query = text; View:Render() end
    end)
    box:SetScript("OnEscapePressed", function(owner) owner:SetText(""); owner:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(owner) owner:ClearFocus() end)
    self.box = box

    self.chips = {}
    for _, filter in ipairs(FILTERS) do
        local chip = CreateFrame("Button", nil, frame)
        chip:SetHeight(24)
        chip.back = Fill(chip, "backgroundDeep"); chip.back:SetAllPoints(chip)
        chip.edge = Fill(chip, "borderMuted", "BORDER")
        chip.edge:SetPoint("BOTTOMLEFT", chip, "BOTTOMLEFT"); chip.edge:SetPoint("BOTTOMRIGHT", chip, "BOTTOMRIGHT"); chip.edge:SetHeight(2)
        chip.label = Label(chip, "SMALL", "textSecondary")
        chip.label:SetPoint("CENTER", chip, "CENTER")
        chip.label:SetText(L()["CONTACTS_FILTER_" .. filter])
        chip:SetScript("OnClick", function() View.filter = filter; View:Render() end)
        self.chips[filter] = chip
    end

    self.scroll = CreateFrame("ScrollFrame", nil, frame)
    self.content = CreateFrame("Frame", nil, self.scroll); self.content:SetSize(1, 1)
    self.scroll:SetScrollChild(self.content); self.scroll:EnableMouseWheel(true)
    self.scroll:SetScript("OnMouseWheel", function(scroll, delta)
        local most = math.max(0, View.content:GetHeight() - scroll:GetHeight())
        scroll:SetVerticalScroll(math.max(0, math.min(most, scroll:GetVerticalScroll() - delta * 46)))
    end)
    self.empty = Label(self.content, "BODY", "textSecondary")
    -- "+ 12 more companions" under the eight most recent.
    self.more = CreateFrame("Button", nil, self.content)
    self.more:SetHeight(26)
    self.more.label = Label(self.more, "BODY", "gold")
    self.more.label:SetPoint("LEFT", self.more, "LEFT", 54, 0)
    self.more:SetScript("OnClick", function() View.allMates = not View.allMates; View:PaintRows() end)
    self.more:Hide()
    self.rows, self.heads = {}, {}
    self:CreateCard(frame)
    self:CreatePanes(frame)
    self:CreateFeed(frame)
    frame:Hide()
end

function View:Row(index)
    local row = self.rows[index]
    if row then return row end
    row = CreateFrame("Button", nil, self.content)
    row:SetHeight(self.ROW)
    row.back = Fill(row, "backgroundRaised"); row.back:SetAllPoints(row); row.back:Hide()
    row.mark = Fill(row, "gold", "ARTWORK")
    row.mark:SetPoint("TOPLEFT", row, "TOPLEFT"); row.mark:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT"); row.mark:SetWidth(3)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(34, 34); row.icon:SetPoint("LEFT", row, "LEFT", 10, 0)
    row.dot = row:CreateTexture(nil, "OVERLAY")
    row.dot:SetSize(14, 14); row.dot:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", 4, -3)
    row.name = Label(row, "BODY_LARGE", "textPrimary")
    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 54, -6); row.name:SetWordWrap(false)
    row.sub = Label(row, "SMALL", "textSecondary")
    row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3); row.sub:SetWordWrap(false)
    row.tag = Label(row, "SMALL", "bronze")
    row.tag:SetPoint("RIGHT", row, "RIGHT", -10, 0); row.tag:SetJustifyH("RIGHT")
    row:SetScript("OnEnter", function(owner) if View.selected ~= owner.contact then owner.back:Show(); owner.back:SetAlpha(.5) end end)
    row:SetScript("OnLeave", function(owner) if View.selected ~= owner.contact then owner.back:Hide() end end)
    row:SetScript("OnClick", function(owner) View:Select(owner.contact) end)
    self.rows[index] = row
    return row
end

function View:Head(index)
    local head = self.heads[index]
    if head then return head end
    head = CreateFrame("Button", nil, self.content)
    head:SetHeight(self.HEAD)
    head.label = Label(head, "SECTION", "gold")
    head.label:SetPoint("BOTTOMLEFT", head, "BOTTOMLEFT", 4, 6)
    head.count = Label(head, "SMALL", "textSecondary")
    head.count:SetPoint("BOTTOMRIGHT", head, "BOTTOMRIGHT", -6, 7); head.count:SetJustifyH("RIGHT")
    head.rule = Fill(head, "borderMuted", "ARTWORK")
    head.rule:SetPoint("BOTTOMLEFT", head, "BOTTOMLEFT", 0, 1); head.rule:SetPoint("BOTTOMRIGHT", head, "BOTTOMRIGHT", 0, 1)
    head.rule:SetHeight(1)
    head:SetScript("OnClick", function(owner)
        if owner.foldable then View.folded[owner.group] = not View.folded[owner.group]; View:Render() end
    end)
    self.heads[index] = head
    return head
end

-- The right column shows the chosen player's card or the news of everyone.
function View:CreatePanes(parent)
    self.panes = {}
    for _, pane in ipairs({ "CARD", "NEWS" }) do
        local button = CreateFrame("Button", nil, parent)
        button:SetHeight(26)
        button.back = Fill(button, "backgroundDeep"); button.back:SetAllPoints(button)
        button.edge = Fill(button, "borderMuted", "BORDER")
        button.edge:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT"); button.edge:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT")
        button.edge:SetHeight(2)
        button.label = Label(button, "BODY", "textSecondary")
        button.label:SetPoint("CENTER", button, "CENTER")
        button:SetScript("OnClick", function() View.pane = pane; View:PaintRight() end)
        self.panes[pane] = button
    end
end

function View:CreateFeed(parent)
    local feed = CreateFrame("Frame", nil, parent)
    self.feed = feed
    feed.title = Label(feed, "BODY", "textSecondary")
    feed.title:SetPoint("LEFT", feed, "TOPLEFT", 2, -13)
    feed.title:SetText(L().CONTACTS_NEWS_TITLE)
    feed.toggle = Button(feed, function()
        Contacts:SetNewsOff(not Contacts:NewsOff())
        View:PaintRight()
    end)
    feed.toggle:SetHeight(26)
    feed.toggle:SetPoint("TOPRIGHT", feed, "TOPRIGHT", 0, 0)
    feed.scroll = CreateFrame("ScrollFrame", nil, feed)
    feed.scroll:SetPoint("TOPLEFT", feed, "TOPLEFT", 0, -40)
    feed.scroll:SetPoint("BOTTOMRIGHT", feed, "BOTTOMRIGHT", 0, 0)
    feed.content = CreateFrame("Frame", nil, feed.scroll); feed.content:SetSize(1, 1)
    feed.scroll:SetScrollChild(feed.content); feed.scroll:EnableMouseWheel(true)
    feed.scroll:SetScript("OnMouseWheel", function(scroll, delta)
        local most = math.max(0, feed.content:GetHeight() - scroll:GetHeight())
        scroll:SetVerticalScroll(math.max(0, math.min(most, scroll:GetVerticalScroll() - delta * 46)))
    end)
    feed.empty = Label(feed.content, "BODY", "textSecondary")
    feed.empty:SetPoint("TOPLEFT", feed.content, "TOPLEFT", 2, -10)
    self.feedLines, self.feedDays = {}, {}
    feed:Hide()
end

-- "Aujourd'hui", "Hier", "28 novembre 2026" over the news of that day.
function View:FeedDay(index)
    local head = self.feedDays[index]
    if head then return head end
    head = CreateFrame("Frame", nil, self.feed.content)
    head:SetHeight(34)
    head.label = Label(head, "SECTION", "gold")
    head.label:SetPoint("BOTTOMLEFT", head, "BOTTOMLEFT", 2, 7)
    head.rule = Fill(head, "borderMuted", "BORDER"); head.rule:SetHeight(1)
    head.rule:SetPoint("BOTTOMLEFT", head, "BOTTOMLEFT"); head.rule:SetPoint("BOTTOMRIGHT", head, "BOTTOMRIGHT")
    self.feedDays[index] = head
    return head
end

-- One line, as in Parcours: the hour, the icon of what happened with the class on it, the
-- name in its class colour, then where and who.
function View:FeedLine(index)
    local line = self.feedLines[index]
    if line then return line end
    line = CreateFrame("Button", nil, self.feed.content)
    line:SetHeight(self.ROW)
    line.back = Fill(line, "backgroundRaised"); line.back:SetAllPoints(line); line.back:Hide()
    line.rule = Fill(line, "borderMuted", "BORDER"); line.rule:SetHeight(1)
    line.rule:SetPoint("BOTTOMLEFT", line, "BOTTOMLEFT"); line.rule:SetPoint("BOTTOMRIGHT", line, "BOTTOMRIGHT")
    line.time = Label(line, "SMALL", "textSecondary")
    line.time:SetJustifyH("RIGHT"); line.time:SetWordWrap(false); line.time:SetWidth(52)
    line.time:SetPoint("LEFT", line, "LEFT", 0, 0)
    local holder = CreateFrame("Frame", nil, line)
    holder:SetSize(30, 30); holder:SetPoint("LEFT", line, "LEFT", 62, 0)
    holder.edge = Fill(holder, "borderMuted", "BACKGROUND")
    holder.edge:SetPoint("TOPLEFT", holder, "TOPLEFT", -1, 1); holder.edge:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 1, -1)
    holder.icon = holder:CreateTexture(nil, "ARTWORK"); holder.icon:SetAllPoints(holder)
    holder.icon:SetTexCoord(.08, .92, .08, .92)
    line.holder = holder
    line.badge = holder:CreateTexture(nil, "OVERLAY")
    line.badge:SetSize(16, 16); line.badge:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 6, -5)
    line.title = Label(line, "BODY", "textPrimary")
    line.title:SetPoint("TOPLEFT", line, "TOPLEFT", 108, -7); line.title:SetWordWrap(false)
    line.meta = Label(line, "SMALL", "textSecondary")
    line.meta:SetPoint("TOPLEFT", line.title, "BOTTOMLEFT", 0, -3); line.meta:SetWordWrap(false)
    line.fresh = Label(line, "SMALL", "success")
    line.fresh:SetPoint("RIGHT", line, "RIGHT", -10, 0); line.fresh:SetJustifyH("RIGHT")
    line.fresh:SetText(L().CONTACTS_NEWS_NEW)
    line:SetScript("OnEnter", function(owner) owner.back:Show(); owner.back:SetAlpha(.5) end)
    line:SetScript("OnLeave", function(owner) owner.back:Hide() end)
    line:SetScript("OnClick", function(owner) View:Open(owner.key) end)
    self.feedLines[index] = line
    return line
end

-- Opens a person's card from their key, wherever they are listed.
function View:Open(key)
    for _, list in ipairs({ self.contacts or {}, self.hidden or {} }) do
        for _, contact in ipairs(list) do
            if contact.key == key then return self:Select(contact) end
        end
    end
end

function View:CreateCard(parent)
    local card = CreateFrame("Frame", nil, parent)
    self.card = card
    card.paper = Fill(card, "paper"); card.paper:SetAllPoints(card)
    Style:Material(card.paper, "paper")
    card.paper:SetDrawLayer("BACKGROUND", 1)
    card.edge = Fill(card, "bronze", "BACKGROUND")
    card.edge:SetDrawLayer("BACKGROUND", 0)
    card.edge:SetPoint("TOPLEFT", card, "TOPLEFT", -1, 1); card.edge:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", 1, -1)
    card.icon = card:CreateTexture(nil, "ARTWORK")
    card.icon:SetSize(60, 60); card.icon:SetPoint("TOPLEFT", card, "TOPLEFT", 18, -18)
    card.name = Label(card, "TITLE", "ink", true)
    card.name:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 14, -6); card.name:SetWordWrap(false)
    card.meta = Label(card, "BODY", "inkSecondary")
    card.meta:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -4)
    card.facts = Label(card, "BODY", "ink")
    card.actions = {}
    local actions = {
        { key = "WHISPER", run = function() Contacts:Whisper(View.selected) end },
        { key = "INVITE", run = function() Contacts:Invite(View.selected) end },
        { key = "MAP", run = function() Contacts:ShowOnMap(View.selected) end },
        { key = "FRIEND", run = function() if Contacts:AddFriend(View.selected) then View:Invalidate() end end },
        { key = "ASIDE", run = function()
            local contact = View.selected
            if contact and Contacts:SetAside(contact, not contact.aside) then View:Refresh() end
        end },
    }
    for index, action in ipairs(actions) do
        local button = Button(card, action.run)
        button:SetHeight(30)
        button.label:SetText(L()["CONTACTS_ACTION_" .. action.key])
        button.key = action.key
        card.actions[index] = button
    end
    card.newsHeading = Label(card, "SECTION", "bronze", true)
    card.newsHeading:SetText(L().CONTACTS_NEWS_HEADING)
    card.newsRule = Fill(card, "bronze", "ARTWORK"); card.newsRule:SetHeight(1)
    card.news = Label(card, "BODY", "ink")
    card.routeHeading = Label(card, "SECTION", "bronze", true)
    card.routeHeading:SetText(L().CONTACTS_ROUTE_HEADING)
    card.routeRule = Fill(card, "bronze", "ARTWORK"); card.routeRule:SetHeight(1)
    card.route = Label(card, "BODY", "ink")
    card.route:SetJustifyV("TOP")
    card.noteHeading = Label(card, "SECTION", "bronze", true)
    card.noteHeading:SetText(L().CONTACTS_NOTE_HEADING)
    card.noteRule = Fill(card, "bronze", "ARTWORK"); card.noteRule:SetHeight(1)
    local note = CreateFrame("EditBox", nil, card)
    note:SetMultiLine(true); note:SetAutoFocus(false); note:SetMaxLetters(Contacts.noteMax)
    Style:Body(note, "BODY", "ink")
    note:SetTextInsets(8, 8, 6, 6)
    note.back = Fill(note, "paperInset"); note.back:SetAllPoints(note)
    note.hint = Label(note, "BODY", "inkSecondary")
    note.hint:SetPoint("TOPLEFT", note, "TOPLEFT", 8, -6); note.hint:SetPoint("RIGHT", note, "RIGHT", -8, 0)
    note.hint:SetText(L().CONTACTS_NOTE_HINT)
    note:SetScript("OnTextChanged", function(owner) owner.hint:SetShown((owner:GetText() or "") == "" and not owner:HasFocus()) end)
    note:SetScript("OnEditFocusGained", function(owner) owner.hint:Hide() end)
    note:SetScript("OnEditFocusLost", function(owner)
        if View.selected then Contacts:SetNote(View.selected, owner:GetText() or "") end
        owner.hint:SetShown((owner:GetText() or "") == "")
        View:PaintRows()
    end)
    note:SetScript("OnEscapePressed", function(owner) owner:ClearFocus() end)
    note:SetScript("OnEnterPressed", function(owner) owner:ClearFocus() end)
    card.note = note
    card.tagsLabel = Label(card, "SMALL", "inkSecondary")
    card.tagsLabel:SetText(L().CONTACTS_TAGS_LABEL)
    local tags = CreateFrame("EditBox", nil, card)
    tags:SetAutoFocus(false); tags:SetMaxLetters(120); tags:SetHeight(26)
    Style:Body(tags, "BODY", "ink")
    tags:SetTextInsets(8, 8, 0, 0)
    tags.back = Fill(tags, "paperInset"); tags.back:SetAllPoints(tags)
    tags.hint = Label(tags, "BODY", "inkSecondary")
    tags.hint:SetPoint("LEFT", tags, "LEFT", 8, 0); tags.hint:SetText(L().CONTACTS_TAGS_HINT)
    tags:SetScript("OnTextChanged", function(owner) owner.hint:SetShown((owner:GetText() or "") == "" and not owner:HasFocus()) end)
    tags:SetScript("OnEditFocusGained", function(owner) owner.hint:Hide() end)
    tags:SetScript("OnEditFocusLost", function(owner)
        if View.selected then Contacts:SetTags(View.selected, owner:GetText() or "") end
        local saved = View.selected and View.selected.tags
        owner:SetText(saved and table.concat(saved, ", ") or "")
        owner.hint:SetShown((owner:GetText() or "") == "")
    end)
    tags:SetScript("OnEscapePressed", function(owner) owner:ClearFocus() end)
    tags:SetScript("OnEnterPressed", function(owner) owner:ClearFocus() end)
    card.tags = tags
    card.private = Label(card, "SMALL", "inkSecondary")
    card.private:SetText(L().CONTACTS_NOTE_PRIVATE)
    card.blank = Label(card, "BODY_LARGE", "inkSecondary")
    card.blank:SetJustifyH("CENTER")
end

-- Placement ----------------------------------------------------------------------------------

function View:Layout(rect)
    if not self.frame then return end
    self.frame:ClearAllPoints()
    self.frame:SetPoint("BOTTOMLEFT", MS.Workspace.frame, "BOTTOMLEFT", rect.x, rect.y)
    self.frame:SetSize(rect.width, rect.height)
    self.width, self.height = rect.width, rect.height
    local margin = rect.width < 760 and 14 or 28
    local listWidth = math.max(280, math.min(520, math.floor(rect.width * .42)))
    self.listWidth = listWidth
    self.title:ClearAllPoints(); self.title:SetPoint("TOPLEFT", self.frame, "TOPLEFT", margin, -18)
    self.summary:ClearAllPoints(); self.summary:SetPoint("LEFT", self.title, "RIGHT", 18, -2)
    self.summary:SetWidth(math.max(1, rect.width - 2 * margin - 220)); self.summary:SetWordWrap(false)
    self.notice:ClearAllPoints(); self.notice:SetPoint("CENTER", self.frame, "CENTER", 0, 20)
    self.notice:SetWidth(math.max(1, rect.width - 2 * margin))
    local top = 70
    self.box:ClearAllPoints(); self.box:SetPoint("TOPLEFT", self.frame, "TOPLEFT", margin, -top)
    self.box:SetWidth(listWidth)
    self.chipTop = top + 38
    self.scroll:ClearAllPoints()
    self.scroll:SetPoint("TOPLEFT", self.frame, "TOPLEFT", margin, -(self.chipTop + 32))
    self.scroll:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", margin, 14)
    self.scroll:SetWidth(listWidth)
    self.content:SetWidth(listWidth)
    self.top = top
    for _, panel in ipairs({ self.card, self.feed }) do
        panel:ClearAllPoints()
        panel:SetPoint("TOPLEFT", self.frame, "TOPLEFT", margin + listWidth + margin, -(top + 34))
        panel:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", -margin, 14)
    end
    self.margin = margin
    if self.visible then self:Render() end
end

function View:PlaceChips()
    local x = self.margin or 28
    for _, filter in ipairs(FILTERS) do
        local chip = self.chips[filter]
        local width = math.max(56, (chip.label:GetStringWidth() or 40) + 30)
        chip:SetWidth(width); chip:ClearAllPoints()
        chip:SetPoint("TOPLEFT", self.frame, "TOPLEFT", x, -self.chipTop)
        local on = self.filter == filter
        Style:Color(chip.edge, on and "borderActive" or "borderMuted")
        Style:Text(chip.label, on and "gold" or "textSecondary")
        chip:Show()
        x = x + width + 8
    end
end

-- Data and drawing ---------------------------------------------------------------------------

function View:Invalidate()
    self.dirty = true
    if self.visible then self:Schedule() end
end

function View:Schedule()
    if self.pending then return end
    self.pending = true
    local timer = _G.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        timer.After(.5, function() View.pending = false; if View.visible then View:Refresh() end end)
    else
        self.pending = false
        self:Refresh()
    end
end

function View:Refresh()
    if not self.frame then return end
    self.refreshCount = self.refreshCount + 1
    self.contacts, self.hidden = Contacts:Collect()
    -- What the player folds stays folded, across sessions.
    local store = Contacts:Store()
    if type(store.folded) ~= "table" then store.folded = { OFFLINE = true, OTHER = true } end
    -- The set aside start folded away.
    if store.folded.ASIDE == nil then store.folded.ASIDE = true end
    self.folded = store.folded
    self.dirty = false
    self:Render()
end

local function Streaming() return MS.BroadcastMode and MS.BroadcastMode:IsOn() end

function View:Render()
    if not self.frame or not self.contacts then return end
    local streaming = Streaming()
    self.notice:SetShown(streaming == true)
    self.box:SetShown(not streaming); self.scroll:SetShown(not streaming); self.card:SetShown(not streaming)
    self.feed:SetShown(false)
    for _, chip in pairs(self.chips) do chip:SetShown(not streaming) end
    for _, button in pairs(self.panes) do button:SetShown(not streaming) end
    if streaming then
        self.notice:SetText(L().CONTACTS_STREAMING)
        self.summary:SetText("")
        return
    end
    local online, near = 0, 0
    for _, contact in ipairs(self.contacts) do
        if contact.online and not contact.aside then online = online + 1 end
        if contact.near and not contact.aside then near = near + 1 end
    end
    local unread = Contacts:Unread()
    self.summary:SetText((near > 0 and string.format(L().CONTACTS_SUMMARY_NEAR, online, near)
        or string.format(L().CONTACTS_SUMMARY, online)) .. (unread > 0 and string.format(L().CONTACTS_SUMMARY_NEWS, unread) or ""))
    self:PlaceChips()
    self.groups = Contacts:Groups(self.contacts, self.hidden, { filter = self.filter, query = self.query, others = true })
    -- Nobody online: the offline list opens by itself.
    local anyOnline = false
    for _, group in ipairs(self.groups) do if group.group == "NEAR" or group.group == "ONLINE" then anyOnline = true end end
    self.openOffline = not anyOnline
    if self.selected then
        local still = false
        for _, contact in ipairs(self.contacts) do
            if contact.key == self.selected.key then self.selected = contact; still = true end
        end
        for _, contact in ipairs(self.hidden or {}) do
            if contact.key == self.selected.key then self.selected = contact; still = true end
        end
        if not still then self.selected = nil end
    end
    if not self.selected and self.groups[1] and (self.groups[1].group == "NEAR" or self.groups[1].group == "ONLINE")
        and not self.groups[1].list[1].aside then
        self.selected = self.groups[1].list[1]
    end
    self:PaintRows()
    self:PaintRight()
end

function View:Folded(group)
    -- A search opens every group: the one sought must not hide.
    if (self.query or "") ~= "" then return false end
    if group == "OFFLINE" and self.openOffline then return false end
    return self.folded[group] == true
end

function View:PaintRows()
    if not self.groups then return end
    local width = self.listWidth or 400
    local y, rowIndex, headIndex, moreShown = 0, 0, 0, false
    for _, group in ipairs(self.groups) do
        headIndex = headIndex + 1
        local head = self:Head(headIndex)
        head.group, head.foldable = group.group, FOLDABLE[group.group] == true
        local folded = head.foldable and self:Folded(group.group)
        local label = L()["CONTACTS_GROUP_" .. group.group]
        if group.group == "NEAR" then
            local zone = _G.GetRealZoneText and _G.GetRealZoneText()
            if type(zone) == "string" and zone ~= "" then label = label .. "  ·  " .. zone end
        end
        if head.foldable then label = (folded and "+  " or "-  ") .. label end
        head.label:SetText(label)
        Style:Text(head.label, (group.group == "OTHER" or group.group == "ASIDE") and "textSecondary" or "gold")
        head.count:SetText(tostring(#group.list))
        head:ClearAllPoints(); head:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -y); head:SetWidth(width)
        head:Show()
        y = y + self.HEAD + 4
        if not folded then
            local limit = #group.list
            if group.group == "MATES" and not self.allMates and (self.query or "") == "" then
                limit = math.min(limit, self.MATES_SHOWN)
            end
            for index, contact in ipairs(group.list) do
                if index > limit then break end
                rowIndex = rowIndex + 1
                local row = self:Row(rowIndex)
                self:PaintRow(row, contact, width)
                row:ClearAllPoints(); row:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -y); row:SetWidth(width)
                row:Show()
                y = y + self.ROW + 2
            end
            if group.group == "MATES" and (self.query or "") == "" and #group.list > self.MATES_SHOWN then
                moreShown = true
                self.more.label:SetText(self.allMates and L().CONTACTS_FEWER_MATES
                    or string.format(L().CONTACTS_MORE_MATES, #group.list - limit))
                self.more:ClearAllPoints(); self.more:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -y)
                self.more:SetWidth(width)
                y = y + 28
            end
        end
        y = y + 12
    end
    self.more:SetShown(moreShown)
    for index = rowIndex + 1, #self.rows do self.rows[index]:Hide() end
    for index = headIndex + 1, #self.heads do self.heads[index]:Hide() end
    local nobody = #self.groups == 0
    self.empty:SetShown(nobody)
    if nobody then
        self.empty:ClearAllPoints(); self.empty:SetPoint("TOPLEFT", self.content, "TOPLEFT", 4, -8)
        self.empty:SetWidth(width - 8)
        local searching = (self.query or "") ~= "" or self.filter ~= "ALL"
        self.empty:SetText(searching and L().CONTACTS_EMPTY_SEARCH or L().CONTACTS_EMPTY)
        y = 80
    end
    self.content:SetHeight(math.max(1, y))
end

function View:Where(contact)
    if contact.other then
        if contact.online then
            return contact.program == "App" and L().CONTACTS_IN_APP or L().CONTACTS_OTHER_GAME
        end
        local since = Contacts:Since(contact)
        return since and string.format(L().CONTACTS_SEEN, since) or L().CONTACTS_OFFLINE
    end
    if contact.online then return contact.zone or L().CONTACTS_ONLINE end
    if contact.companion then
        local ago = contact.route and contact.route.last and Contacts.Ago(Contacts.Now() - contact.route.last)
        return ago and string.format(L().CONTACTS_TOGETHER, ago) or L().CONTACTS_TAG_MATE
    end
    local since = Contacts:Since(contact)
    return since and string.format(L().CONTACTS_SEEN, since) or L().CONTACTS_OFFLINE
end

function View:Who(contact)
    local parts = {}
    local class = ClassName(contact.class)
    if class then parts[#parts + 1] = class end
    if contact.level then parts[#parts + 1] = tostring(contact.level) end
    return table.concat(parts, " ")
end

function View:Tag(contact)
    if contact.bnet then return L().CONTACTS_TAG_BNET end
    if contact.friend then return L().CONTACTS_TAG_FRIEND end
    if contact.guild then return L().CONTACTS_TAG_GUILD end
    if contact.companion then return L().CONTACTS_TAG_MATE end
    return ""
end

function View:PaintRow(row, contact, width)
    row.contact = contact
    ClassIcon(row.icon, contact.class)
    row.icon:SetDesaturated(not contact.online and not contact.companion)
    row.icon:SetAlpha(contact.online and 1 or .7)
    -- The game's own status marks, as in its friends list.
    row.dot:SetTexture(not contact.online and "Interface\\FriendsFrame\\StatusIcon-Offline"
        or contact.dnd and "Interface\\FriendsFrame\\StatusIcon-DnD"
        or contact.afk and "Interface\\FriendsFrame\\StatusIcon-Away" or "Interface\\FriendsFrame\\StatusIcon-Online")
    row.name:SetText(contact.name or contact.accountName or "?")
    if contact.aside then row.icon:SetDesaturated(true); row.icon:SetAlpha(.5) end
    if contact.online and not contact.other and not contact.aside then row.name:SetTextColor(ClassColor(contact.class))
    else Style:Text(row.name, "textSecondary") end
    local who, where = self:Who(contact), self:Where(contact)
    row.sub:SetText(who ~= "" and (who .. "  ·  " .. where) or where)
    row.tag:SetText(contact.note and (self:Tag(contact) .. "  ·  " .. L().CONTACTS_TAG_NOTE) or self:Tag(contact))
    local tagWidth = math.min(110, (row.tag:GetStringWidth() or 0) + 4)
    row.name:SetWidth(math.max(40, width - 54 - tagWidth - 16))
    row.sub:SetWidth(math.max(40, width - 54 - tagWidth - 16))
    local chosen = self.selected and self.selected.key == contact.key
    row.back:SetShown(chosen); row.back:SetAlpha(1)
    row.mark:SetShown(chosen)
end

function View:Facts(contact)
    local lines = {}
    if contact.aside then
        lines[#lines + 1] = L().CONTACTS_FACT_ASIDE
        if Contacts:IgnoredByAside(contact) then lines[#lines + 1] = L().CONTACTS_FACT_IGNORED end
    end
    if contact.other then
        lines[#lines + 1] = self:Where(contact)
    elseif contact.companion then
        lines[#lines + 1] = L().CONTACTS_FACT_MATE
    elseif contact.online then
        lines[#lines + 1] = contact.near and string.format(L().CONTACTS_FACT_NEAR, contact.zone or "")
            or string.format(L().CONTACTS_FACT_ZONE, contact.zone or L().CONTACTS_ONLINE)
        if contact.afk then lines[#lines + 1] = L().CONTACTS_FACT_AFK end
        if contact.dnd then lines[#lines + 1] = L().CONTACTS_FACT_DND end
        local mine = tonumber(_G.UnitLevel and _G.UnitLevel("player"))
        if mine and contact.level then
            local gap = contact.level - mine
            if math.abs(gap) <= Contacts.levelSpan then lines[#lines + 1] = L().CONTACTS_FACT_GROUP_LEVEL
            elseif gap > 0 then lines[#lines + 1] = string.format(L().CONTACTS_FACT_ABOVE, gap)
            else lines[#lines + 1] = string.format(L().CONTACTS_FACT_BELOW, -gap) end
        end
    else
        local since = Contacts:Since(contact)
        lines[#lines + 1] = since and string.format(L().CONTACTS_SEEN, since) or L().CONTACTS_OFFLINE
        if contact.lastZone then lines[#lines + 1] = string.format(L().CONTACTS_FACT_LAST_ZONE, contact.lastZone) end
    end
    return lines
end

-- "3 h 40 ensemble · dernière fois il y a 2 j", then the latest dungeons together.
function View:RouteLines(contact)
    local route = contact and contact.route
    if not route then return nil end
    local lines = {}
    local total, ago = Contacts.Duration(route.seconds), route.last and Contacts.Ago(Contacts.Now() - route.last)
    if total and ago then lines[#lines + 1] = string.format(L().CONTACTS_ROUTE_TOTAL, total, ago)
    elseif total then lines[#lines + 1] = string.format(L().CONTACTS_ROUTE_TOTAL_ONLY, total) end
    for index = 1, math.min(4, #route.runs) do
        local run = route.runs[index]
        local parts = { run.name or L().CONTACTS_ROUTE_DUNGEON }
        if run.total and run.total > 0 then parts[#parts + 1] = string.format(L().CONTACTS_ROUTE_BOSSES, run.bosses or 0, run.total)
        elseif (run.bosses or 0) > 0 then parts[#parts + 1] = string.format(L().CONTACTS_ROUTE_BOSSES_SOME, run.bosses) end
        local length = run.done and run.at and Contacts.Duration(run.at - run.since)
        if length then parts[#parts + 1] = length end
        local when = Contacts.Ago(Contacts.Now() - (run.at or run.since))
        if when then parts[#parts + 1] = when end
        lines[#lines + 1] = "› " .. table.concat(parts, "  ·  ")
    end
    return #lines > 0 and lines or nil
end

function View:PaintPanes()
    local unread = Contacts:Unread()
    local x = (self.margin or 28) * 2 + (self.listWidth or 400)
    for _, pane in ipairs({ "CARD", "NEWS" }) do
        local button = self.panes[pane]
        local text = pane == "CARD" and L().CONTACTS_PANE_CARD
            or unread > 0 and string.format(L().CONTACTS_PANE_NEWS_COUNT, unread) or L().CONTACTS_PANE_NEWS
        button.label:SetText(text)
        local width = math.max(90, (button.label:GetStringWidth() or 60) + 28)
        button:SetWidth(width); button:ClearAllPoints()
        button:SetPoint("TOPLEFT", self.frame, "TOPLEFT", x, -(self.top or 70))
        local on = (self.pane or "CARD") == pane
        Style:Color(button.edge, on and "borderActive" or "borderMuted")
        Style:Text(button.label, on and "gold" or (pane == "NEWS" and unread > 0) and "textPrimary" or "textSecondary")
        button:Show()
        x = x + width + 8
    end
end

function View:PaintRight()
    local news = self.pane == "NEWS"
    self.card:SetShown(not news); self.feed:SetShown(news)
    self:PaintPanes()
    if news then self:PaintFeed() else self:PaintCard() end
end

function View:DayTitle(stamp)
    local now = Contacts.Now()
    local day = DateText("%Y-%m-%d", stamp)
    if day and day == DateText("%Y-%m-%d", now) then return L().JOURNEY_DAY_TODAY end
    if day and day == DateText("%Y-%m-%d", now - 86400) then return (L().JOURNEY_UI_YESTERDAY:gsub("^%l", string.upper)) end
    local progression = MS.JourneyProgressionView
    if progression and type(progression.JournalDateLabel) == "function" then
        local ok, text = pcall(progression.JournalDateLabel, progression, stamp)
        if ok and type(text) == "string" then return text end
    end
    return day or "?"
end

-- "Saber Ashenford  ·  Niveau 36 atteint", the name in its class colour.
function View:NewsTitle(item)
    local name = Paint(item.name or "?", item.class and ClassHex(item.class) or GOLD)
    return name .. "  ·  " .. Paint(Contacts.Sentence(item), NEWS_HEX[item.kind] or GOLD)
end

-- "Chaman niveau 36  ·  Bois de la Pénombre".
function View:NewsMeta(item)
    local parts = {}
    local class = ClassName(item.class)
    if class then parts[#parts + 1] = string.format(L().CONTACTS_META_LEVEL, class, item.level or 0) end
    if item.zone then parts[#parts + 1] = item.zone end
    return table.concat(parts, "  ·  ")
end

function View:PaintFeed()
    local feed = self.feed
    local width = math.max(1, feed:GetWidth() or 300)
    local off = Contacts:NewsOff()
    feed.toggle.label:SetText(off and L().CONTACTS_NEWS_ON or L().CONTACTS_NEWS_OFF)
    feed.toggle:SetWidth(math.max(140, (feed.toggle.label:GetStringWidth() or 100) + 28))
    local items = off and {} or Contacts:News()
    -- What was new when the tab opened stays marked new while it stays open.
    local seen = self.feedSeen or tonumber(Contacts:Store().newsSeenAt) or 0
    local content = feed.content
    content:SetWidth(width)
    local y, lines, days, lastDay = 0, 0, 0, nil
    for _, item in ipairs(items) do
        local day = DateText("%Y-%m-%d", item.at) or "?"
        if day ~= lastDay then
            lastDay, days = day, days + 1
            local head = self:FeedDay(days)
            head.label:SetText(self:DayTitle(item.at))
            head:ClearAllPoints(); head:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y); head:SetWidth(width); head:Show()
            y = y + 38
        end
        lines = lines + 1
        local line = self:FeedLine(lines)
        line.key = item.key
        local hours, minutes = tonumber(DateText("%H", item.at)), tonumber(DateText("%M", item.at))
        line.time:SetText(hours and string.format(L().JOURNEY_DAY_CLOCK, hours, minutes or 0) or "")
        line.holder.icon:SetTexture(NEWS_ICONS[item.kind] or NEWS_ICONS.ONLINE)
        if item.class then ClassIcon(line.badge, item.class) end
        line.badge:SetShown(item.class ~= nil)
        local fresh = (item.at or 0) > seen
        line.fresh:SetShown(fresh)
        local textWidth = math.max(1, width - 108 - (fresh and 80 or 12))
        line.title:SetWidth(textWidth); line.title:SetText(self:NewsTitle(item))
        line.meta:SetWidth(textWidth); line.meta:SetText(self:NewsMeta(item))
        line:ClearAllPoints(); line:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y); line:SetWidth(width); line:Show()
        y = y + self.ROW
    end
    for index = lines + 1, #self.feedLines do self.feedLines[index]:Hide() end
    for index = days + 1, #self.feedDays do self.feedDays[index]:Hide() end
    content:SetHeight(math.max(1, y))
    feed.empty:SetShown(lines == 0)
    feed.empty:SetWidth(math.max(1, width - 4))
    feed.empty:SetText(off and L().CONTACTS_NEWS_ARE_OFF or L().CONTACTS_NEWS_EMPTY)
    if self.visible then Contacts:MarkRead() end
end

-- One titled block of the card (heading, rule, text); returns the next y.
local function Section(card, heading, rule, text, lines, y, width)
    heading:ClearAllPoints(); heading:SetPoint("TOPLEFT", card, "TOPLEFT", 20, -y)
    rule:ClearAllPoints(); rule:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -5); rule:SetWidth(math.max(1, width - 40))
    y = y + math.max(18, heading:GetStringHeight() or 18) + 14
    text:ClearAllPoints(); text:SetPoint("TOPLEFT", card, "TOPLEFT", 20, -y)
    text:SetWidth(math.max(1, width - 40))
    text:SetText(table.concat(lines, "\n"))
    return y + math.max(18, text:GetStringHeight() or 18) + 18
end

-- "› Niveau 36  ·  il y a 2 h" for the chosen person, three at most.
function View:TheirNews(contact)
    if not contact or Contacts:NewsOff() then return nil end
    local lines = {}
    for _, item in ipairs(Contacts:News()) do
        if item.key == contact.key then
            local ago = Contacts.Ago(Contacts.Now() - (item.at or 0))
            lines[#lines + 1] = "› " .. Contacts.Sentence(item) .. (ago and ("  ·  " .. ago) or "")
            if #lines == 3 then break end
        end
    end
    return #lines > 0 and lines or nil
end

function View:PaintCard()
    local card, contact = self.card, self.selected
    local width = math.max(1, card:GetWidth() or 300)
    local shown = contact ~= nil
    for _, part in ipairs({ card.icon, card.name, card.meta, card.facts, card.noteHeading, card.noteRule, card.note, card.private,
        card.tagsLabel, card.tags }) do
        part:SetShown(shown)
    end
    local route = shown and self:RouteLines(contact)
    for _, part in ipairs({ card.routeHeading, card.routeRule, card.route }) do part:SetShown(route ~= nil and route ~= false) end
    local theirs = shown and self:TheirNews(contact)
    for _, part in ipairs({ card.newsHeading, card.newsRule, card.news }) do part:SetShown(theirs ~= nil and theirs ~= false) end
    for _, button in ipairs(card.actions) do button:SetShown(shown) end
    card.blank:SetShown(not shown)
    if not shown then
        card.blank:ClearAllPoints(); card.blank:SetPoint("CENTER", card, "CENTER")
        card.blank:SetWidth(math.max(1, width - 60))
        card.blank:SetText(L().CONTACTS_CARD_BLANK)
        return
    end
    ClassIcon(card.icon, contact.class)
    card.icon:SetDesaturated(not contact.online)
    card.name:SetText(contact.name or contact.accountName or "?")
    card.name:SetWidth(math.max(40, width - 110))
    local meta = {}
    local who = self:Who(contact)
    if who ~= "" then meta[#meta + 1] = (ClassName(contact.class) and string.format(L().CONTACTS_META_LEVEL, ClassName(contact.class), contact.level or 0)) or who end
    -- The Battle.net name, as the game's list shows it (a protected string the game draws).
    if contact.bnet then meta[#meta + 1] = contact.accountName and (L().CONTACTS_TAG_BNET .. " " .. contact.accountName)
        or L().CONTACTS_TAG_BNET end
    if contact.friend then meta[#meta + 1] = L().CONTACTS_TAG_FRIEND end
    if contact.guild then meta[#meta + 1] = contact.rank and (L().CONTACTS_TAG_GUILD .. " (" .. contact.rank .. ")") or L().CONTACTS_TAG_GUILD end
    card.meta:SetText(table.concat(meta, "  ·  "))
    card.meta:SetWidth(math.max(40, width - 110))
    card.facts:ClearAllPoints(); card.facts:SetPoint("TOPLEFT", card, "TOPLEFT", 20, -96)
    card.facts:SetWidth(math.max(1, width - 40))
    card.facts:SetText("› " .. table.concat(self:Facts(contact), "\n› "))
    local y = 96 + math.max(18, card.facts:GetStringHeight() or 18) + 16
    local enabled = {
        WHISPER = (contact.bnID and contact.accountName) or (contact.address and not contact.other) or false,
        INVITE = Contacts:CanInvite(contact),
        MAP = Contacts:MapOf(contact) ~= nil,
        FRIEND = Contacts:CanAddFriend(contact),
        ASIDE = true,
    }
    local column = math.floor((width - 40 - 8) / 2)
    local slot = 0
    for _, button in ipairs(card.actions) do
        if button.key == "ASIDE" then
            button.label:SetText(contact.aside and L().CONTACTS_ACTION_BACK
                or Contacts:CanIgnore(contact) and L().CONTACTS_ACTION_ASIDE_IGNORE or L().CONTACTS_ACTION_ASIDE)
        end
        local on = enabled[button.key] and true or false
        -- Adding as a friend only shows when it applies; the others stay, dimmed.
        if button.key == "FRIEND" and not on then button:Hide()
        else
            button.enabled = on
            button:SetAlpha(on and 1 or .4)
            button:SetWidth(column); button:ClearAllPoints()
            button:SetPoint("TOPLEFT", card, "TOPLEFT", 20 + (slot % 2) * (column + 8), -(y + math.floor(slot / 2) * 38))
            slot = slot + 1
        end
    end
    y = y + math.ceil(slot / 2) * 38 + 14
    if theirs then y = Section(card, card.newsHeading, card.newsRule, card.news, theirs, y, width) end
    if route then y = Section(card, card.routeHeading, card.routeRule, card.route, route, y, width) end
    card.noteHeading:ClearAllPoints(); card.noteHeading:SetPoint("TOPLEFT", card, "TOPLEFT", 20, -y)
    card.noteRule:ClearAllPoints()
    card.noteRule:SetPoint("TOPLEFT", card.noteHeading, "BOTTOMLEFT", 0, -5)
    card.noteRule:SetWidth(math.max(1, width - 40))
    y = y + math.max(18, card.noteHeading:GetStringHeight() or 18) + 14
    card.note:ClearAllPoints(); card.note:SetPoint("TOPLEFT", card, "TOPLEFT", 20, -y)
    card.note:SetWidth(math.max(1, width - 40)); card.note:SetHeight(96)
    if not card.note:HasFocus() then card.note:SetText(contact.note or "") end
    card.note.hint:SetShown((contact.note or "") == "" and not card.note:HasFocus())
    card.tagsLabel:ClearAllPoints(); card.tagsLabel:SetPoint("TOPLEFT", card.note, "BOTTOMLEFT", 0, -10)
    card.tags:ClearAllPoints(); card.tags:SetPoint("TOPLEFT", card.tagsLabel, "BOTTOMLEFT", 0, -4)
    card.tags:SetWidth(math.max(1, width - 40))
    if not card.tags:HasFocus() then card.tags:SetText(contact.tags and table.concat(contact.tags, ", ") or "") end
    card.tags.hint:SetShown(not contact.tags and not card.tags:HasFocus())
    card.private:ClearAllPoints(); card.private:SetPoint("TOPLEFT", card.tags, "BOTTOMLEFT", 0, -8)
    card.private:SetWidth(math.max(1, width - 40))
end

function View:Select(contact)
    if self.card.note:HasFocus() then self.card.note:ClearFocus() end
    if self.card.tags:HasFocus() then self.card.tags:ClearFocus() end
    self.selected, self.pane = contact, "CARD"
    self:PaintRows()
    self:PaintRight()
end

-- Visibility and events ----------------------------------------------------------------------

function View:SetVisible(visible)
    if not self.frame then return end
    self.visible = visible == true
    self.frame:SetShown(self.visible)
    if not self.visible then
        if self.card and self.card.note:HasFocus() then self.card.note:ClearFocus() end
        if self.card and self.card.tags:HasFocus() then self.card.tags:ClearFocus() end
        return
    end
    -- Opening the tab with news waiting shows them first.
    self.pane = Contacts:Unread() > 0 and "NEWS" or self.pane or "CARD"
    self.feedSeen = tonumber(Contacts:Store().newsSeenAt) or 0
    -- The game sends the guild list only when asked.
    local guild = _G.C_GuildInfo
    if type(guild) == "table" and type(guild.GuildRoster) == "function" then pcall(guild.GuildRoster) end
    self:Refresh()
end

function View:OnEvent(event)
    -- The last copy of the day's companions before the game writes the saved data.
    if event == "PLAYER_LOGOUT" then pcall(Contacts.Harvest, Contacts); return end
    if not self.visible then Contacts:Observe() end
    self:Invalidate()
end

function View:Start()
    if self.events or type(_G.CreateFrame) ~= "function" then return end
    local frame = _G.CreateFrame("Frame")
    for _, event in ipairs(EVENTS) do pcall(frame.RegisterEvent, frame, event) end
    frame:SetScript("OnEvent", function(_, event) View:OnEvent(event) end)
    self.events = frame
    -- Parcours keeps two weeks: its companions are copied once a session even if the tab stays shut.
    local timer = _G.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        timer.After(20, function() pcall(Contacts.Harvest, Contacts) end)
    end
    if MS.JourneySettings and MS.JourneySettings.Listen then
        MS.JourneySettings:Listen(function(key) if key == "broadcastMode" and View.visible then View:Render() end end)
    end
end
