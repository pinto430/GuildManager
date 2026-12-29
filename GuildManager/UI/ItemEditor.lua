-- A list of items with a row to add more. Used by the raid form and the raid profiles.
local _, ns = ...

local UI, Raids, Profiles = ns.UI, ns.Raids, ns.Profiles

local function CreateItemRow(editor)
    return function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(18, 18)
        row.icon:SetPoint("LEFT", 4, 0)
        row.remove = UI.Button(row, "Remove", 70, function()
            table.remove(editor.items, row.item.index)
            editor:Changed()
        end)
        row.remove:SetPoint("RIGHT", -2, 0)
        row.text = UI.Label(row, "", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.text:SetPoint("RIGHT", row.remove, "LEFT", -6, 0)
        row.text:SetWordWrap(false)
        row:SetScript("OnEnter", function() UI.ShowItemTooltip(row, row.item.item) end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
end

-- onError(text) shows a problem, or clears it with "". onChange() runs after every edit.
function ns.CreateItemEditor(parent, onError, onChange)
    local editor = CreateFrame("Frame", nil, parent)
    editor.items = {}
    editor.itemBox = UI.ItemBox(editor, 200)
    editor.itemBox:SetPoint("TOPLEFT", 6, 0)
    editor.quantity = UI.NumberBox(editor, 40, 4)
    editor.quantity:SetPoint("LEFT", editor.itemBox, "RIGHT", 14, 0)
    local add = UI.Button(editor, "Add", 60, function() editor:AddItem() end)
    add:SetPoint("LEFT", editor.quantity, "RIGHT", 10, 0)
    editor.audience = UI.Dropdown(editor, 110, Profiles.AUDIENCES)
    editor.audience:SetPoint("LEFT", add, "RIGHT", 8, 0)

    editor.list = UI.List(editor, 24, CreateItemRow(editor), function(row, entry)
        row.icon:SetTexture(UI.ItemIcon(entry.item))
        local audience = Profiles.Audience(entry.item.f or "ALL").name
        row.text:SetText(("%s x%d%s"):format(UI.ItemName(entry.item), entry.item.q,
            editor.audience:IsShown() and ("  |cff888888%s|r"):format(audience) or ""))
    end)
    editor.list:SetPoint("TOPLEFT", 0, -28)
    editor.list:SetPoint("BOTTOMRIGHT")

    function editor:Refresh()
        local entries = {}
        for index, item in ipairs(self.items) do
            entries[index] = { index = index, item = item }
        end
        self.list:SetItems(entries, self.emptyText)
    end

    function editor:Changed()
        self:Refresh()
        if onChange then onChange() end
    end

    -- Also empties the row for adding. hasAudience: whether items can be for certain players.
    function editor:SetItems(items, emptyText, hasAudience)
        self.items, self.emptyText = items, emptyText
        self.audience:SetShown(hasAudience)
        self.audience:SetValue("ALL")
        self.itemBox:SetItem(nil, "")
        self.quantity:SetText("1")
        self:Refresh()
    end

    function editor:AddItem()
        local itemID, name = self.itemBox:GetItem()
        if not name then
            onError("Choose an item first.")
            return false
        end
        local audience = self.audience:IsShown() and self.audience.value or "ALL"
        local item = {
            i = itemID, n = name, q = math.max(1, self.quantity:GetNumber()),
            f = audience ~= "ALL" and audience or nil,
        }
        for index, other in ipairs(self.items) do -- again: changes the amount
            if Raids.ItemKey(other) == Raids.ItemKey(item) then
                table.remove(self.items, index)
                break
            end
        end
        if #self.items >= Raids.MAX_ITEMS then
            onError(("A list can hold up to %d items."):format(Raids.MAX_ITEMS))
            return false
        end
        onError("")
        table.insert(self.items, item)
        self.itemBox:SetItem(nil, "")
        self.quantity:SetText("1")
        self:Changed()
        return true
    end

    -- Adds an item that was typed in but not added yet. Returns false if that didn't work.
    function editor:AddPending()
        local _, name = self.itemBox:GetItem()
        return not name or self:AddItem()
    end
    return editor
end
