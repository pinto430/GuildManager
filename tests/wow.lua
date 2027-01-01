-- A small stand-in for the game: several clients in one guild, on one simulated clock.
-- It copies the limits that matter for syncing (size, throttling, lockdown).
-- It does not prove that anything looks right or works in the real client.
local wow = {}

local ADDON = "GuildManager"

-- Some Lua interpreters read the fields of os.time{} as UTC. The game uses local
-- time, so correct the result by whatever os.date and os.time disagree on.
local function LocalTime(fields)
    local value = os.time(fields)
    if not fields then return value end
    return value - (os.time(os.date("*t", value)) - value)
end

local function ReadFile(path)
    local file = assert(io.open(path, "rb"), "cannot open " .. path)
    local text = file:read("*a")
    file:close()
    return (text:gsub("\r\n", "\n"))
end

local function LoadIn(source, name, env)
    if setfenv then -- Lua 5.1, as in the game
        return setfenv(assert(loadstring(source, name)), env)
    end
    return assert(load(source, name, "t", env))
end

local tocFiles = {}
for line in ReadFile("GuildManager/GuildManager.toc"):gmatch("[^\n]+") do
    if line:match("%.lua$") then table.insert(tocFiles, (line:gsub("\\", "/"))) end
end
local sources = {}
for _, file in ipairs(tocFiles) do sources[file] = ReadFile("GuildManager/" .. file) end

-- Packs tables as text, then hex, so message contents survive like Base64 would.
local function Pack(value)
    if type(value) == "table" then
        local out = {}
        for key, child in pairs(value) do table.insert(out, Pack(key) .. Pack(child)) end
        return "t" .. #out .. ":" .. table.concat(out)
    elseif type(value) == "number" then
        return "n" .. ("%.0f"):format(value) .. ":"
    elseif type(value) == "boolean" then
        return value and "b1:" or "b0:"
    end
    assert(type(value) == "string", "cannot pack a " .. type(value))
    return "s" .. #value .. ":" .. value
end

local function Unpack(text, position)
    local kind, number, stop = text:match("^(%a)(%-?%d+):()", position)
    assert(kind, "bad data")
    if kind == "n" then return tonumber(number), stop end
    if kind == "b" then return number == "1", stop end
    if kind == "s" then return text:sub(stop, stop + number - 1), stop + number end
    local result = {}
    for _ = 1, tonumber(number) do
        local key, value
        key, stop = Unpack(text, stop)
        value, stop = Unpack(text, stop)
        result[key] = value
    end
    return result, stop
end

-- Reads JSON without escapes other than those of quotes and backslashes.
local function ReadJSON(text, position)
    assert(position <= #text, "the JSON ends early")
    position = text:find("%S", position)
    local char = text:sub(position, position)
    if char == '"' then
        local stop = position
        repeat
            stop = text:find('["\\]', stop + 1)
            local isEnd = text:sub(stop, stop) == '"'
            if not isEnd then stop = stop + 1 end
        until isEnd
        return (text:sub(position + 1, stop - 1):gsub("\\(.)", "%1")), stop + 1
    elseif char == "[" or char == "{" then
        local result, close, value = {}, char == "[" and "]" or "}", nil
        position = assert(text:find("%S", position + 1))
        while text:sub(position, position) ~= close do
            local key = #result + 1
            if char == "{" then
                key, position = ReadJSON(text, position)
                position = text:find(":", position, true) + 1
            end
            value, position = ReadJSON(text, position)
            result[key] = value
            assert(position <= #text, "the JSON ends early")
            position = text:find("[^%s,]", position)
        end
        return result, position + 1
    end
    local word = text:match("^[%w.+-]+", position)
    return tonumber(word), position + #word
end

local METHODS = {}
local function NewObject(client, kind)
    return setmetatable({ _client = client, _kind = kind, _shown = true, _scripts = {}, _text = "" }, METHODS)
end

local function Run(object, script, ...)
    if object._scripts[script] then object._scripts[script](object, ...) end
end

local METHOD = {}
function METHOD.SetScript(o, name, fn) o._scripts[name] = fn end
function METHOD.HookScript(o, name, fn)
    local old = o._scripts[name]
    o._scripts[name] = function(...) if old then old(...) end fn(...) end
end
function METHOD.RegisterEvent(o, event) o._client.events[event] = o._client.events[event] or {}
    table.insert(o._client.events[event], o) end
function METHOD.SetShown(o, shown)
    shown = shown and true or false
    if o._shown == shown then return end
    o._shown = shown
    Run(o, shown and "OnShow" or "OnHide")
end
function METHOD.Show(o) o:SetShown(true) end
function METHOD.Hide(o) o:SetShown(false) end
function METHOD.IsShown(o) return o._shown end
function METHOD.IsVisible(o) return o._shown and (not o._parent or o._parent:IsVisible()) end
function METHOD.SetText(o, text)
    assert(text == nil or type(text) == "string", "SetText needs text")
    o._text = text or ""
    Run(o, "OnTextChanged", false)
end
function METHOD.GetText(o) return o._text end
function METHOD.GetNumber(o) return tonumber(o._text) or 0 end
function METHOD.SetChecked(o, checked) o._checked = checked end
function METHOD.GetChecked(o) return o._checked end
function METHOD.SetEnabled(o, enabled) o._disabled = not enabled end
function METHOD.IsMouseMotionFocus(o) return o._mouseOver == true end
function METHOD.IsMouseOver(o) return o._mouseOver == true end
function METHOD.SetParent(o, parent) o._parent = parent end
function METHOD.GetWidth() return 100 end
function METHOD.GetFrameLevel() return 1 end
function METHOD.GetLeft() return 0 end
function METHOD.GetHeight() return 100 end
function METHOD.GetCenter() return 0, 0 end
function METHOD.GetEffectiveScale() return 1 end
function METHOD.CreateTexture(o) return o._client.NewFrame("Texture", o) end
function METHOD.CreateFontString(o) return o._client.NewFrame("FontString", o) end
function METHOD.SetDataProvider(o, items)
    o._rows = {}
    for index, row in ipairs(o._pool) do row:SetShown(index <= #items) end
    for index, item in ipairs(items) do
        local row = o._pool[index] or o._client.NewFrame("Button", o)
        o._pool[index], o._rows[index] = row, row
        o._view.init(row, item)
    end
end

wow.usedMethods = {}
METHODS.__index = function(_, key)
    if METHOD[key] then
        wow.usedMethods[key] = true
        return METHOD[key]
    end
    -- Unknown capitalised names are game methods that do nothing here.
    if type(key) == "string" and key:match("^%u%l+%u?%w*$") and not ({ Tabs = 1, Inset = 1, Instructions = 1 })[key] then
        wow.usedMethods[key] = true
        return function() end
    end
end

wow.RESET = 1800000000 + 4 * 86400 -- one of the weekly resets

function wow.NewWorld()
    local world = { now = 1800000000, clients = {}, mail = {}, sent = 0, lossRate = 0, lost = 0, byType = {}, members = {} }

    world.spells = {}
    world.ranks = { "Guild Master", "Officer", "Member" }

    function world.UpdateRoster()
        for _, client in ipairs(world.clients) do
            if client.online then client.Fire("GUILD_ROSTER_UPDATE") end
        end
    end

    -- Also used to promote or demote. rank is 1 for the guild master.
    function world.SetRank(name, rank)
        for _, member in ipairs(world.members) do
            if member.name == name then member.rank = rank return end
        end
        table.insert(world.members, { name = name, rank = rank })
    end

    local function RankOf(name)
        for _, member in ipairs(world.members) do
            if member.name == name then return member.rank end
        end
    end

    -- options: rank (default 2, which can create raids), class, guild, locked, db (saved data)
    function world.Join(name, options)
        options = options or {}
        if options.rank or not RankOf(name) then world.SetRank(name, options.rank or 2) end
        local client = {
            name = name, locked = options.locked or false, online = true, events = {}, timers = {},
            frames = {}, prints = {}, tokens = 10, throttled = 0, missingGlobals = {}, writes = {},
            invited = {}, whispers = {}, itemCounts = {}, itemClasses = { [13510] = 0 }, itemTypes = {}, cvars = { damageMeterEnabled = "1" }, meter = {}, recaps = {},
            level = 60, itemLevel = 55.7, keyring = {}, knownSpells = {}, binds = {}, quests = {}, saved = {},
            professions = {}, drops = {}, quality = {}, settings = {},
        }
        function client.InRaid(unit)
            local index = unit and unit:match("^raid(%d+)$")
            local party = unit and unit:match("^party(%d+)$") -- everyone after ourselves
            return client.raid and (index or party) and client.raid.members[index and tonumber(index) or party + 1]
        end
        local first, surname = name:match("^(%S+) (%S+)$")
        first = first or name
        client.fullName = name

        function client.NewFrame(kind, parent)
            local frame = NewObject(client, kind)
            frame._parent = parent
            table.insert(client.frames, frame)
            return frame
        end

        local function Timer(delay, fn, period)
            local timer = { at = world.now + delay, fn = fn, period = period }
            table.insert(client.timers, timer)
            return timer
        end

        local api = {
            GetServerTime = function() return math.floor(world.now) end,
            -- world.serverShift: how far the server's clock is ahead of the players'.
            C_DateAndTime = { GetServerTimeLocal = function()
                local now = math.floor(world.now)
                local ahead = now - LocalTime(os.date("!*t", now))
                return now + ahead + (world.serverShift or 0)
            end, GetSecondsUntilWeeklyReset = function() return (wow.RESET - math.floor(world.now)) % (7 * 86400) end },
            -- client.saved = { { map, id, ends, killed } }, including those that ended.
            RequestRaidInfo = function() client.Fire("UPDATE_INSTANCE_INFO") end,
            GetNumSavedInstances = function() return #client.saved end,
            GetSavedInstanceInfo = function(index)
                local lock = client.saved[index]
                local left = math.max(0, lock.ends - math.floor(world.now))
                return "Raid", lock.id, left, 9, left > 0, false, 0, true, 20, "", 10, lock.killed, false, lock.map
            end,
            GetTime = function() return world.now - 1700000000 end,
            print = function(text) table.insert(client.prints, text) end,
            strtrim = function(text) return (text:gsub("^%s+", ""):gsub("%s+$", "")) end,
            tinsert = table.insert, date = os.date, time = LocalTime,
            issecretvalue = function(value)
                return client.secret == true and type(value) == "number" and value >= 1000
            end,
            -- client.mail = { { name, item ID, quantity } }, what is attached to the mail being written
            GetSendMailItem = function(slot)
                local item = client.mail and client.mail[slot]
                if item then return item[1], item[2], 1, item[3], 1 end
            end,
            ATTACHMENTS_MAX_SEND = 12,
            hooksecurefunc = function(target, name, fn)
                client.hooks = client.hooks or {}
                client.hooks[fn and name or target] = fn or name
            end,
            QuestMapLogTitleButton_CreateContextMenu = function() end, QuestObjectiveTracker = {},
            ProfessionsFrame = { CraftingPage = { SchematicForm = client.NewFrame("Frame") } },
            IsShiftKeyDown = function() return client.shift == true end,
            -- client.raid = { map, name, leader, members = { { name, class, isGuest } } } while in a raid,
            -- or with kind = "party" in a dungeon, where the first member is the player.
            UnitName = function(unit)
                local member = client.InRaid(unit)
                if member then return member.name:match("^(%S+) ?(%S*)$") end
                return first, surname
            end,
            UnitIsFeignDeath = function() return client.isFeigning or false end,
            UnitGUID = function(unit) return "Player-" .. (client.InRaid(unit) or client).name end,
            UnitIsInMyGuild = function(unit) return not client.InRaid(unit).isGuest end,
            GetInstanceInfo = function()
                if not client.raid then return "Azeroth", "none", 0, "", 0, 0, false, 1 end
                return client.raid.name, client.raid.kind or "raid", client.raid.difficulty or 1, "", 40, 0, false, client.raid.map
            end,
            -- client.professions = { { line, name, rank, recipes = { [id] = learned } } }, with the
            -- index of the open window in client.window. client.linked: it's someone else's.
            GetProfessions = function() return unpack(client.slots or {}, 1, 7) end,
            GetProfessionInfo = function(index)
                local entry = client.professions[index]
                return entry.name, 1, entry.rank, 300, 1, 0, entry.line
            end,
            -- client.logging: whether the combat log is on. client.logCalls: how many calls are left.
            LoggingCombat = function(state)
                if client.logCalls then
                    if client.logCalls == 0 then return nil end
                    client.logCalls = client.logCalls - 1
                end
                if state ~= nil then
                    client.logging = state
                    if client.hooks and client.hooks.LoggingCombat then client.hooks.LoggingCombat(state) end
                end
                return client.logging or false
            end,
            C_CVar = { GetCVarBool = function(name) return client.cvars[name] == "1" end,
                SetCVar = function(name, value) client.cvars[name] = value return true end },
            -- client.meter = { { sessionID, name, durationSeconds, lists = { [type] = sources } } }, where a
            -- source may have spells = { { spellID, totalAmount } }. client.secret: high numbers are hidden.
            C_DamageMeter = {
                IsDamageMeterAvailable = function() return true, "" end,
                GetAvailableCombatSessions = function() return client.meter end,
                GetCombatSessionFromID = function(id, kind)
                    for _, session in ipairs(client.meter) do
                        if session.sessionID == id then
                            return { combatSources = session.lists[kind] or {}, durationSeconds = session.durationSeconds }
                        end
                    end
                end,
                GetCombatSessionSourceFromID = function(id, kind, guid, creature)
                    for _, session in ipairs(client.meter) do
                        for _, source in ipairs(session.sessionID == id and session.lists[kind] or {}) do
                            if source.sourceGUID == guid and source.sourceCreatureID == creature then
                                return { combatSpells = source.spells or {} }
                            end
                        end
                    end
                end,
            },
            -- client.recaps = { [recap ID] = events }, the last one first
            C_DeathRecap = {
                GetRecapEvents = function(id) return client.recaps[id] or {} end,
                GetRecapMaxHealth = function() return 2000 end,
            },
            C_TradeSkillUI = {
                OpenTradeSkill = function(line)
                    for index, entry in ipairs(client.professions) do
                        if entry.line == line then
                            client.window = index
                            client.Fire("TRADE_SKILL_SHOW")
                            return true
                        end
                    end
                    return false
                end,
                IsTradeSkillReady = function() return client.window ~= nil end,
                IsDataSourceChanging = function() return false end,
                IsTradeSkillLinked = function() return client.linked == true end,
                IsTradeSkillGuild = function() return false end,
                IsTradeSkillGuildMember = function() return false end,
                IsNPCCrafting = function() return false end,
                GetBaseProfessionInfo = function() return { professionID = client.professions[client.window].line } end,
                GetChildProfessionInfo = function() return { professionID = 0 } end,
                GetProfessionInfoByRecipeID = function(id)
                    for _, entry in ipairs(client.professions) do
                        if entry.recipes[id] ~= nil then return { professionID = entry.line } end
                    end
                    return { professionID = 0 }
                end,
                GetAllRecipeIDs = function()
                    local ids = {}
                    for id in pairs(client.professions[client.window].recipes) do table.insert(ids, id) end
                    return ids
                end,
                GetRecipeInfo = function(id)
                    return { recipeID = id, learned = client.professions[client.window].recipes[id] }
                end,
                GetRecipeSchematic = function(id)
                    return { icon = 1, outputItemID = id % 2 == 0 and id or nil, reagentSlotSchematics = {
                        { required = true, quantityRequired = 3, reagents = { { itemID = 13510 } } },
                    } }
                end,
            },
            -- client.knownSpells = { [spell ID] = true }
            -- client.quests = { { title, objectives } }, with objectives as the game gives them.
            C_QuestLog = {
                GetNumQuestLogEntries = function() return #client.quests, #client.quests end,
                GetInfo = function(index)
                    local quest = client.quests[index]
                    return { questID = index, title = quest.title, isHeader = quest.objectives == nil }
                end,
                GetTitleForQuestID = function(id) return client.quests[id] and client.quests[id].title end,
                GetQuestObjectives = function(id) return client.quests[id].objectives end,
            },
            C_SpellBook = { IsSpellKnown = function(id) return client.knownSpells[id] == true end },
            C_Spell = {
                GetSpellName = function(id) return world.spells[id] end, GetSpellTexture = function() return 1 end,
                RequestLoadSpellData = function() end,
            },
            C_LootHistory = {
                GetInfoForEncounter = function(id) return { encounterID = id, encounterName = "Boss " .. id } end,
                GetSortedInfoForDrop = function(_, key) return client.drops[key] end,
            },
            GetNumSpecGroups = function() return client.specGroups or 2 end,
            UnitLevel = function() return client.level end,
            GetAverageItemLevel = function() return client.itemLevel + 3, client.itemLevel, 0 end,
            C_Container = {
                GetContainerNumSlots = function(bag) assert(bag == -1, "only the key ring") return #client.keyring end,
                GetContainerItemID = function(_, slot) return client.keyring[slot] end,
            },
            UnitClass = function(unit)
                local member = client.InRaid(unit)
                return "", member and member.class or options.class or "WARRIOR"
            end,
            UnitIsGroupLeader = function() return not client.raid or client.raid.leader == true end,
            GetNormalizedRealmName = function() return "Azeroth" end,
            GetRealmName = function() return "Azeroth" end,
            IsInGuild = function() return options.guild ~= false end,
            GetGuildInfo = function()
                local rank = RankOf(name)
                return "Test Guild", world.ranks[rank], rank - 1
            end,
            GetNumGuildMembers = function() return #world.members end,
            GetGuildRosterInfo = function(index)
                local member = world.members[index]
                local isOnline = false
                for _, other in ipairs(world.clients) do
                    if other.name == member.name and other.online then isOnline = true end
                end
                return member.name, world.ranks[member.rank], member.rank - 1, 60, "", "", "", "", isOnline
            end,
            GuildControlGetNumRanks = function() return #world.ranks end,
            GuildControlGetRankName = function(rank) return world.ranks[rank] end,
            IsInGroup = function() return false end, IsInRaid = function() return client.raid ~= nil and not client.raid.kind end,
            GetNumGroupMembers = function() return client.raid and #client.raid.members or 0 end,
            InCombatLockdown = function() return client.inCombat or false end,
            C_GuildInfo = { GuildRoster = function() end,
                IsGuildOfficer = function() return RankOf(name) <= 2 end },
            C_PartyInfo = { InviteUnit = function(who) table.insert(client.invited, who) end },
            C_AddOns = { IsAddOnLoaded = function() return true end, GetAddOnMetadata = function(_, field) return field == "Version" and (options.version or "1.2.3") or nil end },
            C_Timer = {
                After = function(delay, fn) Timer(delay, fn) end,
                NewTicker = function(period, fn) return Timer(period, fn, period) end,
            },
            C_EncodingUtil = {
                DeserializeJSON = function(text) return (ReadJSON(text, 1)) end,
                SerializeCBOR = Pack, DeserializeCBOR = function(text) return (Unpack(text, 1)) end,
                CompressString = function(text) return text end, DecompressString = function(text) return text end,
                EncodeBase64 = function(text)
                    return (text:gsub(".", function(c) return ("%02x"):format(c:byte()) end))
                end,
                DecodeBase64 = function(text)
                    return (text:gsub("%x%x", function(hex) return string.char(tonumber(hex, 16)) end))
                end,
            },
            Enum = { CraftingReagentType = { Modifying = 0, Basic = 1 }, ItemClass = { Consumable = 0, Container = 1, Weapon = 2, Reagent = 5, Armor = 4, Projectile = 6,
                    Tradegoods = 7, Recipe = 9, Quiver = 11, Questitem = 12 },
                BagIndex = { Keyring = -1 }, CompressionMethod = { Deflate = 0, Zlib = 1, Gzip = 2 },
                DamageMeterType = { DamageDone = 0, HealingDone = 2, Absorbs = 4, Interrupts = 5, Dispels = 6, DamageTaken = 7,
                    AvoidableDamageTaken = 8, Deaths = 9, EnemyDamageTaken = 10 },
                ItemBind = { OnAcquire = 1, OnEquip = 2, Quest = 4, ToWoWAccount = 7, ToBnetAccount = 8 }, SendAddonMessageResult = {
                Success = 0, AddonMessageThrottle = 3, ChannelThrottle = 8, AddOnMessageLockdown = 11,
            } },
            C_ChatInfo = {
                InChatMessagingLockdown = function() return client.locked end,
                RegisterAddonMessagePrefix = function(prefix) assert(#prefix <= 16) end,
                SendAddonMessage = function(prefix, text, channel)
                    assert(#text <= 255, "message too long")
                    assert(channel == "GUILD")
                    if client.locked then return 11 end
                    if client.tokens < 1 then
                        client.throttled = client.throttled + 1
                        return 3
                    end
                    client.tokens = client.tokens - 1
                    world.sent = world.sent + 1
                    local kind = text:sub(1, 1)
                    world.byType[kind] = (world.byType[kind] or 0) + 1
                    table.insert(world.mail, { prefix, text, channel, name })
                    return 0
                end,
            },
            -- Interface
            CreateFrame = function(kind, _, parent, template)
                local frame = client.NewFrame(kind, parent)
                if template == "ButtonFrameTemplate" then frame.Inset = client.NewFrame("Frame", frame) end
                if template == "InputBoxInstructionsTemplate" then
                    frame.Instructions = client.NewFrame("FontString", frame)
                end
                if template and template:match("TabButtonTemplate$") then
                    parent.Tabs = parent.Tabs or {}
                    table.insert(parent.Tabs, frame)
                end
                return frame
            end,
            CreateScrollBoxListLinearView = function()
                return { SetElementExtent = function() end,
                    SetElementExtentCalculator = function(view, fn) view.extent = fn end, SetElementInitializer = function(view, _, init)
                    view.init = init
                end }
            end,
            ScrollUtil = { InitScrollBoxListWithScrollBar = function(box, _, view) box._view, box._pool = view, {} end },
            ScrollBoxConstants = { RetainScrollPosition = true },
            CreateDataProvider = function(items) return items end,
            PanelTemplates_SetTab = function(frame, id) frame.selectedTab = id end,
            PanelTemplates_SetNumTabs = function() end, PanelTemplates_TabResize = function() end,
            ButtonFrameTemplate_HidePortrait = function() end, GameTooltip_Hide = function() end,
            -- client.typed: what the player enters.
            StaticPopup_ShowCustomGenericInputBox = function(data) data.callback(client.typed) end,
            StaticPopup_ShowCustomGenericConfirmation = function(data) data.callback() end,
            ChatFrameUtil = { GetActiveWindow = function() end,
                SendTell = function(who) table.insert(client.whispers, who) end },
            IsModifiedClick = function() return true end, GetCursorInfo = function() return unpack(client.cursor or {}) end,
            ClearCursor = function() client.cursor = nil end, GetCursorPosition = function() return 5, 5 end,
            C_Item = {
                GetItemInfoInstant = function(link)
                    local id = tonumber(link:match("item:(%d+)")) or (link == "Flask of Titans" and 13510 or nil)
                    return id, nil, nil, nil, nil, id and client.itemClasses[id], id and client.itemTypes[id] or 0
                end,
                -- client.binds = { [item ID] = how it binds }. Items not listed aren't loaded yet.
                GetItemInfo = function(id)
                    if not client.binds[id] then return end
                    return "", "", 1, 1, 1, "", "", 1, "", 1, 0, 0, 0, client.binds[id], 0
                end,
                GetItemNameByID = function(id) return id == 13510 and "Flask of Titans" or nil end,
                GetItemIconByID = function() return 1 end, GetItemQualityByID = function(id) return client.quality[id] or 1 end,
                GetItemCount = function(id) return client.itemCounts[id] or 0 end,
            },
            Item = { CreateFromItemID = function() return {
                IsItemDataCached = function() return false end, ContinueOnItemLoad = function(_, fn) fn() end,
            } end },
            ITEM_QUALITY_COLORS = { [1] = { hex = "|cffffffff" } },
            RAID_CLASS_COLORS = { WARRIOR = { WrapTextInColorCode = function(_, text) return text end } },
            ACCEPT = "Accept", CANCEL = "Cancel", CALENDAR_FIRST_WEEKDAY = 1, UISpecialFrames = {}, SlashCmdList = {},
            MinimalSliderWithSteppersMixin = { Label = { Right = 1 } },
            Settings = {
                VarType = { Boolean = 1, Number = 2 },
                RegisterVerticalLayoutCategory = function() return { GetID = function() return 1 end } end,
                RegisterAddOnSetting = function(_, variable, key, saved)
                    local setting = { key = key, saved = saved }
                    client.settings[variable] = setting
                    return { SetValueChangedCallback = function(_, fn) setting.changed = fn end }
                end,
                SetValue = function(variable, value)
                    local setting = client.settings[variable]
                    setting.saved[setting.key] = value
                    if setting.changed then setting.changed() end
                end,
                CreateCheckbox = function() end, CreateSlider = function() end,
                CreateSliderOptions = function() return { SetLabelFormatter = function() end } end,
                RegisterAddOnCategory = function() end, OpenToCategory = function() end,
            },
            GuildManagerDB = options.db, GuildManagerLogData = options.logData,
        }
        api.UIParent, api.Minimap = client.NewFrame("Frame"), client.NewFrame("Frame")
        api.GameTooltip, api.StackSplitFrame = client.NewFrame("Frame"), client.NewFrame("Frame")
        for _, lib in ipairs({ "string", "table", "math", "pairs", "ipairs", "type", "tostring", "tonumber",
            "setmetatable", "select", "next", "pcall", "error", "assert", "unpack" }) do
            api[lib] = _G[lib]
        end
        client.env = setmetatable({}, {
            __index = function(_, key)
                if api[key] == nil then client.missingGlobals[key] = true end
                return api[key]
            end,
            __newindex = function(_, key, value) client.writes[key] = true api[key] = value end,
        })
        client.api = api
        api._G = client.env

        function client.Fire(event, ...)
            for _, frame in ipairs(client.events[event] or {}) do Run(frame, "OnEvent", event, ...) end
        end

        client.ns = {}
        for _, file in ipairs(tocFiles) do
            LoadIn(sources[file], "@" .. file, client.env)(ADDON, client.ns)
        end
        client.Fire("ADDON_LOADED", ADDON)
        client.Fire("PLAYER_LOGIN")
        table.insert(world.clients, client)
        world.UpdateRoster()
        return client
    end

    -- Saved data as it would be on disk.
    function world.Logout(client)
        client.online = false
        return client.api.GuildManagerDB
    end

    function world.Run(seconds)
        local stop = world.now + seconds
        while world.now < stop do
            world.now = world.now + 0.25
            for _, client in ipairs(world.clients) do
                if client.online then
                    client.tokens = math.min(10, client.tokens + 0.25)
                    local due, keep = {}, {}
                    for _, timer in ipairs(client.timers) do
                        if timer.at <= world.now then
                            table.insert(due, timer)
                            if timer.period then
                                timer.at = timer.at + timer.period
                                table.insert(keep, timer)
                            end
                        else
                            table.insert(keep, timer)
                        end
                    end
                    client.timers = keep
                    for _, timer in ipairs(due) do timer.fn() end
                end
            end
            local mail = world.mail
            world.mail = {}
            for _, message in ipairs(mail) do
                for _, client in ipairs(world.clients) do
                    if client.online and not client.locked then
                        if client.name ~= message[4] and math.random() < world.lossRate then
                            world.lost = world.lost + 1
                        else
                            client.Fire("CHAT_MSG_ADDON", message[1], message[2], message[3], message[4])
                        end
                    end
                end
            end
        end
    end
    return world
end

return wow
