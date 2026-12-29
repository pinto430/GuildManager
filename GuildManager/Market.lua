-- The guild market: requests and items for sale, and who claimed them.
--
-- A claim reserves some of a listing, first come first served. Once everything is claimed
-- the listing is pending, until its owner marks the claims as done or releases them.
local _, ns = ...

local Market = {}
ns.Market = Market

local Store, Permissions = ns.Store, ns.Permissions

Market.MAX_PRICE = 999999 * 10000 + 9999 -- in copper

local LISTING_DAYS = 14
local MAX_RELEASED = 100

-- Listing contents: ty "s" (for sale) or "w" (wanted), it item with the quantity still
-- needed or offered, pr price of one in copper (0 for none), n note, g true for a guild request,
-- rx claims the owner has dealt with: [name] = revision of that claim.
Store.DefineKind("L", false, function(data)
    local item = ns.CleanItem(data.it)
    if not item or (data.ty ~= "s" and data.ty ~= "w") then return nil end
    local clean = {
        ty = data.ty, it = item, pr = ns.CleanInteger(data.pr, 0, Market.MAX_PRICE) or 0, n = ns.CleanText(data.n, 200),
        g = data.ty == "w" and data.g == true or nil, rx = {},
    }
    if type(data.rx) == "table" then
        local count = 0
        for name, revision in pairs(data.rx) do
            revision = ns.CleanInteger(revision, 0, 2 ^ 40)
            if type(name) == "string" and #name <= 80 and revision and count < MAX_RELEASED then
                clean.rx[name] = revision
                count = count + 1
            end
        end
    end
    return clean
end)

-- Claim contents: q quantity, n note, t when they joined the line.
Store.DefineKind("O", true, function(data)
    return {
        q = ns.CleanInteger(data.q, 1, 9999) or 1, n = ns.CleanText(data.n, 80),
        t = ns.CleanInteger(data.t, 0, 2 ^ 40),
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

function Market.IsMine(listing)
    return listing.a == ns.me
end

local function IsOpenClaim(listing, claim)
    return claim.r > ((listing.d.rx or {})[claim.a] or 0)
end

-- Open claims in order, as { claim, name, given }. given is how much is reserved for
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
        left = left - entry.given
    end
    return list, left
end

-- "open", "part" or "pending", then how much is claimed.
function Market.Status(listing)
    local _, left = Market.Claims(listing)
    local claimed = listing.d.it.q - left
    if left == 0 then return "pending", claimed end
    return claimed > 0 and "part" or "open", claimed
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
        local haystack = (listing.d.it.n .. " " .. listing.a .. " " .. listing.d.n):lower()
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
    data.rx = old and old.d.rx or {}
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
            local data = {}
            for key, value in pairs(listing.d) do data[key] = value end
            data.it = { i = item.i, n = item.n, q = left }
            data.rx = {}
            for other, revision in pairs(listing.d.rx or {}) do data.rx[other] = revision end
            data.rx[name] = entry.claim.r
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

-- Our own open claim, or nil.
function Market.MyClaim(listing)
    local claim = Store.Get(listing.id .. ":" .. ns.me)
    return claim and not claim.x and IsOpenClaim(listing, claim) and claim or nil
end

function Market.Claim(listing, quantity, note)
    -- Asking for more puts you at the back of the line.
    local old, joined = Market.MyClaim(listing), ns.Now()
    if old and quantity <= old.d.q then joined = old.d.t or old.r end
    return Store.Put("O", listing.id .. ":" .. ns.me, listing.id, { q = quantity, n = note, t = joined },
        ns.Now() + 30 * ns.DAY)
end

function Market.Withdraw(listing)
    Store.Delete(listing.id .. ":" .. ns.me)
end
