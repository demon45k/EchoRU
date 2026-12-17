-- Speaker button next to every quest in the Quest Tracker (Blizzard, Questie, EllesmereUI, DaylightUI).
-- Click to play, queue, remove from queue, or stop the quest's Russian voiceover.
local ADDON, ns = ...

local READ_ICON_SIZE = 16
local SPEAKER_ICON = "voicechat-icon-speaker"
local HIGHLIGHT_TEXTURE = "Interface\\Buttons\\UI-Common-MouseHilight"

local readIcons = {}
local iconOf = setmetatable({}, { __mode = "k" })
local hooked = {}

local function QueueEnabled()
    return ns.db and ns.db.queue
end

local function IconsOn()
    return not ns.db or ns.db.trackerIcons ~= false
end

local function IsQuestQueued(questId)
    for _, item in ipairs(ns.queue or {}) do
        if item.quest == questId then return true end
    end
    return false
end

local function UnqueueQuest(questId)
    for i = #(ns.queue or {}), 1, -1 do
        if ns.queue[i].quest == questId then
            ns.RemoveQueued(i)
        end
    end
end

local function GetReadIconState(questId)
    local st = ns.state
    local busy = st and (st.playing or st.pending ~= nil)
    local current = st and (st.pending or st.meta)
    if busy and current and current.quest == questId then return "stop" end
    if not QueueEnabled() or not busy then return "read" end
    if IsQuestQueued(questId) then return "queued" end
    return "enqueue"
end

local function UpdateReadIcon(icon)
    local st = GetReadIconState(icon.questId)
    local tex = icon.texture
    if st == "stop" then
        tex:SetVertexColor(1, 0.35, 0.35)
        tex:SetDesaturated(false)
    elseif st == "queued" then
        tex:SetVertexColor(0.65, 0.65, 0.65)
        tex:SetDesaturated(true)
    else
        tex:SetVertexColor(1, 0.82, 0.2)
        tex:SetDesaturated(false)
    end
    return st
end

function ns.UpdateQuestTrackerReadIcons()
    for i = 1, #readIcons do
        local icon = readIcons[i]
        if icon:IsShown() then UpdateReadIcon(icon) end
    end
end

local function AnchorReadIcon(block)
    local icon = iconOf[block]
    icon:ClearAllPoints()
    icon:SetPoint("TOPRIGHT", block, "TOPLEFT", -31, 3)
end

local function UpdateTooltip(self, hovered)
    if not hovered then
        if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
        return
    end
    local st = UpdateReadIcon(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    if st == "queued" then
        GameTooltip:SetText(ns.LOG_LABELS.unqueue, 1, 0.82, 0)
    else
        GameTooltip:SetText(ns.LOG_LABELS[st] or "Play Russian Voice", 1, 0.82, 0)
    end
    GameTooltip:Show()
end

local function ActOnQuest(questId)
    local st = GetReadIconState(questId)
    if st == "stop" then
        if ns.state.playing and QueueEnabled() and #(ns.queue or {}) > 0 then
            ns.Skip()
        else
            ns.ClearQueue(200)
        end
    elseif st == "queued" then
        UnqueueQuest(questId)
    elseif st == "read" or st == "enqueue" then
        ns.PlayQuestByID(questId, st == "enqueue")
    end
    if ns.UpdateUI then pcall(ns.UpdateUI) end
end

local function OnReadIconClick(self, mouseButton)
    if mouseButton ~= "LeftButton" then return end
    ActOnQuest(self.questId)
    UpdateTooltip(self, true)
end

local function CreateReadIcon(block)
    local icon = ns.CreateDetached("Button", nil, block)
    icon:SetSize(READ_ICON_SIZE, READ_ICON_SIZE)
    icon:RegisterForClicks("LeftButtonUp")
    icon:SetHitRectInsets(-3, -2, -4, -4)
    local highlight = icon:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetSize(READ_ICON_SIZE + 6, READ_ICON_SIZE + 6)
    highlight:SetPoint("CENTER")
    highlight:SetTexture(HIGHLIGHT_TEXTURE)
    highlight:SetBlendMode("ADD")
    local iconArt = ns.CreateDetached("Frame", nil, icon)
    iconArt:SetAllPoints()
    iconArt:SetFrameLevel(icon:GetFrameLevel() + 1)
    icon.texture = iconArt:CreateTexture(nil, "ARTWORK")
    icon.texture:SetAllPoints()
    icon.texture:SetAtlas(SPEAKER_ICON)
    icon:SetScript("OnClick", OnReadIconClick)
    icon:SetScript("OnEnter", function(self) UpdateTooltip(self, true) end)
    icon:SetScript("OnLeave", function(self) UpdateTooltip(self, false) end)
    iconOf[block] = icon
    readIcons[#readIcons + 1] = icon
    return icon
end

---------------------------------------------------------------------------
-- Questie Tracker Adapter
---------------------------------------------------------------------------
local qActive, qTried = false, false
local qLines = setmetatable({}, { __mode = "k" })

local function QuestieModules()
    local loader = rawget(_G, "QuestieLoader")
    local mods = type(loader) == "table" and rawget(loader, "_modules")
    if type(mods) ~= "table" then return end
    local QT, LP = rawget(mods, "QuestieTracker"), rawget(mods, "TrackerLinePool")
    if type(QT) ~= "table" or type(LP) ~= "table" or type(QT.UpdateFormatting) ~= "function"
        or type(LP.GetLine) ~= "function" or type(LP.GetHighestIndex) ~= "function" then return end
    return QT, LP
end

local function QuestieTrackerOn()
    local Q = rawget(_G, "Questie")
    local prof = qActive and type(Q) == "table" and Q.db and Q.db.profile
    return prof and prof.trackerEnabled and true or false
end

local function CreateQuestieIcon(line)
    local icon = CreateReadIcon(line)
    qLines[line] = true
    icon:SetScript("OnEnter", function(self)
        local f = line:GetScript("OnEnter")
        if f then pcall(f, line) end
        UpdateTooltip(self, true)
    end)
    icon:SetScript("OnLeave", function(self)
        local f = line:GetScript("OnLeave")
        if f then pcall(f, line) end
        UpdateTooltip(self, false)
    end)
    return icon
end

local function SyncQuestie()
    local QT, LP = QuestieModules()
    if not QT or InCombatLockdown() then return end
    for line in pairs(qLines) do
        if iconOf[line] then iconOf[line]:Hide() end
    end
    if not QuestieTrackerOn() or not IconsOn() then return end
    for i = 1, LP.GetHighestIndex() or 0 do
        local line = LP.GetLine(i)
        if line and line:IsShown() and line.mode == "quest" and not line.Recipe
            and type(line.Quest) == "table" and type(line.Quest.Id) == "number"
            and line.label and ns.HasQuestVoice(line.Quest.Id) then
            local icon = iconOf[line] or CreateQuestieIcon(line)
            icon.questId = line.Quest.Id
            local _, fs = line.label:GetFont()
            local size = math.max(12, math.floor((fs or 12) + 4))
            icon:SetSize(size, size)
            icon:ClearAllPoints()
            icon:SetPoint("LEFT", line.label, "LEFT", (line.label:GetStringWidth() or 0) + 3, 0)
            icon:Show()
            UpdateReadIcon(icon)
        end
    end
end

local function HookQuestie()
    if qActive or qTried then return end
    local Q = rawget(_G, "Questie")
    if type(Q) ~= "table" or type(Q.API) ~= "table" or type(Q.API.RegisterOnReady) ~= "function" then return end
    qTried = true
    pcall(Q.API.RegisterOnReady, function()
        local QT = QuestieModules()
        if not QT then return end
        qActive = true
        hooksecurefunc(QT, "UpdateFormatting", function() pcall(SyncQuestie) end)
        pcall(SyncQuestie)
    end)
end

---------------------------------------------------------------------------
-- EllesmereUI Quest Tracker Adapter
---------------------------------------------------------------------------
local EUI_QT = "EllesmereUIQuestTracker"
local EUI_SLOT_W = 20
local eTried, eActive, eOff, eSeen, eSwept, eDirty = false, false, false, false, false, false
local eSlots = setmetatable({}, { __mode = "k" })

local function EllesmereAPI()
    local E = rawget(_G, "EllesmereUI")
    if type(E) ~= "table" then return end
    local reg, refresh = rawget(E, "RegisterQuestTrackerRow"), rawget(E, "RefreshQuestTrackerRows")
    if type(reg) ~= "function" or type(refresh) ~= "function" then return end
    return reg, refresh
end

local function EllesmereTrackerOn()
    if not eSeen and eTried and rawget(_G, "EUI_CustomQuestTracker") ~= nil then eSeen = true end
    return eSeen
end

local function HideEllesmereIcons()
    for slot in pairs(eSlots) do
        if iconOf[slot] then iconOf[slot]:Hide() end
    end
end

local function SweepBlizzardIcons()
    if eSwept or not EllesmereTrackerOn() or InCombatLockdown() then return end
    eSwept = true
    for owner, icon in pairs(iconOf) do
        if not eSlots[owner] and not qLines[owner] then icon:Hide() end
    end
end

local function EllesmereRow(slot, questID, title)
    eSeen = true
    if type(slot) ~= "table" or type(questID) ~= "number" then return end
    local icon = iconOf[slot]
    if not IconsOn() or not ns.HasQuestVoice(questID) then
        if icon then icon:Hide() end
        return
    end
    if InCombatLockdown() then
        if icon then
            icon.questId = questID
            UpdateReadIcon(icon)
        else
            eDirty = true
        end
        return
    end
    SweepBlizzardIcons()
    if not icon then
        icon = CreateReadIcon(slot)
        eSlots[slot] = true
        icon:SetHitRectInsets(-2, -2, -2, -2)
    end
    icon.questId = questID
    local fs
    if type(title) == "table" and type(title.GetFont) == "function" then fs = select(2, title:GetFont()) end
    fs = type(fs) == "number" and fs or 12
    local size = math.max(12, math.min(EUI_SLOT_W - 2, math.floor(fs + 2.5)))
    local y = math.floor((size - fs) / 2)
    if icon.eSize ~= size or icon.eY ~= y then
        icon.eSize, icon.eY = size, y
        icon:SetSize(size, size)
        icon:ClearAllPoints()
        icon:SetPoint("TOPRIGHT", slot, "TOPRIGHT", 0, y)
    end
    icon:Show()
    UpdateReadIcon(icon)
end

local function EllesmereRowSafe(slot, questID, title)
    if eOff then return end
    local ok = pcall(EllesmereRow, slot, questID, title)
    if not ok then
        eOff = true
        if not InCombatLockdown() then HideEllesmereIcons() end
    end
end

local function EllesmereAfterCombat()
    if eOff then HideEllesmereIcons() return end
    SweepBlizzardIcons()
    if not (eActive and eDirty) then return end
    eDirty = false
    local _, refresh = EllesmereAPI()
    if refresh then refresh() end
end

local function HookEllesmere(loaded)
    if eTried then return end
    if not loaded and not (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(EUI_QT)) then return end
    eTried = true
    local reg = EllesmereAPI()
    if not reg then return end
    local ok, res = pcall(reg, ADDON, EllesmereRowSafe, EUI_SLOT_W)
    if ok and res == true then eActive = true end
end

---------------------------------------------------------------------------
-- DaylightUI Quest Tracker Adapter
---------------------------------------------------------------------------
local DL_QT = "DaylightUI_Quests"
local DL_SIZE = 14
local dTried, dActive, dDirty = false, false, false
local dHolders = setmetatable({}, { __mode = "k" })
local dPoll

local function DaylightAPI()
    local D = rawget(_G, "DaylightUI")
    local API = type(D) == "table" and rawget(D, "API")
    if type(API) ~= "table" or API.major ~= 1 or type(API.minor) ~= "number" then return nil end
    if type(API.On) ~= "function" or type(API.Attach) ~= "function" then return nil end
    return API
end

local function DaylightVisible(holder, icon)
    if not icon.questId or not ns.HasQuestVoice(icon.questId) then return false end
    local st = GetReadIconState(icon.questId)
    if st == "stop" or st == "queued" then return true end
    local ok, over = pcall(holder.IsMouseOver, holder)
    return ok and over == true
end

local function DaylightPollAll()
    local any = false
    for holder, q in pairs(dHolders) do
        local icon = iconOf[holder]
        if icon and q then
            any = true
            local vis = IconsOn() and holder:IsVisible() and DaylightVisible(holder, icon)
            if vis ~= icon:IsShown() then icon:SetShown(vis) end
            if vis then UpdateReadIcon(icon) end
        elseif icon and icon:IsShown() then
            icon:Hide()
        end
    end
    return any
end

local function DaylightStartPoll()
    if dPoll then dPoll:Show() return end
    dPoll = CreateFrame("Frame")
    local acc = 0
    dPoll:SetScript("OnUpdate", function(self, dt)
        acc = acc + (dt or 0)
        if acc < 0.1 then return end
        acc = 0
        local ok, any = pcall(DaylightPollAll)
        if ok and not any then self:Hide() end
    end)
end

local function DaylightPlace(API, frame, unit)
    local okH, holder = pcall(API.Attach, frame)
    if not okH or type(holder) ~= "table" then return end
    local q = type(unit) == "number" and unit or tonumber(unit)
    local icon = iconOf[holder]
    if not q or not ns.HasQuestVoice(q) then
        dHolders[holder] = false
        if icon then icon:Hide() end
        return
    end
    if not icon then
        if InCombatLockdown() then dDirty = true return end
        icon = CreateReadIcon(holder)
        icon:SetSize(DL_SIZE, DL_SIZE)
        icon:SetHitRectInsets(-2, -2, -2, -2)
        icon:SetPoint("CENTER", holder, "TOPRIGHT", -(DL_SIZE / 2 + 2), -(DL_SIZE / 2 + 2))
        icon:Hide()
    end
    icon.questId = q
    dHolders[holder] = q
    DaylightStartPoll()
end

local function DaylightRow(kind, frame, unit, isPreview)
    if kind ~= "questrow" or isPreview or type(frame) ~= "table" then return end
    local API = DaylightAPI()
    if API then DaylightPlace(API, frame, unit) end
end

local function DaylightGone(kind, frame, _, isPreview)
    if kind ~= "questrow" or isPreview or type(frame) ~= "table" then return end
    local API = DaylightAPI()
    if not API then return end
    local ok, holder = pcall(API.Attach, frame)
    if not ok or type(holder) ~= "table" then return end
    dHolders[holder] = false
    if iconOf[holder] then iconOf[holder]:Hide() end
end

local function DaylightAfterCombat()
    if not (dActive and dDirty) then return end
    dDirty = false
    local API = DaylightAPI()
    if not (API and type(API.Frames) == "function") then return end
    pcall(function()
        for frame, unit in API.Frames("questrow") do DaylightPlace(API, frame, unit) end
    end)
end

local DL_MENU = {
    read = "Play Russian Voice (EchoRU)",
    enqueue = "Add to Voice Queue (EchoRU)",
    queued = "Remove from Voice Queue (EchoRU)",
    stop = "Stop Voice (EchoRU)",
}

local function HookDaylight()
    if dTried then return end
    local API = DaylightAPI()
    if not API then return end
    dTried = true
    if API.minor < 3 then return end
    local ok = pcall(API.On, "FrameMade", DaylightRow, ADDON)
        and pcall(API.On, "FrameUnitChanged", DaylightRow, ADDON)
        and pcall(API.On, "FrameStyled", DaylightRow, ADDON)
        and pcall(API.On, "FrameRemoved", DaylightGone, ADDON)
    if not ok then return end
    dActive = true
    local me = API.minor >= 11 and type(API.For) == "function" and select(2, pcall(API.For, ADDON))
    if type(me) == "table" and type(me.AddQuestMenu) == "function" then
        pcall(me.AddQuestMenu, "echoru", {
            label = function(quest)
                local q = type(quest) == "table" and quest.questID
                if type(q) ~= "number" then return nil end
                return DL_MENU[GetReadIconState(q)] or DL_MENU.read
            end,
            show = function(quest)
                return type(quest) == "table" and type(quest.questID) == "number" and ns.HasQuestVoice(quest.questID)
            end,
            onClick = function(quest)
                if type(quest) == "table" and type(quest.questID) == "number" then ActOnQuest(quest.questID) end
            end,
        })
    end
end

---------------------------------------------------------------------------
-- Default Blizzard Objective Tracker
---------------------------------------------------------------------------
local function IsQuestBlock(block)
    local id = block and block.id
    if type(id) ~= "number" then return false end
    local isOn = C_QuestLog and C_QuestLog.IsOnQuest
    if type(isOn) ~= "function" then return true end
    local ok, on = pcall(isOn, id)
    if not ok or ns.IsSecret(on) then return true end
    return on and true or false
end

local function ShowReadIcon(block)
    if not block or not block.id then return end
    if not IsQuestBlock(block) or not IconsOn() or not ns.HasQuestVoice(block.id) then
        if iconOf[block] then iconOf[block]:Hide() end
        return
    end
    if QuestieTrackerOn() or EllesmereTrackerOn() then return end
    local icon = iconOf[block] or CreateReadIcon(block)
    icon.questId = block.id
    icon:Show()
    AnchorReadIcon(block)
    UpdateReadIcon(icon)
end

local function HideReadIcon(block)
    if block and iconOf[block] then iconOf[block]:Hide() end
end

function ns.ApplyTrackerIcons()
    if not IconsOn() then
        for _, icon in pairs(iconOf) do icon:Hide() end
        return
    end
    for owner in pairs(iconOf) do
        if not qLines[owner] and not eSlots[owner] and dHolders[owner] == nil and owner.IsShown and owner:IsShown() then
            ShowReadIcon(owner)
        end
    end
    if qActive then pcall(SyncQuestie) end
    if eActive and not eOff then
        local _, refresh = EllesmereAPI()
        if refresh then pcall(refresh) end
    end
    if dActive then DaylightStartPoll() end
end

local function HookTracker(tracker)
    if not (tracker and tracker.LayoutBlock and tracker.OnFreeBlock) or hooked[tracker] then return end
    hooked[tracker] = true
    hooksecurefunc(tracker, "LayoutBlock", function(_, block) ShowReadIcon(block) end)
    hooksecurefunc(tracker, "OnFreeBlock", function(_, block) HideReadIcon(block) end)
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event, addonName)
    if event == "PLAYER_REGEN_ENABLED" then
        if qActive then pcall(SyncQuestie) end
        if eTried then pcall(EllesmereAfterCombat) end
        if dActive then pcall(DaylightAfterCombat) end
        return
    end
    if addonName == ADDON then
        HookTracker(QuestObjectiveTracker)
        HookTracker(CampaignQuestObjectiveTracker)
        if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Questie") then HookQuestie() end
        HookEllesmere()
        if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(DL_QT) then pcall(HookDaylight) end
    elseif addonName == "Questie" then
        HookQuestie()
    elseif addonName == EUI_QT then
        HookEllesmere(true)
    elseif addonName == DL_QT then
        pcall(HookDaylight)
    end
end)
