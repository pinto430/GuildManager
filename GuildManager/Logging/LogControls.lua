-- A small window to pause, stop or restart the combat log during a raid or dungeon.
-- It opens when a recording starts, wherever that was done.
local _, ns = ...

local UI, CombatLog = ns.UI, ns.CombatLog

local BUTTON_WIDTH = 58
local STATES = {
    on = { text = "Recording", color = { 1, 0.2, 0.2 }, button = "Pause" },
    paused = { text = "Paused", color = { 1, 0.82, 0 }, button = "Resume" },
    off = { text = "Not recording", color = { 0.5, 0.5, 0.5 }, button = "Start" },
}

local window
local isOpen, lastState = false, "off"

local function RestorePosition()
    local place = ns.db.logControls
    window:ClearAllPoints()
    if place then
        window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", place.x, place.y)
    else
        window:SetPoint("TOP", 0, -120)
    end
end

local function AddButton(text, index, onClick, getTooltip)
    local button = UI.Button(window, text, BUTTON_WIDTH, onClick)
    button:SetPoint("BOTTOMLEFT", 6 + (index - 1) * (BUTTON_WIDTH + 2), 6)
    UI.Tooltip(button, function()
        GameTooltip:SetText(button:GetText())
        GameTooltip:AddLine(getTooltip(), 1, 1, 1, true)
    end)
    return button
end

local function CreateWindow()
    window = CreateFrame("Frame", "GuildManagerLogControls", UIParent)
    window:SetSize(12 + 3 * BUTTON_WIDTH + 4, 54)
    window:SetFrameStrata("MEDIUM")
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local x, y = self:GetLeft(), self:GetTop()
        if x and y then ns.db.logControls = { x = x, y = y } end
    end)
    local background = window:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(0, 0, 0, 0.7)
    window.light = window:CreateTexture(nil, "ARTWORK")
    window.light:SetSize(8, 8)
    window.light:SetPoint("TOPLEFT", 9, -9)
    window.status = UI.Label(window, "", "GameFontHighlightSmall")
    window.status:SetPoint("LEFT", window.light, "RIGHT", 6, 0)

    window.main = AddButton("Pause", 1, function()
        if CombatLog.State() == "on" then CombatLog.Pause() else CombatLog.SetRecording(true) end
    end, function()
        return CombatLog.State() == "on"
            and "Stops writing the combat log until you resume. Stats of fights are still kept."
            or "Writes the game's combat log."
    end)
    window.stop = AddButton("Stop", 2, function() CombatLog.SetRecording(false) end, function()
        return "Ends this recording. It doesn't start by itself again in this place for a while."
    end)
    window.new = AddButton("New", 3, CombatLog.StartNew, function()
        return "Starts a new run in the Logging tab, and marks a new recording in the combat log. The game "
            .. "keeps writing to the same file."
    end)
    local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function()
        isOpen = false
        window:Hide()
    end)
    UI.Tooltip(close, function()
        GameTooltip:SetText("Hide")
        GameTooltip:AddLine("Doesn't stop the recording. /gman controls shows this again.", 1, 1, 1, true)
    end)
    RestorePosition()
end

local function Refresh()
    local state = CombatLog.State()
    if lastState == "off" and state ~= "off" and ns.db.showLogControls then isOpen = true end
    lastState = state
    if isOpen and not window then CreateWindow() end
    if not window then return end
    window:SetShown(isOpen)
    local look = STATES[state]
    window.light:SetColorTexture(unpack(look.color))
    window.status:SetText(look.text)
    window.main:SetText(look.button)
    window.stop:SetEnabled(state ~= "off")
    window.new:SetEnabled(state ~= "off")
end

-- Shows the window, or hides it if it's there.
function ns.ToggleLogControls()
    isOpen = not isOpen
    Refresh()
end

ns.On("changed", Refresh)

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function()
    CombatLog.IsRecording() -- the log goes on through a reload
    if CombatLog.State() == "off" then isOpen = false end
    Refresh()
end)
