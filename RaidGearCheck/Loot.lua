-- Loot helper: item tooltips list who in the group would gain the most from the item, going by the stats their role needs.
local _, ns = ...
local Plain = ns.Plain

local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local GetItemLevel = C_Item and C_Item.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo

local MAX_SHOWN = 5
local MIN_GAIN = 0.2                           -- percent; anything less is not worth calling an upgrade
-- What these do is mostly in effects that have no numbers, so they are compared by gear score.
local NO_STATS = { INVTYPE_TRINKET = true, INVTYPE_RELIC = true }
local WEAPON, ARMOR = 2, 4                     -- item classes
local CLOTH, PLATE, SHIELD = 1, 4, 6           -- armor subclasses
local MAX_LEVEL, HEAVY_ARMOR_LEVEL = 60, 40    -- mail and plate wearers get theirs at 40

local function Set(...)
    local set = {}
    for i = 1, select("#", ...) do set[select(i, ...)] = true end
    return set
end

-- What each class can use on Forever.
-- armor: heaviest type (1 cloth, 2 leather, 3 mail, 4 plate). dual: level it learns Dual Wield.
-- weapons, by subclass: 0/1 axe 1H/2H, 2 bow, 3 gun, 4/5 mace 1H/2H, 6 polearm, 7/8 sword 1H/2H,
-- 10 staff, 13 fist, 15 dagger, 16 thrown, 18 crossbow, 19 wand.
local CLASSES = {
    WARRIOR = { armor = 4, dual = 20, shield = true, weapons = Set(0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18) },
    PALADIN = { armor = 4, shield = true, weapons = Set(0, 1, 4, 5, 6, 7, 8) },
    HUNTER = { armor = 3, dual = 20, weapons = Set(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18) },
    ROGUE = { armor = 2, dual = 10, weapons = Set(0, 2, 3, 4, 7, 13, 15, 16, 18) },
    PRIEST = { armor = 1, weapons = Set(4, 10, 15, 19) },
    SHAMAN = { armor = 3, shield = true, weapons = Set(0, 1, 4, 5, 10, 13, 15) },
    MAGE = { armor = 1, weapons = Set(7, 10, 15, 19) },
    WARLOCK = { armor = 1, weapons = Set(7, 10, 15, 19) },
    DRUID = { armor = 2, weapons = Set(4, 5, 6, 10, 13, 15) },
}
local RELIC_CLASS = { [7] = "PALADIN", [8] = "DRUID", [9] = "SHAMAN" } -- libram, idol, totem

local SLOTS_FOR = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

function ns.IsGear(equipLoc) return SLOTS_FOR[equipLoc] ~= nil end

local function ItemID(link) return link:match("item:(%d+)") end

-- Returns whether the member can use the item, and whether it is their usual armor type.
local function CanUse(member, item)
    local rules = CLASSES[member.class]
    local level = member.level or MAX_LEVEL
    if not rules or item.requiredLevel > level then return false end
    if item.classID == WEAPON then return rules.weapons[item.subclassID] or false, true end
    if item.classID ~= ARMOR then return false end

    local kind = item.subclassID
    if kind == SHIELD then return rules.shield or false, true end
    if RELIC_CLASS[kind] then return RELIC_CLASS[kind] == member.class, true end
    if kind == 0 or item.equipLoc == "INVTYPE_CLOAK" then return true, true end -- jewelry, held items, cloaks
    if kind < CLOTH or kind > PLATE then return false end
    local heaviest = rules.armor
    if heaviest >= 3 and level < HEAVY_ARMOR_LEVEL then heaviest = heaviest - 1 end
    return kind <= heaviest, kind == heaviest
end

-- How a member's gear is measured: a function(items) and the unit of the gains, "%" of what their gear is worth to
-- their role, or "" for gear score. Third: whether the item is made for them. Nil while the game is still loading.
local function Measure(member, items, item)
    local weights = ns.CanReadStats() and not NO_STATS[item.equipLoc] and ns.WeightsFor(member, items)
    if not weights then return function(gear) return (ns.ScoreGear(gear, member.class)) end, "", true end
    local worn = ns.GearWorth(items, weights)
    local stats = ns.ItemStats(item.link, true)
    if not worn or not stats then return nil end
    return function(gear) return ns.GearWorth(gear, weights) / math.max(worn, 1) * 100 end, "%", ns.ItemSuits(stats, weights)
end

-- The best gain from wearing the item, and the slot it goes in. Nil if it is no upgrade.
local function BestGain(member, items, item, Worth, smallest)
    local before = Worth(items)
    local id = ItemID(item.link)
    local slots = SLOTS_FOR[item.equipLoc]
    for _, slot in ipairs(slots) do
        if items[slot] and ItemID(items[slot].link) == id then return nil end -- already wearing it
    end
    local rules = CLASSES[member.class]
    local best, bestSlot = smallest, nil
    for _, slot in ipairs(slots) do
        local fits = true
        if slot == 17 then
            if ns.UsesBothHands(items[16]) then fits = false end
            if item.classID == WEAPON then
                local offHand = items[17]
                -- An off-hand weapon needs Dual Wield, and should not push out a shield or held item.
                if not rules.dual or (member.level or MAX_LEVEL) < rules.dual then fits = false end
                if offHand and offHand.classID ~= WEAPON then fits = false end
            end
        end
        if fits then
            local tried = {}
            for k, v in pairs(items) do tried[k] = v end
            tried[slot] = item
            if ns.UsesBothHands(item) then tried[17] = nil end
            local gain = Worth(tried) - before
            if gain > best then best, bestSlot = gain, slot end
        end
    end
    if bestSlot then return best, bestSlot end
end

-- allowed: optional function(member) for items limited to certain classes.
-- Returns upgrades, best first: { member, gain, unit, slot, usual }, and how many members have no scan yet.
local function FindUpgrades(link, allowed)
    local _, _, quality, baseLevel, requiredLevel, _, _, _, equipLoc, _, _, classID, subclassID = GetItemInfo(link)
    if not quality or not SLOTS_FOR[equipLoc] then return {}, 0 end
    local item = {
        link = link, quality = quality, level = GetItemLevel and GetItemLevel(link) or baseLevel,
        requiredLevel = requiredLevel or 0, equipLoc = equipLoc, classID = classID, subclassID = subclassID,
    }
    local found, unscanned = {}, 0
    for _, member in ipairs(ns.members) do
        local usable, usual = CanUse(member, item)
        if usable and (not allowed or allowed(member)) then
            local result = ns.db.results[member.guid]
            local items = member.unit == "player" and ns.ReadGear("player") or result and result.items
            local Worth, unit, suits
            if items then Worth, unit, suits = Measure(member, items, item) end
            if Worth then
                local gain, slot
                if suits then gain, slot = BestGain(member, items, item, Worth, unit == "%" and MIN_GAIN or 0) end
                if gain then found[#found + 1] = { member = member, gain = gain, unit = unit, slot = slot, usual = usual } end
            else
                unscanned = unscanned + 1
            end
        end
    end
    table.sort(found, function(a, b)
        if a.usual ~= b.usual then return a.usual end -- a plate wearer comes after mail wearers for mail
        if a.gain ~= b.gain then return a.gain > b.gain end
        return a.member.name < b.member.name
    end)
    return found, unscanned
end

-- "+2.3%" of what their gear is worth to them, or "+12" gear score.
function ns.GainText(entry) return (entry.unit == "%" and "+%.1f%%" or "+%d"):format(entry.gain) end

---------------------------------------------------------------- tooltip

-- Turns a game text such as "Classes: %s" into a pattern matching its start.
function ns.StartPattern(text)
    local start = text and text:match("^(.-)%%") or ""
    if start == "" then return nil end
    return "^" .. start:gsub("(%W)", "%%%1")
end
local CLASSES_LINE = ns.StartPattern(ITEM_CLASSES_ALLOWED or "Classes: %s")
local TRADE_LINE = ns.StartPattern(BIND_TRADE_TIME_REMAINING)

-- Reads the tooltip: is the item bound for good, and which classes is it limited to?
local function ReadLines(data)
    local bound, tradeable, classes = false, false, nil
    local lines = data and Plain(data.lines)
    if type(lines) ~= "table" then return false end
    for _, line in ipairs(lines) do
        local text = Plain(line.leftText)
        if type(text) == "string" then
            if text == ITEM_SOULBOUND then bound = true end
            if TRADE_LINE and text:find(TRADE_LINE) then tradeable = true end
            if CLASSES_LINE and text:find(CLASSES_LINE) then classes = text end
        end
    end
    return bound and not tradeable, classes
end

local function NamedIn(text, member)
    local male = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[member.class]
    local female = LOCALIZED_CLASS_NAMES_FEMALE and LOCALIZED_CLASS_NAMES_FEMALE[member.class]
    if not male and not female then return true end
    return (male and text:find(male, 1, true) or female and text:find(female, 1, true)) ~= nil
end

-- Upgrades for an item, given its tooltip data (for items limited to certain classes).
-- Third result: the item is bound to its owner for good.
function ns.UpgradesFor(link, data)
    local bound, classes = ReadLines(data)
    local found, unscanned = FindUpgrades(link, classes and function(member) return NamedIn(classes, member) end)
    return found, unscanned, bound
end

local function OnItemTooltip(tooltip, data)
    if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
    if not ns.db or not (ns.db.lootTips or ns.forceLootLines) or ns.quietTooltip then return end
    local _, link = TooltipUtil.GetDisplayedItem(tooltip)
    link = Plain(link)
    if type(link) ~= "string" or not ItemID(link) then return end
    local found, unscanned, bound = ns.UpgradesFor(link, data)
    if bound or #found == 0 then return end
    tooltip:AddLine(" ")
    tooltip:AddLine(found[1].unit == "%" and "Upgrade for" or "Gear score upgrade for", 0.98, 0.88, 0.6)
    for i = 1, math.min(MAX_SHOWN, #found) do
        local entry = found[i]
        local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[entry.member.class]
        local note = entry.usual and "" or " (lighter armor)"
        tooltip:AddDoubleLine(entry.member.name .. note, ns.GainText(entry) .. " " .. ns.SLOT_NAMES[entry.slot],
            color and color.r or 1, color and color.g or 1, color and color.b or 1, 0.33, 0.85, 0.52)
    end
    if #found > MAX_SHOWN then tooltip:AddLine(("and %d more"):format(#found - MAX_SHOWN), 0.56, 0.63, 0.6) end
    if unscanned > 0 then tooltip:AddLine(("%d not scanned yet"):format(unscanned), 0.56, 0.63, 0.6) end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and TooltipUtil and TooltipUtil.GetDisplayedItem then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItemTooltip)
end
