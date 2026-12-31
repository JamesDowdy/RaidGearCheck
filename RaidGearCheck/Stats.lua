-- Item stats: totals for a player's gear, what role they play, and how much each stat is worth to that role.
local _, ns = ...

-- The game's stat names and ours. Hit and crit without a kind count for both weapons and spells.
local KEYS = {
    ITEM_MOD_STRENGTH_SHORT = { "str" }, ITEM_MOD_AGILITY_SHORT = { "agi" }, ITEM_MOD_STAMINA_SHORT = { "sta" },
    ITEM_MOD_INTELLECT_SHORT = { "int" }, ITEM_MOD_SPIRIT_SHORT = { "spi" },
    ITEM_MOD_ATTACK_POWER_SHORT = { "ap" }, ITEM_MOD_RANGED_ATTACK_POWER_SHORT = { "rap" },
    ITEM_MOD_FERAL_ATTACK_POWER_SHORT = { "feral" }, ITEM_MOD_MELEE_ATTACK_POWER_SHORT = { "feral" },
    ITEM_MOD_SPELL_POWER_SHORT = { "spell", "heal" }, ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = { "spell" },
    ITEM_MOD_SPELL_HEALING_DONE_SHORT = { "heal" },
    ITEM_MOD_FIRE_DAMAGE_DONE_SHORT = { "fireDamage" }, ITEM_MOD_FROST_DAMAGE_DONE_SHORT = { "frostDamage" },
    ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT = { "shadowDamage" }, ITEM_MOD_NATURE_DAMAGE_DONE_SHORT = { "natureDamage" },
    ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT = { "arcaneDamage" }, ITEM_MOD_HOLY_DAMAGE_DONE_SHORT = { "holyDamage" },
    ITEM_MOD_HIT_RATING_SHORT = { "hit", "spellHit" }, ITEM_MOD_HIT_MELEE_RATING_SHORT = { "hit" },
    ITEM_MOD_HIT_RANGED_RATING_SHORT = { "hit" }, ITEM_MOD_HIT_SPELL_RATING_SHORT = { "spellHit" },
    ITEM_MOD_CRIT_RATING_SHORT = { "crit", "spellCrit" }, ITEM_MOD_CRIT_MELEE_RATING_SHORT = { "crit" },
    ITEM_MOD_CRIT_RANGED_RATING_SHORT = { "crit" }, ITEM_MOD_CRIT_SPELL_RATING_SHORT = { "spellCrit" },
    ITEM_MOD_SPELL_CRIT_RATING_SHORT = { "spellCrit" },
    ITEM_MOD_HASTE_RATING_SHORT = { "haste" }, ITEM_MOD_EXPERTISE_RATING_SHORT = { "expertise" },
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = { "defense" }, ITEM_MOD_DODGE_RATING_SHORT = { "dodge" },
    ITEM_MOD_PARRY_RATING_SHORT = { "parry" }, ITEM_MOD_BLOCK_RATING_SHORT = { "block" },
    ITEM_MOD_BLOCK_VALUE_SHORT = { "blockValue" }, ITEM_MOD_DAMAGE_PER_SECOND_SHORT = { "dps" },
    RESISTANCE0_NAME = { "armor" }, RESISTANCE2_NAME = { "fire" }, RESISTANCE3_NAME = { "nature" },
    RESISTANCE4_NAME = { "frost" }, RESISTANCE5_NAME = { "shadow" }, RESISTANCE6_NAME = { "arcane" },
}
local MANA_KEYS = { "ITEM_MOD_MANA_REGENERATION_SHORT", "ITEM_MOD_POWER_REGEN0_SHORT" } -- two names for the same thing
-- The game counts these as rating; this much rating is 1% at level 60.
local PER_PERCENT = {
    hit = 10, spellHit = 10, crit = 14, spellCrit = 14, haste = 10, expertise = 10, dodge = 12, parry = 15, block = 5,
}

ns.RESISTANCES = { "fire", "nature", "frost", "shadow", "arcane" }
ns.RESISTANCE_NAMES = { fire = "Fire", nature = "Nature", frost = "Frost", shadow = "Shadow", arcane = "Arcane" }

---------------------------------------------------------------- reading items

local MAX_CACHE, MAX_TRIES, RETRY = 3000, 10, 1
local cache, cached, tries = {}, 0, {}
local retrying = false

local function Reader() return C_Item and C_Item.GetItemStats or GetItemStats end

function ns.CanReadStats() return Reader() ~= nil end

-- Asks again soon for an item the game is still loading.
local function Retry()
    if retrying then return end
    retrying = true
    C_Timer.After(RETRY, function()
        retrying = false
        if ns.OnChanged then ns.OnChanged() end
    end)
end

-- The stats on an item, or nil while the game is still loading it. Percentages are already in percent.
-- The enchant counts when the link has one; pass bare to leave it out.
function ns.ItemStats(link, bare)
    if bare then link = link:gsub("(item:%d+):%d*", "%1:", 1) end
    if cache[link] then return cache[link] end
    local raw = Reader()(link)
    if not raw or not next(raw) then
        local id = tonumber(link:match("item:(%d+)"))
        local IsLoaded = C_Item and C_Item.IsItemDataCachedByID
        if IsLoaded and id and not IsLoaded(id) and (tries[link] or 0) < MAX_TRIES then
            tries[link] = (tries[link] or 0) + 1
            local Load = C_Item.RequestLoadItemDataByID
            if Load then Load(id) end
            Retry()
            return nil
        end
        raw = {}
    end
    local stats = {}
    for key, value in pairs(raw) do
        for _, name in ipairs(KEYS[key] or {}) do
            stats[name] = (stats[name] or 0) + value / (PER_PERCENT[name] or 1)
        end
    end
    local mana = math.max(raw[MANA_KEYS[1]] or 0, raw[MANA_KEYS[2]] or 0)
    if mana > 0 then stats.mana = mana end
    if cached >= MAX_CACHE then cache, cached = {}, 0 end
    cache[link], cached = stats, cached + 1
    return stats
end

-- Everything a player's gear adds up to, and whether every item was readable. Weapon damage is left out.
function ns.GearStats(items)
    local total, complete = {}, true
    if not ns.CanReadStats() then return total, false end
    for _, item in pairs(items) do
        local stats = ns.ItemStats(item.link)
        if not stats then complete = false end
        for name, value in pairs(stats or {}) do
            if name ~= "dps" then total[name] = (total[name] or 0) + value end
        end
    end
    return total, complete
end

---------------------------------------------------------------- roles

ns.ROLE_NAMES = { TANK = "Tank", HEALER = "Healer", DAMAGER = "Damage" }
local ONLY_DAMAGE = { HUNTER = true, ROGUE = true, MAGE = true, WARLOCK = true }
local TANK_DEFENSE = 15 -- this much defense on gear means a tank

-- Melee paladins and shamans wear spell power too, but casters hardly ever wear strength or agility, so those count for more.
local PHYSICAL = 2.5

local function LooksLikeCaster(total)
    local spell, heal = total.spell or 0, total.heal or 0
    local magic = (total.int or 0) + spell + math.max(0, heal - spell) / 2
    local physical = ((total.str or 0) + (total.agi or 0)) * PHYSICAL + ((total.ap or 0) + (total.feral or 0)) / 2
    return magic > physical
end

local function RoleFromGear(class, items)
    if not ns.CanReadStats() then return nil end
    local total = ns.GearStats(items)
    if not next(total) then return nil end
    local canTank = class == "WARRIOR" or class == "PALADIN" or class == "DRUID"
    if canTank and (total.defense or 0) >= TANK_DEFENSE then return "TANK" end
    if class ~= "WARRIOR" and LooksLikeCaster(total) then
        if class == "PALADIN" then return "HEALER" end
        local healing = (total.heal or 0) - (total.spell or 0) + 4 * (total.mana or 0)
        local damage = 8 * (total.spellHit or 0)
        for _, school in ipairs({ "fire", "frost", "shadow", "nature", "arcane" }) do damage = damage + (total[school .. "Damage"] or 0) end
        return healing >= damage and "HEALER" or "DAMAGER"
    end
    local shield = items[17] and items[17].equipLoc == "INVTYPE_SHIELD"
    return canTank and shield and "TANK" or "DAMAGER"
end

-- What a member plays, and how we know: "you" set it, the "group" did, their "class" does nothing else, or their "gear" says so.
function ns.RoleOf(member)
    local role = ns.db.roles[member.guid]
    if role then return role, "you" end
    role = UnitGroupRolesAssigned and member.unit and ns.Plain(UnitGroupRolesAssigned(member.unit))
    if ns.ROLE_NAMES[role or ""] then return role, "group" end
    if ONLY_DAMAGE[member.class or ""] then return "DAMAGER", "class" end
    local result = ns.db.results[member.guid]
    role = result and RoleFromGear(member.class, result.items)
    if role then return role, "gear" end
end

---------------------------------------------------------------- what stats are worth

-- Rough worth of one point of each stat (or one percent), for level 60 raiding. Only used to compare items for the
-- same role, so what matters is how the numbers relate within a line. dps: worth of weapon damage, by slot.
local function With(base, changes)
    local weights = {}
    for name, worth in pairs(base) do weights[name] = worth end
    for name, worth in pairs(changes) do weights[name] = worth end
    return weights
end

local MELEE = {
    str = 2, agi = 1.3, sta = 0.2, ap = 1, hit = 20, crit = 26, haste = 20, expertise = 20, dps = { [16] = 14, [17] = 7 },
}
local TANK = {
    sta = 1.3, str = 0.5, agi = 0.8, ap = 0.15, armor = 0.07, defense = 1.5, dodge = 13, parry = 13, block = 5, blockValue = 0.3,
    hit = 8, crit = 4, expertise = 8, dps = { [16] = 3 },
}
local CASTER = { spell = 1, int = 0.35, spi = 0.1, sta = 0.1, spellHit = 11, spellCrit = 9, haste = 9, mana = 0.6 }
local HEALER = { heal = 1, int = 0.55, spi = 0.2, sta = 0.1, spellCrit = 6, haste = 7, mana = 2.3 }

local PROFILES = {
    WARRIOR = { DAMAGER = MELEE, TANK = TANK },
    PALADIN = { DAMAGER = With(MELEE, { spell = 0.6, int = 0.2 }), TANK = With(TANK, { spell = 0.5, int = 0.3 }), HEALER = HEALER },
    HUNTER = { DAMAGER = { agi = 2.5, sta = 0.2, int = 0.3, ap = 1, rap = 1, hit = 20, crit = 26, haste = 15, mana = 0.8, dps = { [18] = 14 } } },
    ROGUE = { DAMAGER = With(MELEE, { str = 1, agi = 2 }) },
    PRIEST = { DAMAGER = With(CASTER, { shadowDamage = 0.95 }), HEALER = With(HEALER, { spi = 0.5 }) },
    SHAMAN = {
        DAMAGER = With(MELEE, { int = 0.3, spell = 0.5 }), CASTER = With(CASTER, { natureDamage = 0.9 }), HEALER = HEALER,
        TANK = With(TANK, { spell = 0.3 }),
    },
    MAGE = { DAMAGER = With(CASTER, { frostDamage = 0.7, fireDamage = 0.7, arcaneDamage = 0.3 }) },
    WARLOCK = { DAMAGER = With(CASTER, { shadowDamage = 0.9, fireDamage = 0.2, sta = 0.2 }) },
    DRUID = { -- in forms the weapon's own damage does not count
        DAMAGER = { str = 2, agi = 1.9, sta = 0.2, ap = 1, feral = 1, hit = 20, crit = 26, haste = 15, expertise = 20 },
        CASTER = With(CASTER, { arcaneDamage = 0.5, natureDamage = 0.5 }), HEALER = With(HEALER, { spi = 0.5 }),
        TANK = { sta = 1.4, agi = 1.2, str = 0.5, ap = 0.15, feral = 0.15, armor = 0.13, defense = 1.2, dodge = 13, hit = 8, crit = 6, expertise = 8 },
    },
}

-- The stat weights for a member, given what they wear.
function ns.WeightsFor(member, items)
    local profiles = PROFILES[member.class or ""]
    if not profiles then return nil end
    local role = ns.RoleOf(member) or "DAMAGER"
    if role == "DAMAGER" and profiles.CASTER and LooksLikeCaster((ns.GearStats(items))) then return profiles.CASTER end
    return profiles[role] or profiles.DAMAGER
end

-- Whether an item is made for this kind of player: no healing plate for a warrior, however much stamina is on it.
function ns.ItemSuits(stats, weights)
    local magical = LooksLikeCaster(stats) and not stats.defense
    if weights.hit then return not magical end -- only fighters have a worth for weapon hit
    local fighting = (stats.str or 0) + (stats.agi or 0) + (stats.ap or 0) + (stats.rap or 0) + (stats.feral or 0) + (stats.defense or 0) > 0
    if fighting and not magical then return false end
    local forHealers = (stats.heal or 0) > (stats.spell or 0) * 1.5
    return weights.heal ~= nil or not forHealers
end

-- What gear is worth with these weights, enchants left out. Nil while an item is still loading.
function ns.GearWorth(items, weights)
    local worth = 0
    for slot, item in pairs(items) do
        local stats = ns.ItemStats(item.link, true)
        if not stats then return nil end
        for name, value in pairs(stats) do
            if name == "dps" then
                worth = worth + value * (weights.dps and weights.dps[slot] or 0)
            else
                worth = worth + value * (weights[name] or 0)
            end
        end
    end
    return worth
end
