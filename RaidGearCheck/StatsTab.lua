-- Stats tab: the whole group's stats and resistances from gear, next to the resistance you want everyone to have.
local _, ns = ...
local ui, COLOR = ns.ui, ns.ui.COLOR

local ROW_HEIGHT, TARGET_HEIGHT = 26, 28
local TOP = 32 + TARGET_HEIGHT
local RESIST_LEFT, RESIST_WIDTH = 500, 72
local TARGET_STEP = 5
local COLUMNS = { -- x offset, width, title
    name = { 36, 104, "Player" }, role = { 150, 52, "Role" }, sta = { 208, 54, "Stamina" }, armor = { 272, 46, "Armor" },
    power = { 328, 66, "Power" }, hit = { 402, 38, "Hit" }, crit = { 448, 42, "Crit" },
}

local panel, content, SetContentHeight, emptyText
local rows, targetTexts = {}, {}

-- Attack power that a point of strength and agility gives.
local FROM_STATS = {
    WARRIOR = { 2, 0 }, PALADIN = { 2, 0 }, SHAMAN = { 2, 0 }, DRUID = { 2, 0 }, ROGUE = { 1, 1 }, HUNTER = { 0, 2 },
}

-- What a player's output comes from: attack power, spell damage or healing. Returns the amount and its short name.
local function Power(line)
    local total, class = line.total, line.member.class
    if line.role == "HEALER" then return total.heal or 0, "heal" end
    local attack = (total.ap or 0) + (class == "HUNTER" and total.rap or 0) + (class == "DRUID" and total.feral or 0)
    local per = FROM_STATS[class] or { 0, 0 }
    attack = attack + (total.str or 0) * per[1] + (total.agi or 0) * per[2]
    local spell = total.spell or 0
    if class == "MAGE" or class == "WARLOCK" or class == "PRIEST" or spell > attack then return spell, "spell" end
    return attack, "AP"
end

local function Percent(line, physical, magic)
    return line.kind == "AP" and (line.total[physical] or 0) or line.total[magic] or 0
end

local values = {
    name = function(line) return line.member.name:lower() end,
    role = function(line) return line.role and ns.ROLE_NAMES[line.role] end,
    sta = function(line) return line.total and (line.total.sta or 0) end,
    armor = function(line) return line.total and (line.total.armor or 0) end,
    power = function(line) return line.power end,
    hit = function(line) return line.hit end,
    crit = function(line) return line.crit end,
}
for _, name in ipairs(ns.RESISTANCES) do
    values[name] = function(line) return line.total and (line.total[name] or 0) end
end
local sort = ui.Sorter("stats", values)

local function SetText(text, value, color)
    text:SetText(value)
    text:SetTextColor(color[1], color[2], color[3])
end

local function GetRow(index)
    local row = rows[index]
    if row then return row end
    row = CreateFrame("Frame", nil, content)
    row:SetSize(ui.PANEL_WIDTH - 10, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
    if index % 2 == 1 then ui.Fill(row, COLOR.window, 0.45) end
    row.class = ui.ClassIcon(row, 18, 12)
    for column, place in pairs(COLUMNS) do
        row[column] = ui.Text(row, 13, COLOR.text, place[2])
        row[column]:SetPoint("LEFT", place[1], 0)
        if column ~= "name" and column ~= "role" then row[column]:SetFont(ui.NUMBER_FONT, 11, "") end
    end
    row.resist = {}
    for i, name in ipairs(ns.RESISTANCES) do
        local text = ui.Text(row, 12, COLOR.text, RESIST_WIDTH - 8)
        text:SetFont(ui.NUMBER_FONT, 12, "")
        text:SetJustifyH("CENTER")
        text:SetPoint("LEFT", RESIST_LEFT + (i - 1) * RESIST_WIDTH, 0)
        row.resist[name] = text
    end
    rows[index] = row
    return row
end

function ns.RefreshStats()
    local lines = {}
    for i, member in ipairs(ns.members) do
        local result = ns.db.results[member.guid]
        local line = { member = member, role = ns.RoleOf(member) }
        if result and ns.CanReadStats() then
            line.total, line.complete = ns.GearStats(result.items)
            line.power, line.kind = Power(line)
            line.hit, line.crit = Percent(line, "hit", "spellHit"), Percent(line, "crit", "spellCrit")
        end
        lines[i] = line
    end

    for name, text in pairs(targetTexts) do
        local target = ns.db.resistTargets[name] or 0
        SetText(text, target > 0 and tostring(target) or "-", target > 0 and COLOR.text or COLOR.dim)
    end
    for i, line in ipairs(sort:Apply(lines)) do
        local row, total = GetRow(i), line.total
        ui.SetClass(row.class, line.member.class)
        SetText(row.name, line.member.name, ui.ClassColor(line.member.class))
        SetText(row.role, line.role and ns.ROLE_NAMES[line.role] or "-", COLOR.dim)
        local color = total and COLOR.text or COLOR.dim
        SetText(row.sta, total and ("%d%s"):format(total.sta or 0, line.complete and "" or "...") or "-", color)
        SetText(row.armor, total and ("%d"):format(total.armor or 0) or "-", color)
        SetText(row.power, total and ("%d %s"):format(line.power, line.kind) or "-", color)
        SetText(row.hit, total and ("%.1f%%"):format(line.hit) or "-", color)
        SetText(row.crit, total and ("%.1f%%"):format(line.crit) or "-", color)
        for name, text in pairs(row.resist) do
            local value, target = total and (total[name] or 0), ns.db.resistTargets[name] or 0
            SetText(text, value and ("%d"):format(value) or "-",
                (not value or target == 0 and value == 0) and COLOR.dim or target == 0 and COLOR.text or value >= target and COLOR.green or COLOR.red)
        end
        row:Show()
    end
    for i = #lines + 1, #rows do rows[i]:Hide() end
    SetContentHeight(#lines * ROW_HEIGHT)
    emptyText:SetShown(not ns.CanReadStats())
end

-- The row under the titles where you set how much resistance everyone should have.
local function CreateTargets()
    local label = ui.Text(panel, 13, COLOR.accent)
    label:SetPoint("TOPLEFT", 14, -39)
    label:SetText("Resistance wanted on gear. Hold Shift for steps of 1.")
    for i, name in ipairs(ns.RESISTANCES) do
        local left = 1 + RESIST_LEFT + (i - 1) * RESIST_WIDTH
        local function Change(direction)
            local step = IsShiftKeyDown() and 1 or TARGET_STEP
            ns.db.resistTargets[name] = math.max(0, (ns.db.resistTargets[name] or 0) + direction * step)
            ns.OnChanged()
        end
        for _, side in ipairs({ { "-", 0, -1 }, { "+", RESIST_WIDTH - 24, 1 } }) do
            local button = CreateFrame("Button", nil, panel)
            button:SetSize(16, 16)
            button:SetPoint("TOPLEFT", left + side[2], -38)
            ui.Fill(button, COLOR.accent)
            ui.Paint(button, "HIGHLIGHT", COLOR.ink, 0.2):SetAllPoints()
            local sign = ui.Text(button, 13, COLOR.ink)
            sign:SetPoint("CENTER", 0, 0)
            sign:SetText(side[1])
            button:SetScript("OnClick", function() Change(side[3]) end)
        end
        local text = ui.Text(panel, 12, COLOR.text, RESIST_WIDTH - 42)
        text:SetFont(ui.NUMBER_FONT, 12, "")
        text:SetJustifyH("CENTER")
        text:SetPoint("TOPLEFT", left + 17, -40)
        targetTexts[name] = text
    end
end

function ns.CreateStatsPanel(window)
    panel = CreateFrame("Frame", nil, window)
    panel:SetSize(ui.PANEL_WIDTH, ui.PANEL_HEIGHT)
    panel:SetPoint("TOPLEFT", ui.SIDE, -ui.PANEL_TOP)
    ui.InkPanel(panel)
    for column, place in pairs(COLUMNS) do sort:AddTitle(panel, column, place[1] + 1, 10, place[2], place[3]) end
    for i, name in ipairs(ns.RESISTANCES) do
        sort:AddTitle(panel, name, 1 + RESIST_LEFT + (i - 1) * RESIST_WIDTH, 10, RESIST_WIDTH - 8, ns.RESISTANCE_NAMES[name], true)
    end
    CreateTargets()
    local rule = ui.Paint(panel, "ARTWORK", COLOR.border)
    rule:SetPoint("TOPLEFT", 1, -(TOP - 2))
    rule:SetSize(ui.PANEL_WIDTH - 2, 1)
    content, SetContentHeight = ui.ScrollArea(panel, TOP, ui.PANEL_WIDTH - 10, ui.PANEL_HEIGHT - TOP - 2, ROW_HEIGHT)
    emptyText = ui.Text(panel, 14, COLOR.dim)
    emptyText:SetPoint("BOTTOMLEFT", 14, 12)
    emptyText:SetText("This game version does not let addons read item stats.")
    return panel
end
