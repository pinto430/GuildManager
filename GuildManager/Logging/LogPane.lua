-- Logging tab: controls for the combat log, and stats of fights in raids, dungeons and the open world.
local _, ns = ...

local UI, CombatLog, Fights = ns.UI, ns.CombatLog, ns.Fights

local LIST_WIDTH = 270
-- Left edges of the columns: rank, name, total, per second, share, of best. Deaths have one wide
-- column from the fourth on.
local COLUMNS = { 8, 32, 186, 262, 346, 410 }

local function Number(value)
    if value >= 1000000 then return ("%.2fM"):format(value / 1000000) end
    if value >= 10000 then return ("%.1fK"):format(value / 1000) end
    return ("%.0f"):format(value)
end

local function Length(seconds)
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end

local function Result(fight)
    return fight.k and ns.Green("Kill") or "|cffff6060Wipe|r"
end

-- "5 kills, 1 wipe", or "12 fights" in the open world
local function RunResult(run)
    if run.o then return ns.Count(#run.fights, "fight") end
    local text = ns.Count(run.kills, "kill")
    return run.wipes > 0 and text .. ", " .. ns.Count(run.wipes, "wipe") or text
end

-- Changes one of the game's own options for the player.
local function TurnOn(cvar)
    C_CVar.SetCVar(cvar, "1")
    if not C_CVar.GetCVarBool(cvar) then ns.Print("The game didn't allow that. Turn it on in the game's Options.") end
    ns.Fire("changed")
end

local function CreateControls(pane)
    local controls = CreateFrame("Frame", nil, pane)
    controls:SetHeight(84)
    controls.toggle = UI.Button(controls, "", 130, function()
        CombatLog.SetRecording(not CombatLog.IsRecording())
    end)
    controls.toggle:SetPoint("TOPLEFT", 10, -8)
    local small = UI.Button(controls, "Control Panel", 110, ns.ToggleLogControls)
    small:SetPoint("TOPRIGHT", -10, -8)
    local add = UI.Button(pane, "Add log data", 90, function()
        UI.AskPaste("Add log data", "Click in the box and press Ctrl+V. It is added at once.", "Add", function(text)
            local added, known, unmatched = ns.LogData.Add(text)
            if text == "" then return "Nothing was pasted yet. Copy it in the log viewer first." end
            if not added then return "That isn't text from the log viewer's Copy for addon, or it's incomplete." end
            ns.Print(ns.LogData.Summary(added, known, unmatched))
        end)
    end)
    add:SetPoint("TOPLEFT", 182, -88)
    UI.Tooltip(add, function()
        GameTooltip:SetText("Add log data")
        GameTooltip:AddLine("Adds timelines and uptimes of boss fights. Open the combat log in the log viewer, press "
            .. "Copy for addon, and paste the text here.", 1, 1, 1, true)
    end)
    controls.status = UI.Label(controls, "", "GameFontHighlight")
    controls.status:SetPoint("LEFT", controls.toggle, "RIGHT", 10, 0)
    controls.raids = UI.SettingBox(controls, "Record raids automatically", "recordCombatLog")
    controls.raids:SetPoint("TOPLEFT", 8, -34)
    controls.dungeons = UI.SettingBox(controls, "Record dungeons automatically", "recordDungeonLog")
    controls.dungeons:SetPoint("TOPLEFT", 200, -34)
    controls.stats = UI.SettingBox(controls, "Keep stats of fights", "recordFights")
    controls.stats:SetPoint("TOPLEFT", 412, -34)
    controls.world = UI.SettingBox(controls, "Also in the open world", "recordWorldFights")
    controls.world:SetPoint("TOPLEFT", 574, -34)
    UI.Tooltip(controls.world, function()
        GameTooltip:SetText("Also in the open world")
        GameTooltip:AddLine("Keeps your own stats of fights outside of raids and dungeons, such as questing or a "
            .. "training dummy.", 1, 1, 1, true)
    end)
    controls.fix = UI.Button(controls, "Turn on", 70, function() TurnOn(controls.cvar) end)
    controls.fix:SetPoint("TOPLEFT", 10, -60)
    controls.warning = UI.Line(controls, "GameFontNormalSmall")
    controls.warning:SetWidth(680)

    function controls:Refresh()
        local isRecording, place = CombatLog.IsRecording(), CombatLog.StopsAfter()
        local isPaused = CombatLog.State() == "paused"
        self.toggle:SetText(isRecording and "Stop recording" or isPaused and "Resume recording" or "Start recording")
        self.status:SetText(isPaused and ns.Yellow("The combat log is paused.")
            or not isRecording and ns.Grey("The combat log is off.")
            or ns.Green("Recording the combat log.") .. " " .. (place
                and ("Stops 5 minutes after you leave the %s."):format(place) or "Runs until you stop it or log out."))
        self.raids:SetChecked(ns.db.recordCombatLog)
        self.dungeons:SetChecked(ns.db.recordDungeonLog)
        self.stats:SetChecked(ns.db.recordFights)
        self.world:SetChecked(ns.db.recordWorldFights)
        self.world:SetEnabled(ns.db.recordFights)

        local problem = ns.db.recordFights and Fights.MeterProblem()
        self.cvar = nil
        local text = "To share a log, upload the newest file in the game's Logs folder to Warcraft Logs. "
            .. "Raids > History can keep the link."
        if (isRecording or ns.db.recordCombatLog or ns.db.recordDungeonLog) and not CombatLog.IsAdvanced() then
            self.cvar, text = "advancedCombatLogging", "Warcraft Logs needs the game's Advanced Combat Logging."
        elseif problem == "off" then
            self.cvar, text = "damageMeterEnabled", "Stats come from the game's own damage meter, which is off."
        elseif problem then
            text = "Stats come from the game's own damage meter, which isn't available right now."
        end
        self.fix:SetShown(self.cvar ~= nil)
        self.warning:SetPoint("TOPLEFT", self.cvar and 88 or 12, -65)
        self.warning:SetText(text)
    end
    return controls
end

-- A row is a run { run }, or below the open one its fights { run, fight }.
local function CreateFightRow(pane)
    return function(row)
        UI.MakeSelectable(row)
        row.result = UI.Label(row, "", "GameFontHighlightSmall")
        row.result:SetPoint("TOPRIGHT", -8, -6)
        row.band = row:CreateTexture(nil, "BACKGROUND")
        row.band:SetAllPoints()
        row.band:SetColorTexture(1, 1, 1, 0.08)
        row.title = UI.Line(row, "GameFontNormal")
        row.info = UI.Line(row, "GameFontDisableSmall")
        row.info:SetPoint("TOPRIGHT", -8, -21)
        row:SetScript("OnClick", function()
            local item = row.item
            -- Another click on an open run that is selected closes it.
            local closes = not item.fight and not pane.fight and pane.runID == item.run.id
            pane.isClosed = closes and not pane.isClosed
            pane.runID, pane.fight = item.run.id, item.fight
            pane:Refresh()
        end)
    end
end

local function UpdateFightRow(pane)
    return function(row, item)
        local run, fight = item.run, item.fight
        local left = fight and 26 or 8
        row.selected:SetShown(run.id == pane.runID and fight == pane.fight)
        row.band:SetShown(not fight)
        row.title:SetPoint("TOPLEFT", left, -5)
        row.title:SetPoint("TOPRIGHT", -80, -5)
        row.info:SetPoint("TOPLEFT", left, -21)
        if fight then
            row.title:SetText(fight.n)
            row.result:SetText(not fight.e and Length(fight.l) or Result(fight) .. " " .. Length(fight.l))
            row.info:SetText(date("%H:%M", fight.at) .. (fight.log and ", with log data" or ""))
        else
            row.title:SetText((item.isOpen and "-  " or "+  ") .. run.z)
            row.result:SetText(not run.o and run.size > 0 and (run.kind == "raid" and ns.Orange("Raid of " .. run.size)
                or ns.Grey(ns.Count(run.size, "player"))) or "")
            row.info:SetText(ns.FormatDate(run.at) .. ", " .. RunResult(run))
        end
    end
end

local MAX_TOOLTIP = 8 -- players or enemies

local function ShowPlayerTooltip(pane, row)
    local fight, player, metric = pane.shown, row.item.player, Fights.Metric(pane.metric.value)
    GameTooltip:SetText(player.n)
    for _, other in ipairs(Fights.METRICS) do
        local value = player[other.key] or 0
        GameTooltip:AddDoubleLine(other.name, Number(value) .. (other.isRate
            and (" (%s per second)"):format(Number(Fights.PerSecond(fight, value))) or ""), 1, 1, 1, 1, 1, 1)
    end
    local spells = Fights.Spells(player, metric.key)
    if spells[1] then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Top spells")
        for _, spell in ipairs(spells) do
            GameTooltip:AddDoubleLine(Fights.SpellName(spell.id), ("%s (%.0f%%)"):format(Number(spell.amount),
                100 * spell.amount / player[metric.key]), 1, 1, 1, 1, 1, 1)
        end
    end
    local split = metric.key == "d" and player.d and Fights.Split(fight, player) or {}
    if split[1] then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Damage by target")
        for index = 1, math.min(#split, MAX_TOOLTIP) do
            GameTooltip:AddDoubleLine(split[index].enemy, ("%s (%.0f%%)"):format(Number(split[index].amount),
                100 * split[index].amount / player.d), 1, 1, 1, 1, 1, 1)
        end
    end
    if row.item.ofBest then
        GameTooltip:AddLine(" ")
        local best, who, where = Fights.Best(fight, metric.key, player.c)
        GameTooltip:AddLine(("Best of this class on a kill: %s per second, by %s, %s"):format(Number(best), who,
            ns.FormatDate(where.at)), 1, 0.82, 0, true)
        local own, _, when = Fights.Best(fight, metric.key, nil, player.n)
        if own then
            GameTooltip:AddLine(("Their own best on a kill: %s per second, %s"):format(Number(own),
                ns.FormatDate(when.at)), 1, 0.82, 0, true)
        end
    end
end

local function ShowSpellTooltip(_, row)
    local spell = row.item.spell
    GameTooltip:SetSpellByID(spell.i)
    if spell.u then GameTooltip:AddLine("From " .. (spell.u == "" and "several enemies" or spell.u), 1, 0.82, 0) end
    if spell.o then GameTooltip:AddLine("The game marks this as avoidable.", 1, 0.82, 0) end
end

local function ShowEnemyTooltip(_, row)
    local enemy = row.item.enemy
    GameTooltip:SetText(enemy.n)
    if not enemy.p or not enemy.p[1] then
        GameTooltip:AddLine("Select a single fight to see who hit it most.", 1, 1, 1, true)
        return
    end
    GameTooltip:AddLine("Most damage by")
    for index = 1, math.min(#enemy.p, MAX_TOOLTIP) do
        local attacker = enemy.p[index]
        GameTooltip:AddDoubleLine(UI.PlayerName(attacker.n, attacker.c), ("%s (%.0f%%)"):format(Number(attacker.a),
            100 * attacker.a / enemy.a), 1, 1, 1, 1, 1, 1)
    end
end

-- "Shadow Bolt, Darkmaster Gandling"
local function HitText(hit)
    return hit.u and hit.n .. ", " .. hit.u or hit.n
end

local function ShowDeathTooltip(pane, row)
    local death = row.item.death
    local fight = death.f or pane.shown
    GameTooltip:SetText(death.n)
    GameTooltip:AddLine(death.t and ("%s, %s into the fight"):format(fight.n, Length(death.t)) or fight.n, 1, 1, 1)
    GameTooltip:AddLine(" ")
    if not death.h[1] then
        GameTooltip:AddLine("The game kept no details of this death.", 1, 1, 1, true)
        return
    end
    GameTooltip:AddLine("Last hits, the deadly one first")
    for _, hit in ipairs(death.h) do
        GameTooltip:AddDoubleLine((hit.b and ("-%.1fs  "):format(hit.b) or "") .. HitText(hit),
            (hit.a and Number(hit.a) or "") .. (hit.l and (" at %d%% health"):format(hit.l) or ""), 1, 1, 1, 1, 1, 1)
    end
end

local function ShowTryTooltip(pane, row)
    local try = row.item.try
    GameTooltip:SetText(try.n)
    GameTooltip:AddLine(("%s, %s into the fight"):format((try.f or pane.shown).n, Length(try.t or 0)), 1, 1, 1)
    GameTooltip:AddLine(("%s on %s: %s"):format(try.s, try.e, try.r), 1, 1, 1, true)
end

local COUNTED = "Counts casts cut off by an ability such as Kick, Shield Bash or Earth Shock. The game doesn't count "
    .. "casts stopped by a stun. Kicks that interrupted nothing are under Missed interrupts."

-- What the menu offers besides a number per player. names are the column headers.
local VIEWS = {
    targets = {
        names = { "", "Enemy", "Total", "Per second", "Share", "" },
        rows = Fights.Targets, tooltip = ShowEnemyTooltip, empty = "The game had no damage by target for this fight.",
    },
    hurt = {
        names = { "", "Spell", "Total", "Per second", "Share", "Avoidable" },
        rows = Fights.Hurt, tooltip = ShowSpellTooltip, empty = "The game had no spells that hurt the group.",
    },
    deaths = {
        names = { "", "Player", "Time", "Killed by", "", "" },
        rows = Fights.Deaths, tooltip = ShowDeathTooltip, empty = "Nobody died.",
    },
    missed = {
        names = { "", "Player", "Time", "Ability", "", "" },
        rows = Fights.Missed, tooltip = ShowTryTooltip, empty = "No interrupt was missed.",
        note = "\"Stopped nothing\": it landed, but there was no cast to cut off. Earth Shock and Feral Charge are "
            .. "listed only if the enemy was casting.",
    },
    -- Drawn by LogChart instead of listed.
    timeline = { isChart = true, note = "Point at the chart for the numbers of a moment." },
    power = { isChart = true, note = "Point at the chart for the numbers of a moment." },
    enemies = { isChart = true, note = "Orange: debuffs. Blue: buffs. Behind them, the time up and how often gained." },
    players = { isChart = true, note = "Orange: debuffs. Blue: buffs. Behind them, the time up and how often gained." },
}

local function CreateMenu()
    local options = { { title = "Per player" } }
    for _, metric in ipairs(Fights.METRICS) do table.insert(options, { key = metric.key, name = metric.name }) end
    table.insert(options, { title = "Whole group" })
    table.insert(options, { key = "targets", name = "Damage by target" })
    table.insert(options, { key = "hurt", name = "What hurt us" })
    table.insert(options, { key = "deaths", name = "Causes of death" })
    table.insert(options, { title = "From the combat log" })
    table.insert(options, { key = "missed", name = "Missed interrupts" })
    table.insert(options, { key = "timeline", name = "Timeline: health" })
    table.insert(options, { key = "power", name = "Timeline: mana" })
    table.insert(options, { key = "enemies", name = "Uptime on enemies" })
    table.insert(options, { key = "players", name = "Uptime on players" })
    return options
end

local function RowName(item)
    local player = item.player or item.death or item.try
    if player then return UI.PlayerName(player.n, player.c) end
    return item.enemy and item.enemy.n or Fights.SpellName(item.spell.i)
end

local function UpdateRow(row, item)
    local cells, death, try = row.cells, item.death, item.try
    local timed = death or try
    cells[1]:SetText(tostring(item.rank))
    cells[2]:SetText(RowName(item))
    cells[3]:SetText(timed and (timed.t and Length(timed.t) or "") or Number(item.value))
    cells[4]:SetText(item.rate and Number(item.rate) or "")
    cells[5]:SetText(item.share and ("%.0f%%"):format(item.share * 100) or "")
    cells[6]:SetText(item.ofBest and ("%.0f%%"):format(item.ofBest * 100)
        or item.spell and item.spell.o and "Yes" or "")
    local cause = death and (death.h[1] and HitText(death.h[1]) or "Unknown") or try and try.s .. ": " .. try.r or ""
    row.cause:SetText(cause .. (timed and timed.f and ns.Grey("  " .. timed.f.n) or ""))
end

local function CreateCells(parent, font)
    local cells = {}
    for index, left in ipairs(COLUMNS) do
        cells[index] = UI.Label(parent, "", font)
        cells[index]:SetPoint("LEFT", left, 0)
    end
    cells[2]:SetWidth(COLUMNS[3] - COLUMNS[2] - 6)
    cells[2]:SetWordWrap(false)
    return cells
end

local function CreateDetail(parent, pane)
    local detail = CreateFrame("Frame", nil, parent)
    detail.title = UI.Line(detail, "GameFontNormalLarge")
    detail.title:SetPoint("TOPLEFT", 10, -8)
    detail.title:SetPoint("TOPRIGHT", -170, -8)
    detail.info = UI.Label(detail, "", "GameFontHighlightSmall")
    detail.info:SetPoint("TOPLEFT", 10, -30)
    local remove = UI.Button(detail, "Delete", 70, function()
        local fight, run = pane.fight, pane.run
        UI.Confirm(fight and ("Delete your stats of %s?"):format(fight.n)
            or ("Delete your stats of this whole run of %s?"):format(run.z), "Delete", function()
            if fight then Fights.Remove(fight) else Fights.RemoveRun(run) end
        end)
    end)
    remove:SetPoint("TOPRIGHT", -8, -6)
    local export = UI.Button(detail, "Export", 70, function()
        UI.ShowCopy(("Export: %s, %s"):format(pane.shown.z, pane.shown.n), Fights.Export(pane.shown))
    end)
    export:SetPoint("RIGHT", remove, "LEFT", -4, 0)
    pane.metric = UI.Dropdown(detail, 144, CreateMenu(), function() pane:Refresh() end)
    pane.metric:SetPoint("TOPRIGHT", -8, -34)

    detail.header = CreateFrame("Frame", nil, detail)
    detail.header:SetPoint("TOPLEFT", 10, -62)
    detail.header:SetPoint("TOPRIGHT", -10, -62)
    detail.header:SetHeight(18)
    detail.cells = CreateCells(detail.header, "GameFontNormalSmall")
    local body = UI.Inset(detail, 82, 34)
    detail.list = UI.List(body, 20, function(row)
        UI.MakeSelectable(row)
        row.selected:Hide()
        row.cells = CreateCells(row, "GameFontHighlightSmall")
        row.cause = UI.Line(row, "GameFontHighlightSmall")
        row.cause:SetPoint("LEFT", COLUMNS[4], 0)
        row.cause:SetPoint("RIGHT", -8, 0)
        UI.Tooltip(row, function()
            local view = VIEWS[pane.metric.value]
            return (view and view.tooltip or ShowPlayerTooltip)(pane, row)
        end)
    end, UpdateRow)
    detail.list:SetPoint("TOPLEFT", 4, -4)
    detail.list:SetPoint("BOTTOMRIGHT", -4, 4)
    detail.chart = ns.CreateLogChart(detail)
    detail.chart:SetPoint("TOPLEFT", 10, -62)
    detail.chart:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -4, 4)
    detail.chart:SetFrameLevel(body:GetFrameLevel() + 2)
    detail.note = UI.Label(detail, "", "GameFontDisableSmall")
    detail.note:SetPoint("BOTTOMLEFT", 10, 6)
    detail.note:SetPoint("BOTTOMRIGHT", -10, 6)

    -- Fills the list with a number per player.
    function detail:ShowMetric(fight, metric)
        local compares = fight.e ~= nil and (metric.key == "d" or metric.key == "h")
        local names = { "", "Player", metric.isRate and "Total" or metric.name, metric.isRate and "Per second" or "",
            "Share", compares and "Of best" or "" }
        for index, cell in ipairs(self.cells) do cell:SetText(names[index]) end
        self.list:SetItems(Fights.Table(fight, metric.key), metric.key == "o"
            and "Nobody took avoidable damage, as far as the game says. It only marks some abilities as avoidable."
            or "Nobody in this fight.")
        self.note:SetText(compares and "Of best: compared with the best of that class on a kill of this boss in "
            .. "your own records. It isn't a Warcraft Logs percentile."
            or metric.key == "i" and COUNTED
            or not fight.e and "Time and damage per second count only the time in combat." or "")
    end

    function detail:ShowView(fight, view)
        local rows, deaths, empty = view.rows(fight), Fights.Total(fight, "x"), view.empty
        if not rows then -- it needs the combat log
            rows, empty = {}, fight.log and "This log data is from before missed interrupts were kept. Copy it "
                .. "again in the log viewer and add it here." or ns.LogData.WhyNone(fight)
        end
        for index, cell in ipairs(self.cells) do cell:SetText(view.names[index]) end
        local isShort = view == VIEWS.deaths and #rows < deaths
        self.list:SetItems(rows, isShort and "This was saved without causes of death." or empty)
        self.note:SetText(isShort and rows[1] and ("Shows %d of %d deaths: the first %s of each fight."):format(#rows,
            deaths, Fights.MAX_DEATHS) or rows[1] and view.note or "")
    end

    function detail:Refresh(fight, run)
        local view, deaths = VIEWS[pane.metric.value], ns.Count(Fights.Total(fight, "x"), "death")
        self.title:SetText(fight.isWhole and run.z .. (run.vn and " (" .. run.vn .. ")" or "") or fight.n)
        self.info:SetText(("%s in %s, %s damage per second, %s"):format(fight.isWhole and RunResult(run)
            or fight.tr and "All trash" or fight.o and "Your own stats" or Result(fight), Length(fight.l),
            Number(Fights.PerSecond(fight, Fights.Total(fight, "d"))), deaths))
        local isChart = view and view.isChart or false
        self.header:SetShown(not isChart)
        self.list:SetShown(not isChart)
        self.chart:SetShown(isChart)
        if isChart then
            self.chart:ShowFight(fight, pane.metric.value)
            self.note:SetText(fight.log and view.note or "")
            return
        end
        if view then
            self:ShowView(fight, view)
        else
            self:ShowMetric(fight, Fights.Metric(pane.metric.value))
        end
        if not fight.p[1] then self.list:SetItems({}, "The game's damage meter had no numbers for this fight.") end
    end
    return detail
end

function ns.CreateLogPane(parent)
    local pane = CreateFrame("Frame", nil, parent)
    pane.controls = CreateControls(pane)
    pane.controls:SetPoint("TOPLEFT")
    pane.controls:SetPoint("TOPRIGHT")
    pane.filter = UI.Dropdown(pane, 170, {
        { key = "all", name = "Everything" }, { key = "raid", name = "Raids" },
        { key = "large", name = "Dungeons, 6+ players" }, { key = "dungeon", name = "Dungeons, 5 players" },
        { key = "world", name = "Open world" },
    }, function() pane:Refresh() end)
    pane.filter:SetPoint("TOPLEFT", 8, -86)
    pane.list = UI.List(pane, 38, CreateFightRow(pane), UpdateFightRow(pane))
    pane.list:SetPoint("TOPLEFT", 4, -114)
    pane.list:SetPoint("BOTTOMLEFT", 4, 8)
    pane.list:SetWidth(LIST_WIDTH)
    pane.detail = CreateDetail(pane, pane)
    pane.detail:SetPoint("TOPLEFT", LIST_WIDTH + 8, -84)
    pane.detail:SetPoint("BOTTOMRIGHT")

    function pane:Refresh()
        self.controls:Refresh()
        local runs, items, isListed = Fights.Runs(self.filter.value), {}, false
        self.run = runs[1]
        for _, run in ipairs(runs) do
            if run.id == self.runID then self.run = run end
        end
        if self.run and self.run.id ~= self.runID then self.runID, self.isClosed = self.run.id, false end
        for _, run in ipairs(runs) do
            local isOpen = run == self.run and not self.isClosed
            table.insert(items, { run = run, isOpen = isOpen })
            for _, fight in ipairs(run == self.run and run.fights or {}) do
                if fight == self.fight then isListed = true end
                if isOpen then table.insert(items, { run = run, fight = fight }) end
            end
        end
        if not isListed then self.fight = nil end
        self.list:SetItems(items, "No fights yet. They appear here a few seconds after combat in a raid or dungeon"
            .. (ns.db.recordWorldFights and ", or in the open world." or "."))
        self.shown = self.fight or self.run and Fights.Whole(self.run)
        self.detail:SetShown(self.run ~= nil)
        if self.run then self.detail:Refresh(self.shown, self.run) end
    end

    function pane:Open(filter, run)
        self.filter:SetValue(filter)
        self.runID, self.fight, self.isClosed = run and run.id, nil, false
    end
    return pane
end
