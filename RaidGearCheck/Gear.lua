-- Reads a unit's equipped items, and judges them against the settings.
local _, ns = ...

local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local GetItemLevel = C_Item and C_Item.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo

-- Slot 18 holds bows, guns, wands, thrown weapons and relics.
-- Shirt (4) and tabard (19) are ignored.
ns.SLOTS = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }
ns.SLOT_NAMES = {
    [1] = "Head", [2] = "Neck", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs",
    [8] = "Feet", [9] = "Wrist", [10] = "Hands", [11] = "Ring 1", [12] = "Ring 2",
    [13] = "Trinket 1", [14] = "Trinket 2", [15] = "Back", [16] = "Main Hand", [17] = "Off Hand", [18] = "Ranged",
}

-- Slots an enchanter can enchant.
local ENCHANT_SLOTS = { [5] = true, [8] = true, [9] = true, [10] = true, [15] = true, [16] = true, [17] = true, [18] = true }
-- Slots enchanted by quest or reputation items. Only checked when the user asks for it.
local EXTRA_ENCHANT_SLOTS = { [1] = true, [3] = true, [7] = true }

local WEAPON_CLASS = 2
local FISHING_POLE = 20
local TAKES_SCOPE = { [2] = true, [3] = true, [18] = true } -- bow, gun, crossbow

-- The client can hand addons "secret" values that raise an error when compared.
-- Turn those into nil so the rest of the code can treat them as "not known".
function ns.Plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end
local Plain = ns.Plain

local ENCHANT_LINE = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.ItemEnchantmentPermanent

-- Second opinion for items whose link carries no enchant ID: does the tooltip list one?
local function TooltipShowsEnchant(unit, slot)
    if not (ENCHANT_LINE and C_TooltipInfo and C_TooltipInfo.GetInventoryItem) then return false end
    local ok, data = pcall(C_TooltipInfo.GetInventoryItem, unit, slot)
    if not ok or type(data) ~= "table" then return false end
    local lines = Plain(data.lines)
    if type(lines) ~= "table" then return false end
    for _, line in ipairs(lines) do
        if Plain(line.type) == ENCHANT_LINE then return true end
    end
    return false
end

-- Returns { [slot] = item } and a signature of the links.
-- Returns nil while anything is still loading, so half-loaded gear is never reported.
function ns.ReadGear(unit)
    local items, signature, loading = {}, {}, false
    for _, slot in ipairs(ns.SLOTS) do
        local link = Plain(GetInventoryItemLink(unit, slot))
        if link then
            local _, _, quality, baseLevel, _, _, _, _, equipLoc, _, _, classID, subclassID = GetItemInfo(link)
            local level = GetItemLevel and GetItemLevel(link) or baseLevel
            if quality and level then
                local enchantID = tonumber(link:match("item:%d+:(%d*)") or "") or 0
                items[slot] = {
                    link = link,
                    level = level,
                    quality = quality,
                    equipLoc = equipLoc,
                    classID = classID,
                    subclassID = subclassID,
                    enchanted = enchantID > 0 or TooltipShowsEnchant(unit, slot),
                }
                signature[#signature + 1] = slot .. "=" .. link
            else
                loading = true -- GetItemInfo has now asked the server for it
            end
        elseif Plain(GetInventoryItemTexture(unit, slot)) then
            loading = true -- something is worn there but its link has not arrived
        end
    end
    if loading or not next(items) then return nil end
    return items, table.concat(signature, ";")
end

-- Whether the main hand item leaves no room for an off hand.
function ns.UsesBothHands(item)
    return item ~= nil and item.equipLoc == "INVTYPE_2HWEAPON"
end

local function CanBeEnchanted(slot, item, includeExtra)
    if EXTRA_ENCHANT_SLOTS[slot] then return includeExtra end
    if not ENCHANT_SLOTS[slot] then return false end
    if slot == 18 then return item.classID == WEAPON_CLASS and TAKES_SCOPE[item.subclassID] or false end
    if slot == 16 or slot == 17 then
        if item.classID == WEAPON_CLASS then return item.subclassID ~= FISHING_POLE end
        return item.equipLoc == "INVTYPE_SHIELD" -- not held-in-off-hand items
    end
    return true
end

-- Judges stored items. Runs whenever the window is drawn, so settings apply without a rescan.
function ns.Evaluate(items, settings)
    local total, unenchanted, empty, low = 0, {}, {}, {}
    local bothHands = ns.UsesBothHands(items[16]) and not items[17]
    for _, slot in ipairs(ns.SLOTS) do
        local item = items[slot]
        if item then
            total = total + item.level
            if not item.enchanted and CanBeEnchanted(slot, item, settings.extraEnchants) then
                unenchanted[#unenchanted + 1] = slot
            end
            if item.level < settings.minItemLevel then low[#low + 1] = slot end
        elseif slot == 17 and bothHands then
            total = total + items[16].level -- a two-hander counts for both hand slots
        else
            empty[#empty + 1] = slot
        end
    end
    return {
        average = total / #ns.SLOTS,
        unenchanted = unenchanted,
        empty = empty,
        low = low,
    }
end

function ns.SlotList(slots)
    local names = {}
    for i, slot in ipairs(slots) do names[i] = ns.SLOT_NAMES[slot] end
    return table.concat(names, ", ")
end
