-- Logging view of the Raids tab: controls for the combat log, and stats of boss fights.
local _, ns = ...

local UI, CombatLog, Fights = ns.UI, ns.CombatLog, ns.Fights

local LIST_WIDTH = 270
-- Left edges of the columns: rank, name, total, per second, share, of best.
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
    return fight.k and "|cff40ff40Kill|r" or "|cffff6060Wipe|r"
end

local function CreateCheckbox(parent, text, key)
    local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    box:SetSize(24, 24)
    local label = UI.Label(box, text, "GameFontHighlightSmall")
    label:SetPoint("LEFT", box, "RIGHT", 2, 0)
    box:SetScript("OnClick", function(self) ns.SetSetting(key, self:GetChecked() and true or false) end)
    return box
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
    controls.status = UI.Label(controls, "", "GameFontHighlight")
    controls.status:SetPoint("LEFT", controls.toggle, "RIGHT", 10, 0)
    controls.auto = CreateCheckbox(controls, "Record my raids automatically", "recordCombatLog")
    controls.auto:SetPoint("TOPLEFT", 8, -34)
    controls.stats = CreateCheckbox(controls, "Keep stats of boss fights", "recordFights")
    controls.stats:SetPoint("TOPLEFT", 270, -34)
    controls.fix = UI.Button(controls, "Turn on", 70, function() TurnOn(controls.cvar) end)
    controls.fix:SetPoint("TOPLEFT", 10, -60)
    controls.warning = UI.Label(controls, "", "GameFontNormalSmall")
    controls.warning:SetWidth(680)
    controls.warning:SetWordWrap(false)

    function controls:Refresh()
        local isRecording = CombatLog.IsRecording()
        self.toggle:SetText(isRecording and "Stop recording" or "Start recording")
        self.status:SetText(not isRecording and "|cff888888The combat log is off.|r"
            or "|cff40ff40Recording the combat log.|r " .. (CombatLog.StopsItself()
                and "Stops 5 minutes after you leave the raid." or "Runs until you stop it or log out."))
        self.auto:SetChecked(ns.db.recordCombatLog)
        self.stats:SetChecked(ns.db.recordFights)

        local problem = ns.db.recordFights and Fights.MeterProblem()
        self.cvar = nil
        local text = "To share a log: upload the newest file in the game's Logs folder to Warcraft Logs, "
            .. "then add the link under History."
        if (isRecording or ns.db.recordCombatLog) and not CombatLog.IsAdvanced() then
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

local function CreateFightRow(pane)
    return function(row)
        UI.MakeSelectable(row)
        row.result = UI.Label(row, "", "GameFontHighlightSmall")
        row.result:SetPoint("TOPRIGHT", -8, -6)
        row.title = UI.Label(row, "", "GameFontNormal")
        row.title:SetPoint("TOPLEFT", 8, -5)
        row.title:SetPoint("TOPRIGHT", -80, -5)
        row.title:SetWordWrap(false)
        row.info = UI.Label(row, "", "GameFontDisableSmall")
        row.info:SetPoint("TOPLEFT", 8, -21)
        row.info:SetPoint("TOPRIGHT", -8, -21)
        row.info:SetWordWrap(false)
        row:SetScript("OnClick", function()
            pane.fight = row.item
            pane:Refresh()
        end)
    end
end

local function UpdateFightRow(pane)
    return function(row, fight)
        row.selected:SetShown(fight == pane.fight)
        row.title:SetText(fight.n)
        row.result:SetText(Result(fight) .. " " .. Length(fight.l))
        row.info:SetText(ns.FormatDate(fight.at) .. ", " .. fight.z)
    end
end

local function ShowPlayerTooltip(pane, row)
    local fight, player, metric = pane.fight, row.item.player, Fights.Metric(pane.metric.value)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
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
            local name = C_Spell.GetSpellName(spell.id)
            if not name or issecretvalue(name) then name = "Spell " .. spell.id end
            GameTooltip:AddDoubleLine(name, ("%s (%.0f%%)"):format(Number(spell.amount),
                100 * spell.amount / player[metric.key]), 1, 1, 1, 1, 1, 1)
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
    GameTooltip:Show()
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
    detail.title = UI.Label(detail, "", "GameFontNormalLarge")
    detail.title:SetPoint("TOPLEFT", 10, -8)
    detail.title:SetPoint("TOPRIGHT", -170, -8)
    detail.title:SetWordWrap(false)
    detail.info = UI.Label(detail, "", "GameFontHighlightSmall")
    detail.info:SetPoint("TOPLEFT", 10, -30)
    local remove = UI.Button(detail, "Delete", 70, function()
        local fight = pane.fight
        UI.Confirm(("Delete your stats of this fight against %s?"):format(fight.n), "Delete", function()
            Fights.Remove(fight)
        end)
    end)
    remove:SetPoint("TOPRIGHT", -8, -6)
    local export = UI.Button(detail, "Export", 70, function()
        UI.ShowCopy("Export: " .. pane.fight.n, Fights.Export(pane.fight))
    end)
    export:SetPoint("RIGHT", remove, "LEFT", -4, 0)
    local options = {}
    for index, metric in ipairs(Fights.METRICS) do options[index] = { key = metric.key, name = metric.name } end
    pane.metric = UI.Dropdown(detail, 144, options, function() pane:Refresh() end)
    pane.metric:SetPoint("TOPRIGHT", -8, -34)

    detail.header = CreateFrame("Frame", nil, detail)
    detail.header:SetPoint("TOPLEFT", 10, -62)
    detail.header:SetPoint("TOPRIGHT", -10, -62)
    detail.header:SetHeight(18)
    detail.cells = CreateCells(detail.header, "GameFontNormalSmall")
    local body = CreateFrame("Frame", nil, detail, "InsetFrameTemplate")
    body:SetPoint("TOPLEFT", 6, -82)
    body:SetPoint("BOTTOMRIGHT", -6, 34)
    detail.list = UI.List(body, 20, function(row)
        UI.MakeSelectable(row)
        row.selected:Hide()
        row.cells = CreateCells(row, "GameFontHighlightSmall")
        row:SetScript("OnEnter", function() ShowPlayerTooltip(pane, row) end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end, function(row, item)
        row.cells[1]:SetText(tostring(item.rank))
        row.cells[2]:SetText(UI.PlayerName(item.player.n, item.player.c))
        row.cells[3]:SetText(Number(item.value))
        row.cells[4]:SetText(item.rate and Number(item.rate) or "")
        row.cells[5]:SetText(("%.0f%%"):format(item.share * 100))
        row.cells[6]:SetText(item.ofBest and ("%.0f%%"):format(item.ofBest * 100) or "")
    end)
    detail.list:SetPoint("TOPLEFT", 4, -4)
    detail.list:SetPoint("BOTTOMRIGHT", -4, 4)
    detail.note = UI.Label(detail, "", "GameFontDisableSmall")
    detail.note:SetPoint("BOTTOMLEFT", 10, 6)
    detail.note:SetPoint("BOTTOMRIGHT", -10, 6)

    function detail:Refresh(fight)
        local metric = Fights.Metric(pane.metric.value)
        local compares = metric.key == "d" or metric.key == "h"
        local deaths = Fights.Total(fight, "x")
        self.title:SetText(fight.n)
        self.info:SetText(("%s in %s, %s damage per second, %d death%s"):format(Result(fight), Length(fight.l),
            Number(Fights.PerSecond(fight, Fights.Total(fight, "d"))), deaths, deaths == 1 and "" or "s"))
        local names = { "", "Player", metric.isRate and "Total" or metric.name, metric.isRate and "Per second" or "",
            "Share", compares and "Of best" or "" }
        for index, cell in ipairs(self.cells) do cell:SetText(names[index]) end
        self.list:SetItems(Fights.Table(fight, metric.key), fight.p[1] and "Nobody in this fight."
            or "The game's damage meter had no numbers for this fight.")
        self.note:SetText(compares and "Of best: compared with the best of that class on a kill of this boss in "
            .. "your own records. It isn't a Warcraft Logs percentile." or "")
    end
    return detail
end

function ns.CreateLogPane(parent)
    local pane = CreateFrame("Frame", nil, parent)
    pane.controls = CreateControls(pane)
    pane.controls:SetPoint("TOPLEFT")
    pane.controls:SetPoint("TOPRIGHT")
    pane.list = UI.List(pane, 38, CreateFightRow(pane), UpdateFightRow(pane))
    pane.list:SetPoint("TOPLEFT", 4, -86)
    pane.list:SetPoint("BOTTOMLEFT", 4, 8)
    pane.list:SetWidth(LIST_WIDTH)
    pane.detail = CreateDetail(pane, pane)
    pane.detail:SetPoint("TOPLEFT", LIST_WIDTH + 8, -84)
    pane.detail:SetPoint("BOTTOMRIGHT")

    function pane:Refresh()
        self.controls:Refresh()
        local fights, isListed = Fights.List(), false
        for _, fight in ipairs(fights) do
            if fight == self.fight then isListed = true end
        end
        if not isListed then self.fight = fights[1] end
        self.list:SetItems(fights, "No boss fights yet. They appear here a few seconds after combat ends.")
        self.detail:SetShown(self.fight ~= nil)
        if self.fight then self.detail:Refresh(self.fight) end
    end
    return pane
end
