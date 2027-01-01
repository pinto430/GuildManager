-- Info tab: the version, how things stand, the settings people change most, and the chat commands.
local _, ns = ...

local UI = ns.UI

local RIGHT = 420 -- left edge of the second column
local LABEL_WIDTH, VALUE_WIDTH = 100, 280

local SETTINGS = {
    { "showMinimapButton", "Show minimap button" },
    { "alerts", "Chat messages about raids and the market" },
    { "recordCombatLog", "Record combat logs in raids" },
    { "recordDungeonLog", "Record combat logs in dungeons" },
    { "recordFights", "Keep stats of fights" },
    { "recordWorldFights", "Also in the open world" },
    { "showLogControls", "Show Control Panel while recording" },
}

local COMMANDS = {
    { "/gman", "open or close this window" },
    { "/gman log", "start or stop the combat log" },
    { "/gman controls", "show or hide the Control Panel" },
    { "/gman sync", "check for updates now" },
    { "/gman setup", "run the setup again" },
    { "/gman settings", "open the settings" },
}

local function Character()
    local main = ns.Members.OwnMain()
    return main and main ~= ns.me and ("%s, alt of %s"):format(ns.me, main) or ns.me
end

local function Guild()
    if not ns.guildName then return "None. Only the Logging tab works without one." end
    local rank = select(2, GetGuildInfo("player"))
    return rank and ("%s, %s"):format(ns.guildName, rank) or ns.guildName
end

local function Allowed()
    local names = {}
    for _, permission in ipairs(ns.Permissions.LIST) do
        if ns.Permissions.Can(ns.me, permission.key) then table.insert(names, permission.name) end
    end
    return names[1] and table.concat(names, ", ") or "Nothing yet. Your guild's leaders decide this by rank."
end

local function Shared()
    local listings = 0
    for _, section in pairs(ns.Market.Board()) do listings = listings + #section end
    return ("%s, %s, %s"):format(ns.Count(#ns.Raids.List(), "planned raid"), ns.Count(listings, "market listing"),
        ns.Count(#ns.Store.List("M"), "member profile"))
end

local function SavedFights()
    local fights, logs = ns.Fights.List(), 0
    for _, fight in ipairs(fights) do
        if fight.log then logs = logs + 1 end
    end
    return ("%s, %d with log data"):format(ns.Count(#fights, "fight"), logs)
end

local RECORDING = { on = "Recording", paused = "Paused", off = "Off" }

-- { label, function that returns the text, true if it needs a guild }
local LINES = {
    { "Character", Character },
    { "Guild", Guild },
    { "Setup", function()
        return ns.IsSetupDone() and "Done" or ns.Yellow("Not finished. Press Setup below.")
    end, true },
    { "You may", Allowed, true },
    { "Sync", function() return ns.Sync.StatusText() end, true },
    { "Shared data", Shared, true },
    { "Your stats", SavedFights },
    { "Combat log", function() return RECORDING[ns.CombatLog.State()] end },
    { "Log helper", function()
        local count = ns.LogData.helperTexts
        return count and ("Found, with bosses from %s"):format(ns.Count(count, "log"))
    end },
}

function ns.CreateInfoPane(parent)
    local pane = CreateFrame("Frame", nil, parent)
    local title = UI.Label(pane, "Guild Manager", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 14, -14)
    pane.version = UI.Label(pane, "", "GameFontHighlight")
    pane.version:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    local link = UI.Button(pane, "Download link", 110, function()
        UI.ShowCopy("Download link", ns.Version.LINK)
    end)
    link:SetPoint("LEFT", title, "RIGHT", 14, 0)
    local about = UI.Label(pane, "Raid sign-ups, a guild market, professions and combat stats.", "GameFontDisableSmall")
    about:SetPoint("TOPLEFT", pane.version, "BOTTOMLEFT", 0, -4)

    pane.lines = {}
    for index, line in ipairs(LINES) do
        local label = UI.Label(pane, line[1], "GameFontNormalSmall")
        local value = UI.Label(pane, "", "GameFontHighlightSmall")
        value:SetWidth(VALUE_WIDTH)
        pane.lines[index] = { label = label, value = value }
    end

    local settings = UI.Label(pane, "Settings", "GameFontNormal")
    settings:SetPoint("TOPLEFT", RIGHT, -16)
    pane.boxes = {}
    for index, setting in ipairs(SETTINGS) do
        local box = UI.SettingBox(pane, setting[2], setting[1])
        box:SetPoint("TOPLEFT", RIGHT - 4, -14 - index * 24)
        pane.boxes[setting[1]] = box
    end
    local top = -14 - (#SETTINGS + 1) * 24 - 6
    local all = UI.Button(pane, "All settings", 100, function() ns.OpenSettings() end)
    all:SetPoint("TOPLEFT", RIGHT, top)

    top = top - 42
    local commands = UI.Label(pane, "Chat commands", "GameFontNormal")
    commands:SetPoint("TOPLEFT", RIGHT, top)
    for index, command in ipairs(COMMANDS) do
        local name = UI.Label(pane, command[1], "GameFontHighlightSmall")
        name:SetPoint("TOPLEFT", RIGHT, top - 4 - index * 18)
        local what = UI.Label(pane, command[2], "GameFontDisableSmall")
        what:SetPoint("TOPLEFT", RIGHT + 110, top - 4 - index * 18)
    end

    function pane:Refresh()
        local newest = ns.Version.Newest()
        self.version:SetText(("Version %s for WoW: Forever"):format(ns.Version.Own())
            .. (newest and ns.Yellow((". Version %s is out."):format(newest)) or ""))
        local y = -84
        for index, line in ipairs(LINES) do
            local shown = self.lines[index]
            local text = (not line[3] or ns.Store.IsOpen()) and line[2]() or nil
            shown.label:SetShown(text ~= nil)
            shown.value:SetShown(text ~= nil)
            if text then
                shown.value:SetText(text)
                shown.label:SetPoint("TOPLEFT", 14, y)
                shown.value:SetPoint("TOPLEFT", 14 + LABEL_WIDTH, y)
                y = y - math.max(12, shown.value:GetStringHeight() or 0) - 10
            end
        end
        for key, box in pairs(self.boxes) do box:SetChecked(ns.db[key]) end
        self.boxes.recordWorldFights:SetEnabled(ns.db.recordFights)
    end
    return pane
end
