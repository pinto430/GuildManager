-- Guild sales and requests, and the replies to them.
local _, ns = ...

local Market = {}
ns.Market = Market

local Store = ns.Store

local LISTING_DAYS = 14

-- Listing contents: ty "s" (for sale) or "w" (wanted), it item, pr price, n note.
Store.DefineKind("L", false, function(data)
    local item = ns.CleanItem(data.it)
    if not item or (data.ty ~= "s" and data.ty ~= "w") then return nil end
    return { ty = data.ty, it = item, pr = ns.CleanText(data.pr, 40), n = ns.CleanText(data.n, 200) }
end)

-- Reply contents: q quantity, n note.
Store.DefineKind("O", true, function(data)
    return { q = ns.CleanInteger(data.q, 1, 9999) or 1, n = ns.CleanText(data.n, 80) }
end)

-- Newest first.
function Market.List(listingType)
    local list = {}
    for _, listing in ipairs(Store.List("L")) do
        if listing.d.ty == listingType then table.insert(list, listing) end
    end
    table.sort(list, function(a, b)
        if a.r ~= b.r then return a.r > b.r end
        return a.id < b.id
    end)
    return list
end

-- Creates a listing, or updates our own. Either way it then lasts another two weeks.
function Market.Save(id, data)
    return Store.Put("L", id or Store.NewId(), nil, data, ns.Now() + LISTING_DAYS * ns.DAY)
end

function Market.Close(id)
    Store.Delete(id)
end

function Market.IsMine(listing)
    return listing.a == ns.me
end

function Market.Replies(listing)
    local list = Store.List("O", listing.id)
    table.sort(list, function(a, b) return a.a < b.a end)
    return list
end

function Market.MyReply(listing)
    local reply = Store.Get(listing.id .. ":" .. ns.me)
    return reply and not reply.x and reply or nil
end

function Market.Reply(listing, quantity, note)
    return Store.Put("O", listing.id .. ":" .. ns.me, listing.id, { q = quantity, n = note },
        ns.Now() + 30 * ns.DAY)
end

function Market.WithdrawReply(listing)
    Store.Delete(listing.id .. ":" .. ns.me)
end
