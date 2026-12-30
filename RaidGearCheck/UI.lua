-- The window and slash commands. Gear tab: group on the left, the selected player's gear on the right.
-- Loot tab: see Drops.lua. History and Attendance tabs: see HistoryTab.lua, AttendanceTab.lua.
local _, ns = ...

local WIDTH, HEIGHT, HEADER = 948, 688, 164
local SIDE, FOOT = 36, 20    -- paper margin left and right of the panels, and below the buttons
local PANEL_TOP, PANEL_HEIGHT = 210, 420
local LIST_WIDTH, GEAR_WIDTH = 476, 388
local ROW_HEIGHT, GEAR_ROW_HEIGHT = 26, 20
local TAB_WIDTH = 90
local CORNER = 64            -- size of the knotwork corners
local LIST_VIEW = PANEL_HEIGHT - 34 -- visible height of the list, below its column titles
-- Bundled fonts, both under the SIL Open Font License (see Media\\Fonts).
local FONT = "Interface\\AddOns\\RaidGearCheck\\Media\\Fonts\\Marcellus-Regular.ttf"
local TITLE_FONT = "Interface\\AddOns\\RaidGearCheck\\Media\\Fonts\\MacondoSwashCaps-Regular.ttf"
local NUMBER_FONT = "Fonts\\FRIZQT__.TTF" -- the game's own: the bundled font's 1 looks like a capital I
local MEDIA = "Interface\\AddOns\\RaidGearCheck\\Media\\"

local COLUMNS = { -- x offset, width
    name = { 14, 114 }, score = { 134, 52 }, level = { 196, 40 }, enchants = { 244, 74 }, need = { 324, 58 }, status = { 390, 82 },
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

local window, content, SetListHeight, summary, needLine, needBar
local gearTitle, gearScore, gearStats, gearUpgrades, gearAccent
local rows, gearRows = {}, {}
local tabs, panels = {}, {}         -- tab buttons by key; the panels each tab shows
local currentTab = "gear"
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
local function Sorter(values)
    local sort, titles = {}, {}
    local key, reversed = nil, false

    local function Mark()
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
            if key ~= name then
                key, reversed = name, false
            elseif not reversed then
                reversed = true
            else
                key, reversed = nil, false
            end
            Mark()
            ns.OnChanged()
        end)
        titles[name] = title
        return title
    end

    -- A sorted copy; equal items stay in the order they came in.
    function sort:Apply(list)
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
    Paint = Paint, Fill = Fill, InkPanel = InkPanel, Text = Text, ClassColor = ClassColor, QualityColor = QualityColor,
    GetIcon = GetIcon, COLOR = COLOR, NUMBER_FONT = NUMBER_FONT, TITLE_FONT = TITLE_FONT,
    ScrollArea = ScrollArea, Sorter = Sorter, PANEL_TOP = PANEL_TOP, PANEL_HEIGHT = PANEL_HEIGHT,
    PANEL_WIDTH = WIDTH - 2 * SIDE, SIDE = SIDE,
}

-- A checkbox in the bottom row that switches ns.db[key].
local function Checkbox(label, width, x, key)
    local button = CreateFrame("Button", nil, window)
    button:SetSize(width, 26)
    button:SetPoint("BOTTOMLEFT", x, FOOT)
    local box = Paint(button, "BORDER", COLOR.ink)
    box:SetPoint("LEFT", 0, 0)
    box:SetSize(16, 16)
    local inside = Paint(button, "ARTWORK", COLOR.paper)
    inside:SetPoint("LEFT", 1, 0)
    inside:SetSize(14, 14)
    local mark = Paint(button, "OVERLAY", COLOR.ink)
    mark:SetPoint("LEFT", 3, 0)
    mark:SetSize(10, 10)
    mark:SetShown(ns.db[key])
    local text = Text(button, 14, COLOR.ink)
    text:SetPoint("LEFT", 24, 0)
    text:SetText(label)
    button:SetScript("OnClick", function()
        ns.db[key] = not ns.db[key]
        mark:SetShown(ns.db[key])
        ns.UpdateScanning()
        ns.OnChanged()
    end)
end

---------------------------------------------------------------- gear panel (right)

local function ShowItemTooltip(row)
    if not row.link then return end
    ns.quietTooltip = true -- no loot helper lines on gear somebody already wears
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(row.link)
    GameTooltip:Show()
end

local function CreateGearPanel()
    local panel = CreateFrame("Frame", nil, window)
    panel:SetSize(GEAR_WIDTH, PANEL_HEIGHT)
    panel:SetPoint("TOPRIGHT", -SIDE, -PANEL_TOP)
    InkPanel(panel)
    gearAccent = Paint(panel, "ARTWORK", COLOR.accent)
    gearAccent:SetPoint("TOPLEFT", 0, 0)
    gearAccent:SetSize(GEAR_WIDTH, 2)

    gearTitle = Text(panel, 22, COLOR.text, 260)
    gearTitle:SetFont(TITLE_FONT, 22, "")
    gearTitle:SetPoint("TOPLEFT", 12, -8)
    gearScore = Text(panel, 22, COLOR.text)
    gearScore:SetFont(NUMBER_FONT, 20, "")
    gearScore:SetPoint("TOPRIGHT", -12, -9)
    gearStats = Text(panel, 12, COLOR.dim, GEAR_WIDTH - 24)
    gearStats:SetFont(NUMBER_FONT, 11, "")
    gearStats:SetPoint("TOPLEFT", 12, -35)
    gearUpgrades = Text(panel, 13, COLOR.amber, GEAR_WIDTH - 24)
    gearUpgrades:SetPoint("TOPLEFT", 12, -52)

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
    for _, row in pairs(gearRows) do row:SetShown(entry ~= nil and entry.verdict ~= nil) end
    local verdict = entry and entry.verdict
    gearTitle:SetText(entry and entry.member.name or "No player selected")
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

local Refresh

local listSort = Sorter({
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
    for _, entry in ipairs(list) do best = math.max(best, entry.score or 0) end
    for i, entry in ipairs(listSort:Apply(list)) do
        local row, member, verdict = GetRow(i), entry.member, entry.verdict
        if member.scanned then scanned = scanned + 1 end
        if member.guid == selected then chosen = entry end
        row.guid = member.guid
        row.selection:SetShown(member.guid == selected)

        local class = ClassColor(member.class)
        row.class:SetColorTexture(class[1], class[2], class[3], 1)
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
    for i = #list + 1, #rows do rows[i]:Hide() end

    SetListHeight(#list * ROW_HEIGHT)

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
    if currentTab == "loot" then ns.RefreshLoot() end
    if currentTab == "history" then ns.RefreshHistory() end
    if currentTab == "attendance" then ns.RefreshAttendance() end
end
ns.OnChanged = function() Refresh() end

local function CreateListPanel()
    local panel = CreateFrame("Frame", nil, window)
    panel:SetSize(LIST_WIDTH, PANEL_HEIGHT)
    panel:SetPoint("TOPLEFT", SIDE, -PANEL_TOP)
    InkPanel(panel)

    local titles = { name = "Player", score = "Score", level = "iLvl", enchants = "No enchant", need = "Need", status = "Status" }
    for column, title in pairs(titles) do
        listSort:AddTitle(panel, column, COLUMNS[column][1] + 1, 10, COLUMNS[column][2], title, column == "need")
    end
    local rule = Paint(panel, "ARTWORK", COLOR.border)
    rule:SetPoint("TOPLEFT", 1, -30)
    rule:SetSize(LIST_WIDTH - 2, 1)

    content, SetListHeight = ScrollArea(panel, 32, LIST_WIDTH - 10, LIST_VIEW, ROW_HEIGHT)
    return panel
end

---------------------------------------------------------------- tabs

local function SelectTab(key)
    currentTab = key
    HideTooltip()
    for name, tab in pairs(tabs) do
        tab.active:SetShown(name == key)
        SetColor(tab.label, name == key and COLOR.paper or COLOR.ink)
        for _, panel in ipairs(panels[name]) do panel:SetShown(name == key) end
    end
    Refresh()
end

local function CreateTab(key, label, x)
    local tab = CreateFrame("Button", nil, window)
    tab:SetSize(TAB_WIDTH, 30)
    tab:SetPoint("TOPLEFT", x, -(HEADER + 6))
    Fill(tab, COLOR.paper)
    Outline(tab, COLOR.ink)
    Paint(tab, "HIGHLIGHT", COLOR.line, 0.2):SetAllPoints()
    tab.active = Paint(tab, "ARTWORK", COLOR.ink) -- the open tab is printed solid
    tab.active:SetAllPoints()
    tab.label = Text(tab, 14, COLOR.ink)
    tab.label:SetPoint("CENTER", 0, 0)
    tab.label:SetText(label)
    tab:SetScript("OnClick", function() SelectTab(key) end)
    tabs[key] = tab
end

---------------------------------------------------------------- window

local function CreateWindow()
    window = CreateFrame("Frame", "RaidGearCheckFrame", UIParent)
    window:Hide()
    window:SetSize(WIDTH, HEIGHT)
    window:SetPoint("CENTER", 0, 0)
    window:SetFrameStrata("HIGH")
    window:SetClampedToScreen(true)
    Fill(window, COLOR.paper)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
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

    local banner = CreateFrame("Frame", nil, window)
    local bannerLeft = SIDE + 4 * (TAB_WIDTH + 6) + 6 -- right of the tabs
    banner:SetPoint("TOPLEFT", bannerLeft, -(HEADER + 6))
    banner:SetSize(WIDTH - SIDE - bannerLeft, 30)
    Fill(banner, COLOR.panel)
    needBar = Paint(banner, "ARTWORK", COLOR.accent)
    needBar:SetPoint("TOPLEFT", 0, 0)
    needBar:SetSize(3, 30)
    needLine = Text(banner, 14, COLOR.text, WIDTH - SIDE - bannerLeft - 24)
    needLine:SetPoint("LEFT", 14, 0)

    panels.gear = { CreateListPanel(), CreateGearPanel() }
    panels.loot = { ns.CreateLootPanel(window) }
    panels.history = { ns.CreateHistoryPanels(window) }
    panels.attendance = { ns.CreateAttendancePanel(window) }
    CreateTab("gear", "Gear", SIDE)
    CreateTab("loot", "Loot", SIDE + TAB_WIDTH + 6)
    CreateTab("history", "History", SIDE + 2 * (TAB_WIDTH + 6))
    CreateTab("attendance", "Attendance", SIDE + 3 * (TAB_WIDTH + 6))
    SelectTab(currentTab)

    Checkbox("Check head, shoulder and leg enchants", 280, SIDE, "extraEnchants")
    Checkbox("Show upgrades on item tooltips", 235, 330, "lootTips")

    FlatButton("Report to chat", 116, -SIDE - 98, ns.Report)
    FlatButton("Rescan", 90, -SIDE, ns.Rescan, true)

    window:SetScript("OnShow", function()
        selected = selected or ns.Plain(UnitGUID("player"))
        ns.windowOpen = true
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
    elseif command == "loot" or command == "drops" then
        OpenTab("loot")
    elseif command == "history" then
        OpenTab("history")
    elseif command == "attendance" then
        OpenTab("attendance")
    elseif command == "alerts" then
        ns.db.lootAlerts = not ns.db.lootAlerts
        ns.Print(ns.db.lootAlerts and "you get a chat line when an upgrade drops."
            or "no more chat lines when an upgrade drops. The Loot tab still lists them.")
    elseif command == "minimap" then
        ns.db.minimapButton = not ns.db.minimapButton
        ns.UpdateMinimapButton()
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
        ns.Print("/rgc loot shows recent drops and who they are for")
        ns.Print("/rgc history shows past raids and who won what")
        ns.Print("/rgc attendance shows who came to each raid")
        ns.Print("/rgc alerts turns the chat line for dropped upgrades on or off (only you see it)")
        ns.Print("/rgc minimap shows or hides the minimap button")
        ns.Print("/rgc min 55 marks items below item level 55 (0 turns it off)")
    end
end
