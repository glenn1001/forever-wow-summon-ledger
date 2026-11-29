-- Thin wrappers around the WoW API. Every game call the addon makes goes through here,
-- with feature detection so a renamed function fails soft instead of throwing.
local _, ns = ...

local Util = ns.Util
local Api = {}
ns.Api = Api

local function isSecret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end
Api.isSecret = isSecret

function Api.now()
    return GetTime()
end

function Api.realm()
    return (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName() or ""):gsub("%s", "")
end

function Api.normalize(name, realm)
    if isSecret(name) or isSecret(realm) then
        return nil
    end
    return Util.normalizeName(name, realm, Api.realm())
end

-- Name of a unit ("player", "target", "NPC" = trade partner, "raidN", ...) exactly as the raid
-- roster writes it, so it can be compared with roster names. Never build it from UnitName's second
-- value as a realm: in Forever that's the last name (see issue #2).
function Api.unitName(unit)
    if UnitIsUnit and IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            if UnitIsUnit(unit, "raid" .. i) then
                local name = GetRaidRosterInfo(i)
                local full = name and Api.normalize(name)
                if full then
                    return full
                end
            end
        end
    end
    local name, second = UnitName(unit)
    if isSecret(name) or isSecret(second) then
        return nil
    end
    return Util.unitFullName(name, second, Api.realm())
end

function Api.playerName()
    return Api.unitName("player")
end

-- Short name for people on our own realm, Name-Realm otherwise.
function Api.displayName(fullName)
    if not fullName then
        return "?"
    end
    if Ambiguate then
        return Ambiguate(fullName, "none")
    end
    return Util.shortName(fullName)
end

function Api.inCombat()
    return InCombatLockdown()
end

function Api.inChatLockdown()
    return C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() or false
end

local function sendChat(message, chatType, target)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    for _, piece in ipairs(ns.Rules.splitMessage(message, 255)) do
        send(piece, chatType, nil, target)
    end
end

function Api.whisper(target, message)
    if not target or Util.trim(message) == "" then
        return false
    end
    if Api.inChatLockdown() then
        ns.print("Chat lockdown: can't whisper " .. Api.displayName(target))
        return false
    end
    sendChat(message, "WHISPER", target)
    return true
end

function Api.raidWarning(message)
    if Util.trim(message) == "" or not IsInRaid() or Api.inChatLockdown() then
        return false
    end
    local chatType = (Api.isLeader() or Api.isAssistant()) and "RAID_WARNING" or "RAID"
    sendChat(message, chatType)
    return true
end

function Api.invite(name)
    local invite = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    invite(name)
end

function Api.uninvite(name)
    local uninvite = (C_PartyInfo and C_PartyInfo.UninviteUnit) or UninviteUnit
    uninvite(name)
end

function Api.promoteToAssistant(name)
    local promote = (C_PartyInfo and C_PartyInfo.PromoteToAssistant) or PromoteToAssistant
    promote(name)
end

function Api.convertToRaid()
    local convert = (C_PartyInfo and C_PartyInfo.ConvertToRaid) or ConvertToRaid
    convert()
end

function Api.isLeader()
    return UnitIsGroupLeader("player") and true or false
end

function Api.isAssistant()
    return UnitIsGroupAssistant("player") and true or false
end

function Api.canManageRaid()
    return IsInRaid() and (Api.isLeader() or Api.isAssistant())
end

function Api.setRaidSubgroup(index, group)
    SetRaidSubgroup(index, group)
end

-- Zone a group member is in, from the world map (#18). The roster's zone text is sometimes a
-- subzone ("Alexston Farmstead" instead of "Westfall"); the map is climbed up to its zone, so
-- subzone and micro-dungeon maps still give the zone. Returns name, mapID, or nil when the map
-- can't place the unit (e.g. in an instance or another continent's loading screen).
local ZONE_MAP_TYPE = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3
function Api.unitZone(unit)
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo) then
        return nil
    end
    local mapID = C_Map.GetBestMapForUnit(unit)
    for _ = 1, 10 do
        if mapID == nil or isSecret(mapID) then
            return nil
        end
        local info = C_Map.GetMapInfo(mapID)
        if not info then
            return nil
        end
        if info.mapType == ZONE_MAP_TYPE then
            return info.name, mapID
        end
        if info.mapType < ZONE_MAP_TYPE then
            return nil -- continent or world: not inside a zone
        end
        mapID = info.parentMapID
    end
    return nil
end

-- Snapshot of the group as plain tables (see Rules.lua). In a party, everyone counts as group 1.
function Api.readRoster()
    local roster = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            local name, rank, subgroup, level, _, _, zone, online = GetRaidRosterInfo(i)
            local full = name and Api.normalize(name)
            if full and not isSecret(subgroup) then
                local distance
                if UnitDistanceSquared then
                    local squared, checked = UnitDistanceSquared("raid" .. i)
                    if checked and squared and not isSecret(squared) and not isSecret(checked) then
                        distance = math.sqrt(squared)
                    end
                end
                roster[#roster + 1] = {
                    distance = distance, -- yards from me; nil = couldn't be measured
                    index = i,
                    name = full,
                    rank = (not isSecret(rank) and rank) or 0,
                    subgroup = subgroup,
                    level = (not isSecret(level) and level) or 0,
                    -- The map's zone first; the roster's text (maybe a subzone) only as a fallback.
                    zone = Api.unitZone("raid" .. i) or (not isSecret(zone) and zone) or nil,
                    online = (not isSecret(online) and online) and true or false,
                }
            end
        end
    elseif IsInGroup() then
        local units = { "player", "party1", "party2", "party3", "party4" }
        for i, unit in ipairs(units) do
            if UnitExists(unit) then
                local full = Api.unitName(unit)
                if full then
                    roster[#roster + 1] = {
                        index = i,
                        name = full,
                        rank = UnitIsGroupLeader(unit) and 2 or 0,
                        subgroup = 1,
                        level = UnitLevel(unit) or 0,
                        zone = Api.unitZone(unit),
                        online = UnitIsConnected(unit) and true or false,
                    }
                end
            end
        end
    end
    return roster
end

function Api.summonSpellName()
    local name
    if C_Spell and C_Spell.GetSpellName then
        name = C_Spell.GetSpellName(ns.SUMMON_SPELL_ID)
    elseif GetSpellInfo then
        name = GetSpellInfo(ns.SUMMON_SPELL_ID)
    end
    return name or ns.SUMMON_SPELL_FALLBACK_NAME
end

-- How many Ritual of Summoning casts my reagents allow: the number the action bar shows.
-- nil = unknown (secret during restricted encounters, or no API).
function Api.summonsLeft()
    local count
    if C_Spell and C_Spell.GetSpellCastCount then
        count = C_Spell.GetSpellCastCount(Api.summonSpellName())
    elseif C_Item and C_Item.GetItemCount then
        count = C_Item.GetItemCount(ns.SOUL_SHARD_ITEM_ID)
    end
    if count == nil or isSecret(count) then
        return nil
    end
    return count
end

function Api.dateString(t)
    return date("%Y-%m-%d %H:%M:%S", t or time())
end
