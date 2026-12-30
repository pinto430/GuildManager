-- Management tab: which guild ranks may do what, as a grid of ranks and permissions.
-- Only officers see it, and only the guild master can change it. Also shown in the setup wizard.
local _, ns = ...

local UI, Permissions = ns.UI, ns.Permissions

local NAME_WIDTH, COLUMN_WIDTH, ROW_HEIGHT = 170, 98, 28

function ns.CreateManagementPane(parent)
    local pane = CreateFrame("Frame", nil, parent)
    local heading = UI.Label(pane, "What each rank can do", "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", 10, -10)
    pane.info = UI.Label(pane, "", "GameFontHighlightSmall")
    pane.info:SetPoint("TOPLEFT", 10, -34)
    pane.info:SetPoint("TOPRIGHT", -10, -34)

    local function ColumnX(index)
        return NAME_WIDTH + (index - 1) * COLUMN_WIDTH
    end
    for index, permission in ipairs(Permissions.LIST) do
        local label = UI.Label(pane, permission.name)
        label:SetPoint("TOPLEFT", ColumnX(index), -62)
    end

    local rows = {}
    local function GetRow(index)
        if not rows[index] then
            local row = CreateFrame("Frame", nil, pane)
            row:SetSize(NAME_WIDTH + #Permissions.LIST * COLUMN_WIDTH, ROW_HEIGHT)
            row:SetPoint("TOPLEFT", 0, -78 - (index - 1) * ROW_HEIGHT)
            if index % 2 == 1 then
                local band = row:CreateTexture(nil, "BACKGROUND")
                band:SetAllPoints()
                band:SetColorTexture(1, 1, 1, 0.05)
            end
            row.name = UI.Label(row, "", "GameFontHighlight")
            row.name:SetPoint("LEFT", 10, 0)
            row.name:SetWidth(NAME_WIDTH - 16)
            row.name:SetWordWrap(false)
            row.boxes = {}
            for column, permission in ipairs(Permissions.LIST) do
                local box = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
                box:SetSize(26, 26)
                box:SetPoint("LEFT", ColumnX(column) + 16, 0)
                box:SetScript("OnClick", function(self)
                    Permissions.SetRank(row.rank, permission.key, self:GetChecked() and true or false)
                end)
                box:SetScript("OnEnter", function()
                    GameTooltip:SetOwner(box, "ANCHOR_RIGHT")
                    GameTooltip:SetText(permission.name)
                    GameTooltip:AddLine(permission.help, 1, 1, 1, true)
                    if row.locked then GameTooltip:AddLine("This rank can always do everything.", 1, 0.82, 0, true) end
                    GameTooltip:Show()
                end)
                box:SetScript("OnLeave", GameTooltip_Hide)
                box:SetMotionScriptsWhileDisabled(true)
                row.boxes[permission.key] = box
            end
            rows[index] = row
        end
        return rows[index]
    end

    function pane:Refresh()
        local canEdit = Permissions.CanEdit()
        self.info:SetText(canEdit
            and "Changes apply to the whole guild. Posts by ranks you turn off are hidden for everyone."
            or "Only the guild master can change this.")
        local ranks = Permissions.Ranks()
        for index, entry in ipairs(ranks) do
            local row = GetRow(index)
            row.rank, row.locked = entry.rank, entry.locked
            row.name:SetText(entry.name)
            for key, box in pairs(row.boxes) do
                box:SetChecked(entry.can[key])
                box:SetEnabled(canEdit and not entry.locked)
            end
            row:Show()
        end
        for index = #ranks + 1, #rows do rows[index]:Hide() end
    end
    return pane
end
