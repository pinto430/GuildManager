-- Settings page under Options > AddOns.
local _, ns = ...

local category

local function AddCheckbox(key, name, tooltip, default, onChange)
    local setting = Settings.RegisterAddOnSetting(category, "GuildManager_" .. key, key, ns.db,
        Settings.VarType.Boolean, name, default)
    if onChange then setting:SetValueChangedCallback(onChange) end
    Settings.CreateCheckbox(category, setting, tooltip)
end

local function AddSlider(key, name, tooltip, default, low, high, step, unit, onChange)
    local setting = Settings.RegisterAddOnSetting(category, "GuildManager_" .. key, key, ns.db,
        Settings.VarType.Number, name, default)
    if onChange then setting:SetValueChangedCallback(onChange) end
    local options = Settings.CreateSliderOptions(low, high, step)
    options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
        return ("%d%s"):format(value, unit)
    end)
    Settings.CreateSlider(category, setting, options, tooltip)
end

function ns.RegisterSettings()
    category = Settings.RegisterVerticalLayoutCategory("Guild Manager")
    AddCheckbox("showMinimapButton", "Show minimap button",
        "Click the button to open the guild window.", true, ns.UpdateMinimapButton)
    AddCheckbox("alerts", "Chat messages",
        "Tells you about new raids, sales and requests, and answers to your own.", true)
    AddCheckbox("recordCombatLog", "Record combat logs in raids",
        "Turns on the game's combat log when you enter a raid, and off 5 minutes after you leave. The files get "
        .. "large. Raid leaders see who records. Upload the log to Warcraft Logs, then add the link under "
        .. "Raids > History.", false, function()
            ns.CombatLog.Check()
            ns.Members.Share()
            ns.Fire("changed")
        end)
    AddCheckbox("recordDungeonLog", "Record combat logs in dungeons",
        "The same for dungeons. Nobody else sees this choice.", false, function()
            ns.CombatLog.Check()
            ns.Fire("changed")
        end)
    AddCheckbox("recordFights", "Keep stats of fights in raids and dungeons",
        "Copies the numbers of the game's own damage meter after each fight, to look at in the Logging tab. "
        .. "They stay on this computer.", true, function() ns.Fire("changed") end)
    AddCheckbox("recordWorldFights", "Keep my own stats in the open world",
        "The same for fights outside of raids and dungeons, such as questing or a training dummy, but only your own "
        .. "numbers. Needs the option above.", false, function() ns.Fire("changed") end)
    AddCheckbox("showLogControls", "Show Control Panel while recording",
        "Opens a small window to pause, stop or restart the combat log whenever a recording starts. "
        .. "/gman controls opens it at any time.", true)
    AddSlider("syncMinutes", "Check for updates every",
        "Changes are always shared at once. This is how often to double-check that nothing was missed.",
        5, 2, 30, 1, " min")
    AddSlider("windowScale", "Window size", "Makes the guild window larger or smaller.",
        100, 70, 150, 5, "%", ns.ApplyWindowScale)
    Settings.RegisterAddOnCategory(category)
end

-- Changes a setting from elsewhere, as if done on the settings page.
function ns.SetSetting(key, value)
    Settings.SetValue("GuildManager_" .. key, value)
end

function ns.OpenSettings()
    if InCombatLockdown() then
        ns.Print("Settings can't be opened in combat.")
        return
    end
    Settings.OpenToCategory(category:GetID())
end
