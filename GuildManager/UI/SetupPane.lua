-- Setup wizard: checks that syncing works, reads recipes, and sets who can create raids.
-- Shown the first time each character opens the window, and by the Setup button.
local _, ns = ...

local UI, Sync, Professions, Profiles = ns.UI, ns.Sync, ns.Professions, ns.Profiles

local SYNC, PROFESSIONS, RAIDS = 1, 2, 3
local STEP_NAMES = { "Syncing", "Professions", "Raids" }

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
    step.text = "The addon keeps raids, sales and professions the same for everyone in the guild. It does this "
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

-- Step 3 ---------------------------------------------------------------------------------

local function CreateRaidStep(parent)
    local step = CreateFrame("Frame", nil, parent)
    step.text = "Your spec decides which consumables are recommended to you. Choose who can plan raids if you "
        .. "are the guild master."
    local label = UI.Label(step, "Your spec")
    label:SetPoint("TOPLEFT", 10, -6)
    local options = {}
    for _, spec in ipairs(Profiles.SPECS) do
        if spec.class == ns.myClass then table.insert(options, { key = spec.key, name = spec.name }) end
    end
    if options[1] then
        step.spec = UI.Dropdown(step, 170, options, Profiles.RememberSpec)
        step.spec:SetPoint("TOPLEFT", 88, 0)
    end
    step.permissions = ns.CreatePermissionPane(step)
    step.permissions:SetPoint("TOPLEFT", 0, -34)
    step.permissions:SetPoint("BOTTOMRIGHT")
    step.permissions:Show()
    function step:Refresh()
        local spec = Profiles.MySpec().key
        -- Setting it again would close the menu if it's open.
        if self.spec and self.spec.value ~= spec then self.spec:SetValue(spec) end
        self.permissions:Refresh()
    end
    return step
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
        [PROFESSIONS] = CreateProfessionStep(pane),
        [RAIDS] = CreateRaidStep(pane),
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
        if pane.step == #pane.steps then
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
        self.heading:SetText(("Setup, step %d of %d: %s"):format(self.step, #self.steps, STEP_NAMES[self.step]))
        self.text:SetText(self.steps[self.step].text)
        for index, step in ipairs(self.steps) do step:SetShown(index == self.step) end
        self.steps[self.step]:Refresh()
        self.back:SetShown(self.step > 1)
        self.next:SetText(self.step == #self.steps and "Finish" or "Next")
    end
    -- Called every few seconds.
    function pane:RefreshChecks()
        if self.step == SYNC then self.steps[SYNC]:Refresh() end
    end
    pane:Hide()
    pane:SetScript("OnShow", function() Sync.Now() end) -- makes the checks current
    return pane
end
