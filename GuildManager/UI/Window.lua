-- Main window: tabs for raids, the market, members, logging, info and management, with the sync status below.
local _, ns = ...

local UI = ns.UI

local WIDTH, HEIGHT = 800, 590
local RAIDS, MARKET, MEMBERS, LOGGING, INFO, MANAGEMENT = 1, 2, 3, 4, 5, 6

local window
local refreshPending = false
local setupOpen = false

local function RefreshStatus()
    if window and window:IsShown() then
        window.status:SetText(ns.Sync.StatusText())
        if setupOpen and ns.Store.IsOpen() then window.setup:RefreshChecks() end
    end
end

local function Refresh()
    if not window or not window:IsShown() then return end
    local seesManagement = ns.Permissions.SeesManagement()
    window.managementTab:SetShown(seesManagement)
    if not seesManagement and window.selectedTab == MANAGEMENT then PanelTemplates_SetTab(window, RAIDS) end
    local ready = ns.Store.IsOpen()
    -- Logs and stats are the player's own, so they work without a guild too.
    local isOwn = window.selectedTab == LOGGING or window.selectedTab == INFO
    local canShow = ready or isOwn and not setupOpen
    window.noGuild:SetShown(not canShow)
    for index, pane in ipairs(window.panes) do
        pane:SetShown(canShow and not setupOpen and index == window.selectedTab)
    end
    window.setup:SetShown(ready and setupOpen)
    if canShow then
        local view = setupOpen and window.setup or window.panes[window.selectedTab]
        view:Refresh()
    end
    window:SetTitle(ns.guildName and ("Guild Manager - " .. ns.guildName) or "Guild Manager")
    RefreshStatus()
end

-- Many changes can arrive at once, so redraw at most once per frame.
local function RequestRefresh()
    if refreshPending or not window or not window:IsShown() then return end
    refreshPending = true
    C_Timer.After(0, function()
        refreshPending = false
        Refresh()
    end)
end

local function CreateWindow()
    local frame = CreateFrame("Frame", "GuildManagerFrame", UIParent, "ButtonFrameTemplate")
    frame:Hide()
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint("CENTER")
    ButtonFrameTemplate_HidePortrait(frame)
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    tinsert(UISpecialFrames, "GuildManagerFrame") -- Escape closes it

    frame.Inset:ClearAllPoints()
    frame.Inset:SetPoint("TOPLEFT", 6, -26)
    frame.Inset:SetPoint("BOTTOMRIGHT", -6, 30)

    frame.panes = {
        [RAIDS] = ns.CreateRaidPane(frame),
        [MARKET] = ns.CreateMarketPane(frame),
        [MEMBERS] = ns.CreateMemberPane(frame),
        [LOGGING] = ns.CreateLogPane(frame),
        [INFO] = ns.CreateInfoPane(frame),
        [MANAGEMENT] = ns.CreateManagementPane(frame),
    }
    for _, pane in ipairs(frame.panes) do
        pane:SetAllPoints(frame.Inset)
        pane:Hide()
    end
    frame.setup = ns.CreateSetupPane(frame, function()
        setupOpen = false
        Refresh()
    end)
    frame.setup:SetAllPoints(frame.Inset)
    frame.noGuild = UI.Label(frame, "Join a guild to plan raids and trade with its members.\nThe Logging tab "
        .. "works without one.", "GameFontDisable")
    frame.noGuild:SetPoint("CENTER")

    local names = { "Raids", "Market", "Members", "Logging", "Info", "Management" }
    local tabs = UI.Tabs(frame, names, "PanelTabButtonTemplate", function()
        setupOpen = false
        Refresh()
    end)
    frame.managementTab = tabs[MANAGEMENT] -- the last one, so hiding it leaves no gap
    tabs[1]:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 12, 2)

    local settings = UI.Button(frame, "Settings", 80, function() ns.OpenSettings() end)
    settings:SetPoint("BOTTOMRIGHT", -8, 5)
    local sync = UI.Button(frame, "Sync now", 80, function()
        ns.Sync.Now()
        RefreshStatus()
    end)
    sync:SetPoint("RIGHT", settings, "LEFT", -4, 0)
    local setup = UI.Button(frame, "Setup", 60, function() ns.OpenSetup() end)
    setup:SetPoint("RIGHT", sync, "LEFT", -4, 0)
    frame.status = UI.Line(frame, "GameFontDisableSmall")
    frame.status:SetPoint("BOTTOMLEFT", 12, 11)
    frame.status:SetPoint("BOTTOMRIGHT", -248, 11)

    -- Bag contents matter for the required items pane.
    frame:RegisterEvent("BAG_UPDATE_DELAYED")
    frame:SetScript("OnEvent", RequestRefresh)
    frame:SetScript("OnShow", function()
        if not ns.IsSetupDone() then setupOpen = true end
        if IsInGuild() then C_GuildInfo.GuildRoster() end -- notices promotions
        Refresh()
    end)
    frame:HookScript("OnHide", function() frame:SetFrameStrata("MEDIUM") end)
    return frame
end

local function GetWindow()
    if not window then
        window = CreateWindow()
        ns.ApplyWindowScale()
        C_Timer.NewTicker(2, RefreshStatus)
    end
    return window
end

ns.On("changed", RequestRefresh)

function ns.ApplyWindowScale()
    if window then window:SetScale(ns.db.windowScale / 100) end
end

function ns.ToggleWindow()
    local frame = GetWindow()
    frame:SetShown(not frame:IsShown())
end

-- step: "character" to open that step, or nil for where it was left.
function ns.OpenSetup(step)
    local frame = GetWindow()
    if step then frame.setup:GoTo(step) end
    setupOpen = true
    frame:Show()
    Refresh()
end

local function OpenTab(tab, prepare)
    local frame = GetWindow()
    frame:Show()
    frame:Raise()
    setupOpen = false -- after showing it, which opens an unfinished setup
    PanelTemplates_SetTab(frame, tab)
    prepare(frame.panes[tab])
    Refresh()
end

-- Opens the Market tab with a new request for this item filled in.
function ns.OpenRequestForm(preset)
    OpenTab(MARKET, function(pane) pane:Edit("w", nil, preset) end)
end

-- Opens the Market tab with the ingredients of a recipe { id, name }.
function ns.OpenIngredients(recipe)
    OpenTab(MARKET, function(pane) pane:OpenItems(recipe) end)
end

-- Opens the Market tab with what one quest still needs.
function ns.OpenQuestItems(questID)
    OpenTab(MARKET, function(pane) pane:OpenItems(nil, questID) end)
    window:SetFrameStrata("HIGH") -- until it closes, or the world map could cover it
    window:Raise()
end

-- Opens the Market tab with a listing selected.
function ns.OpenListing(id)
    OpenTab(MARKET, function(pane) pane:Select(id) end)
end

-- Opens the Logging tab. filter: "all", "raid" or "dungeon". run: one to select, or nil.
function ns.OpenLogging(filter, run)
    OpenTab(LOGGING, function(pane) pane:Open(filter, run) end)
end
