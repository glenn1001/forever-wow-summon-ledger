-- Unit tests for the pure modules (Core/Util.lua, Core/Defaults.lua, Core/Rules.lua).
-- Run from the repository root: lua5.1 tests/unit.lua
local ns = {}
for _, file in ipairs({ "Util", "Defaults", "Rules", "Transfer" }) do
    assert(loadfile("SummonLedger/Core/" .. file .. ".lua"))("SummonLedger", ns)
end
local Util, Rules, Transfer = ns.Util, ns.Rules, ns.Transfer

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
    else
        failed = failed + 1
        print("FAIL " .. name .. ": " .. tostring(err))
    end
end
local function eq(actual, expected, label)
    if actual ~= expected then
        error((label or "value") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local stops = ns.ACCOUNT_DEFAULTS.stops

local function member(index, name, subgroup, zone, extra)
    local m = { index = index, name = name .. "-Realm", subgroup = subgroup, zone = zone, online = true, level = 20, rank = 0 }
    for k, v in pairs(extra or {}) do
        m[k] = v
    end
    return m
end

-- Util ----------------------------------------------------------------------------------

test("parseMoney", function()
    eq(Util.parseMoney("1g 50s"), 15000)
    eq(Util.parseMoney("1g50s3c"), 15003)
    eq(Util.parseMoney("75s"), 7500)
    eq(Util.parseMoney("2"), 20000, "plain number is gold")
    eq(Util.parseMoney("2.5"), 25000)
    eq(Util.parseMoney("15000c"), 15000)
    eq(Util.parseMoney("abc"), nil)
    eq(Util.parseMoney("1g abc"), nil)
    eq(Util.parseMoney(""), nil)
end)

test("formatMoney", function()
    eq(Util.formatMoney(15050), "1g 50s 50c")
    eq(Util.formatMoney(10000), "1g")
    eq(Util.formatMoney(5000), "50s")
    eq(Util.formatMoney(0), "0c")
end)

test("fill", function()
    eq(Util.fill("Received {amount}, {missing}", { amount = "1g" }), "Received 1g, {missing}")
end)

test("normalizeName", function()
    eq(Util.normalizeName("Bob", nil, "Realm"), "Bob-Realm")
    eq(Util.normalizeName("Bob", "Other Realm", "Realm"), "Bob-OtherRealm")
    eq(Util.normalizeName("Bob-Else", nil, "Realm"), "Bob-Else")
    eq(Util.normalizeName(nil, nil, "Realm"), nil)
end)

test("unitFullName: Forever first + last name, no realm (issue #2)", function()
    eq(Util.unitFullName("Ilsirdur", "Bank", ""), "Ilsirdur Bank")
    eq(Util.unitFullName("Ilsirdur", nil, ""), "Ilsirdur")
    eq(Util.unitFullName("Ilsirdur", "", nil), "Ilsirdur")
    eq(Util.unitFullName("Bob", nil, "Realm"), "Bob-Realm", "with realms: Name-Realm")
    eq(Util.unitFullName("Bob", "Other Realm", "Realm"), "Bob-OtherRealm")
    eq(Util.unitFullName(nil, "Bank", ""), nil)
end)

test("patternFromFormat", function()
    local p = Util.patternFromFormat("%s declines your group invitation.")
    eq(("Bob declines your group invitation."):match(p), "Bob")
    eq(("Bob-Realm declines your group invitation."):match(p), "Bob-Realm")
    eq(("Bob joins the party."):match(p), nil)
end)

test("csv escaping", function()
    eq(Util.csvField('a,"b"'), '"a,""b"""')
    eq(Util.csvField("plain"), "plain")
end)

test("mergeDefaults keeps saved values", function()
    local saved = { minLevel = 20, texts = { paid = "custom" } }
    Util.mergeDefaults(saved, ns.ACCOUNT_DEFAULTS)
    eq(saved.minLevel, 20)
    eq(saved.texts.paid, "custom")
    eq(saved.texts.thanks, ns.ACCOUNT_DEFAULTS.texts.thanks)
    eq(#saved.stops, 5)
end)

-- Requests and check-in -------------------------------------------------------------------

test("hasKeyword: whole words, any case", function()
    local kw = ns.ACCOUNT_DEFAULTS.readyKeywords
    eq(Rules.hasKeyword("READY!", kw), true)
    eq(Rules.hasKeyword("ok rdy now", kw), true)
    eq(Rules.hasKeyword("inv pls", kw), true)
    eq(Rules.hasKeyword("I agree", kw), true)
    eq(Rules.hasKeyword("understood, thanks", kw), true)
    eq(Rules.hasKeyword("invisible", kw), false, "whole words only")
    eq(Rules.hasKeyword("already done", kw), false, "'ready' inside 'already' doesn't count")
    eq(Rules.hasKeyword("can I get a summon?", kw), false)
end)

test("whisperAction (#22): info first, invite only after it and a ready keyword", function()
    local function action(c)
        c.now = c.now or 10000
        return Rules.whisperAction(c)
    end
    eq(action({ isReady = false }), "info", "first whisper: info")
    eq(action({ isReady = true }), "info", "'ready' without info first: info, no invite")
    eq(action({ informedAt = 9900, isReady = false }), "ignore", "info sent 100 s ago: not again")
    eq(action({ informedAt = 10000 - 300, isReady = false }), "info", "5 minutes later: info again")
    eq(action({ informedAt = 9990, isReady = true }), "invite", "ready after the info: invite")
    eq(action({ informedAt = 10000 - 7200, isReady = true }), "invite", "hours later: still invites")
    eq(action({ inRaid = true, isReady = true, informedAt = 9990 }), "ignore", "already in the raid")
    eq(action({ inRaid = true, isReady = false }), "ignore", "in the raid: no info either")
    eq(action({ invitePending = true, isReady = true, informedAt = 9990 }), "ignore", "invite already sent")
    eq(action({ waitlistPosition = 2, informedAt = 9990, isReady = true }), "waitlistPosition")
end)

test("parseCheckin", function()
    local stop, role = Rules.parseCheckin("Westfall summoner reporting for duty", stops)
    eq(stop, 1)
    eq(role, "summoner")
    stop, role = Rules.parseCheckin("loch modan HELPER reporting for duty!", stops)
    eq(stop, 4)
    eq(role, "helper")
    stop = Rules.parseCheckin("The Barrens summoner reporting for duty", stops)
    eq(stop, 2, "zone name also works")
    eq(Rules.parseCheckin("Thoradin's Wall summoner reporting for duty", stops), 5)
    eq(Rules.parseCheckin("Narnia summoner reporting for duty", stops), nil)
    eq(Rules.parseCheckin("Westfall tank reporting for duty", stops), nil)
    eq(Rules.parseCheckin("summon pls", stops), nil)
end)

test("stop zones", function()
    eq(Rules.stopIndexOfZone("Westfall", stops), 1)
    eq(Rules.stopIndexOfZone("Hillsbrad Foothills", stops), 5)
    eq(Rules.stopIndexOfZone("Arathi Highlands", stops), 5)
    eq(Rules.stopIndexOfZone("Stormwind City", stops), nil)
end)

-- Role guessing (#5) ------------------------------------------------------------------

test("guessRole: the zone decides first", function()
    local function guess(class, level, zone)
        local role, stop = Rules.guessRole({ class = class, level = level, zone = zone }, stops)
        return tostring(role) .. "@" .. tostring(stop)
    end
    eq(guess("WARLOCK", 25, "Westfall"), "summoner@1")
    eq(guess("WARLOCK", 60, "Loch Modan"), "summoner@4", "level 60 warlock at a Stop is still the Summoner")
    eq(guess("WARLOCK", 19, "The Barrens"), "helper@2", "can't cast Ritual of Summoning below 20")
    eq(guess("MAGE", 12, "Stonetalon Mountains"), "helper@3")
    eq(guess("PRIEST", 60, "Westfall"), "helper@1", "level 60 non-warlock at a Stop is a Helper")
    eq(guess("WARRIOR", 30, "Hillsbrad Foothills"), "helper@5", "Thoradin's Wall has two zones")
    eq(guess("WARRIOR", 30, "Arathi Highlands"), "helper@5")
    eq(guess("WARLOCK", 40, "Stormwind City"), "advertiser@nil")
    eq(guess("ROGUE", 10, "Ironforge"), "advertiser@nil")
    eq(guess("ROGUE", 60, "Elwynn Forest"), "advertiser@nil", "level 60 elsewhere")
    eq(guess("WARLOCK", 30, "Elwynn Forest"), "nil@nil", "no guess")
    eq(guess("WARLOCK", 30, nil), "nil@nil", "zone unknown")
end)

-- Payments ------------------------------------------------------------------------------

test("applyPayment adds up per receiver", function()
    local totals = {}
    local r = Rules.applyPayment(totals, "A", 5000, 10000)
    eq(r.status, "under")
    eq(r.remaining, 5000)
    r = Rules.applyPayment(totals, "A", 5000, 10000)
    eq(r.status, "paid")
    r = Rules.applyPayment(totals, "A", 100, 10000)
    eq(r.status, "already")
    eq(Rules.applyPayment(totals, "B", 50000, 10000).status, "paid", "overpaying is just paid")
    eq(Rules.applyPayment({}, "C", 100, 0).status, "unset")
end)

-- Raid layout ---------------------------------------------------------------------------

test("planPlacement moves staff, payers and misplaced newcomers", function()
    local roster = {
        member(1, "Adv", 1),
        member(2, "Paid", 1),
        member(3, "New", 3),
        member(4, "Old", 2),
        member(5, "Summ", 2),
    }
    local staff = { ["Adv-Realm"] = true, ["Summ-Realm"] = true }
    local moves, problems = Rules.planPlacement(roster, {
        isStaff = function(n)
            return staff[n]
        end,
        isPaid = function(n)
            return n == "Paid-Realm"
        end,
        newcomers = { ["New-Realm"] = true },
    })
    eq(#problems, 0)
    eq(#moves, 4)
    local byName = {}
    for _, mv in ipairs(moves) do
        byName[mv.name] = mv.to
    end
    eq(byName["Adv-Realm"], 5)
    eq(byName["Summ-Realm"], 5)
    eq(byName["Paid-Realm"], 3)
    eq(byName["New-Realm"], 1)
    eq(byName["Old-Realm"], nil)
end)

test("planPlacement reports full Paid groups", function()
    local roster = {}
    for i = 1, 10 do
        roster[#roster + 1] = member(i, "P" .. i, i <= 5 and 3 or 4)
    end
    roster[#roster + 1] = member(11, "Late", 1)
    local moves, problems = Rules.planPlacement(roster, {
        isStaff = function()
            return false
        end,
        isPaid = function()
            return true
        end,
        newcomers = {},
    })
    eq(#moves, 0)
    eq(#problems, 1)
end)

test("waitingFree counts pending invites and ignores staff", function()
    local roster = { member(1, "Adv", 1), member(2, "C1", 1), member(3, "C2", 2) }
    local free = Rules.waitingFree(roster, { ["X-Realm"] = 1 }, function(n)
        return n == "Adv-Realm"
    end)
    eq(free, 10 - 2 - 1)
end)

-- Arrivals ------------------------------------------------------------------------------

test("detectArrivals only on zone changes into a Stop", function()
    local prev = {}
    local roster = { member(1, "A", 1, "Stormwind City"), member(2, "B", 1, "Westfall") }
    eq(#Rules.detectArrivals(prev, roster, stops), 0, "first sighting is not an arrival")
    roster[1].zone = "Westfall"
    roster[2].zone = "Westfall"
    local arrivals = Rules.detectArrivals(prev, roster, stops)
    eq(#arrivals, 1)
    eq(arrivals[1].member.name, "A-Realm")
    eq(arrivals[1].stopIndex, 1)
    roster[1].zone = "Hillsbrad Foothills"
    eq(Rules.detectArrivals(prev, roster, stops)[1].stopIndex, 5)
    roster[1].zone = "Arathi Highlands"
    eq(#Rules.detectArrivals(prev, roster, stops), 0, "moving between zones of the same Stop")
end)

-- Join order ----------------------------------------------------------------------------

test("assignJoinSeq: snapshot in raid order, then live, rejoin at the back", function()
    local seq = {}
    local roster = { member(3, "G2", 2), member(1, "G1a", 1), member(2, "G1b", 1), member(4, "Paid", 3) }
    local nextSeq = Rules.assignJoinSeq(roster, seq, 1)
    eq(seq["G1a-Realm"], 1)
    eq(seq["G1b-Realm"], 2)
    eq(seq["G2-Realm"], 3)
    eq(seq["Paid-Realm"], nil)
    table.insert(roster, member(5, "Late", 2))
    nextSeq = Rules.assignJoinSeq(roster, seq, nextSeq)
    eq(seq["Late-Realm"], 4)
    table.remove(roster, 2) -- G1a leaves
    nextSeq = Rules.assignJoinSeq(roster, seq, nextSeq)
    eq(seq["G1a-Realm"], nil)
    table.insert(roster, member(6, "G1a", 1))
    Rules.assignJoinSeq(roster, seq, nextSeq)
    eq(seq["G1a-Realm"], 5)
end)

-- Summon order --------------------------------------------------------------------------

local function ctx(stopIndex, extra)
    local c = { stopIndex = stopIndex, stops = stops, summoned = {}, joinSeq = {}, now = 1000 }
    for k, v in pairs(extra or {}) do
        c[k] = v
    end
    return c
end

test("First Stop: advance payers first, then longest waiting", function()
    local roster = {
        member(1, "W1", 1, "Elwynn Forest"),
        member(2, "W2", 1, "Stormwind City"),
        member(3, "Adv", 3, "Ironforge"),
        member(4, "OnChain", 4, "Loch Modan"),
    }
    local c = ctx(1, { joinSeq = { ["W1-Realm"] = 2, ["W2-Realm"] = 1 } })
    local target, info = Rules.nextSummonTarget(roster, c)
    eq(target.name, "Adv-Realm", "paid in advance goes first")
    eq(info.candidates, 3, "OnChain is already on the chain")
    c.summoned["Adv-Realm"] = { time = 999, arrived = false }
    target = Rules.nextSummonTarget(roster, c)
    eq(target.name, "W2-Realm", "lowest join number")
end)

test("First Stop: Waiting groups only while Paid groups have room", function()
    local roster = {}
    for i = 1, 9 do
        roster[#roster + 1] = member(i, "P" .. i, i <= 5 and 3 or 4, "Loch Modan")
    end
    roster[#roster + 1] = member(10, "W1", 1, "Elwynn Forest")
    roster[#roster + 1] = member(11, "W2", 1, "Elwynn Forest")
    roster[#roster + 1] = member(12, "Done", 2, "Westfall")
    local c = ctx(1, { joinSeq = { ["W1-Realm"] = 1, ["W2-Realm"] = 2 } })
    local target, info = Rules.nextSummonTarget(roster, c)
    eq(info.paidFree, 1)
    eq(target.name, "W1-Realm")
    eq(info.candidates, 1, "only one free Paid slot")
    c.summoned["W1-Realm"] = { time = 999, arrived = false }
    target, info = Rules.nextSummonTarget(roster, c)
    eq(target, nil, "W1's summon reserves the last slot")
    eq(info.paidFree, 0)
    c.now = 999 + ns.SUMMON_PENDING_SECONDS + 1
    target = Rules.nextSummonTarget(roster, c)
    eq(target.name, "W1-Realm", "expired summon frees the slot again")
end)

test("First Stop includes Customers already in Westfall, skips offline ones", function()
    local roster = {
        member(1, "There", 1, "Westfall"),
        member(2, "Off", 1, "Elwynn Forest", { online = false }),
        member(3, "PaidThere", 3, "Westfall"),
        member(4, "Further", 3, "The Barrens"),
    }
    local target, info = Rules.nextSummonTarget(roster, ctx(1, { joinSeq = { ["There-Realm"] = 1 } }))
    eq(target.name, "PaidThere-Realm", "paid Customer in Westfall goes first")
    eq(info.candidates, 2, "There and PaidThere; Off is offline, Further is past Westfall")
    eq(info.delivered, 0)
end)

test("isAtSummoner: Stop zone and within 30 yards", function()
    eq(Rules.isAtSummoner(member(1, "Near", 1, "Westfall", { distance = 12 }), stops[1]), true)
    eq(Rules.isAtSummoner(member(1, "Far", 1, "Westfall", { distance = 400 }), stops[1]), false)
    eq(Rules.isAtSummoner(member(1, "Unmeasured", 1, "Westfall"), stops[1]), false, "unmeasured is not at the Summoner")
    eq(Rules.isAtSummoner(member(1, "Close", 1, "Elwynn Forest", { distance = 10 }), stops[1]), false, "close but wrong zone")
end)

test("Delivered sticks: walking away doesn't make a Customer eligible again", function()
    local roster = { member(1, "Walked", 1, "Westfall", { distance = 300 }), member(2, "Next", 1, "Elwynn Forest") }
    local c = ctx(1, { joinSeq = { ["Walked-Realm"] = 1, ["Next-Realm"] = 2 } })
    c.summoned["Walked-Realm"] = { time = 0, arrived = true }
    c.now = 100000
    local target, info = Rules.nextSummonTarget(roster, c)
    eq(target.name, "Next-Realm")
    eq(info.delivered, 1)
end)

test("Later Stops: only paid Customers standing at the previous Stop", function()
    local roster = {
        member(1, "Unpaid", 1, "Stonetalon Mountains"),
        member(2, "Ready", 3, "Stonetalon Mountains"),
        member(3, "Behind", 3, "The Barrens"),
        member(4, "Here", 4, "Loch Modan"),
    }
    local target, info = Rules.nextSummonTarget(roster, ctx(4))
    eq(target.name, "Ready-Realm")
    eq(info.candidates, 1)
    eq(info.delivered, 0)
end)

test("Final Stop: paid Customers in Loch Modan or just over the Wetlands border", function()
    local roster = {
        member(1, "Loch", 3, "Loch Modan"),
        member(2, "Wet", 4, "Wetlands"),
        member(3, "WetUnpaid", 1, "Wetlands"),
        member(4, "Behind", 3, "Stonetalon Mountains"),
    }
    local _, info = Rules.nextSummonTarget(roster, ctx(5))
    eq(info.candidates, 2, "Loch + Wet")
    eq(Rules.stopIndexOfZone("Wetlands", stops), nil, "the Wetlands isn't part of the Loch Modan Stop")
    roster = { member(1, "Wet", 3, "Wetlands") }
    eq(Rules.nextSummonTarget(roster, ctx(4)), nil, "only the Final Stop picks up from the Wetlands")
end)

-- Log off (#11) ------------------------------------------------------------------------

test("logoffState: busy while Customers can be summoned, ready when only pending are left", function()
    local roster = {
        member(1, "Ready", 3, "Stonetalon Mountains"),
        member(2, "Pending", 3, "Stonetalon Mountains"),
    }
    local c = ctx(4)
    c.summoned["Pending-Realm"] = { time = 999, arrived = false }
    local r = Rules.logoffState(roster, c)
    eq(r.state, "busy")
    eq(r.remaining, 1)
    c.summoned["Ready-Realm"] = { time = 999, arrived = false }
    eq(Rules.logoffState(roster, c).state, "ready", "the last one is pending: ready")
end)

test("logoffState: Westfall waits for payment from everyone summoned", function()
    local roster = {}
    for i = 1, 8 do
        roster[#roster + 1] = member(i, "P" .. i, i <= 5 and 3 or 4, "Westfall")
    end
    roster[#roster + 1] = member(9, "Unpaid", 1, "Westfall", { distance = 200 })
    roster[#roster + 1] = member(10, "PendingUnpaid", 2, "Elwynn Forest")
    roster[#roster + 1] = member(11, "Waiting", 2, "Elwynn Forest")
    local c = ctx(1)
    for i = 1, 8 do
        c.summoned["P" .. i .. "-Realm"] = { time = 0, arrived = true }
    end
    c.summoned["Unpaid-Realm"] = { time = 0, arrived = true }
    c.summoned["PendingUnpaid-Realm"] = { time = 999, arrived = false }
    local r = Rules.logoffState(roster, c)
    eq(r.remaining, 0, "8 paid + 2 reserved slots: groups 3-4 are full")
    eq(r.state, "unpaid")
    eq(table.concat(r.unpaid, ","), "Unpaid-Realm,PendingUnpaid-Realm")
    roster[9].subgroup, roster[10].subgroup = 4, 4
    eq(Rules.logoffState(roster, c).state, "ready", "both paid")
end)

test("nextStopIndex wraps after the Final Stop", function()
    eq(Rules.nextStopIndex(1, stops), 2)
    eq(Rules.nextStopIndex(5, stops), 1)
end)

-- Summon pending (#9) ------------------------------------------------------------------

test("pendingSummons: 90 s, delivered and expired ones left out", function()
    eq(ns.SUMMON_PENDING_SECONDS, 90)
    local list = Rules.pendingSummons({
        ["A-Realm"] = { time = 930, arrived = false }, -- 20 s left
        ["B-Realm"] = { time = 915, arrived = false }, -- 5 s left
        ["C-Realm"] = { time = 995, arrived = true },
        ["D-Realm"] = { time = 900, arrived = false }, -- expired
    }, 1000)
    eq(#list, 2)
    eq(list[1].name, "B-Realm")
    eq(list[1].remaining, 5)
    eq(list[2].remaining, 20)
end)

test("Pending Customer is skipped for 90 s, then offered again", function()
    local roster = { member(1, "P", 3, "Stonetalon Mountains"), member(2, "Q", 3, "Stonetalon Mountains") }
    local c = ctx(4)
    c.summoned["P-Realm"] = { time = 1000, arrived = false }
    c.now = 1089
    eq(Rules.nextSummonTarget(roster, c).name, "Q-Realm", "89 s: still pending")
    c.now = 1090
    eq(Rules.nextSummonTarget(roster, c).name, "P-Realm", "90 s: offered again")
end)

-- Settings export/import (#7) -----------------------------------------------------------

local function copy(t)
    if type(t) ~= "table" then
        return t
    end
    local c = {}
    for k, v in pairs(t) do
        c[k] = copy(v)
    end
    return c
end

test("base64 round trip", function()
    for _, text in ipairs({ "", "a", "ab", "abc", "abcd", "Thoradin's Wall: \"{stop}\" | 100% ëü\n" }) do
        eq(Transfer.base64Decode(Transfer.base64Encode(text)), text)
    end
    eq(Transfer.base64Encode("Man"), "TWFu")
    eq(Transfer.base64Decode("TWE="), "Ma")
    eq(Transfer.base64Decode("T|Fu"), nil, "invalid characters")
    eq(Transfer.base64Decode("TWF"), nil, "wrong length")
end)

test("export and import give back the same settings", function()
    local settings = copy(ns.ACCOUNT_DEFAULTS)
    settings.advertiser = "Adv Lord"
    settings.minPayment = 15000
    settings.autoInviteWaitlist = true
    settings.texts.paid = "Got {amount} | thanks!"
    settings.stops[3].summonText = ""
    settings.stops[5].zones = "Arathi Highlands, Hillsbrad Foothills, Thoradin's Wall"
    local text = Transfer.export(settings)
    eq(text:sub(1, 4), "SL1:")
    eq(text:find("[^%w%+/=:]"), nil, "only safe characters")
    local imported = assert(Transfer.parse(text, ns.ACCOUNT_DEFAULTS))
    eq(Transfer.countChanges(settings, imported), 0)
    eq(imported.texts.paid, "Got {amount} | thanks!")
    eq(imported.stops[5].zones, "Arathi Highlands, Hillsbrad Foothills, Thoradin's Wall")
    eq(imported.autoInviteWaitlist, true)
    eq(Transfer.countChanges(ns.ACCOUNT_DEFAULTS, imported), 6)
    local spaced = text:sub(1, 20) .. " \n " .. text:sub(21)
    eq(Transfer.countChanges(settings, assert(Transfer.parse(spaced, ns.ACCOUNT_DEFAULTS))), 0, "whitespace from copy/paste is ignored")
end)

test("import rejects anything that isn't a valid settings text", function()
    local function bad(text)
        local result, err = Transfer.parse(text, ns.ACCOUNT_DEFAULTS)
        return result == nil and type(err) == "string"
    end
    eq(bad(""), true)
    eq(bad("hello"), true)
    eq(bad("SL1:"), true)
    eq(bad("SL1:!!!!"), true)
    eq(bad("SL1:" .. Transfer.base64Encode("s5:hello")), true, "not a table")
    eq(bad("SL1:" .. Transfer.base64Encode("ts3:keys99:short")), true, "cut off")
    local full = Transfer.export(ns.ACCOUNT_DEFAULTS)
    eq(bad(full:sub(1, #full - 8)), true, "truncated paste")
    eq(bad("SL1:" .. Transfer.base64Encode('t' .. string.rep("s1:at", 12) .. "s1:a" .. string.rep("e", 1))), true, "too deep")
    eq(bad("SL1:" .. Transfer.base64Encode("return os.exit()")), true, "never runs code")
end)

test("import keeps only known settings with the right type", function()
    local text = "SL1:" .. Transfer.base64Encode("ts8:minLeveln20;s7:unknowns3:bads13:readyKeywordsn5;e")
    local imported = assert(Transfer.parse(text, ns.ACCOUNT_DEFAULTS))
    eq(imported.minLevel, 20)
    eq(imported.unknown, nil, "unknown key dropped")
    eq(imported.readyKeywords, ns.ACCOUNT_DEFAULTS.readyKeywords, "wrong type -> default")
    eq(imported.texts.thanks, ns.ACCOUNT_DEFAULTS.texts.thanks, "missing -> default")
    eq(#imported.stops, 5)
end)

test("#22: a 1.1.0 export imports without the removed settings", function()
    -- What 1.1.0 exported: the old settings, plus an edited text and Ready keywords it didn't know.
    local old = copy(ns.ACCOUNT_DEFAULTS)
    old.readyKeywords, old.texts.info = nil, nil
    old.inviteAnyone = true
    old.keywords = "summon, bag"
    old.texts.autoReply = "old auto-reply"
    old.texts.thanks = "Custom thanks"
    local imported = assert(Transfer.parse(Transfer.export(old), ns.ACCOUNT_DEFAULTS))
    eq(imported.inviteAnyone, nil)
    eq(imported.keywords, nil)
    eq(imported.texts.autoReply, nil)
    eq(imported.readyKeywords, ns.ACCOUNT_DEFAULTS.readyKeywords, "new setting gets its default")
    eq(imported.texts.info, ns.ACCOUNT_DEFAULTS.texts.info)
    eq(imported.texts.thanks, "Custom thanks", "other settings come along")
end)

test("#22: export contains the new settings", function()
    local settings = copy(ns.ACCOUNT_DEFAULTS)
    settings.readyKeywords = "ready, go"
    settings.texts.info = "Custom info {price}"
    local imported = assert(Transfer.parse(Transfer.export(settings), ns.ACCOUNT_DEFAULTS))
    eq(imported.readyKeywords, "ready, go")
    eq(imported.texts.info, "Custom info {price}")
end)

test("import updates an unedited replaced default text", function()
    local settings = copy(ns.ACCOUNT_DEFAULTS)
    local old = ns.REPLACED_DEFAULT_TEXTS.logoffFinal[1]
    settings.texts.logoffFinal = old
    local imported = Transfer.parse(Transfer.export(settings), ns.ACCOUNT_DEFAULTS, ns.REPLACED_DEFAULT_TEXTS)
    eq(imported.texts.logoffFinal, ns.ACCOUNT_DEFAULTS.texts.logoffFinal)
end)

test("countChanges treats false as a value", function()
    eq(Transfer.countChanges({ a = false }, { a = false }), 0)
    eq(Transfer.countChanges({ a = true }, { a = false }), 1)
    eq(Transfer.countChanges({}, { a = false }), 1)
end)

test("replace keeps the same table", function()
    local stop = { name = "Westfall", zones = "old", extra = 1 }
    local target = { a = 1, gone = true, stops = { stop } }
    local source = { a = 2, t = { x = 1 }, stops = { { name = "Westfall", zones = "new" } } }
    Transfer.replace(target, source)
    eq(target.a, 2)
    eq(target.gone, nil)
    eq(target.stops[1] == stop, true, "nested table reused")
    eq(stop.zones, "new")
    eq(stop.extra, nil)
    source.t.x = 9
    eq(target.t.x, 1, "deep copy")
end)

-- Price and Minimum payment (#23) ------------------------------------------------------

test("fill: placeholders may contain an underscore", function()
    eq(Util.fill("min {min_price}, price {price}", { min_price = "2g", price = "3g" }), "min 2g, price 3g")
end)

test("paymentThreshold: Minimum payment, never above the Price", function()
    eq(ns.ACCOUNT_DEFAULTS.minPayment, 30000, "default 3g")
    eq(Rules.paymentThreshold({ price = 35000, minPayment = 30000 }), 30000)
    eq(Rules.paymentThreshold({ price = 20000, minPayment = 30000 }), 20000, "above the Price: the Price")
    eq(Rules.paymentThreshold({ price = 35000, minPayment = 0 }), 35000, "empty: the Price")
    eq(Rules.paymentThreshold({ price = 0, minPayment = 30000 }), 30000, "Price not set: the minimum")
    eq(Rules.paymentThreshold({ price = 0, minPayment = 0 }), 0)
end)

test("applyPayment: a counter-offer reaching the minimum is paid; remaining counts up to the Price", function()
    local totals = {}
    local r = Rules.applyPayment(totals, "A", 20000, 30000, 35000)
    eq(r.status, "under")
    eq(r.remaining, 15000, "up to the Price, not the minimum")
    eq(Rules.applyPayment(totals, "A", 10000, 30000, 35000).status, "paid", "2g + 1g = the minimum")
    eq(Rules.applyPayment({}, "B", 30000, 30000, 35000).status, "paid", "counter-offer of exactly the minimum")
    eq(Rules.applyPayment({}, "C", 10000, 30000, 0).remaining, 20000, "no Price: up to the minimum")
end)

test("migrate: 1.2.0's minPayment becomes the Price", function()
    local raw = Transfer.migrate({ minPayment = 25000 })
    eq(raw.price, 25000)
    eq(raw.minPayment, nil, "the new Minimum payment gets its default")
    raw = Transfer.migrate({ price = 40000, minPayment = 30000 })
    eq(raw.price, 40000, "already migrated: untouched")
    eq(raw.minPayment, 30000)
end)

test("clampMinimum lowers the Minimum payment to the Price", function()
    local settings = { price = 20000, minPayment = 30000 }
    eq(Transfer.clampMinimum(settings), true)
    eq(settings.minPayment, 20000)
    eq(Transfer.clampMinimum({ price = 0, minPayment = 30000 }), false, "no Price: keep")
    eq(Transfer.clampMinimum({ price = 40000, minPayment = 30000 }), false)
end)

test("import of a 1.2.0 export: its minPayment becomes the Price", function()
    local old = copy(ns.ACCOUNT_DEFAULTS)
    old.price = nil
    old.minPayment = 25000 -- in 1.2.0 this was the price
    local imported = assert(Transfer.parse(Transfer.export(old), ns.ACCOUNT_DEFAULTS))
    eq(imported.price, 25000)
    eq(imported.minPayment, 25000, "default 3g, lowered to the 2.5g Price")
end)

-- Staff auto-reply (#10) ----------------------------------------------------------------

test("shouldStaffReply: strangers, at most every 10 minutes, never auto-replies", function()
    local function reply(c)
        c.now = c.now or 10000
        c.text = c.text or "hi, summons?"
        return Rules.shouldStaffReply(c)
    end
    eq(ns.STAFF_REPLY_SECONDS, 600)
    eq(reply({}), true)
    eq(reply({ lastReplyAt = 9500 }), false, "within 10 minutes")
    eq(reply({ lastReplyAt = 10000 - 600 }), true, "10 minutes later")
    eq(reply({ isAdvertiser = true }), false, "the Advertiser")
    eq(reply({ inRaid = true }), false, "Staff and Customers in the raid")
    eq(reply({ text = "<Away from Keyboard>" }), false, "AFK reply")
    eq(reply({ text = "  [DIM] auto message" }), false, "addon reply")
end)

-- Who takes payments (#27) --------------------------------------------------------------

test("paymentAction: Advertiser and every Summoner, only for groups 1-2", function()
    eq(Rules.paymentAction("summoner", 1), "check")
    eq(Rules.paymentAction("summoner", 2), "check")
    eq(Rules.paymentAction("advertiser", 2), "check")
    eq(Rules.paymentAction("summoner", 3), "ledger", "already paid: maybe a tip")
    eq(Rules.paymentAction("advertiser", 4), "ledger")
    eq(Rules.paymentAction("summoner", nil), "ledger", "outside the raid: Summoner records only")
    eq(Rules.paymentAction("advertiser", nil), "check", "outside the raid: Advertiser takes advance payments")
    eq(Rules.paymentAction("helper", 1), "ledger")
    eq(Rules.paymentAction("summoner", 1, true), "ledger", "Staff")
    eq(Rules.paymentAction("summoner", 6), "ledger")
end)

-- Messages and ledger -------------------------------------------------------------------

test("splitMessage", function()
    local text = string.rep("word ", 120)
    local pieces = Rules.splitMessage(text, 255)
    eq(#pieces, 3)
    for _, p in ipairs(pieces) do
        assert(#p <= 255, "piece too long")
    end
    eq(#Rules.splitMessage("short", 255), 1)
end)

test("ledgerCsv", function()
    local csv = Rules.ledgerCsv({ { date = "2026-11-26 20:00:00", shift = "s1", receiver = "Me-Realm", from = "A-Realm", copper = 15000 } })
    eq(csv, "date,shift,receiver,from,copper,amount\n2026-11-26 20:00:00,s1,Me-Realm,A-Realm,15000,1g 50s")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
