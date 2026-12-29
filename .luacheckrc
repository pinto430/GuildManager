-- Run from this folder: luacheck GuildManager
std = "lua51"
max_line_length = 120
ignore = {
    "212", -- unused argument (common in callbacks)
    "43.", -- shadowing an outer name
}

-- Globals this addon creates or changes.
globals = {
    "GuildManagerDB",
    "GuildManager_OnCompartmentClick",
    "SLASH_GUILDMANAGER1",
    "SLASH_GUILDMANAGER2",
    "SlashCmdList",
}

-- WoW globals this addon uses. Add new ones here after checking they exist in
-- Forever; an "undefined variable" warning otherwise means a likely typo.
read_globals = {
    -- Namespaces and tables
    "C_ChatInfo", "C_DateAndTime", "C_EncodingUtil", "C_GuildInfo", "C_Item", "C_LootHistory", "C_PartyInfo", "C_Spell",
    "C_Timer", "C_TradeSkillUI",
    "ChatFrameUtil", "Enum", "GameTooltip", "ITEM_QUALITY_COLORS", "Item",
    "MinimalSliderWithSteppersMixin", "Minimap", "RAID_CLASS_COLORS", "ScrollBoxConstants",
    "ScrollUtil", "Settings", "StackSplitFrame", "UIParent", "UISpecialFrames", "CANCEL",
    "CALENDAR_FIRST_WEEKDAY",
    -- Functions
    "ButtonFrameTemplate_HidePortrait", "ClearCursor", "CreateDataProvider", "CreateFrame",
    "CreateScrollBoxListLinearView", "GameTooltip_Hide", "GetCursorInfo", "GetCursorPosition",
    "GetGuildInfo", "GetGuildRosterInfo", "GetInstanceInfo", "GetNumGuildMembers", "GuildControlGetNumRanks",
    "GuildControlGetRankName", "GetNormalizedRealmName", "GetNumGroupMembers", "GetProfessionInfo", "GetProfessions", "GetRealmName",
    "GetServerTime", "GetTime", "InCombatLockdown", "IsInGroup", "IsInGuild", "IsInRaid",
    "IsModifiedClick", "PanelTemplates_SetNumTabs", "PanelTemplates_SetTab",
    "PanelTemplates_TabResize", "StaticPopup_ShowCustomGenericConfirmation", "UnitClass",
    "UnitGUID", "UnitIsGroupLeader", "UnitIsInMyGuild", "UnitName", "date", "hooksecurefunc", "issecretvalue",
    "strtrim", "time", "tinsert",
}
