-- Dungeon & boss Russian narrator (audio only, zero Russian UI text).
-- Narrates dungeon prologues, boss halls, pulls, kills, and quest/loot hooks.
local _, ns = ...

local IsSecret = ns.IsSecret
local PULL_DELAY, PULL_WAIT, PULL_LATE, CALM_MAX = 0.2, 5, 10, 120
local VOICE_CPS, VOICE_PAD, VOICE_SECRET, VOICE_LINE_MAX, VOICE_CAP = 14, 1, 5, 12, 10
local SESSION_GAP = 30 * 60
local FANFARE = 4.6

local BOSS_KIND = { pull = true, res = true, fin = true, bag = true }
local S = { inst = nil, data = nil, played = {}, killed = {}, pulled = {}, base = {}, inside = false }

local function Low(s)
    s = s:gsub("\208([\144-\159])", function(c) return "\208" .. string.char(c:byte() + 32) end)
    s = s:gsub("\208([\160-\175])", function(c) return "\209" .. string.char(c:byte() - 32) end)
    return (s:gsub("\208\129", "\209\145"):gsub("\209\145", "\208\181"):gsub("[A-Z]", function(c) return string.char(c:byte() + 32) end))
end

local function Enabled()
    local db = ns.db
    return db and db.enabled and (db.dungeon or db.dungeonBosses) and EchoRUPacks and type(EchoRUPacks.DungeonData) == "table"
end

local function PartOf(ev)
    for _ = 1, 8 do
        if not (ev and ev.trig == "follows") then break end
        local parent
        for _, e in ipairs(S.data and S.data.ev or {}) do
            if e.id == ev.follows then parent = e break end
        end
        ev = parent
    end
    return (ev and BOSS_KIND[ev.k]) and "boss" or "dm"
end

local function Allowed(ev)
    if ev.trig == "follows" then return true end
    local db = ns.db
    if not db then return false end
    return PartOf(ev) == "boss" and db.dungeonBosses or db.dungeon
end

local function InstanceID()
    local _, itype, _, _, _, _, _, id = GetInstanceInfo()
    if (itype == "party" or itype == "raid") and id and not IsSecret(id) and id ~= 0 then return id end
end

local function Chronicle(inst)
    local db = ns.db
    db.dmChronicle = db.dmChronicle or {}
    db.dmChronicle[inst] = db.dmChronicle[inst] or { runs = 0, done = 0 }
    return db.dmChronicle[inst]
end

local function Calm()
    return not (InCombatLockdown and InCombatLockdown()) and not (UnitAffectingCombat and UnitAffectingCombat("player"))
end

local function Alive(enc)
    return enc and not S.killed[enc]
end

local function Touch()
    if S.saved then S.saved.t = time() end
end

local voiceUntil = 0
local function OnBossVoice(text)
    local d = VOICE_SECRET
    if not IsSecret(text) and type(text) == "string" then
        d = math.min(VOICE_LINE_MAX, #(text:gsub("[\128-\191]", "")) / VOICE_CPS + VOICE_PAD)
    end
    voiceUntil = math.max(voiceUntil, GetTime() + d)
end

local function WorldBusy()
    local q = ns.WorldQueue
    return q and q.Current and q.Current(GetTime()) ~= nil or false
end

local function Quiet()
    return GetTime() >= voiceUntil and not WorldBusy()
end

local function Validator(ev)
    local inst, at = S.inst, GetTime()
    return function()
        if not S.inside or S.inst ~= inst then return false end
        if ev.k == "pull" then return Alive(ev.enc) and GetTime() - at < 12 end
        if ev.k == "pod" then return Alive(ev.enc) and Calm() end
        return Calm() or GetTime() - at < 8
    end
end

local function Say(ev)
    if not ev or S.played[ev.id] or not Allowed(ev) then return false end
    if not (ns.db and ns.db.enabled) then return false end
    if not S.inside or InstanceID() ~= S.inst then return false end
    local books = EchoRUPacks and EchoRUPacks.Books
    if not (ev.hash and books and books[ev.hash]) then return false end
    S.played[ev.id] = true
    Touch()
    return ns.Enqueue({ kind = "dm", hash = ev.hash, valid = Validator(ev) })
end

local function OnQuest(q)
    local ok, v = pcall(C_QuestLog.IsOnQuest, q)
    return ok and v == true
end

local function Follow(parentId)
    local n = 0
    for _, ev in ipairs(S.data.ev) do
        if n >= 2 then return end
        if ev.trig == "follows" and ev.follows == parentId and (not ev.q or OnQuest(ev.q)) then
            if Say(ev) then n = n + 1; Follow(ev.id) end
        end
    end
end

local function Play(ev)
    if Say(ev) then Follow(ev.id) return true end
    return false
end

local function WhenCalm(fn)
    if Calm() and Quiet() then fn() return end
    local t0, calmAt, ticker = GetTime(), nil, nil
    ticker = C_Timer.NewTicker(1, function()
        local now = GetTime()
        if Calm() then
            calmAt = calmAt or now
            if Quiet() or now - calmAt >= VOICE_CAP then
                ticker:Cancel()
                fn()
                return
            end
        else
            calmAt = nil
        end
        if now - t0 > CALM_MAX then ticker:Cancel() end
    end)
end

local function Prolog()
    local inst, d = S.inst, S.data
    local db = ns.db
    if not (inst and d and db) then return end
    db.dmProlog = db.dmProlog or {}
    if time() - (db.dmProlog[inst] or 0) < SESSION_GAP then return end
    local repeatRun = Chronicle(inst).done > 0
    local first
    for _, ev in ipairs(d.ev) do
        if ev.trig == (repeatRun and "repeat" or "prolog") then first = ev break end
    end
    if not first then return end
    WhenCalm(function()
        if not Play(first) then return end
        db.dmProlog[inst] = time()
        local list = {}
        for _, ev in ipairs(d.ev) do
            if ev.trig == "prologHook" then
                local ok = (ev.q and OnQuest(ev.q)) or (ev.faction and UnitFactionGroup("player") == ev.faction)
                if ok then list[#list + 1] = ev end
            end
        end
        table.sort(list, function(a, b) return (a.prio or 99) < (b.prio or 99) end)
        for i = 1, math.min(2, #list) do Play(list[i]) end
    end)
end

local function Linear()
    local l = S.data and S.data.layout
    return l == "linear" or l == "linear_with_side"
end

local function PlaceAhead(pos)
    for _, ev in ipairs(S.data.ev) do
        if ev.trig == "sub" and ev.role ~= "side" and ev.role ~= "rare"
            and not S.played[ev.id] and (ev.pos or 0) < pos and Alive(ev.enc) then
            return true
        end
    end
    return false
end

local function NextIntro()
    if not Linear() then return end
    for _, enc in ipairs(S.data.order or {}) do
        if Alive(enc) then
            for _, ev in ipairs(S.data.ev) do
                if ev.k == "pod" and ev.trig == "after" and ev.enc == enc
                    and not S.played[ev.id] and not PlaceAhead(ev.pos or 0) then
                    Play(ev)
                end
            end
            return
        end
    end
end

local function AfterAll()
    for _, ev in ipairs(S.data.ev) do
        if ev.trig == "afterAll" and not S.played[ev.id] and Alive(ev.enc) then
            local all = true
            for _, e in ipairs(ev.encs or {}) do
                if not S.killed[e] then all = false break end
            end
            if all then Play(ev) end
        end
    end
end

local function OnSub()
    local sub = GetSubZoneText and GetSubZoneText()
    if not sub or IsSecret(sub) or sub == "" then return end
    if ns.RuArea then sub = ns.RuArea(sub) or sub end
    local low = Low(sub)
    for _, ev in ipairs(S.data.ev) do
        if ev.trig == "sub" and not S.played[ev.id] and Alive(ev.enc) and ev.sub and Low(ev.sub) == low then
            WhenCalm(function()
                if Alive(ev.enc) and Play(ev) then NextIntro() end
            end)
        end
    end
end

local NewSession -- forward
local lastPullAt = -100
local function OnStart(enc)
    if S.killed[enc] then NewSession(S.inst, S.data) end
    if S.pulled[enc] then return end
    S.pulled[enc] = true
    Touch()
    if GetTime() - lastPullAt < 4 then return end
    lastPullAt = GetTime()
    for _, ev in ipairs(S.data.ev) do
        if ev.trig == "start" and ev.enc == enc then
            local t0 = GetTime()
            C_Timer.After(PULL_DELAY, function()
                local ticker
                ticker = C_Timer.NewTicker(0.5, function()
                    local st, dt = ns.state, GetTime() - t0
                    if st and (st.playing or st.pending or #(ns.queue or {}) > 0) then
                        if dt > PULL_DELAY + PULL_WAIT then ticker:Cancel() end
                    elseif Quiet() or dt >= PULL_LATE then
                        ticker:Cancel()
                        Play(ev)
                    end
                end)
            end)
        end
    end
end

local function KillsAny(list)
    for _, e in ipairs(list) do
        if S.killed[e] then return true end
    end
    return false
end

local function BossModFanfare()
    local dbm = rawget(_G, "DBM")
    local o = type(dbm) == "table" and type(dbm.Options) == "table" and dbm.Options
    if not o then return 0 end
    local v = o.EventSoundVictory2
    if type(v) ~= "string" or v == "" or v:lower():find("none", 1, true) then return 0 end
    return FANFARE
end

local function OnKill(enc)
    if S.killed[enc] then return end
    S.killed[enc] = true
    Touch()
    if not S.counted then
        S.counted = true
        if S.saved then S.saved.counted = true end
        local c = Chronicle(S.inst)
        c.done, c.last = c.done + 1, time()
    end
    local after = WhenCalm
    local wait = BossModFanfare()
    if wait > 0 then
        after = function(fn) C_Timer.After(wait, function() WhenCalm(fn) end) end
    end
    after(function()
        for _, ev in ipairs(S.data.ev) do
            if ev.trig == "kill" and ev.enc == enc then
                local ok = true
                if ev.noKills and KillsAny(ev.noKills) then ok = false end
                if ev.anyKill and not KillsAny(ev.anyKill) then ok = false end
                if ok then Play(ev) end
            end
        end
        AfterAll()
        NextIntro()
    end)
end

local function Present(ev)
    if ev.trig == "bag" then
        local ok, n = pcall(C_Item.GetItemCount, ev.item)
        return ok and n and not IsSecret(n) and n > 0
    elseif ev.trig == "qlog" then
        for _, q in ipairs(ev.quests or {}) do
            if OnQuest(q) then return true end
        end
    end
    return false
end

local function OnBag()
    for _, ev in ipairs(S.data.ev) do
        if (ev.trig == "bag" or ev.trig == "qlog") and not S.played[ev.id] and not S.base[ev.id] and Present(ev) then
            Play(ev)
        end
    end
end

NewSession = function(id, data)
    local db = ns.db
    db.dmSession = db.dmSession or {}
    local s = { played = {}, killed = {}, pulled = {}, base = {}, t = time() }
    db.dmSession[id] = s
    S.inst, S.data, S.saved = id, data, s
    S.played, S.killed, S.pulled, S.base, S.counted = s.played, s.killed, s.pulled, s.base, nil
    for _, ev in ipairs(data.ev) do
        if (ev.trig == "bag" or ev.trig == "qlog") and Present(ev) then s.base[ev.id] = true end
    end
    local c = Chronicle(id)
    c.runs = c.runs + 1
end

local function Enter()
    local id = InstanceID()
    if not id then
        if S.inside then Touch() end
        S.inside = false
        return
    end
    local data = Enabled() and EchoRUPacks.DungeonData[id]
    if not data then
        S.inst, S.inside = nil, false
        return
    end
    local db = ns.db
    local s = db.dmSession and db.dmSession[id]
    if s and time() - (s.t or 0) <= SESSION_GAP then
        if S.inst ~= id then
            S.inst, S.data, S.saved = id, data, s
            s.played, s.killed, s.pulled, s.base = s.played or {}, s.killed or {}, s.pulled or {}, s.base or {}
            S.played, S.killed, S.pulled, S.base, S.counted = s.played, s.killed, s.pulled, s.base, s.counted
        end
    else
        NewSession(id, data)
        C_Timer.After(0.2, Prolog)
    end
    S.inside = true
    Touch()
    OnSub()
end
ns.DungeonRefresh = Enter

local current, killSeenAt = nil, -100
local function AlivePlayer()
    local ok, v = pcall(UnitIsDeadOrGhost, "player")
    if not ok or IsSecret(v) then return true end
    return not v
end

local evFrame = CreateFrame("Frame")
for _, e in ipairs({
    "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS",
    "ENCOUNTER_START", "ENCOUNTER_END", "BOSS_KILL", "BAG_UPDATE_DELAYED", "QUEST_ACCEPTED",
    "CHAT_MSG_MONSTER_YELL", "CHAT_MSG_MONSTER_SAY",
}) do
    pcall(evFrame.RegisterEvent, evFrame, e)
end

evFrame:SetScript("OnEvent", function(_, e, a1, _, _, _, a5)
    if e == "PLAYER_ENTERING_WORLD" or e == "ZONE_CHANGED_NEW_AREA" then
        pcall(Enter)
        return
    end
    if not S.inside or not S.inst or not Enabled() then return end
    if (e == "ENCOUNTER_START" or e == "BOSS_KILL" or e == "ENCOUNTER_END") and a1 and not IsSecret(a1) and S.data.alias then
        a1 = S.data.alias[a1] or a1
    end
    if e == "ZONE_CHANGED" or e == "ZONE_CHANGED_INDOORS" then
        pcall(OnSub)
    elseif e == "ENCOUNTER_START" then
        if a1 and not IsSecret(a1) then current = a1; pcall(OnStart, a1) end
    elseif e == "BOSS_KILL" then
        if a1 and not IsSecret(a1) then
            pcall(OnKill, a1)
        else
            killSeenAt = GetTime()
            if current then pcall(OnKill, current) end
        end
    elseif e == "ENCOUNTER_END" then
        local enc = (a1 and not IsSecret(a1)) and a1 or current
        current = nil
        if not enc then return end
        if IsSecret(a5) then
            if GetTime() - killSeenAt < 10 or AlivePlayer() then pcall(OnKill, enc) end
        elseif tonumber(a5) == 1 then
            pcall(OnKill, enc)
        end
    elseif e == "BAG_UPDATE_DELAYED" or e == "QUEST_ACCEPTED" then
        pcall(OnBag)
    elseif e == "CHAT_MSG_MONSTER_YELL" or e == "CHAT_MSG_MONSTER_SAY" then
        OnBossVoice(a1)
    end
end)
