-- Works through the group one inspect at a time. Runs while the window is open, and quietly
-- in the background in a group so the loot helper knows what everyone wears.
local addonName, ns = ...
local Plain = ns.Plain

local TICK = 0.5            -- seconds between steps
local INSPECT_GAP = 2       -- seconds between inspects; the server drops faster ones
local INSPECT_TIMEOUT = 6   -- seconds to wait for one player's gear
local RETRY_AFTER = 10      -- seconds before asking again about someone who did not answer
local REFRESH_AFTER = 600   -- seconds before someone is scanned again, in case they changed gear
local DATA_VERSION = 2      -- raised when stored scans change shape; older ones are dropped
local KEEP_DAYS = 14        -- how long old results are kept

ns.members = {}             -- group members in order: { guid, unit, name, class, status, scanned, scannedAt, retryAt }

local pending               -- the inspect in progress: { member, startedAt, ready, signature }
local lastInspect = -INSPECT_GAP
local askingNow = false
local ticker

local function Changed()
    if ns.OnChanged then ns.OnChanged() end
end

local function Store(member, items)
    ns.db.results[member.guid] = { name = member.name, class = member.class, time = time(), items = items }
    member.scanned, member.status, member.retryAt = true, "done", nil
    member.scannedAt = GetTime()
    Changed()
end

local function SetStatus(member, status)
    if member.status ~= status then
        member.status = status
        Changed()
    end
end

local UpdateScanning

local function InspectWindowOpen()
    return InspectFrame and InspectFrame:IsShown()
end

local function ReleaseInspect()
    if ClearInspectPlayer and not InspectWindowOpen() then ClearInspectPlayer() end
end

local function GiveUp(status)
    local member = pending.member
    pending = nil
    member.retryAt = GetTime() + RETRY_AFTER
    SetStatus(member, status)
end

function ns.RefreshRoster()
    local old = {}
    for _, member in ipairs(ns.members) do old[member.guid] = member end

    local units = { "player" }
    local count = GetNumGroupMembers()
    if IsInRaid() then
        for i = 1, count do units[#units + 1] = "raid" .. i end
    else
        for i = 1, count - 1 do units[#units + 1] = "party" .. i end
    end

    local list, seen = {}, {}
    for _, unit in ipairs(units) do
        local guid = Plain(UnitGUID(unit))
        -- "player" comes first, so the raid token for yourself is skipped as a duplicate.
        if guid and not seen[guid] then
            seen[guid] = true
            local member = old[guid] or { guid = guid, status = "waiting" }
            local name = Plain((UnitName(unit)))
            local _, class = UnitClass(unit)
            local level = Plain(UnitLevel(unit))
            member.unit = unit
            member.name = name or member.name or UNKNOWN or "Unknown"
            member.class = Plain(class) or member.class
            if level and level > 0 then member.level = level end
            list[#list + 1] = member
        end
    end
    ns.members = list
    if pending and not seen[pending.member.guid] then pending = nil end
    UpdateScanning()
    Changed()
end

-- Why this member cannot be inspected right now, or nil if they can.
local function Blocked(unit)
    if not Plain(UnitIsConnected(unit)) then return "offline" end
    if not Plain(UnitIsVisible(unit)) then return "range" end
    if not Plain(CheckInteractDistance(unit, 1)) then return "range" end
    if not Plain(CanInspect(unit, false)) then return "range" end
end

local function StepPending(now)
    local member = pending.member
    if Plain(UnitGUID(member.unit)) ~= member.guid then
        return GiveUp("waiting") -- the group was reordered under us
    end
    if pending.ready then
        -- Links trickle in after INSPECT_READY, so accept gear once two reads in a row agree.
        local items, signature = ns.ReadGear(member.unit)
        if items and signature == pending.signature then
            pending = nil
            Store(member, items)
            return ReleaseInspect()
        end
        pending.signature = signature
    end
    if now - pending.startedAt > INSPECT_TIMEOUT then
        GiveUp("failed")
        ReleaseInspect()
    end
end

local function StartNext(now)
    for _, member in ipairs(ns.members) do
        if member.scanned and now - member.scannedAt > REFRESH_AFTER then member.scanned = false end
        if not member.scanned and not (member.retryAt and now < member.retryAt) then
            if member.unit == "player" then
                local items = ns.ReadGear("player")
                if items then Store(member, items) end
            else
                local reason = Blocked(member.unit)
                if reason then
                    SetStatus(member, reason) -- rechecked every tick: they are scanned as they walk up
                elseif now - lastInspect >= INSPECT_GAP then
                    pending = { member = member, startedAt = now }
                    SetStatus(member, "scanning")
                    askingNow = true
                    NotifyInspect(member.unit)
                    askingNow = false
                    return
                end
            end
        end
    end
end

function ns.Tick()
    if InCombatLockdown() or InspectWindowOpen() then
        if pending then GiveUp("waiting") end
        return
    end
    local now = GetTime()
    if pending then StepPending(now) else StartNext(now) end
end

function ns.IsPaused()
    if InCombatLockdown() then return "Paused: in combat" end
    if InspectWindowOpen() then return "Paused: inspect window is open" end
end

-- Forget which members were scanned and go again. Old results stay visible until replaced.
function ns.Rescan()
    ns.RefreshRoster()
    pending = nil
    for _, member in ipairs(ns.members) do
        member.scanned, member.retryAt, member.status = false, nil, "waiting"
    end
    Changed()
end

-- Starts or stops the scanner, depending on whether anything needs it.
function UpdateScanning()
    local wanted = ns.windowOpen or ns.db.lootTips and #ns.members > 1
    if wanted and not ticker then
        ticker = C_Timer.NewTicker(TICK, ns.Tick)
    elseif not wanted and ticker then
        ticker:Cancel()
        ticker = nil
        if pending then
            GiveUp("waiting")
            ReleaseInspect()
        end
    end
end
ns.UpdateScanning = UpdateScanning

-- Only one player can be inspected at a time. If you or another addon inspects someone,
-- let that through and try ours again later.
hooksecurefunc("NotifyInspect", function()
    lastInspect = GetTime()
    if not askingNow and pending then GiveUp("waiting") end
end)

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("INSPECT_READY")
events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= addonName then return end
        RaidGearCheckDB = RaidGearCheckDB or {}
        ns.db = RaidGearCheckDB
        if ns.db.version ~= DATA_VERSION then ns.db.results, ns.db.version = nil, DATA_VERSION end
        ns.db.results = ns.db.results or {}
        if ns.db.lootTips == nil then ns.db.lootTips = true end
        if ns.db.lootAlerts == nil then ns.db.lootAlerts = true end
        if ns.db.minimapButton == nil then ns.db.minimapButton = true end
        ns.db.minimapAngle = ns.db.minimapAngle or 200
        ns.db.minItemLevel = ns.db.minItemLevel or 0
        if ns.db.extraEnchants == nil then ns.db.extraEnchants = false end
        ns.db.window = ns.db.window or { x = 0, y = 0, scale = 1 }
        ns.db.roles = ns.db.roles or {}  -- roles you set yourself, by GUID
        ns.db.sorts = ns.db.sorts or {}
        ns.db.resistTargets = ns.db.resistTargets or {}
        local attendance = ns.db.sorts.attendance
        if attendance and attendance.key:find("^raid%d") then ns.db.sorts.attendance = nil end -- those columns move on
        local oldest = time() - KEEP_DAYS * 86400
        for guid, result in pairs(ns.db.results) do
            if result.time < oldest then ns.db.results[guid] = nil end
        end
    elseif event == "INSPECT_READY" then
        local guid = Plain(arg1)
        if pending and guid and guid == pending.member.guid then pending.ready = true end
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        for _, member in ipairs(ns.members) do
            if member.unit == "player" then member.scanned = false end
        end
    elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
        ns.RefreshRoster() -- also while the window is closed: the loot helper needs the group
    else
        Changed() -- combat started or ended
    end
end)
