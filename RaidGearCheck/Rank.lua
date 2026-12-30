-- Gear score, and who in the group needs upgrades the most.
local _, ns = ...

-- The published GearScoreLite numbers, so scores line up with other gear score addons.
local SLOT_WEIGHT = {
    [1] = 1, [2] = 0.5625, [3] = 0.75, [5] = 1, [6] = 0.75, [7] = 1, [8] = 0.75, [9] = 0.5625, [10] = 0.75,
    [11] = 0.5625, [12] = 0.5625, [13] = 0.5625, [14] = 0.5625, [15] = 0.5625, [16] = 1, [17] = 1, [18] = 0.3164,
}
-- For hunters the ranged weapon counts for a lot and the melee weapons for little.
local HUNTER_FACTOR = { [16] = 0.3164, [17] = 0.3164, [18] = 5.3224 }

local HIGH_NEED, MEDIUM_NEED = 0.15, 0.05 -- how far below the group average
local WEAK_SLOT = 0.05                    -- a slot this far below par is worth upgrading

local function ItemScore(item, weight)
    local quality, level, scale = item.quality, item.level, 1
    if quality == 5 or quality == 6 then
        quality, scale = 4, 1.3   -- legendary, artifact
    elseif quality == 7 then
        quality = 3               -- heirloom
    elseif quality <= 1 then
        quality, scale = 2, 0.005 -- grey and white barely count
    end
    local base, divisor
    if quality == 4 then
        if level < 100 then base, divisor = 0.25, 1.6275
        elseif level < 168 then base, divisor = 26, 1.2
        else base, divisor = 91.45, 0.65 end
    elseif quality == 3 then
        if level < 148 then base, divisor = 0.75, 1.8 else base, divisor = 81.375, 0.8125 end
    elseif quality == 2 then
        if level < 138 then base, divisor = 8, 2 else base, divisor = 73, 1 end
    else
        return 0
    end
    return math.max(0, math.floor((level - base) / divisor * weight * 1.8618 * scale))
end

-- Total score, plus the score and weight of each slot.
function ns.ScoreGear(items, class)
    local bothHands = ns.UsesBothHands(items[16]) and not items[17]
    local total, scores, weights = 0, {}, {}
    for _, slot in ipairs(ns.SLOTS) do
        local weight = SLOT_WEIGHT[slot]
        if bothHands then
            if slot == 16 then weight = 2 elseif slot == 17 then weight = 0 end
        end
        local factor = class == "HUNTER" and HUNTER_FACTOR[slot] or 1
        weights[slot] = weight * factor
        if not items[18] then factor = 1 end -- a hunter without a ranged weapon: melee counts in full
        scores[slot] = items[slot] and ItemScore(items[slot], weight) * factor or 0
        total = total + scores[slot]
    end
    return math.floor(total), scores, weights
end

-- Up to three slots where better gear would add the most, best first.
-- "Par" is the group's average, or the player's own average if they are ahead of the group.
local function BestUpgrades(entry, average)
    local totalWeight = 0
    for _, weight in pairs(entry.slotWeights) do totalWeight = totalWeight + weight end
    local par = math.max(average, entry.score) / totalWeight
    local gains = {}
    for _, slot in ipairs(ns.SLOTS) do
        local expected = par * entry.slotWeights[slot]
        local gain = expected - entry.slotScores[slot]
        if gain > expected * WEAK_SLOT then gains[#gains + 1] = { slot = slot, gain = gain } end
    end
    table.sort(gains, function(a, b)
        if a.gain ~= b.gain then return a.gain > b.gain end
        return a.slot < b.slot
    end)
    local slots = {}
    for i = 1, math.min(3, #gains) do slots[i] = gains[i].slot end
    return slots
end

-- Everyone in the group, lowest gear score first; people not scanned yet go last.
-- Scanned entries also carry: score, verdict, upgrades (slots), and when there is someone to compare
-- with, behind (0.2 = 20% below the group average, negative = above) and need ("high", "medium", "low").
function ns.RankGroup()
    local list, total, scored = {}, 0, 0
    for i, member in ipairs(ns.members) do
        local result = ns.db.results[member.guid]
        local entry = { member = member, result = result }
        if result then
            entry.verdict = ns.Evaluate(result.items, ns.db)
            entry.score, entry.slotScores, entry.slotWeights = ns.ScoreGear(result.items, member.class)
            total, scored = total + entry.score, scored + 1
        end
        list[i] = entry
    end

    local average = scored > 0 and total / scored or 0
    for _, entry in ipairs(list) do
        if entry.score then
            entry.upgrades = BestUpgrades(entry, average)
            if scored > 1 and average > 0 then
                entry.behind = (average - entry.score) / average
                entry.need = entry.behind >= HIGH_NEED and "high" or entry.behind >= MEDIUM_NEED and "medium" or "low"
            end
        end
    end

    table.sort(list, function(a, b)
        if (a.score == nil) ~= (b.score == nil) then return a.score ~= nil end
        if a.score ~= b.score then return a.score < b.score end
        if a.member.name ~= b.member.name then return a.member.name < b.member.name end
        return a.member.guid < b.member.guid
    end)
    return list, average
end
