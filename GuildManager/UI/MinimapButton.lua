-- Minimap button: click to open the window, drag to move it around the edge.
local _, ns = ...

local EDGE_OFFSET = 5

local button

local function UpdatePosition()
    local angle = math.rad(ns.db.minimapAngle)
    local radius = Minimap:GetWidth() / 2 + EDGE_OFFSET
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function FollowCursor()
    local centerX, centerY = Minimap:GetCenter()
    local x, y = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    ns.db.minimapAngle = math.deg(math.atan2(y / scale - centerY, x / scale - centerX))
    UpdatePosition()
end

local function StopDragging(self)
    self:SetScript("OnUpdate", nil)
end

local function CreateButton()
    button = ns.UI.RoundButton(Minimap, "GuildManagerMinimapButton")
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")

    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            ns.OpenSettings()
        else
            ns.ToggleWindow()
        end
    end)
    button:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        self:SetScript("OnUpdate", FollowCursor)
    end)
    button:SetScript("OnDragStop", StopDragging)
    button:SetScript("OnHide", StopDragging)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Guild Manager")
        GameTooltip:AddLine("Click to open or close", 1, 1, 1)
        GameTooltip:AddLine("Right-click for settings", 1, 1, 1)
        GameTooltip:AddLine("Drag to move", 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
end

-- Creates, shows or hides the button to match the setting.
function ns.UpdateMinimapButton()
    if ns.db.showMinimapButton then
        if not button then
            CreateButton()
        end
        UpdatePosition()
        button:Show()
    elseif button then
        button:Hide()
    end
end
