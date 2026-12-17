-- EchoRU: Official Blizzard ruRU studio voice actors for Player Error Speech, Player Emotes,
-- and NPC Greetings & Farewells — matched to exact race & gender, with 0 delay and full English muting.
local ADDON, ns = ...

local ERR_DIR = "Interface\\AddOns\\EchoRU_Voices\\Sounds\\p\\"
local EMOTE_DIR = "Interface\\AddOns\\EchoRU_Voices\\Sounds\\e\\"
local GREET_DIR = "Interface\\AddOns\\EchoRU_Voices\\Sounds\\g\\"

local IsSecret = ns.IsSecret

---------------------------------------------------------------------------
-- 1. Native English Voice Muting (MuteSoundFile + Sound_EnableErrorSpeech)
---------------------------------------------------------------------------
local mutedGroups = {}

local function SetGroupMuted(group, wantMute)
    local ids = ns.MuteIDs and ns.MuteIDs[group]
    if not ids then return end
    wantMute = wantMute and true or false
    if mutedGroups[group] == wantMute then return end
    mutedGroups[group] = wantMute
    local fn = wantMute and MuteSoundFile or UnmuteSoundFile
    if type(fn) ~= "function" then return end
    for i = 1, #ids do
        pcall(fn, ids[i])
    end
end

local function ApplyErrorSpeechCVar(wantOff)
    if not (GetCVar and SetCVar) then return end
    if InCombatLockdown and InCombatLockdown() then return end
    if SettingsPanel and SettingsPanel:IsShown() then return end
    local db = ns.db
    if not db then return end
    if wantOff then
        local cur = GetCVar("Sound_EnableErrorSpeech")
        if cur ~= "0" then
            if db.origErrorSpeech == nil then db.origErrorSpeech = cur end
            pcall(SetCVar, "Sound_EnableErrorSpeech", "0")
        end
    elseif db.origErrorSpeech ~= nil then
        pcall(SetCVar, "Sound_EnableErrorSpeech", db.origErrorSpeech)
        db.origErrorSpeech = nil
    end
end

function ns.ApplyMutes()
    local db = ns.db
    local P = EchoRUPacks
    local on = db and db.enabled and P ~= nil
    local errOn = on and db.playerErrors and P.PlayerErrVoices ~= nil
    SetGroupMuted("playerErr", errOn)
    SetGroupMuted("playerEmote", on and db.playerEmotes and P.PlayerEmoteVoices ~= nil)
    SetGroupMuted("npcGreet", on and db.npcGreetings and P.NpcGreetVoices ~= nil)
    SetGroupMuted("bosses", on and db.world and db.bossDub and P.BossDub ~= nil)
    ApplyErrorSpeechCVar(errOn)
end

function ns.UnmuteAll()
    for group in pairs(mutedGroups) do
        SetGroupMuted(group, false)
    end
    ApplyErrorSpeechCVar(false)
end

---------------------------------------------------------------------------
-- 2. Exact Race & Gender Voice Lookup (all 22 Classic/Forever combinations)
---------------------------------------------------------------------------
local RACE_ALIAS = {
    human = "human",
    dwarf = "dwarf",
    nightelf = "nightelf",
    gnome = "gnome",
    orc = "orc",
    scourge = "scourge",
    undead = "scourge",
    forsaken = "scourge",
    tauren = "tauren",
    troll = "troll",
    bloodelf = "bloodelf",
    highelf = "bloodelf",
    goblin = "goblin",
    draenei = "draenei",
    skyborne = "skyborne",
    skyborneelf = "skyborne",
    skyborne_elf = "skyborne",
    newborn = "skyborne",
}

local function PlayerRaceSex()
    local _, raceFile = UnitRace("player")
    local sex = UnitSex("player")
    local raw = (type(raceFile) == "string" and not IsSecret(raceFile)) and raceFile:lower() or "human"
    local race = RACE_ALIAS[raw] or "human"
    local sx = (not IsSecret(sex) and sex == 3) and "f" or "m"
    return race .. "_" .. sx
end

local function PickRandom(list)
    if type(list) ~= "table" or #list == 0 then return nil end
    return list[math.random(1, #list)]
end

---------------------------------------------------------------------------
-- 3. Player Combat & Gameplay Error Speech (Real Blizzard ruRU actors)
---------------------------------------------------------------------------
local ERROR_MAP = {
    { "out of range", "out_of_range" },
    { "too far away", "too_far" },
    { "too far", "too_far" },
    { "too close", "out_of_range" },
    { "not enough mana", "no_mana" },
    { "not enough rage", "no_rage" },
    { "not enough energy", "no_energy" },
    { "not enough money", "no_money" },
    { "not enough combo", "not_ready" },
    { "item is not ready", "item_not_ready" },
    { "ability is not ready", "not_ready" },
    { "spell is not ready", "not_ready" },
    { "not ready yet", "not_ready" },
    { "can't do that yet", "not_ready" },
    { "can't cast that yet", "not_ready" },
    { "another action is in progress", "not_ready" },
    { "nothing to attack", "need_target" },
    { "you have no target", "need_target" },
    { "need a target", "need_target" },
    { "no target", "need_target" },
    { "invalid target", "cant_attack" },
    { "target is friendly", "cant_attack" },
    { "target is dead", "cant_attack" },
    { "in front of you", "cant_attack" },
    { "facing the wrong way", "cant_attack" },
    { "behind your target", "cant_attack" },
    { "line of sight", "out_of_range" },
    { "out of sight", "out_of_range" },
    { "inventory is full", "inv_full" },
    { "bags are full", "inv_full" },
    { "bag is full", "inv_full" },
    { "can't carry any more", "cant_carry" },
    { "can't attack that target", "cant_attack" },
    { "cannot attack", "cant_attack" },
    { "you are dead", "cant_here" },
    { "while dead", "cant_here" },
    { "ghost", "cant_here" },
    { "must be alive", "cant_here" },
    { "can't use that here", "cant_here" },
    { "can't use that", "cant_here" },
    { "only use that outdoors", "cant_here" },
    { "only use that indoors", "cant_here" },
    { "item is locked", "locked" },
    { "object is busy", "locked" },
    { "already looting", "already_looting" },
    { "can't loot", "already_looting" },
    { "never be able to use", "cant_equip" },
    { "can't equip", "cant_equip" },
    { "required proficiency", "cant_equip" },
    { "ammo", "no_ammo" },
    { "can't do that while", "not_ready" },
    { "cannot do that", "not_ready" },
    { "can't do that", "not_ready" },
    { "can't cast", "not_ready" },
    { "cannot cast", "not_ready" },
    { "must be standing", "not_ready" },
    { "while mounted", "not_ready" },
    { "while moving", "not_ready" },
    { "while stunned", "not_ready" },
    { "while silenced", "not_ready" },
    { "interrupted", "not_ready" },
}

local lastErrAt = -10
local errHandle

local function OnUIError(msg)
    local db = ns.db
    if not (db and db.enabled and db.playerErrors) then return end
    if ns.InMovie() or ns.EffectsMuted() or ns.IsQuestBusy() then return end
    if ns.WorldQueue and ns.WorldQueue.Current and ns.WorldQueue.Current(GetTime()) then return end
    if type(msg) ~= "string" or IsSecret(msg) or msg == "" then return end
    local now = GetTime()
    if now - lastErrAt < 0.9 then return end

    local low = msg:lower()
    local key
    for i = 1, #ERROR_MAP do
        if low:find(ERROR_MAP[i][1], 1, true) then
            key = ERROR_MAP[i][2]
            break
        end
    end
    if not key then return end

    local rs = PlayerRaceSex()
    local pv = EchoRUPacks and EchoRUPacks.PlayerErrVoices
    local tbl = pv and (pv[rs] or pv["human_m"])
    local fid = tbl and (PickRandom(tbl[key]) or PickRandom(tbl["not_ready"]) or PickRandom(tbl["cant_here"]))
    if not fid then return end

    local ok, h = PlaySoundFile(ERR_DIR .. fid .. ".ogg", ns.SoundChannel())
    if ok then
        lastErrAt = now
        errHandle = h
    end
end

---------------------------------------------------------------------------
-- 4. Player Voice Emotes (Real Blizzard ruRU actors incl. /silly & /flirt!)
---------------------------------------------------------------------------
local EMOTE_MAP = {
    HELLO = "hello", WAVE = "hello", GREET = "hello", SALUTE = "hello",
    BYE = "bye", GOODBYE = "bye", FAREWELL = "bye",
    THANK = "thank", THANKS = "thank",
    YES = "yes", NOD = "yes", AGREE = "yes",
    NO = "no", DISAGREE = "no",
    CHARGE = "charge",
    FLEE = "flee", RUN = "flee",
    HEALME = "healme",
    OOM = "oom",
    FOLLOWME = "followme", FOLLOW = "followme",
    ATTACKMYTARGET = "attacktarget", ATTACKTARGET = "attacktarget",
    HELPME = "helpme",
    INCOMING = "incoming", INC = "incoming",
    OPENFIRE = "openfire",
    CHEER = "cheer", VICTORY = "cheer",
    ROAR = "roar",
    LAUGH = "laugh", LOL = "laugh", CHUCKLE = "laugh", GIGGLE = "laugh", CACKLE = "laugh", GLOAT = "laugh", GUFFAW = "laugh", ROFL = "laugh",
    CRY = "cry", SOB = "cry", WEEP = "cry", MOURN = "cry", VIOLIN = "cry",
    APOLOGIZE = "sorry", SORRY = "sorry", OOPS = "sorry",
    APPLAUD = "applaud", CLAP = "applaud", BRAVO = "applaud",
    CONGRATULATE = "congratulate", GRATZ = "congratulate", CONGRATS = "congratulate", COMMEND = "congratulate",
    WELCOME = "welcome", YW = "welcome",
    WAIT = "wait",
    WHOA = "whoa", AMAZE = "whoa",
    GASP = "gasp",
    KISS = "kiss",
    SIGH = "sigh",
    YAWN = "yawn",
    BORED = "bored",
    WHISTLE = "whistle",
    MOO = "moo",
    RASP = "rasp", TAUNT = "rasp", MOCK = "rasp", THREATEN = "rasp",
    BEG = "beg",
    CHICKEN = "chicken",
    TRAIN = "train",
    SILLY = "silly", JOKE = "silly",
    FLIRT = "flirt",
}

local lastEmoteAt = -10
local function OnPlayerEmote(token)
    local db = ns.db
    if not (db and db.enabled and db.playerEmotes) then return end
    if ns.InMovie() or ns.EffectsMuted() then return end
    if type(token) ~= "string" or IsSecret(token) then return end
    local key = EMOTE_MAP[token:upper()]
    if not key then return end
    local now = GetTime()
    if now - lastEmoteAt < 0.5 then return end

    local rs = PlayerRaceSex()
    local pev = EchoRUPacks and EchoRUPacks.PlayerEmoteVoices
    local tbl = pev and (pev[rs] or pev["human_m"])
    local fid = tbl and PickRandom(tbl[key])
    if not fid then return end

    local ok = PlaySoundFile(EMOTE_DIR .. fid .. ".ogg", ns.SoundChannel())
    if ok then lastEmoteAt = now end
end

if type(DoEmote) == "function" and hooksecurefunc then
    hooksecurefunc("DoEmote", function(emote)
        pcall(OnPlayerEmote, emote)
    end)
end

---------------------------------------------------------------------------
-- 5. NPC Greetings & Farewells (Real Blizzard ruRU actors by race & gender)
---------------------------------------------------------------------------
local function ResolveNpcRaceSex()
    if not UnitExists("npc") then return nil, nil end
    local guid = UnitGUID("npc")
    local npcID
    if guid and not IsSecret(guid) then
        local kind, _, _, _, _, id = strsplit("-", guid)
        if kind == "Creature" or kind == "Vehicle" then npcID = tonumber(id) end
    end
    local sex = UnitSex("npc")
    local liveSex = (not IsSecret(sex) and sex == 3) and "f" or (not IsSecret(sex) and sex == 2) and "m" or nil

    local entry = npcID and ns.NpcRace and ns.NpcRace[npcID]
    if entry then
        local r, s = entry:match("^([^:]+):([mf])$")
        if r and RACE_ALIAS[r] then
            return RACE_ALIAS[r] .. "_" .. (liveSex or s or "m"), guid or npcID
        end
    end

    local _, raceFile = UnitRace("npc")
    if type(raceFile) == "string" and not IsSecret(raceFile) then
        local r = RACE_ALIAS[raceFile:lower()]
        if r then
            return r .. "_" .. (liveSex or "m"), guid or npcID
        end
    end

    local ctype = UnitCreatureType("npc")
    if not IsSecret(ctype) and (ctype == "Humanoid" or ctype == "Undead" or ctype == nil) then
        return "human_" .. (liveSex or "m"), guid or npcID
    end
    return nil, nil
end

local npcState = { open = false, who = nil, rs = nil, closedAt = -10 }
local greetHandle

function ns.StopNpcGreeting()
    if greetHandle then
        StopSound(greetHandle, 0)
        greetHandle = nil
    end
end

local function PlayNpcLine(rs, kind)
    if not rs then return end
    if ns.InMovie() or ns.EffectsMuted() or ns.IsQuestBusy() then return end
    local ngv = EchoRUPacks and EchoRUPacks.NpcGreetVoices
    local tbl = ngv and (ngv[rs] or ngv["human_m"])
    local fid = tbl and PickRandom(tbl[kind])
    if not fid then return end
    if greetHandle then StopSound(greetHandle, 0); greetHandle = nil end
    local ok, h = PlaySoundFile(GREET_DIR .. fid .. ".ogg", ns.SoundChannel())
    if ok then greetHandle = h end
end

local OPEN_EVENTS = {
    GOSSIP_SHOW = true,
    QUEST_GREETING = true,
    MERCHANT_SHOW = true,
    TRAINER_SHOW = true,
    BANKFRAME_OPENED = true,
    TAXIMAP_OPENED = true,
    AUCTION_HOUSE_SHOW = true,
}

local CLOSE_EVENTS = {
    GOSSIP_CLOSED = true,
    QUEST_FINISHED = true,
    MERCHANT_CLOSED = true,
    TRAINER_CLOSED = true,
    BANKFRAME_CLOSED = true,
    TAXIMAP_CLOSED = true,
    AUCTION_HOUSE_CLOSED = true,
}

local function OnNpcOpen()
    local db = ns.db
    if not (db and db.enabled and db.npcGreetings) then return end
    local rs, who = ResolveNpcRaceSex()
    if not rs then return end
    local now = GetTime()
    local isNew = (not npcState.open)
        or (who ~= nil and who ~= npcState.who)
        or (now - npcState.closedAt > 1.2 and not npcState.open)
    npcState.open, npcState.who, npcState.rs = true, who, rs
    if isNew and not ns.IsQuestBusy() then
        PlayNpcLine(rs, "hi")
    end
end

local function OnNpcClose()
    if not npcState.open then return end
    local rs = npcState.rs
    npcState.open = false
    npcState.closedAt = GetTime()
    local db = ns.db
    if not (db and db.enabled and db.npcGreetings) then return end
    C_Timer.After(0.05, function()
        if not npcState.open and not ns.IsQuestBusy() then
            PlayNpcLine(rs, "bye")
        end
    end)
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("PLAYER_LOGOUT")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:RegisterEvent("UI_ERROR_MESSAGE")
for e in pairs(OPEN_EVENTS) do pcall(f.RegisterEvent, f, e) end
for e in pairs(CLOSE_EVENTS) do pcall(f.RegisterEvent, f, e) end

f:SetScript("OnEvent", function(_, event, a1, a2)
    if event == "ADDON_LOADED" then
        if a1 == ADDON or a1 == "EchoRU_Voices" then pcall(ns.ApplyMutes) end
    elseif event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
        pcall(ns.ApplyMutes)
    elseif event == "PLAYER_REGEN_ENABLED" then
        if ns.db then ApplyErrorSpeechCVar(ns.db.enabled and ns.db.playerErrors) end
    elseif event == "PLAYER_LOGOUT" then
        if errHandle then StopSound(errHandle, 0) end
        if greetHandle then StopSound(greetHandle, 0) end
        pcall(ns.UnmuteAll)
    elseif event == "UI_ERROR_MESSAGE" then
        pcall(OnUIError, type(a2) == "string" and a2 or a1)
    elseif OPEN_EVENTS[event] then
        pcall(OnNpcOpen)
    elseif CLOSE_EVENTS[event] then
        pcall(OnNpcClose)
    end
end)
