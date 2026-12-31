-- Loot tab: notices gear as it drops and shows who it is an upgrade for.
local _, ns = ...
local Plain, ui, COLOR = ns.Plain, ns.ui, ns.ui.COLOR

local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo

local MIN_QUALITY = 2        -- uncommon (green) and better
local MAX_DROPS = 14         -- as many as fit in the panel
local SAME_DROP = 600        -- seconds in which the same item seen again is the same drop
local LOAD_TRIES, LOAD_WAIT = 6, 0.5
local TOP, ROW_HEIGHT = 32, 27
local COLUMNS = { -- x offset, width, title
    item = { 42, 260, "Item" }, player = { 340, 100, "Best for" }, gain = { 446, 100, "Gain" }, others = { 560, 300, "Also an upgrade for" },
}

local drops = {}             -- newest first: { link, name, quality, time }
local rows = {}
local panel, emptyText
local sort = ui.Sorter("loot", {
    item = function(line) return line.drop.name:lower() end,
    player = function(line) return line.found[1] and line.found[1].member.name:lower() end,
    gain = function(line) return line.found[1] and line.found[1].gain end,
    others = function(line) return line.others ~= "" and line.others:lower() or nil end,
})

local function Upgrades(link)
    local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink(link)
    return ns.UpgradesFor(link, data)
end

---------------------------------------------------------------- panel

local function ShowRowTooltip(row)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    ns.forceLootLines = true -- here the list always shows, even with the tooltip option off
    GameTooltip:SetHyperlink(row.link)
    GameTooltip:Show()
end

local function HideRowTooltip()
    ns.forceLootLines = false
    GameTooltip:Hide()
end

local function GetRow(index)
    if rows[index] then return rows[index] end
    local row = CreateFrame("Button", nil, panel)
    row:SetSize(ui.PANEL_WIDTH - 2, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 1, -TOP - (index - 1) * ROW_HEIGHT)
    if index % 2 == 1 then ui.Fill(row, COLOR.window, 0.45) end
    ui.Paint(row, "HIGHLIGHT", COLOR.accent, 0.12):SetAllPoints()
    row.border = ui.Paint(row, "BORDER", COLOR.line)
    row.border:SetPoint("LEFT", 12, 0)
    row.border:SetSize(20, 20)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetPoint("LEFT", 13, 0)
    row.icon:SetSize(18, 18)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    for column, place in pairs(COLUMNS) do
        row[column] = ui.Text(row, 14, COLOR.text, place[2])
        row[column]:SetPoint("LEFT", place[1], 0)
    end
    row.class = ui.ClassIcon(row, 18, 316)
    row.gain:SetFont(ui.NUMBER_FONT, 12, "")
    row.others:SetTextColor(COLOR.dim[1], COLOR.dim[2], COLOR.dim[3])
    row:SetScript("OnEnter", ShowRowTooltip)
    row:SetScript("OnLeave", HideRowTooltip)
    row:SetScript("OnClick", function(self) HandleModifiedItemClick(self.link) end) -- shift-click links it in chat
    rows[index] = row
    return row
end

function ns.RefreshLoot()
    local lines = {}
    for i, drop in ipairs(drops) do
        local found, unscanned = Upgrades(drop.link)
        local others = {}
        for n = 2, #found do others[#others + 1] = found[n].member.name end
        lines[i] = { drop = drop, found = found, unscanned = unscanned, others = table.concat(others, ", ") }
    end
    for i, line in ipairs(sort:Apply(lines)) do
        local row, drop, found, unscanned = GetRow(i), line.drop, line.found, line.unscanned
        local color = ui.QualityColor(drop.quality)
        row.link = drop.link
        row.border:SetColorTexture(color[1], color[2], color[3], 1)
        row.icon:SetTexture(ui.GetIcon and ui.GetIcon(drop.link) or 134400) -- 134400: question mark
        row.item:SetText(drop.name)
        row.item:SetTextColor(color[1], color[2], color[3])

        local best = found[1]
        local class = best and ui.ClassColor(best.member.class) or COLOR.dim
        ui.SetClass(row.class, best and best.member.class)
        row.player:SetText(best and best.member.name or unscanned > 0 and "Nobody so far" or "No upgrade")
        row.player:SetTextColor(class[1], class[2], class[3])
        row.gain:SetText(best and ns.GainText(best) or unscanned > 0 and unscanned .. " not scanned" or "")
        local gainColor = best and COLOR.green or COLOR.dim
        row.gain:SetTextColor(gainColor[1], gainColor[2], gainColor[3])
        row.others:SetText(line.others)
        row:Show()
    end
    for i = #drops + 1, #rows do rows[i]:Hide() end
    emptyText:SetShown(#drops == 0)
end

function ns.CreateLootPanel(window)
    panel = CreateFrame("Frame", nil, window)
    panel:SetSize(ui.PANEL_WIDTH, ui.PANEL_HEIGHT)
    panel:SetPoint("TOPLEFT", ui.SIDE, -ui.PANEL_TOP)
    ui.InkPanel(panel)
    for column, place in pairs(COLUMNS) do sort:AddTitle(panel, column, place[1] + 1, 10, place[2], place[3]) end
    local rule = ui.Paint(panel, "ARTWORK", COLOR.border)
    rule:SetPoint("TOPLEFT", 1, -30)
    rule:SetSize(ui.PANEL_WIDTH - 2, 1)
    emptyText = ui.Text(panel, 14, COLOR.dim)
    emptyText:SetPoint("TOPLEFT", 13, -TOP - 10)
    emptyText:SetText("No gear has dropped yet. Drops show up here with the players they are an upgrade for.")
    panel:SetScript("OnHide", HideRowTooltip)
    return panel
end

-- A line in your own chat window; nobody else sees it.
local function Announce(link)
    local found = Upgrades(link)
    local best = found[1]
    if not best then return end
    local more = #found > 1 and (" and %d more"):format(#found - 1) or ""
    ns.Print(("%s is an upgrade for %s (%s)%s."):format(link, best.member.name, ns.GainText(best), more))
end
---------------------------------------------------------------- noticing drops

local function AddDrop(link, try)
    link = Plain(link)
    if type(link) ~= "string" or not link:find("item:%d") then return end
    local name, fullLink, quality, _, _, _, _, _, equipLoc = GetItemInfo(link)
    if not name then -- the game is still loading the item
        if (try or 1) < LOAD_TRIES then C_Timer.After(LOAD_WAIT, function() AddDrop(link, (try or 1) + 1) end) end
        return
    end
    if quality < MIN_QUALITY or not ns.IsGear(equipLoc) then return end

    -- One drop shows up several times: in the loot window, as a roll, then in chat.
    local id = link:match("item:(%d+)")
    for i, drop in ipairs(drops) do
        if drop.link:match("item:(%d+)") == id and GetTime() - drop.time < SAME_DROP then return end
    end
    link = fullLink or link -- with its color code, so it can be linked in chat
    table.insert(drops, 1, { link = link, name = name, quality = quality, time = GetTime() })
    drops[MAX_DROPS + 1] = nil
    if ns.db.lootAlerts then Announce(link) end
    ns.OnChanged()
end

local CREATED = ns.StartPattern(LOOT_ITEM_CREATED_SELF) -- "You create: %s."

local events = CreateFrame("Frame")
events:RegisterEvent("LOOT_OPENED")
events:RegisterEvent("START_LOOT_ROLL")
events:RegisterEvent("CHAT_MSG_LOOT")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "LOOT_OPENED" then
        for slot = 1, GetNumLootItems() do AddDrop(GetLootSlotLink(slot)) end
    elseif event == "START_LOOT_ROLL" then
        AddDrop(GetLootRollItemLink(arg1))
    else
        local message = Plain(arg1)
        if type(message) ~= "string" or CREATED and message:find(CREATED) then return end
        AddDrop(message:match("(|Hitem:.-|h%[.-%]|h)"))
    end
end)
