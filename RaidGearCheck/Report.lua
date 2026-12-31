-- Posts a summary to group chat. Only ever runs when you click Report or type /rgc report.
local _, ns = ...

local MAX_LENGTH = 240  -- chat messages are cut off at 255
local MAX_NEEDY = 5     -- players named in the upgrades line
local LINE_GAP = 0.4    -- seconds between lines, to stay clear of the chat throttle

function ns.Print(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffRaid Gear Check:|r " .. text)
end

-- Joins entries under a heading, starting a new line whenever one gets too long.
local function AddWrapped(lines, heading, entries)
    if #entries == 0 then return end
    local line = heading
    for i, entry in ipairs(entries) do
        local piece = (i == 1 and " " or "; ") .. entry
        if #line + #piece > MAX_LENGTH then
            lines[#lines + 1] = line
            line = heading .. " " .. entry
        else
            line = line .. piece
        end
    end
    lines[#lines + 1] = line
end

function ns.BuildReport()
    local ranked, average = ns.RankGroup()
    local scanned = 0
    local needy, unenchanted, empty, low, unscanned = {}, {}, {}, {}, {}
    local resist, short = {}, 0 -- players below each resistance you asked for on the Stats tab
    for _, name in ipairs(ns.RESISTANCES) do resist[name] = {} end
    for _, entry in ipairs(ranked) do
        local member, verdict = entry.member, entry.verdict
        if verdict then
            scanned = scanned + 1
            if #needy < MAX_NEEDY and (entry.need == "high" or entry.need == "medium") then
                needy[#needy + 1] = ("%s %d (%s)"):format(member.name, entry.score, ns.SlotList(entry.upgrades))
            end
            local function add(list, slots)
                if #slots > 0 then list[#list + 1] = member.name .. " (" .. ns.SlotList(slots) .. ")" end
            end
            add(unenchanted, verdict.unenchanted)
            add(empty, verdict.empty)
            add(low, verdict.low)
            local total, complete = ns.GearStats(entry.result.items)
            for name, target in pairs(complete and ns.db.resistTargets or {}) do
                if (total[name] or 0) < target then
                    table.insert(resist[name], ("%s %d"):format(member.name, total[name] or 0))
                    short = short + 1
                end
            end
        else
            unscanned[#unscanned + 1] = member.name
        end
    end
    if scanned == 0 then return {} end

    local lines = { ("Gear check: %d/%d scanned, average gear score %d"):format(scanned, #ns.members, math.floor(average)) }
    AddWrapped(lines, "Needs upgrades most:", needy)
    AddWrapped(lines, "Missing enchants:", unenchanted)
    AddWrapped(lines, "Empty slots:", empty)
    AddWrapped(lines, ("Below item level %d:"):format(ns.db.minItemLevel), low)
    for _, name in ipairs(ns.RESISTANCES) do
        AddWrapped(lines, ("Below %d %s resistance:"):format(ns.db.resistTargets[name] or 0, name), resist[name])
    end
    AddWrapped(lines, "Not scanned:", unscanned)
    if #needy + #unenchanted + #empty + #low + short == 0 then lines[#lines + 1] = "No gear problems found." end
    return lines
end

function ns.Report()
    local lines = ns.BuildReport()
    if #lines == 0 then return ns.Print("nothing scanned yet. Open the window with /rgc first.") end

    local channel
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
        channel = "INSTANCE_CHAT"
    elseif IsInRaid() then
        channel = "RAID"
    elseif IsInGroup() then
        channel = "PARTY"
    end
    if not channel then
        for _, line in ipairs(lines) do ns.Print(line) end
        return
    end

    local function Locked()
        return C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown()
    end
    if Locked() then return ns.Print("the game is blocking addon chat right now. Try again after the fight.") end

    local Send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
    for i, line in ipairs(lines) do
        C_Timer.After((i - 1) * LINE_GAP, function()
            if not Locked() then Send(line, channel) end
        end)
    end
end
