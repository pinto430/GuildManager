-- Notices when we mail claimed items to the other side of a listing, so that it shows as in the mail.
--
-- The game only tells an addon about its own player's mail. So the sender's addon marks it: on the claim if we
-- are helping with a request, or on our listing if we are selling.
local _, ns = ...

local Market, Members = ns.Market, ns.Members

local sending -- { to, items = { { i, n, q } } } while the game handles a mail

-- Whether what was typed as recipient is this player, on any of their characters.
local function IsFor(recipient, name)
    for _, character in ipairs(Members.Characters(name)) do
        if character:lower() == recipient then return true end
    end
    return false
end

-- Takes up to most of an item out of what was mailed, and returns how many.
local function Take(items, item, most)
    local taken = 0
    for _, sent in ipairs(items) do
        if sent.i == ns.ItemID(item) or sent.n:lower() == item.n:lower() then
            local count = math.min(sent.q, most - taken)
            sent.q = sent.q - count
            taken = taken + count
        end
    end
    return taken
end

local function MarkSent(mail)
    if not ns.Store.IsOpen() then return end
    for _, listing in ipairs(ns.Store.List("L")) do
        local isSale = listing.d.ty == "s"
        if isSale == Market.IsMine(listing) and (isSale or IsFor(mail.to, listing.a)) then
            for _, entry in ipairs(Market.Claims(listing)) do
                if isSale and IsFor(mail.to, entry.name) or not isSale and entry.name == ns.me then
                    local count = Take(mail.items, listing.d.it, entry.given - entry.mailed)
                    if count > 0 then Market.MarkMailed(listing, entry, count) end
                end
            end
        end
    end
end

-- Runs right after the game's own function, while the items are still attached.
hooksecurefunc("SendMail", function(recipient)
    sending = nil
    if ns.AnySecret(recipient) or type(recipient) ~= "string" then return end
    local items = {}
    for slot = 1, ATTACHMENTS_MAX_SEND do
        local name, itemID, _, count = GetSendMailItem(slot)
        if not ns.AnySecret(name, itemID, count) and name and itemID then
            table.insert(items, { i = itemID, n = name, q = count or 1 })
        end
    end
    if items[1] then sending = { to = ns.NormalizeName(strtrim(recipient)):lower(), items = items } end
end)

local events = CreateFrame("Frame")
events:RegisterEvent("MAIL_SEND_SUCCESS")
events:RegisterEvent("MAIL_FAILED")
events:SetScript("OnEvent", function(_, event)
    local mail = sending
    sending = nil
    if mail and event == "MAIL_SEND_SUCCESS" then MarkSent(mail) end
end)
