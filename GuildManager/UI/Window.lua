-- Main window: tabs for raids, sales and requests, with the sync status below.
local _, ns = ...

local UI = ns.UI

local WIDTH, HEIGHT = 800, 560
local RAIDS, SALES, REQUESTS = 1, 2, 3

local window
local refreshPending = false

local function RefreshStatus()
    if window and window:IsShown() then
        window.status:SetText(ns.Sync.StatusText())
    end
end

local function Refresh()
    if not window or not window:IsShown() then return end
    local ready = ns.Store.IsOpen()
    window.noGuild:SetShown(not ready)
    for index, pane in ipairs(window.panes) do
        pane:SetShown(ready and index == window.selectedTab)
    end
    if ready then
        window.panes[window.selectedTab]:Refresh()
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
        [SALES] = ns.CreateMarketPane(frame, "s"),
        [REQUESTS] = ns.CreateMarketPane(frame, "w"),
    }
    for _, pane in ipairs(frame.panes) do
        pane:SetAllPoints(frame.Inset)
        pane:Hide()
    end
    frame.noGuild = UI.Label(frame, "Join a guild to plan raids and trade with its members.", "GameFontDisable")
    frame.noGuild:SetPoint("CENTER")

    local tabs = UI.Tabs(frame, { "Raids", "For sale", "Requests" }, "PanelTabButtonTemplate", Refresh)
    tabs[1]:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 12, 2)

    local settings = UI.Button(frame, "Settings", 80, function() ns.OpenSettings() end)
    settings:SetPoint("BOTTOMRIGHT", -8, 5)
    local sync = UI.Button(frame, "Sync now", 80, function()
        ns.Sync.Now()
        RefreshStatus()
    end)
    sync:SetPoint("RIGHT", settings, "LEFT", -4, 0)
    frame.status = UI.Label(frame, "", "GameFontDisableSmall")
    frame.status:SetPoint("BOTTOMLEFT", 12, 11)
    frame.status:SetPoint("BOTTOMRIGHT", -184, 11)
    frame.status:SetWordWrap(false)

    -- Bag contents matter for the required items pane.
    frame:RegisterEvent("BAG_UPDATE_DELAYED")
    frame:SetScript("OnEvent", RequestRefresh)
    frame:SetScript("OnShow", function()
        if IsInGuild() then C_GuildInfo.GuildRoster() end -- notices promotions
        Refresh()
    end)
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

-- Opens the Requests tab with a new request for this item filled in.
function ns.OpenRequestForm(item)
    local frame = GetWindow()
    PanelTemplates_SetTab(frame, REQUESTS)
    frame.panes[REQUESTS]:Edit(nil, item)
    frame:Show()
    Refresh()
end
