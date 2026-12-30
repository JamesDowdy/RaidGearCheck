-- Raid history: records boss kills, who was there and who won which item, and keeps it for a year.
-- Stored in ns.db.raids, newest first:
--   { name, difficulty, character, start, last, bosses = {}, players = { [name] = class },
--     loot = { { id, link, name, quality, time, winner, class, boss }, ... } }
local _, ns = ...
local Plain = ns.Plain

local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo

local DAY, WEEK = 86400, 7 * 86400
local KEEP = 365 * DAY
local MIN_QUALITY = 3        -- rare (blue) and better
local SAME_NIGHT = 6 * 3600  -- the same raid entered again within this time is one entry
local BOSS_LOOT = 6 * 60     -- loot won this long after a kill is counted as that boss's
local LEFT_GRACE = 15 * 60   -- after leaving the raid, late loot still counts for this long
local LOAD_TRIES, LOAD_WAIT = 6, 0.5

local current                -- the raid being recorded; saved with its first kill or item
local leftAt                 -- when we left it
local lastKill               -- { name, time }

local function FullName(unit)
    local name, realm = UnitName(unit)
    name, realm = Plain(name), Plain(realm)
    if name and realm and realm ~= "" then name = name .. "-" .. realm end
    return name
end

---------------------------------------------------------------- recording

-- The raid we are in, or nil. A new one is not saved until something happens in it.
-- lootOnly: just after leaving, out in the open world, late loot still counts. Dungeons never do.
local function CurrentRaid(lootOnly)
    local name, kind, _, difficulty = GetInstanceInfo()
    name = Plain(name)
    if Plain(kind) ~= "raid" or not name then
        local late = lootOnly and Plain(kind) == "none" and current and leftAt and time() - leftAt < LEFT_GRACE
        return late and IsInRaid() and current or nil
    end
    leftAt = nil
    difficulty = Plain(difficulty) or ""
    local character = FullName("player")
    local function matches(raid)
        return raid.name == name and raid.difficulty == difficulty and raid.character == character
            and time() - raid.last < SAME_NIGHT
    end
    if current and matches(current) then return current end
    current, lastKill = nil, nil
    for _, raid in ipairs(ns.db.raids) do
        if matches(raid) then current = raid break end
    end
    current = current or { name = name, difficulty = difficulty, character = character,
        start = time(), last = time(), bosses = {}, players = {}, loot = {} }
    return current
end

-- Notes that something happened in the raid, and who is there.
local function Touch(raid)
    raid.last = time()
    for _, member in ipairs(ns.members) do
        local name = FullName(member.unit)
        if name then raid.players[name] = member.class or raid.players[name] or "" end
    end
    for _, saved in ipairs(ns.db.raids) do
        if saved == raid then return end
    end
    table.insert(ns.db.raids, 1, raid)
end

-- Chat and the raid list can write the realm part of a name differently. Returns the name as the raid list has
-- it, unless several members share that first part.
local function MemberName(raid, name)
    if raid.players[name] then return name end
    local match
    for player in pairs(raid.players) do
        if player:match("^[^-]+") == name:match("^[^-]+") then
            if match then return name end
            match = player
        end
    end
    return match or name
end

local function AddLoot(raid, entry, try)
    local name, link, quality, _, _, _, _, maxStack = GetItemInfo(entry.link)
    if not name then -- the game is still loading the item
        if try < LOAD_TRIES then C_Timer.After(LOAD_WAIT, function() AddLoot(raid, entry, try + 1) end) end
        return
    end
    if quality < MIN_QUALITY or (maxStack or 1) > 1 then return end -- stacks: shards, crystals, coins
    Touch(raid)
    entry.name, entry.link, entry.quality = name, link or entry.link, quality
    entry.winner = MemberName(raid, entry.winner)
    entry.class = raid.players[entry.winner]
    raid.players[entry.winner] = entry.class or ""
    table.insert(raid.loot, 1, entry)
    ns.OnChanged()
end

-- Turns a game text such as "%s receives loot: %s." into a pattern that captures both parts.
local function CapturePattern(text)
    if not text then return nil end
    text = text:gsub("%%%d%$", "%%"):gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
    return "^" .. text:gsub("%%s", "(.-)") .. "$"
end
local OWN_WINS = { CapturePattern(LOOT_ITEM_SELF), CapturePattern(LOOT_ITEM_BONUS_ROLL_SELF) }
local OTHER_WINS = { CapturePattern(LOOT_ITEM), CapturePattern(LOOT_ITEM_BONUS_ROLL) }

-- Returns the item link and the winner's name from a loot message, or nil.
local function ReadWin(message)
    local link = message:match("(|Hitem:.-|h%[.-%]|h)")
    if not link then return nil end
    for _, pattern in pairs(OWN_WINS) do
        if message:find(pattern) then return link, FullName("player") end
    end
    for _, pattern in pairs(OTHER_WINS) do
        local first, second = message:match(pattern)
        if second then
            local name = first:find("|Hitem:", 1, true) and second or first -- some languages put the item first
            name = name:gsub("|H.-|h", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|[hr]", ""):gsub("[%[%]]", "")
            return link, name
        end
    end
end

local function OnLootMessage(message)
    message = Plain(message)
    if type(message) ~= "string" then return end
    local link, winner = ReadWin(message)
    local raid = winner and CurrentRaid(true)
    if not raid then return end
    local boss = lastKill and time() - lastKill.time < BOSS_LOOT and lastKill.name or nil
    AddLoot(raid, { id = tonumber(link:match("item:(%d+)")), link = link, time = time(), winner = winner, boss = boss }, 1)
end

local function OnBossKill(name)
    local raid = CurrentRaid()
    name = Plain(name)
    if not raid or not name then return end
    lastKill = { name = name, time = time() }
    raid.bosses[#raid.bosses + 1] = name
    Touch(raid)
    ns.OnChanged()
end

---------------------------------------------------------------- trades: loot handed on after it was won

local trade                  -- { partner, class, given = { ids }, received = { ids } }

local function ReadTrade()
    if not trade then return end
    trade.given, trade.received = {}, {}
    for slot = 1, 6 do
        for list, read in pairs({ given = GetTradePlayerItemLink, received = GetTradeTargetItemLink }) do
            local link = Plain(read(slot))
            local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
            if id then table.insert(trade[list], id) end
        end
    end
end

local function MoveWin(id, from, to, class)
    local raid = current or ns.db.raids[1]
    if not raid or time() - raid.last > SAME_NIGHT then return end
    for _, entry in ipairs(raid.loot) do
        if entry.id == id and entry.winner == from then
            entry.winner, entry.class = to, raid.players[to] or class
            raid.players[to] = entry.class or ""
            return
        end
    end
end

local function OnTradeComplete()
    if not (trade and trade.partner and trade.given) then return end
    local me, _, myClass = FullName("player"), UnitClass("player")
    for _, id in ipairs(trade.given) do MoveWin(id, me, trade.partner, trade.class) end
    for _, id in ipairs(trade.received) do MoveWin(id, trade.partner, me, Plain(myClass)) end
    trade = nil
    ns.OnChanged()
end

---------------------------------------------------------------- reading it back

-- 0 for this raid week, 1 for last week and so on. Weeks turn over at the game's weekly reset.
function ns.WeeksAgo(when)
    local left = C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset and C_DateAndTime.GetSecondsUntilWeeklyReset()
    return math.max(0, math.floor((time() + (left or 0) - when) / WEEK))
end

-- Everyone who raided in the past year, most wins first, and the number of raids:
-- { name, class, raids, lastSeen, thisWeek, lastWeek, year, wins = { entries } }.
function ns.LootTotals()
    local byName, list, count = {}, {}, 0
    local oldest = time() - KEEP
    for _, raid in ipairs(ns.db.raids) do
        if raid.start >= oldest then
            count = count + 1
            for name, class in pairs(raid.players) do
                local player = byName[name]
                if not player then
                    player = { name = name, raids = 0, lastSeen = raid.start, thisWeek = 0, lastWeek = 0, year = 0, wins = {} }
                    byName[name] = player
                    list[#list + 1] = player
                end
                player.raids = player.raids + 1
                if class ~= "" then player.class = player.class or class end
            end
            local week = ns.WeeksAgo(raid.start)
            for _, entry in ipairs(raid.loot) do
                local player = byName[entry.winner]
                player.year = player.year + 1
                if week == 0 then player.thisWeek = player.thisWeek + 1 end
                if week == 1 then player.lastWeek = player.lastWeek + 1 end
                player.wins[#player.wins + 1] = entry
            end
        end
    end
    table.sort(list, function(a, b)
        if a.year ~= b.year then return a.year > b.year end
        return a.name < b.name
    end)
    return list, count
end

---------------------------------------------------------------- events

local handlers = {
    CHAT_MSG_LOOT = OnLootMessage,
    ENCOUNTER_END = function(_, name, _, _, success)
        success = Plain(success)
        if success == 1 or success == true then OnBossKill(name) end
    end,
    PLAYER_LOGIN = function()
        ns.db.raids = ns.db.raids or {}
        for i = #ns.db.raids, 1, -1 do
            if time() - ns.db.raids[i].start > KEEP then table.remove(ns.db.raids, i) end
        end
    end,
    PLAYER_ENTERING_WORLD = function()
        local _, kind = GetInstanceInfo()
        if current and Plain(kind) ~= "raid" then leftAt = leftAt or time() end
    end,
    TRADE_SHOW = function()
        local _, class = UnitClass("NPC") -- the trade partner's unit is called NPC
        trade = { partner = FullName("NPC"), class = Plain(class) }
    end,
    TRADE_ACCEPT_UPDATE = ReadTrade,
    UI_INFO_MESSAGE = function(_, message)
        if ERR_TRADE_COMPLETE and Plain(message) == ERR_TRADE_COMPLETE then OnTradeComplete() end
    end,
}

local events = CreateFrame("Frame")
for event in pairs(handlers) do events:RegisterEvent(event) end
events:SetScript("OnEvent", function(_, event, ...) handlers[event](...) end)
