-- The guild market: requests and items for sale, and who claimed them.
--
-- A claim reserves some of a listing, first come first served. Once everything is claimed
-- the listing is pending, until its owner marks the claims as done or releases them.
local _, ns = ...

local Market = {}
ns.Market = Market

local Store, Permissions = ns.Store, ns.Permissions

Market.MAX_PRICE = 999999 * 10000 + 9999 -- in copper

-- What a listing is for, in the order the Market shows them.
Market.PURPOSES = {
    { key = "raid", name = "Raid" },
    { key = "use", name = "Consumable" },
    { key = "gear", name = "Gear" },
    { key = "quest", name = "Quest" },
    { key = "craft", name = "Crafting" },
    { key = "other", name = "Other" },
}
local purposeNames = {}
for _, purpose in ipairs(Market.PURPOSES) do purposeNames[purpose.key] = purpose.name end

local Class = Enum.ItemClass
local PURPOSE_OF_CLASS = {
    [Class.Consumable] = "use", [Class.Projectile] = "use",
    [Class.Weapon] = "gear", [Class.Armor] = "gear", [Class.Container] = "gear", [Class.Quiver] = "gear",
    [Class.Questitem] = "quest",
    [Class.Tradegoods] = "craft", [Class.Reagent] = "craft", [Class.Recipe] = "craft",
}

local LISTING_DAYS = 14
local MAX_NAMES = 100 -- in rx and mx

-- A clean copy of { [player name] = number }.
local function CleanNames(names, highest)
    local clean, count = {}, 0
    for name, number in pairs(type(names) == "table" and names or {}) do
        number = ns.CleanInteger(number, 0, highest)
        if type(name) == "string" and #name <= 80 and number and count < MAX_NAMES then
            clean[name] = number
            count = count + 1
        end
    end
    return clean
end

-- Listing contents: ty "s" (for sale) or "w" (wanted), it item with the quantity still
-- needed or offered, pr price of one in copper (0 for none), n note, g true for a guild request,
-- u purpose (a key of PURPOSES, nil if the author's version doesn't know them), rx claims the
-- owner has dealt with: [name] = revision of that claim, mx how many a seller has mailed: [name] = quantity.
Store.DefineKind("L", false, function(data)
    local item = ns.CleanItem(data.it)
    if not item or (data.ty ~= "s" and data.ty ~= "w") then return nil end
    return {
        ty = data.ty, it = item, pr = ns.CleanInteger(data.pr, 0, Market.MAX_PRICE) or 0, n = ns.CleanText(data.n, 200),
        g = data.ty == "w" and data.g == true or nil,
        rx = CleanNames(data.rx, 2 ^ 40), mx = data.ty == "s" and CleanNames(data.mx, 9999) or nil,
        u = type(data.u) == "string" and #data.u <= 8 and data.u:match("^%l+$") or nil,
    }
end)

-- Claim contents: q quantity, n note, t when they joined the line, m how many they mailed.
Store.DefineKind("O", true, function(data)
    return {
        q = ns.CleanInteger(data.q, 1, 9999) or 1, n = ns.CleanText(data.n, 80),
        t = ns.CleanInteger(data.t, 0, 2 ^ 40), m = ns.CleanInteger(data.m, 1, 9999),
    }
end)

-- "5g 20s", or nil for no price.
function Market.MoneyText(copper)
    if type(copper) ~= "number" or copper <= 0 then return nil end
    local parts = {}
    local gold, silver = math.floor(copper / 10000), math.floor(copper / 100) % 100
    if gold > 0 then table.insert(parts, ("|cffffd700%dg|r"):format(gold)) end
    if silver > 0 then table.insert(parts, ("|cffc7c7cf%ds|r"):format(silver)) end
    if copper % 100 > 0 then table.insert(parts, ("|cffeda55f%dc|r"):format(copper % 100)) end
    return table.concat(parts, " ")
end

-- Guild requests are for everyone's benefit, such as flasks for a raid. From
-- someone without that permission it counts as a normal request.
function Market.IsGuildRequest(listing)
    return listing.d.g == true and Permissions.Can(listing.a, "guild")
end

-- Whether a listing's author may post it. Others are hidden.
function Market.IsAllowed(listing)
    return Market.IsGuildRequest(listing) or Permissions.Can(listing.a, listing.d.ty == "s" and "sell" or "request")
end

-- The likely purpose of an item, from its type in the game.
function Market.GuessPurpose(item)
    local itemID = ns.ItemID(item)
    local class = itemID and select(6, C_Item.GetItemInfoInstant("item:" .. itemID))
    return class and PURPOSE_OF_CLASS[class] or "other"
end

-- The key and name of what a listing is for.
function Market.Purpose(listing)
    local key = listing.d.u or Market.GuessPurpose(listing.d.it)
    if not purposeNames[key] then key = "other" end -- from a newer version
    return key, purposeNames[key]
end

function Market.IsMine(listing)
    return listing.a == ns.me
end

local function IsOpenClaim(listing, claim)
    return claim.r > ((listing.d.rx or {})[claim.a] or 0)
end

-- How much was mailed for a claim, whoever sends it.
local function Mailed(listing, claim)
    return listing.d.ty == "s" and (listing.d.mx or {})[claim.a] or listing.d.ty == "w" and claim.d.m or 0
end

-- Open claims in order, as { claim, name, given, mailed }. given is how much is reserved for
-- them; 0 means they are waiting in case someone drops out. Also returns what is left.
function Market.Claims(listing)
    local list, left = {}, listing.d.it.q
    for _, claim in ipairs(Store.List("O", listing.id)) do
        if IsOpenClaim(listing, claim) then
            table.insert(list, {
                claim = claim, name = claim.a, joined = math.min(claim.d.t or claim.r, claim.r),
            })
        end
    end
    table.sort(list, function(a, b)
        if a.joined ~= b.joined then return a.joined < b.joined end
        return a.name < b.name
    end)
    for _, entry in ipairs(list) do
        entry.given = math.min(left, entry.claim.d.q)
        entry.mailed = math.min(entry.given, Mailed(listing, entry.claim))
        left = left - entry.given
    end
    return list, left
end

-- "open", "part" or "pending", then how much is claimed, and how much of that is in the mail.
function Market.Status(listing)
    local claims, left = Market.Claims(listing)
    local claimed, mailed = listing.d.it.q - left, 0
    for _, entry in ipairs(claims) do mailed = mailed + entry.mailed end
    if left == 0 then return "pending", claimed, mailed end
    return claimed > 0 and "part" or "open", claimed, mailed
end

-- Which tab a listing belongs to: "g" guild requests, "w" requests, "s" for sale.
function Market.Section(listing)
    return Market.IsGuildRequest(listing) and "g" or listing.d.ty
end

-- Everything on the market that matches the search, as { g, w, s } lists. Pending
-- listings come last, then newest first.
function Market.Board(search)
    local text, board, status = (search or ""):lower(), { g = {}, w = {}, s = {} }, {}
    for _, listing in ipairs(Store.List("L")) do
        local _, purpose = Market.Purpose(listing)
        local haystack = table.concat({ listing.d.it.n, listing.a, listing.d.n, purpose }, " "):lower()
        if haystack:find(text, 1, true) and Market.IsAllowed(listing) then
            table.insert(board[Market.Section(listing)], listing)
            status[listing.id] = Market.Status(listing)
        end
    end
    for _, listings in pairs(board) do
        table.sort(listings, function(a, b)
            local first, second = status[a.id] == "pending", status[b.id] == "pending"
            if first ~= second then return second end
            if a.r ~= b.r then return a.r > b.r end
            return a.id < b.id
        end)
    end
    return board
end

-- Creates a listing, or updates our own. Either way it then lasts another two weeks.
-- Returns nil if our rank can't post it.
function Market.Save(id, data)
    local old = id and Store.Get(id)
    data.rx, data.mx = old and old.d.rx or {}, old and old.d.mx
    if not Market.IsAllowed({ a = ns.me, d = data }) then return nil end
    if data.g and not Permissions.Can(ns.me, "guild") then data.g = nil end
    return Store.Put("L", id or Store.NewId(), nil, data, ns.Now() + LISTING_DAYS * ns.DAY)
end

function Market.Close(id)
    Store.Delete(id)
end

-- Takes a claim off our own listing. isDone means the items changed hands, so that many
-- fewer are left; the listing closes when nothing is.
local function Resolve(listing, name, isDone)
    if not Market.IsMine(listing) then return end
    for _, entry in ipairs(Market.Claims(listing)) do
        if entry.name == name then
            local item = listing.d.it
            local left = item.q - (isDone and entry.given or 0)
            if left <= 0 then
                Store.Delete(listing.id)
                return
            end
            local data = ns.Copy(listing.d)
            data.it = { i = item.i, n = item.n, q = left }
            data.rx = ns.Copy(listing.d.rx or {})
            data.rx[name] = entry.claim.r
            if data.mx then
                data.mx = ns.Copy(data.mx)
                data.mx[name] = nil
            end
            Store.Put("L", listing.id, nil, data, listing.e)
            return
        end
    end
end

function Market.Complete(listing, name)
    Resolve(listing, name, true)
end

function Market.Release(listing, name)
    Resolve(listing, name, false)
end

-- Notes that we mailed some of our side of a listing. entry comes from Market.Claims.
function Market.MarkMailed(listing, entry, quantity)
    local mailed = entry.mailed + quantity
    if listing.d.ty == "s" then
        local data = ns.Copy(listing.d)
        data.mx = ns.Copy(data.mx or {})
        data.mx[entry.name] = mailed
        Store.Put("L", listing.id, nil, data, listing.e)
    else
        local data = ns.Copy(entry.claim.d)
        data.m = mailed
        Store.Put("O", entry.claim.id, listing.id, data, entry.claim.e)
    end
end

-- If this new version of a record says that something was mailed to us, returns the listing and how many.
function Market.NewMail(record, old)
    local listing = record.k == "L" and record or record.k == "O" and Store.GetLive(record.p) or nil
    if not listing then return nil end
    local isSale = listing.d.ty == "s"
    if isSale ~= (record.k == "L") or not isSale and not Market.IsMine(listing) then return nil end
    for _, entry in ipairs(Market.Claims(listing)) do
        if entry.name == (isSale and ns.me or record.a) then
            local before = old and not old.x and (isSale and (old.d.mx or {})[ns.me] or not isSale and old.d.m) or 0
            if entry.mailed > before then return listing, entry.mailed - before end
        end
    end
end

-- Our own open claim, or nil.
function Market.MyClaim(listing)
    local claim = Store.GetLive(listing.id .. ":" .. ns.me)
    return claim and IsOpenClaim(listing, claim) and claim or nil
end

function Market.Claim(listing, quantity, note)
    -- Asking for more puts you at the back of the line.
    local old, joined = Market.MyClaim(listing), ns.Now()
    if old and quantity <= old.d.q then joined = old.d.t or old.r end
    return Store.Put("O", listing.id .. ":" .. ns.me, listing.id,
        { q = quantity, n = note, t = joined, m = old and old.d.m },
        ns.Now() + 30 * ns.DAY)
end

function Market.Withdraw(listing)
    Store.Delete(listing.id .. ":" .. ns.me)
end
