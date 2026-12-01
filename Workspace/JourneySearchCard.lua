local MS = _G.MS
local Style = MS.JourneyUIStyle

-- The card of a search choice, over the right column of the map: name and portrait, the creature
-- in 3D on a dark stage (it turns with the mouse) with chips for its level, rank, stance and
-- health, then what to know: quests given and handed in, objectives, who gives a quest and where
-- it ends, where an item is found. A line naming something opens it.
-- A creature the client cannot draw keeps its icon; the card says so in one line.
MS.JourneySearchCard = { lines = {}, chips = {}, MODEL = 250, MODEL_MAX = 380, MODEL_SHARE = .45, MODEL_WAIT = 1.5,
    MODEL_DISTANCE = 1.2, MAX_LINES = 40, PORTRAIT = 40, CHIP = 22 }
local Card = MS.JourneySearchCard

local EDGE = "Interface\\Buttons\\WHITE8X8"
local ROUND = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local LINK = "› "
local TONES = { GOLD = { text = "gold", edge = "borderActive" }, HOSTILE = { rgb = { 1, .48, .4 }, edge = "borderMuted" },
    FRIENDLY = { text = "success", edge = "borderMuted" } }

local function L() return MS.L end

local function Label(parent, kind, token, color)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    if kind == "HEADING" then Style:Heading(label, token, color) else Style:Body(label, token, color) end
    label:SetJustifyH("LEFT")
    return label
end

local function Boxed(parent, fill, edge)
    local ok, frame = pcall(CreateFrame, "Frame", nil, parent, "BackdropTemplate")
    if not ok then frame = CreateFrame("Frame", nil, parent) end
    if type(frame.SetBackdrop) == "function" then
        frame:SetBackdrop({ bgFile = Style.grainTexture, tile = true, tileSize = Style.grainSize, edgeFile = EDGE, edgeSize = 1 })
        frame:SetBackdropColor(unpack(fill))
        frame:SetBackdropBorderColor(unpack(edge))
    end
    return frame
end

function Card:Create(map)
    if self.frame or not map or not map.side then return self.frame ~= nil end
    self.map = map
    local frame = Style:PaperInset(map.side)
    frame:SetPoint("TOPLEFT", map.side, "TOPLEFT", 6, -6)
    frame:SetPoint("BOTTOMRIGHT", map.side, "BOTTOMRIGHT", -6, 6)
    local base = map.detailPanel and map.detailPanel:GetFrameLevel() or map.side:GetFrameLevel()
    frame:SetFrameLevel(base + 10)
    frame:EnableMouse(true)
    self.close = Style:PaperCloseButton(frame, function() Card:Hide() end)
    self.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
    -- The header: an icon, or the creature's round portrait.
    self.badge = CreateFrame("Frame", nil, frame)
    self.badge:SetSize(self.PORTRAIT, self.PORTRAIT)
    self.badge:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -14)
    self.icon = self.badge:CreateTexture(nil, "ARTWORK")
    self.icon:SetPoint("CENTER", self.badge, "CENTER")
    self.icon:SetSize(32, 32)
    if MS.JourneyFaces then
        self.face = MS.JourneyFaces:NewPortrait(self.badge, self.PORTRAIT - 4)
        self.face.frame:SetPoint("CENTER", self.badge, "CENTER")
    end
    self.title = Label(frame, "HEADING", "HEADING", "ink")
    self.title:SetPoint("TOPLEFT", self.badge, "TOPRIGHT", 10, -2)
    self.title:SetPoint("RIGHT", frame, "RIGHT", -32, 0)
    self.title:SetWordWrap(true)
    self.title:SetMaxLines(2)
    self.detail = Label(frame, "BODY", "SECONDARY", "inkSecondary")
    self.detail:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -3)
    self.detail:SetPoint("RIGHT", frame, "RIGHT", -14, 0)
    self.meta = Label(frame, "BODY", "SECONDARY", "inkSecondary")
    self.meta:SetPoint("TOPLEFT", self.detail, "BOTTOMLEFT", 0, -3)
    self.meta:SetPoint("RIGHT", frame, "RIGHT", -14, 0)

    -- A dark stage with a gold edge and a thin inner line, a warm glow behind the creature and
    -- its shadow on the floor, so it stands out from the paper.
    local stage = Boxed(frame, Style.colors.backgroundDeep, Style.colors.borderActive)
    stage:Hide()
    self.stage = stage
    self.glow = stage:CreateTexture(nil, "BORDER")
    self.glow:SetTexture(ROUND)
    self.glow:SetVertexColor(.93, .73, .39, .07)
    self.glow:SetPoint("CENTER", stage, "CENTER", 0, 10)
    self.floor = stage:CreateTexture(nil, "ARTWORK")
    self.floor:SetTexture(ROUND)
    self.floor:SetVertexColor(0, 0, 0, .55)
    self.innerLines = {}
    for index, sides in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local line = stage:CreateTexture(nil, "BORDER")
        line:SetTexture(EDGE)
        line:SetVertexColor(Style.colors.bronze[1], Style.colors.bronze[2], Style.colors.bronze[3], .35)
        line:SetPoint(sides[1], stage, sides[1], index == 4 and -4 or 4, index == 2 and 4 or -4)
        line:SetPoint(sides[2], stage, sides[2], index == 3 and 4 or -4, index == 1 and -4 or 4)
        if index <= 2 then line:SetHeight(1) else line:SetWidth(1) end
        self.innerLines[index] = line
    end
    local model = CreateFrame("PlayerModel", nil, stage)
    model:SetPoint("TOPLEFT", stage, "TOPLEFT", 2, -2)
    model:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -2, 2)
    model:EnableMouse(true)
    model:SetScript("OnMouseDown", function(owner) owner.turning = GetCursorPosition() end)
    model:SetScript("OnMouseUp", function(owner) owner.turning = nil end)
    model:SetScript("OnHide", function(owner) owner.turning = nil end)
    model:SetScript("OnUpdate", function(owner)
        if not owner.turning then return end
        local x = GetCursorPosition()
        owner.facing = (owner.facing or 0) + (x - owner.turning) / 80
        owner.turning = x
        owner:SetFacing(owner.facing)
    end)
    self.model = model
    -- Chips sit over the model, along the bottom of the stage.
    self.chipRow = CreateFrame("Frame", nil, stage)
    self.chipRow:SetFrameLevel(model:GetFrameLevel() + 5)
    self.chipRow:SetPoint("BOTTOMLEFT", stage, "BOTTOMLEFT", 10, 10)
    self.chipRow:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -10, 10)
    self.chipRow:SetHeight(self.CHIP)
    self.modelNote = Label(frame, "BODY", "SMALL", "inkSecondary")

    local scroll = CreateFrame("ScrollFrame", nil, frame)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(owner, delta)
        local most = math.max(0, Card.child:GetHeight() - owner:GetHeight())
        owner:SetVerticalScroll(math.max(0, math.min(most, owner:GetVerticalScroll() - delta * 36)))
    end)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(1, 1)
    scroll:SetScrollChild(child)
    self.scroll, self.child = scroll, child
    frame:Hide()
    self.frame = frame
    return true
end

function Card:Chip(index)
    local chip = self.chips[index]
    if chip then return chip end
    chip = Boxed(self.chipRow, { 0, 0, 0, .6 }, Style.colors.borderMuted)
    chip:SetHeight(self.CHIP)
    chip.label = Label(chip, "BODY", "SMALL", "textPrimary")
    chip.label:SetPoint("CENTER", chip, "CENTER", 0, 0)
    self.chips[index] = chip
    return chip
end

function Card:PaintChips(list)
    local x, room = 0, math.max(60, (self.stage:GetWidth() or 300) - 20)
    for index, data in ipairs(list or {}) do
        local chip = self:Chip(index)
        local tone = TONES[data.tone]
        chip.label:SetText(data.text)
        if tone and tone.rgb then chip.label:SetTextColor(tone.rgb[1], tone.rgb[2], tone.rgb[3])
        else Style:Text(chip.label, tone and tone.text or "textPrimary") end
        if type(chip.SetBackdropBorderColor) == "function" then
            chip:SetBackdropBorderColor(unpack(Style.colors[tone and tone.edge or "borderMuted"]))
        end
        local width = math.floor((chip.label:GetStringWidth() or 40) + 16)
        chip:SetWidth(width)
        chip:ClearAllPoints()
        chip:SetPoint("BOTTOMLEFT", self.chipRow, "BOTTOMLEFT", x, 0)
        chip:SetShown(x + width <= room)
        x = x + width + 6
    end
    for index = #(list or {}) + 1, #self.chips do self.chips[index]:Hide() end
end

function Card:Line(index)
    local line = self.lines[index]
    if line then return line end
    line = CreateFrame("Button", nil, self.child)
    line.label = Label(line, "BODY", "BODY", "ink")
    line.label:SetPoint("TOPLEFT", line, "TOPLEFT", 0, 0)
    line.label:SetWordWrap(true)
    line.rule = line:CreateTexture(nil, "ARTWORK")
    line.rule:SetTexture(EDGE)
    line.rule:SetPoint("BOTTOMLEFT", line, "BOTTOMLEFT", 0, 0)
    line.rule:SetPoint("BOTTOMRIGHT", line, "BOTTOMRIGHT", 0, 0)
    line.rule:SetHeight(1)
    local muted = Style.colors.borderMuted
    line.rule:SetVertexColor(muted[1], muted[2], muted[3], .7)
    line:SetScript("OnEnter", function(owner) if owner.row then Style:Text(owner.label, "paperAccent") end end)
    line:SetScript("OnLeave", function(owner) Style:Text(owner.label, owner.color or "ink") end)
    line:SetScript("OnClick", function(owner)
        if owner.row and MS.JourneyMapSearch then MS.JourneyMapSearch:Go(owner.row) end
    end)
    self.lines[index] = line
    return line
end

-- A model counts as drawn once the client reports what it shows.
-- The client's stand-in look for a creature it does not know yet does not count.
local function Loaded(model)
    local faces = MS.JourneyFaces
    if type(model.GetDisplayInfo) == "function" then
        local ok, value = pcall(model.GetDisplayInfo, model)
        return ok and type(value) == "number" and value > 0 and not (faces and faces:IsPlaceholder(value))
    end
    if type(model.GetModelFileID) == "function" then
        local ok, value = pcall(model.GetModelFileID, model)
        return ok and type(value) == "number" and value > 0
    end
    return false
end

-- The whole creature in the frame: the camera steps back from its default close shot.
function Card:FrameModel()
    local model = self.model
    for _, call in ipairs({ { "SetPortraitZoom", 0 }, { "SetCamDistanceScale", self.MODEL_DISTANCE },
        { "SetPosition", 0, 0, 0 } }) do
        if type(model[call[1]]) == "function" then pcall(model[call[1]], model, call[2], call[3], call[4]) end
    end
end

-- The 3D creature, on a model already placed and shown (a hidden or unsized model loads
-- nothing). Asked twice; then one line says there is no model for it.
function Card:LoadModel(npcID, attempt)
    local model = self.model
    if self.modelFor ~= npcID then return end
    model:Show()
    pcall(model.ClearModel, model)
    if not pcall(model.SetCreature, model, npcID) then attempt = 2 end
    model.facing = .4
    pcall(model.SetFacing, model, model.facing)
    self:FrameModel()
    local function Check()
        if self.modelFor ~= npcID or not self.frame:IsShown() then return end
        if Loaded(model) then return self:FrameModel() end
        if (attempt or 1) < 2 then return self:LoadModel(npcID, 2) end
        model:Hide()
        self.modelShown = false
        self.modelNote:SetText(L().SEARCH_CARD_NO_MODEL)
        self.modelNote:Show()
        self:Layout()
    end
    if type(_G.C_Timer) == "table" and type(C_Timer.After) == "function" then C_Timer.After(self.MODEL_WAIT, Check) end
end

function Card:Show(map, row)
    if not self:Create(map) then return end
    local data = MS.JourneySearch:Card(row)
    self.data = data
    local look = data.icon
    if look and look.atlas then self.icon:SetAtlas(look.atlas) elseif look then self.icon:SetTexture(look.file) end
    if look and look.square then self.icon:SetTexCoord(.08, .92, .08, .92) else self.icon:SetTexCoord(0, 1, 0, 1) end
    local portrait = self.face and type(data.npcID) == "number"
    if portrait then self.face:SetNPC(data.npcID) end
    if self.face then self.face.frame:SetShown(portrait == true) end
    self.icon:SetShown(not portrait)
    self.title:SetText(data.title or "")
    self.detail:SetText(data.detail or "")
    local meta = {}
    if data.level then meta[#meta + 1] = data.level end
    if data.spots then meta[#meta + 1] = data.spots end
    self.meta:SetText(table.concat(meta, " · "))
    self.meta:SetShown(#meta > 0)
    local npcID = type(data.npcID) == "number" and type(self.model.SetCreature) == "function" and data.npcID or nil
    self.modelFor, self.modelShown = npcID, npcID ~= nil
    self.modelNote:Hide()
    if not npcID then self.model:Hide() end
    self.frame:Show()
    self:Layout()
    if npcID then self:LoadModel(npcID, 1) end
end

function Card:Layout()
    local frame, data = self.frame, self.data
    if not frame or not data then return end
    local width = math.max(120, frame:GetWidth() - 28)
    local top = 14 + math.max(self.PORTRAIT, (self.title:GetStringHeight() or 18) + (self.detail:GetStringHeight() or 14) + 8
        + (self.meta:IsShown() and (self.meta:GetStringHeight() or 14) + 3 or 0)) + 12
    self.stage:ClearAllPoints()
    self.modelNote:ClearAllPoints()
    self.stage:SetShown(self.modelShown == true)
    if self.modelShown then
        -- The creature takes a good share of the card, more when the card is tall.
        local height = math.floor(math.max(self.MODEL, math.min(self.MODEL_MAX, (frame:GetHeight() or 0) * self.MODEL_SHARE)))
        self.stage:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -top)
        self.stage:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -top)
        self.stage:SetHeight(height)
        local size = math.min(width, height) * .9
        self.glow:SetSize(size, size)
        self.floor:ClearAllPoints()
        self.floor:SetPoint("BOTTOM", self.stage, "BOTTOM", 0, height * .1)
        self.floor:SetSize(size * .55, size * .1)
        self:PaintChips(data.chips)
        top = top + height + 14
    elseif self.modelNote:IsShown() then
        self.modelNote:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -top)
        self.modelNote:SetWidth(width)
        top = top + 20
    end
    self.scroll:ClearAllPoints()
    self.scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -top)
    self.scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -14, 10)
    self.child:SetWidth(width)
    local y, used = 0, 0
    for _, section in ipairs(data.sections) do
        for index = 0, #section.lines do
            if used >= self.MAX_LINES then break end
            used = used + 1
            local line, item = self:Line(used), section.lines[index]
            local heading = index == 0
            local row = item and item.row or nil
            line.row = row
            line.color = heading and "paperAccent" or "ink"
            Style:Body(line.label, "BODY", line.color)
            line.label:SetWidth(width - (heading and 0 or 10))
            -- A line that opens something says so with a small arrow.
            line.label:SetText(heading and section.title or ((row and LINK or "") .. item.text))
            line.rule:SetShown(heading)
            local height = math.max(16, line.label:GetStringHeight() or 16) + (heading and 5 or 0)
            local gap = heading and y > 0 and 12 or 0
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", self.child, "TOPLEFT", heading and 0 or 10, -(y + gap))
            line:SetSize(heading and width or width - 10, height)
            line:EnableMouse(row ~= nil)
            line:Show()
            y = y + gap + height + (heading and 6 or 4)
        end
    end
    for index = used + 1, #self.lines do self.lines[index]:Hide() end
    self.child:SetHeight(math.max(1, y))
    self.scroll:SetVerticalScroll(0)
end

function Card:Hide()
    if not self.frame then return end
    self.frame:Hide()
    self.modelFor = nil
    pcall(self.model.ClearModel, self.model)
end

function Card:IsShown()
    return self.frame ~= nil and self.frame:IsShown()
end
