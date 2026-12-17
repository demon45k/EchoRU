-- Zone & subzone lore Russian narrator (audio only, zero Russian UI/scrolls).
-- Maps English zone/subzone names via AreaNames.lua -> LoreIndex.lua and plays once per location.
local _, ns = ...

local IsSecret = ns.IsSecret

local function Low(s)
    s = s:gsub("\208([\144-\159])", function(c) return "\208" .. string.char(c:byte() + 32) end)
    s = s:gsub("\208([\160-\175])", function(c) return "\209" .. string.char(c:byte() - 32) end)
    return (s:gsub("\208\129", "\209\145"):gsub("[A-Z]", function(c) return string.char(c:byte() + 32) end))
end

local lowIndex = {}
local function FindKey(t, name)
    if type(t) ~= "table" or type(name) ~= "string" or IsSecret(name) or name == "" or name == "_zone" then
        return nil
    end
    if t[name] ~= nil then return name end
    local idx = lowIndex[t]
    if not idx then
        idx = {}
        for k in pairs(t) do
            if type(k) == "string" and k ~= "_zone" then
                idx[Low(k)] = idx[Low(k)] or k
            end
        end
        lowIndex[t] = idx
    end
    return idx[Low(name)]
end

local function LookupLore(zone, sub)
    local lz = EchoRUPacks and EchoRUPacks.LoreZones
    if not lz then return nil end
    local zRu = ns.RuArea and ns.RuArea(zone) or zone
    local sRu = (sub and sub ~= "") and (ns.RuArea and ns.RuArea(sub) or sub) or nil
    local zKey = FindKey(lz, zRu)
    if not zKey then return nil end
    local zt = lz[zKey]
    local sKey = sRu and FindKey(zt, sRu)
    if sKey and type(zt[sKey]) == "string" then
        return zKey .. "/" .. sKey, "@" .. Low(sKey), zt[sKey]
    end
    if type(zt._zone) == "string" then
        return zKey, nil, zt._zone
    end
    return nil
end

local function InDungeon()
    local ok, inInst, itype = pcall(IsInInstance)
    return ok and inInst and (itype == "party" or itype == "raid")
end

local function CheckLore()
    local db = ns.db
    if not (db and db.enabled and db.lore) then return end
    if ns.InMovie() or InDungeon() then return end
    if UnitAffectingCombat("player") or UnitOnTaxi("player") or UnitIsDeadOrGhost("player") then return end

    local zone = GetZoneText and GetZoneText()
    local sub = GetSubZoneText and GetSubZoneText()
    if IsSecret(zone) then zone = nil end
    if IsSecret(sub) then sub = nil end
    if not zone or zone == "" then return end

    local key, placeKey, hash = LookupLore(zone, sub)
    local books = EchoRUPacks and EchoRUPacks.Books
    if not (key and hash and books and books[hash]) then return end

    db.loreHeard = db.loreHeard or {}
    if db.loreHeard[key] or (placeKey and db.loreHeard[placeKey]) then return end

    if ns.Enqueue({ kind = "lore", hash = hash }) then
        local now = time()
        db.loreHeard[key] = now
        if placeKey then db.loreHeard[placeKey] = now end
    end
end

local f = CreateFrame("Frame")
for _, e in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED" }) do
    pcall(f.RegisterEvent, f, e)
end
f:SetScript("OnEvent", function()
    pcall(CheckLore)
end)

-- Lightweight fallback ticker only for finishing a flight path (UnitOnTaxi -> false).
local acc = 0
f:SetScript("OnUpdate", function(_, elapsed)
    acc = acc + elapsed
    if acc < 2.0 then return end
    acc = 0
    if not UnitOnTaxi("player") then
        pcall(CheckLore)
    end
end)
