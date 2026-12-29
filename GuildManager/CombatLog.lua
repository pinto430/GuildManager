-- Turns the game's own combat log on in raids, for uploading to Warcraft Logs afterwards.
--
-- The game writes the file (Logs\WoWCombatLog...txt). Addons can't read or send it. A log the
-- player started themselves is never stopped.
local _, ns = ...

local CombatLog = {}
ns.CombatLog = CombatLog

local STOP_DELAY = 5 * 60 -- running back after a wipe leaves the raid for a moment
local RETRY_DELAY = 11 -- the game allows 5 calls in 10 seconds, shared by all addons

local leftAt -- when we left the raid, while still logging

-- Its own function, so that a pending stop doesn't swallow it (see ns.Soon).
local function Retry() CombatLog.Check() end

-- Tells whoever is recording if their log will lack what Warcraft Logs needs.
local function WarnIfBasic()
    if not C_CVar.GetCVarBool("advancedCombatLogging") then
        ns.Print("Warcraft Logs needs Advanced Combat Logging. Turn it on under Options > Network.")
    end
end

local function Start()
    local isLogging = LoggingCombat()
    if isLogging == false then isLogging = LoggingCombat(true) and "started" end
    if not isLogging then -- refused because of too many calls
        ns.Soon(RETRY_DELAY, Retry)
    elseif isLogging == "started" then
        ns.db.startedLog = true
        ns.Print("Recording the combat log of this raid.")
        WarnIfBasic()
    end
end

local function Stop()
    local wasLogging = LoggingCombat()
    if wasLogging == nil or wasLogging and LoggingCombat(false) == nil then
        ns.Soon(RETRY_DELAY, Retry)
        return
    end
    ns.db.startedLog, leftAt = nil, nil
    if wasLogging then
        ns.Print("Stopped recording. Upload the newest WoWCombatLog file from the game's Logs folder to "
            .. "Warcraft Logs, then add the link under Raids > History.")
    end
end

function CombatLog.Check()
    local _, instanceType = GetInstanceInfo()
    if issecretvalue(instanceType) then return end
    local isWanted = ns.db.recordCombatLog
    if instanceType == "raid" and isWanted then
        leftAt = nil
        Start()
    elseif ns.db.startedLog then
        leftAt = leftAt or GetTime()
        local wait = isWanted and leftAt + STOP_DELAY - GetTime() or 0
        if wait > 0 then ns.Soon(wait, CombatLog.Check) else Stop() end
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", CombatLog.Check)
