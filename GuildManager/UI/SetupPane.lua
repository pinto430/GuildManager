-- Setup wizard: checks that syncing works, asks for specs, reads recipes, and sets what each rank may do.
-- Shown the first time each character opens the window, and by the Setup button.
local _, ns = ...

local UI, Sync, Professions, Profiles, Members = ns.UI, ns.Sync, ns.Professions, ns.Profiles, ns.Members

local SYNC, CHARACTER, PROFESSIONS, RANKS = 1, 2, 3, 4
local STEP_NAMES = { "Syncing", "Your character", "Professions", "Ranks" }

local DONE = "|A:common-icon-checkmark:14:14|a "
local WAITING = "|cffffd100-|r  "
local PROBLEM = "|cffff4040!|r  "

function ns.IsSetupDone()
    return ns.db.setupDone[UnitGUID("player")] == true
end

-- Step 1 ---------------------------------------------------------------------------------

local function SyncChecks()
    local checks = {
        { DONE, "Guild: " .. (ns.guildName or ""), "Only members of this guild see what you share." },
        { DONE, "Your name: " .. (ns.me or ""), "Everything you post is signed with it." },
    }
    if ns.Comm.IsLocked() then
        table.insert(checks, { WAITING, "Messages are paused here",
            "The game blocks addon messages in dungeons, raids and PvP. Leave to finish this check." })
    elseif ns.Comm.isConfirmed then
        table.insert(checks, { DONE, "Messages work", "A test message to the guild came back to you." })
    elseif ns.Comm.lastError then
        table.insert(checks, { PROBLEM, "Messages don't work: " .. ns.Comm.lastError,
            "Trial accounts and ranks without guild chat can't send. You still receive." })
    else
        table.insert(checks, { WAITING, "Testing messages...", "This takes up to 15 seconds after logging in." })
    end
    local count, minutes = Sync.PeerCount(), Sync.MinutesSinceMatch()
    if count == 0 then
        table.insert(checks, { WAITING, "Nobody else with the addon seen yet",
            "That's fine if you are the first. You sync by yourself once someone else is online with it." })
    else
        table.insert(checks, { DONE, ("%d other member%s with the addon"):format(count, count == 1 and "" or "s"),
            "Your data is passed on by them too, even while you are offline." })
        table.insert(checks, minutes
            and { DONE, "Up to date", ("Last confirmed %d min ago."):format(minutes) }
            or { WAITING, "Comparing data...", "This can take a few minutes the first time." })
    end
    return checks
end

local function CreateSyncStep(parent)
    local step = CreateFrame("Frame", nil, parent)
    step.text = "The addon keeps raids, sales and members the same for everyone in the guild. It does this "
        .. "by itself. Nothing to set up here, just check that it works."
    step.rows = {}
    for index = 1, 5 do
        local title = UI.Label(step, "", "GameFontHighlight")
        title:SetPoint("TOPLEFT", 10, -(index - 1) * 44)
        local info = UI.Label(step, "", "GameFontDisableSmall")
        info:SetPoint("TOPLEFT", 30, -(index - 1) * 44 - 18)
        step.rows[index] = { title = title, info = info }
    end
    local again = UI.Button(step, "Test again", 100, function() Sync.Now() end)
    again:SetPoint("TOPLEFT", 10, -232)

    function step:Refresh()
        local checks = SyncChecks()
        for index, row in ipairs(self.rows) do
            local check = checks[index]
            row.title:SetText(check and check[1] .. check[2] or "")
            row.info:SetText(check and check[3] or "")
        end
    end
    return step
end

-- Step 2 ---------------------------------------------------------------------------------

local function CreateAltForm(parent)
    local form = CreateFrame("Frame", nil, parent)
    local heading = UI.Label(form, "Your main (optional)", "GameFontNormal")
    heading:SetPoint("TOPLEFT")
    local text = UI.Label(form, "Shows the guild which characters are yours. This counts for every character on "
        .. "this WoW account that is in this guild, once you log in to it. If you have a second account, enter the "
        .. "same main there.", "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT", 0, -20)
    text:SetPoint("TOPRIGHT", 0, -20)

    local function Choose(name)
        form.unknown = not Members.ChooseMain(name) and name or nil
        form:Refresh()
    end
    form.box = UI.EditBox(form, 200, "Name of your main", 80)
    form.box:SetPoint("TOPLEFT", 6, -86)
    local function Save()
        form.box:ClearFocus()
        Choose(ns.CleanText(form.box:GetText(), 80))
    end
    form.box:SetScript("OnEnterPressed", Save)
    local save = UI.Button(form, "Save", 60, Save)
    save:SetPoint("LEFT", form.box, "RIGHT", 6, 0)
    local this = UI.Button(form, "This is my main", 120, function() Choose(ns.me) end)
    this:SetPoint("TOPLEFT", 0, -114)
    form.unlink = UI.Button(form, "Unlink", 70, function() Choose("") end)
    form.unlink:SetPoint("LEFT", this, "RIGHT", 6, 0)
    form.status = UI.Label(form, "", "GameFontHighlightSmall")
    form.status:SetPoint("TOPLEFT", 0, -146)
    form.status:SetPoint("TOPRIGHT", 0, -146)

    function form:Refresh()
        local main = Members.OwnMain()
        -- Only when it changed, so a refresh never overwrites typing.
        if main ~= self.shown then
            self.shown = main
            self.box:SetText(main or "")
        end
        self.unlink:SetShown(main ~= nil)
        if self.unknown then
            self.status:SetText(("|cffff4040Nobody in the guild is called %s. Enter the full name.|r")
                :format(self.unknown))
        elseif not main then
            self.status:SetText("Not linked. The guild sees each character by itself.")
        else
            local names = Members.Characters(ns.me)
            self.status:SetText((main == ns.me and "This is your main." or "This is an alt of " .. main .. ".")
                .. (names[2] and "\nLinked so far: " .. table.concat(names, ", ") or ""))
        end
    end
    return form
end

local function CreateCharacterStep(parent)
    local step = CreateFrame("Frame", nil, parent)
    step.text = "Choose the specs of your dual spec, so raid leaders see what you can switch to. Level, "
        .. "item level, attunements and keys are read from the game. The guild sees all of this in the Members tab."

    -- which: "s" primary spec, "o" secondary
    local function AddSpec(which, title, none, y)
        local label = UI.Label(step, title)
        label:SetPoint("TOPLEFT", 10, y - 6)
        local options = { { key = "", name = none } }
        for _, spec in ipairs(Profiles.SPECS) do
            if spec.class == ns.myClass then table.insert(options, { key = spec.key, name = spec.name }) end
        end
        local dropdown = UI.Dropdown(step, 200, options, function(key) Members.ChooseSpec(which, key) end)
        dropdown:SetPoint("TOPLEFT", 110, y)
        return dropdown
    end
    step.specs = {
        s = AddSpec("s", "Primary spec", "Choose...", 0),
        o = AddSpec("o", "Secondary spec", "None", -30),
    }
    step.locked = UI.Label(step, "Dual spec isn't unlocked yet.", "GameFontDisableSmall")
    step.locked:SetPoint("TOPLEFT", 110, -36)
    step.info = UI.Label(step, "", "GameFontHighlight")
    step.info:SetPoint("TOPLEFT", 10, -68)
    local note = UI.Label(step, "Attunements and keys. Looks in your bags, bank and key ring.")
    note:SetPoint("TOPLEFT", 10, -92)
    step.attunements = ns.CreateAttunementList(step)
    step.attunements:SetPoint("TOPLEFT", 4, -112)
    step.attunements:SetPoint("BOTTOMLEFT", 4, 4)
    step.attunements:SetWidth(440)

    step.alts = CreateAltForm(step)
    step.alts:SetPoint("TOPLEFT", 460, 0)
    step.alts:SetPoint("BOTTOMRIGHT", -4, 4)

    function step:Refresh()
        self.alts:Refresh()
        local mine, hasDual = Members.Mine(), GetNumSpecGroups() > 1
        for which, dropdown in pairs(self.specs) do
            local key = mine[which] or ""
            -- Setting it again would close the menu if it's open.
            if dropdown.value ~= key then dropdown:SetValue(key) end
        end
        self.specs.o:SetShown(hasDual)
        self.locked:SetShown(not hasDual)
        self.info:SetText(("Level %d, item level %d"):format(mine.l, mine.i))
        self.attunements:ShowMember(mine)
    end
    return step
end

-- Step 3 ---------------------------------------------------------------------------------

local function CreateProfessionRow(row)
    row.open = UI.Button(row, "Open", 80, function() Professions.OpenWindow(row.item.s) end)
    row.open:SetPoint("LEFT", 6, 0)
    row.name = UI.Label(row, "", "GameFontHighlight")
    row.name:SetPoint("LEFT", 100, 0)
    row.status = UI.Label(row, "", "GameFontHighlightSmall")
    row.status:SetPoint("LEFT", 300, 0)
end

local function UpdateProfessionRow(row, entry)
    local recipes, needed = Professions.Recipes(entry), Professions.HasRecipes(entry.s)
    row.open:SetShown(needed)
    row.open:SetText(recipes and "Read again" or "Open")
    row.name:SetText(("%s  %d / %d"):format(entry.n, entry.k, entry.m))
    if not needed then
        row.status:SetText(DONE .. "No recipes to share")
    elseif recipes then
        row.status:SetText(("%s%d recipes shared"):format(DONE, #recipes))
    else
        row.status:SetText(WAITING .. "Click Open to share your recipes")
    end
end

local function CreateProfessionStep(parent)
    local step = CreateFrame("Frame", nil, parent)
    step.text = "Your skill levels are shared by themselves. The game only shows your recipes while the "
        .. "profession window is open, so open each one once. New recipes are added as you learn them."
    step.list = UI.List(step, 30, CreateProfessionRow, UpdateProfessionRow)
    step.list:SetPoint("TOPLEFT", 4, 0)
    step.list:SetPoint("BOTTOMRIGHT", -4, 4)
    function step:Refresh()
        self.list:SetItems(Professions.Mine(), "You have no professions yet. They are added once you learn one.")
    end
    return step
end

-- Step 4 ---------------------------------------------------------------------------------

local function CreateRankStep(parent)
    local step = CreateFrame("Frame", nil, parent)
    step.text = "If you are the guild master, choose what each rank may do. You can change this later in the "
        .. "Management tab."
    step.permissions = ns.CreateManagementPane(step)
    step.permissions:SetAllPoints()
    function step:Refresh() self.permissions:Refresh() end
    return step
end

-- The last step is only for those who see the Management tab.
local function LastStep()
    return ns.Permissions.SeesManagement() and RANKS or RANKS - 1
end

-- onClose is called when the player finishes or skips.
function ns.CreateSetupPane(parent, onClose)
    local pane = CreateFrame("Frame", nil, parent)
    pane.step = SYNC
    pane.heading = UI.Label(pane, "", "GameFontNormalLarge")
    pane.heading:SetPoint("TOPLEFT", 16, -14)
    pane.text = UI.Label(pane, "", "GameFontHighlightSmall")
    pane.text:SetPoint("TOPLEFT", 16, -40)
    pane.text:SetPoint("TOPRIGHT", -16, -40)

    pane.steps = {
        [SYNC] = CreateSyncStep(pane),
        [CHARACTER] = CreateCharacterStep(pane),
        [PROFESSIONS] = CreateProfessionStep(pane),
        [RANKS] = CreateRankStep(pane),
    }
    for _, step in ipairs(pane.steps) do
        step:SetPoint("TOPLEFT", 8, -80)
        step:SetPoint("BOTTOMRIGHT", -8, 44)
    end

    local function Close()
        ns.db.setupDone[UnitGUID("player")] = true
        pane.step = SYNC
        onClose()
    end
    pane.next = UI.Button(pane, "", 100, function()
        if pane.step >= LastStep() then
            Close()
        else
            pane.step = pane.step + 1
            pane:Refresh()
        end
    end)
    pane.next:SetPoint("BOTTOMRIGHT", -12, 12)
    pane.back = UI.Button(pane, "Previous", 90, function()
        pane.step = pane.step - 1
        pane:Refresh()
    end)
    pane.back:SetPoint("RIGHT", pane.next, "LEFT", -6, 0)
    local skip = UI.Button(pane, "Close setup", 100, Close)
    skip:SetPoint("BOTTOMLEFT", 12, 12)

    function pane:Refresh()
        self.step = math.min(self.step, LastStep())
        self.heading:SetText(("Setup, step %d of %d: %s"):format(self.step, LastStep(), STEP_NAMES[self.step]))
        self.text:SetText(self.steps[self.step].text)
        for index, step in ipairs(self.steps) do step:SetShown(index == self.step) end
        self.steps[self.step]:Refresh()
        self.back:SetShown(self.step > 1)
        self.next:SetText(self.step == LastStep() and "Finish" or "Next")
    end
    function pane:GoTo(name)
        self.step = name == "character" and CHARACTER or SYNC
    end
    -- Called every few seconds.
    function pane:RefreshChecks()
        if self.step == SYNC then self.steps[SYNC]:Refresh() end
    end
    pane:Hide()
    pane:SetScript("OnShow", function() Sync.Now() end) -- makes the checks current
    return pane
end
