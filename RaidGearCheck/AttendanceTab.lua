-- Attendance tab: how often everyone came over the past year, and who was at each of the latest raids.
local _, ns = ...
local ui, COLOR = ns.ui, ns.ui.COLOR

local ROW_HEIGHT, TOP = 26, 32
local SHOWN_RAIDS = 12
local GRID_LEFT, CELL_WIDTH = 344, 42
local MARK = 14
local GOOD, FAIR = 75, 50    -- attendance percentages for green and amber
local COLUMNS = { -- x offset, width, title
    name = { 36, 108, "Player" }, percent = { 150, 50, "Rate" }, raids = { 206, 62, "Raids" }, last = { 274, 60, "Last seen" },
}

local panel, content, SetContentHeight, emptyText
local rows, headers = {}, {}
local values = {
    name = function(player) return player.name:lower() end,
    percent = function(player) return player.raids end,
    raids = function(player) return player.raids end,
    last = function(player) return player.lastSeen end,
}
for i = 1, SHOWN_RAIDS do -- a raid's column: those who were there first
    values["raid" .. i] = function(player)
        local raid = headers[i].raid
        return raid and raid.players[player.name] and 1 or 0
    end
end
local sort = ui.Sorter("attendance", values)

local function ShowRaidTooltip(header)
    local raid, present = header.raid, 0
    for _ in pairs(raid.players) do present = present + 1 end
    GameTooltip:SetOwner(header, "ANCHOR_TOP")
    GameTooltip:AddLine(raid.name, 0.98, 0.88, 0.6)
    GameTooltip:AddLine(date("%A, %b %d %Y", raid.start), 1, 1, 1)
    GameTooltip:AddLine(("%d players, %d bosses killed"):format(present, #raid.bosses), 0.7, 0.8, 0.7)
    GameTooltip:Show()
end

local function HideTooltip() GameTooltip:Hide() end

local function GetRow(index)
    local row = rows[index]
    if row then return row end
    row = CreateFrame("Frame", nil, content)
    row:SetSize(ui.PANEL_WIDTH - 10, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
    if index % 2 == 1 then ui.Fill(row, COLOR.window, 0.45) end
    for column, place in pairs(COLUMNS) do
        row[column] = ui.Text(row, 13, COLOR.text, place[2])
        row[column]:SetPoint("LEFT", place[1], 0)
        if column ~= "name" then row[column]:SetFont(ui.NUMBER_FONT, 12, "") end
    end
    row.class = ui.ClassIcon(row, 18, 12)
    row.marks = {}
    for i = 1, SHOWN_RAIDS do
        local mark = ui.Paint(row, "ARTWORK", COLOR.green)
        mark:SetPoint("LEFT", GRID_LEFT + (i - 1) * CELL_WIDTH + (CELL_WIDTH - MARK) / 2, 0)
        mark:SetSize(MARK, MARK)
        row.marks[i] = mark
    end
    rows[index] = row
    return row
end

function ns.RefreshAttendance()
    local raids = ns.db.raids or {}
    local players, total = ns.LootTotals()
    table.sort(players, function(a, b)
        if a.raids ~= b.raids then return a.raids > b.raids end
        return a.name < b.name
    end)

    for i, header in ipairs(headers) do
        header.raid = raids[i]
        header:SetShown(raids[i] ~= nil)
        header.text:SetText(raids[i] and date("%m/%d", raids[i].start) or "")
    end
    for i, player in ipairs(sort:Apply(players)) do
        local row = GetRow(i)
        local percent = math.floor(player.raids * 100 / total + 0.5)
        local class = ui.ClassColor(player.class)
        local rate = percent >= GOOD and COLOR.green or percent >= FAIR and COLOR.amber or COLOR.red
        ui.SetClass(row.class, player.class)
        row.name:SetText(player.name)
        row.name:SetTextColor(class[1], class[2], class[3])
        row.percent:SetText(percent .. "%")
        row.percent:SetTextColor(rate[1], rate[2], rate[3])
        row.raids:SetText(("%d of %d"):format(player.raids, total))
        row.last:SetText(date("%b %d", player.lastSeen))
        for n, mark in ipairs(row.marks) do
            local raid = raids[n]
            local color = raid and raid.players[player.name] and COLOR.green or COLOR.line
            mark:SetShown(raid ~= nil)
            mark:SetColorTexture(color[1], color[2], color[3], color == COLOR.green and 0.85 or 0.6)
        end
        row:Show()
    end
    for i = #players + 1, #rows do rows[i]:Hide() end
    SetContentHeight(#players * ROW_HEIGHT)
    emptyText:SetShown(#players == 0)
end

function ns.CreateAttendancePanel(window)
    panel = CreateFrame("Frame", nil, window)
    panel:SetSize(ui.PANEL_WIDTH, ui.PANEL_HEIGHT)
    panel:SetPoint("TOPLEFT", ui.SIDE, -ui.PANEL_TOP)
    ui.InkPanel(panel)
    local rule = ui.Paint(panel, "ARTWORK", COLOR.border)
    rule:SetPoint("TOPLEFT", 1, -(TOP - 2))
    rule:SetSize(ui.PANEL_WIDTH - 2, 1)
    for column, place in pairs(COLUMNS) do sort:AddTitle(panel, column, place[1] + 1, 10, place[2], place[3]) end
    for i = 1, SHOWN_RAIDS do -- one column per raid, latest first; hover the date for details
        local header = sort:AddTitle(panel, "raid" .. i, 1 + GRID_LEFT + (i - 1) * CELL_WIDTH, 10, CELL_WIDTH, "", true)
        header.text:SetFont(ui.NUMBER_FONT, 11, "")
        header:SetScript("OnEnter", ShowRaidTooltip)
        header:SetScript("OnLeave", HideTooltip)
        headers[i] = header
    end
    content, SetContentHeight = ui.ScrollArea(panel, TOP, ui.PANEL_WIDTH - 10, ui.PANEL_HEIGHT - TOP - 2, ROW_HEIGHT)
    emptyText = ui.Text(panel, 14, COLOR.dim)
    emptyText:SetPoint("TOPLEFT", 13, -TOP - 10)
    emptyText:SetText("Nothing recorded yet. Your next raid is saved automatically.")
    panel:SetScript("OnHide", HideTooltip)
    return panel
end
