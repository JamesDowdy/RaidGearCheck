-- Minimap button: click to open the window, drag to move it around the edge.
local _, ns = ...

local SIZE, GAP = 32, 6
local button

local function Place()
    local angle = math.rad(ns.db.minimapAngle)
    local x, y = math.cos(angle), math.sin(angle)
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    if shape ~= "ROUND" then -- square minimaps: push out to the edge of the square
        local stretch = 1 / math.max(math.abs(x), math.abs(y))
        x, y = x * stretch, y * stretch
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x * (Minimap:GetWidth() / 2 + GAP), y * (Minimap:GetHeight() / 2 + GAP))
end

local function FollowCursor()
    local scale = Minimap:GetEffectiveScale()
    local cursorX, cursorY = GetCursorPosition()
    local centerX, centerY = Minimap:GetCenter()
    ns.db.minimapAngle = math.deg(math.atan2(cursorY / scale - centerY, cursorX / scale - centerX))
    Place()
end

local function Create()
    button = CreateFrame("Button", "RaidGearCheckMinimapButton", Minimap)
    button:SetSize(SIZE, SIZE)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture("Interface\\AddOns\\RaidGearCheck\\Media\\Icon")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
    button:RegisterForClicks("LeftButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnClick", function() ns.Toggle() end)
    button:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        self:SetScript("OnUpdate", FollowCursor)
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Raid Gear Check", 0.98, 0.88, 0.6)
        GameTooltip:AddLine("Click to open, drag to move", 1, 1, 1)
        GameTooltip:AddLine("/rgc minimap hides this button", 0.56, 0.63, 0.6)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

function ns.UpdateMinimapButton()
    if not ns.db.minimapButton then
        if button then button:Hide() end
        return
    end
    if not button then Create() end
    Place()
    button:Show()
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function()
    ns.UpdateMinimapButton()
    C_Timer.After(2, ns.UpdateMinimapButton) -- again once other addons have shaped the minimap
end)

-- Entry in the game's addon list next to the minimap.
function RaidGearCheck_OnAddonCompartmentClick() ns.Toggle() end
