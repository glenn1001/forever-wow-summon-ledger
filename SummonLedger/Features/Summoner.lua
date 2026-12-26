-- Summoner automation: join order, the one-click "Summon next" secure button, tracking sent summons.
-- Also the Staff check-in whisper for Summoners and Helpers.
local _, ns = ...

local Api, Rules, Util = ns.Api, ns.Rules, ns.Util

local Summoner = {}
ns.Summoner = Summoner

-- Local to this login on purpose (ADR 0001): a relog starts a fresh join order.
local joinSeq = {}
local nextSeq = 1
local summoned = {} -- name -> { time, arrived }
local lastInfo = { candidates = 0, paidFree = 0, delivered = 0 }
local lastTarget = nil
local armed = nil -- { name, time }: the Customer Summon next targeted, until the cast starts (#9)
local ARMED_SECONDS = 10
local whispered = {} -- name -> time of the last summon whisper (a key press fires PreClick twice)
local SUMMON_WHISPER_COOLDOWN = 30

local function active()
    return ns.shiftOn() and ns.role() == "summoner"
end

function Summoner.next()
    local roster = Api.readRoster()
    local target, info = Rules.nextSummonTarget(roster, {
        stopIndex = ns.char.stop,
        stops = ns.settings.stops,
        summoned = summoned,
        joinSeq = joinSeq,
        now = Api.now(),
    })
    lastInfo = info
    lastTarget = target
    return target, info
end

function Summoner.logoffState()
    return Rules.logoffState(Api.readRoster(), {
        stopIndex = ns.char.stop,
        stops = ns.settings.stops,
        summoned = summoned,
        joinSeq = joinSeq,
        now = Api.now(),
    })
end

local function namesList(names)
    local short = {}
    for i, name in ipairs(names) do
        short[i] = Api.displayName(name)
    end
    return table.concat(short, ", ")
end
Summoner.namesList = namesList

-- "Everyone has been summoned to Westfall" (+ who still has to pay there).
function Summoner.doneMessage(state)
    local stop = ns.myStop()
    local text = "Everyone has been summoned to " .. (stop and stop.name or "?") .. "."
    if state.state == "unpaid" then
        text = text .. " |cffff4040Payment is missing from: " .. namesList(state.unpaid) .. ".|r"
    else
        text = text .. " You can log off."
    end
    return text
end

function Summoner.pending()
    return Rules.pendingSummons(summoned, Api.now())
end

function Summoner.status()
    return lastTarget, lastInfo
end

function Summoner.update()
    if not active() or not IsInRaid() then
        return
    end
    local roster = Api.readRoster()
    nextSeq = Rules.assignJoinSeq(roster, joinSeq, nextSeq)
    local stop = ns.myStop()
    local present = {}
    for _, m in ipairs(roster) do
        present[m.name] = true
        -- Delivered once they've stood at me (Stop's zone, within range), summoned or not. That sticks:
        -- they walk off to do the quest step. A summon that never gets here expires after
        -- SUMMON_PENDING_SECONDS and they're offered again.
        if (Rules.isWaitingGroup(m.subgroup) or Rules.isPaidGroup(m.subgroup)) and Rules.isAtSummoner(m, stop) then
            local entry = summoned[m.name]
            if entry then
                entry.arrived = true
            else
                summoned[m.name] = { time = Api.now(), arrived = true }
            end
        end
    end
    for name in pairs(summoned) do
        if not present[name] then
            summoned[name] = nil
        end
    end
    Summoner.next()
    ns.fire("SL_UI_REFRESH")
end

-- Whisper the Stop's summon message to the Customer being summoned. Empty message = no whisper.
function Summoner.whisperSummonText(target)
    local stop, index = ns.myStop()
    if not stop or not target then
        return
    end
    local text = stop.summonText
    if index == 1 and Rules.isPaidGroup(target.subgroup) then
        text = stop.summonTextPaid
    end
    if Util.trim(text) == "" then
        return
    end
    local now = Api.now()
    if whispered[target.name] and now - whispered[target.name] < SUMMON_WHISPER_COOLDOWN then
        return
    end
    whispered[target.name] = now
    Api.whisper(target.name, ns.fill(text, {
        summoner = Api.displayName(Api.playerName()),
        stop = stop.name,
    }))
end

-- The secure button. Its macro is rewritten right before each click (allowed outside combat).
local button = CreateFrame("Button", "SummonLedgerSummonButton", UIParent, "SecureActionButtonTemplate,UIPanelButtonTemplate")
button:SetSize(150, 26)
button:SetText("Summon next")
button:RegisterForClicks("AnyUp", "AnyDown")
button:SetAttribute("type", "macro")
button:SetAttribute("macrotext", "")
button:Hide()
Summoner.button = button

button:SetScript("PreClick", function(self)
    if InCombatLockdown() then
        return
    end
    if not active() then
        self:SetAttribute("macrotext", "")
        ns.print("Start a Shift as Summoner first (/sl on).")
        return
    end
    local target = Summoner.next()
    if not target then
        self:SetAttribute("macrotext", "")
        ns.print(Summoner.doneMessage(Summoner.logoffState()))
        return
    end
    self:SetAttribute("macrotext", "/target " .. Api.displayName(target.name) .. "\n/cast " .. Api.summonSpellName())
    armed = { name = target.name, time = Api.now() }
    Summoner.whisperSummonText(target)
end)

local function onSummonCast(unit, _, spellID)
    if unit ~= "player" or not active() or Api.isSecret(spellID) then
        return
    end
    if spellID ~= ns.SUMMON_SPELL_ID then
        local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
        if name ~= Api.summonSpellName() then
            return
        end
    end
    -- Only a summon that actually started makes someone pending: a failed cast (no Soul Shard,
    -- out of range) fires no event. Prefer the Customer the button picked; a manual cast on a
    -- target still counts.
    local now = Api.now()
    local target = Api.unitName("target")
    local name = target
    if armed and now - armed.time < ARMED_SECONDS and (target == nil or target == armed.name) then
        name = armed.name
    end
    armed = nil
    if not name then
        return
    end
    local entry = summoned[name]
    if entry and not entry.arrived and now - entry.time < 2 then
        return -- SUCCEEDED and CHANNEL_START both fire for one cast
    end
    summoned[name] = { time = now, arrived = false }
    Summoner.update()
end
ns.on("UNIT_SPELLCAST_SUCCEEDED", onSummonCast)
ns.on("UNIT_SPELLCAST_CHANNEL_START", onSummonCast)

local function scheduleUpdate()
    ns.debounce("summoner", 0.3, Summoner.update)
end
ns.on("GROUP_ROSTER_UPDATE", scheduleUpdate)
ns.on("SL_SHIFT_CHANGED", scheduleUpdate)

C_Timer.NewTicker(2, function()
    if active() and IsInRaid() then
        Summoner.update()
    end
end)

-- Log off (#11) -------------------------------------------------------------------------
-- Logout() is protected, so this is a secure macro button running /camp on a real click.
-- PreClick decides whether it may: it clears the macro when the team can't log off yet.

local logoff = CreateFrame("Button", "SummonLedgerLogoffButton", UIParent, "SecureActionButtonTemplate,UIPanelButtonTemplate")
logoff:SetSize(90, 22)
logoff:SetText("Log off")
logoff:RegisterForClicks("AnyUp", "AnyDown")
logoff:SetAttribute("type", "macro")
logoff:SetAttribute("macrotext", "")
logoff:Hide()
Summoner.logoffButton = logoff

local lastWarning = -math.huge

local function sendLogoffWarning()
    -- PreClick runs twice per key press (down + up): one raid warning per press.
    local now = Api.now()
    if now - lastWarning < 5 then
        return
    end
    lastWarning = now
    local stop, index = ns.myStop()
    local stops = ns.settings.stops
    local nextStop = stops[Rules.nextStopIndex(index, stops)]
    local text = index == #stops and ns.settings.texts.logoffFinal or ns.settings.texts.logoff
    Api.raidWarning(ns.fill(text, { stop = stop and stop.name or "?", ["next"] = nextStop and nextStop.name or "?" }))
end

logoff:SetScript("PreClick", function(self)
    if InCombatLockdown() then
        return
    end
    self:SetAttribute("macrotext", "")
    local role = ns.role()
    if role == "helper" then
        self:SetAttribute("macrotext", "/camp")
        return
    end
    if role ~= "summoner" then
        return
    end
    local state = Summoner.logoffState()
    if state.state == "unpaid" then
        ns.print(Summoner.doneMessage(state))
        return
    end
    if state.state == "busy" and not IsShiftKeyDown() then
        ns.print(("%d Customer(s) can still be summoned here. Shift+click Log off to log off anyway."):format(state.remaining))
        return
    end
    sendLogoffWarning()
    self:SetAttribute("macrotext", "/camp")
end)

-- Summons left (Soul Shards) ---------------------------------------------------------------

local lastSummonsLeft = nil

function Summoner.summonsLeft()
    return lastSummonsLeft
end

function Summoner.updateSummonsLeft()
    if ns.role() ~= "summoner" then
        return
    end
    local left = Api.summonsLeft()
    button:SetText(left and ("Summon next (" .. left .. ")") or "Summon next")
    if left and lastSummonsLeft and left < lastSummonsLeft and ns.shiftOn() then
        if left == 0 then
            ns.print("|cffff4040No summons left: you're out of Soul Shards!|r")
        elseif left <= ns.LOW_SUMMONS_WARNING then
            ns.print(("|cffff8000Only %d summon(s) left.|r"):format(left))
        end
    end
    lastSummonsLeft = left
    ns.fire("SL_UI_REFRESH")
end

local function scheduleShardUpdate()
    ns.debounce("shards", 0.2, Summoner.updateSummonsLeft)
end
ns.on("BAG_UPDATE_DELAYED", scheduleShardUpdate)
ns.on("SPELL_UPDATE_USES", scheduleShardUpdate)
ns.on("PLAYER_ENTERING_WORLD", scheduleShardUpdate)
ns.on("SL_SETTINGS_CHANGED", scheduleShardUpdate)
ns.on("SL_SHIFT_CHANGED", scheduleShardUpdate)

-- Auto-reply for Summoners and Helpers (#10) ----------------------------------------------

function Summoner.staffReplyText()
    local text = ns.settings.texts.staffReply or ""
    local advertiser = Util.trim(ns.settings.advertiser)
    if advertiser == "" then
        -- No name set: send the text without it ("please whisper the Advertiser").
        text = text:gsub('"{advertiser}"', "the Advertiser")
        return ns.fill(text, { advertiser = "the Advertiser" })
    end
    return ns.fill(text, { advertiser = advertiser })
end

local function isAdvertiser(name)
    local advertiser = Util.trim(ns.settings.advertiser)
    if advertiser == "" then
        return false
    end
    return name == Api.normalize(advertiser) or Api.displayName(name):lower() == advertiser:lower()
end

ns.on("CHAT_MSG_WHISPER", function(text, sender)
    local role = ns.role()
    if not ns.shiftOn() or (role ~= "summoner" and role ~= "helper") then
        return
    end
    if Api.isSecret(text) or Api.isSecret(sender) or Util.trim(ns.settings.texts.staffReply) == "" then
        return
    end
    local name = Api.normalize(sender)
    if not name or name == Api.playerName() then
        return
    end
    local inRaid = false
    for _, m in ipairs(Api.readRoster()) do
        if m.name == name then
            inRaid = true
            break
        end
    end
    local replied = ns.shiftState().staffReplied
    if not Rules.shouldStaffReply({
        text = text,
        isAdvertiser = isAdvertiser(name),
        inRaid = inRaid,
        lastReplyAt = replied[name],
        now = time(),
    }) then
        return
    end
    replied[name] = time()
    Api.whisper(name, Summoner.staffReplyText())
end)

-- Accept the Advertiser's invite (#29) ------------------------------------------------------
-- AcceptGroup() is what Blizzard's own invite dialog calls; afterwards the dialog is hidden.

ns.on("PARTY_INVITE_REQUEST", function(inviter)
    local role = ns.role()
    if not ns.shiftOn() or (role ~= "summoner" and role ~= "helper") then
        return
    end
    if Api.isSecret(inviter) then
        return
    end
    local name = Api.normalize(inviter)
    if not name or not isAdvertiser(name) then
        return -- invites from anyone else stay manual
    end
    AcceptGroup()
    if StaticPopup_Hide then
        StaticPopup_Hide("PARTY_INVITE")
    end
    ns.print("Accepted the invite from " .. Api.displayName(name) .. ".")
end)

-- Check-in ------------------------------------------------------------------------------

function Summoner.reportForDuty()
    local role = ns.role()
    if role ~= "summoner" and role ~= "helper" then
        ns.print("Only Summoners and Helpers report for duty. Set the role in /sl config.")
        return
    end
    local advertiser = Util.trim(ns.settings.advertiser)
    if advertiser == "" then
        ns.print("Set the Advertiser's name in /sl config first.")
        return
    end
    local stop = ns.myStop()
    local text = ns.fill(ns.settings.texts.checkin, { stop = stop and stop.name or "?", role = role })
    if Api.whisper(advertiser, text) then
        ns.print("Reported for duty to " .. advertiser .. ".")
    end
end

ns.on("PLAYER_ENTERING_WORLD", function(isLogin, isReload)
    if not (isLogin or isReload) then
        return
    end
    -- Give the roster a moment to load, then check in if this character isn't in the raid yet.
    C_Timer.After(5, function()
        local role = ns.role()
        if ns.shiftOn() and (role == "summoner" or role == "helper") and not IsInRaid() then
            Summoner.reportForDuty()
        end
    end)
end)
