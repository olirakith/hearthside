-- Enemy players met in the open world: who attacked the player, whom the player fought, who fell.
-- Forever gives addons no combat log, so this only reads public unit facts: the target, the
-- mouseover, soft targeting and nameplates, and the game's own count of honorable kills, which
-- rises when the game credits the player with an enemy player's death. A secret value is never an answer.
local MS = _G.MS
MS.JourneyRivals = { seen = {}, listeners = {}, falls = {}, stats = { victories = 0, partyKills = 0, honor = 0 } }
local Rivals = MS.JourneyRivals

local ATTACK_RECENT, ATTACK_GUESS, FOUGHT, CREDIT, AGAIN, FORGET = 5, 10, 15, 30, 30, 120

local function Hidden(v) return type(_G.issecretvalue) == "function" and issecretvalue(v) end
local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
end
local function Text(v) return not Hidden(v) and type(v) == "string" and #v > 0 and #v <= 256 and v or nil end
local function Yes(v) return not Hidden(v) and v == true end
local function Now() local t = Call(_G.time); return not Hidden(t) and type(t) == "number" and t or 0 end
local function Known(name) return name and name ~= _G.UNKNOWNOBJECT and name ~= _G.UNKNOWN and name or nil end

-- "Prénom Nom" the way the day log writes group members.
local function FullName(unit)
    local first, second = Call(_G.UnitName, unit)
    first, second = Known(Text(first)), Text(second)
    return first and (second and first .. " " .. second or first) or nil
end

local function Level(unit)
    local level = Call(_G.UnitLevel, unit)
    if Hidden(level) or type(level) ~= "number" then return nil end
    return level > 0 and level or -1
end

-- The record of an enemy player on that unit, made or refreshed; nil for anyone else.
function Rivals:Read(unit, at)
    if not Yes(Call(_G.UnitIsPlayer, unit)) or not Yes(Call(_G.UnitCanAttack, "player", unit)) then return nil end
    local guid, name = Text(Call(_G.UnitGUID, unit)), FullName(unit)
    if not guid or not name then return nil end
    local _, class = Call(_G.UnitClass, unit)
    local r = self.seen[guid] or { guid = guid }
    r.name, r.class, r.level, r.seenAt = name, Text(class) or r.class, Level(unit) or r.level, at
    self.seen[guid] = r
    if Yes(Call(_G.UnitIsUnit, unit .. "target", "player")) then r.attackAt = at end
    -- The player's own target losing health while the player fights: the player is on it.
    if Yes(Call(_G.UnitIsUnit, unit, "target")) and Yes(Call(_G.UnitAffectingCombat, "player")) then r.foughtAt = at end
    return r
end

-- key: one listener per owner, so a module loaded again replaces its own.
function Rivals:Listen(fn, key)
    if type(fn) == "function" then self.listeners[key or (#self.listeners + 1)] = fn end
end

function Rivals:Win(r, at, sure, honored)
    if r.wonAt and at - r.wonAt < AGAIN then return end
    r.wonAt = at
    -- A victory seen before the game credits it: the honorable kill that follows is this one.
    if not honored then self.falls[#self.falls + 1] = at end
    self.stats.victories = self.stats.victories + 1
    self.stats.last = r.name
    for _, fn in pairs(self.listeners) do pcall(fn, r, at, sure) end
end

-- A fallen enemy counts when the player was fighting them just before.
function Rivals:Check(unit, at)
    local guid = Text(Call(_G.UnitGUID, unit))
    local r = guid and self.seen[guid]
    if not r then r = self:Read(unit, at); if not r then return end end
    local dead = Call(_G.UnitIsDeadOrGhost, unit)
    if Hidden(dead) then return end
    if dead ~= true then
        r.dead = nil
        if Yes(Call(_G.UnitCanAttack, "player", unit)) then self:Read(unit, at) end
        return
    end
    if r.dead then return end
    r.dead = true
    if r.foughtAt and at - r.foughtAt <= FOUGHT then self:Win(r, at, false) end
end

local function HonorKills()
    local count = Call(_G.GetPVPLifetimeStats)
    return not Hidden(count) and type(count) == "number" and count >= 0 and count or nil
end

-- The game credited the player with enemy players' deaths: each one goes to the enemy the player
-- fought or was attacked by in the last seconds, one already seen fallen first. A victory already
-- written from a fall a moment ago is that credit, not another one.
function Rivals:Honor(at)
    local count = HonorKills()
    if not count then return end
    local base = self.honor
    self.honor = count
    if not base or count <= base then return end
    self.stats.honor = self.stats.honor + (count - base)
    for _ = 1, math.min(count - base, 5) do
        local fall
        while self.falls[1] and at - self.falls[1] > CREDIT do table.remove(self.falls, 1) end
        if self.falls[1] then
            table.remove(self.falls, 1)
        else
            local best, bestScore
            for _, r in pairs(self.seen) do
                local last = math.max(r.foughtAt or 0, r.attackAt or 0)
                if at - last <= CREDIT and not (r.wonAt and at - r.wonAt < AGAIN) then
                    local score = last + (r.dead and 1000 or 0)
                    if not best or score > bestScore then best, bestScore = r, score end
                end
            end
            if not best then break end
            self:Win(best, at, true, true)
        end
    end
end

-- The enemy player most likely to have just killed the player, or nil.
-- recent: attacked within a few seconds; otherwise a guess from the last ten.
function Rivals:Killer(at)
    local best
    for _, r in pairs(self.seen) do
        if r.attackAt and at >= r.attackAt and at - r.attackAt <= ATTACK_GUESS and (not best or r.attackAt > best.attackAt) then best = r end
    end
    if not best then return nil end
    self.stats.killer = best.name
    return best, at - best.attackAt <= ATTACK_RECENT
end

function Rivals:Forget(at)
    for guid, r in pairs(self.seen) do
        if at - math.max(r.seenAt or 0, r.attackAt or 0, r.foughtAt or 0) > FORGET then self.seen[guid] = nil end
    end
end

local UNIT_EVENTS = { UNIT_TARGET = true, UNIT_HEALTH = true, UNIT_FLAGS = true, NAME_PLATE_UNIT_ADDED = true }
local function Watched(unit)
    return unit == "target" or unit == "mouseover" or unit == "focus" or unit == "softenemy"
        or (type(unit) == "string" and unit:match("^nameplate%d+$") ~= nil)
end

function Rivals:OnEvent(event, a, b, c)
    local at = Now()
    if UNIT_EVENTS[event] then
        if Hidden(a) or not Watched(a) then return end
        if event == "UNIT_TARGET" or event == "NAME_PLATE_UNIT_ADDED" then self:Read(a, at) else self:Check(a, at) end
    elseif event == "PLAYER_TARGET_CHANGED" then self:Check("target", at)
    elseif event == "UPDATE_MOUSEOVER_UNIT" then self:Read("mouseover", at)
    elseif event == "PLAYER_SOFT_ENEMY_CHANGED" then self:Read("softenemy", at)
    elseif event == "PARTY_KILL" then
        -- Where the client still names who killed whom, the player's own kill is certain.
        local attacker, victim = Text(a), Text(b)
        if not attacker or not victim then return end
        self.stats.partyKills = self.stats.partyKills + 1
        local r = self.seen[victim]
        if r and attacker == Text(Call(_G.UnitGUID, "player")) then r.dead = true; self:Win(r, at, true) end
    elseif event == "PLAYER_PVP_KILLS_CHANGED" or event == "PLAYER_DEAD" or event == "PLAYER_ALIVE" then self:Honor(at)
    elseif event == "PLAYER_REGEN_ENABLED" then self:Honor(at); self:Forget(at)
    elseif event == "PLAYER_ENTERING_WORLD" then self.honor = HonorKills()
    end
end

function Rivals:GetStatus()
    local tracked = 0
    for _ in pairs(self.seen) do tracked = tracked + 1 end
    return { tracked = tracked, victories = self.stats.victories, partyKills = self.stats.partyKills,
        lastVictory = self.stats.last, lastKiller = self.stats.killer, honor = self.stats.honor }
end

-- /aj pvp: what was caught, to read in game. Names stay here: the report is only shown to the player.
function Rivals:Report()
    local at, status = Now(), self:GetStatus()
    local lines = { string.format("rivals tracked=%d victories=%d partyKill=%d lastVictory=%s lastKiller=%s",
        status.tracked, status.victories, status.partyKills, tostring(status.lastVictory), tostring(status.lastKiller)) }
    lines[#lines + 1] = string.format("honorKills %s credited=%d", tostring(HonorKills() or "?"), status.honor)
    local function Ago(t) return t and tostring(at - t) .. "s" or "-" end
    for _, r in pairs(self.seen) do
        lines[#lines + 1] = string.format("%s %s %s seen=%s attacked=%s fought=%s dead=%s won=%s", r.name, tostring(r.class),
            tostring(r.level), Ago(r.seenAt), Ago(r.attackAt), Ago(r.foughtAt), tostring(r.dead == true), Ago(r.wonAt))
    end
    return table.concat(lines, "\n")
end

local frame = Call(_G.CreateFrame, "Frame")
if frame then
    Call(frame.SetScript, frame, "OnEvent", function(_, ...) Rivals:OnEvent(...) end)
    for _, event in ipairs({ "UNIT_TARGET", "UNIT_HEALTH", "UNIT_FLAGS", "NAME_PLATE_UNIT_ADDED", "PLAYER_TARGET_CHANGED",
        "UPDATE_MOUSEOVER_UNIT", "PLAYER_SOFT_ENEMY_CHANGED", "PARTY_KILL", "PLAYER_REGEN_ENABLED", "PLAYER_PVP_KILLS_CHANGED",
        "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_ENTERING_WORLD" }) do
        Call(frame.RegisterEvent, frame, event)
    end
end
