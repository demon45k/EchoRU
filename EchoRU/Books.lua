-- Books, letters, notes, and plaques Russian voiceover (works on English and Russian clients).
-- Automatically queues all pages of a multi-page book and flips the book window as pages finish.
local _, ns = ...

local IsSecret = ns.IsSecret

local EN_MIN = 12
local NAME_MAGIC = "[%^%$%(%)%%%.%[%]%*%+%-%?]"
local WORD_OPEN, WORD_CLOSE = "%f[0-9A-Za-z\128-\255]", "%f[^0-9A-Za-z\128-\255]"
local enCache = {}

local function LowerAscii(ch)
    return string.char(ch:byte() + 32)
end

local function EnLetters(s)
    return (s:gsub("[A-Z]", LowerAscii):gsub("[^0-9a-z]", ""))
end

local function DropName(s, v)
    return (s:gsub(WORD_OPEN .. v:gsub(NAME_MAGIC, "%%%0") .. WORD_CLOSE, " "))
end

local function AliasHit(v, books)
    if type(v) == "string" then return books[v] and v or nil end
    if type(v) == "table" then
        for _, h in ipairs(v) do
            if books[h] then return h end
        end
    end
    return nil
end

local function FindBookEN(text)
    local alias = ns.BookAliasEN
    local books = EchoRUPacks and EchoRUPacks.Books
    if not (alias and books and ns.TextHash) or type(text) ~= "string" or text == "" then return nil end
    local tries = {}
    local me = UnitName and UnitName("player")
    if type(me) == "string" and me ~= "" and not IsSecret(me) then
        local s = text:gsub("\194[\128-\191]", " "):gsub("\226[\128-\191][\128-\191]", " ")
        s = DropName(DropName(s, me), me:upper())
        tries[1] = s
        tries[2] = DropName(s, me:lower())
    end
    local plain = tries[#tries] or text
    if plain:find("[\208-\211][\128-\191]") then return nil end
    local hit = enCache[text]
    if hit ~= nil then return hit or nil end
    hit = false
    tries[#tries + 1] = text
    local done = {}
    for _, s in ipairs(tries) do
        local l = EnLetters(s)
        if #l >= EN_MIN and not done[l] then
            done[l] = true
            local h = AliasHit(alias[ns.TextHash(l)], books)
            if h then hit = h break end
        end
    end
    enCache[text] = hit
    return hit or nil
end

local function FindBookByTitle(title, page, firstLine)
    local titles = EchoRUPacks and EchoRUPacks.BookTitles
    if not titles then return nil end
    local list = title and titles[title]
    if not list and title and ns.BookTitleEN then
        local ru = ns.BookTitleEN[title]
        list = ru and titles[ru]
    end
    if list then return list[page or 1], list end
    local first = firstLine and titles["^" .. firstLine]
    return first and first[1] or nil, nil
end

local function BookPackHash(clean, title, page, firstLine)
    local books = EchoRUPacks and EchoRUPacks.Books
    if not books then return nil end
    local h = clean and clean ~= "" and ns.TextHash(clean)
    if h and books[h] then return h end
    h = clean and FindBookEN(clean)
    if h and books[h] then return h end
    h = FindBookByTitle(title, page, firstLine)
    return (h and books[h]) and h or nil
end

local function BookRunActive(title, other)
    local function hit(m)
        return m and m.kind == "book" and m.bookRun
            and ((other and m.bookTitle ~= title) or (not other and m.bookTitle == title))
    end
    local st = ns.state
    if st.playing and hit(st.meta) then return true end
    if st.pending and hit(st.pending) then return true end
    for _, item in ipairs(ns.queue or {}) do
        if hit(item) then return true end
    end
    return false
end

local bookOpen, bookTurning = false, false

function ns.OnBookPageEnded(meta)
    local st = ns.state
    if st.playing or st.pending then return end
    local nxt = ns.queue and ns.queue[1]
    local chained = nxt and nxt.bookRun and nxt.bookTitle == meta.bookTitle
        and meta.bookPage and nxt.bookPage == meta.bookPage + 1
    if ns.db and ns.db.bookPages and bookOpen and ItemTextHasNextPage and ItemTextNextPage then
        local more = ItemTextHasNextPage()
        local page = ItemTextGetPage and ItemTextGetPage()
        local shown = ItemTextGetItem and ItemTextGetItem()
        local flipped = meta.bookPage and page and not IsSecret(page) and page ~= meta.bookPage
        local other = meta.bookTitle and shown and not IsSecret(shown) and shown ~= meta.bookTitle
        if not IsSecret(more) and more and not flipped and not other then
            bookTurning = true
            ItemTextNextPage()
        end
    end
    if chained or #(ns.queue or {}) > 0 then
        ns.PlayNext()
    end
end

local function OnBookReady()
    bookOpen = true
    local turned = bookTurning
    bookTurning = false
    if not (ns.db and ns.db.enabled) then return end

    local text = ItemTextGetText and ItemTextGetText()
    local clean = (text and not IsSecret(text)) and ns.CleanText(text) or nil
    local title = ItemTextGetItem and ItemTextGetItem()
    local page = ItemTextGetPage and ItemTextGetPage()
    if IsSecret(title) then title = nil end
    if IsSecret(page) then page = nil end
    local first = clean and clean:match("^%s*([^\n]+)") or nil
    if first then first = first:gsub("%s+$", "") end

    local named = title ~= nil and title ~= ""
    if named and BookRunActive(title) then return end

    local hash = BookPackHash(clean, title, page, first)
    if not hash then
        ns.state.offerMeta = nil
        if ns.UpdateUI then pcall(ns.UpdateUI) end
        return
    end

    local meta = {
        kind = "book",
        hash = hash,
        bookTitle = title,
        bookPage = page or 1,
    }
    ns.state.offerMeta = meta

    local auto = turned or (ns.db.books == true)
    if not auto then
        if ns.UpdateUI then pcall(ns.UpdateUI) end
        return
    end

    if named and BookRunActive(title, true) then meta.bookRun = true end
    ns.Enqueue(meta)

    if ns.db.bookPages and named then
        local _, list = FindBookByTitle(title, page, first)
        local books = EchoRUPacks and EchoRUPacks.Books
        if list and books then
            local p = page or 1
            local i, added = p + 1, 0
            while list[i] and books[list[i]] do
                ns.Enqueue({
                    kind = "book",
                    hash = list[i],
                    bookTitle = title,
                    bookPage = i,
                    bookRun = true,
                })
                i, added = i + 1, added + 1
            end
            if added > 0 then meta.bookRun = true end
        end
    end
end

local f = CreateFrame("Frame")
f:RegisterEvent("ITEM_TEXT_READY")
f:RegisterEvent("ITEM_TEXT_CLOSED")
f:SetScript("OnEvent", function(_, event)
    if event == "ITEM_TEXT_READY" then
        pcall(OnBookReady)
    elseif event == "ITEM_TEXT_CLOSED" then
        bookOpen, bookTurning = false, false
        if ns.state.offerMeta and ns.state.offerMeta.kind == "book" then
            ns.state.offerMeta = nil
            if ns.UpdateUI then pcall(ns.UpdateUI) end
        end
    end
end)
