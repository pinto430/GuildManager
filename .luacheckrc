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
    "GuildManagerLogData",
    "GuildManager_OnCompartmentClick",
    "SLASH_GUILDMANAGER1",
    "SLASH_GUILDMANAGER2",
    "SlashCmdList",
}

-- WoW globals this addon uses. Add new ones here after checking they exist in
-- Forever; an "undefined variable" warning otherwise means a likely typo.
read_globals = {
    -- Namespaces and tables
    "C_AddOns", "C_CVar", "C_ChatInfo", "C_Container", "C_DamageMeter", "C_DateAndTime", "C_DeathRecap", "C_EncodingUtil", "C_GuildInfo", "C_Item", "C_LootHistory", "C_PartyInfo", "C_QuestLog",
    "C_Spell", "C_SpellBook", "C_Timer", "C_TradeSkillUI",
    "ChatFrameUtil", "Enum", "GameTooltip", "ITEM_QUALITY_COLORS", "Item",
    "MinimalSliderWithSteppersMixin", "Minimap", "RAID_CLASS_COLORS", "ScrollBoxConstants",
    "ScrollUtil", "Settings", "StackSplitFrame", "UIParent", "UISpecialFrames", "ACCEPT", "CANCEL",
    "CALENDAR_FIRST_WEEKDAY", "ATTACHMENTS_MAX_SEND",
    -- Functions
    "ButtonFrameTemplate_HidePortrait", "ClearCursor", "CreateDataProvider", "CreateFrame",
    "CreateScrollBoxListLinearView", "IsShiftKeyDown", "ProfessionsFrame", "QuestMapLogTitleButton_CreateContextMenu", "QuestObjectiveTracker", "GameTooltip_Hide", "GetCursorInfo", "GetCursorPosition",
    "GetAverageItemLevel", "GetGuildInfo", "GetGuildRosterInfo", "GetInstanceInfo", "GetNumGuildMembers", "GuildControlGetNumRanks",
    "GuildControlGetRankName", "GetNormalizedRealmName", "GetNumGroupMembers", "GetNumSavedInstances", "GetSavedInstanceInfo", "RequestRaidInfo", "GetNumSpecGroups", "GetProfessionInfo", "GetProfessions", "GetRealmName",
    "GetSendMailItem", "GetServerTime", "GetTime", "InCombatLockdown", "LoggingCombat", "IsInGroup", "IsInGuild", "IsInRaid",
    "IsModifiedClick", "PanelTemplates_SetNumTabs", "PanelTemplates_SetTab",
    "PanelTemplates_TabResize", "StaticPopup_ShowCustomGenericConfirmation",
    "StaticPopup_ShowCustomGenericInputBox", "UnitClass",
    "UnitGUID", "UnitIsFeignDeath", "UnitIsGroupLeader", "UnitIsInMyGuild", "UnitLevel", "UnitName", "date", "hooksecurefunc", "issecretvalue",
    "strtrim", "time", "tinsert",
}
