-- Sends tables to the guild over the hidden addon channel, and receives them.
--
-- Game limits this works within:
--   * 255 bytes per message, so larger data is split into parts.
--   * About 10 messages at once per addon, then 1 per second.
--   * No addon messages in dungeons, raids, boss fights or PvP matches ("lockdown").
local _, ns = ...

local Comm = {}
ns.Comm = Comm

local PREFIX = "GuildManager4" -- change the number if the message format changes
local HEADER = "^(%u)(%w%w%w%w)(%x%x)(%x%x)(%x%x)" -- type, session, message, part, part count
local PART_SIZE = 240
local MAX_PARTS = 200
local BURST = 8 -- stay under the game's limit of 10
local PART_TIMEOUT = 90
local MAX_ERRORS = 5

local Result = Enum.SendAddonMessageResult

local queue = {} -- each entry: { type, build, parts, nextPart, errors }
local tokens, lastRefill = BURST, 0
local session, messageCount = nil, 0
local partials = {} -- incoming messages still missing parts
local handlers = {}
local locked = false

Comm.lastError = nil
Comm.isConfirmed = false -- true once one of our own messages came back

function Comm.IsLocked()
    return C_ChatInfo.InChatMessagingLockdown() and true or false
end

-- callback(sender, data)
function Comm.Handle(messageType, callback)
    handlers[messageType] = callback
end

local function Encode(messageType, data)
    local ok, text = pcall(function()
        return C_EncodingUtil.EncodeBase64(C_EncodingUtil.CompressString(C_EncodingUtil.SerializeCBOR(data)))
    end)
    if not ok or type(text) ~= "string" then
        Comm.lastError = "could not pack a message"
        return nil
    end
    local count = math.ceil(#text / PART_SIZE)
    if count > MAX_PARTS then
        Comm.lastError = "a message was too large"
        return nil
    end
    messageCount = (messageCount + 1) % 256
    local parts = {}
    for part = 1, count do
        parts[part] = ("%s%s%02x%02x%02x"):format(messageType, session, messageCount, part, count)
            .. text:sub((part - 1) * PART_SIZE + 1, part * PART_SIZE)
    end
    return parts
end

local function Decode(text)
    local ok, data = pcall(function()
        return C_EncodingUtil.DeserializeCBOR(C_EncodingUtil.DecompressString(C_EncodingUtil.DecodeBase64(text)))
    end)
    return ok and type(data) == "table" and data or nil
end

local function Pump()
    local now = GetTime()
    tokens = math.min(BURST, tokens + (now - lastRefill))
    lastRefill = now

    while queue[1] and tokens >= 1 and not Comm.IsLocked() and IsInGuild() do
        local entry = queue[1]
        if not entry.parts then
            -- Built at the last moment, so it's current and can be skipped if no longer needed.
            local data = entry.build()
            entry.parts = data and Encode(entry.type, data) or {}
            entry.nextPart = 1
        end
        local part = entry.parts[entry.nextPart]
        if not part then
            table.remove(queue, 1)
        else
            local result = C_ChatInfo.SendAddonMessage(PREFIX, part, "GUILD")
            if result == Result.Success then
                tokens = tokens - 1
                entry.nextPart = entry.nextPart + 1
                Comm.lastError = nil
            elseif result == Result.AddonMessageThrottle or result == Result.ChannelThrottle then
                tokens = 0
            elseif result == Result.AddOnMessageLockdown then
                return
            else
                Comm.lastError = "the game refused a message (code " .. tostring(result) .. ")"
                entry.errors = (entry.errors or 0) + 1
                tokens = 0
                if entry.errors >= MAX_ERRORS then
                    table.remove(queue, 1)
                end
            end
        end
    end
end

-- build() is called when the message is about to go out. It returns a table, or nil to
-- send nothing. Urgent messages go ahead of waiting ones, but never split one in progress.
function Comm.Send(messageType, build, urgent)
    local entry = { type = messageType, build = build, urgent = urgent }
    local position = #queue + 1
    if urgent then
        position = 1
        while queue[position] and (queue[position].urgent or queue[position].parts) do
            position = position + 1
        end
    end
    table.insert(queue, position, entry)
    Pump()
end

function Comm.QueueLength()
    return #queue
end

-- True while someone else is partway through sending a message of this type.
function Comm.IsReceiving(messageType)
    for _, partial in pairs(partials) do
        if partial.type == messageType then return true end
    end
    return false
end

local function Receive(text, sender)
    local messageType, from, message, part, count = text:match(HEADER)
    if not messageType then return end
    sender = ns.NormalizeName(sender)
    if from == session then
        Comm.isConfirmed = true
        ns.ConfirmPlayerName(sender)
        return
    end
    part, count = tonumber(part, 16), tonumber(count, 16)
    if part < 1 or part > count or count > MAX_PARTS then return end

    local key = sender .. "/" .. from .. message
    local partial = partials[key]
    if not partial or partial.count ~= count or partial.type ~= messageType then
        partial = { type = messageType, count = count, received = 0 }
        partials[key] = partial
    end
    if not partial[part] then
        partial[part] = text:sub(12)
        partial.received = partial.received + 1
    end
    partial.time = GetTime()
    if partial.received < count then return end

    partials[key] = nil
    local data = Decode(table.concat(partial, "", 1, count))
    if data and handlers[messageType] then
        handlers[messageType](sender, data)
    end
end

local function CheckLockdown()
    local nowLocked = Comm.IsLocked()
    if nowLocked == locked then return end
    locked = nowLocked
    -- Drop queued sync traffic, and start a half-sent message over: others will have
    -- given up on it. A fresh comparison runs once the lockdown ends.
    for index = #queue, 1, -1 do
        if queue[index].urgent then
            queue[index].parts = nil
        else
            table.remove(queue, index)
        end
    end
    ns.Fire("lockdown", locked)
end

local function OnTick()
    CheckLockdown()
    local now = GetTime()
    for key, partial in pairs(partials) do
        if now - partial.time > PART_TIMEOUT then
            partials[key] = nil
        end
    end
    Pump()
end

function Comm.Start()
    session = ("%04x"):format(math.random(0, 65535))
    lastRefill = GetTime()
    locked = Comm.IsLocked()
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)

    local events = CreateFrame("Frame")
    events:RegisterEvent("CHAT_MSG_ADDON")
    events:SetScript("OnEvent", function(_, _, prefix, text, channel, sender)
        -- During a lockdown the game may hide these values; even comparing them would fail.
        if issecretvalue(prefix) or issecretvalue(text) or issecretvalue(channel) or issecretvalue(sender) then
            return
        end
        -- Guild channel only: a whisper could come from anyone.
        if prefix == PREFIX and channel == "GUILD" then
            Receive(text, sender)
        end
    end)
    C_Timer.NewTicker(0.5, OnTick)
end
