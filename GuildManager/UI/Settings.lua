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
    AddSlider("syncMinutes", "Check for updates every",
        "Changes are always shared at once. This is how often to double-check that nothing was missed.",
        5, 2, 30, 1, " min")
    AddSlider("windowScale", "Window size", "Makes the guild window larger or smaller.",
        100, 70, 150, 5, "%", ns.ApplyWindowScale)
    Settings.RegisterAddOnCategory(category)
end

function ns.OpenSettings()
    if InCombatLockdown() then
        ns.Print("Settings can't be opened in combat.")
        return
    end
    Settings.OpenToCategory(category:GetID())
end
