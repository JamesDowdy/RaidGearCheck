-- Options: every setting in one place. Opened with the Options button at the bottom left, or /rgc options.
local _, ns = ...
local ui, COLOR = ns.ui, ns.ui.COLOR

local LEFT, RIGHT = 28, 456     -- the two columns
local COLUMN_WIDTH, NOTE_INDENT = 392, 28
local LEVEL_STEP, SCALE_STEP = 5, 0.05

local panel
local updates = {}              -- one function per setting that shows its current value

local function Heading(text, x, y)
    local title = ui.Text(panel, 20, COLOR.accent)
    title:SetFont(ui.TITLE_FONT, 20, "")
    title:SetPoint("TOPLEFT", x, -y)
    title:SetText(text)
    local rule = ui.Paint(panel, "ARTWORK", COLOR.line)
    rule:SetPoint("TOPLEFT", x, -(y + 28))
    rule:SetSize(COLUMN_WIDTH, 1)
end

local function Label(parent, text, note, x)
    local label = ui.Text(parent, 14, COLOR.text)
    label:SetPoint("TOPLEFT", x, -1)
    label:SetText(text)
    local small = ui.Text(parent, 12, COLOR.dim, COLUMN_WIDTH - NOTE_INDENT)
    small:SetPoint("TOPLEFT", NOTE_INDENT, -21)
    small:SetText(note)
end

-- A checkbox for ns.db[key]. apply: optional, runs after a change.
local function Check(x, y, key, text, note, apply)
    local button = CreateFrame("Button", nil, panel)
    button:SetSize(COLUMN_WIDTH, 38)
    button:SetPoint("TOPLEFT", x, -y)
    ui.Paint(button, "HIGHLIGHT", COLOR.accent, 0.08):SetAllPoints()
    local box = ui.Paint(button, "BORDER", COLOR.accent)
    box:SetPoint("TOPLEFT", 2, -2)
    box:SetSize(16, 16)
    local inside = ui.Paint(button, "ARTWORK", COLOR.window)
    inside:SetPoint("TOPLEFT", 3, -3)
    inside:SetSize(14, 14)
    local mark = ui.Paint(button, "OVERLAY", COLOR.accent)
    mark:SetPoint("TOPLEFT", 5, -5)
    mark:SetSize(10, 10)
    Label(button, text, note, NOTE_INDENT)
    button:SetScript("OnClick", function()
        ns.db[key] = not ns.db[key]
        if apply then apply() end
        ns.OnChanged()
    end)
    updates[#updates + 1] = function() mark:SetShown(ns.db[key] and true or false) end
end

local function SmallButton(parent, text, width, x, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 22)
    button:SetPoint("TOPLEFT", x, 2)
    ui.Fill(button, COLOR.accent)
    ui.Paint(button, "HIGHLIGHT", COLOR.ink, 0.2):SetAllPoints()
    local label = ui.Text(button, 14, COLOR.ink)
    label:SetPoint("CENTER", 0, 0)
    label:SetText(text)
    button:SetScript("OnClick", onClick)
end

-- A value with - and + buttons. value() returns the text to show; change(direction) gets -1 or 1.
local function Stepper(x, y, text, note, value, change)
    local row = CreateFrame("Frame", nil, panel)
    row:SetSize(COLUMN_WIDTH, 38)
    row:SetPoint("TOPLEFT", x, -y)
    Label(row, text, note, NOTE_INDENT)
    SmallButton(row, "-", 24, COLUMN_WIDTH - 108, function() change(-1) end)
    SmallButton(row, "+", 24, COLUMN_WIDTH - 24, function() change(1) end)
    local shown = ui.Text(row, 13, COLOR.text, 56)
    shown:SetFont(ui.NUMBER_FONT, 12, "")
    shown:SetJustifyH("CENTER")
    shown:SetPoint("TOPLEFT", COLUMN_WIDTH - 82, -3)
    updates[#updates + 1] = function() shown:SetText(value()) end
end

function ns.RefreshOptions()
    for _, update in ipairs(updates) do update() end
end

function ns.CreateOptionsPanel(window)
    panel = CreateFrame("Frame", nil, window)
    panel:SetSize(ui.PANEL_WIDTH, ui.PANEL_HEIGHT)
    panel:SetPoint("TOPLEFT", ui.SIDE, -ui.PANEL_TOP)
    ui.InkPanel(panel)

    Heading("Gear checks", LEFT, 18)
    Check(LEFT, 60, "extraEnchants", "Check head, shoulder and leg enchants",
        "These come from quests and reputations, so they are off by default.")
    Stepper(LEFT, 110, "Mark low items", "Below this item level. Hold Shift for steps of 1.",
        function() return ns.db.minItemLevel == 0 and "Off" or tostring(ns.db.minItemLevel) end,
        function(direction)
            local step = IsShiftKeyDown() and 1 or LEVEL_STEP
            ns.db.minItemLevel = math.max(0, ns.db.minItemLevel + direction * step)
            ns.OnChanged()
        end)

    Heading("Loot", LEFT, 190)
    Check(LEFT, 232, "lootTips", "Show upgrades on item tooltips",
        "Also scans the group quietly while this window is closed.", ns.UpdateScanning)
    Check(LEFT, 282, "lootAlerts", "Chat line when an upgrade drops", "Only you see it.")

    Heading("Window", RIGHT, 18)
    Stepper(RIGHT, 60, "Window size", "You can also drag the bottom right corner.",
        function() return math.floor(ns.WindowScale() * 100 + 0.5) .. "%" end,
        function(direction)
            local steps = math.floor(ns.WindowScale() / SCALE_STEP + 0.5) + direction
            ns.SetWindowScale(steps * SCALE_STEP)
        end)
    Check(RIGHT, 110, "minimapButton", "Show the minimap button", "/rgc always opens the window, with or without it.",
        ns.UpdateMinimapButton)
    local reset = CreateFrame("Frame", nil, panel)
    reset:SetSize(COLUMN_WIDTH, 38)
    reset:SetPoint("TOPLEFT", RIGHT, -160)
    Label(reset, "Size and position", "Puts the window back in the middle at normal size.", NOTE_INDENT)
    SmallButton(reset, "Reset", 64, COLUMN_WIDTH - 64, ns.ResetWindow)
    return panel
end
