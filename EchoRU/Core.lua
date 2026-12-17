-- EchoRU: standalone Russian voiceover for quests, books, zone lore, dungeons, and world NPC/boss speech.
-- Keeps all game text, UI, and chat in English as-is.
local ADDON, ns = ...

local QUEST_DIR = "Interface\\AddOns\\EchoRU_Quests\\Sounds\\q\\"
local BOOK_DIR = "Interface\\AddOns\\EchoRU_Books\\Sounds\\b\\"

EchoRUPacks = EchoRUPacks or {}

BINDING_HEADER_ECHORU = "EchoRU"
BINDING_NAME_ECHORU_STOP = "Stop Voiceover"
BINDING_NAME_ECHORU_REPLAY = "Replay Last Voiceover"
BINDING_NAME_ECHORU_TOGGLE = "Toggle Russian Voiceover On / Off"

local DEFAULTS = {
    enabled = true,
    quests = true,
    questDetail = true,
    questComplete = true,
    books = true,
    bookPages = true,
    lore = false,
    dungeon = true,
    dungeonBosses = true,
    world = true,
    guards = true,
    bossDub = true,
    skipBlizzVO = true,
    playerErrors = true,
    playerEmotes = true,
    npcGreetings = true,
    queue = true,
    greetDelay = false,
    readAfterAccept = false,
    stopOnClose = false,
    trackerIcons = true,
    readButton = true,
    masterChannel = false,
    playWhenMuted = false,
    worldGap = 4,
    worldChatter = "normal",
}

local db
local queue = {}
ns.queue = queue

local state = {
    playing = false,
    pending = nil,
    meta = nil,
    lastMeta = nil,
    offerMeta = nil,
    soundHandle = nil,
    startedAt = nil,
    duration = nil,
    timer = nil,
    delayTimer = nil,
    watch = nil,
    inMovie = false,
}
ns.state = state

ns.LOG_LABELS = {
    read = "Play Russian Voice",
    stop = "Stop",
    enqueue = "Add to Voice Queue",
    queued = "Queued",
    unqueue = "Remove from Voice Queue",
}

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff4da6ffEchoRU:|r " .. tostring(msg))
end
ns.Print = Print

local function IsSecret(v)
    return v ~= nil and type(issecretvalue) == "function" and issecretvalue(v)
end
ns.IsSecret = IsSecret

local function GamepadUI()
    return C_InputInterfaceStyle and C_InputInterfaceStyle.GetCurrentStyle and Enum.InputDeviceInterfaceType
        and C_InputInterfaceStyle.GetCurrentStyle() == Enum.InputDeviceInterfaceType.Gamepad or false
end

function ns.CreateDetached(frameType, name, parent, template)
    local f = CreateFrame(frameType, name, nil, template)
    if parent then f:SetParent(parent) end
    return f
end

-- UTF-8 polynomial hash matching the precomputed voice keys.
local function TextHash(s)
    local h = 0
    for i = 1, #s do
        h = (h * 31 + s:byte(i)) % 4294967296
    end
    return string.format("%08x", h)
end
ns.TextHash = TextHash

local function CleanText(text)
    if not text or text == "" then return "" end
    local s = text:gsub("\r\n", "\n"):gsub("\r", "\n")
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    s = s:gsub("|T.-|t", ""):gsub("|A.-|a", "")
    s = s:gsub("|H.-|h(.-)|h", "%1")
    s = s:gsub("|n", "\n")
    s = s:gsub("<(.-)>", "%1")
    s = s:gsub("[ \t]+", " "):gsub(" *\n *", "\n"):gsub("\n\n\n+", "\n\n")
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end
ns.CleanText = CleanText

local function CopyDefaults(dst, src)
    for k, v in pairs(src) do
        if dst[k] == nil then
            dst[k] = v
        end
    end
end

function ns.IsEnabled()
    return db and db.enabled == true
end

function ns.InMovie()
    return state.inMovie == true
end

function ns.EffectsMuted()
    if db and db.playWhenMuted then return false end
    return GetCVar
        and GetCVar("Sound_EnableSFX") == "0"
        and GetCVar("Sound_EnableDialog") == "0"
        and GetCVar("Sound_EnableAmbience") == "0"
        or false
end

local channelWarned
function ns.SoundChannel()
    if db and db.masterChannel then return "Master" end
    local enabled = GetCVar and GetCVar("Sound_EnableDialog")
    local volume = tonumber(GetCVar and GetCVar("Sound_DialogVolume")) or 1
    if enabled == "0" or volume < 0.05 then
        if not channelWarned then
            channelWarned = true
            Print("Dialog sound channel is muted or at 0% — playing voiceover on Master channel.")
        end
        return "Master"
    end
    return "Dialog"
end

function ns.IsQuestBusy()
    return state.playing or state.pending ~= nil or state.inMovie
end

function ns.HasQuestVoice(questID)
    local q = EchoRUPacks and EchoRUPacks.Quests
    local e = q and questID and q[questID]
    return e ~= nil and e.d ~= nil
end

local function NpcIDFromUnit(unit)
    if not UnitExists(unit) then return nil end
    local guid = UnitGUID(unit)
    if not guid or IsSecret(guid) then return nil end
    local kind, _, _, _, _, id = strsplit("-", guid)
    if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
end

local function NpcSexFromUnit(unit)
    if not UnitExists(unit) then return nil end
    local sex = UnitSex(unit)
    if IsSecret(sex) then return nil end
    return sex
end

-- Greeting delay: wait for NPC's built-in greeting to finish before starting quest voiceover.
local TALK_GAP = 0.5
local talk = { open = false, closedAt = nil, npc = nil, greetUntil = 0 }
local lastNpcID, lastNpcSex, lastTalkAt

local function TalkClosed()
    if talk.open and not talk.closedAt then
        talk.closedAt = GetTime()
    end
end

local function ComputeGreetDelay(npcID, at)
    local now = GetTime()
    at = at or now
    local fresh = not talk.open
        or (talk.closedAt ~= nil and at - talk.closedAt > TALK_GAP)
        or (npcID ~= nil and talk.npc ~= nil and npcID ~= talk.npc)
    if fresh then
        -- When EchoRU mutes native English NPC greetings, no delay is needed on direct quest open.
        if db and db.npcGreetings then
            talk.greetUntil = at
        else
            local d = npcID and ns.NpcGreet and ns.NpcGreet[npcID]
            talk.greetUntil = at + math.min((d or 1.2) + 0.25, 3.5)
        end
    end
    talk.open, talk.closedAt, talk.npc = true, nil, npcID or talk.npc
    if not (db and db.greetDelay) then return 0 end
    local left = talk.greetUntil - now
    return left > 0.05 and left or 0
end

local function PackVariant(entry, meta, file)
    local id = entry and tonumber(meta.npcID)
    if not id and meta.quest then
        id = (meta.kind == "complete" and ns.QuestFinisher and ns.QuestFinisher[meta.quest])
            or (ns.QuestGiver and ns.QuestGiver[meta.quest])
    end
    local fem = id and meta.sex == 3 and entry.npcf and entry.npcf[id]
    if fem then return fem, file .. "_n" .. id .. "f" end
    local sub = id and entry.npc and entry.npc[id]
    if sub then return sub, file .. "_n" .. id end
    return entry, file
end

local function PackSuffix(entry)
    if not entry.g then return "" end
    local sex = UnitSex("player")
    return (not IsSecret(sex) and sex == 3) and "_f" or "_m"
end

local function SoundDuration(entry, suffix)
    local key = suffix == "_f" and "f" or (suffix == "_m" and "m" or "x")
    local exact = type(entry.ds) == "table" and tonumber(entry.ds[key])
    local d = exact or tonumber(entry.d) or 5
    -- Gendered _m/_f pairs store max duration in d; allow early IsPlaying end detection so shorter variants advance immediately.
    local cut = exact and math.max(0.5, d - 1.0) or (suffix ~= "" and math.max(0.5, d * 0.45) or math.max(0.5, d - 1.5))
    return d, cut
end

local function LookupAudio(meta)
    if not meta then return nil end
    if meta.kind == "book" or meta.kind == "lore" or meta.kind == "dm" then
        local books = EchoRUPacks and EchoRUPacks.Books
        local hash = meta.hash
        local entry = books and hash and books[hash]
        if not entry then return nil end
        return entry, tostring(hash), BOOK_DIR, entry, tostring(hash)
    end
    local quests = EchoRUPacks and EchoRUPacks.Quests
    local entry = quests and meta.quest and quests[meta.quest]
    if not entry then return nil end
    local file = tostring(meta.quest)
    if meta.kind == "complete" then
        entry, file = entry.t, file .. "_t"
    elseif not entry.d then
        entry = nil
    end
    if not entry then return nil end
    local base, baseFile = entry, file
    entry, file = PackVariant(entry, meta, file)
    return entry, file, QUEST_DIR, base, baseFile
end

local PlayNext -- forward
local StopCurrent -- forward
local UpdateUI -- forward

local function SetPlaying(playing, dur)
    state.playing = playing
    if playing then
        state.startedAt = GetTime()
        state.duration = dur
    else
        state.soundHandle = nil
        state.startedAt = nil
        state.duration = nil
        state.watch = nil
        if state.timer then state.timer:Cancel(); state.timer = nil end
    end
    if ns.OnQuestPlaying then pcall(ns.OnQuestPlaying, playing) end
    if UpdateUI then pcall(UpdateUI) end
end

local function Finished()
    local doneMeta = state.meta
    SetPlaying(false)
    if doneMeta and doneMeta.kind == "book" and ns.OnBookPageEnded then
        pcall(ns.OnBookPageEnded, doneMeta)
        return
    end
    if #queue > 0 then
        PlayNext()
    end
end

StopCurrent = function(fade)
    if state.delayTimer then
        state.delayTimer:Cancel()
        state.delayTimer = nil
    end
    state.pending = nil
    if state.soundHandle then
        StopSound(state.soundHandle, fade ~= nil and fade or 0)
    end
    SetPlaying(false)
end

local function ClearQueue(fade)
    for i = #queue, 1, -1 do queue[i] = nil end
    StopCurrent(fade)
end
ns.ClearQueue = ClearQueue

function ns.Skip()
    StopCurrent(200)
    PlayNext()
end

function ns.RemoveQueued(idx)
    if idx and queue[idx] then
        table.remove(queue, idx)
        if UpdateUI then pcall(UpdateUI) end
    end
end

local fileWarned
local function PlayMeta(meta)
    if not (db and db.enabled) or state.inMovie or ns.EffectsMuted() then return false end
    if type(meta.valid) == "function" then
        local ok, keep = pcall(meta.valid)
        if ok and not keep then return false end
    end
    local entry, file, dir, base, baseFile = LookupAudio(meta)
    if not entry then return false end

    if ns.StopNpcGreeting then pcall(ns.StopNpcGreeting) end
    StopCurrent(0)
    local channel = ns.SoundChannel()
    local suffix = PackSuffix(entry)
    local willPlay, handle = PlaySoundFile(dir .. file .. suffix .. ".ogg", channel)
    if not willPlay and entry ~= base then
        local bsuffix = PackSuffix(base)
        local ok, h = PlaySoundFile(dir .. baseFile .. bsuffix .. ".ogg", channel)
        if ok then
            entry, file, suffix, willPlay, handle = base, baseFile, bsuffix, ok, h
        end
    end
    if not willPlay then
        if not fileWarned then
            fileWarned = true
            Print("Could not play " .. file .. suffix .. ".ogg. If you just added new audio files while WoW was open, restart the game completely (/reload is not enough).")
        end
        return false
    end

    local dur, cutBefore = SoundDuration(entry, suffix)
    state.meta = meta
    state.lastMeta = meta
    state.soundHandle = handle
    SetPlaying(true, dur)
    state.watch = handle and { h = handle, cutBefore = cutBefore, seen = false, off = 0 } or nil
    state.timer = C_Timer.NewTimer(dur + 0.35, function()
        state.timer = nil
        Finished()
    end)
    return true
end
ns.PlayNow = PlayMeta

PlayNext = function()
    if state.playing or state.pending or state.inMovie then return end
    while #queue > 0 do
        local meta = table.remove(queue, 1)
        if UpdateUI then pcall(UpdateUI) end
        if type(meta.valid) == "function" then
            local ok, keep = pcall(meta.valid)
            if ok and not keep then meta = nil end
        end
        if meta then
            local wait = 0
            if meta.delay and meta.delay > 0.05 and meta.delayAt then
                wait = meta.delay - (GetTime() - meta.delayAt)
            end
            if wait > 0.05 then
                state.pending = meta
                if ns.OnQuestPlaying then pcall(ns.OnQuestPlaying, true) end
                if UpdateUI then pcall(UpdateUI) end
                state.delayTimer = C_Timer.NewTimer(wait, function()
                    state.delayTimer = nil
                    local m = state.pending
                    state.pending = nil
                    if m and not PlayMeta(m) then
                        if ns.OnQuestPlaying then pcall(ns.OnQuestPlaying, false) end
                        PlayNext()
                    end
                end)
                return
            end
            if PlayMeta(meta) then return end
        end
    end
end
ns.PlayNext = PlayNext

local function SameItem(a, b)
    if not (a and b) then return false end
    local ak = a.kind == "log" and "detail" or a.kind
    local bk = b.kind == "log" and "detail" or b.kind
    if ak ~= bk then return false end
    if ak == "book" or ak == "lore" or ak == "dm" then
        return a.hash ~= nil and a.hash == b.hash
    end
    return a.quest ~= nil and a.quest == b.quest
end

function ns.Enqueue(meta)
    if not (db and db.enabled) or state.inMovie then return false end
    if not LookupAudio(meta) then return false end
    if not db.queue then
        local cur = state.pending or (state.playing and state.meta)
        if meta.bookRun and cur and cur.bookRun and cur.kind == "book" and cur.bookTitle == meta.bookTitle then
            for _, item in ipairs(queue) do
                if SameItem(item, meta) then return true end
            end
            queue[#queue + 1] = meta
            if UpdateUI then pcall(UpdateUI) end
            return true
        end
        ClearQueue(150)
        queue[1] = meta
        PlayNext()
        return true
    end
    if (state.playing and SameItem(state.meta, meta))
        or (state.pending and SameItem(state.pending, meta)) then
        return true
    end
    for _, item in ipairs(queue) do
        if SameItem(item, meta) then return true end
    end
    queue[#queue + 1] = meta
    if UpdateUI then pcall(UpdateUI) end
    if not state.playing and not state.pending then
        PlayNext()
    end
    return true
end

function ns.PlayQuestByID(questID, enqueue)
    if not (db and db.enabled) then
        Print("Voiceover is currently disabled. Type /eru on to enable.")
        return false
    end
    if not ns.HasQuestVoice(questID) then
        Print("No Russian voiceover available for quest #" .. tostring(questID) .. ".")
        return false
    end
    local meta = { kind = "log", quest = questID }
    if enqueue then
        return ns.Enqueue(meta)
    end
    return PlayMeta(meta)
end

-- Poll C_Sound.IsPlaying so the queue advances as soon as the audio track finishes naturally.
local pollFrame = CreateFrame("Frame")
local pollAcc = 0
pollFrame:SetScript("OnUpdate", function(_, elapsed)
    local w = state.watch
    if not (w and state.playing and state.startedAt) then return end
    pollAcc = pollAcc + elapsed
    if pollAcc < 0.05 then return end
    pollAcc = 0
    if ns.EffectsMuted() then
        ClearQueue(0)
        return
    end
    local isPlaying = C_Sound and C_Sound.IsPlaying
    if type(isPlaying) ~= "function" then return end
    local ok, on = pcall(isPlaying, w.h)
    if not ok or IsSecret(on) or type(on) ~= "boolean" then return end
    if on then
        w.seen = true
        w.lastOn = GetTime()
        w.off = 0
        return
    end
    if not w.seen then return end
    w.off = w.off + 1
    if w.off < 2 then return end
    local at = (w.lastOn or GetTime()) - state.startedAt
    if at >= w.cutBefore then
        Finished()
    end
end)

---------------------------------------------------------------------------
-- Quest Window, Book Window & Quest Log Play/Stop Buttons (100% English)
---------------------------------------------------------------------------
local dialogButtons = {}
local logButtons = {}

local function SelectedLogQuestID()
    for _, f in ipairs({ QuestMapFrame and QuestMapFrame.DetailsFrame or false, QuestLogPopupDetailFrame or false }) do
        if f and f.IsVisible then
            local ok, shown = pcall(f.IsVisible, f)
            local id = ok and shown and f.questID
            if type(id) == "number" and id ~= 0 then return id end
        end
    end
    if C_QuestLog and C_QuestLog.GetSelectedQuest then
        local id = C_QuestLog.GetSelectedQuest()
        if id and id ~= 0 then return id end
    end
    local details = QuestMapFrame and QuestMapFrame.DetailsFrame
    if details and details.questID then return details.questID end
    if GetQuestLogSelection and C_QuestLog and C_QuestLog.GetQuestIDForLogIndex then
        local idx = GetQuestLogSelection()
        if idx and idx > 0 then return C_QuestLog.GetQuestIDForLogIndex(idx) end
    end
end

local function IsQuestQueued(questID)
    for _, item in ipairs(queue) do
        if item.quest == questID then return true end
    end
    return false
end

local function LogButtonState()
    local sel = SelectedLogQuestID()
    if not (state.playing or state.pending) then return "read", sel end
    local cur = state.pending or state.meta
    if sel and cur and cur.quest == sel then return "stop", sel end
    if sel and IsQuestQueued(sel) then return "queued", sel end
    return (db and db.queue) and "enqueue" or "read", sel
end

local function OnDialogButtonClick()
    if state.playing or state.pending then
        ClearQueue(0)
    elseif state.offerMeta then
        PlayMeta(state.offerMeta)
    end
end

local function OnLogButtonClick()
    local what, questID = LogButtonState()
    if what == "stop" then
        if state.playing and db and db.queue and #queue > 0 then
            ns.Skip()
        else
            ClearQueue(200)
        end
        return
    end
    if not questID or what == "queued" then return end
    ns.PlayQuestByID(questID, what == "enqueue")
end

local TITLE_RIGHT, TITLE_GAP = -24, 4
local function FitTitle(b, shown)
    local frame = b:GetParent()
    local title = frame and rawget(frame, "TitleContainer")
    if not title or GamepadUI() then return end
    title:SetPoint("TOPRIGHT", frame, "TOPRIGHT", shown and -(28 + b:GetWidth() + TITLE_GAP) or TITLE_RIGHT, -1)
end

local function CreateDialogButton(parent)
    if not parent then return end
    local b = ns.CreateDetached("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(64, 20)
    b:SetFrameStrata("DIALOG")
    b:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -28, -2)
    b:SetScript("OnClick", OnDialogButtonClick)
    dialogButtons[#dialogButtons + 1] = b
    return b
end

local function CreateLogButton(parent, point, relTo, relPoint, x, y)
    if not parent then return end
    local b = ns.CreateDetached("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(68, 20)
    b:SetFrameStrata("DIALOG")
    b:SetPoint(point, relTo or parent, relPoint, x, y)
    b:SetScript("OnClick", OnLogButtonClick)
    logButtons[#logButtons + 1] = b
    return b
end

local function ApplyDialogButtons()
    local show = not db or db.readButton ~= false
    for _, b in ipairs(dialogButtons) do
        b:SetShown(show)
        FitTitle(b, show)
    end
end

local hookedLogs = {}
local function HookQuestLog()
    local details = QuestMapFrame and QuestMapFrame.DetailsFrame
    if details and not hookedLogs[details] then
        hookedLogs[details] = true
        CreateLogButton(details, "TOPRIGHT", details, "TOPRIGHT", -8, -8)
        if QuestMapFrame_ShowQuestDetails then
            hooksecurefunc("QuestMapFrame_ShowQuestDetails", function()
                if UpdateUI then pcall(UpdateUI) end
            end)
        end
    end
    local popup = QuestLogPopupDetailFrame
    if popup and not hookedLogs[popup] then
        hookedLogs[popup] = true
        CreateLogButton(popup, "TOPRIGHT", popup, "TOPRIGHT", -28, -2)
    end
    local classic = QuestLogDetailFrame or QuestLogFrame
    if classic and not hookedLogs[classic] then
        hookedLogs[classic] = true
        CreateLogButton(classic, "TOPRIGHT", classic, "TOPRIGHT", -36, -14)
        if QuestLog_UpdateQuestDetails then
            hooksecurefunc("QuestLog_UpdateQuestDetails", function()
                if UpdateUI then pcall(UpdateUI) end
            end)
        end
    end
end

local SHORT_LABELS = { read = "Play", stop = "Stop", enqueue = "Queue", queued = "Queued" }

UpdateUI = function()
    local busy = state.playing or state.pending ~= nil
    local canPlayDialog = busy or (state.offerMeta ~= nil and LookupAudio(state.offerMeta) ~= nil)
    for _, b in ipairs(dialogButtons) do
        b:SetText(busy and "Stop" or "Play")
        b:SetEnabled(canPlayDialog)
    end
    local what, sel = LogButtonState()
    local hasVoice = sel and ns.HasQuestVoice(sel)
    for _, b in ipairs(logButtons) do
        b:SetText(SHORT_LABELS[what] or "Play")
        b:SetEnabled(what == "stop" or (hasVoice and what ~= "queued"))
    end
    if ns.UpdateQuestTrackerReadIcons then
        pcall(ns.UpdateQuestTrackerReadIcons)
    end
end
ns.UpdateUI = UpdateUI

---------------------------------------------------------------------------
-- Quest & Lifecycle Events
---------------------------------------------------------------------------
local detailSeen, detailAnyAt = {}, nil
local DETAIL_FRESH = 600

local function RememberNpc()
    lastTalkAt = GetTime()
    local id = NpcIDFromUnit("npc")
    if id then lastNpcID = id end
    local sex = NpcSexFromUnit("npc")
    if sex then lastNpcSex = sex end
end

local function CurrentQuestID()
    return GetQuestID and GetQuestID() or nil
end

local handlers = {}

function handlers.QUEST_DETAIL()
    RememberNpc()
    local qid = CurrentQuestID()
    detailAnyAt = GetTime()
    if qid and qid > 0 then detailSeen[qid] = detailAnyAt end
    local delay = ComputeGreetDelay(lastNpcID, detailAnyAt)
    if qid and qid > 0 then
        local meta = {
            quest = qid,
            kind = "detail",
            npcID = lastNpcID,
            sex = lastNpcSex,
            window = true,
            delay = delay,
            delayAt = GetTime(),
        }
        state.offerMeta = meta
        if db.quests and db.questDetail and not db.readAfterAccept then
            ns.Enqueue(meta)
        else
            pcall(UpdateUI)
        end
    end
end

function handlers.QUEST_ACCEPTED(a, b)
    local qid = b or a
    if not (qid and qid > 0 and db.quests and db.questDetail) then return end
    if db.readAfterAccept then
        ns.Enqueue({ quest = qid, kind = "detail", npcID = lastNpcID, sex = lastNpcSex })
        return
    end
    local now = GetTime()
    local seen = detailSeen[qid]
    local fromNpc = lastTalkAt and (now - lastTalkAt < 5)
    if fromNpc and not (seen and now - seen < DETAIL_FRESH) and not (detailAnyAt and now - detailAnyAt < 2) then
        ns.Enqueue({ quest = qid, kind = "detail", npcID = lastNpcID, sex = lastNpcSex })
    end
end

function handlers.QUEST_COMPLETE()
    RememberNpc()
    local qid = CurrentQuestID()
    local at = GetTime()
    local delay = ComputeGreetDelay(lastNpcID, at)
    if qid and qid > 0 then
        local meta = {
            quest = qid,
            kind = "complete",
            npcID = lastNpcID,
            sex = lastNpcSex,
            window = true,
            delay = delay,
            delayAt = GetTime(),
        }
        state.offerMeta = meta
        if db.quests and db.questComplete then
            ns.Enqueue(meta)
        else
            pcall(UpdateUI)
        end
    end
end

function handlers.QUEST_PROGRESS() RememberNpc(); state.offerMeta = nil end
function handlers.QUEST_GREETING() RememberNpc(); state.offerMeta = nil end
function handlers.GOSSIP_SHOW() RememberNpc() end

local function OnWindowClosed()
    TalkClosed()
    if state.offerMeta and state.offerMeta.window then
        state.offerMeta = nil
        pcall(UpdateUI)
    end
    if not (db and db.stopOnClose) then return end
    for i = #queue, 1, -1 do
        if queue[i].window then table.remove(queue, i) end
    end
    local cur = state.pending or (state.playing and state.meta)
    if cur and cur.window then
        StopCurrent(200)
        PlayNext()
    end
end
handlers.QUEST_FINISHED = OnWindowClosed
handlers.GOSSIP_CLOSED = OnWindowClosed

function handlers.LOADING_SCREEN_ENABLED()
    state.watch = nil
end

function handlers.CINEMATIC_START()
    state.inMovie = true
    ClearQueue(200)
    if ns.WorldSilence then pcall(ns.WorldSilence) end
end
handlers.PLAY_MOVIE = handlers.CINEMATIC_START

function handlers.CINEMATIC_STOP()
    state.inMovie = false
end
handlers.STOP_MOVIE = handlers.CINEMATIC_STOP

function handlers.PLAYER_LOGOUT()
    ClearQueue(0)
    if ns.WorldSilence then pcall(ns.WorldSilence) end
end

local MUTE_CVARS = { sound_enablesfx = true, sound_enabledialog = true, sound_enableambience = true }
function handlers.CVAR_UPDATE(name)
    if type(name) == "string" and MUTE_CVARS[name:lower()] and ns.EffectsMuted() then
        ClearQueue(0)
        if ns.WorldSilence then pcall(ns.WorldSilence) end
    end
end

-- Keybinding global helpers
function EchoRU_Stop()
    ClearQueue(200)
    if ns.WorldSilence then pcall(ns.WorldSilence) end
end

function EchoRU_Replay()
    if not (db and db.enabled) then
        Print("Voiceover is currently disabled. Type /eru on to enable.")
        return
    end
    local m = state.offerMeta or state.lastMeta
    if m then
        PlayMeta({ kind = m.kind, quest = m.quest, hash = m.hash, npcID = m.npcID, sex = m.sex })
    else
        Print("No voiceover has played yet this session.")
    end
end

function EchoRU_Toggle()
    if not db then return end
    db.enabled = not db.enabled
    if not db.enabled then
        EchoRU_Stop()
    end
    if ns.ApplyMutes then pcall(ns.ApplyMutes) end
    Print("Russian voiceover: " .. (db.enabled and "|cff00ff00ON|r" or "|cffff4040OFF|r"))
end

---------------------------------------------------------------------------
-- Native English Settings Panel (Esc -> Options -> AddOns -> EchoRU)
---------------------------------------------------------------------------
local function RegisterSettings()
    if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnSetting) then return end
    local category = Settings.RegisterVerticalLayoutCategory("EchoRU")
    local layout = SettingsPanel and SettingsPanel.GetLayout and SettingsPanel:GetLayout(category)

    local function Header(text)
        if layout and CreateSettingsListSectionHeaderInitializer then
            layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text))
        end
    end

    local function Check(key, name, tip, onChange)
        local s = Settings.RegisterAddOnSetting(category, "ECHORU_" .. key, key, db, "boolean", name, DEFAULTS[key])
        Settings.CreateCheckbox(category, s, tip)
        if onChange then s:SetValueChangedCallback(onChange) end
    end

    Header("General")
    Check("enabled", "Enable Russian Voiceover", "Master switch for all Russian voiceover audio.", function(_, v)
        if not v then EchoRU_Stop() end
        if ns.ApplyMutes then pcall(ns.ApplyMutes) end
    end)
    Check("masterChannel", "Use Master Sound Channel", "Play voiceover on the Master channel instead of Dialog.")
    Check("playWhenMuted", "Play When Game Sound Is Muted (Ctrl+S)", "Allow voiceover to keep playing even when game SFX/Dialog are muted.")

    Header("Player & NPC Voices")
    Check("playerErrors", "Player Error Speech (Out of Range, No Mana, etc.)", "Mute English combat error speech and play Russian voice matching your race & gender.", function()
        if ns.ApplyMutes then pcall(ns.ApplyMutes) end
    end)
    Check("playerEmotes", "Player Voice Emotes (/hello, /thanks, /charge, etc.)", "Mute English vocal emotes and play Russian voice matching your race & gender.", function()
        if ns.ApplyMutes then pcall(ns.ApplyMutes) end
    end)
    Check("npcGreetings", "NPC Greetings & Farewells", "Mute English NPC greetings/farewells and play Russian race & gender greetings when interacting.", function()
        if ns.ApplyMutes then pcall(ns.ApplyMutes) end
    end)

    Header("Quests & Controls")
    Check("quests", "Quest Voiceover", "Play Russian voiceover for quests.")
    Check("questDetail", "Quest Descriptions", "Play voiceover when opening or accepting a quest.")
    Check("questComplete", "Quest Turn-Ins", "Play voiceover when completing a quest.")
    Check("trackerIcons", "Speaker Button Next to Each Quest", "Show a speaker icon next to quests in the Quest Tracker to play, queue, or stop voiceover.", function()
        if ns.ApplyTrackerIcons then pcall(ns.ApplyTrackerIcons) end
    end)
    Check("readButton", "Play Button on Quest & Book Windows", "Show a Play/Stop button in the top-right of Quest and Book windows.", ApplyDialogButtons)
    Check("queue", "Queue Multiple Quests", "Play quests one after another instead of interrupting the previous quest.", function()
        if ns.UpdateQuestTrackerReadIcons then pcall(ns.UpdateQuestTrackerReadIcons) end
    end)
    Check("greetDelay", "Wait for NPC Greeting", "Delay quest audio briefly so it does not talk over the NPC greeting.")
    Check("readAfterAccept", "Play Only After Clicking Accept", "Start reading the quest after accepting it instead of on open.")
    Check("stopOnClose", "Stop When Closing Quest Window", "Stop quest audio immediately when closing the NPC quest window.")

    Header("Books, Zone Lore & Dungeons")
    Check("books", "Books, Letters & Plaques", "Play Russian narrator voiceover when opening books, notes, and plaques.")
    Check("bookPages", "Auto-Read All Book Pages", "Automatically read all pages of a multi-page book in order.")
    Check("lore", "Zone & Subzone Lore Narrator", "Play Russian narrator lore once when entering a new zone or subzone.")
    Check("dungeon", "Dungeon Narrator", "Play Russian narrator introductions when entering dungeons and halls.", function()
        if ns.DungeonRefresh then pcall(ns.DungeonRefresh) end
    end)
    Check("dungeonBosses", "Dungeon Boss Narrator", "Play Russian narrator commentary on boss pulls and kills.", function()
        if ns.DungeonRefresh then pcall(ns.DungeonRefresh) end
    end)

    Header("World NPCs & Bosses")
    Check("world", "World NPC & Boss Speech", "Play Russian voiceover for NPCs, mobs, and bosses speaking in the world.", function(_, v)
        if not v and ns.WorldSilence then pcall(ns.WorldSilence) end
        if ns.ApplyMutes then pcall(ns.ApplyMutes) end
    end)
    Check("bossDub", "Classic Bosses Russian Dub", "Mute native English boss yells (VanCleef, Ragnaros, Whitemane, Kel'Thuzad, etc.) and play Russian boss voiceover.", function()
        if ns.ApplyMutes then pcall(ns.ApplyMutes) end
    end)
    Check("guards", "City Guard Directions", "Play Russian voiceover when asking city guards for directions.")
    Check("skipBlizzVO", "Skip Other Built-In Blizzard Bosses", "Prevent overlapping any remaining bosses that already have native game voice acting.")

    do
        local s = Settings.RegisterAddOnSetting(category, "ECHORU_worldChatter", "worldChatter", db, "string", "Ambient NPC Chatter Frequency", DEFAULTS.worldChatter)
        local function ChatterOptions()
            local c = Settings.CreateControlTextContainer()
            c:Add("rare", "Rare (less city chatter)")
            c:Add("normal", "Normal (default)")
            c:Add("often", "Often (more city chatter)")
            return c:GetData()
        end
        Settings.CreateDropdown(category, s, ChatterOptions, "Controls how frequently ambient city NPCs repeat idle lines.")
    end

    Settings.RegisterAddOnCategory(category)
    ns.settingsCategory = category
end

---------------------------------------------------------------------------
-- Slash Commands (/eru, /echoru) — 100% English
---------------------------------------------------------------------------
local function PlayTest()
    local testIDs = { 68, 67, 7, 18, 2 }
    for _, qid in ipairs(testIDs) do
        if ns.HasQuestVoice(qid) then
            if PlayMeta({ quest = qid, kind = "detail" }) then
                Print("Playing test quest voiceover (quest #" .. qid .. ") on " .. ns.SoundChannel() .. " channel.")
                return
            end
        end
    end
    Print("Test playback failed. Make sure Sounds\\q\\ files are present and restart WoW if newly installed.")
end

local function OnOff(val)
    if val == "on" or val == "1" or val == "true" then return true end
    if val == "off" or val == "0" or val == "false" then return false end
    return nil
end

SLASH_ECHORU1 = "/eru"
SLASH_ECHORU2 = "/echoru"
SlashCmdList["ECHORU"] = function(msg)
    local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = (cmd or ""):lower()
    arg = (arg or ""):lower()

    if cmd == "on" then
        db.enabled = true
        if ns.ApplyMutes then pcall(ns.ApplyMutes) end
        Print("Russian voiceover: |cff00ff00ON|r")
    elseif cmd == "off" then
        db.enabled = false
        EchoRU_Stop()
        if ns.ApplyMutes then pcall(ns.ApplyMutes) end
        Print("Russian voiceover: |cffff4040OFF|r")
    elseif cmd == "stop" then
        EchoRU_Stop()
        Print("Stopped.")
    elseif cmd == "play" or cmd == "replay" then
        EchoRU_Replay()
    elseif cmd == "test" then
        PlayTest()
    elseif cmd == "quests" then
        local v = OnOff(arg)
        db.quests = v ~= nil and v or not db.quests
        Print("Quest voiceover: " .. (db.quests and "ON" or "OFF"))
    elseif cmd == "books" then
        local v = OnOff(arg)
        db.books = v ~= nil and v or not db.books
        Print("Books & plaques voiceover: " .. (db.books and "ON" or "OFF"))
    elseif cmd == "lore" then
        if arg == "reset" then
            db.loreHeard = {}
            Print("Zone lore history cleared — areas will be narrated again.")
        else
            local v = OnOff(arg)
            db.lore = v ~= nil and v or not db.lore
            Print("Zone lore narrator: " .. (db.lore and "ON" or "OFF"))
        end
    elseif cmd == "dungeon" or cmd == "dm" then
        local v = OnOff(arg)
        local nextVal = v ~= nil and v or not (db.dungeon or db.dungeonBosses)
        db.dungeon, db.dungeonBosses = nextVal, nextVal
        if ns.DungeonRefresh then pcall(ns.DungeonRefresh) end
        Print("Dungeon & boss narrator: " .. (nextVal and "ON" or "OFF"))
    elseif cmd == "world" then
        local v = OnOff(arg)
        db.world = v ~= nil and v or not db.world
        if not db.world and ns.WorldSilence then pcall(ns.WorldSilence) end
        if ns.ApplyMutes then pcall(ns.ApplyMutes) end
        Print("World NPC & boss voiceover: " .. (db.world and "ON" or "OFF"))
    elseif cmd == "player" then
        local v = OnOff(arg)
        db.playerErrors = v ~= nil and v or not db.playerErrors
        if ns.ApplyMutes then pcall(ns.ApplyMutes) end
        Print("Player error speech (Russian): " .. (db.playerErrors and "ON" or "OFF"))
    elseif cmd == "emotes" then
        local v = OnOff(arg)
        db.playerEmotes = v ~= nil and v or not db.playerEmotes
        if ns.ApplyMutes then pcall(ns.ApplyMutes) end
        Print("Player voice emotes (Russian): " .. (db.playerEmotes and "ON" or "OFF"))
    elseif cmd == "greetings" then
        local v = OnOff(arg)
        db.npcGreetings = v ~= nil and v or not db.npcGreetings
        if ns.ApplyMutes then pcall(ns.ApplyMutes) end
        Print("NPC greetings & farewells (Russian): " .. (db.npcGreetings and "ON" or "OFF"))
    elseif cmd == "bosses" then
        local v = OnOff(arg)
        db.bossDub = v ~= nil and v or not db.bossDub
        if ns.ApplyMutes then pcall(ns.ApplyMutes) end
        Print("Classic bosses Russian dub: " .. (db.bossDub and "ON" or "OFF"))
    elseif cmd == "guards" then
        local v = OnOff(arg)
        db.guards = v ~= nil and v or not db.guards
        Print("City guard voiceover: " .. (db.guards and "ON" or "OFF"))
    elseif cmd == "tracker" then
        local v = OnOff(arg)
        db.trackerIcons = v ~= nil and v or not db.trackerIcons
        if ns.ApplyTrackerIcons then pcall(ns.ApplyTrackerIcons) end
        Print("Quest tracker speaker buttons: " .. (db.trackerIcons and "ON" or "OFF"))
    elseif cmd == "buttons" then
        local v = OnOff(arg)
        db.readButton = v ~= nil and v or not db.readButton
        ApplyDialogButtons()
        Print("Quest/Book window Play buttons: " .. (db.readButton and "ON" or "OFF"))
    elseif cmd == "blizzvo" then
        local v = OnOff(arg)
        db.skipBlizzVO = v ~= nil and v or not db.skipBlizzVO
        Print("Skip bosses with native Blizzard VO: " .. (db.skipBlizzVO and "ON" or "OFF"))
    elseif cmd == "afteraccept" then
        local v = OnOff(arg)
        db.readAfterAccept = v ~= nil and v or not db.readAfterAccept
        Print("Play quest only after Accept: " .. (db.readAfterAccept and "ON" or "OFF"))
    elseif cmd == "stoponclose" then
        local v = OnOff(arg)
        db.stopOnClose = v ~= nil and v or not db.stopOnClose
        Print("Stop quest audio on window close: " .. (db.stopOnClose and "ON" or "OFF"))
    elseif cmd == "channel" then
        if arg == "master" then
            db.masterChannel = true
        elseif arg == "dialog" then
            db.masterChannel = false
        else
            db.masterChannel = not db.masterChannel
        end
        Print("Audio channel: " .. (db.masterChannel and "Master" or "Dialog"))
    elseif cmd == "options" or cmd == "config" then
        if ns.settingsCategory and Settings and Settings.OpenToCategory and not InCombatLockdown() then
            Settings.OpenToCategory(ns.settingsCategory:GetID())
        else
            Print("Open Esc -> Options -> AddOns -> EchoRU.")
        end
    else
        local P = EchoRUPacks or {}
        local qCount, wCount, bCount = 0, 0, 0
        for _ in pairs(P.Quests or {}) do qCount = qCount + 1 end
        for _ in pairs(P.World or {}) do wCount = wCount + 1 end
        for _ in pairs(P.Books or {}) do bCount = bCount + 1 end
        local vOk = P.PlayerErrVoices ~= nil
        Print(("Status: %s | Packs: Quests(%d) World(%d) Books(%d) Voices(%s) | Channel: %s"):format(
            db.enabled and "|cff00ff00ON|r" or "|cffff4040OFF|r",
            qCount, wCount, bCount,
            vOk and "OK" or "missing",
            db.masterChannel and "Master" or "Dialog"
        ))
        Print("Commands: /eru on|off | stop | play | test | quests | world | guards | bosses | player | emotes | greetings | books | lore [reset] | dungeon | tracker | buttons | options")
    end
end

-- Initialization
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        local name = ...
        if name == ADDON then
            if type(EchoRUDB) ~= "table" then EchoRUDB = {} end
            db = EchoRUDB
            CopyDefaults(db, DEFAULTS)
            -- Force zero-delay default for existing profiles upgraded from earlier versions.
            if db.zeroDelayApplied ~= true then
                db.greetDelay = false
                db.zeroDelayApplied = true
            end
            if db.loreOffApplied ~= true then
                db.lore = false
                db.loreOffApplied = true
            end
            ns.db = db
        elseif db then
            pcall(HookQuestLog)
        end
        return
    end
    if event == "PLAYER_LOGIN" then
        CreateDialogButton(QuestFrame)
        CreateDialogButton(ItemTextFrame)
        ApplyDialogButtons()
        pcall(HookQuestLog)
        pcall(RegisterSettings)
        if ns.WorldUnmuteGuard then pcall(ns.WorldUnmuteGuard) end
        for e in pairs(handlers) do
            pcall(self.RegisterEvent, self, e)
        end
        pcall(UpdateUI)
        return
    end
    local h = handlers[event]
    if h then pcall(h, ...) end
end)
