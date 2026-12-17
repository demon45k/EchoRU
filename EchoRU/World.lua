-- EchoRU: World NPC, mob, boss, and city guard Russian voiceover.
-- Matches English (and Russian) monster/NPC speech lines to Russian voice files
-- without modifying chat, bubbles, subtitles, or any game text.
local ADDON, ns = ...

local SOUND_DIR = "Interface\\AddOns\\EchoRU_World\\Sounds\\w\\"
local BOSS_DIR = "Interface\\AddOns\\EchoRU_Voices\\Sounds\\boss\\"
local WQ = ns.WorldQueue
local IsSecret = ns.IsSecret

local CHATTER = { rare = 2, normal = 1, often = 1 / 3 }

local function WorldEnabled()
    return ns.db and ns.db.enabled and ns.db.world
end

local function GuardsEnabled()
    return WorldEnabled() and ns.db.guards
end

-- Exact text normalization matching the precomputed WorldEN / WorldIndex hashes.
local MB_PUNCT = { "«", "»", "—", "–", "…", "“", "”", "„" }
local function Norm(text, tpl)
    local s = tpl and text:gsub("|3%-(%d)%((.-)%)", "QQ%1") or text:gsub("|3%-%d%((.-)%)", "%1")
    local me = UnitName("player")
    if me and me ~= "" and not IsSecret(me) then
        s = s:gsub((me:gsub("%p", "%%%0")), "$n")
    end
    s = s:gsub("ё", "е"):gsub("Ё", "Е")
    for _, p in ipairs(MB_PUNCT) do
        s = s:gsub(p, "")
    end
    return (s:gsub("[%c !\"#$%%&'()*+,%-./:;<=>?@%[\\%]^_`{|}~]", ""))
end

local function ENFlag(f, i)
    local c = f and f:sub(i, i) or ""
    return c ~= "" and c or "-"
end

local function ENKey(n, sex, ok)
    local en = ns.WorldEN
    if not en or not n or n:find("[\208\209]") then return nil end
    local v = en[ns.TextHash(n)]
    if type(v) == "string" then
        v = { v }
    elseif type(v) ~= "table" then
        return nil
    end
    local me = UnitSex("player")
    local ps = (not IsSecret(me) and me == 3) and "f" or "m"
    local ss = (not IsSecret(sex) and (sex == 3 and "f" or sex == 2 and "m")) or nil
    local best, bs
    for i, k in ipairs(v) do
        local s, p = ENFlag(v.s, i), ENFlag(v.p, i)
        if (p == "-" or p == ps) and (s == "-" or not ss or s == ss) then
            local sc = ok(k)
            if sc then
                sc = sc + ((ss and s == ss) and 1 or 0)
                if not bs or sc > bs then
                    best, bs = k, sc
                end
            end
        end
    end
    return best
end

local MAX_NAME_TRIES = 8

local function ReplaceWord(text, word)
    local out, i = {}, 1
    while true do
        local s, e = text:find(word, i, true)
        if not s then break end
        local before, after = text:sub(s - 1, s - 1), text:sub(e + 1, e + 1)
        local whole = (s == 1 or not before:find("[A-Za-z\128-\255]")) and not after:find("[A-Za-z\128-\255]")
        out[#out + 1] = text:sub(i, s - 1) .. (whole and "$n" or word)
        i = e + 1
    end
    out[#out + 1] = text:sub(i)
    return table.concat(out)
end

-- If an NPC addresses another player by name, try replacing capitalized words with $n.
local function OtherNameKey(text, pack, sex, ok)
    local tries = 0
    for pos, word in text:gmatch("()([A-Za-z\192-\255][A-Za-z\128-\255]*)") do
        local b1, b2 = word:byte(1, 2)
        local upper = (b1 >= 65 and b1 <= 90)
            or (b1 == 208 and b2 and b2 >= 128 and b2 <= 175)
            or (b1 == 195 and b2 and b2 >= 128 and b2 <= 158)
            or b1 >= 224
        if upper then
            tries = tries + 1
            if tries > MAX_NAME_TRIES then return nil end
            local one = text:sub(1, pos - 1) .. "$n" .. text:sub(pos + #word)
            local n1 = Norm(one)
            local key = ns.TextHash(n1)
            if pack[key] then return key end
            local ek = ok and ENKey(n1, sex, ok)
            if ek then return ek end
            local all = ReplaceWord(text, word)
            if all ~= one then
                local n2 = Norm(all)
                key = ns.TextHash(n2)
                if pack[key] then return key end
                ek = ok and ENKey(n2, sex, ok)
                if ek then return ek end
            end
        end
    end
end

local function CreatureID(guid)
    if not guid or IsSecret(guid) then return nil end
    local kind, _, _, _, _, id = strsplit("-", guid)
    if kind ~= "Creature" and kind ~= "Vehicle" and kind ~= "Pet" then return nil end
    return tonumber(id)
end

local function CreatureByName(name)
    if not name or name == "" then return nil end
    local units = { "target", "mouseover", "focus", "pet", "partypet1", "partypet2", "partypet3", "partypet4" }
    for i = 1, 40 do units[#units + 1] = "nameplate" .. i end
    for _, u in ipairs(units) do
        if UnitExists(u) and not UnitIsPlayer(u) then
            local n = UnitName(u)
            if n and not IsSecret(n) and n == name then
                local id = CreatureID(UnitGUID(u))
                if id then
                    local sex = UnitSex(u)
                    return id, not IsSecret(sex) and sex or nil
                end
            end
        end
    end
end

local function IsNamedGroup(g)
    return type(g) == "string" and g:match("^npc%d+$") ~= nil
end

local function Pick(entry, cid, group)
    local npcs = EchoRUPacks and EchoRUPacks.WorldNpc
    group = (cid and npcs and npcs[cid]) or group
    if group and entry[group] then return group, entry[group] end
    if not group then
        local named = 0
        for g in pairs(entry) do
            if IsNamedGroup(g) then named = named + 1 end
        end
        if named >= 2 then
            for g, e in pairs(entry) do
                if not IsNamedGroup(g) then return g, e end
            end
            return nil
        end
    end
    for g, e in pairs(entry) do
        if IsNamedGroup(group) and IsNamedGroup(g) then
            for g2, e2 in pairs(entry) do
                if not IsNamedGroup(g2) then return g2, e2 end
            end
            return nil
        end
        return g, e
    end
end

local function SceneOf(entry)
    local ids = {}
    for g in pairs(entry) do
        if IsNamedGroup(g) then ids[#ids + 1] = g end
    end
    if #ids < 2 then return nil end
    table.sort(ids)
    return table.concat(ids, "+")
end

-- Bosses and lines that already have built-in Blizzard voiceover (skipped when skipBlizzVO is enabled).
local BLIZZ_VO = {
    cid = {
        [639] = true, [644] = true, [646] = true, [2748] = true, [3669] = true, [3670] = true, [3671] = true, [3673] = true, [3974] = true, [3975] = true,
        [3976] = true, [3977] = true, [3983] = true, [4275] = true, [4420] = true, [4421] = true, [4543] = true, [4831] = true, [4832] = true, [4854] = true,
        [5710] = true, [5721] = true, [6235] = true, [6487] = true, [6575] = true, [7228] = true, [7267] = true, [7271] = true, [7274] = true, [7291] = true,
        [7357] = true, [7358] = true, [7800] = true, [7849] = true, [7897] = true, [8440] = true, [8443] = true, [8567] = true, [8579] = true, [8580] = true,
        [10162] = true, [10411] = true, [11218] = true, [11261] = true, [11380] = true, [11382] = true, [11502] = true, [11583] = true, [12017] = true, [12018] = true,
        [12435] = true, [12557] = true, [13020] = true, [13083] = true, [14507] = true, [14509] = true, [14510] = true, [14515] = true, [14517] = true, [14834] = true,
        [15263] = true, [15275] = true, [15276] = true, [15339] = true, [15341] = true, [15516] = true, [15928] = true, [15929] = true, [15930] = true, [15936] = true,
        [15953] = true, [15954] = true, [15956] = true, [15990] = true, [16028] = true, [16060] = true, [16061] = true, [16063] = true, [16064] = true, [16065] = true,
        [16980] = true, [260326] = true,
    },
    key = {
        ["01d08d06"] = true, ["03b65a0b"] = true, ["0c582a45"] = true, ["1a9db4dd"] = true, ["1d473e7d"] = true, ["2282707a"] = true,
        ["2d4d3890"] = true, ["4472ec39"] = true, ["4515395c"] = true, ["5096dd42"] = true, ["641fa0b8"] = true, ["793be275"] = true,
        ["79c82813"] = true, ["79fcdb99"] = true, ["7ac0a34d"] = true, ["7ac95238"] = true, ["7c895fe1"] = true, ["7e9d4170"] = true,
        ["92861c9f"] = true, ["977eda9f"] = true, ["9857cd3c"] = true, ["a7ec082d"] = true, ["ac60b428"] = true, ["b0f91af6"] = true,
        ["b3e41a86"] = true, ["c2b6a9be"] = true, ["c6863fa3"] = true, ["c93ef061"] = true, ["cdf0ddc4"] = true, ["d7cf90d1"] = true,
        ["dbc1b151"] = true, ["e9fd6163"] = true, ["f04f00ae"] = true, ["f1062ce7"] = true, ["f59610c7"] = true,
    },
    name = {
        ["Alarm-a-bomb 2600"] = true, ["Amnennar the Coldbringer"] = true, ["Anub'Rekhan"] = true,
        ["Arcanist Doan"] = true, ["Archaedas"] = true, ["Archmage Arugal"] = true, ["Atal'alarion"] = true,
        ["Avatar of Hakkar"] = true, ["Battleguard Sartura"] = true, ["Bloodlord Mandokir"] = true,
        ["Bloodmage Thalnos"] = true, ["Broodlord Lashlayer"] = true, ["Charlga Razorflank"] = true,
        ["Chief Ukorz Sandscalp"] = true, ["Doctor Theolen Krastinov"] = true, ["Dreamscythe"] = true,
        ["Echo of Archimonde"] = true, ["Edwin VanCleef"] = true, ["Electrocutioner 6000"] = true,
        ["Emperor Vek'lor"] = true, ["Emperor Vek'nilash"] = true, ["Eye of Naxxramas"] = true, ["Feugen"] = true,
        ["Galgann Firehammer"] = true, ["General Rajaxx"] = true, ["Glutton"] = true, ["Gothik the Harvester"] = true,
        ["Grand Widow Faerlina"] = true, ["Grethok the Controller"] = true, ["Grimlok"] = true, ["Hakkar"] = true,
        ["Heigan the Unclean"] = true, ["Herod"] = true, ["High Inquisitor Whitemane"] = true,
        ["High Priest Thekal"] = true, ["High Priest Venoxis"] = true, ["High Priestess Arlokk"] = true,
        ["High Priestess Jeklik"] = true, ["High Priestess Mar'li"] = true, ["Houndmaster Loksey"] = true,
        ["Instructor Razuvious"] = true, ["Interrogator Vishas"] = true, ["Ironaya"] = true,
        ["Jammal'an the Prophet"] = true, ["Jin'do the Hexxer"] = true, ["Kel'Thuzad"] = true,
        ["Kerlonian Evershade"] = true, ["Lady Anacondra"] = true, ["Lady Blaumeux"] = true, ["Lady Sarevess"] = true,
        ["Lord Cobrahn"] = true, ["Lord Pythas"] = true, ["Lord Serpentis"] = true, ["Lord Victor Nefarius"] = true,
        ["Majordomo Executus"] = true, ["Mekgineer Thermaplugg"] = true, ["Mobile Alert System"] = true,
        ["Mordresh Fire Eye"] = true, ["Mr. Smite"] = true, ["Nefarian"] = true, ["Noth the Plaguebringer"] = true,
        ["Ossirian the Unscarred"] = true, ["Overlord Ramtusk"] = true, ["Patchwerk"] = true, ["Ragnaros"] = true,
        ["Razorgore the Untamed"] = true, ["Rhahk'Zor"] = true, ["Sandfury Executioner"] = true,
        ["Scarlet Commander Mograine"] = true, ["Scarlet Trainee"] = true, ["Shade of Hakkar"] = true,
        ["Sir Zeliek"] = true, ["Stalagg"] = true, ["Thaddius"] = true, ["Thane Korth'azz"] = true,
        ["The Lich King"] = true, ["The Prophet Skeram"] = true, ["Twilight Lord Kelris"] = true,
        ["Vaelastrasz the Corrupt"] = true, ["Witch Doctor Zum'rah"] = true, ["Yeh'kinya"] = true,
    },
}

local function HasBlizzVO(cid, name, key)
    if not (ns.db and ns.db.skipBlizzVO) then return false end
    if cid and BLIZZ_VO.cid[cid] then return true end
    if name and BLIZZ_VO.name[name] then return true end
    if key and BLIZZ_VO.key[key] then return true end
    return false
end

-- Mute native guard farewell/greeting while playing our Russian guard direction answer.
local mutedGuardFiles, muteTimer
local function UnmuteGuard()
    if muteTimer then muteTimer:Cancel(); muteTimer = nil end
    local list = mutedGuardFiles or (ns.db and ns.db.mutedGuardFiles)
    mutedGuardFiles = nil
    if ns.db then ns.db.mutedGuardFiles = nil end
    -- If global NPC greeting muting is active, keep guard greetings muted so English never bleeds back in.
    if ns.db and ns.db.enabled and ns.db.npcGreetings and EchoRUPacks and EchoRUPacks.NpcGreetVoices then return end
    if list and UnmuteSoundFile then
        for _, f in ipairs(list) do pcall(UnmuteSoundFile, f) end
    end
end
ns.WorldUnmuteGuard = UnmuteGuard

local function MuteGuard(cid, dur)
    if ns.db and ns.db.enabled and ns.db.npcGreetings and EchoRUPacks and EchoRUPacks.NpcGreetVoices then return end
    UnmuteGuard()
    local gm = EchoRUPacks and EchoRUPacks.WorldGossipMute
    local list = cid and gm and gm[cid]
    if not (list and MuteSoundFile) then return end
    local copy = {}
    for i, f in ipairs(list) do copy[i] = f end
    mutedGuardFiles = copy
    if ns.db then ns.db.mutedGuardFiles = copy end
    for _, f in ipairs(copy) do pcall(MuteSoundFile, f) end
    muteTimer = C_Timer.NewTimer((dur or 6) + 0.4, function()
        muteTimer = nil
        UnmuteGuard()
    end)
end

-- World playback queue & scheduling
local handle, pumpTimer
local talkedTo = {}

local function Busy()
    return ns.IsQuestBusy and ns.IsQuestBusy() or false
end

local Pump -- forward
local function Schedule(dt)
    if pumpTimer then pumpTimer:Cancel(); pumpTimer = nil end
    if dt then
        pumpTimer = C_Timer.NewTimer(dt, function()
            pumpTimer = nil
            pcall(Pump)
        end)
    end
end

local function SpeakWorld(it)
    local now = GetTime()
    if mutedGuardFiles then UnmuteGuard() end
    local group, e
    if it.group then
        group, e = it.group, it.entry[it.group]
    else
        group, e = Pick(it.entry, it.cid, it.nameGroup)
    end
    if not (group and e) then return false end
    local suffix = e.g and (it.sex == 3 and "_f" or "_m") or ""
    local willPlay, h = PlaySoundFile(SOUND_DIR .. it.key .. "_" .. group .. suffix .. ".ogg", ns.SoundChannel())
    if not willPlay then return false end
    handle = h
    WQ.Started(it, now, e.d)
    if it.gossip then
        MuteGuard(it.cid, e.d)
    end
    Schedule((e.d or 3) + WQ.GAP)
    return true
end

Pump = function()
    if not WorldEnabled() or ns.EffectsMuted() then
        WQ.Reset()
        return
    end
    for _ = 1, 5 do
        local it = WQ.Take(GetTime(), Busy())
        if not it or SpeakWorld(it) then break end
    end
    if not WQ.Current(GetTime()) then
        Schedule(WQ.NextCheck(GetTime(), Busy()))
    end
end

local function EnqueueWorld(it)
    if not WorldEnabled() or ns.EffectsMuted() then return end
    local now = GetTime()
    local gap = (ns.db and ns.db.worldGap) or 4
    local mult = CHATTER[(ns.db and ns.db.worldChatter) or "normal"] or 1
    local act = WQ.Push(it, now, Busy(), gap, mult)
    if act == "interrupt" then
        if handle then StopSound(handle, 200) end
        handle = nil
        WQ.StopCurrent(now)
        SpeakWorld(it)
    elseif act == "play" then
        SpeakWorld(it)
    elseif act == "queued" then
        if not WQ.Current(now) then
            Schedule(WQ.NextCheck(now, Busy()))
        end
    end
end

local function Silence()
    if handle then StopSound(handle, 0) end
    handle = nil
    UnmuteGuard()
    WQ.Reset()
    Schedule(nil)
end
ns.WorldSilence = Silence

function ns.OnQuestPlaying(playing)
    if playing then
        UnmuteGuard()
        if WQ.MainStarted(GetTime()) and handle then
            StopSound(handle, 0)
        end
        handle = nil
        Schedule(WQ.NextCheck(GetTime(), true))
    else
        Schedule(0.1)
    end
end

-- World chat speech listener (CHAT_MSG_MONSTER_*)
local WORLD_KIND = {
    CHAT_MSG_MONSTER_SAY = "say",
    CHAT_MSG_MONSTER_YELL = "yell",
    CHAT_MSG_MONSTER_WHISPER = "whisper",
    CHAT_MSG_MONSTER_PARTY = "party",
}

local lastBossDubAt = {}
local function TryBossDub(text, sender)
    local bd = EchoRUPacks and EchoRUPacks.BossDub
    if not (ns.db and ns.db.bossDub and bd) then return false end
    if ns.InMovie() or ns.EffectsMuted() then return false end
    if type(sender) ~= "string" or sender == "" then return false end
    local lowText = text:lower()
    local lowWho = sender:lower()
    for i = 1, #bd do
        local b = bd[i]
        if (not b.boss or lowWho:find(b.boss, 1, true)) and lowText:find(b.match, 1, true) then
            local now = GetTime()
            if now - (lastBossDubAt[b.id] or -99) < 4 then return true end
            lastBossDubAt[b.id] = now
            if handle then StopSound(handle, 0); handle = nil end
            local ok, h = PlaySoundFile(BOSS_DIR .. b.id .. ".ogg", ns.SoundChannel())
            if ok then handle = h end
            return true
        end
    end
    return false
end

local function OnWorldLine(event, text, sender, guid)
    if not WorldEnabled() or not text or IsSecret(text) or IsSecret(sender) then return end
    if TryBossDub(text, sender) then return end
    local P = EchoRUPacks
    local pack = P and P.World
    if not pack then return end

    local kind = WORLD_KIND[event] or "say"
    local nearID, sex = CreatureByName(sender)
    local cid = CreatureID(guid) or nearID

    local nameGroup = P.WorldName and P.WorldName[sender]
    if not nameGroup and ns.WorldENName and type(sender) == "string" and not sender:find("[\208\209]") then
        nameGroup = ns.WorldENName[sender]
    end

    local norm = Norm(text)
    local key = ns.TextHash(norm)
    local entry = pack[key]

    local npcs = P.WorldNpc
    local voice = (cid and npcs and npcs[cid]) or nameGroup
    local function enOk(k)
        local e = pack[k]
        return e and (voice and e[voice] and 1 or 0) or nil
    end

    if not entry then
        local ek = ENKey(norm, sex, enOk)
        if ek then key, entry = ek, pack[ek] end
    end
    if not entry and text:find("|3-", 1, true) then
        local tkey = ns.TextHash(Norm(text, true))
        if pack[tkey] then key, entry = tkey, pack[tkey] end
    end
    if not entry then
        local okey = OtherNameKey(text, pack, sex, enOk)
        if okey then key, entry = okey, pack[okey] end
    end

    if not entry then return end
    if HasBlizzVO(cid, sender, key) then return end
    if not Pick(entry, cid, nameGroup) then return end

    local since = talkedTo[sender] and (GetTime() - talkedTo[sender])
    local me = UnitName("player")
    local named = me and me ~= "" and not IsSecret(me) and text:find(me, 1, true) ~= nil
    local fight = UnitAffectingCombat("player") or (P.WorldAggroKeys and P.WorldAggroKeys[key])
    local okI, inInst, itype = pcall(IsInInstance)
    local dungeon = okI and inInst and (itype == "party" or itype == "raid") and (kind == "say" or kind == "yell") and not fight

    EnqueueWorld({
        key = key,
        entry = entry,
        cid = cid,
        sex = sex,
        nameGroup = nameGroup,
        speaker = sender,
        kind = kind,
        prio = WQ.Prio(kind, (since and since < 120) or named),
        combat = (kind == "say" or kind == "yell") and fight and true or nil,
        scene = SceneOf(entry),
        engaged = since and since < 600 or nil,
        dungeon = dungeon or nil,
    })
end

-- City guard directions (GOSSIP_SHOW) — audio only, zero chat/bubble spam.
local gossipConv = { open = false, guid = nil, at = 0 }

local function StopGossip(fade)
    local c = WQ.Current(GetTime())
    if c and c.kind == "gossip" then
        if handle then StopSound(handle, fade or 300) end
        handle = nil
        WQ.StopCurrent(GetTime())
        UnmuteGuard()
    end
    WQ.DropGossip()
end

local function CheckGuardAnswer()
    local P = EchoRUPacks
    if not (GuardsEnabled() and P and P.World and P.WorldAnswer and C_GossipInfo and C_GossipInfo.GetText) then return end
    local ok, text = pcall(C_GossipInfo.GetText)
    if not ok or not text or IsSecret(text) or text == "" then return end
    local nOpt = C_GossipInfo.GetOptions and #(C_GossipInfo.GetOptions() or {}) or 0
    local nAv = C_GossipInfo.GetNumAvailableQuests and C_GossipInfo.GetNumAvailableQuests() or 0
    local nAc = C_GossipInfo.GetNumActiveQuests and C_GossipInfo.GetNumActiveQuests() or 0
    if IsSecret(nAv) or IsSecret(nAc) or nOpt > 0 or nAv > 0 or nAc > 0 then return end

    local guid = UnitGUID("npc")
    if IsSecret(guid) then guid = nil end
    local cid = CreatureID(guid)
    local base = cid and P.WorldGossipNpc and P.WorldGossipNpc[cid]
    local sex = UnitSex("npc")
    if IsSecret(sex) then sex = nil end

    local norm = Norm(text)
    local key = ns.TextHash(norm)
    if not P.WorldAnswer[key] then
        local cities = {}
        local ek = ENKey(norm, sex, function(k)
            local e = P.WorldAnswer[k] and P.World[k]
            if not e then return nil end
            if base then return (e[base .. "_m"] or e[base .. "_f"]) and 0 or nil end
            for g in pairs(e) do
                local b = type(g) == "string" and g:match("^(g_[%w]+)_[mf]$")
                if b then cities[b] = true end
            end
            return 0
        end)
        local n = 0
        for _ in pairs(cities) do n = n + 1 end
        if ek and n <= 1 then key = ek end
    end

    if not base and P.WorldAnswer[key] and P.World[key] then
        local found
        for g in pairs(P.World[key]) do
            local b = type(g) == "string" and g:match("^(g_[%w]+)_[mf]$")
            if b and b ~= found then
                if found then found = nil break end
                found = b
            end
        end
        base = found
    end
    if not base then return end

    local entry = P.WorldAnswer[key] and P.World[key]
    if not entry then return end

    local want = base .. (sex == 3 and "_f" or "_m")
    local group = entry[want] and want
        or (sex == nil and (entry[base .. "_m"] and (base .. "_m") or entry[base .. "_f"] and (base .. "_f")))
        or nil
    if not group then return end

    local name = UnitName("npc")
    if IsSecret(name) then name = nil end

    local it = {
        key = key,
        entry = entry,
        group = group,
        cid = cid,
        sex = sex,
        speaker = name,
        kind = "gossip",
        gossip = true,
        prio = 1,
    }
    if ns.StopNpcGreeting then pcall(ns.StopNpcGreeting) end
    EnqueueWorld(it)
end

local TALK_EVENTS = {
    GOSSIP_SHOW = true,
    QUEST_DETAIL = true,
    QUEST_PROGRESS = true,
    QUEST_COMPLETE = true,
    QUEST_GREETING = true,
}
local SILENCE_EVENTS = {
    LOADING_SCREEN_ENABLED = true,
    PLAYER_LEAVING_WORLD = true,
    CINEMATIC_START = true,
    PLAY_MOVIE = true,
}

local talkFrame = CreateFrame("Frame")
for e in pairs(TALK_EVENTS) do talkFrame:RegisterEvent(e) end
for e in pairs(SILENCE_EVENTS) do talkFrame:RegisterEvent(e) end
talkFrame:RegisterEvent("GOSSIP_CLOSED")
talkFrame:SetScript("OnEvent", function(_, event)
    if SILENCE_EVENTS[event] then
        pcall(Silence)
        return
    end
    if event == "GOSSIP_CLOSED" then
        gossipConv.open = false
        WQ.DropGossip()
        if ns.db and ns.db.stopOnClose then StopGossip(300) end
        return
    end
    local n = UnitName("npc")
    if n and not IsSecret(n) then talkedTo[n] = GetTime() end
    if event == "GOSSIP_SHOW" then
        local guid = UnitGUID("npc")
        if IsSecret(guid) then guid = nil end
        if not gossipConv.open or guid ~= gossipConv.guid then
            StopGossip(300)
            gossipConv.at = GetTime()
        end
        gossipConv.open, gossipConv.guid = true, guid
        pcall(CheckGuardAnswer)
    end
end)

local chatFrame = CreateFrame("Frame")
for e in pairs(WORLD_KIND) do chatFrame:RegisterEvent(e) end
chatFrame:SetScript("OnEvent", function(_, event, text, sender, ...)
    local guid = select(10, ...)
    pcall(OnWorldLine, event, text, sender, guid)
end)
