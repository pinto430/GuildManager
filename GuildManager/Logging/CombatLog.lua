-- Turns the game's own combat log on and off, for uploading to Warcraft Logs afterwards.
--
-- The game writes the file (Logs\WoWCombatLog...txt). Addons can't read or send it. A log the
-- player started themselves is only stopped when they say so.
local _, ns = ...

local CombatLog = {}
ns.CombatLog = CombatLog

local STOP_DELAY = 5 * 60 -- running back after a wipe leaves for a moment
local RETRY_DELAY = 11 -- the game allows 5 calls in 10 seconds, shared by all addons
local CHECK_INTERVAL = 10 -- asking whether the log is on counts as a call too
-- What applies to raids and dungeons. setting: whether the player wants them recorded. pause: how
-- long a log they stopped stays off.
local KINDS = {
    raid = { name = "raid", setting = "recordCombatLog", pause = 6 * 60 * 60 },
    party = { name = "dungeon", setting = "recordDungeonLog", pause = 60 * 60 },
}

local leftAt -- when we left the raid or dungeon, while still logging
local isRecording, askedAt = false, nil -- what the game last told us, and when
local isCalling = false -- whether the call to the game is ours
local isRestarting = false -- off for a moment, to be turned on again

-- Calls the game's function. Returns nil if it refused because of too many calls.
local function Log(state)
    local result
    isCalling = true
    if state == nil then result = LoggingCombat() else result = LoggingCombat(state) end
    isCalling = false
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
        ns.Print("Warcraft Logs needs Advanced Combat Logging. Turn it on in the Logging tab.")
    end
end

local function SayBusy()
    ns.Print("The game only allows a few changes to the combat log at a time. Try again in 10 seconds.")
end

local function SayStopped()
    ns.Print("Stopped recording. To share it, upload the newest WoWCombatLog file from the game's Logs folder to "
        .. "Warcraft Logs. The link to a raid's log can go under Raids > History.")
end

-- The kind of place the log was started for, if it should stop by itself. The first 0.6.0 saved true for raids.
local function StartedFor()
    local kind = ns.db.startedLog
    return KINDS[kind == true and "raid" or kind]
end

-- Whether the player paused the log, to go on later.
local function IsHeld()
    local pause = ns.db.logPause
    return pause ~= nil and pause.resumes == true and pause.guid == UnitGUID("player") and pause.ends > ns.Now()
end

-- "on", "paused" or "off", as far as we know without asking the game.
function CombatLog.State()
    if isRecording or isRestarting then return "on" end
    return IsHeld() and "paused" or "off"
end

local function Start(here)
    if isRestarting then return end
    local isLogging = Log()
    if isLogging == false then isLogging = Log(true) and "started" end
    if not isLogging then
        ns.Soon(RETRY_DELAY, Retry)
    elseif isLogging == "started" then
        ns.db.startedLog = here.type
        ns.Print(("Recording the combat log of this %s."):format(KINDS[here.type].name))
        WarnIfBasic()
    elseif StartedFor() then
        ns.db.startedLog = here.type -- from one place straight into another
    end
end

local function Stop()
    local wasLogging = Log()
    if wasLogging == nil or wasLogging and Log(false) == nil then
        ns.Soon(RETRY_DELAY, Retry)
        return
    end
    local wasHeld = IsHeld()
    ns.db.startedLog, leftAt, isRestarting = nil, nil, false
    if wasHeld then ns.db.logPause.resumes = nil end
    if wasLogging or wasHeld then
        SayStopped()
        ns.Fire("changed")
    end
end

-- Whether the player stopped the log in this place. Then it stays off when they run back in.
local function IsPaused(map)
    local pause = ns.db.logPause
    return pause ~= nil and pause.map == map and pause.guid == UnitGUID("player") and pause.ends > ns.Now()
end

function CombatLog.Check()
    local here = ns.InstanceHere()
    if here == false then return end
    local started = StartedFor()
    if here and ns.db[KINDS[here.type].setting] then
        leftAt = nil
        if not IsPaused(here.map) then Start(here) end
    elseif started then
        leftAt = leftAt or GetTime()
        local wait = ns.db[started.setting] and leftAt + STOP_DELAY - GetTime() or 0
        if wait > 0 then ns.Soon(wait, CombatLog.Check) else Stop() end
    end
end

-- Whether the log is on, also if the player or another addon started it.
function CombatLog.IsRecording()
    if not askedAt or GetTime() - askedAt >= CHECK_INTERVAL then
        askedAt = GetTime() -- also if refused, to not make it worse
        isCalling = true
        local result = LoggingCombat()
        isCalling = false
        if result ~= nil then isRecording = result end
    end
    return isRecording
end

-- "raid" or "dungeon" if the current log stops by itself after leaving it, or nil.
function CombatLog.StopsAfter()
    local started = StartedFor()
    return started and started.name
end

-- What to remember of a log that the player stops here.
local function NewPause(here, kind, resumes)
    return {
        map = here and here.map, guid = UnitGUID("player"), ends = ns.Now() + (kind or KINDS.raid).pause,
        resumes = resumes,
    }
end

-- Starts or stops the log because the player asked. Works anywhere. Also ends a pause.
function CombatLog.SetRecording(isWanted)
    if Log(isWanted) == nil then
        SayBusy()
        return false
    end
    local here = ns.InstanceHere() or nil
    local kind = here and KINDS[here.type]
    leftAt, isRestarting = nil, false
    if isWanted then
        ns.db.logPause = nil
        ns.db.startedLog = kind and ns.db[kind.setting] and here.type or nil
        ns.Print(ns.db.startedLog and ("Recording the combat log of this %s."):format(kind.name)
            or "Recording the combat log until you stop it or log out.")
        WarnIfBasic()
    else
        ns.db.startedLog = nil
        ns.db.logPause = kind and NewPause(here, kind) or nil
        SayStopped()
    end
    ns.Fire("changed")
    return true
end

-- Turns the log off until the player resumes it with SetRecording(true). startedLog stays, so a pause
-- also ends 5 minutes after leaving, if the log would have.
function CombatLog.Pause()
    if Log(false) == nil then
        SayBusy()
        return false
    end
    local here = ns.InstanceHere() or nil
    isRestarting = false
    ns.db.logPause = NewPause(here, here and KINDS[here.type], true)
    ns.Fire("changed")
    return true
end

local function FinishRestart()
    if not isRestarting then return end
    if Log(true) == nil then
        ns.Soon(RETRY_DELAY, FinishRestart)
        return
    end
    isRestarting = false
    ns.Print("Started a new recording. Fights from now on are a new run in the Logging tab.")
    ns.Fire("changed")
end

-- Ends the recording and starts another. The game goes on writing to the same file, but each start leaves a
-- header there, by which tools/log-viewer tells them apart.
function CombatLog.StartNew()
    if isRestarting then return end
    if CombatLog.State() == "on" then
        isRestarting = true
        if Log(false) == nil then
            isRestarting = false
            SayBusy()
            return
        end
        ns.Fights.StartNewRun()
        FinishRestart()
    elseif CombatLog.SetRecording(true) then
        ns.Fights.StartNewRun()
    end
end

local function AskAgain()
    askedAt = nil
    CombatLog.IsRecording()
    ns.Fire("changed")
end

-- Notices /combatlog and other addons.
hooksecurefunc("LoggingCombat", function(state)
    if not isCalling and state ~= nil then ns.Soon(0.5, AskAgain) end
end)

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", CombatLog.Check)
