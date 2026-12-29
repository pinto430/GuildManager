-- Panel for choosing which guild ranks can create raids.
local _, ns = ...

local UI, Permissions = ns.UI, ns.Permissions

-- Without onClose there is no Back button.
function ns.CreatePermissionPane(parent, onClose)
    local pane = CreateFrame("Frame", nil, parent)
    local heading = UI.Label(pane, "Who can create raids", "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", 10, -10)
    pane.info = UI.Label(pane, "", "GameFontHighlightSmall")
    pane.info:SetPoint("TOPLEFT", 10, -36)
    pane.info:SetPoint("TOPRIGHT", -10, -36)
    pane.rows = {}

    if onClose then
        local back = UI.Button(pane, "Back", 80, onClose)
        back:SetPoint("BOTTOMRIGHT", -10, 10)
    end

    local function GetRow(index)
        if not pane.rows[index] then
            local box = CreateFrame("CheckButton", nil, pane, "UICheckButtonTemplate")
            box:SetSize(26, 26)
            box:SetPoint("TOPLEFT", 10, -64 - (index - 1) * 28)
            box.label = UI.Label(box, "", "GameFontHighlight")
            box.label:SetPoint("LEFT", box, "RIGHT", 6, 0)
            box:SetScript("OnClick", function(self)
                Permissions.SetRank(self.rank, self:GetChecked() and true or false)
            end)
            pane.rows[index] = box
        end
        return pane.rows[index]
    end

    function pane:Refresh()
        local canEdit = Permissions.CanEdit()
        self.info:SetText(canEdit
            and "Changes apply to the whole guild. Raids by ranks you turn off are hidden for everyone."
            or "Only the guild master can change this.")
        local ranks = Permissions.Ranks()
        for index, entry in ipairs(ranks) do
            local box = GetRow(index)
            box.rank = entry.rank
            box.label:SetText(entry.name)
            box:SetChecked(entry.allowed)
            box:SetEnabled(canEdit and not entry.locked)
            box:Show()
        end
        for index = #ranks + 1, #self.rows do self.rows[index]:Hide() end
    end
    pane:Hide()
    return pane
end
