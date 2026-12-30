-- History tab: past raids on the left; on the right who won what in one raid, or everyone's running total.
local _, ns = ...
local ui, COLOR = ns.ui, ns.ui.COLOR

local LIST_WIDTH, GAP = 334, 12
local DETAIL_WIDTH = ui.PANEL_WIDTH - LIST_WIDTH - GAP
local ROW_HEIGHT = 26
local LIST_TOP, DETAIL_TOP = 32, 82
local TOOLTIP_WINS = 12

local LIST_COLUMNS = { -- x offset, width, title
    date = { 12, 52, "Date" }, name = { 68, 122, "Raid" }, week = { 196, 90, "Week" }, items = { 286, 34, "Items" },
}
local RAID_COLUMNS = { a = { 40, 230, "Item" }, b = { 300, 92, "Won by" }, c = { 396, 126, "From" } }
local TOTAL_COLUMNS = {
    a = { 36, 118, "Player" }, b = { 160, 76, "This week" }, c = { 242, 76, "Last week" }, d = { 324, 76, "Past year" },
    e = { 406, 46, "Raids" }, f = { 458, 66, "Last win" },
}

local TOTALS = "totals"
local selected               -- a raid, TOTALS, or nil for the latest raid
local list, detail           -- the two panels with their rows and scroll areas

local function ByStart(raid) return raid.start end
local listSort = ui.Sorter("raids", {
    date = ByStart, week = ByStart,
    name = function(raid) return raid.name:lower() end,
    items = function(raid) return #raid.loot end,
})
local raidSort = ui.Sorter("raid", {
    a = function(entry) return entry.name:lower() end,
    b = function(entry) return entry.winner:lower() end,
    c = function(entry) return entry.boss and entry.boss:lower() end,
})
local totalSort = ui.Sorter("totals", {
    a = function(player) return player.name:lower() end,
    b = function(player) return player.thisWeek end,
    c = function(player) return player.lastWeek end,
    d = function(player) return player.year end,
    e = function(player) return player.raids end,
    f = function(player) return player.wins[1] and player.wins[1].time end,
})

local function WeekLabel(when)
    local weeks = ns.WeeksAgo(when)
    return weeks == 0 and "This week" or weeks == 1 and "Last week" or weeks .. " weeks ago"
end

local function ShortName(name) return name:match("^[^-]+") or name end

local function SetText(text, value, color)
    text:SetText(tostring(value))
    text:SetTextColor(color[1], color[2], color[3])
end

---------------------------------------------------------------- tooltips

local function ShowTooltip(row)
    if row.link then
        ns.quietTooltip = true -- no loot helper lines on items already won
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(row.link)
        GameTooltip:Show()
    elseif row.player and #row.player.wins > 0 then
        local wins = row.player.wins
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:AddLine(ShortName(row.player.name) .. ": items won", 0.98, 0.88, 0.6)
        for i = 1, math.min(TOOLTIP_WINS, #wins) do
            local color = ui.QualityColor(wins[i].quality)
            GameTooltip:AddDoubleLine(wins[i].name, date("%b %d", wins[i].time), color[1], color[2], color[3], 1, 1, 1)
        end
        if #wins > TOOLTIP_WINS then GameTooltip:AddLine(("and %d more"):format(#wins - TOOLTIP_WINS), 0.7, 0.8, 0.7) end
        GameTooltip:Show()
    end
end

local function HideTooltip()
    ns.quietTooltip = false
    GameTooltip:Hide()
end

---------------------------------------------------------------- rows

local function NewRow(parent, index, width)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(width, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
    if index % 2 == 1 then ui.Fill(row, COLOR.window, 0.45) end
    ui.Paint(row, "HIGHLIGHT", COLOR.accent, 0.12):SetAllPoints()
    return row
end

local function ListRow(index)
    local row = list.rows[index]
    if row then return row end
    row = NewRow(list.content, index, LIST_WIDTH - 10)
    row.selection = ui.Paint(row, "BORDER", COLOR.accent, 0.16)
    row.selection:SetAllPoints()
    for column, place in pairs(LIST_COLUMNS) do
        row[column] = ui.Text(row, 13, COLOR.text, place[2])
        row[column]:SetPoint("LEFT", place[1], 0)
    end
    row.date:SetFont(ui.NUMBER_FONT, 11, "")
    row.items:SetFont(ui.NUMBER_FONT, 12, "")
    row.total = ui.Text(row, 14, COLOR.accent, LIST_WIDTH - 30) -- the first row: running total
    row.total:SetPoint("LEFT", 12, 0)
    row:SetScript("OnClick", function(self)
        selected = self.raid
        ns.OnChanged()
    end)
    list.rows[index] = row
    return row
end

local function DetailRow(index)
    local row = detail.rows[index]
    if row then return row end
    row = NewRow(detail.content, index, DETAIL_WIDTH - 10)
    row.border = ui.Paint(row, "BORDER", COLOR.line)
    row.border:SetPoint("LEFT", 12, 0)
    row.border:SetSize(20, 20)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetPoint("LEFT", 13, 0)
    row.icon:SetSize(18, 18)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.winnerClass, row.playerClass = ui.ClassIcon(row, 18, 276), ui.ClassIcon(row, 18, 12)
    row.raid, row.totals = {}, {} -- one set of texts for each view
    for column, place in pairs(RAID_COLUMNS) do
        row.raid[column] = ui.Text(row, 13, COLOR.text, place[2])
        row.raid[column]:SetPoint("LEFT", place[1], 0)
    end
    for column, place in pairs(TOTAL_COLUMNS) do
        row.totals[column] = ui.Text(row, 13, COLOR.text, place[2])
        row.totals[column]:SetPoint("LEFT", place[1], 0)
        if column ~= "a" then row.totals[column]:SetFont(ui.NUMBER_FONT, 12, "") end
    end
    row:SetScript("OnEnter", ShowTooltip)
    row:SetScript("OnLeave", HideTooltip)
    row:SetScript("OnClick", function(self)
        if self.link then HandleModifiedItemClick(self.link) end -- shift-click links it in chat
    end)
    detail.rows[index] = row
    return row
end

local function HideFrom(rows, index)
    for i = index, #rows do rows[i]:Hide() end
end

---------------------------------------------------------------- refresh

local function RefreshList(raids, shown)
    raids = listSort:Apply(raids) -- the running total stays on top
    for i = 1, #raids + 1 do
        local row, raid = ListRow(i), raids[i - 1]
        row.raid = raid or TOTALS
        row.selection:SetShown(shown == row.raid)
        row.total:SetText(raid and "" or "Running total, past year")
        SetText(row.date, raid and date("%b %d", raid.start) or "", COLOR.text)
        SetText(row.name, raid and raid.name or "", COLOR.text)
        SetText(row.week, raid and WeekLabel(raid.start) or "", COLOR.dim)
        SetText(row.items, raid and #raid.loot or "", COLOR.green)
        row:Show()
    end
    HideFrom(list.rows, #raids + 2)
    list.SetContentHeight((#raids + 1) * ROW_HEIGHT)
end

local function ShowView(row, isRaid)
    for _, text in pairs(row.raid) do text:SetShown(isRaid) end
    for _, text in pairs(row.totals) do text:SetShown(not isRaid) end
    row.border:SetShown(isRaid)
    row.icon:SetShown(isRaid)
end

local function RefreshRaid(raid)
    detail.title:SetText(raid.name)
    local present = 0
    for _ in pairs(raid.players) do present = present + 1 end
    detail.stats:SetText(("%s     %s     %d bosses killed     %d players     %d items"):format(
        date("%A, %b %d %Y", raid.start), raid.difficulty, #raid.bosses, present, #raid.loot))
    for i, entry in ipairs(raidSort:Apply(raid.loot)) do
        local row, color = DetailRow(i), ui.QualityColor(entry.quality)
        ShowView(row, true)
        row.link, row.player = entry.link, nil
        ui.SetClass(row.winnerClass, entry.class)
        ui.SetClass(row.playerClass, nil)
        row.border:SetColorTexture(color[1], color[2], color[3], 1)
        row.icon:SetTexture(ui.GetIcon and ui.GetIcon(entry.link) or 134400) -- 134400: question mark
        SetText(row.raid.a, entry.name, color)
        SetText(row.raid.b, ShortName(entry.winner), ui.ClassColor(entry.class))
        SetText(row.raid.c, entry.boss or "-", COLOR.dim)
        row:Show()
    end
    detail.empty:SetText(#raid.loot == 0 and "No loot was recorded in this raid." or "")
    return #raid.loot
end

local function RefreshTotals(raids)
    local totals, items = ns.LootTotals(), 0
    for i, player in ipairs(totalSort:Apply(totals)) do
        local row, texts = DetailRow(i), nil
        ShowView(row, false)
        texts, items = row.totals, items + player.year
        row.link, row.player = nil, player
        ui.SetClass(row.winnerClass, nil)
        ui.SetClass(row.playerClass, player.class)
        SetText(texts.a, player.name, ui.ClassColor(player.class))
        for column, count in pairs({ b = player.thisWeek, c = player.lastWeek, d = player.year }) do
            SetText(texts[column], count, count > 0 and COLOR.green or COLOR.dim)
        end
        SetText(texts.e, player.raids, COLOR.text)
        SetText(texts.f, player.wins[1] and date("%b %d", player.wins[1].time) or "-", COLOR.dim)
        row:Show()
    end
    detail.title:SetText("Running total")
    detail.stats:SetText(("Past year     %d raids     %d items"):format(#raids, items))
    detail.empty:SetText(#totals == 0 and "Nothing recorded yet. Your next raid is saved automatically." or "")
    return #totals
end

function ns.RefreshHistory()
    local raids = ns.db.raids or {}
    local shown = selected or raids[1] or TOTALS
    local isRaid = shown ~= TOTALS
    RefreshList(raids, shown)
    for _, title in ipairs(detail.raidTitles) do title:SetShown(isRaid) end
    for _, title in ipairs(detail.totalTitles) do title:SetShown(not isRaid) end
    local count = isRaid and RefreshRaid(shown) or not isRaid and RefreshTotals(raids) or 0
    HideFrom(detail.rows, count + 1)
    detail.SetContentHeight(count * ROW_HEIGHT)
end

---------------------------------------------------------------- panels

local function Titles(frame, columns, top, sort)
    local titles = {}
    for column, place in pairs(columns) do
        titles[#titles + 1] = sort:AddTitle(frame, column, place[1] + 1, top, place[2], place[3])
    end
    return titles
end

local function Panel(window, width, x, top)
    local frame = CreateFrame("Frame", nil, window)
    frame:SetSize(width, ui.PANEL_HEIGHT)
    frame:SetPoint("TOPLEFT", x, -ui.PANEL_TOP)
    ui.InkPanel(frame)
    local rule = ui.Paint(frame, "ARTWORK", COLOR.border)
    rule:SetPoint("TOPLEFT", 1, -(top - 2))
    rule:SetSize(width - 2, 1)
    local panel = { frame = frame, rows = {} }
    panel.content, panel.SetContentHeight = ui.ScrollArea(frame, top, width - 10, ui.PANEL_HEIGHT - top - 2, ROW_HEIGHT)
    return panel
end

function ns.CreateHistoryPanels(window)
    list = Panel(window, LIST_WIDTH, ui.SIDE, LIST_TOP)
    Titles(list.frame, LIST_COLUMNS, 10, listSort)

    detail = Panel(window, DETAIL_WIDTH, ui.SIDE + LIST_WIDTH + GAP, DETAIL_TOP)
    detail.title = ui.Text(detail.frame, 22, COLOR.accent, DETAIL_WIDTH - 24)
    detail.title:SetFont(ui.TITLE_FONT, 22, "")
    detail.title:SetPoint("TOPLEFT", 12, -8)
    detail.stats = ui.Text(detail.frame, 11, COLOR.dim, DETAIL_WIDTH - 24)
    detail.stats:SetFont(ui.NUMBER_FONT, 11, "")
    detail.stats:SetPoint("TOPLEFT", 13, -37)
    detail.raidTitles = Titles(detail.frame, RAID_COLUMNS, 61, raidSort)
    detail.totalTitles = Titles(detail.frame, TOTAL_COLUMNS, 61, totalSort)
    detail.empty = ui.Text(detail.frame, 14, COLOR.dim, DETAIL_WIDTH - 28)
    detail.empty:SetPoint("TOPLEFT", 14, -DETAIL_TOP - 10)
    detail.frame:SetScript("OnHide", HideTooltip)
    return list.frame, detail.frame
end
