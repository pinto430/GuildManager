-- Shared records for the current guild.
--
-- Every record has exactly one author, and only the author changes it. A sign-up is its
-- own record owned by the person signing up, not part of the raid. So two people can
-- never edit the same record, and syncing is simply "keep the highest revision".
--
-- Record fields (short names keep messages small):
--   id  unique ID           k  kind (see DefineKind)
--   a   author's name       p  parent record's ID (sign-ups and offers only)
--   r   revision            e  expiry time; everyone drops the record then
--   x   true if deleted     d  the contents, depending on kind
local _, ns = ...

local Store = {}
ns.Store = Store

Store.BUCKETS = 16 -- records are compared in groups, so only groups that differ are listed

local MAX_RECORDS = 3000
local MAX_LIFETIME = 120 * ns.DAY
local HASH_LIMIT = 2147483647

local kinds = {}
local records -- [id] = record, for the current guild
local digestCache

-- cleanData returns a checked copy of a record's contents, or nil if they are invalid.
function Store.DefineKind(kind, isChild, cleanData, maxLifetime)
    kinds[kind] = { isChild = isChild, cleanData = cleanData, maxLifetime = maxLifetime or MAX_LIFETIME }
end

local function Hash(text)
    local hash = 5381
    for index = 1, #text do
        hash = (hash * 33 + text:byte(index)) % HASH_LIMIT
    end
    return hash
end

function Store.BucketOf(id)
    return Hash(id) % Store.BUCKETS + 1
end

-- Checks a record from outside and returns a clean copy, or nil if it isn't valid.
local function CheckRecord(record)
    if type(record) ~= "table" then return nil end
    local kind = kinds[record.k]
    local id, author, parent = record.id, record.a, record.p
    if not kind or type(id) ~= "string" or #id > 200 then return nil end
    if type(author) ~= "string" or author == "" or #author > 80 or author:find("[|%c]") then return nil end

    -- The author is part of the ID, so nobody can take over someone else's record.
    if kind.isChild then
        if type(parent) ~= "string" or id ~= parent .. ":" .. author then return nil end
    else
        if parent or id:sub(1, #author + 1) ~= author .. "/" or id:find("[:|%c]") then return nil end
    end

    local now = ns.Now()
    local revision = ns.CleanInteger(record.r, 0, 2 ^ 40)
    local expiry = ns.CleanInteger(record.e, 0, 2 ^ 40)
    if not revision or revision < 1 or revision > now + ns.DAY then return nil end
    if not expiry or expiry <= now or expiry > now + kind.maxLifetime then return nil end

    local data = {}
    if not record.x then
        data = type(record.d) == "table" and kind.cleanData(record.d) or nil
        if not data then return nil end
    end
    return {
        id = id, k = record.k, a = author, p = parent, r = revision, e = expiry,
        x = record.x and true or nil, d = data,
    }
end

-- Expired records are dropped by everyone at the same server time.
local function Prune()
    local now = ns.Now()
    for id, record in pairs(records) do
        if type(record) ~= "table" or not record.e or record.e <= now then
            records[id] = nil
            digestCache = nil
        end
    end
end

function Store.Open(guildKey)
    digestCache = nil
    if not guildKey then
        records = nil
        return
    end
    ns.db.guilds[guildKey] = ns.db.guilds[guildKey] or { records = {} }
    records = ns.db.guilds[guildKey].records
    Prune()
end

function Store.IsOpen()
    return records ~= nil
end

function Store.Get(id)
    return records and records[id]
end

-- Live (not deleted or expired) records of a kind, optionally under one parent.
function Store.List(kind, parent)
    local list, now = {}, ns.Now()
    for _, record in pairs(records or {}) do
        if record.k == kind and not record.x and record.e > now and (not parent or record.p == parent) then
            table.insert(list, record)
        end
    end
    return list
end

function Store.NewId()
    local id
    repeat
        id = ("%s/%x%03x"):format(ns.me, ns.Now(), math.random(0, 4095))
    until not records or not records[id]
    return id
end

-- Saves a record of our own and shares it. Returns the record, or nil if it's invalid.
function Store.Put(kind, id, parent, data, expiry)
    if not records then return nil end
    local old = records[id]
    if old and old.a ~= ns.me then return nil end
    local record = CheckRecord({
        id = id, k = kind, a = ns.me, p = parent, d = data,
        r = math.max(ns.Now(), old and old.r + 1 or 0),
        -- The expiry never moves earlier. Otherwise someone who was offline could
        -- bring back an old copy after the newer one expired.
        e = math.max(expiry, old and old.e or 0),
    })
    if not record then return nil end
    records[id] = record
    digestCache = nil
    ns.Sync.Share(id)
    ns.Fire("changed")
    return record
end

-- Deleting leaves a marker behind until expiry, so the record can't come back from
-- someone who was offline.
function Store.Delete(id)
    local old = records and records[id]
    if not old or old.a ~= ns.me or old.x then return end
    records[id] = {
        id = id, k = old.k, a = old.a, p = old.p, e = old.e,
        r = math.max(ns.Now(), old.r + 1), x = true, d = {},
    }
    digestCache = nil
    ns.Sync.Share(id)
    ns.Fire("changed")
end

-- Takes in a record from someone else. Returns the record if it was new or newer,
-- plus the version it replaced.
function Store.Merge(incoming)
    if not records then return nil end
    local record = CheckRecord(incoming)
    if not record then return nil end
    local old = records[record.id]
    if old and old.r >= record.r then return nil end
    if not old then
        local count = 0
        for _ in pairs(records) do count = count + 1 end
        if count >= MAX_RECORDS then return nil end
    end
    records[record.id] = record
    digestCache = nil
    return record, old
end

-- One number per bucket. Equal numbers mean equal contents, whatever the order.
function Store.DigestOf(index)
    local digest = {}
    for bucket = 1, Store.BUCKETS do digest[bucket] = 0 end
    for id, revision in pairs(index) do
        local bucket = Store.BucketOf(id)
        digest[bucket] = (digest[bucket] + Hash(id .. "@" .. ("%.0f"):format(revision))) % HASH_LIMIT
    end
    return digest
end

function Store.Digest()
    Prune()
    if not digestCache then
        digestCache = Store.DigestOf(Store.Index())
    end
    return digestCache
end

-- [id] = revision, for all records or only those in the given set of buckets.
function Store.Index(buckets)
    local index = {}
    for id, record in pairs(records) do
        if not buckets or buckets[Store.BucketOf(id)] then
            index[id] = record.r
        end
    end
    return index
end
