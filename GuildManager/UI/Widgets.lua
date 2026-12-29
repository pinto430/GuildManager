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

function UI.Label(parent, text, font)
    local label = parent:CreateFontString(nil, "ARTWORK", font or "GameFontNormalSmall")
    label:SetJustifyH("LEFT")
    label:SetText(text or "")
    return label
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

-- options: list of { key, name }, or { title } for a heading. Long lists scroll.
function UI.Dropdown(parent, width, options, onChange)
    local dropdown = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
    dropdown:SetWidth(width)
    dropdown.value = options[1].key or options[2].key
    dropdown:SetupMenu(function(_, root)
        if #options > 15 then root:SetScrollMode(400) end
        for _, option in ipairs(options) do
            if option.title then
                root:CreateTitle(option.title)
            else
                root:CreateRadio(option.name, function(key)
                    return dropdown.value == key
                end, function(key)
                    dropdown.value = key
                    if onChange then onChange(key) end
                end, option.key)
            end
        end
    end)
    function dropdown:SetValue(key)
        self.value = key
        self:GenerateMenu()
    end
    return dropdown
end

-- A scrolling list. build(row) runs once per row frame, update(row, item) on each refresh.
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
    view:SetElementExtent(rowHeight)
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

function UI.ItemIcon(item)
    return item.i and C_Item.GetItemIconByID(item.i) or UI.QUESTION_ICON
end

-- The name in the player's own language, colored by quality.
function UI.ItemName(item)
    if not item.i then return item.n end
    RequestItem(item.i)
    local name = C_Item.GetItemNameByID(item.i) or item.n
    local quality = C_Item.GetItemQualityByID(item.i)
    local color = quality and ITEM_QUALITY_COLORS[quality]
    return color and color.hex .. name .. "|r" or name
end

function UI.ShowItemTooltip(owner, item)
    if not item or not item.i then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("item:" .. item.i)
    GameTooltip:Show()
end

-- Shows a player's name in their class color, if we know the class.
function UI.PlayerName(name, class)
    local color = class and RAID_CLASS_COLORS[class]
    return color and color:WrapTextInColorCode(name) or name
end

local itemBoxes = {}

-- A box for choosing an item: shift-click one, drag one in, or type a name.
function UI.ItemBox(parent, width)
    local box = UI.EditBox(parent, width, "Shift-click, drag or type an item", 60)

    function box:SetItem(itemID, name)
        self:SetText(name or "")
        self.itemID = itemID -- after SetText, which clears it
        self.itemName = name
    end

    function box:SetLink(link)
        local itemID = C_Item.GetItemInfoInstant(link)
        local name = link:match("|h%[(.-)%]|h") or (itemID and C_Item.GetItemNameByID(itemID))
        if itemID and name then
            self:SetItem(itemID, name)
        end
    end

    -- Returns itemID (nil if it was only typed) and name, or nothing if empty.
    function box:GetItem()
        local text = ns.CleanText(self:GetText(), 60)
        if text == "" then return nil, nil end
        local itemID = self.itemID
        if not itemID and not tonumber(text) then
            itemID = C_Item.GetItemInfoInstant(text) -- only finds items the game has seen
        end
        return itemID, text
    end

    local function TakeFromCursor()
        local kind, _, link = GetCursorInfo()
        if kind == "item" and link then
            box:SetLink(link)
            ClearCursor()
        end
    end

    box:HookScript("OnTextChanged", function(self)
        if self.itemID and self:GetText() ~= self.itemName then
            self.itemID = nil
        end
    end)
    box:SetScript("OnReceiveDrag", TakeFromCursor)
    box:HookScript("OnMouseDown", TakeFromCursor)
    table.insert(itemBoxes, box)
    return box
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

function UI.Confirm(question, acceptText, onAccept)
    StaticPopup_ShowCustomGenericConfirmation({
        text = "%s", text_arg1 = question, callback = onAccept,
        acceptText = acceptText, cancelText = CANCEL,
    })
end
