-- Raids tab: the list of raids, and the roster and required items of the selected one.
local _, ns = ...

local UI, Raids, Profiles, Permissions, Members = ns.UI, ns.Raids, ns.Profiles, ns.Permissions, ns.Members
local Lockouts = ns.Lockouts

local LIST_WIDTH = 270
local ROSTER, ITEMS = 1, 2
local LIST, CALENDAR, HISTORY, LOGGING = 1, 2, 3, 4
local PLACE_HEADINGS = { going = "Going", standby = "Standby", maybe = "Maybe", no = "Can't come" }

local function CreateRaidRow(pane)
    return function(row)
        UI.MakeSelectable(row)
        row.title = UI.Label(row, "", "GameFontNormal")
        row.title:SetPoint("TOPLEFT", 8, -5)
        row.title:SetPoint("TOPRIGHT", -8, -5)
        row.title:SetWordWrap(false)
        row.time = UI.Label(row, "", "GameFontHighlightSmall")
        row.time:SetPoint("TOPLEFT", 8, -21)
        row.mine = UI.Label(row, "", "GameFontHighlightSmall")
        row.mine:SetPoint("TOPRIGHT", -8, -21)
        row.open = UI.Label(row, "", "GameFontDisableSmall")
        row.open:SetPoint("TOPLEFT", 8, -35)
        row:SetScript("OnClick", function() pane:Select(row.item.id) end)
    end
end

local function UpdateRaidRow(pane)
    return function(row, raid)
        row.selected:SetShown(raid.id == pane.selectedID)
        row.title:SetText(raid.d.t)
        local server = ns.FormatServerTime(raid.d.s)
        row.time:SetText(ns.FormatTime(raid.d.s) .. (server and (" |cff888888(%s server)|r"):format(server) or ""))
        row.open:SetText(Raids.OpenText(raid))
        row.mine:SetText(Raids.MyPlaceText(raid))
    end
end

local function CreateRosterRow(pane)
    return function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(18, 18)
        row.icon:SetPoint("LEFT", 4, 0)
        row.name = UI.Label(row, "", "GameFontHighlightSmall")
        -- The role they could switch to with their dual spec.
        row.other = row:CreateTexture(nil, "ARTWORK")
        row.other:SetSize(12, 12)
        row.other:SetPoint("LEFT", row.icon, "RIGHT", 2, 0)
        row.other:SetAlpha(0.7)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 20, 0)
        row.name:SetWidth(120)
        row.name:SetWordWrap(false)
        row.status = UI.Label(row, "", "GameFontHighlightSmall")
        row.status:SetPoint("LEFT", row.name, "RIGHT", 4, 0)
        row.status:SetWidth(86)
        row.status:SetWordWrap(false)

        local function TogglePick(pick)
            return function()
                local entry = row.item
                Raids.SetPick(pane.raid, entry.name, entry.pick ~= pick and pick or nil)
            end
        end
        row.standby = UI.Button(row, "Standby", 66, TogglePick("b"))
        row.standby:SetPoint("RIGHT", -2, 0)
        row.confirm = UI.Button(row, "Confirm", 64, TogglePick("c"))
        row.confirm:SetPoint("RIGHT", row.standby, "LEFT", -2, 0)

        row.note = UI.Label(row, "", "GameFontDisableSmall")
        row.note:SetPoint("LEFT", row.status, "RIGHT", 4, 0)
        row.note:SetWordWrap(false)
        row:SetScript("OnEnter", function()
            local entry = row.item
            if entry.heading then return end
            local signup = entry.signup.d
            local spec, other = Members.SpecsFor(entry.name, signup.ro)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:SetText(entry.name)
            GameTooltip:AddLine(("%s: %s"):format(Raids.Role(signup.ro).name,
                spec and Profiles.ShortName(spec) or "no spec shared for this role"), 1, 1, 1)
            if other then
                GameTooltip:AddLine(("Can switch to %s: %s"):format(Raids.Role(other.role).name:lower(),
                    Profiles.ShortName(other)), 1, 1, 1)
            end
            for _, item in ipairs(signup.b or {}) do
                GameTooltip:AddLine(("Brings %s x%d"):format(UI.ItemName(item), item.q), 1, 1, 1)
            end
            if Members.RecordsLog(entry.name) then GameTooltip:AddLine("Records the combat log", 1, 1, 1) end
            if entry.problem then GameTooltip:AddLine(entry.problem, 1, 0.5, 0.25, true) end
            if entry.others then
                GameTooltip:AddLine("Same player, also signed up: " .. table.concat(entry.others, ", "),
                    1, 0.5, 0.25, true)
            end
            if signup.n ~= "" then GameTooltip:AddLine(signup.n, 1, 0.82, 0, true) end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
end

local function DescribeStatus(entry)
    if entry.place == "no" then return "|cff888888Can't come|r" end
    if entry.outdated then return "|cffffd100Time changed|r" end
    if entry.place == "standby" then return ("|cffff8040Standby #%d|r"):format(entry.queue) end
    if entry.place == "maybe" then return "|cffffd100Maybe|r" end
    return entry.pick == "c" and "|cff40ff40Confirmed|r" or "Signed up"
end

-- The roster with a heading above each group.
local function WithHeadings(roster)
    local counts, rows, last = {}, {}, nil
    for _, entry in ipairs(roster) do
        counts[entry.place] = (counts[entry.place] or 0) + 1
    end
    for _, entry in ipairs(roster) do
        if entry.place ~= last then
            last = entry.place
            table.insert(rows, { heading = ("%s (%d)"):format(PLACE_HEADINGS[last], counts[last]) })
        end
        table.insert(rows, entry)
    end
    return rows
end

local function UpdateRosterRow(pane)
    return function(row, entry)
        row.icon:SetShown(not entry.heading)
        if entry.heading then
            row.other:Hide()
            row.name:SetText("|cffffd100" .. entry.heading .. "|r")
            row.status:SetText("")
            row.note:SetText("")
            row.confirm:Hide()
            row.standby:Hide()
            return
        end
        local signup = entry.signup.d
        row.icon:SetAtlas(Raids.Role(signup.ro).atlas)
        local _, other = Members.SpecsFor(entry.name, signup.ro)
        row.other:SetShown(other ~= nil)
        if other then row.other:SetAtlas(Raids.Role(other.role).atlas) end
        row.name:SetText((entry.needsLook and "|cffff8040!|r " or "") .. UI.PlayerName(entry.name, signup.c))
        row.status:SetText(DescribeStatus(entry))
        row.note:SetText(signup.n)
        local canPick = Raids.IsMine(pane.raid) and (entry.place == "going" or entry.place == "standby")
        row.confirm:SetShown(canPick)
        row.standby:SetShown(canPick and (entry.place == "going" or entry.pick == "b"))
        row.confirm:SetText(entry.pick == "c" and "Undo" or "Confirm")
        row.standby:SetText(entry.pick == "b" and "Undo" or "Standby")
        row.note:SetPoint("RIGHT", canPick and row.confirm or row, canPick and "LEFT" or "RIGHT", -4, 0)
    end
end

-- What we bring: from our sign-up, or chosen beforehand and sent with it.
local function MyItems(pane)
    local signup = Raids.CanCommit(pane.raid)
    if signup then return signup.d.b end
    return pane.draft
end

local function SetAmount(pane, item, quantity)
    if Raids.CanCommit(pane.raid) then
        Raids.Commit(pane.raid, item, quantity)
    else
        pane.draft = Raids.WithAmount(pane.draft, item, quantity)
        pane:Refresh()
    end
end

local function ShowNeedTooltip(row)
    local item = row.item
    if item.heading then return end
    if UI.ItemID(item) then
        UI.ShowItemTooltip(row, item)
    else
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:SetText(item.n)
    end
    local commitments = row.commitments
    if commitments and commitments.people[1] then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Brought by")
        for _, person in ipairs(commitments.people) do
            local entry = person.entry
            GameTooltip:AddLine(UI.PlayerName(entry.name, entry.signup.d.c)
                .. (commitments.isShared and " x" .. person.quantity or "")
                .. (entry.place ~= "going" and (" |cff888888(%s)|r"):format(PLACE_HEADINGS[entry.place]) or ""),
                1, 1, 1)
        end
    end
    if commitments and commitments.missing[1] then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Not confirmed yet")
        GameTooltip:AddLine(table.concat(commitments.missing, ", "), 1, 1, 1, true)
    end
    GameTooltip:Show()
end

local function CreateNeedRow(pane)
    return function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(26, 26)
        row.icon:SetPoint("LEFT", 6, 0)
        -- The leader asks on behalf of the raid, everyone else for themselves.
        row.request = UI.Button(row, "Ask guild", 76, function()
            local item, raid = row.item, pane.raid
            ns.OpenRequestForm({
                item = { i = item.i, n = item.n, q = math.max(1, row.missing) },
                note = "For " .. raid.d.t, isGuild = Raids.IsMine(raid) and Permissions.Can(ns.me, "guild"),
            })
        end)
        row.request:SetPoint("RIGHT", -4, 0)
        row.commit = UI.Button(row, "", 84, function()
            local item, raid = row.item, pane.raid
            local mine = Raids.Amount(MyItems(pane), item)
            if mine > 0 then
                SetAmount(pane, item, 0)
            elseif item.f ~= Profiles.SHARED or item.q == 1 then
                SetAmount(pane, item, item.q)
            else
                UI.AskNumber(("How many %s will you bring? Still needed: %d."):format(item.n, row.missing),
                    function(number)
                        if pane.raid and pane.raid.id == raid.id then SetAmount(pane, item, number) end
                    end)
            end
        end)
        row.commit:SetPoint("RIGHT", row.request, "LEFT", -4, 0)
        row.name = UI.Label(row, "", "GameFontHighlight")
        row.name:SetPoint("TOPLEFT", 40, -5)
        row.name:SetPoint("TOPRIGHT", -174, -5)
        row.name:SetWordWrap(false)
        row.have = UI.Label(row, "", "GameFontHighlightSmall")
        row.have:SetPoint("TOPLEFT", 40, -22)
        row.have:SetPoint("TOPRIGHT", -174, -22)
        row.have:SetWordWrap(false)
        row:SetScript("OnEnter", ShowNeedTooltip)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
end

-- "2 of 5 committed", in green when complete.
local function CommitText(commitments, mine)
    local text = ("%s%d of %d%s|r"):format(commitments.done >= commitments.needed and "|cff40ff40" or "|cffffd100",
        commitments.done, commitments.needed, commitments.isShared and " committed" or " players bring theirs")
    if commitments.isShared and mine > 0 then text = text .. (", you bring %d"):format(mine) end
    return text
end

local function UpdateNeedRow(pane)
    return function(row, item)
        -- Section headings share the list with items.
        row.icon:SetShown(not item.heading)
        row.commitments = nil
        if item.heading then
            row.name:SetText("|cffffd100" .. item.heading .. "|r")
            row.have:SetText(item.note or "")
            row.request:Hide()
            row.commit:Hide()
            return
        end
        row.icon:SetTexture(UI.ItemIcon(item))
        row.name:SetText(("%s x%d"):format(UI.ItemName(item), item.q))
        local itemID = UI.ItemID(item)
        local count = itemID and C_Item.GetItemCount(itemID, true)
        local text
        if item.f == Profiles.SHARED then
            text = count and ("You have %d"):format(count)
        elseif count then
            text = ("%sYou have %d / %d|r"):format(count >= item.q and "|cff40ff40" or "|cffff4040", count, item.q)
        else
            text = "|cff888888Check yourself|r" -- typed by hand, so there's no item to count
        end
        row.missing = math.max(0, item.q - (count or 0))
        row.commit:SetShown(not item.isRecommended)
        if not item.isRecommended then
            local mine = Raids.Amount(MyItems(pane), item)
            row.commitments = Raids.Commitments(pane.roster, item)
            text = (text and text .. "   " or "") .. CommitText(row.commitments, mine)
            if row.commitments.isShared then
                row.missing = math.max(0, row.commitments.needed - row.commitments.done)
            end
            row.commit:SetText(mine > 0 and "Undo" or "I'll bring it")
        end
        row.have:SetText(text)
        local canAsk = Permissions.Can(ns.me, "request")
            or Raids.IsMine(pane.raid) and Permissions.Can(ns.me, "guild")
        row.request:SetShown(canAsk and (row.missing > 0 or Raids.IsMine(pane.raid)))
    end
end

-- Who of those coming records the combat log. Only known beforehand: inside a raid the game
-- blocks addon messages.
local function LogText(roster)
    local names = {}
    for _, entry in ipairs(roster) do
        if entry.place == "going" and Members.RecordsLog(entry.name) then table.insert(names, entry.name) end
    end
    if not names[1] then return "Nobody records the log" end
    return "Log: " .. names[1] .. (names[2] and (" +%d"):format(#names - 1) or "")
end

-- Specs grouped by class, with the player's own class first.
local function SpecOptions()
    local options = {}
    local function AddClass(class)
        table.insert(options, { title = class.name })
        for _, spec in ipairs(Profiles.SPECS) do
            if spec.class == class.key then table.insert(options, { key = spec.key, name = spec.name }) end
        end
    end
    for _, class in ipairs(Profiles.CLASSES) do
        if class.key == ns.myClass then AddClass(class) end
    end
    for _, class in ipairs(Profiles.CLASSES) do
        if class.key ~= ns.myClass then AddClass(class) end
    end
    return options
end

-- What a spec should bring: the leader's required items, then the class list.
local function ItemsFor(pane, spec)
    local raid, rows = pane.raid, {}
    local function AddSection(title, note, isShared)
        local isEmpty = true
        for _, item in ipairs(raid.d.c) do
            if (item.f == Profiles.SHARED) == isShared and Profiles.AppliesTo(item, spec) then
                if isEmpty then table.insert(rows, { heading = title, note = note }) end
                isEmpty = false
                table.insert(rows, item)
            end
        end
    end
    local when = Raids.CanCommit(raid) and "" or " Your choices are sent when you sign up."
    AddSection("Bring your own", "Each player needs these." .. when, false)
    AddSection("For the whole raid", "Anyone can bring some of these." .. when, true)
    local profile = Profiles.Raid(raid.d.pf)
    if profile then
        table.insert(rows, { heading = "Recommended for " .. spec.name, note = "Not required." })
        for _, item in ipairs(ns.RaidProfiles.Recommended(profile.key, spec.key)) do
            item.isRecommended = true
            table.insert(rows, item)
        end
    end
    return rows
end

local function CreateSignupBar(detail, pane)
    local bar = CreateFrame("Frame", nil, detail)
    bar:SetHeight(56)
    local roles = {}
    for _, role in ipairs(Raids.ROLES) do
        table.insert(roles, { key = role.key, name = role.name })
    end
    bar.role = UI.Dropdown(bar, 100, roles, function()
        if pane.raid then pane.detail:RefreshPlace(pane.raid) end
    end)
    bar.role:SetPoint("TOPLEFT", 6, -2)
    bar.note = UI.EditBox(bar, 340, "Note for the leader (optional)", 80)
    bar.note:SetPoint("LEFT", bar.role, "RIGHT", 18, 0)

    local function Answer(status)
        return function()
            bar.note:ClearFocus()
            local raid, role, note = pane.raid, bar.role.value, bar.note:GetText()
            local brings = not Raids.CanCommit(raid) and pane.draft or nil
            local function Send() Raids.SignUp(raid, role, status, note, brings) end
            local problem = status ~= "n" and Lockouts.Problem(ns.me, raid)
            if not problem then return Send() end
            UI.Confirm(problem .. " You can only join if it continues the same run. Answer anyway?", "Answer", Send)
        end
    end
    bar.yes = UI.Button(bar, "Sign up", 80, Answer("y"))
    bar.yes:SetPoint("BOTTOMLEFT", 6, 2)
    bar.standby = UI.Button(bar, "Standby only", 96, Answer("s"))
    bar.standby:SetPoint("LEFT", bar.yes, "RIGHT", 4, 0)
    bar.maybe = UI.Button(bar, "Maybe", 66, Answer("m"))
    bar.maybe:SetPoint("LEFT", bar.standby, "RIGHT", 4, 0)
    bar.no = UI.Button(bar, "Can't come", 90, Answer("n"))
    bar.no:SetPoint("LEFT", bar.maybe, "RIGHT", 4, 0)
    bar.withdraw = UI.Button(bar, "Remove answer", 110, function()
        Raids.Withdraw(pane.raid)
    end)
    bar.withdraw:SetPoint("LEFT", bar.no, "RIGHT", 4, 0)

    -- Only when another raid is selected, so a refresh never overwrites typing.
    function bar:Load(raid)
        pane.draft = nil
        local signup = Raids.MySignup(raid)
        self.role:SetValue(signup and signup.d.ro or Profiles.MySpec().role)
        self.note:SetText(signup and signup.d.n or "")
    end
    return bar
end

local function CreateDetail(parent, pane)
    local detail = CreateFrame("Frame", nil, parent)

    detail.title = UI.Label(detail, "", "GameFontNormalLarge")
    detail.title:SetPoint("TOPLEFT", 10, -10)
    detail.title:SetPoint("TOPRIGHT", -10, -10)
    detail.title:SetWordWrap(false)
    detail.time = UI.Label(detail, "", "GameFontHighlight")
    detail.time:SetPoint("TOPLEFT", 10, -32)
    detail.leader = UI.Label(detail, "", "GameFontDisableSmall")
    detail.leader:SetPoint("LEFT", detail.time, "RIGHT", 8, 0)
    detail.leader:SetPoint("RIGHT", detail, "RIGHT", -10, 0)
    detail.leader:SetWordWrap(false)
    detail.slots = UI.Label(detail, "", "GameFontHighlight")
    detail.slots:SetPoint("TOPLEFT", 10, -52)
    detail.log = UI.Label(detail, "", "GameFontDisableSmall")
    detail.log:SetPoint("TOPRIGHT", -10, -54)
    detail.notes = UI.Label(detail, "", "GameFontHighlightSmall")
    detail.notes:SetPoint("TOPLEFT", 10, -72)
    detail.notes:SetPoint("TOPRIGHT", -10, -72)
    detail.notes:SetHeight(36)
    detail.notes:SetJustifyV("TOP")

    -- Leader buttons
    detail.edit = UI.Button(detail, "Edit", 60, function() pane:Edit(pane.raid) end)
    detail.edit:SetPoint("TOPLEFT", 8, -110)
    detail.invite = UI.Button(detail, "Invite roster", 100, function() Raids.InviteRoster(pane.raid) end)
    detail.invite:SetPoint("LEFT", detail.edit, "RIGHT", 4, 0)
    detail.cancel = UI.Button(detail, "Cancel raid", 100, function()
        local id, title = pane.raid.id, pane.raid.d.t
        UI.Confirm(("Cancel %s for everyone?"):format(title), "Cancel raid", function() Raids.Cancel(id) end)
    end)
    detail.cancel:SetPoint("LEFT", detail.invite, "RIGHT", 4, 0)
    detail.whisper = UI.Button(detail, "Whisper leader", 120, function()
        ChatFrameUtil.SendTell(pane.raid.a)
    end)
    detail.whisper:SetPoint("TOPLEFT", 8, -110)

    detail.place = UI.Label(detail, "", "GameFontHighlightSmall")
    detail.place:SetPoint("TOPLEFT", 284, -114)
    detail.place:SetPoint("TOPRIGHT", -10, -114)

    -- Roster and Required items panes
    local body = CreateFrame("Frame", nil, detail, "InsetFrameTemplate")
    body:SetPoint("TOPLEFT", 6, -166)
    body:SetPoint("BOTTOMRIGHT", -6, 66)
    detail.tabHolder = CreateFrame("Frame", nil, detail)
    detail.tabHolder:SetSize(300, 24)
    detail.tabHolder:SetPoint("BOTTOMLEFT", body, "TOPLEFT", 6, 0)
    detail.view = ROSTER
    local tabs = UI.Tabs(detail.tabHolder, { "Roster", "Required items" }, "PanelTopTabButtonTemplate",
        function(index)
            detail.view = index
            detail:ShowView()
        end)
    tabs[1]:SetPoint("BOTTOMLEFT")
    detail.itemsTab = tabs[ITEMS]

    detail.roster = UI.List(body, 24, CreateRosterRow(pane), UpdateRosterRow(pane))
    detail.roster:SetPoint("TOPLEFT", 4, -4)
    detail.roster:SetPoint("BOTTOMRIGHT", -4, 4)
    detail.items = UI.List(body, 38, CreateNeedRow(pane), UpdateNeedRow(pane))
    detail.items:SetAllPoints(detail.roster)
    detail.spec = UI.Dropdown(detail, 170, SpecOptions(), function(key)
        Profiles.RememberSpec(key)
        detail:RefreshItems()
    end)
    detail.spec:SetPoint("BOTTOMRIGHT", body, "TOPRIGHT", -2, 2)

    function detail:RefreshItems()
        self.items:SetItems(ItemsFor(pane, Profiles.Spec(self.spec.value)), "Nothing is required for this raid.")
    end

    -- Only when another raid is selected, or our own role changes.
    function detail:LoadSpec(raid)
        local signup = Raids.MySignup(raid)
        self.specRole = signup and signup.d.ro
        self.spec:SetValue(Profiles.MySpec(self.specRole).key)
    end

    detail.signup = CreateSignupBar(detail, pane)
    detail.signup:SetPoint("BOTTOMLEFT", 6, 6)
    detail.signup:SetPoint("BOTTOMRIGHT", -6, 6)

    function detail:ShowView()
        self.roster:SetShown(self.view == ROSTER)
        self.items:SetShown(self.view == ITEMS)
        self.spec:SetShown(self.view == ITEMS)
    end

    -- Our own place, or a warning that the chosen role is full.
    function detail:RefreshPlace(raid)
        local entry, text = Raids.MyPlace(raid), ""
        if entry and entry.place == "standby" then
            text = ("|cffff8040You are standby #%d (%s).|r"):format(entry.queue, Raids.Role(entry.signup.d.ro).name)
        elseif entry and entry.place == "going" then
            local open = Raids.Uncommitted(raid)
            text = "|cff40ff40You have a spot.|r" .. (open > 0
                and (" |cffffd100%d item%s to confirm.|r"):format(open, open == 1 and "" or "s") or "")
        elseif not entry then
            local role = self.signup.role.value
            local slots = Raids.Slots(raid)
            if slots[role].wanted > 0 and slots[role].open == 0 then
                local _, other = Members.SpecsFor(ns.me, role)
                text = Raids.Role(role).name .. " is full. " .. (other and slots[other.role].open > 0
                    and ("Your %s spec would get a spot."):format(Profiles.ShortName(other))
                    or "Sign up to join the standby line.")
            end
        end
        local others, marked = Raids.OthersComing(pane.roster, ns.me), 0
        for _, answer in ipairs(pane.roster) do
            if answer.needsLook then marked = marked + 1 end
        end
        local problem = not (entry and entry.place == "no") and Lockouts.Problem(ns.me, raid)
        if problem then
            text = "|cffff8040" .. problem .. "|r" -- there's no room for both
        elseif others[1] then
            text = ("%s |cffff8040Also signed up: %s.|r"):format(text, table.concat(others, ", "))
        elseif marked > 0 and Raids.IsMine(raid) then
            text = ("%s |cffff8040! marks %d to check: point at the name.|r"):format(text, marked)
        end
        self.place:SetText(strtrim(text))
    end

    function detail:Refresh(raid)
        pane.roster = Raids.Roster(raid)
        for _, entry in ipairs(pane.roster) do
            entry.problem = entry.place ~= "no" and Lockouts.Problem(entry.name, raid) or nil
            -- A leader who is saved goes back into their own run.
            entry.needsLook = entry.others ~= nil or entry.problem ~= nil and entry.name ~= raid.a
        end
        local mine = Raids.IsMine(raid)
        self.title:SetText(raid.d.t)
        self.time:SetText(ns.FormatRaidTime(raid.d.s))
        self.leader:SetText("Led by " .. raid.a)
        self.notes:SetText(raid.d.n)
        self.log:SetText(LogText(pane.roster))
        local slots, parts = Raids.Slots(raid), {}
        for _, role in ipairs(Raids.ROLES) do
            local slot = slots[role.key]
            table.insert(parts, ("|A:%s:16:16|a %s %s%d/%d|r%s"):format(role.atlas, role.name,
                slot.open == 0 and "|cff40ff40" or "|cffffd100", slot.filled, slot.wanted,
                slot.standby > 0 and (" |cffff8040+%d|r"):format(slot.standby) or ""))
        end
        self.slots:SetText(table.concat(parts, "    "))
        for _, button in ipairs({ self.edit, self.invite, self.cancel }) do button:SetShown(mine) end
        self.whisper:SetShown(not mine)
        self.roster:SetItems(WithHeadings(pane.roster), "Nobody has answered yet.")

        local signup = Raids.MySignup(raid)
        if signup and signup.d.ro ~= self.specRole then self:LoadSpec(raid) end
        self:RefreshItems()
        self.signup.withdraw:SetShown(signup ~= nil)
        self.signup.yes:SetText(signup and signup.d.st == "y" and "Update" or "Sign up")
        self:RefreshPlace(raid)
        self:ShowView()
    end
    return detail
end

function ns.CreateRaidPane(parent)
    local pane = CreateFrame("Frame", nil, parent)

    -- List, Calendar, History and Logging views
    local holder = CreateFrame("Frame", nil, pane)
    holder:SetPoint("TOPLEFT", 8, -4)
    holder:SetSize(400, 24)
    local names = { "List", "Calendar", "History", "Logging" }
    local tabs = UI.Tabs(holder, names, "PanelTopTabButtonTemplate", function(index) pane:ShowView(index) end)
    tabs[1]:SetPoint("BOTTOMLEFT")
    pane.view = LIST
    local listView = CreateFrame("Frame", nil, pane)
    listView:SetPoint("TOPLEFT", 0, -28)
    listView:SetPoint("BOTTOMRIGHT")
    pane.week = ns.CreateRaidWeek(pane, function(raidID)
        pane:Select(raidID)
        pane:ShowView(LIST)
    end, function(day)
        pane:Edit(nil, day)
        pane:ShowView(LIST)
    end)
    pane.week:SetAllPoints(listView)
    pane.week:Hide()
    pane.history = ns.CreateHistoryPane(pane)
    pane.history:SetAllPoints(listView)
    pane.history:Hide()
    pane.log = ns.CreateLogPane(pane)
    pane.log:SetAllPoints(listView)
    pane.log:Hide()

    pane.list = UI.List(listView, 52, CreateRaidRow(pane), UpdateRaidRow(pane))
    pane.list:SetPoint("TOPLEFT", 4, -4)
    pane.list:SetPoint("BOTTOMLEFT", 4, 34)
    pane.list:SetWidth(LIST_WIDTH)
    pane.create = UI.Button(listView, "New raid", 120, function() pane:Edit(nil) end)
    pane.create:SetPoint("BOTTOMLEFT", 6, 8)
    pane.noCreate = UI.Label(listView, "Your rank can't create raids", "GameFontDisableSmall")
    pane.noCreate:SetPoint("BOTTOMLEFT", 10, 13)
    pane.profileButton = UI.Button(listView, "Raid profiles", 100, function()
        pane.form:Hide()
        pane.profiles:Open()
        pane:Refresh()
    end)
    pane.profileButton:SetPoint("BOTTOMLEFT", LIST_WIDTH - 98, 8)

    local right = CreateFrame("Frame", nil, listView)
    right:SetPoint("TOPLEFT", LIST_WIDTH + 8, 0)
    right:SetPoint("BOTTOMRIGHT")
    pane.detail = CreateDetail(right, pane)
    pane.detail:SetAllPoints()
    pane.form = ns.CreateRaidForm(right, function(raidID)
        pane.form:Hide()
        if raidID then
            pane:Select(raidID)
        else
            pane:Refresh()
        end
    end)
    pane.form:SetAllPoints()
    pane.profiles = ns.CreateProfilePane(right, SpecOptions(), function()
        pane.profiles:Hide()
        pane:Refresh()
    end)
    pane.profiles:SetAllPoints()
    pane.hint = UI.Label(right, "Choose a raid on the left, or create one.", "GameFontDisable")
    pane.hint:SetPoint("CENTER")

    function pane:Select(raidID)
        self.selectedID = raidID
        self.form:Hide()
        self.profiles:Hide()
        local raid = ns.Store.Get(raidID)
        if raid then
            self.detail.signup:Load(raid)
            self.detail:LoadSpec(raid)
        end
        self:Refresh()
    end

    function pane:Edit(raid, day)
        self.profiles:Hide()
        self.form:Open(raid, day)
        self:Refresh()
    end

    function pane:ShowView(view)
        self.view = view
        PanelTemplates_SetTab(holder, view)
        listView:SetShown(view == LIST)
        self.week:SetShown(view == CALENDAR)
        self.history:SetShown(view == HISTORY)
        self.log:SetShown(view == LOGGING)
        self:Refresh()
    end

    function pane:Refresh()
        if self.view == CALENDAR then
            self.week:Refresh()
            return
        elseif self.view == HISTORY then
            self.history:Refresh()
            return
        elseif self.view == LOGGING then
            self.log:Refresh()
            return
        end
        local raids = Raids.List()
        self.raid = nil
        for _, raid in ipairs(raids) do
            if raid.id == self.selectedID then self.raid = raid end
        end
        local editing = self.form:IsShown() or self.profiles:IsShown()
        if not self.raid and raids[1] and not editing then
            self.selectedID = raids[1].id
            self.raid = raids[1]
            self.detail.signup:Load(self.raid)
            self.detail:LoadSpec(self.raid)
        end
        local canCreate = Permissions.Can(ns.me, "raid")
        self.create:SetShown(canCreate)
        self.noCreate:SetShown(not canCreate)
        self.profileButton:SetShown(Permissions.Can(ns.me, "profile"))
        self.list:SetItems(raids, "No raids planned. Raids are created by: " .. Permissions.Describe("raid"))
        self.detail:SetShown(not editing and self.raid ~= nil)
        self.hint:SetShown(not editing and not self.raid)
        if self.raid and not editing then
            self.detail:Refresh(self.raid)
        end
    end
    return pane
end
