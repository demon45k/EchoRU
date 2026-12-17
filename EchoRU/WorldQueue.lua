-- World voiceover priority queue: plays one world voice line at a time,
-- yields to quest voiceover, and throttles repetitive city ambient chatter.
local _, ns = ...

local Q = {}
ns.WorldQueue = Q

Q.CAP = 5
Q.GAP = 0.05
Q.SAME_GAP = 4
Q.WAIT = {
    personal = 30,
    yell = 6,
    say = 10,
    combat = 3,
    gossip = 6,
    scene = 25,
    story = 90,
    dungeon = 60,
}
Q.STORY = 30
Q.AMBIENT = { phrase = 900, speaker = 180, scene = 30, burst = 90 }

local items = {}
local cur
local lastByKey = {}
local ambKey, ambSpeaker, ambBurst = {}, {}, {}
local storyAt, storyEnds
local storyKey = {}
local sceneAt, sceneStart, sceneDrop = {}, {}, {}

local function IsAmbient(it)
    return it.prio ~= 1 and not it.combat and not it.force
end

local function Refuse(scene, now)
    local d = sceneDrop[scene]
    if d and now - d.at < Q.AMBIENT.scene and now - d.start < Q.AMBIENT.burst then
        d.at = now
    else
        sceneDrop[scene] = { at = now, start = now }
    end
end

local function SceneOK(it, now, mult)
    local open, st = sceneAt[it.scene], sceneStart[it.scene]
    if open and now - open < Q.AMBIENT.scene and now - (st or open) < Q.AMBIENT.burst then
        return true
    end
    local dr = sceneDrop[it.scene]
    if dr and now - dr.at < Q.AMBIENT.scene and now - dr.start < Q.AMBIENT.burst then
        dr.at = now
        return false, "scene skipped"
    end
    if st and now - st < Q.AMBIENT.speaker * mult then
        Refuse(it.scene, now)
        return false, "scene cooldown"
    end
    return true
end

local function AmbientOK(it, now, mult)
    mult = mult or 1
    if it.scene then return SceneOK(it, now, mult) end
    local k = ambKey[it.key]
    if k and now - k < Q.AMBIENT.phrase * mult then
        return false, "ambient phrase cooldown"
    end
    local s = it.speaker and ambSpeaker[it.speaker]
    if s and not it.engaged and now - s < Q.AMBIENT.speaker * mult then
        local inScene = now - s < Q.AMBIENT.scene and now - (ambBurst[it.speaker] or s) < Q.AMBIENT.burst
        if not inScene then
            return false, "ambient speaker cooldown"
        end
    end
    return true
end

function Q.Prio(kind, talkedRecently)
    if kind == "whisper" or kind == "party" or talkedRecently then return 1 end
    if kind == "yell" then return 2 end
    return 3
end

local function WaitLimit(it)
    if it.gossip then return Q.WAIT.gossip end
    if it.story then return Q.WAIT.story end
    if it.prio == 1 then return Q.WAIT.personal end
    if it.dungeon then return Q.WAIT.dungeon end
    if it.scene then return Q.WAIT.scene end
    if it.prio == 2 then return Q.WAIT.yell end
    return it.combat and Q.WAIT.combat or Q.WAIT.say
end

function Q.Current(now)
    if cur and now < cur.ends then return cur end
    cur = nil
    return nil
end

local function Expired(it, now)
    local from = it.at
    if it.story and storyEnds and storyEnds > from then from = storyEnds end
    return now - from > WaitLimit(it)
end

local function Insert(it)
    local pos = #items + 1
    for i, x in ipairs(items) do
        if x.prio > it.prio then
            pos = i
            break
        end
    end
    table.insert(items, pos, it)
end

function Q.Push(it, now, busy, sameGap, mult)
    it.at = it.at or now
    local c = Q.Current(now)
    if it.force then return "interrupt" end
    if c and c.key == it.key then return "drop", "already playing" end
    for _, x in ipairs(items) do
        if x.key == it.key then return "drop", "already queued" end
    end
    if now - (lastByKey[it.key] or -999) < (sameGap or Q.SAME_GAP) then
        return "drop", "recent duplicate"
    end
    if it.gossip then
        Q.DropGossip()
        if busy then
            Insert(it)
            return "queued"
        end
        if c and (c.kind == "gossip" or c.prio >= 2) then return "interrupt" end
        if not c and #items == 0 then return "play" end
        Insert(it)
        return "queued"
    end
    it.ambient = IsAmbient(it)
    if it.kind == "say" and not it.combat then
        if it.prio == 1 and it.engaged then storyAt = now end
        local heard = storyKey[it.key]
        if storyAt and now - storyAt < Q.STORY and not (heard and now - heard < Q.AMBIENT.phrase * (mult or 1)) then
            it.prio, it.story = 1, true
        end
    end
    if it.ambient and not it.story then
        local ok, why = AmbientOK(it, now, mult)
        if not ok then return "drop", why end
    end
    if busy then
        if it.prio ~= 1 and not it.dungeon then
            if it.scene then Refuse(it.scene, now) end
            return "drop", "quest voice active"
        end
        Insert(it)
        return "queued"
    end
    if it.combat and it.prio == 3 then
        if c and c.speaker == it.speaker and c.prio == 3 then return "drop", "mob already speaking" end
        for _, x in ipairs(items) do
            if x.speaker == it.speaker and x.prio == 3 then return "drop", "mob already queued" end
        end
    end
    if not c and #items == 0 then return "play" end
    Insert(it)
    if it.story then return "queued" end
    while #items > Q.CAP do
        local worst = 1
        for i, x in ipairs(items) do
            local w = items[worst]
            if x.prio > w.prio or (x.prio == w.prio and x.at >= w.at) then worst = i end
        end
        local x = table.remove(items, worst)
        if x == it then return "drop", "queue full" end
    end
    return "queued"
end

function Q.Take(now, busy)
    local i = 1
    while items[i] do
        if Expired(items[i], now) then
            table.remove(items, i)
        else
            i = i + 1
        end
    end
    if busy or Q.Current(now) then return nil end
    return table.remove(items, 1)
end

function Q.Started(it, now, d)
    cur = { key = it.key, speaker = it.speaker, prio = it.prio, kind = it.kind, started = now, ends = now + (d or 3) }
    lastByKey[it.key] = now
    if it.story then
        storyEnds, storyKey[it.key] = now + (d or 3), now
    end
    if it.ambient then
        ambKey[it.key] = now
        if it.scene then
            local open, st = sceneAt[it.scene], sceneStart[it.scene]
            if not (open and now - open < Q.AMBIENT.scene and now - (st or open) < Q.AMBIENT.burst) then
                sceneStart[it.scene] = now
            end
            sceneAt[it.scene] = now
        end
        if it.speaker then
            local s = ambSpeaker[it.speaker]
            if not s or now - s >= Q.AMBIENT.scene then ambBurst[it.speaker] = now end
            ambSpeaker[it.speaker] = now
        end
    end
end

function Q.StopCurrent(now)
    local had = Q.Current(now) ~= nil
    cur = nil
    return had
end

function Q.DropGossip()
    local i = 1
    while items[i] do
        if items[i].gossip then
            table.remove(items, i)
        else
            i = i + 1
        end
    end
end

function Q.MainStarted(now)
    local had = Q.StopCurrent(now)
    local i = 1
    while items[i] do
        local x = items[i]
        if x.gossip or (x.prio ~= 1 and not x.dungeon) then
            if x.scene then Refuse(x.scene, now) end
            table.remove(items, i)
        else
            i = i + 1
        end
    end
    return had
end

function Q.NextCheck(now, busy)
    local c = Q.Current(now)
    if c then return math.max(0.01, c.ends - now + Q.GAP) end
    if #items == 0 then return nil end
    if busy then
        local soonest = 30
        for _, x in ipairs(items) do
            local left = WaitLimit(x) - (now - x.at)
            if left < soonest then soonest = left end
        end
        return math.max(0.2, soonest + 0.05)
    end
    return 0.01
end

function Q.Pending()
    return #items
end

function Q.Reset()
    cur = nil
    for i = #items, 1, -1 do items[i] = nil end
end
