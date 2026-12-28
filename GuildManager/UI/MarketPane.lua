-- For sale and Requests tabs. Both work the same way with different wording.
local _, ns = ...

local UI, Market = ns.UI, ns.Market

local LIST_WIDTH = 330

local WORDING = {
    s = {
        create = "Sell something", new = "New sale", edit = "Edit sale", empty = "Nothing for sale.",
        by = "Sold by", price = "Price", priceHint = "For example: 5g each", reply = "I'll buy",
        replies = "Interested buyers", noReplies = "No buyers yet.",
    },
    w = {
        create = "Request something", new = "New request", edit = "Edit request", empty = "No open requests.",
        by = "Requested by", price = "Offering", priceHint = "For example: 5g each, or a favor",
        reply = "I can help", replies = "Offers to help", noReplies = "No offers yet.",
    },
}

local function CreateListingRow(pane)
    return function(row)
        UI.MakeSelectable(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(30, 30)
        row.icon:SetPoint("LEFT", 6, 0)
        row.name = UI.Label(row, "", "GameFontHighlight")
        row.name:SetPoint("TOPLEFT", 42, -6)
        row.name:SetPoint("TOPRIGHT", -8, -6)
        row.name:SetWordWrap(false)
        row.info = UI.Label(row, "", "GameFontDisableSmall")
        row.info:SetPoint("TOPLEFT", 42, -23)
        row.info:SetPoint("TOPRIGHT", -8, -23)
        row.info:SetWordWrap(false)
        row:SetScript("OnClick", function() pane:Select(row.item.id) end)
        row:SetScript("OnEnter", function() UI.ShowItemTooltip(row, row.item.d.it) end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
end

local function UpdateListingRow(pane)
    return function(row, listing)
        local item = listing.d.it
        row.selected:SetShown(listing.id == pane.selectedID)
        row.icon:SetTexture(UI.ItemIcon(item))
        row.name:SetText(("%s x%d"):format(UI.ItemName(item), item.q))
        local info = listing.a
        if listing.d.pr ~= "" then info = info .. "  -  " .. listing.d.pr end
        row.info:SetText(info)
    end
end

local function CreateReplyRow(row)
    row.whisper = UI.Button(row, "Whisper", 74, function()
        ChatFrameUtil.SendTell(row.item.a)
    end)
    row.whisper:SetPoint("RIGHT", -2, 0)
    row.text = UI.Label(row, "", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", 6, 0)
    row.text:SetPoint("RIGHT", row.whisper, "LEFT", -6, 0)
    row.text:SetWordWrap(false)
end

local function UpdateReplyRow(row, reply)
    local text = ("%s x%d"):format(reply.a, reply.d.q)
    if reply.d.n ~= "" then text = text .. "  |cff888888" .. reply.d.n .. "|r" end
    row.text:SetText(text)
    row.whisper:SetShown(reply.a ~= ns.me)
end

local function CreateDetail(parent, pane)
    local words = WORDING[pane.listingType]
    local detail = CreateFrame("Frame", nil, parent)

    local iconHolder = CreateFrame("Frame", nil, detail)
    iconHolder:SetSize(40, 40)
    iconHolder:SetPoint("TOPLEFT", 10, -10)
    iconHolder:EnableMouse(true)
    iconHolder:SetScript("OnEnter", function() UI.ShowItemTooltip(iconHolder, pane.listing.d.it) end)
    iconHolder:SetScript("OnLeave", GameTooltip_Hide)
    detail.icon = iconHolder:CreateTexture(nil, "ARTWORK")
    detail.icon:SetAllPoints()

    detail.name = UI.Label(detail, "", "GameFontNormalLarge")
    detail.name:SetPoint("TOPLEFT", 58, -12)
    detail.name:SetPoint("TOPRIGHT", -10, -12)
    detail.name:SetWordWrap(false)
    detail.author = UI.Label(detail, "", "GameFontHighlightSmall")
    detail.author:SetPoint("TOPLEFT", 58, -34)
    detail.price = UI.Label(detail, "", "GameFontHighlight")
    detail.price:SetPoint("TOPLEFT", 10, -60)
    detail.note = UI.Label(detail, "", "GameFontHighlightSmall")
    detail.note:SetPoint("TOPLEFT", 10, -80)
    detail.note:SetPoint("TOPRIGHT", -10, -80)
    detail.note:SetHeight(48)
    detail.note:SetJustifyV("TOP")

    detail.edit = UI.Button(detail, "Edit", 60, function() pane:Edit(pane.listing) end)
    detail.edit:SetPoint("TOPLEFT", 8, -130)
    detail.close = UI.Button(detail, "Close listing", 110, function()
        local id = pane.listing.id
        UI.Confirm("Close this listing for everyone?", "Close listing", function() Market.Close(id) end)
    end)
    detail.close:SetPoint("LEFT", detail.edit, "RIGHT", 4, 0)
    detail.whisper = UI.Button(detail, "Whisper", 90, function()
        ChatFrameUtil.SendTell(pane.listing.a)
    end)
    detail.whisper:SetPoint("TOPLEFT", 8, -130)

    local repliesLabel = UI.Label(detail, words.replies)
    repliesLabel:SetPoint("TOPLEFT", 10, -162)
    local body = CreateFrame("Frame", nil, detail, "InsetFrameTemplate")
    body:SetPoint("TOPLEFT", 6, -178)
    body:SetPoint("BOTTOMRIGHT", -6, 66)
    detail.replies = UI.List(body, 24, CreateReplyRow, UpdateReplyRow)
    detail.replies:SetPoint("TOPLEFT", 4, -4)
    detail.replies:SetPoint("BOTTOMRIGHT", -4, 4)

    local bar = CreateFrame("Frame", nil, detail)
    bar:SetPoint("BOTTOMLEFT", 6, 6)
    bar:SetPoint("BOTTOMRIGHT", -6, 6)
    bar:SetHeight(56)
    detail.bar = bar
    local quantityLabel = UI.Label(bar, "How many")
    quantityLabel:SetPoint("TOPLEFT", 4, -8)
    bar.quantity = UI.NumberBox(bar, 44, 4)
    bar.quantity:SetPoint("TOPLEFT", 72, -2)
    bar.note = UI.EditBox(bar, 260, "Note (optional)", 80)
    bar.note:SetPoint("LEFT", bar.quantity, "RIGHT", 14, 0)
    bar.send = UI.Button(bar, words.reply, 100, function()
        bar.note:ClearFocus()
        bar.quantity:ClearFocus()
        Market.Reply(pane.listing, bar.quantity:GetNumber(), bar.note:GetText())
    end)
    bar.send:SetPoint("BOTTOMLEFT", 4, 2)
    bar.withdraw = UI.Button(bar, "Remove reply", 110, function()
        Market.WithdrawReply(pane.listing)
    end)
    bar.withdraw:SetPoint("LEFT", bar.send, "RIGHT", 4, 0)

    -- Only when another listing is selected, so a refresh never overwrites typing.
    function detail:Load(listing)
        local reply = Market.MyReply(listing)
        bar.quantity:SetText(tostring(reply and reply.d.q or listing.d.it.q))
        bar.note:SetText(reply and reply.d.n or "")
    end

    function detail:Refresh(listing)
        local mine, item = Market.IsMine(listing), listing.d.it
        self.icon:SetTexture(UI.ItemIcon(item))
        self.name:SetText(("%s x%d"):format(UI.ItemName(item), item.q))
        self.author:SetText(("%s %s, updated %s"):format(words.by, listing.a, ns.FormatTime(listing.r)))
        self.price:SetText(listing.d.pr ~= "" and ("%s: %s"):format(words.price, listing.d.pr) or "")
        self.note:SetText(listing.d.n)
        self.edit:SetShown(mine)
        self.close:SetShown(mine)
        self.whisper:SetShown(not mine)
        self.replies:SetItems(Market.Replies(listing), words.noReplies)
        bar:SetShown(not mine)
        local reply = Market.MyReply(listing)
        bar.send:SetText(reply and "Update" or words.reply)
        bar.withdraw:SetShown(reply ~= nil)
    end
    return detail
end

local function CreateForm(parent, pane)
    local words = WORDING[pane.listingType]
    local form = CreateFrame("Frame", nil, parent)
    form.heading = UI.Label(form, "", "GameFontNormalLarge")
    form.heading:SetPoint("TOPLEFT", 10, -10)

    local function AddField(name, box, y)
        local label = UI.Label(form, name)
        label:SetPoint("TOPLEFT", 10, y - 6)
        box:SetPoint("TOPLEFT", 90, y)
        return box
    end
    form.itemBox = AddField("Item", UI.ItemBox(form, 300), -46)
    form.quantity = AddField("How many", UI.NumberBox(form, 50, 4), -78)
    form.price = AddField(words.price, UI.EditBox(form, 300, words.priceHint, 40), -110)
    form.note = AddField("Note", UI.EditBox(form, 300, "Optional", 200), -142)

    form.error = UI.Label(form, "", "GameFontRedSmall")
    form.error:SetPoint("TOPLEFT", 90, -204)
    local save = UI.Button(form, "Post", 90, function()
        local itemID, name = form.itemBox:GetItem()
        if not name then
            form.error:SetText("Choose an item first.")
            return
        end
        local listing = Market.Save(form.listingID, {
            ty = pane.listingType,
            it = { i = itemID, n = name, q = math.max(1, form.quantity:GetNumber()) },
            pr = form.price:GetText(),
            n = form.note:GetText(),
        })
        if not listing then
            form.error:SetText("The listing could not be saved.")
            return
        end
        form:Hide()
        pane:Select(listing.id)
    end)
    save:SetPoint("TOPLEFT", 84, -174)
    local back = UI.Button(form, "Back", 80, function()
        form:Hide()
        pane:Refresh()
    end)
    back:SetPoint("LEFT", save, "RIGHT", 6, 0)
    local expiry = UI.Label(form, "Listings close by themselves after 14 days. Editing one starts the 14 days again.",
        "GameFontDisableSmall")
    expiry:SetPoint("TOPLEFT", 90, -228)
    expiry:SetPoint("TOPRIGHT", -10, -228)

    -- item fills in a new listing; ignored when editing.
    function form:Open(listing, item)
        item = listing and listing.d.it or item
        self.listingID = listing and listing.id
        self.heading:SetText(listing and words.edit or words.new)
        self.itemBox:SetItem(item and item.i, item and item.n)
        self.quantity:SetText(tostring(item and item.q or 1))
        self.price:SetText(listing and listing.d.pr or "")
        self.note:SetText(listing and listing.d.n or "")
        self.error:SetText("")
        self:Show()
    end
    form:Hide()
    return form
end

-- listingType is "s" (for sale) or "w" (wanted).
function ns.CreateMarketPane(parent, listingType)
    local pane = CreateFrame("Frame", nil, parent)
    pane.listingType = listingType
    local words = WORDING[listingType]

    pane.list = UI.List(pane, 42, CreateListingRow(pane), UpdateListingRow(pane))
    pane.list:SetPoint("TOPLEFT", 4, -4)
    pane.list:SetPoint("BOTTOMLEFT", 4, 34)
    pane.list:SetWidth(LIST_WIDTH)
    local create = UI.Button(pane, words.create, 150, function() pane:Edit(nil) end)
    create:SetPoint("BOTTOMLEFT", 6, 8)

    local right = CreateFrame("Frame", nil, pane)
    right:SetPoint("TOPLEFT", LIST_WIDTH + 8, 0)
    right:SetPoint("BOTTOMRIGHT")
    pane.detail = CreateDetail(right, pane)
    pane.detail:SetAllPoints()
    pane.form = CreateForm(right, pane)
    pane.form:SetAllPoints()
    pane.hint = UI.Label(right, "Choose a listing on the left, or create one.", "GameFontDisable")
    pane.hint:SetPoint("CENTER")

    function pane:Select(listingID)
        self.selectedID = listingID
        self.form:Hide()
        local listing = ns.Store.Get(listingID)
        if listing then self.detail:Load(listing) end
        self:Refresh()
    end

    function pane:Edit(listing, item)
        self.form:Open(listing, item)
        self:Refresh()
    end

    function pane:Refresh()
        local listings = Market.List(self.listingType)
        self.listing = nil
        for _, listing in ipairs(listings) do
            if listing.id == self.selectedID then self.listing = listing end
        end
        local editing = self.form:IsShown()
        if not self.listing and listings[1] and not editing then
            self.listing = listings[1]
            self.selectedID = self.listing.id
            self.detail:Load(self.listing)
        end
        self.list:SetItems(listings, words.empty)
        self.detail:SetShown(not editing and self.listing ~= nil)
        self.hint:SetShown(not editing and not self.listing)
        if self.listing and not editing then
            self.detail:Refresh(self.listing)
        end
    end
    return pane
end
