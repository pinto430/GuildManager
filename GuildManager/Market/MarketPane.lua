-- Market tab: guild requests, requests and items for sale, each in a tab with their status
-- and grouped (see Groups.lua).
local _, ns = ...

local UI, Market, Permissions = ns.UI, ns.Market, ns.Permissions

local LIST_WIDTH = 400
local GROUP_HEIGHT, LISTING_HEIGHT = 26, 42

-- The tabs. key is the section, see Market.Section.
local VIEWS = {
    { key = "g", permission = "guild", name = "Guild requests", create = "New guild request",
        empty = "The guild needs nothing right now." },
    { key = "w", permission = "request", name = "Requests", create = "Request something", empty = "No open requests." },
    { key = "s", permission = "sell", name = "For sale", create = "Sell something", empty = "Nothing for sale." },
}
local viewIndex = {}
for index, view in ipairs(VIEWS) do viewIndex[view.key] = index end

local WORDING = {
    s = {
        new = "Sell something", edit = "Edit sale", by = "Sold by", price = "Price each",
        priceHint = "Leave empty to take offers.", claim = "I'll buy", claims = "Buyers", noClaims = "No buyers yet.",
    },
    w = {
        new = "New request", edit = "Edit request", by = "Requested by", price = "Paying each",
        priceHint = "Leave empty if you are not paying.", claim = "I can help", claims = "Who is helping",
        noClaims = "Nobody yet.",
    },
}

local function StatusText(listing)
    local status, claimed, mailed = Market.Status(listing)
    if mailed > 0 and mailed == listing.d.it.q then return ns.Orange("In the mail") end
    if mailed > 0 then return ns.Yellow(("%d of %d in mail"):format(mailed, listing.d.it.q)) end
    if status == "pending" then return ns.Orange("Pending") end
    if status == "part" then return ns.Yellow(("%d of %d claimed"):format(claimed, listing.d.it.q)) end
    return ns.Green("Open")
end

-- The list -------------------------------------------------------------------------------
--
-- A row is { group } for a heading, which opens and closes its listings, or { listing }.

local function CreateListingRow(pane)
    return function(row)
        UI.MakeSelectable(row)
        row.band = row:CreateTexture(nil, "BACKGROUND")
        row.band:SetAllPoints()
        row.band:SetColorTexture(1, 1, 1, 0.08)
        row.toggle = UI.Button(row, "", 22, function() pane:ToggleGroup(row.item.group.key) end)
        row.toggle:SetPoint("LEFT", 4, 0)
        row.title = UI.Label(row, "", "GameFontNormal")
        row.title:SetPoint("LEFT", 32, 0)
        row.count = UI.Label(row, "", "GameFontDisableSmall")
        row.count:SetPoint("RIGHT", -8, 0)
        row.icon = UI.RowIcon(row, 30, 6)
        row.status = UI.Label(row, "", "GameFontHighlightSmall")
        row.status:SetPoint("TOPRIGHT", -8, -7)
        row.name = UI.Line(row, "GameFontHighlight")
        row.name:SetPoint("TOPLEFT", 42, -6)
        row.name:SetPoint("TOPRIGHT", -112, -6)
        row.info = UI.Line(row, "GameFontDisableSmall")
        row.info:SetPoint("TOPLEFT", 42, -23)
        row.info:SetPoint("TOPRIGHT", -8, -23)
        row:SetScript("OnClick", function()
            if row.item.group then
                pane:ToggleGroup(row.item.group.key)
            else
                pane:Select(row.item.listing.id)
            end
        end)
        UI.ItemTooltip(row, function() return row.item.listing and row.item.listing.d.it end)
    end
end

local function UpdateListingRow(pane)
    return function(row, entry)
        local listing, group, grouping = entry.listing, entry.group, ns.db.marketGrouping
        for _, part in ipairs({ row.band, row.toggle, row.title, row.count }) do part:SetShown(group ~= nil) end
        for _, part in ipairs({ row.icon, row.status, row.name, row.info }) do part:SetShown(listing ~= nil) end
        row.selected:SetShown(listing ~= nil and listing.id == pane.selectedID)
        if group then
            row.toggle:SetText(pane:IsGroupOpen(group.key) and "-" or "+")
            local name = group.name
            if grouping == "player" then
                local record = ns.Members.Get(name)
                name = group.isOwn and "Yours" or UI.PlayerName(name, record and record.d.c)
            elseif group.isOwn then
                name = name .. ns.Green("  you have this")
            end
            row.title:SetText(name)
            row.count:SetText(ns.Count(#group.listings, "listing")
                .. (group.pending > 0 and (", %d pending"):format(group.pending) or ""))
            return
        end
        local item = listing.d.it
        row.icon:SetTexture(UI.ItemIcon(item))
        row.name:SetText(("%s x%d"):format(UI.ItemName(item), item.q))
        row.status:SetText(StatusText(listing))
        local parts = { Market.IsMine(listing) and "Yours" or listing.a }
        local price = Market.MoneyText(listing.d.pr)
        if price then table.insert(parts, price .. (item.q > 1 and " each" or "")) end
        local claim = Market.MyClaim(listing)
        if claim then table.insert(parts, ns.Yellow(("you claimed %d"):format(claim.d.q))) end
        if grouping == "craft" and listing.d.ty == "w" then table.insert(parts, Market.MakersText(listing)) end
        if listing.d.n ~= "" then table.insert(parts, listing.d.n) end
        row.info:SetText(table.concat(parts, "  -  "))
    end
end

-- The selected listing -------------------------------------------------------------------

local function CreateClaimRow(pane)
    return function(row)
        row.release = UI.Button(row, "Release", 66, function() Market.Release(pane.listing, row.item.name) end)
        row.release:SetPoint("RIGHT", -2, 0)
        row.done = UI.Button(row, "Done", 52, function() Market.Complete(pane.listing, row.item.name) end)
        row.done:SetPoint("RIGHT", row.release, "LEFT", -2, 0)
        row.whisper = UI.Button(row, "Whisper", 68, function() UI.Whisper(row.item.name) end)
        row.whisper:SetPoint("RIGHT", row.done, "LEFT", -2, 0)
        row.text = UI.Line(row, "GameFontHighlightSmall")
        row.text:SetPoint("TOPLEFT", 6, -5)
        row.text:SetPoint("TOPRIGHT", -196, -5)
        row.note = UI.Line(row, "GameFontDisableSmall")
        row.note:SetPoint("TOPLEFT", 6, -20)
        row.note:SetPoint("TOPRIGHT", -196, -20)
        UI.Tooltip(row, function()
            local note = row.item.claim.d.n
            if note == "" then return false end
            GameTooltip:SetText(row.item.name)
            GameTooltip:AddLine(note, 1, 1, 1, true)
        end)
    end
end

local function UpdateClaimRow(pane)
    return function(row, entry)
        local wanted, mine = entry.claim.d.q, Market.IsMine(pane.listing)
        local text = ("%s x%d"):format(entry.name, entry.given)
        if entry.given == 0 then
            text = entry.name .. ns.Grey((" next in line, x%d"):format(wanted))
        elseif entry.given < wanted then
            text = text .. ns.Grey((" of %d"):format(wanted))
        end
        if entry.mailed > 0 then
            text = text .. ns.Orange(entry.mailed < entry.given and (", %d in the mail"):format(entry.mailed)
                or ", in the mail")
        end
        row.text:SetText(text)
        row.note:SetText(entry.claim.d.n)
        row.release:SetShown(mine)
        row.done:SetShown(mine and entry.given > 0)
        row.whisper:SetShown(mine)
    end
end

local function CreateDetail(parent, pane)
    local detail = CreateFrame("Frame", nil, parent)

    local iconHolder = CreateFrame("Frame", nil, detail)
    iconHolder:SetSize(40, 40)
    iconHolder:SetPoint("TOPLEFT", 10, -10)
    iconHolder:EnableMouse(true)
    UI.ItemTooltip(iconHolder, function() return pane.listing.d.it end)
    detail.icon = iconHolder:CreateTexture(nil, "ARTWORK")
    detail.icon:SetAllPoints()

    detail.name = UI.Line(detail, "GameFontNormalLarge")
    detail.name:SetPoint("TOPLEFT", 58, -12)
    detail.name:SetPoint("TOPRIGHT", -10, -12)
    detail.author = UI.Label(detail, "", "GameFontHighlightSmall")
    detail.author:SetPoint("TOPLEFT", 58, -34)
    detail.status = UI.Label(detail, "", "GameFontHighlight")
    detail.status:SetPoint("TOPLEFT", 10, -58)
    detail.price = UI.Label(detail, "", "GameFontHighlight")
    detail.price:SetPoint("TOPLEFT", 10, -76)
    detail.note = UI.Label(detail, "", "GameFontHighlightSmall")
    detail.note:SetPoint("TOPLEFT", 10, -96)
    detail.note:SetPoint("TOPRIGHT", -10, -96)
    detail.note:SetHeight(48)
    detail.note:SetJustifyV("TOP")

    detail.edit = UI.Button(detail, "Edit", 60, function()
        pane:Edit(pane.listing.d.ty, pane.listing)
    end)
    detail.edit:SetPoint("TOPLEFT", 8, -146)
    detail.close = UI.Button(detail, "Close listing", 110, function()
        local id = pane.listing.id
        UI.Confirm("Close this listing for everyone?", "Close listing", function() Market.Close(id) end)
    end)
    detail.close:SetPoint("LEFT", detail.edit, "RIGHT", 4, 0)
    detail.whisper = UI.Button(detail, "Whisper", 90, function() UI.Whisper(pane.listing.a) end)
    detail.whisper:SetPoint("TOPLEFT", 8, -146)

    detail.claimsLabel = UI.Label(detail, "")
    detail.claimsLabel:SetPoint("TOPLEFT", 10, -178)
    local body = UI.Inset(detail, 194, 66)
    detail.claims = UI.List(body, 36, CreateClaimRow(pane), UpdateClaimRow(pane))
    detail.claims:SetPoint("TOPLEFT", 4, -4)
    detail.claims:SetPoint("BOTTOMRIGHT", -4, 4)
    detail.help = UI.Label(detail, "Done: the items changed hands. Release: the claim is dropped, and the items are "
        .. "free for others again.", "GameFontDisableSmall")
    detail.help:SetPoint("BOTTOMLEFT", 10, 24)
    detail.help:SetPoint("BOTTOMRIGHT", -10, 24)

    local bar = CreateFrame("Frame", nil, detail)
    bar:SetPoint("BOTTOMLEFT", 6, 6)
    bar:SetPoint("BOTTOMRIGHT", -6, 6)
    bar:SetHeight(56)
    detail.bar = bar
    local quantityLabel = UI.Label(bar, "How many")
    quantityLabel:SetPoint("TOPLEFT", 4, -8)
    bar.quantity = UI.NumberBox(bar, 44, 4)
    bar.quantity:SetPoint("TOPLEFT", 72, -2)
    bar.note = UI.EditBox(bar, 210, "Note (optional)", 80)
    bar.note:SetPoint("LEFT", bar.quantity, "RIGHT", 14, 0)
    bar.send = UI.Button(bar, "", 90, function()
        bar.note:ClearFocus()
        bar.quantity:ClearFocus()
        Market.Claim(pane.listing, math.max(1, bar.quantity:GetNumber()), bar.note:GetText())
    end)
    bar.send:SetPoint("BOTTOMLEFT", 4, 2)
    bar.withdraw = UI.Button(bar, "Remove claim", 104, function() Market.Withdraw(pane.listing) end)
    bar.withdraw:SetPoint("LEFT", bar.send, "RIGHT", 4, 0)
    bar.full = UI.Label(bar, "All claimed. You'd be next in line.", "GameFontDisableSmall")
    bar.full:SetPoint("LEFT", bar.send, "RIGHT", 8, 0)

    -- Only when another listing is selected, so a refresh never overwrites typing.
    function detail:Load(listing)
        local claim = Market.MyClaim(listing)
        local _, left = Market.Claims(listing)
        bar.quantity:SetText(tostring(claim and claim.d.q or left > 0 and left or listing.d.it.q))
        bar.note:SetText(claim and claim.d.n or "")
    end

    function detail:Refresh(listing)
        local words, mine, item = WORDING[listing.d.ty], Market.IsMine(listing), listing.d.it
        local claims, left = Market.Claims(listing)
        self.icon:SetTexture(UI.ItemIcon(item))
        self.name:SetText(("%s x%d"):format(UI.ItemName(item), item.q))
        self.author:SetText(("%s %s, updated %s"):format(
            Market.IsGuildRequest(listing) and "Guild request by" or words.by, listing.a, ns.FormatTime(listing.r)))
        self.status:SetText(("%s  -  %s"):format(StatusText(listing), (select(2, Market.Purpose(listing)))))
        local price = Market.MoneyText(listing.d.pr)
        if price and item.q > 1 then
            price = ("%s  |cff888888(all %d:|r %s|cff888888)|r"):format(
                price, item.q, Market.MoneyText(listing.d.pr * item.q))
        end
        self.price:SetText(price and ("%s: %s"):format(words.price, price) or "")
        self.note:SetText(listing.d.n)
        self.edit:SetShown(mine)
        self.close:SetShown(mine)
        self.whisper:SetShown(not mine)
        self.claimsLabel:SetText(words.claims)
        self.claims:SetItems(claims, words.noClaims)
        self.help:SetShown(mine and claims[1] ~= nil)
        bar:SetShown(not mine)
        local claim = Market.MyClaim(listing)
        bar.send:SetText(claim and "Update" or words.claim)
        bar.withdraw:SetShown(claim ~= nil)
        bar.full:SetShown(not claim and left == 0)
    end
    return detail
end

-- Creating and editing -------------------------------------------------------------------

local function CreateForm(parent, pane)
    local form = CreateFrame("Frame", nil, parent)
    form.heading = UI.Label(form, "", "GameFontNormalLarge")
    form.heading:SetPoint("TOPLEFT", 10, -10)

    local function AddField(name, box, y)
        local label = UI.Label(form, name)
        label:SetPoint("TOPLEFT", 10, y - 6)
        box:SetPoint("TOPLEFT", 90, y)
        return box, label
    end
    local itemLabel = UI.Label(form, "Item")
    itemLabel:SetPoint("TOPLEFT", 10, -58)
    form.itemBox = UI.ItemBox(form, 210)
    form.itemBox:SetPoint("TOPLEFT", 150, -44)
    form.itemBox.Instructions:SetText("Or type its name")
    form.slot = UI.ItemSlot(form, 48, form.itemBox)
    form.slot:SetPoint("TOPLEFT", 86, -40)
    local dropHint = UI.Label(form, "Drag an item into the square, or shift-click it.", "GameFontDisableSmall")
    dropHint:SetPoint("TOPLEFT", 146, -70)
    dropHint:SetPoint("TOPRIGHT", -8, -70)
    form.quantity = AddField("How many", UI.NumberBox(form, 50, 4), -102)
    form.purpose = AddField("Purpose", UI.Dropdown(form, 150, Market.PURPOSES, function()
        form.isPurposeChosen = true
    end), -134)
    -- Follows the item until the player picks one.
    form.itemBox.onItemChanged = function()
        if form.isPurposeChosen then return end
        local itemID, name = form.itemBox:GetItem()
        form.purpose:SetValue(Market.GuessPurpose({ i = itemID, n = name }))
    end
    form.price, form.priceLabel = AddField("", UI.MoneyBox(form), -166)
    form.priceHint = UI.Label(form, "", "GameFontDisableSmall")
    form.priceHint:SetPoint("TOPLEFT", 90, -190)
    form.note = AddField("Note", UI.EditBox(form, 270, "Optional", 200), -210)

    form.guild = CreateFrame("CheckButton", nil, form, "UICheckButtonTemplate")
    form.guild:SetSize(26, 26)
    form.guild:SetPoint("TOPLEFT", 84, -236)
    local guildLabel = UI.Label(form.guild, "Guild request, such as flasks for a raid", "GameFontHighlightSmall")
    guildLabel:SetPoint("LEFT", form.guild, "RIGHT", 4, 0)

    form.error = UI.Label(form, "", "GameFontRedSmall")
    form.error:SetPoint("TOPLEFT", 90, -300)
    local save = UI.Button(form, "Post", 90, function()
        local itemID, name = form.itemBox:GetItem()
        if not name then
            form.error:SetText("Choose an item first.")
            return
        end
        local listing = Market.Save(form.listingID, {
            ty = form.listingType,
            it = { i = itemID, n = name, q = math.max(1, form.quantity:GetNumber()) },
            pr = form.price:GetCopper(),
            n = form.note:GetText(),
            u = form.purpose.value,
            g = form.guild:IsShown() and form.guild:GetChecked() and true or nil,
        })
        if not listing then
            form.error:SetText("Your rank can't post this kind of listing.")
            return
        end
        form:Hide()
        if form.fromItems then
            pane.quests:Show() -- to request the next one
            pane:Refresh()
        else
            pane:Select(listing.id)
        end
    end)
    save:SetPoint("TOPLEFT", 84, -270)
    local back = UI.Button(form, "Back", 80, function()
        form:Hide()
        pane.quests:SetShown(form.fromItems)
        pane:Refresh()
    end)
    back:SetPoint("LEFT", save, "RIGHT", 6, 0)
    local expiry = UI.Label(form, "Listings close by themselves after 14 days. Editing one starts the 14 days again.",
        "GameFontDisableSmall")
    expiry:SetPoint("TOPLEFT", 90, -324)
    expiry:SetPoint("TOPRIGHT", -10, -324)

    -- preset fills in a new listing: { item, note, purpose, isGuild, fromItems }. With fromItems, the form
    -- goes back to the list of items for a quest or recipe.
    function form:Open(listingType, listing, preset)
        local words = WORDING[listingType]
        local item = listing and listing.d.it or preset and preset.item
        self.listingType = listingType
        self.fromItems = preset ~= nil and preset.fromItems == true
        self.listingID = listing and listing.id
        self.heading:SetText(listing and words.edit or words.new)
        self.priceLabel:SetText(words.price)
        self.priceHint:SetText(words.priceHint)
        local purpose = listing and listing.d.u or preset and preset.purpose
        self.isPurposeChosen = purpose ~= nil
        if purpose then self.purpose:SetValue(listing and Market.Purpose(listing) or purpose) end
        self.itemBox:SetItem(item and item.i, item and item.n)
        self.quantity:SetText(tostring(item and item.q or 1))
        self.price:SetCopper(listing and tonumber(listing.d.pr) or 0)
        self.note:SetText(listing and listing.d.n or preset and preset.note or "")
        self.guild:SetShown(listingType == "w" and Permissions.Can(ns.me, "guild"))
        self.guild:SetChecked(listing and listing.d.g == true or preset and preset.isGuild == true or false)
        self.error:SetText("")
        self:Show()
    end
    form:Hide()
    return form
end

function ns.CreateMarketPane(parent)
    local pane = CreateFrame("Frame", nil, parent)
    pane.closed = {} -- [tab .. group] = true if its listings are hidden

    local holder = CreateFrame("Frame", nil, pane)
    holder:SetPoint("TOPLEFT", 8, -4)
    holder:SetSize(LIST_WIDTH, 24)
    local names = {}
    for index, view in ipairs(VIEWS) do names[index] = view.name end
    local tabs = UI.Tabs(holder, names, "PanelTopTabButtonTemplate", function(index)
        pane.form:Hide()
        pane.quests:Hide()
        pane:ShowView(VIEWS[index].key)
    end)
    tabs[1]:SetPoint("BOTTOMLEFT")

    pane.search = UI.EditBox(pane, 180, "Search for an item or member", 60)
    pane.search:SetPoint("TOPLEFT", 14, -36)
    pane.search:HookScript("OnTextChanged", function() pane:Refresh() end)
    local clear = UI.Button(pane, "Clear", 60, function()
        pane.search:SetText("")
        pane.search:ClearFocus()
    end)
    clear:SetPoint("LEFT", pane.search, "RIGHT", 6, 0)
    pane.grouping = UI.Dropdown(pane, 130, Market.GROUPINGS, function(key)
        ns.db.marketGrouping = key
        pane:Refresh()
    end)
    pane.grouping:SetPoint("LEFT", clear, "RIGHT", 6, 0)
    pane.grouping:SetValue(ns.db.marketGrouping)

    pane.list = UI.List(pane, function(entry)
        return entry.group and GROUP_HEIGHT or LISTING_HEIGHT
    end, CreateListingRow(pane), UpdateListingRow(pane))
    pane.list:SetPoint("TOPLEFT", 4, -62)
    pane.list:SetPoint("BOTTOMLEFT", 4, 34)
    pane.list:SetWidth(LIST_WIDTH)
    pane.create = UI.Button(pane, "", 150, function()
        pane:Edit(pane.view == "s" and "s" or "w", nil, { isGuild = pane.view == "g" })
    end)
    pane.create:SetPoint("BOTTOMLEFT", 6, 8)
    pane.fromQuest = UI.Button(pane, "From a quest", 110, function()
        pane:OpenItems(nil)
    end)
    pane.fromQuest:SetPoint("LEFT", pane.create, "RIGHT", 4, 0)
    pane.noCreate = UI.Line(pane, "GameFontDisableSmall")
    pane.noCreate:SetPoint("BOTTOMLEFT", 10, 13)
    pane.noCreate:SetWidth(LIST_WIDTH - 20)

    local right = CreateFrame("Frame", nil, pane)
    right:SetPoint("TOPLEFT", LIST_WIDTH + 8, 0)
    right:SetPoint("BOTTOMRIGHT")
    pane.detail = CreateDetail(right, pane)
    pane.detail:SetAllPoints()
    pane.form = CreateForm(right, pane)
    pane.form:SetAllPoints()
    pane.quests = ns.CreateQuestView(right, function(project, item)
        pane:Edit("w", nil, { item = item, note = project.note, purpose = project.u, fromItems = true })
    end, function()
        pane.quests:Hide()
        pane:Refresh()
    end)
    pane.quests:SetAllPoints()

    function pane:ShowView(key)
        self.view = key
        PanelTemplates_SetTab(holder, viewIndex[key])
        self:Refresh()
    end

    -- A search shows everything it found.
    function pane:IsGroupOpen(key)
        return self.isSearching or not self.closed[self.view .. key]
    end

    function pane:ToggleGroup(key)
        if self.isSearching then return end
        self.closed[self.view .. key] = not self.closed[self.view .. key] or nil
        self:Refresh()
    end

    function pane:Select(listingID)
        self.selectedID = listingID
        self.form:Hide()
        self.quests:Hide()
        local listing = ns.Store.Get(listingID)
        if listing then
            self.detail:Load(listing)
            self.closed[Market.Section(listing) .. Market.GroupKey(listing, ns.db.marketGrouping)] = nil
        end
        self:ShowView(listing and Market.Section(listing) or self.view)
    end

    -- listing is nil for a new one; see form:Open for preset.
    function pane:Edit(listingType, listing, preset)
        self.quests:Hide()
        self.form:Open(listingType, listing, preset)
        local isGuild = listing and Market.IsGuildRequest(listing) or preset and preset.isGuild
        self:ShowView(isGuild and "g" or listingType)
    end

    -- Lists the items our quests need, or only one quest, or those for a recipe { id, name }.
    function pane:OpenItems(recipe, questID)
        self.form:Hide()
        self.quests:Open(recipe, questID)
        self:ShowView("w")
    end

    function pane:Refresh()
        local search = ns.CleanText(self.search:GetText(), 60)
        local board = Market.Board(search)
        self.isSearching = search ~= ""
        if not self.view then
            -- Start on the first tab that has something.
            self.view = board.g[1] and "g" or board.w[1] and "w" or board.s[1] and "s" or "g"
            PanelTemplates_SetTab(holder, viewIndex[self.view])
        end
        for index, view in ipairs(VIEWS) do
            local count = #board[view.key]
            tabs[index]:SetText(count > 0 and ("%s (%d)"):format(view.name, count) or view.name)
            PanelTemplates_TabResize(tabs[index], 0)
        end
        local view, listings = VIEWS[viewIndex[self.view]], board[self.view]
        self.listing = nil
        for _, listing in ipairs(listings) do
            if listing.id == self.selectedID then self.listing = listing end
        end
        local rows, first = {}, nil
        for _, group in ipairs(Market.Groups(listings, ns.db.marketGrouping)) do
            table.insert(rows, { group = group })
            for _, listing in ipairs(self:IsGroupOpen(group.key) and group.listings or {}) do
                table.insert(rows, { listing = listing })
                first = first or listing
            end
        end
        local editing = self.form:IsShown() or self.quests:IsShown()
        if not self.listing and first and not editing then
            self.listing = first
            self.selectedID = self.listing.id
            self.detail:Load(self.listing)
        end
        self.list:SetItems(rows, search ~= "" and "Nothing found in this tab." or view.empty)
        local canCreate = Permissions.Can(ns.me, view.permission)
        self.create:SetText(view.create)
        self.create:SetShown(canCreate)
        self.fromQuest:SetShown(canCreate and self.view == "w")
        self.noCreate:SetShown(not canCreate)
        self.noCreate:SetText("Your rank can't post here. Allowed: " .. Permissions.Describe(view.permission))
        if self.quests:IsShown() then self.quests:Refresh() end
        self.detail:SetShown(not editing and self.listing ~= nil)
        if self.listing and not editing then self.detail:Refresh(self.listing) end
    end
    return pane
end
