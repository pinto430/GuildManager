-- Turns the game's own combat log on and off, for uploading to Warcraft Logs afterwards.
--
-- The game writes the file (Logs\WoWCombatLog...txt). Addons can't read or send it. A log the
-- player started themselves is only stopped when they say so.
local _, ns = ...

local CombatLog = {}
ns.CombatLog = CombatLog

local STOP_DELAY = 5 * 60 -- running back after a wipe leaves the raid for a moment
local RETRY_DELAY = 11 -- the game allows 5 calls in 10 seconds, shared by all addons
local CHECK_INTERVAL = 10 -- asking whether the log is on counts as a call too
local PAUSE_TIME = 6 * 60 * 60

local leftAt -- when we left the raid, while still logging
local isRecording, askedAt = false, nil -- what the game last told us, and when

-- Calls the game's function. Returns nil if it refused because of too many calls.
local function Log(state)
    local result
    if state == nil then result = LoggingCombat() else result = LoggingCombat(state) end
    if result == nil then return nil end
    askedAt = GetTime()
    if isRecording ~= result then
        isRecording = result
        ns.Fire("changed")
    end
    return result
end

-- Its own function, so that a pending stop doesn't swallow it (see ns.Soon).
local function Retry() CombatLog.Check() end

function CombatLog.IsAdvanced()
    return C_CVar.GetCVarBool("advancedCombatLogging") == true
end

-- Tells whoever is recording if their log will lack what Warcraft Logs needs.
local function WarnIfBasic()
    if not CombatLog.IsAdvanced() then
        ns.Print("Warcraft Logs needs Advanced Combat Logging. Turn it on under Raids > Logging.")
    end
end

local function SayStopped()
    ns.Print("Stopped recording. Upload the newest WoWCombatLog file from the game's Logs folder to "
        .. "Warcraft Logs, then add the link under Raids > History.")
end

local function Start()
    local isLogging = Log()
    if isLogging == false then isLogging = Log(true) and "started" end
    if not isLogging then
        ns.Soon(RETRY_DELAY, Retry)
    elseif isLogging == "started" then
        ns.db.startedLog = true
        ns.Print("Recording the combat log of this raid.")
        WarnIfBasic()
    end
end

local function Stop()
    local wasLogging = Log()
    if wasLogging == nil or wasLogging and Log(false) == nil then
        ns.Soon(RETRY_DELAY, Retry)
        return
    end
    ns.db.startedLog, leftAt = nil, nil
    if wasLogging then SayStopped() end
end

-- Whether the player stopped the log in this raid. Then it stays off when they run back in.
local function IsPaused(map)
    local pause = ns.db.logPause
    return pause ~= nil and pause.map == map and pause.guid == UnitGUID("player") and pause.ends > ns.Now()
end

function CombatLog.Check()
    local _, instanceType, _, _, _, _, _, map = GetInstanceInfo()
    if issecretvalue(instanceType) or issecretvalue(map) then return end
    local isWanted = ns.db.recordCombatLog
    if instanceType == "raid" and isWanted then
        leftAt = nil
        if not IsPaused(map) then Start() end
    elseif ns.db.startedLog then
        leftAt = leftAt or GetTime()
        local wait = isWanted and leftAt + STOP_DELAY - GetTime() or 0
        if wait > 0 then ns.Soon(wait, CombatLog.Check) else Stop() end
    end
end

-- Whether the log is on, also if the player or another addon started it.
function CombatLog.IsRecording()
    if not askedAt or GetTime() - askedAt >= CHECK_INTERVAL then
        askedAt = GetTime() -- also if refused, to not make it worse
        local result = LoggingCombat()
        if result ~= nil then isRecording = result end
    end
    return isRecording
end

-- Whether the current log stops by itself after the raid.
function CombatLog.StopsItself()
    return ns.db.startedLog == true
end

-- Starts or stops the log because the player asked. Works anywhere.
function CombatLog.SetRecording(isWanted)
    if Log(isWanted) == nil then
        ns.Print("The game only allows a few changes to the combat log at a time. Try again in 10 seconds.")
        return false
    end
    local _, instanceType, _, _, _, _, _, map = GetInstanceInfo()
    local isRaid = not issecretvalue(instanceType) and not issecretvalue(map) and instanceType == "raid"
    leftAt = nil
    if isWanted then
        ns.db.logPause = nil
        ns.db.startedLog = isRaid and ns.db.recordCombatLog or nil
        ns.Print(ns.db.startedLog and "Recording the combat log of this raid."
            or "Recording the combat log until you stop it or log out.")
        WarnIfBasic()
    else
        ns.db.startedLog = nil
        ns.db.logPause = isRaid and { map = map, guid = UnitGUID("player"), ends = ns.Now() + PAUSE_TIME } or nil
        SayStopped()
    end
    ns.Fire("changed")
    return true
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", CombatLog.Check)
