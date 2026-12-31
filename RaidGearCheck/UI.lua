-- The window and slash commands. Gear tab: group on the left, the selected player's gear on the right.
-- Stats tab: see StatsTab.lua. Loot tab: see Drops.lua. History and Attendance tabs: see HistoryTab.lua, AttendanceTab.lua. Options: see OptionsTab.lua.
local _, ns = ...

local WIDTH, HEIGHT, HEADER = 948, 688, 164
local SIDE, FOOT = 36, 20    -- paper margin left and right of the panels, and below the buttons
local PANEL_TOP, PANEL_HEIGHT = 210, 420
local LIST_WIDTH, GEAR_WIDTH = 476, 388
local ROW_HEIGHT, GEAR_ROW_HEIGHT = 26, 20
local TAB_WIDTH = 78
local CORNER = 64            -- size of the knotwork corners
local FILTERS = 30           -- height of the filter bar above the group list
local LIST_VIEW = PANEL_HEIGHT - FILTERS - 34 -- visible height of the list, below its column titles
local MIN_SCALE, MAX_SCALE = 0.6, 1.5
-- Bundled fonts, both under the SIL Open Font License (see Media\\Fonts).
local FONT = "Interface\\AddOns\\RaidGearCheck\\Media\\Fonts\\Marcellus-Regular.ttf"
local TITLE_FONT = "Interface\\AddOns\\RaidGearCheck\\Media\\Fonts\\MacondoSwashCaps-Regular.ttf"
local NUMBER_FONT = "Fonts\\FRIZQT__.TTF" -- the game's own: the bundled font's 1 looks like a capital I
local MEDIA = "Interface\\AddOns\\RaidGearCheck\\Media\\"

local COLUMNS = { -- x offset, width
    name = { 32, 98 }, score = { 134, 52 }, level = { 196, 40 }, enchants = { 244, 74 }, need = { 324, 58 }, status = { 390, 82 },
}
-- A two-color woodcut print: ivory paper and green ink. Panels are solid ink with ivory text.
local COLOR = {
    paper = { 0.965, 0.953, 0.902 }, ink = { 0.043, 0.275, 0.157 },
    window = { 0.02, 0.17, 0.095 }, panel = { 0.043, 0.275, 0.157 }, line = { 0.2, 0.46, 0.32 }, border = { 0.8, 0.86, 0.77 },
    accent = { 0.965, 0.953, 0.902 }, text = { 0.965, 0.953, 0.902 }, dim = { 0.69, 0.81, 0.72 },
    red = { 1, 0.6, 0.53 }, amber = { 1, 0.83, 0.45 }, green = { 0.6, 1, 0.7 },
}
local STATUS = {
    waiting = { "Waiting", COLOR.dim }, scanning = { "Scanning...", COLOR.accent }, done = { "Scanned", COLOR.green },
    range = { "Out of range", COLOR.amber }, offline = { "Offline", COLOR.dim }, failed = { "No answer", COLOR.red },
}
local NEED = { high = { "High", COLOR.red }, medium = { "Medium", COLOR.amber }, low = { "Low", COLOR.green } }

-- Where each class is in the game's own picture of class icons: left, right, top, bottom.
local CLASS_ICONS = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"
local CLASS_COORDS = {
    WARRIOR = { 0, 0.25, 0, 0.25 }, MAGE = { 0.25, 0.496, 0, 0.25 }, ROGUE = { 0.496, 0.742, 0, 0.25 }, DRUID = { 0.742, 0.988, 0, 0.25 },
    HUNTER = { 0, 0.25, 0.25, 0.5 }, SHAMAN = { 0.25, 0.496, 0.25, 0.5 }, PRIEST = { 0.496, 0.742, 0.25, 0.5 },
    WARLOCK = { 0.742, 0.988, 0.25, 0.5 }, PALADIN = { 0, 0.25, 0.5, 0.75 },
}
local CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local ROLES = { "TANK", "HEALER", "DAMAGER" }
local ROLE_NAMES, RoleOf = ns.ROLE_NAMES, ns.RoleOf
-- The stats view of the gear panel, in this order; a trailing % marks percentages.
local STAT_LINES = {
    { "sta", "Stamina" }, { "str", "Strength" }, { "agi", "Agility" }, { "int", "Intellect" }, { "spi", "Spirit" },
    { "armor", "Armor" }, { "ap", "Attack power" }, { "rap", "Ranged attack power" }, { "feral", "Attack power in forms" },
    { "spell", "Spell damage" }, { "heal", "Healing" }, { "fireDamage", "Fire damage" }, { "frostDamage", "Frost damage" },
    { "shadowDamage", "Shadow damage" }, { "natureDamage", "Nature damage" }, { "arcaneDamage", "Arcane damage" },
    { "holyDamage", "Holy damage" }, { "hit", "Hit", "%" }, { "spellHit", "Spell hit", "%" }, { "crit", "Crit", "%" },
    { "spellCrit", "Spell crit", "%" }, { "haste", "Haste", "%" }, { "expertise", "Expertise", "%" }, { "mana", "Mana per 5 sec" },
    { "defense", "Defense" }, { "dodge", "Dodge", "%" }, { "parry", "Parry", "%" }, { "block", "Block", "%" }, { "blockValue", "Block value" },
}
local SAME_AS = { spellHit = "hit", spellCrit = "crit" } -- not listed again when both are equal
local STAT_ROWS, STAT_ROW_HEIGHT = 12, 20
local ROLE_SOURCE = { you = "Set by you.", group = "Set in the group.", class = "All this class does.", gear = "Judged from their gear." }

local window, content, SetListHeight, summary, emptyText, needLine, needBar
local statsView, statsButton, statTexts, resistTexts, statsNote
local showStats = false
local gearClass, gearRole, gearTitle, gearScore, gearStats, gearUpgrades, gearAccent
local rows, gearRows = {}, {}
local tabs, panels = {}, {}         -- tab buttons by key; the panels each tab shows
local currentTab, lastTab = "gear", "gear" -- lastTab: the one to go back to from the options
local classFilter, roleFilter = {}, {}      -- sets of what to show; empty shows everyone
local filterButtons = {}
local selected -- GUID of the player whose gear is shown

local GetIcon = C_Item and C_Item.GetItemIconByID

local function Age(seconds)
    if seconds < 3600 then return math.max(1, math.floor(seconds / 60)) .. "m ago" end
    if seconds < 86400 then return math.floor(seconds / 3600) .. "h ago" end
    return math.floor(seconds / 86400) .. "d ago"
end

---------------------------------------------------------------- building blocks

local function Paint(parent, layer, color, alpha)
    local texture = parent:CreateTexture(nil, layer)
    texture:SetColorTexture(color[1], color[2], color[3], alpha or 1)
    return texture
end

local function Fill(parent, color, alpha)
    local texture = Paint(parent, "BACKGROUND", color, alpha)
    texture:SetAllPoints()
    return texture
end

local function Outline(parent, color)
    local top, bottom = Paint(parent, "BORDER", color), Paint(parent, "BORDER", color)
    top:SetPoint("TOPLEFT", 0, 0)
    top:SetPoint("TOPRIGHT", 0, 0)
    top:SetHeight(1)
    bottom:SetPoint("BOTTOMLEFT", 0, 0)
    bottom:SetPoint("BOTTOMRIGHT", 0, 0)
    bottom:SetHeight(1)
    local left, right = Paint(parent, "BORDER", color), Paint(parent, "BORDER", color)
    left:SetPoint("TOPLEFT", 0, 0)
    left:SetPoint("BOTTOMLEFT", 0, 0)
    left:SetWidth(1)
    right:SetPoint("TOPRIGHT", 0, 0)
    right:SetPoint("BOTTOMRIGHT", 0, 0)
    right:SetWidth(1)
end

-- A solid ink panel with a fine second line around it, like a printed frame.
local function InkPanel(frame)
    Fill(frame, COLOR.panel)
    local edges = {
        { "TOPLEFT", -4, 4, "TOPRIGHT", 4, 4, "SetHeight" }, { "BOTTOMLEFT", -4, -4, "BOTTOMRIGHT", 4, -4, "SetHeight" },
        { "TOPLEFT", -4, 4, "BOTTOMLEFT", -4, -4, "SetWidth" }, { "TOPRIGHT", 4, 4, "BOTTOMRIGHT", 4, -4, "SetWidth" },
    }
    for _, edge in ipairs(edges) do
        local line = Paint(frame, "BORDER", COLOR.ink)
        line:SetPoint(edge[1], edge[2], edge[3])
        line:SetPoint(edge[4], edge[5], edge[6])
        line[edge[7]](line, 1)
    end
end

local function Art(parent, layer, file, width, height, left, right, top, bottom)
    local texture = parent:CreateTexture(nil, layer)
    texture:SetSize(width, height)
    texture:SetTexture(MEDIA .. file)
    texture:SetTexCoord(left, right, top, bottom)
    return texture
end

local function Text(parent, size, color, width)
    local text = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetFont(FONT, size, "")
    text:SetTextColor(color[1], color[2], color[3])
    text:SetShadowOffset(0, 0) -- flat, like print
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    if width then text:SetWidth(width) end
    return text
end

local function SetColor(text, color) text:SetTextColor(color[1], color[2], color[3]) end

local function ClassColor(class)
    local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if color then return { color.r * 0.8 + 0.2, color.g * 0.8 + 0.2, color.b * 0.8 + 0.2 } end -- a little lighter, for the green panels
    return COLOR.text
end

-- A class icon at the left of a row. SetClass picks the class, or hides it when the class is not known.
local function ClassIcon(parent, size, x)
    local icon = parent:CreateTexture(nil, "ARTWORK")
    icon:SetSize(size, size)
    icon:SetPoint("LEFT", x, 0)
    icon:SetTexture(CLASS_ICONS)
    return icon
end

local function SetClass(icon, class)
    local place = CLASS_COORDS[class or ""]
    icon:SetShown(place ~= nil)
    if place then icon:SetTexCoord(place[1], place[2], place[3], place[4]) end
end

local function QualityColor(quality)
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if not (color and color.r) then return COLOR.text end
    -- Mixed with some white: the game's blue and purple are hard to read on green.
    return { color.r * 0.58 + 0.42, color.g * 0.58 + 0.42, color.b * 0.58 + 0.42 }
end

-- One color per 200 points, as other gear score addons do: grey, white, green, blue, purple, orange.
local function ScoreColor(score) return QualityColor(math.min(5, math.floor(score / 200))) end

local function HideTooltip()
    ns.quietTooltip = false
    GameTooltip:Hide()
end

local function FlatButton(label, width, x, onClick, primary)
    local button = CreateFrame("Button", nil, window)
    button:SetSize(width, 26)
    button:SetPoint("BOTTOMRIGHT", x, FOOT)
    Fill(button, primary and COLOR.ink or COLOR.paper)
    Outline(button, COLOR.ink)
    local hover = Paint(button, "HIGHLIGHT", primary and COLOR.paper or COLOR.ink, 0.15)
    hover:SetAllPoints()
    local text = Text(button, 14, primary and COLOR.paper or COLOR.ink)
    text:SetPoint("CENTER", 0, 0)
    text:SetText(label)
    button:SetScript("OnClick", onClick)
end

-- A scrolling area at the left edge of a panel, with a slim scroll bar at the right that shows when needed.
-- Returns the frame to put rows in, and a function that sets how tall its content is.
local function ScrollArea(panel, top, width, height, step)
    local scroll = CreateFrame("ScrollFrame", nil, panel)
    scroll:SetPoint("TOPLEFT", 1, -top)
    scroll:SetSize(width, height)
    local inside = CreateFrame("Frame", nil, scroll)
    inside:SetSize(width, 1)
    scroll:SetScrollChild(inside)

    local slider = CreateFrame("Slider", nil, panel)
    slider:SetOrientation("VERTICAL")
    slider:SetPoint("TOPRIGHT", -2, -top)
    slider:SetSize(5, height)
    Fill(slider, COLOR.window)
    local thumb = Paint(slider, "ARTWORK", COLOR.accent, 0.7)
    thumb:SetSize(5, 60)
    slider:SetThumbTexture(thumb)
    slider:SetMinMaxValues(0, 0)
    slider:SetValueStep(1)
    slider:SetScript("OnValueChanged", function(_, value) scroll:SetVerticalScroll(value) end)
    slider:SetValue(0)
    slider:Hide()
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        slider:SetValue(slider:GetValue() - delta * step * 2) -- the slider keeps it within range
    end)
    return inside, function(contentHeight)
        inside:SetHeight(math.max(1, contentHeight))
        slider:SetMinMaxValues(0, math.max(0, contentHeight - height))
        slider:SetShown(contentHeight > height)
    end
end

-- Click-to-sort column titles. values[key](item) gives what a column sorts by: numbers go highest first,
-- text A to Z, and nil always last. A second click turns the order around, a third brings back the list's own.
-- The choice is remembered in ns.db.sorts[id].
local function Sorter(id, values)
    local sort, titles = {}, {}

    local function Choice()
        local saved = ns.db.sorts[id]
        if saved then return saved.key, saved.reversed end
    end

    local function Mark()
        local key, reversed = Choice()
        for name, title in pairs(titles) do
            local active = name == key
            SetColor(title.text, active and COLOR.text or COLOR.dim)
            local width = title.text:GetStringWidth()
            local x = title.centered and (title.width + width) / 2 + 2 or width + 5
            for i, line in ipairs(title.arrow) do
                line:SetShown(active)
                line:SetSize(reversed and 2 * i - 1 or 9 - 2 * i, 1) -- points down, or up when turned around
                line:SetPoint("LEFT", x + (reversed and 4 - i or i - 1), 2 - i)
            end
        end
    end

    -- top: where the title text starts, measured down from the top of the panel.
    function sort:AddTitle(parent, name, x, top, width, label, centered)
        local title = CreateFrame("Button", nil, parent)
        title:SetSize(width, 22)
        title:SetPoint("TOPLEFT", x, -(top - 4))
        Paint(title, "HIGHLIGHT", COLOR.accent, 0.12):SetAllPoints()
        title.text = Text(title, 13, COLOR.dim, not centered and width or nil)
        title.text:SetPoint(centered and "CENTER" or "LEFT", 0, 0)
        title.text:SetText(label)
        title.width, title.centered, title.arrow = width, centered, {}
        for i = 1, 4 do
            title.arrow[i] = Paint(title, "ARTWORK", COLOR.accent)
            title.arrow[i]:Hide()
        end
        title:SetScript("OnClick", function()
            local key, reversed = Choice()
            if key ~= name then
                ns.db.sorts[id] = { key = name, reversed = false }
            else
                ns.db.sorts[id] = not reversed and { key = name, reversed = true } or nil
            end
            ns.OnChanged()
        end)
        titles[name] = title
        return title
    end

    -- A sorted copy; equal items stay in the order they came in.
    function sort:Apply(list)
        Mark()
        local key, reversed = Choice()
        local value = key and values[key]
        if not value then return list end
        local order, sorted = {}, {}
        for i, item in ipairs(list) do order[i] = { item = item, value = value(item), index = i } end
        table.sort(order, function(a, b)
            if a.value == b.value then return a.index < b.index end
            if a.value == nil or b.value == nil then return b.value == nil end
            local first
            if type(a.value) == "number" then first = a.value > b.value else first = a.value < b.value end
            return first ~= reversed
        end)
        for i, entry in ipairs(order) do sorted[i] = entry.item end
        return sorted
    end
    return sort
end

-- For the other tabs.
ns.ui = {
    Paint = Paint, Fill = Fill, InkPanel = InkPanel, Text = Text, ClassColor = ClassColor, ClassIcon = ClassIcon, SetClass = SetClass, QualityColor = QualityColor,
    GetIcon = GetIcon, COLOR = COLOR, NUMBER_FONT = NUMBER_FONT, TITLE_FONT = TITLE_FONT,
    ScrollArea = ScrollArea, Sorter = Sorter, PANEL_TOP = PANEL_TOP, PANEL_HEIGHT = PANEL_HEIGHT,
    PANEL_WIDTH = WIDTH - 2 * SIDE, SIDE = SIDE,
}

---------------------------------------------------------------- size and position

-- ns.db.window: x and y from the middle of the screen, and the scale. The game keeps no position of its own for it.
local function PlaceWindow()
    local place = ns.db.window
    local fits = math.min(UIParent:GetWidth() / WIDTH, UIParent:GetHeight() / HEIGHT) -- never bigger than the screen
    local scale = math.min(math.max(place.scale, MIN_SCALE), MAX_SCALE, fits)
    window:SetScale(scale)
    window:ClearAllPoints()
    window:SetPoint("CENTER", place.x / scale, place.y / scale)
end

local function SavePosition()
    local scale = window:GetScale()
    local x, y = window:GetCenter()
    local middleX, middleY = UIParent:GetCenter()
    ns.db.window.x, ns.db.window.y = x * scale - middleX, y * scale - middleY
end

function ns.WindowScale() return window:GetScale() end

function ns.SetWindowScale(scale)
    ns.db.window.scale = math.min(math.max(scale, MIN_SCALE), MAX_SCALE)
    PlaceWindow()
    ns.db.window.scale = window:GetScale()
    ns.OnChanged()
end

function ns.ResetWindow()
    ns.db.window = { x = 0, y = 0, scale = 1 }
    if window then PlaceWindow() end
    ns.OnChanged()
end

-- The handle in the bottom right corner: the top left corner stays where it is while you drag.
local function CreateGrip(parent)
    local grip = CreateFrame("Button", nil, parent)
    grip:SetSize(20, 20)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    Fill(grip, COLOR.paper)
    Outline(grip, COLOR.ink)
    Paint(grip, "HIGHLIGHT", COLOR.ink, 0.25):SetAllPoints()
    for column = 1, 3 do
        for row = 1, column do
            local dot = Paint(grip, "ARTWORK", COLOR.ink)
            dot:SetSize(3, 3)
            dot:SetPoint("BOTTOMRIGHT", -(4 + (3 - column) * 5), 4 + (row - 1) * 5)
        end
    end
    local left, top, start, startScale
    local function Reach() -- how far the cursor is from the top left corner, as a scale
        local x, y = GetCursorPosition()
        local screen = UIParent:GetEffectiveScale()
        return ((x / screen - left) / WIDTH + (top - y / screen) / HEIGHT) / 2
    end
    local function Follow()
        local place = ns.db.window
        place.scale = math.min(math.max(startScale + Reach() - start, MIN_SCALE), MAX_SCALE)
        window:SetScale(place.scale)
        local middleX, middleY = UIParent:GetCenter()
        place.x, place.y = left + WIDTH * place.scale / 2 - middleX, top - HEIGHT * place.scale / 2 - middleY
        PlaceWindow()
    end
    local function Stop()
        if not start then return end
        start = nil
        grip:SetScript("OnUpdate", nil)
        ns.db.window.scale = window:GetScale()
        ns.OnChanged()
    end
    grip:SetScript("OnMouseDown", function()
        startScale = window:GetScale()
        left, top = window:GetLeft() * startScale, window:GetTop() * startScale
        start = Reach()
        grip:SetScript("OnUpdate", Follow)
    end)
    grip:SetScript("OnMouseUp", Stop)
    grip:SetScript("OnHide", Stop)
    grip:SetScript("OnEnter", function()
        GameTooltip:SetOwner(grip, "ANCHOR_TOP")
        GameTooltip:AddLine("Drag to resize the window", 1, 1, 1)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", HideTooltip)
end

---------------------------------------------------------------- gear panel (right)

local function ShowItemTooltip(row)
    if not row.link then return end
    ns.quietTooltip = true -- no loot helper lines on gear somebody already wears
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(row.link)
    GameTooltip:Show()
end

local Refresh

-- Steps through tank, healer, damage and back to automatic.
local function NextRole(button)
    local role = ns.db.roles[button.member.guid]
    ns.db.roles[button.member.guid] = not role and "TANK" or role == "TANK" and "HEALER" or role == "HEALER" and "DAMAGER" or nil
    Refresh()
end

-- The other face of the gear panel: what the gear adds up to.
local function CreateStatsView(panel)
    statsView = CreateFrame("Frame", nil, panel)
    statsView:SetSize(GEAR_WIDTH - 2, PANEL_HEIGHT - 74)
    statsView:SetPoint("TOPLEFT", 1, -73)
    statTexts, resistTexts = {}, {}
    for i = 1, 2 * STAT_ROWS do
        local column, row = i <= STAT_ROWS and 0 or 1, (i - 1) % STAT_ROWS
        local x, y = 11 + column * 188, -4 - row * STAT_ROW_HEIGHT
        local name, value = Text(statsView, 13, COLOR.dim, 128), Text(statsView, 12, COLOR.text, 48)
        name:SetPoint("TOPLEFT", x, y)
        value:SetFont(NUMBER_FONT, 11, "")
        value:SetJustifyH("RIGHT")
        value:SetPoint("TOPLEFT", x + 126, y - 1)
        statTexts[i] = { name = name, value = value }
    end
    local top = 4 + STAT_ROWS * STAT_ROW_HEIGHT + 6
    local rule = Paint(statsView, "ARTWORK", COLOR.line)
    rule:SetPoint("TOPLEFT", 11, -top)
    rule:SetSize(GEAR_WIDTH - 24, 1)
    local heading = Text(statsView, 13, COLOR.accent)
    heading:SetPoint("TOPLEFT", 11, -top - 8)
    heading:SetText("Resistances")
    for i, name in ipairs(ns.RESISTANCES) do
        local x = 11 + (i - 1) * 73
        local label, value = Text(statsView, 12, COLOR.dim, 70), Text(statsView, 14, COLOR.text, 70)
        label:SetPoint("TOPLEFT", x, -top - 30)
        label:SetText(ns.RESISTANCE_NAMES[name])
        value:SetFont(NUMBER_FONT, 14, "")
        value:SetPoint("TOPLEFT", x, -top - 46)
        resistTexts[name] = value
    end
    statsNote = Text(statsView, 11, COLOR.dim, GEAR_WIDTH - 24)
    statsNote:SetPoint("TOPLEFT", 11, -top - 72)
end

local function RefreshStatsView(entry)
    local total, complete = ns.GearStats(entry.result.items)
    local shown = 0
    for _, line in ipairs(STAT_LINES) do
        local value = total[line[1]] or 0
        local double = SAME_AS[line[1]] and total[SAME_AS[line[1]]] == value
        if value > 0 and not double and shown < #statTexts then
            shown = shown + 1
            statTexts[shown].name:SetText(line[2])
            statTexts[shown].value:SetText((line[3] and "%.1f%%" or "%d"):format(value))
        end
    end
    for i, text in ipairs(statTexts) do
        text.name:SetShown(i <= shown)
        text.value:SetShown(i <= shown)
    end
    for name, text in pairs(resistTexts) do
        local value, target = total[name] or 0, ns.db.resistTargets[name] or 0
        text:SetText(("%d"):format(value))
        SetColor(text, target == 0 and (value > 0 and COLOR.text or COLOR.dim) or value >= target and COLOR.green or COLOR.red)
    end
    statsNote:SetText(not ns.CanReadStats() and "This game version does not let addons read item stats."
        or not complete and "Some items are still loading." or "From gear only: no base stats, buffs, talents or set bonuses.")
end

local function CreateGearPanel()
    local panel = CreateFrame("Frame", nil, window)
    panel:SetSize(GEAR_WIDTH, PANEL_HEIGHT)
    panel:SetPoint("TOPRIGHT", -SIDE, -PANEL_TOP)
    InkPanel(panel)
    gearAccent = Paint(panel, "ARTWORK", COLOR.accent)
    gearAccent:SetPoint("TOPLEFT", 0, 0)
    gearAccent:SetSize(GEAR_WIDTH, 2)

    gearClass = ClassIcon(panel, 22, 0)
    gearClass:ClearAllPoints()
    gearClass:SetPoint("TOPLEFT", 12, -9)
    gearTitle = Text(panel, 22, COLOR.text, 230)
    gearTitle:SetFont(TITLE_FONT, 22, "")
    gearRole = CreateFrame("Button", nil, panel)
    gearRole:SetSize(104, 18)
    gearRole:SetPoint("TOPRIGHT", -8, -32)
    Paint(gearRole, "HIGHLIGHT", COLOR.accent, 0.15):SetAllPoints()
    gearRole.text = Text(gearRole, 12, COLOR.dim)
    gearRole.text:SetPoint("RIGHT", -4, 0)
    gearRole:SetScript("OnClick", NextRole)
    gearRole:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Role, for the filters and the loot advice", 1, 1, 1)
        GameTooltip:AddLine(ns.db.roles[self.member.guid] and ROLE_SOURCE.you .. " Click to change."
            or (ROLE_SOURCE[select(2, RoleOf(self.member)) or ""] or "Not known yet.") .. " Click to change.", 0.7, 0.8, 0.7)
        GameTooltip:Show()
    end)
    gearRole:SetScript("OnLeave", HideTooltip)
    gearScore = Text(panel, 22, COLOR.text)
    gearScore:SetFont(NUMBER_FONT, 20, "")
    gearScore:SetPoint("TOPRIGHT", -12, -9)
    gearStats = Text(panel, 12, COLOR.dim, GEAR_WIDTH - 130)
    gearStats:SetFont(NUMBER_FONT, 11, "")
    gearStats:SetPoint("TOPLEFT", 12, -35)
    gearUpgrades = Text(panel, 13, COLOR.amber, GEAR_WIDTH - 82)
    gearUpgrades:SetPoint("TOPLEFT", 12, -52)
    statsButton = CreateFrame("Button", nil, panel)
    statsButton:SetSize(52, 18)
    statsButton:SetPoint("TOPRIGHT", -8, -52)
    Fill(statsButton, COLOR.accent)
    Paint(statsButton, "HIGHLIGHT", COLOR.ink, 0.2):SetAllPoints()
    statsButton.text = Text(statsButton, 13, COLOR.ink)
    statsButton.text:SetPoint("CENTER", 0, 0)
    statsButton:SetScript("OnClick", function()
        showStats = not showStats
        Refresh()
    end)
    CreateStatsView(panel)

    for i, slot in ipairs(ns.SLOTS) do
        local row = CreateFrame("Button", nil, panel)
        row:SetSize(GEAR_WIDTH - 2, GEAR_ROW_HEIGHT)
        row:SetPoint("TOPLEFT", 1, -73 - (i - 1) * GEAR_ROW_HEIGHT)
        if i % 2 == 1 then Fill(row, COLOR.window, 0.45) end
        Paint(row, "HIGHLIGHT", COLOR.accent, 0.12):SetAllPoints()
        row.border = Paint(row, "BORDER", COLOR.line)
        row.border:SetSize(18, 18)
        row.border:SetPoint("LEFT", 10, 0)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("LEFT", 11, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- trims the built-in icon bevel
        local slotName = Text(row, 12, COLOR.dim, 66)
        slotName:SetPoint("LEFT", 36, 0)
        slotName:SetText(ns.SLOT_NAMES[slot])
        row.item = Text(row, 13, COLOR.text, 170)
        row.item:SetPoint("LEFT", 102, 0)
        row.level = Text(row, 13, COLOR.text, 24)
        row.level:SetFont(NUMBER_FONT, 11, "")
        row.level:SetPoint("LEFT", 274, 0)
        row.note = Text(row, 11, COLOR.red, 86)
        row.note:SetPoint("LEFT", 300, 0)
        row:SetScript("OnEnter", ShowItemTooltip)
        row:SetScript("OnLeave", HideTooltip)
        gearRows[slot] = row
    end
    return panel
end

local function RefreshGear(entry)
    local verdict = entry and entry.verdict
    for _, row in pairs(gearRows) do row:SetShown(verdict ~= nil and not showStats) end
    statsView:SetShown(verdict ~= nil and showStats)
    statsButton:SetShown(verdict ~= nil)
    statsButton.text:SetText(showStats and "Items" or "Stats")
    if verdict and showStats then RefreshStatsView(entry) end
    gearTitle:SetText(entry and entry.member.name or "No player selected")
    SetClass(gearClass, entry and entry.member.class)
    gearTitle:ClearAllPoints()
    gearTitle:SetPoint("TOPLEFT", gearClass:IsShown() and 41 or 12, -8)
    gearRole:SetShown(entry ~= nil)
    if entry then
        gearRole.member = entry.member
        gearRole.text:SetText("Role: " .. (ROLE_NAMES[RoleOf(entry.member) or ""] or "not set"))
    end
    local class = ClassColor(entry and entry.member.class)
    SetColor(gearTitle, class)
    gearAccent:SetColorTexture(class[1], class[2], class[3], 1)
    gearScore:SetText(verdict and tostring(entry.score) or "")
    if not verdict then
        SetColor(gearUpgrades, COLOR.dim)
        gearStats:SetText(entry and STATUS[entry.member.status][1] or "")
        gearUpgrades:SetText(entry and "No gear scanned yet. They need to be close to you."
            or "Click a player to see their gear.")
        return
    end
    SetColor(gearScore, ScoreColor(entry.score))
    gearStats:SetText(("Item level %.1f     Scanned %s"):format(verdict.average, Age(time() - entry.result.time)))
    local weak = #entry.upgrades > 0
    SetColor(gearUpgrades, weak and COLOR.amber or COLOR.green)
    gearUpgrades:SetText(weak and "Upgrade first: " .. ns.SlotList(entry.upgrades) or "No weak slots")

    local notes = {}
    local function mark(slots, text)
        for _, slot in ipairs(slots) do notes[slot] = notes[slot] and notes[slot] .. ", " .. text or text end
    end
    mark(verdict.empty, "Empty")
    mark(verdict.unenchanted, "No enchant")
    mark(verdict.low, "Low")
    for slot, row in pairs(gearRows) do
        local item = entry.result.items[slot]
        local color = item and QualityColor(item.quality) or COLOR.line
        row.link = item and item.link
        row.border:SetColorTexture(color[1], color[2], color[3], 1)
        row.icon:SetShown(item ~= nil)
        if item then row.icon:SetTexture(GetIcon and GetIcon(item.link) or 134400) end -- 134400: question mark
        row.item:SetText(item and (item.link:match("|h%[(.-)%]|h") or item.link) or "-")
        SetColor(row.item, item and color or COLOR.dim)
        row.level:SetText(item and tostring(item.level) or "")
        row.note:SetText(notes[slot] or "")
    end
end

---------------------------------------------------------------- group list (left)

local function Matches(entry)
    local member = entry.member
    return (not next(classFilter) or classFilter[member.class or ""]) and (not next(roleFilter) or roleFilter[RoleOf(member) or ""])
end

local function Filtered(list)
    local shown = {}
    for _, entry in ipairs(list) do
        if Matches(entry) then shown[#shown + 1] = entry end
    end
    return shown
end

-- One button of the filter bar. set and key: what it switches; without them it clears every filter.
local function FilterButton(panel, x, width, set, key, name)
    local button = CreateFrame("Button", nil, panel)
    button:SetSize(width, 22)
    button:SetPoint("TOPLEFT", x, -6)
    button.on = Paint(button, "BACKGROUND", COLOR.accent)
    button.on:SetAllPoints()
    button.set, button.key = set, key
    if set == classFilter then
        button.icon = ClassIcon(button, 18, 2)
        SetClass(button.icon, key)
    else
        button.text = Text(button, 13, COLOR.dim)
        button.text:SetPoint("CENTER", 0, 0)
        button.text:SetText(name)
    end
    Paint(button, "HIGHLIGHT", COLOR.accent, 0.2):SetAllPoints()
    button:SetScript("OnClick", function()
        if set then
            set[key] = not set[key] or nil
        else
            wipe(classFilter)
            wipe(roleFilter)
        end
        Refresh()
    end)
    button:SetScript("OnEnter", function()
        local count = 0
        for _, member in ipairs(ns.members) do
            if not set or set == classFilter and member.class == key or set == roleFilter and RoleOf(member) == key then count = count + 1 end
        end
        GameTooltip:SetOwner(button, "ANCHOR_TOP")
        GameTooltip:AddLine(("%s: %d in the group"):format(set and name or "Everyone", count), 1, 1, 1)
        if set == roleFilter then GameTooltip:AddLine("Set someone's role at the top right of their gear.", 0.7, 0.8, 0.7) end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", HideTooltip)
    filterButtons[#filterButtons + 1] = button
end

local function CreateFilters(panel)
    for i, class in ipairs(CLASS_ORDER) do
        local name = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class] or class
        FilterButton(panel, 10 + (i - 1) * 25, 22, classFilter, class, name)
    end
    for i, role in ipairs(ROLES) do FilterButton(panel, 246 + (i - 1) * 62, 58, roleFilter, role, ROLE_NAMES[role]) end
    FilterButton(panel, 432, 36, nil, nil, "All")
end

local function RefreshFilters()
    local filtering = next(classFilter) or next(roleFilter)
    for _, button in ipairs(filterButtons) do
        local on
        if button.set then on = button.set[button.key] or false else on = not filtering end
        button.on:SetShown(on)
        if button.icon then button.icon:SetAlpha((on or not next(classFilter)) and 1 or 0.4) end
        if button.text then SetColor(button.text, on and COLOR.ink or COLOR.dim) end
    end
end

local listSort = Sorter("gear", {
    name = function(entry) return entry.member.name:lower() end,
    score = function(entry) return entry.score end,
    level = function(entry) return entry.verdict and entry.verdict.average end,
    enchants = function(entry) return entry.verdict and #entry.verdict.unenchanted end,
    need = function(entry) return entry.behind end,
    status = function(entry) return STATUS[entry.member.status][1] end,
})

local function GetRow(index)
    if rows[index] then return rows[index] end
    local row = CreateFrame("Button", nil, content)
    row:SetSize(LIST_WIDTH - 10, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
    if index % 2 == 1 then Fill(row, COLOR.window, 0.45) end
    row.selection = Paint(row, "BORDER", COLOR.accent, 0.16)
    row.selection:SetAllPoints()
    Paint(row, "HIGHLIGHT", COLOR.accent, 0.1):SetAllPoints()
    row.class = Paint(row, "ARTWORK", COLOR.accent)
    row.class:SetPoint("LEFT", 0, 0)
    row.class:SetSize(3, ROW_HEIGHT - 6)
    row.icon = ClassIcon(row, 18, 9)
    for column, place in pairs(COLUMNS) do
        row[column] = Text(row, 13, COLOR.text, place[2])
        row[column]:SetPoint("LEFT", place[1], column == "score" and 2 or 0)
    end
    -- Score bar: this player's score next to the best in the group.
    local track = Paint(row, "BORDER", COLOR.line)
    track:SetPoint("BOTTOMLEFT", COLUMNS.score[1], 3)
    track:SetSize(COLUMNS.score[2], 2)
    row.bar = Paint(row, "ARTWORK", COLOR.accent)
    row.bar:SetPoint("BOTTOMLEFT", COLUMNS.score[1], 3)
    row.bar:SetSize(1, 2)
    row.tag = Paint(row, "BORDER", COLOR.accent, 0.18)
    row.tag:SetPoint("LEFT", COLUMNS.need[1], 0)
    row.tag:SetSize(COLUMNS.need[2], 17)
    for _, column in ipairs({ "score", "level", "enchants" }) do row[column]:SetFont(NUMBER_FONT, 12, "") end
    row.need:SetFont(FONT, 12, "")
    row.need:SetJustifyH("CENTER")
    row:SetScript("OnClick", function(self)
        selected = self.guid
        Refresh()
    end)
    rows[index] = row
    return row
end

function Refresh()
    if not (window and window:IsShown()) then return end
    local list = ns.RankGroup()
    local scanned, best, chosen = 0, 1, nil
    for _, entry in ipairs(list) do
        best = math.max(best, entry.score or 0)
        if entry.member.scanned then scanned = scanned + 1 end
        if entry.member.guid == selected then chosen = entry end
    end
    local shown = listSort:Apply(Filtered(list))
    RefreshFilters()
    for i, entry in ipairs(shown) do
        local row, member, verdict = GetRow(i), entry.member, entry.verdict
        row.guid = member.guid
        row.selection:SetShown(member.guid == selected)

        local class = ClassColor(member.class)
        row.class:SetColorTexture(class[1], class[2], class[3], 1)
        SetClass(row.icon, member.class)
        row.name:SetText(member.name)
        SetColor(row.name, class)

        row.score:SetText(verdict and tostring(entry.score) or "-")
        local scoreColor = verdict and ScoreColor(entry.score) or COLOR.dim
        SetColor(row.score, scoreColor)
        row.bar:SetShown(verdict ~= nil)
        if verdict then
            row.bar:SetWidth(math.max(1, COLUMNS.score[2] * entry.score / best))
            row.bar:SetColorTexture(scoreColor[1], scoreColor[2], scoreColor[3], 1)
        end
        row.level:SetText(verdict and ("%.1f"):format(verdict.average) or "-")
        local missing = verdict and #verdict.unenchanted
        row.enchants:SetText(missing and tostring(missing) or "-")
        SetColor(row.enchants, not missing and COLOR.dim or missing == 0 and COLOR.green or COLOR.red)

        local need = NEED[entry.need]
        row.need:SetText(need and need[1] or "-")
        SetColor(row.need, need and need[2] or COLOR.dim)
        row.tag:SetShown(need ~= nil)
        if need then row.tag:SetColorTexture(need[2][1], need[2][2], need[2][3], 0.18) end

        local status = STATUS[member.status]
        row.status:SetText(status[1])
        SetColor(row.status, status[2])
        row:Show()
    end
    for i = #shown + 1, #rows do rows[i]:Hide() end
    emptyText:SetShown(#shown == 0)
    SetListHeight(#shown * ROW_HEIGHT)

    summary:SetText(ns.IsPaused() or ("%d of %d scanned"):format(scanned, #ns.members))
    local neediest, color = list[1], COLOR.accent
    if not (neediest and neediest.behind) then
        needLine:SetText("Scan at least two players to see who needs upgrades most.")
    elseif neediest.need == "low" then
        color = COLOR.green
        needLine:SetText("Everyone scanned is close to the group's average gear score.")
    else
        color = NEED[neediest.need][2]
        needLine:SetText(("Most in need: %s, %d%% below average (%s)"):format(
            neediest.member.name, math.floor(neediest.behind * 100 + 0.5), ns.SlotList(neediest.upgrades)))
    end
    needBar:SetColorTexture(color[1], color[2], color[3], 1)
    RefreshGear(chosen)
    if currentTab == "stats" then ns.RefreshStats() end
    if currentTab == "loot" then ns.RefreshLoot() end
    if currentTab == "history" then ns.RefreshHistory() end
    if currentTab == "attendance" then ns.RefreshAttendance() end
    if currentTab == "options" then ns.RefreshOptions() end
end
ns.OnChanged = function() Refresh() end

local function CreateListPanel()
    local panel = CreateFrame("Frame", nil, window)
    panel:SetSize(LIST_WIDTH, PANEL_HEIGHT)
    panel:SetPoint("TOPLEFT", SIDE, -PANEL_TOP)
    InkPanel(panel)

    CreateFilters(panel)
    local titles = { name = "Player", score = "Score", level = "iLvl", enchants = "No enchant", need = "Need", status = "Status" }
    for column, title in pairs(titles) do
        listSort:AddTitle(panel, column, COLUMNS[column][1] + 1, FILTERS + 10, COLUMNS[column][2], title, column == "need")
    end
    local rule = Paint(panel, "ARTWORK", COLOR.border)
    rule:SetPoint("TOPLEFT", 1, -(FILTERS + 30))
    rule:SetSize(LIST_WIDTH - 2, 1)
    emptyText = Text(panel, 14, COLOR.dim)
    emptyText:SetPoint("TOPLEFT", 14, -(FILTERS + 42))
    emptyText:SetText("Nobody matches these filters. Click All to show everyone.")

    content, SetListHeight = ScrollArea(panel, FILTERS + 32, LIST_WIDTH - 10, LIST_VIEW, ROW_HEIGHT)
    return panel
end

---------------------------------------------------------------- tabs

local function SelectTab(key)
    currentTab = key
    if key ~= "options" then lastTab, ns.db.tab = key, key end
    HideTooltip()
    for name, tab in pairs(tabs) do
        tab.active:SetShown(name == key)
        SetColor(tab.label, name == key and COLOR.paper or COLOR.ink)
        for _, panel in ipairs(panels[name]) do panel:SetShown(name == key) end
    end
    Refresh()
end

local function CreateTab(key, label, height, point, x, y)
    local tab = CreateFrame("Button", nil, window)
    tab:SetSize(TAB_WIDTH, height)
    tab:SetPoint(point, x, y)
    Fill(tab, COLOR.paper)
    Outline(tab, COLOR.ink)
    Paint(tab, "HIGHLIGHT", COLOR.line, 0.2):SetAllPoints()
    tab.active = Paint(tab, "ARTWORK", COLOR.ink) -- the open tab is printed solid
    tab.active:SetAllPoints()
    tab.label = Text(tab, 14, COLOR.ink)
    tab.label:SetPoint("CENTER", 0, 0)
    tab.label:SetText(label)
    tab:SetScript("OnClick", function()
        if key == "options" and currentTab == key then key = lastTab end -- a second click closes the options
        SelectTab(key)
    end)
    tabs[key] = tab
end

---------------------------------------------------------------- window

local function CreateWindow()
    window = CreateFrame("Frame", "RaidGearCheckFrame", UIParent)
    window:Hide()
    window:SetSize(WIDTH, HEIGHT)
    PlaceWindow()
    window:SetFrameStrata("HIGH")
    window:SetClampedToScreen(true)
    Fill(window, COLOR.paper)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", function()
        window:StopMovingOrSizing()
        window:SetUserPlaced(false)
        SavePosition()
        PlaceWindow()
    end)
    tinsert(UISpecialFrames, "RaidGearCheckFrame") -- Escape closes it

    Art(window, "BORDER", "Header", WIDTH, HEADER, 0, 1896 / 2048, 0, 328 / 512):SetPoint("TOPLEFT", 0, 0)

    local title = Text(window, 40, COLOR.ink)
    title:SetFont(TITLE_FONT, 40, "")
    title:SetPoint("TOP", 0, -25)
    title:SetText("Raid Gear Check")
    summary = Text(window, 14, COLOR.ink)
    summary:SetPoint("TOP", 0, -68)

    -- The printed frame: a heavy and a fine line, knotwork corners, and vines beside the panels.
    local trim = CreateFrame("Frame", nil, window)
    trim:SetAllPoints()
    for _, line in ipairs({ { 5, 3, 0 }, { 11, 1, CORNER } }) do
        local inset, thick, gap = line[1], line[2], math.max(line[1], line[3])
        for _, edge in ipairs({ "TOP", "BOTTOM" }) do
            local y = edge == "TOP" and -inset or inset
            local rule = Paint(trim, "BORDER", COLOR.ink)
            rule:SetPoint(edge, 0, y)
            rule:SetSize(WIDTH - 2 * gap, thick)
        end
        for _, edge in ipairs({ "LEFT", "RIGHT" }) do
            local rule = Paint(trim, "BORDER", COLOR.ink)
            rule:SetPoint(edge, edge == "LEFT" and inset or -inset, 0)
            rule:SetSize(thick, HEIGHT - 2 * gap)
        end
    end
    Art(trim, "ARTWORK", "Corner", CORNER, CORNER, 0, 1, 0, 1):SetPoint("TOPLEFT", 0, 0)
    Art(trim, "ARTWORK", "Corner", CORNER, CORNER, 1, 0, 0, 1):SetPoint("TOPRIGHT", 0, 0)
    Art(trim, "ARTWORK", "Corner", CORNER, CORNER, 0, 1, 1, 0):SetPoint("BOTTOMLEFT", 0, 0)
    Art(trim, "ARTWORK", "Corner", CORNER, CORNER, 1, 0, 1, 0):SetPoint("BOTTOMRIGHT", 0, 0)
    Art(trim, "ARTWORK", "Vine", 18, PANEL_HEIGHT, 0, 0.75, 0, 840 / 1024):SetPoint("TOPLEFT", 13, -PANEL_TOP)
    Art(trim, "ARTWORK", "Vine", 18, PANEL_HEIGHT, 0.75, 0, 0, 840 / 1024):SetPoint("TOPRIGHT", -13, -PANEL_TOP)

    local close = CreateFrame("Button", nil, trim) -- above the frame lines
    close:SetSize(24, 24)
    close:SetPoint("TOPRIGHT", -SIDE, -20)
    Fill(close, COLOR.paper)
    Outline(close, COLOR.ink)
    Paint(close, "HIGHLIGHT", COLOR.ink, 0.25):SetAllPoints()
    local cross = Text(close, 15, COLOR.ink)
    cross:SetPoint("CENTER", 0, 0)
    cross:SetText("X")
    close:SetScript("OnClick", function() window:Hide() end)

    CreateGrip(trim)

    local banner = CreateFrame("Frame", nil, window)
    local bannerLeft = SIDE + 5 * (TAB_WIDTH + 6) + 6 -- right of the tabs
    banner:SetPoint("TOPLEFT", bannerLeft, -(HEADER + 6))
    banner:SetSize(WIDTH - SIDE - bannerLeft, 30)
    Fill(banner, COLOR.panel)
    needBar = Paint(banner, "ARTWORK", COLOR.accent)
    needBar:SetPoint("TOPLEFT", 0, 0)
    needBar:SetSize(3, 30)
    needLine = Text(banner, 14, COLOR.text, WIDTH - SIDE - bannerLeft - 24)
    needLine:SetPoint("LEFT", 14, 0)

    panels.gear = { CreateListPanel(), CreateGearPanel() }
    panels.stats = { ns.CreateStatsPanel(window) }
    panels.loot = { ns.CreateLootPanel(window) }
    panels.history = { ns.CreateHistoryPanels(window) }
    panels.attendance = { ns.CreateAttendancePanel(window) }
    panels.options = { ns.CreateOptionsPanel(window) }
    for i, tab in ipairs({
        { "gear", "Gear" }, { "stats", "Stats" }, { "loot", "Loot" }, { "history", "History" }, { "attendance", "Attendance" },
    }) do
        CreateTab(tab[1], tab[2], 30, "TOPLEFT", SIDE + (i - 1) * (TAB_WIDTH + 6), -(HEADER + 6))
    end
    CreateTab("options", "Options", 26, "BOTTOMLEFT", SIDE, FOOT)
    SelectTab(panels[ns.db.tab] and ns.db.tab or "gear")

    FlatButton("Report to chat", 116, -SIDE - 98, ns.Report)
    FlatButton("Rescan", 90, -SIDE, ns.Rescan, true)

    window:SetScript("OnShow", function()
        selected = selected or ns.Plain(UnitGUID("player"))
        ns.windowOpen = true
        PlaceWindow() -- the screen may have changed size since
        ns.RefreshRoster()
    end)
    window:SetScript("OnHide", function()
        ns.quietTooltip = false
        ns.windowOpen = false
        ns.UpdateScanning()
    end)
end

local function OpenTab(key)
    if not window then CreateWindow() end
    window:Show()
    SelectTab(key)
end

function ns.Toggle()
    if not window then CreateWindow() end
    window:SetShown(not window:IsShown())
end

SLASH_RAIDGEARCHECK1 = "/rgc"
SLASH_RAIDGEARCHECK2 = "/gearcheck"
SlashCmdList.RAIDGEARCHECK = function(input)
    local command, value = (input or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    if command == "" then
        ns.Toggle()
    elseif command == "scan" then
        OpenTab("gear")
        ns.Rescan()
    elseif command == "report" then
        ns.RefreshRoster()
        ns.Report()
    elseif command == "stats" or command == "resist" then
        OpenTab("stats")
    elseif command == "loot" or command == "drops" then
        OpenTab("loot")
    elseif command == "history" then
        OpenTab("history")
    elseif command == "attendance" then
        OpenTab("attendance")
    elseif command == "options" or command == "config" then
        OpenTab("options")
    elseif command == "reset" then
        ns.ResetWindow()
        ns.Print("the window is back in the middle at normal size.")
    elseif command == "alerts" then
        ns.db.lootAlerts = not ns.db.lootAlerts
        ns.OnChanged()
        ns.Print(ns.db.lootAlerts and "you get a chat line when an upgrade drops."
            or "no more chat lines when an upgrade drops. The Loot tab still lists them.")
    elseif command == "minimap" then
        ns.db.minimapButton = not ns.db.minimapButton
        ns.UpdateMinimapButton()
        ns.OnChanged()
        ns.Print(ns.db.minimapButton and "minimap button shown." or "minimap button hidden. /rgc minimap brings it back.")
    elseif command == "min" and tonumber(value) then
        ns.db.minItemLevel = math.max(0, math.floor(tonumber(value)))
        ns.Print(ns.db.minItemLevel == 0 and "low item check is off."
            or ("items below item level %d are now marked low."):format(ns.db.minItemLevel))
        Refresh()
    else
        ns.Print("/rgc opens the window")
        ns.Print("/rgc scan rescans everyone")
        ns.Print("/rgc report posts the results to group chat")
        ns.Print("/rgc stats shows everyone's stats and resistances")
        ns.Print("/rgc loot shows recent drops and who they are for")
        ns.Print("/rgc history shows past raids and who won what")
        ns.Print("/rgc attendance shows who came to each raid")
        ns.Print("/rgc options opens the settings")
        ns.Print("/rgc reset puts the window back in the middle at normal size")
        ns.Print("/rgc alerts turns the chat line for dropped upgrades on or off (only you see it)")
        ns.Print("/rgc minimap shows or hides the minimap button")
        ns.Print("/rgc min 55 marks items below item level 55 (0 turns it off)")
    end
end
