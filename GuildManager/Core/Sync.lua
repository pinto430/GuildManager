-- Keeps every guild member's records the same, with no server or leader.
--
--   H (hello)  "Here is a short summary of what I have." Sent at login and now and then.
--   I (index)  "Yours differs from mine. Here are my record IDs and revisions."
--   W (want)   "Please send these records."
--   D (data)   The records themselves. New changes are sent this way at once.
--
-- Everything goes to the whole guild, so one answer updates everybody. Replies wait a
-- random moment, and are dropped if someone else answers first. That keeps traffic low
-- even with many members online.
--
-- H and I also carry the sender's addon version as v. Someone with a newer one answers an old copy's login.
local _, ns = ...

local Sync = {}
ns.Sync = Sync

local Store, Comm, Version = ns.Store, ns.Comm, ns.Version

local DATA_BYTES = 3000 -- rough size of one data message before compression
local MANUAL_COOLDOWN = 10
local DATA_QUIET = 3 -- after hearing data, wait this long in case the sender has more

local running = false
local generation = 0 -- raised on start and stop, so old timers do nothing
local timers = {}
local peers = {} -- [name] = last heard
local nextHello, lastHello
local lastData = 0 -- when we last received records
local lastMatch -- when we last heard from someone with exactly the same records
local answerPending = false -- true if someone wants to hear from anyone with the same records
local versionPending = false -- true if someone with an older version should hear ours
local pendingBuckets = {} -- buckets we intend to answer with an index
local wants = {} -- [id] = revision to ask for
local offers = {} -- [id] = true, records to send
local live = {} -- [id] = true, our own new changes to send

local function RandomBetween(low, high)
    return low + math.random() * (high - low)
end

-- Runs callback once after a random wait. A second call with the same name is ignored
-- while the first is waiting.
local function Later(name, low, high, callback)
    if timers[name] then return end
    local started = generation
    timers[name] = true
    C_Timer.After(RandomBetween(low, high), function()
        if started ~= generation then return end
        timers[name] = nil
        if not Comm.IsLocked() then callback() end
    end)
end

local function SyncInterval()
    return ns.db.syncMinutes * 60 * RandomBetween(0.8, 1.2)
end

-- With shouldAsk, someone answers even if there is nothing to update. That tells the
-- player at once that syncing works.
local function SendHello(shouldAsk)
    lastHello = GetTime()
    nextHello = lastHello + SyncInterval()
    Comm.Send("H", function()
        versionPending = false
        return { b = Store.Digest(), q = shouldAsk or nil, v = Version.Shared() }
    end)
end

-- Rough size of a record, to keep data messages short.
local function SizeOf(value)
    if type(value) == "table" then
        local size = 2
        for key, child in pairs(value) do
            size = size + SizeOf(key) + SizeOf(child)
        end
        return size
    end
    return type(value) == "string" and #value + 2 or 5
end

-- Takes records out of a set until the message is full. Returns nil if there are none.
local function TakeRecords(set)
    local list, size = {}, 0
    for id in pairs(set) do
        if size >= DATA_BYTES then break end
        set[id] = nil
        local record = Store.Get(id)
        if record then
            table.insert(list, record)
            size = size + SizeOf(record)
        end
    end
    return list[1] and list or nil
end

local function SendOffers()
    -- Someone else is sending data; it may be the same records.
    if Comm.IsReceiving("D") or GetTime() - lastData < DATA_QUIET then
        Later("offers", 1, 5, SendOffers)
        return
    end
    if not next(offers) then return end
    Comm.Send("D", function()
        local list = TakeRecords(offers)
        -- Continue straight away, before anyone else takes over the rest.
        if next(offers) then
            Later("offers", 0, 0, SendOffers)
        end
        return list and { l = list }
    end)
end

local function SendWants()
    if Comm.IsReceiving("D") or Comm.IsReceiving("W") then
        Later("wants", 1, 3, SendWants)
        return
    end
    if not next(wants) then return end
    Comm.Send("W", function()
        local list = wants
        wants = {}
        return next(list) and { i = list }
    end)
end

local function SendIndex()
    if Comm.IsReceiving("I") then
        Later("index", 1, 3, SendIndex)
        return
    end
    if not next(pendingBuckets) then return end
    Comm.Send("I", function()
        local buckets, list = pendingBuckets, {}
        pendingBuckets = {}
        for bucket in pairs(buckets) do table.insert(list, bucket) end
        if not list[1] then return nil end
        versionPending = false
        return { b = list, i = Store.Index(buckets), v = Version.Shared() }
    end)
end

local function Heard(sender, version)
    peers[sender] = GetTime()
    if version == nil then return end
    Version.Heard(version)
    if Version.IsCurrent(version) then versionPending = false end -- they just told everybody
end

Comm.Handle("H", function(sender, message)
    if not running or type(message.b) ~= "table" then return end
    Heard(sender, message.v)
    if message.q == true and Version.IsOlder(message.v) then
        versionPending = true
        Later("version", 7, 12, function() -- after the other answers, which may do
            if versionPending then SendHello() end
        end)
    end
    local mine, differs = Store.Digest(), false
    for bucket = 1, Store.BUCKETS do
        if message.b[bucket] ~= mine[bucket] then
            pendingBuckets[bucket] = true
            differs = true
        end
    end
    if message.q ~= true then
        answerPending = false -- this one does as an answer for everybody
    elseif not differs then
        answerPending = true
        Later("answer", 1, 5, function()
            if answerPending then SendHello() end
            answerPending = false
        end)
    end
    if differs then
        Later("index", 1, 6, SendIndex)
    else
        -- They just told everyone what we would have said, so our own hello can wait.
        lastMatch = GetTime()
        nextHello = lastMatch + SyncInterval()
    end
end)

Comm.Handle("I", function(sender, message)
    if not running or type(message.b) ~= "table" or type(message.i) ~= "table" then return end
    Heard(sender, message.v)
    local buckets = {}
    for _, bucket in pairs(message.b) do
        buckets[bucket] = true
        pendingBuckets[bucket] = nil -- this index already gets everyone comparing
    end
    for id, revision in pairs(Store.Index(buckets)) do
        local theirs = message.i[id]
        if type(theirs) ~= "number" or theirs < revision then
            offers[id] = true
        end
    end
    for id, revision in pairs(message.i) do
        if type(id) == "string" and type(revision) == "number" then
            local record = Store.Get(id)
            if not record or record.r < revision then
                wants[id] = revision
            end
        end
    end
    if next(offers) then Later("offers", 1, 6, SendOffers) end
    if next(wants) then Later("wants", 0.5, 4, SendWants) end
end)

Comm.Handle("W", function(sender, message)
    if not running or type(message.i) ~= "table" then return end
    Heard(sender)
    for id, revision in pairs(message.i) do
        if type(id) == "string" and type(revision) == "number" then
            local record = Store.Get(id)
            if record and record.r >= revision then
                offers[id] = true
            end
            -- The answer goes to everyone, so there's no need to ask for it too.
            if wants[id] and wants[id] <= revision then
                wants[id] = nil
            end
        end
    end
    if next(offers) then Later("offers", 0.5, 5, SendOffers) end
end)

Comm.Handle("D", function(sender, message)
    if not running or type(message.l) ~= "table" then return end
    Heard(sender)
    lastData = GetTime()
    local changed = false
    for _, incoming in pairs(message.l) do
        local record, old = Store.Merge(incoming)
        if record then
            changed = true
            ns.Fire("received", record, old, message.n == true)
        end
        if type(incoming) == "table" and type(incoming.id) == "string" and type(incoming.r) == "number" then
            local mine = Store.Get(incoming.id)
            if mine and mine.r <= incoming.r then offers[incoming.id] = nil end
            if wants[incoming.id] and wants[incoming.id] <= incoming.r then wants[incoming.id] = nil end
        end
    end
    if changed then ns.Fire("changed") end
end)

local function SendLive()
    Comm.Send("D", function()
        local list = TakeRecords(live)
        if next(live) then
            Later("live", 0, 0, SendLive)
        end
        return list and { l = list, n = true }
    end, true)
end

-- Sends one of our own changes right away. Quick edits in a row are combined.
function Sync.Share(id)
    if not running then return end
    live[id] = true
    Later("live", 0.2, 0.3, SendLive)
end

local function OnTick()
    if running and not Comm.IsLocked() and GetTime() >= nextHello then
        SendHello(lastMatch == nil)
    end
end

function Sync.Start()
    Sync.Stop()
    running = true
    lastHello = nil
    -- Wait a little at login, when the game itself is busy.
    nextHello = GetTime() + RandomBetween(4, 10)
    if not Sync.ticker then
        Sync.ticker = C_Timer.NewTicker(1, OnTick)
    end
end

function Sync.Stop()
    running = false
    generation = generation + 1
    timers, peers, pendingBuckets, wants, offers, live = {}, {}, {}, {}, {}, {}
    lastMatch, answerPending, versionPending = nil, false, false
end

-- Compares with the guild now. Returns false if that isn't possible at the moment.
function Sync.Now()
    if not running or Comm.IsLocked() then return false end
    if not lastHello or GetTime() - lastHello >= MANUAL_COOLDOWN then
        SendHello(true)
    end
    return true
end

ns.On("lockdown", function(isLocked)
    if not running then return end
    if isLocked then
        pendingBuckets, wants, offers = {}, {}, {}
    else
        -- Catch up on what we missed, and send what we changed meanwhile.
        nextHello = GetTime() + RandomBetween(2, 8)
        local id = next(live)
        if id then Sync.Share(id) end
    end
    ns.Fire("changed")
end)

-- Members with the addon heard from this session.
function Sync.PeerCount()
    local count = 0
    for _ in pairs(peers) do count = count + 1 end
    return count
end

-- Since someone had exactly the same records as us. nil if that hasn't happened yet.
function Sync.MinutesSinceMatch()
    return lastMatch and math.floor((GetTime() - lastMatch) / 60)
end

function Sync.StatusText()
    if not ns.guildKey then return "You are not in a guild." end
    if Comm.IsLocked() then return "Sync is paused: the game blocks it here. It resumes when you leave." end
    if Comm.lastError then return "Sync problem: " .. Comm.lastError .. "." end
    if Comm.QueueLength() > 0 then return "Syncing..." end
    local count, minutes = Sync.PeerCount(), Sync.MinutesSinceMatch()
    if count == 0 then return "No other guild members with this addon seen yet." end
    local text = ns.Count(count, "guild member") .. " with this addon seen this session."
    if minutes then
        text = ("%s Last confirmed in sync %d min ago."):format(text, minutes)
    end
    return text
end
