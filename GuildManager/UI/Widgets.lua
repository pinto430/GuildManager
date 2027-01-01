-- Small building blocks shared by the panes.
local _, ns = ...

local UI = {}
ns.UI = UI

UI.QUESTION_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

function UI.Button(parent, text, width, onClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    return button
end

-- The addon's round button, as on the minimap. name is the frame's global name, or nil.
function UI.RoundButton(parent, name)
    local button = CreateFrame("Button", name, parent)
    button:SetSize(31, 31)
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetSize(20, 20)
    background:SetPoint("TOPLEFT", 7, -5)

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\Icons\\INV_Misc_GroupNeedMore")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetSize(17, 17)
    icon:SetPoint("TOPLEFT", 7, -6)

    -- The ring image has empty space around it, so it is larger than the button.
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    return button
end

function UI.Label(parent, text, font)
    local label = parent:CreateFontString(nil, "ARTWORK", font or "GameFontNormalSmall")
    label:SetJustifyH("LEFT")
    label:SetText(text or "")
    return label
end

-- A label that is cut off instead of wrapping.
function UI.Line(parent, font)
    local line = UI.Label(parent, "", font)
    line:SetWordWrap(false)
    return line
end

-- A square picture at the left of a row.
function UI.RowIcon(row, size, left)
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(size, size)
    icon:SetPoint("LEFT", left, 0)
    return icon
end

-- A sunken box that fills the parent's width, from some way below its top to some way above its
-- bottom.
function UI.Inset(parent, top, bottom)
    local inset = CreateFrame("Frame", nil, parent, "InsetFrameTemplate")
    inset:SetPoint("TOPLEFT", 6, -top)
    inset:SetPoint("BOTTOMRIGHT", -6, bottom)
    return inset
end

-- fill(frame) adds the lines to GameTooltip. It returns false if there's nothing to show.
function UI.Tooltip(frame, fill)
    frame:SetScript("OnEnter", function()
        GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
        if fill(frame) == false then
            GameTooltip:Hide()
        else
            GameTooltip:Show()
        end
    end)
    frame:SetScript("OnLeave", GameTooltip_Hide)
end

-- The tooltip of an item. getItem() returns it, or nil for none.
function UI.ItemTooltip(frame, getItem)
    frame:SetScript("OnEnter", function() UI.ShowItemTooltip(frame, getItem()) end)
    frame:SetScript("OnLeave", GameTooltip_Hide)
end

function UI.EditBox(parent, width, hint, maxBytes)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxInstructionsTemplate")
    box:SetSize(width, 20)
    box:SetAutoFocus(false)
    box:SetMaxBytes(maxBytes + 1) -- the game counts one extra
    box.Instructions:ClearAllPoints()
    box.Instructions:SetPoint("LEFT", 2, 0)
    box.Instructions:SetPoint("RIGHT", -4, 0)
    box.Instructions:SetText(hint or "")
    box:SetScript("OnEnterPressed", box.ClearFocus)
    return box
end

function UI.NumberBox(parent, width, digits)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetSize(width, 20)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(digits)
    box:SetScript("OnEnterPressed", box.ClearFocus)
    return box
end

-- A checkbox for one of the player's settings.
function UI.SettingBox(parent, text, key)
    local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    box:SetSize(24, 24)
    local label = UI.Label(box, text, "GameFontHighlightSmall")
    label:SetPoint("LEFT", box, "RIGHT", 2, 0)
    box:SetScript("OnClick", function(self) ns.SetSetting(key, self:GetChecked() and true or false) end)
    return box
end

-- Gold, silver and copper boxes for one amount.
function UI.MoneyBox(parent)
    local money = CreateFrame("Frame", nil, parent)
    money:SetSize(220, 20)
    local coins, x = { { "gold", 60, 6 }, { "silver", 28, 2 }, { "copper", 28, 2 } }, 0
    local boxes = {}
    for index, coin in ipairs(coins) do
        local box = UI.NumberBox(money, coin[2], coin[3])
        box:SetPoint("LEFT", x, 0)
        local icon = money:CreateTexture(nil, "ARTWORK")
        icon:SetSize(14, 14)
        icon:SetPoint("LEFT", box, "RIGHT", 3, 0)
        icon:SetAtlas("coin-" .. coin[1])
        box:SetScript("OnTabPressed", function() boxes[index % #boxes + 1]:SetFocus() end)
        boxes[index] = box
        x = x + coin[2] + 30
    end
    money.boxes = boxes

    function money:GetCopper()
        return boxes[1]:GetNumber() * 10000 + boxes[2]:GetNumber() * 100 + boxes[3]:GetNumber()
    end

    -- Coins that are 0 stay empty.
    function money:SetCopper(copper)
        local amounts = { math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100 }
        for index, amount in ipairs(amounts) do
            boxes[index]:SetText(amount > 0 and ("%d"):format(amount) or "")
        end
    end
    return money
end

-- A scrolling list. rowHeight is a number, or a function(item) that returns one.
-- build(row) runs once per row frame, update(row, item) on each refresh.
function UI.List(parent, rowHeight, build, update)
    local list = CreateFrame("Frame", nil, parent)
    local box = CreateFrame("Frame", nil, list, "WowScrollBoxList")
    box:SetPoint("TOPLEFT")
    box:SetPoint("BOTTOMRIGHT", -16, 0)
    local bar = CreateFrame("EventFrame", nil, list, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 5, -2)
    bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 5, 2)
    bar:SetHideIfUnscrollable(true)

    local view = CreateScrollBoxListLinearView(0, 0, 0, 0, 1)
    if type(rowHeight) == "function" then
        view:SetElementExtentCalculator(function(_, item) return rowHeight(item) end)
    else
        view:SetElementExtent(rowHeight)
    end
    view:SetElementInitializer("Button", function(row, item)
        if not row.isBuilt then
            row.isBuilt = true
            build(row)
        end
        row.item = item
        update(row, item)
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)

    list.empty = UI.Label(list, "", "GameFontDisable")
    list.empty:SetPoint("TOPLEFT", 10, -12)
    list.empty:SetPoint("TOPRIGHT", -24, -12)

    function list:SetItems(items, emptyText)
        box:SetDataProvider(CreateDataProvider(items), ScrollBoxConstants.RetainScrollPosition)
        self.empty:SetText(items[1] and "" or emptyText or "")
    end
    return list
end

-- Background, hover and selection for a clickable row.
function UI.MakeSelectable(row)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.selected = row:CreateTexture(nil, "BACKGROUND")
    row.selected:SetAllPoints()
    row.selected:SetColorTexture(1, 0.82, 0, 0.18)
end

-- The open list of a dropdown. One is enough for all of them.
local ROW_HEIGHT, MOST_ROWS = 20, 20
local choices

local function CreateChoices()
    choices = CreateFrame("Frame", nil, UIParent)
    choices:EnableMouse(true)
    choices:Hide()
    local border = choices:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    border:SetColorTexture(0.45, 0.4, 0.3)
    local back = choices:CreateTexture(nil, "BORDER")
    back:SetPoint("TOPLEFT", 1, -1)
    back:SetPoint("BOTTOMRIGHT", -1, 1)
    back:SetColorTexture(0.06, 0.05, 0.04)
    choices.list = UI.List(choices, ROW_HEIGHT, function(row)
        UI.MakeSelectable(row)
        row.name = UI.Line(row, "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", 8, 0)
        row.name:SetPoint("RIGHT", -4, 0)
        row.title = UI.Line(row, "GameFontNormalSmall")
        row.title:SetPoint("LEFT", 4, 0)
        row.title:SetPoint("RIGHT", -4, 0)
        row:SetScript("OnClick", function()
            local owner, option = choices.owner, row.item
            if option.title then return end
            choices:Hide()
            owner:Choose(option.key)
        end)
    end, function(row, option)
        row.name:SetText(option.title and "" or option.name)
        row.title:SetText(option.title or "")
        row:SetEnabled(not option.title)
        row.selected:SetShown(not option.title and option.key == choices.owner.value)
    end)
    choices.list:SetPoint("TOPLEFT", 4, -4)
    choices.list:SetPoint("BOTTOMRIGHT", -4, 4)
    -- Also when the window around it closes, or it would be back with the window.
    choices:SetScript("OnHide", function() choices:Hide() end)
    choices:RegisterEvent("GLOBAL_MOUSE_DOWN")
    choices:SetScript("OnEvent", function()
        if choices:IsShown() and not choices:IsMouseOver() and not choices.owner:IsMouseOver() then choices:Hide() end
    end)
end

-- options: list of { key, name }, or { title } for a heading. Long lists scroll.
-- This isn't the game's own dropdown, because that shares its menus with the one for right-clicking a player. Once an
-- addon has used those, the game may block marking or promoting someone.
function UI.Dropdown(parent, width, options, onChange)
    local dropdown = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    dropdown:SetSize(width, 22)
    dropdown.options = options
    dropdown.label = UI.Line(dropdown, "GameFontHighlightSmall")
    dropdown.label:SetPoint("LEFT", 10, 0)
    dropdown.label:SetPoint("RIGHT", -24, 0)
    local arrow = dropdown:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(20, 20)
    arrow:SetPoint("RIGHT", -3, 0)
    arrow:SetTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")

    function dropdown:SetValue(key)
        self.value = key
        for _, option in ipairs(options) do
            if not option.title and option.key == key then self.label:SetText(option.name) end
        end
    end

    -- What the player does, unlike SetValue.
    function dropdown:Choose(key)
        self:SetValue(key)
        if onChange then onChange(key) end
    end

    dropdown:SetScript("OnClick", function(self)
        if not choices then CreateChoices() end
        local isOpen = choices:IsShown() and choices.owner == self
        choices:Hide()
        if isOpen then return end
        choices.owner = self
        choices:SetParent(self)
        choices:SetFrameStrata("FULLSCREEN_DIALOG")
        choices:ClearAllPoints()
        choices:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -1)
        choices:SetSize(math.max(width, 150), math.min(#options, MOST_ROWS) * (ROW_HEIGHT + 1) + 8)
        choices:SetClampedToScreen(true)
        choices:Show()
        choices.list:SetItems(options)
    end)
    dropdown:SetValue(options[1].key or options[2].key)
    return dropdown
end

function UI.Tabs(frame, names, template, onSelect)
    for index, name in ipairs(names) do
        local tab = CreateFrame("Button", nil, frame, template)
        tab:SetID(index)
        tab:SetText(name)
        tab:SetScript("OnClick", function()
            PanelTemplates_SetTab(frame, index)
            onSelect(index)
        end)
        PanelTemplates_TabResize(tab, 0)
    end
    PanelTemplates_SetNumTabs(frame, #names)
    PanelTemplates_SetTab(frame, 1)
    return frame.Tabs
end

-- Item names and icons arrive late if the game hasn't loaded the item yet.
local requested = {}

local function RequestItem(itemID)
    if requested[itemID] then return end
    requested[itemID] = true
    local item = Item:CreateFromItemID(itemID)
    if not item:IsItemDataCached() then
        item:ContinueOnItemLoad(function() ns.Fire("changed") end)
    end
end

-- True if an item can't be traded: bound when picked up, a quest item, or bound to an
-- account. False until the game has loaded the item, which redraws the window.
function UI.IsBound(itemID)
    local bind = select(14, C_Item.GetItemInfo(itemID))
    if not bind then
        RequestItem(itemID)
        return false
    end
    local Bind = Enum.ItemBind
    return bind == Bind.OnAcquire or bind == Bind.Quest or bind == Bind.ToWoWAccount or bind == Bind.ToBnetAccount
end

function UI.ItemIcon(item)
    local itemID = ns.ItemID(item)
    return itemID and C_Item.GetItemIconByID(itemID) or UI.QUESTION_ICON
end

-- The name in the player's own language, colored by quality.
function UI.ItemName(item)
    local itemID = ns.ItemID(item)
    if not itemID then return item.n end
    RequestItem(itemID)
    local name = C_Item.GetItemNameByID(itemID) or item.n
    local quality = C_Item.GetItemQualityByID(itemID)
    local color = quality and ITEM_QUALITY_COLORS[quality]
    return color and color.hex .. name .. "|r" or name
end

function UI.ShowItemTooltip(owner, item)
    local itemID = item and ns.ItemID(item)
    if not itemID then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("item:" .. itemID)
    GameTooltip:Show()
end

-- Shows a player's name in their class color, if we know the class.
function UI.PlayerName(name, class)
    local color = class and RAID_CLASS_COLORS[class]
    return color and color:WrapTextInColorCode(name) or name
end

-- Whether a player is online, on this character or another. isLong names the other one.
function UI.OnlineText(name, isLong)
    local current = ns.Members.OnlineAs(name)
    if not current then return ns.Grey("Offline") end
    if current == name then return ns.Green("Online") end
    return ns.Green(isLong and "Online as " .. current or "On alt")
end

-- Starts a whisper to the character the player is on.
function UI.Whisper(name)
    ChatFrameUtil.SendTell(ns.Members.OnlineAs(name) or name)
end

local itemBoxes = {}

-- A box for choosing an item: shift-click one, drag one in, or type a name.
-- box.onItemChanged() runs on each change.
function UI.ItemBox(parent, width)
    local box = UI.EditBox(parent, width, "Shift-click, drag or type an item", 60)

    local function Changed()
        if box.slot then box.slot:Refresh() end
        if box.onItemChanged then box.onItemChanged() end
    end

    function box:SetItem(itemID, name)
        self:SetText(name or "")
        self.itemID = itemID -- after SetText, which clears it
        self.itemName = name
        Changed()
    end

    function box:SetLink(link)
        local itemID = C_Item.GetItemInfoInstant(link)
        local name = link:match("|h%[(.-)%]|h") or (itemID and C_Item.GetItemNameByID(itemID))
        if itemID and name then
            self:SetItem(itemID, name)
        end
    end

    -- Returns itemID (nil if the name isn't known) and name, or nothing if empty.
    function box:GetItem()
        local text = ns.CleanText(self:GetText(), 60)
        if text == "" then return nil, nil end
        return self.itemID or ns.FindItem(text), text
    end

    -- Returns true if an item was being dragged.
    function box:TakeFromCursor()
        local kind, _, link = GetCursorInfo()
        if kind ~= "item" or not link then return false end
        self:SetLink(link)
        ClearCursor()
        return true
    end

    box:HookScript("OnTextChanged", function(self)
        if self.itemID and self:GetText() ~= self.itemName then
            self.itemID = nil
        end
        Changed()
    end)
    box:SetScript("OnReceiveDrag", box.TakeFromCursor)
    box:HookScript("OnMouseDown", box.TakeFromCursor)
    table.insert(itemBoxes, box)
    return box
end

-- A square to drop an item in, showing its icon. Fills in the given item box, and lights
-- up while an item is being dragged. Right-click empties it.
function UI.ItemSlot(parent, size, itemBox)
    local slot = CreateFrame("Button", nil, parent)
    slot:SetSize(size, size)
    local background = slot:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetAtlas("bags-item-slot64")
    slot.icon = slot:CreateTexture(nil, "ARTWORK")
    slot.icon:SetPoint("TOPLEFT", 3, -3)
    slot.icon:SetPoint("BOTTOMRIGHT", -3, 3)
    slot.glow = slot:CreateTexture(nil, "OVERLAY")
    slot.glow:SetAllPoints()
    slot.glow:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    slot.glow:SetBlendMode("ADD")
    slot.glow:Hide()
    slot:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    itemBox.slot = slot

    function slot:Refresh()
        local itemID, name = itemBox:GetItem()
        self.icon:SetShown(name ~= nil)
        if name then self.icon:SetTexture(UI.ItemIcon({ i = itemID })) end
    end

    local function UpdateGlow()
        slot.glow:SetShown((GetCursorInfo()) == "item")
    end
    slot:RegisterEvent("CURSOR_CHANGED")
    slot:SetScript("OnEvent", UpdateGlow)
    slot:SetScript("OnShow", UpdateGlow)
    slot:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    slot:SetScript("OnReceiveDrag", function() itemBox:TakeFromCursor() end)
    slot:SetScript("OnClick", function(_, button)
        if itemBox:TakeFromCursor() then return end
        if button == "RightButton" then itemBox:SetItem(nil, "") end
    end)
    slot:SetScript("OnEnter", function()
        local itemID, name = itemBox:GetItem()
        if itemID then
            UI.ShowItemTooltip(slot, { i = itemID })
        elseif not name then
            GameTooltip:SetOwner(slot, "ANCHOR_RIGHT")
            GameTooltip:SetText("Drop an item here")
            GameTooltip:AddLine("Drag it from your bags, or shift-click it.", 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    slot:SetScript("OnLeave", GameTooltip_Hide)
    slot:Refresh()
    return slot
end

hooksecurefunc("HandleModifiedItemClick", function(link)
    if not link or not IsModifiedClick("CHATLINK") or ChatFrameUtil.GetActiveWindow() then return end
    for _, box in ipairs(itemBoxes) do
        if box:IsVisible() then
            box:SetLink(link)
            -- Shift-clicking a stack also opens the game's split window; close it.
            C_Timer.After(0, function()
                if StackSplitFrame and StackSplitFrame:IsShown() then StackSplitFrame:Hide() end
            end)
            return
        end
    end
end)

function UI.AskText(question, maxLetters, onAccept)
    StaticPopup_ShowCustomGenericInputBox({
        text = "%s", text_arg1 = question, acceptText = ACCEPT, cancelText = CANCEL, maxLetters = maxLetters,
        callback = onAccept,
    })
end

-- Asks for a whole number above 0.
function UI.AskNumber(question, onAccept)
    UI.AskText(question, 4, function(text)
        local number = tonumber(text)
        if number and number >= 1 then onAccept(math.floor(number)) end
    end)
end

-- A window with a large text box and a hint below it.
local function CreateTextWindow(name)
    local window = CreateFrame("Frame", name, UIParent, "ButtonFrameTemplate")
    window:SetSize(520, 320)
    window:SetPoint("CENTER")
    ButtonFrameTemplate_HidePortrait(window)
    window:SetFrameStrata("DIALOG")
    window:EnableMouse(true)
    tinsert(UISpecialFrames, name) -- Escape closes it
    window.Inset:ClearAllPoints()
    window.Inset:SetPoint("TOPLEFT", 6, -26)
    window.Inset:SetPoint("BOTTOMRIGHT", -6, 30)
    local scroll = CreateFrame("ScrollFrame", nil, window, "ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", window.Inset, "TOPLEFT", 8, -8)
    scroll:SetPoint("BOTTOMRIGHT", window.Inset, "BOTTOMRIGHT", -26, 8)
    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetFontObject("ChatFontNormal")
    box:SetSize(470, 20) -- without a height, an empty box can't be typed in
    scroll:SetScrollChild(box)
    -- The box is only as tall as its text, so a click below it counts too.
    scroll:EnableMouse(true)
    scroll:SetScript("OnMouseDown", function() box:SetFocus() end)
    box:SetScript("OnEscapePressed", function() window:Hide() end)
    window.box = box
    window.hint = UI.Label(window, "", "GameFontHighlightSmall")
    window.hint:SetPoint("BOTTOMLEFT", 12, 10)
    return window
end

local pasteWindow
local LEAST_PASTED = 40 -- characters that arrive at once

local function Accept(text)
    local problem = pasteWindow.onAccept(text)
    if not problem then return pasteWindow:Hide() end
    pasteWindow.box:SetText("")
    pasteWindow.box:SetFocus()
    pasteWindow.hint:SetText(ns.Orange(problem))
end

-- The game hands over a pasted text letter by letter within one frame. Collecting those is safer than reading the
-- box, which may not cope with one very long word.
local function CollectPasted(box)
    local letters
    local function Finish()
        local text = table.concat(letters or {})
        letters = nil
        if #text < #box:GetText() then text = box:GetText() end
        if pasteWindow:IsShown() and #text >= LEAST_PASTED then Accept(text) end
    end
    local function Begin()
        if letters then return end
        letters = {}
        C_Timer.After(0, Finish)
    end
    box:SetScript("OnChar", function(_, letter)
        Begin()
        table.insert(letters, letter)
    end)
    box:SetScript("OnTextChanged", function(_, isTyping)
        if isTyping then Begin() end
    end)
end

-- Asks for a long text, which is taken as soon as it is pasted. onAccept(text) returns what is wrong with it, or nil
-- to close the window.
function UI.AskPaste(title, hint, acceptText, onAccept)
    if not pasteWindow then
        pasteWindow = CreateTextWindow("GuildManagerPasteFrame")
        CollectPasted(pasteWindow.box)
        pasteWindow.hint:SetWidth(410)
        pasteWindow.accept = UI.Button(pasteWindow, "", 80, function() Accept(pasteWindow.box:GetText()) end)
        pasteWindow.accept:SetPoint("BOTTOMRIGHT", -8, 5)
    end
    pasteWindow.onAccept = onAccept
    pasteWindow.accept:SetText(acceptText)
    pasteWindow:SetTitle(title)
    pasteWindow.hint:SetText(hint)
    pasteWindow.box:SetText("")
    pasteWindow:Show()
    pasteWindow.box:SetFocus()
end

-- A window with selected text to copy. Addons can't use the clipboard or open web pages.
local copyWindow

function UI.ShowCopy(title, text)
    if not copyWindow then
        copyWindow = CreateTextWindow("GuildManagerCopyFrame")
        copyWindow.hint:SetText("Press Ctrl+C to copy, then Escape.")
        local box = copyWindow.box
        box:SetScript("OnTextChanged", function(_, isTyping)
            if not isTyping then return end
            box:SetText(copyWindow.text) -- it's only for copying
            box:HighlightText()
        end)
    end
    copyWindow.text = text
    copyWindow:SetTitle(title)
    copyWindow:Show()
    copyWindow.box:SetText(text)
    copyWindow.box:SetFocus()
    copyWindow.box:HighlightText()
end

function UI.Confirm(question, acceptText, onAccept)
    StaticPopup_ShowCustomGenericConfirmation({
        text = "%s", text_arg1 = question, callback = onAccept,
        acceptText = acceptText, cancelText = CANCEL,
    })
end
