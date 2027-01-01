-- Run from the project folder: lua5.1 tests/run.lua
local wow = dofile("tests/wow.lua")

local tests = {}
local function Test(name, fn) table.insert(tests, { name = name, fn = fn }) end
local function Equal(actual, expected, what)
    if actual ~= expected then
        error(("%s: expected %s, got %s"):format(what, tostring(expected), tostring(actual)), 2)
    end
end

local DAY = 86400

local function PlanRaid(client, title, start)
    return client.ns.Raids.Save(nil, {
        t = title, s = start or client.ns.Now() + 2 * DAY, T = 2, H = 5, D = 13, n = "Meet outside",
        c = { { i = 13510, n = "Flask of Titans", q = 2 } },
    })
end

local function AssertInSync(world)
    local first
    for _, client in ipairs(world.clients) do
        if client.online then
            local digest = table.concat(client.ns.Store.Digest(), ",")
            first = first or digest
            Equal(digest, first, client.name .. "'s records")
        end
    end
end

Test("a new raid and its sign-ups reach everyone within seconds", function()
    local world = wow.NewWorld()
    local lead, tank = world.Join("Anna Stone"), world.Join("Anna River")
    world.Run(30)
    local raid = PlanRaid(lead, "Molten Core")
    world.Run(3)
    local copy = tank.ns.Raids.List()[1]
    Equal(copy.d.t, "Molten Core", "title")
    Equal(copy.d.c[1].i, 13510, "required item")
    tank.ns.Raids.SignUp(copy, "T", "y", "Have fire resist")
    world.Run(3)
    local slots = lead.ns.Raids.Slots(lead.ns.Store.Get(raid.id))
    Equal(slots.T.open, 1, "open tank spots")
    Equal(lead.ns.Raids.Roster(raid)[1].name, "Anna River", "same first name stays separate")
end)

Test("someone who was offline catches up at login", function()
    local world = wow.NewWorld()
    local lead, other = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    for index = 1, 30 do PlanRaid(lead, "Raid " .. index) end
    world.Run(120)
    Equal(#other.ns.Raids.List(), 30, "raids shared live")
    world.Logout(lead) -- the author is offline; others must pass the data on
    local late = world.Join("Cora Lake")
    world.Run(240) -- the test format is several times larger than the game's compressed one
    Equal(#late.ns.Raids.List(), 30, "raids received")
    Equal(late.throttled + other.throttled + lead.throttled, 0, "throttled messages")
    AssertInSync(world)
end)

Test("two members who changed things apart end up the same", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone")
    world.Run(15)
    PlanRaid(a, "From Anna")
    local savedA = world.Logout(a)
    local b = world.Join("Bert Hill")
    world.Run(15)
    PlanRaid(b, "From Bert")
    world.Join("Anna Stone", { db = savedA })
    world.Run(60)
    AssertInSync(world)
    Equal(#b.ns.Raids.List(), 2, "raids")
end)

Test("deleted records do not come back", function()
    local world = wow.NewWorld()
    local lead, other = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    local raid = PlanRaid(lead, "Cancelled")
    world.Run(5)
    local saved = world.Logout(other) -- still has the raid
    lead.ns.Raids.Cancel(raid.id)
    world.Run(5)
    local back = world.Join("Bert Hill", { db = saved })
    world.Run(60)
    Equal(#back.ns.Raids.List(), 0, "Bert's raids")
    Equal(#lead.ns.Raids.List(), 0, "Anna's raids")
end)

Test("lost messages are repaired by the periodic check", function()
    local world = wow.NewWorld()
    local clients = {}
    for _, name in ipairs({ "Anna Stone", "Bert Hill", "Cora Lake", "Dean Moor" }) do
        table.insert(clients, world.Join(name))
    end
    world.Run(20)
    world.lossRate = 0.3
    for index, client in ipairs(clients) do
        for number = 1, 5 do PlanRaid(client, index .. "/" .. number) end
    end
    world.Run(30)
    assert(world.lost > 0, "no messages were lost, so this proves nothing")
    world.lossRate = 0
    world.Run(20 * 60)
    AssertInSync(world)
    Equal(#clients[1].ns.Raids.List(), 20, "raids")
end)

Test("sync pauses in instances and catches up afterwards", function()
    local world = wow.NewWorld()
    local inside, outside = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    inside.locked = true
    world.Run(5)
    PlanRaid(inside, "Made inside")
    PlanRaid(outside, "Made outside")
    world.Run(60)
    Equal(#outside.ns.Raids.List(), 1, "raids seen outside")
    assert(inside.ns.Sync.StatusText():find("paused"), "status should say paused")
    inside.locked = false
    world.Run(60)
    AssertInSync(world)
    Equal(#inside.ns.Raids.List(), 2, "raids after leaving")
end)

Test("a large idle guild stays quiet", function()
    local world = wow.NewWorld()
    for index = 1, 25 do world.Join("Member Number" .. index) end
    world.Run(60)
    PlanRaid(world.clients[1], "Molten Core")
    world.Run(60)
    AssertInSync(world)
    local before = world.sent
    world.Run(30 * 60)
    local sent = world.sent - before
    assert(sent > 0 and sent <= 40, "messages in 30 minutes: " .. sent)
end)

Test("one login in a large guild gets few duplicate answers", function()
    local world = wow.NewWorld()
    for index = 1, 25 do world.Join("Member Number" .. index) end
    world.Run(30)
    for index = 1, 40 do PlanRaid(world.clients[1 + index % 5], "Raid " .. index) end
    world.Run(400)
    AssertInSync(world)
    -- How many people answer at once is chance, so look at the average of a few logins.
    world.byType = {}
    local late
    local logins = 4
    for index = 1, logins do
        late = world.Join("Late Comer" .. index)
        world.Run(300)
        Equal(#late.ns.Raids.List(), 40, "raids received")
    end
    local needed = 0 -- messages if every record were sent exactly once
    for _, raid in ipairs(late.ns.Raids.List()) do
        needed = needed + #late.api.C_EncodingUtil.EncodeBase64(late.api.C_EncodingUtil.SerializeCBOR(raid)) / 240
    end
    local average = world.byType.D / logins
    assert(average <= needed * 2.5, ("data messages: %d, needed: %d"):format(average, needed))
end)

Test("only the author can change a record", function()
    local world = wow.NewWorld()
    local lead, other = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    local raid = PlanRaid(lead, "Mine")
    world.Run(5)
    Equal(other.ns.Raids.Save(raid.id, { t = "Stolen", s = raid.d.s }), nil, "edit by someone else")
    local Merge = other.ns.Store.Merge
    local function Forged(changes)
        local record = { id = raid.id, k = "R", a = "Bert Hill", r = raid.r + 5, e = raid.e, d = raid.d }
        for key, value in pairs(changes) do record[key] = value end
        return Merge(record)
    end
    Equal(Forged({}), nil, "author not matching the ID")
    Equal(Forged({ a = "Anna Stone", r = raid.r + 5 * DAY }), nil, "revision from the future")
    Equal(Forged({ a = "Anna Stone", e = raid.e + 900 * DAY }), nil, "endless expiry")
    Equal(Forged({ a = "Anna Stone", d = { t = 5 } }), nil, "bad contents")
end)

Test("names and text from others are cleaned", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone")
    world.Run(1)
    Equal(a.ns.CleanText("|cffff0000Red|r\n text ", 50), "cffff0000Redr text", "codes")
    Equal(a.ns.NormalizeName("Anna Stone-Azeroth"), "Anna Stone", "own realm")
    Equal(a.ns.me, "Anna Stone", "name with surname")
    Equal(world.Join("Solo").ns.me, "Solo", "name without surname")
end)

Test("expired records disappear and stay gone", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    PlanRaid(a, "Soon", a.ns.Now() + 60)
    world.Run(5)
    Equal(#b.ns.Raids.List(), 1, "raids before")
    world.now = world.now + DAY
    world.Run(60)
    Equal(#b.ns.Raids.List(), 0, "raids after")
    Equal(next(b.ns.Store.Index()), nil, "stored records after")
end)

Test("rescheduling asks people to answer again; standby frees a spot", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    local raid = PlanRaid(a, "Molten Core")
    world.Run(3)
    b.ns.Raids.SignUp(raid, "H", "y", "")
    world.Run(3)
    a.ns.Raids.SetPick(raid, "Bert Hill", "b")
    raid = a.ns.Store.Get(raid.id)
    Equal(a.ns.Raids.Slots(raid).H.filled, 0, "healer on standby")
    a.ns.Raids.Save(raid.id, { t = "Molten Core", s = raid.d.s + 3600, H = 5 })
    raid = a.ns.Store.Get(raid.id)
    Equal(a.ns.Raids.Roster(raid)[1].outdated, true, "outdated answer")
    Equal(a.ns.Raids.Roster(raid)[1].pick, "b", "pick survives an edit")
end)

local function Places(client, raidID)
    local list = {}
    for _, entry in ipairs(client.ns.Raids.Roster(client.ns.Store.Get(raidID))) do
        table.insert(list, entry.name:match("^%S+") .. "=" .. entry.place .. (entry.queue or ""))
    end
    return table.concat(list, " ")
end

Test("extra sign-ups wait on standby and move up in order", function()
    local world = wow.NewWorld()
    local lead = world.Join("Lead Er")
    local players = {}
    for index, name in ipairs({ "Zoe A", "Yan B", "Xia C", "Will D" }) do players[index] = world.Join(name) end
    world.Run(20)
    local raid = lead.ns.Raids.Save(nil, { t = "Small", s = lead.ns.Now() + DAY, T = 1, H = 2, D = 0 })
    world.Run(3)
    players[4].ns.Raids.SignUp(raid, "H", "s", "") -- first, but only offers to stand by
    world.Run(3)
    for index = 1, 3 do
        players[index].ns.Raids.SignUp(raid, "H", "y", "")
        world.Run(3)
    end
    Equal(Places(lead, raid.id), "Yan=going Zoe=going Xia=standby1 Will=standby2", "by sign-up time")
    for _, client in ipairs(world.clients) do
        Equal(Places(client, raid.id), Places(lead, raid.id), client.name .. "'s view")
    end

    players[1].ns.Raids.SignUp(raid, "H", "y", "new note")
    world.Run(5)
    Equal(Places(lead, raid.id), "Yan=going Zoe=going Xia=standby1 Will=standby2", "a new note keeps the place")

    players[3].prints = {}
    players[2].ns.Raids.Withdraw(raid)
    world.Run(10)
    Equal(Places(lead, raid.id), "Xia=going Zoe=going Will=standby1", "next in line moves up")
    assert(table.concat(players[3].prints, " "):find("moved up from standby"), "Xia is told")

    lead.ns.Raids.SetPick(lead.ns.Store.Get(raid.id), "Will D", "c")
    world.Run(5)
    Equal(Places(lead, raid.id), "Will=going Zoe=going Xia=standby1", "a confirmed player takes a spot")
    lead.ns.Raids.InviteRoster(lead.ns.Store.Get(raid.id))
    Equal(table.concat(lead.invited, ","), "Will D", "invited")
    AssertInSync(world)
end)

Test("a raid without spot numbers has no standby", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone")
    world.Run(20)
    local raid = a.ns.Raids.Save(nil, { t = "Open", s = a.ns.Now() + DAY })
    a.ns.Raids.SignUp(raid, "D", "y", "")
    Equal(Places(a, raid.id), "Anna=going", "place")
end)

Test("the calendar puts raids on the right days", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone")
    world.Run(20)
    for offset = 1, 40, 3 do PlanRaid(a, "Raid", a.ns.Now() + offset * DAY) end
    local total, last = 0, nil
    for number = 0, 6 do
        local days = a.ns.Raids.Week(a.ns.Now() + number * 7 * DAY)
        Equal(#days, 7, "days")
        Equal(os.date("*t", days[1].time).wday, 1, "first day of the week")
        for index, day in ipairs(days) do
            local key = os.date("%Y%m%d", day.time)
            assert(not last or key > last, "days are in order")
            last = key
            Equal(day.isToday, key == os.date("%Y%m%d", world.now), "today")
            if number > 0 then Equal(day.canPlan, true, "can plan, day " .. index) end
            for _, raid in ipairs(day.raids) do
                Equal(os.date("%Y%m%d", raid.d.s), key, "raid date")
                total = total + 1
            end
        end
    end
    Equal(total, 14, "raids shown")
    Equal(a.ns.Raids.Week(a.ns.Now() + 70 * DAY)[1].canPlan, false, "too far ahead")
    Equal(a.ns.Raids.Week(a.ns.Now() - 7 * DAY)[1].canPlan, false, "in the past")
end)

Test("raid times are shown in local and server time", function()
    local world = wow.NewWorld()
    local ns = world.Join("Anna Stone").ns
    local day = os.date("*t", world.now + 3 * DAY)
    local noon = world.now + 3 * DAY - (day.hour - 12) * 3600 - day.min * 60 - day.sec
    local nextDay = os.date("%a", noon + DAY)
    Equal(ns.FormatServerTime(noon), "12:00", "same time zone")
    world.serverShift = 3 * 3600 + 7 -- clocks are never exactly equal
    Equal(ns.FormatServerTime(noon), "15:00", "server ahead")
    Equal(ns.FormatRaidTime(noon), os.date("%a %b %d, 12:00", noon) .. " your time (15:00 server time)", "both")
    world.serverShift = -5.5 * 3600
    Equal(ns.FormatServerTime(noon), "06:30", "server behind, half-hour zone")
    world.serverShift = 14 * 3600
    Equal(ns.FormatServerTime(noon), nextDay .. " 02:00", "next day on the server")
end)

Test("only allowed ranks can create raids, whatever their own addon says", function()
    local world = wow.NewWorld()
    local master = world.Join("Gina Master", { rank = 1 })
    local officer, member = world.Join("Omar Officer"), world.Join("Mia Member", { rank = 3 })
    world.Run(20)
    Equal(PlanRaid(member, "Refused"), nil, "member's raid")
    assert(PlanRaid(officer, "Allowed"), "officers can by default")

    -- A modified addon that skips its own check.
    local Permissions = member.ns.Permissions
    local original = Permissions.Can
    Permissions.Can = function() return true end
    PlanRaid(member, "Sneaky")
    Permissions.Can = original
    world.Run(5)
    Equal(#officer.ns.Raids.List(), 1, "raids others see")

    member.ns.Permissions.SetRank(3, "raid", true)
    officer.ns.Permissions.SetRank(3, "raid", true)
    world.Run(5)
    Equal(Permissions.Can("Mia Member", "raid"), false, "only the guild master can change it")

    master.ns.Permissions.SetRank(3, "raid", true)
    master.ns.Permissions.SetRank(2, "raid", false)
    world.Run(5)
    Equal(#master.ns.Raids.List(), 1, "raids after the change")
    Equal(master.ns.Raids.List()[1].d.t, "Sneaky", "the member's raid now counts")
    Equal(PlanRaid(officer, "No longer"), nil, "officer's raid")

    world.SetRank("Omar Officer", 3)
    world.UpdateRoster()
    assert(PlanRaid(officer, "New rank"), "after a rank change")
    world.Run(5)
    AssertInSync(world)
end)

Test("the Fire-Rabbit rank can always create raids", function()
    for _, rankName in ipairs({ "Fire-Rabbit", "fire rabbit" }) do
        local world = wow.NewWorld()
        world.ranks[4] = rankName
        local master = world.Join("Gina Master", { rank = 1 })
        local rabbit = world.Join("Rory Rabbit", { rank = 4 })
        world.Run(20)
        master.ns.Permissions.SetRank(4, "raid", false)
        world.Run(5)
        assert(PlanRaid(rabbit, "Allowed"), rankName)
        world.Run(5)
        Equal(#master.ns.Raids.List(), 1, "raids the guild master sees")
        Equal(rabbit.ns.Permissions.CanEdit(), false, "can change permissions")
    end
end)

Test("each permission works alone, and hidden listings return with it", function()
    local world = wow.NewWorld()
    local master, member = world.Join("Gina Master", { rank = 1 }), world.Join("Mia Member", { rank = 3 })
    world.Run(20)
    local function Post(listingType, isGuild)
        world.Run(2)
        return member.ns.Market.Save(nil, { ty = listingType, it = { n = "Flask", q = 1 }, pr = 0, n = "", g = isGuild })
    end
    local function Seen()
        world.Run(3)
        local board = master.ns.Market.Board()
        return #board.g .. #board.w .. #board.s
    end
    assert(Post("s") and Post("w"), "anyone can by default")
    Equal(Post("w", true).d.g, nil, "but not for the guild")
    Equal(Seen(), "021", "default")

    local SetRank = master.ns.Permissions.SetRank
    SetRank(3, "request", false)
    Equal(Seen(), "001", "requests hidden")
    Equal(Post("w"), nil, "refused")
    SetRank(3, "guild", true)
    world.Run(3)
    assert(Post("w", true).d.g, "guild request without the other permission")
    Equal(Seen(), "101", "guild request")
    SetRank(3, "sell", false)
    Equal(Seen(), "100", "sales hidden")
    SetRank(3, "request", true)
    SetRank(3, "guild", false)
    Equal(Seen(), "030", "guild request counts as a normal one")
    Equal(member.ns.Permissions.Can("Mia Member", "raid"), false, "raids unchanged")
    Equal(member.ns.Permissions.Can("Mia Member", "history"), false, "history unchanged")
    AssertInSync(world)
end)

Test("permission settings reach new members, and a fake copy is ignored", function()
    local world = wow.NewWorld()
    local master, fake = world.Join("Gina Master", { rank = 1 }), world.Join("Fay Fake", { rank = 3 })
    world.Run(20)
    master.ns.Permissions.SetRank(2, "raid", false)
    world.Run(5)
    fake.ns.Store.Put("G", "Fay Fake/settings", nil, { cr = { 2, 3 } }, fake.ns.Now() + DAY)
    world.Run(5)
    world.Logout(master)
    local late = world.Join("Lena Late")
    world.Run(60)
    Equal(late.ns.Permissions.Can("Lena Late", "raid"), false, "rank 2")
    Equal(late.ns.Permissions.Can("Fay Fake", "raid"), false, "rank 3")
    Equal(late.ns.Permissions.Can("Gina Master", "raid"), true, "guild master")
end)

Test("every profile and spec is complete", function()
    local world = wow.NewWorld()
    local Profiles = world.Join("Anna Stone").ns.Profiles
    local covered, count = {}, 0
    for _, raid in ipairs(Profiles.RAIDS) do
        assert(raid.items[1] and raid.shared[1], raid.name .. " has no required items")
        Equal(raid.T + raid.H + raid.D, raid.size, raid.name .. " spots")
        for _, spec in ipairs(Profiles.SPECS) do
            covered[spec.class] = true
            local seen = {}
            for _, item in ipairs(Profiles.Consumables(raid, spec)) do
                assert(item.i and item.n and item.q >= 1, spec.name .. " has an incomplete item")
                assert(not seen[item.i], spec.name .. " lists " .. item.n .. " twice")
                seen[item.i] = true
            end
            assert(raid.hyjal or not (seen[274274] or seen[274275]), spec.name .. ": Hyjal flask outside Hyjal")
        end
    end
    for _, class in ipairs(Profiles.CLASSES) do
        assert(covered[class.key], "no spec for " .. class.name)
        count = count + 1
    end
    Equal(count, 9, "classes")
end)

Test("typed dates and times are understood", function()
    local world = wow.NewWorld()
    local Dates = world.Join("Anna Stone").ns.Dates
    world.now = os.time({ year = 2026, month = 12, day = 28, hour = 15 }) -- a Monday
    local function Date(text)
        local noon = Dates.Parse(text)
        return noon and os.date("%Y-%m-%d", noon) or "?"
    end
    for text, expected in pairs({
        ["30 Dec"] = "2026-12-30", ["dec 30"] = "2026-12-30", ["30dec"] = "2026-12-30", ["30th December"] = "2026-12-30",
        ["Wed 30 Dec"] = "2026-12-30", ["December 30th, 2026"] = "2026-12-30", ["2026-12-30"] = "2026-12-30",
        ["today"] = "2026-12-28", [" Tomorrow "] = "2026-12-29", ["mon"] = "2026-12-28", ["Sunday"] = "2027-01-03",
        ["2 Jan"] = "2027-01-02", ["27 Dec"] = "2027-12-27", ["1 may 2027"] = "2027-05-01", ["28 Feb"] = "2027-02-28",
        ["30 Feb"] = "?", ["31 Nov"] = "?", ["12/30"] = "?", [""] = "?", ["30"] = "?", ["2026-13-01"] = "?", ["de 30"] = "?",
    }) do
        Equal(Date(text), expected, "'" .. text .. "'")
    end
    for text, expected in pairs({
        ["20:00"] = "20:00", ["20.30"] = "20:30", ["2000"] = "20:00", ["830"] = "08:30", ["20"] = "20:00", ["8pm"] = "20:00",
        ["8:30 PM"] = "20:30", ["12am"] = "00:00", ["12 pm"] = "12:00", ["8p"] = "20:00", ["0:05"] = "00:05",
        ["24:00"] = "?", ["20:60"] = "?", ["13pm"] = "?", ["0am"] = "?", ["8m"] = "?", ["8:5"] = "?", [""] = "?", ["pm"] = "?",
    }) do
        local hour, minute = Dates.ParseTime(text)
        Equal(hour and ("%02d:%02d"):format(hour, minute) or "?", expected, "'" .. text .. "'")
    end
    for offset = 0, 400, 7 do
        local day = world.now + offset * DAY
        if offset < 360 then Equal(Date(Dates.Text(day)), os.date("%Y-%m-%d", day), "own text") end
    end
end)

Test("raid profiles are shared, by those who may edit them", function()
    local world = wow.NewWorld()
    local master = world.Join("Gina Master", { rank = 1 })
    local officer, member = world.Join("Omar Officer"), world.Join("Mia Member", { rank = 3 })
    world.Run(20)
    local Profiles = member.ns.RaidProfiles
    local function Look()
        world.Run(3)
        local required, recommended = Profiles.Required("hyjal"), Profiles.Recommended("hyjal", "fury")
        return #required .. "/" .. #recommended .. " " .. (required[1] and required[1].n or "")
    end
    local default = Look()
    local item = { i = 13510, n = "Flask of Titans", q = 3, f = "T" }
    Equal(Profiles.Save("hyjal", { c = { item }, s = {} }), nil, "member refused")
    officer.ns.RaidProfiles.Save("hyjal", { c = { item }, s = { fury = { item, { n = "Cookie", q = 1 } } } })
    Equal(Look(), "1/2 Flask of Titans", "officer's version")
    Equal(Profiles.Recommended("hyjal", "fury")[1].f, nil, "no audience for recommended items")
    Equal(#Profiles.Recommended("hyjal", "arms"), #Profiles.DefaultRecommended("hyjal", "arms"), "other specs unchanged")
    Equal(#Profiles.Required("onyxia"), #Profiles.DefaultRequired("onyxia"), "other raids unchanged")

    local draft = master.ns.RaidProfiles.Draft("hyjal")
    draft.c = {}
    master.ns.RaidProfiles.Save("hyjal", draft)
    Equal(Look(), "0/2 ", "the newest counts, and an empty list stays empty")
    master.ns.RaidProfiles.Save("hyjal", { s = {} })
    Equal(Look(), default, "back to the default")
    officer.ns.RaidProfiles.Save("hyjal", { c = { item }, s = {} })
    Equal(Look():match("^1/") and "1", "1", "officer again")
    master.ns.Permissions.SetRank(2, "profile", false)
    Equal(Look(), default, "ignored without permission")
    AssertInSync(world)
end)

Test("players commit to required items with their sign-up", function()
    local world = wow.NewWorld()
    local lead, b = world.Join("Anna Stone"), world.Join("Bert Hill", { class = "PRIEST" })
    local c = world.Join("Cora Lake")
    world.Run(20)
    local potion, bot = { i = 13458, n = "Potion", q = 2 }, { i = 18232, n = "Repair Bot", q = 3, f = "RAID" }
    local raid = lead.ns.Raids.Save(nil, { t = "Raid", s = lead.ns.Now() + DAY, T = 0, H = 1, D = 1, n = "",
        c = { potion, bot, { n = "Tank thing", q = 1, f = "T" }, potion } })
    Equal(#raid.d.c, 3, "duplicate dropped")
    world.Run(3)
    local Raids = b.ns.Raids
    Equal(Raids.Commit(raid, potion, 2), nil, "not signed up yet")
    Raids.SignUp(raid, "H", "y", "", Raids.WithAmount(nil, potion, 2))
    c.ns.Raids.SignUp(raid, "D", "y", "")
    world.Run(3)
    local function Look(item) return lead.ns.Raids.Commitments(lead.ns.Raids.Roster(raid), item) end
    local result = Look(potion)
    Equal(result.done .. "/" .. result.needed .. " " .. result.missing[1], "1/2 Cora Lake", "one each")
    Equal(c.ns.Raids.Uncommitted(raid), 1, "the tank item doesn't count for Cora")

    local joined = Raids.MySignup(raid).d.t
    world.Run(10)
    Raids.Commit(raid, bot, 2)
    c.ns.Raids.Commit(raid, bot, 1)
    world.Run(3)
    Equal(Raids.MySignup(raid).d.t, joined, "place in line")
    Equal(Look(bot).done .. "/" .. Look(bot).needed, "3/3", "shared total")
    Raids.SignUp(raid, "H", "y", "new note")
    Equal(Raids.Amount(Raids.MySignup(raid).d.b, bot), 2, "kept when the note changes")
    lead.ns.Raids.SetPick(raid, "Cora Lake", "b")
    world.Run(3)
    raid = lead.ns.Store.Get(raid.id)
    Equal(Look(bot).done .. "/" .. #Look(bot).people, "2/2", "standby is listed but doesn't count")
    Raids.SignUp(raid, "H", "n", "")
    world.Run(3)
    Equal(Look(bot).done, 0, "someone who can't come brings nothing")
    AssertInSync(world)
end)

-- History ----------------------------------------------------------------------

local EPIC, RARE = 19001, 19002
local function Link(id) return "|cffffffff|Hitem:" .. id .. "::|h[Item " .. id .. "]|h|r" end

local function EnterRaid(world, clients, leader, guests)
    local members = {}
    for _, client in ipairs(clients) do
        table.insert(members, { name = client.name, class = "WARRIOR" })
    end
    for index = 1, guests or 0 do
        table.insert(members, { name = "Guest N" .. index, class = "MAGE", isGuest = true })
    end
    for _, client in ipairs(clients) do
        client.raid = { map = 900, name = "Barrow Deeps", leader = client == leader, members = members }
        client.locked = true
        client.quality[EPIC], client.quality[RARE] = 4, 3
        client.Fire("PLAYER_ENTERING_WORLD")
    end
    world.Run(2)
end

local function LeaveRaid(client)
    client.raid, client.locked = nil, false
    client.Fire("PLAYER_ENTERING_WORLD")
end

local function Kill(world, clients, id)
    for _, client in ipairs(clients) do client.Fire("ENCOUNTER_END", id, "Boss " .. id, 1, 10, 1) end
    world.Run(60)
end

-- A boss fight with numbers in the game's meter. sources: { [type] = { { member, amount, spells } } }.
local function Fight(world, client, id, seconds, success, sources)
    client.inCombat = true
    if success then client.Fire("ENCOUNTER_START", id, "Boss " .. id, 1, 10) end
    local lists = {}
    for kind, list in pairs(sources) do
        lists[kind] = {}
        for _, entry in ipairs(list) do
            table.insert(lists[kind], { sourceGUID = entry[1] and "Player-" .. entry[1], name = "?", totalAmount = entry[2],
                classFilename = entry[1] and "WARRIOR" or "", spells = entry[3],
                deathRecapID = entry.recap or 0, deathTimeSeconds = entry.at or -1 })
            if entry.enemy then
                local source = lists[kind][#lists[kind]]
                source.name, source.sourceCreatureID = entry.enemy, #lists[kind]
            end
        end
    end
    table.insert(client.meter, { sessionID = #client.meter + 1, name = "Boss " .. id, durationSeconds = seconds,
        lists = lists })
    client.Fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, #client.meter)
    client.Fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 0)
    world.Run(seconds)
    if success then client.Fire("ENCOUNTER_END", id, "Boss " .. id, 1, 10, success) end
end

-- A fight without a boss.
local function Trash(world, client, seconds, sources)
    Fight(world, client, "x", seconds, nil, sources)
end

local function EnterDungeon(world, clients)
    EnterRaid(world, clients)
    for _, client in ipairs(clients) do
        client.raid.kind, client.raid.map, client.raid.name = "party", 289, "Scholomance"
        client.Fire("PLAYER_ENTERING_WORLD")
    end
    world.Run(2)
end

local function Drop(client, encounter, key, item, winner)
    client.drops[key] = { lootListKey = key, itemHyperlink = Link(item), winner = winner and {
        playerName = winner, playerGUID = "", isSelf = false,
    } }
    client.Fire("LOOT_HISTORY_UPDATE_DROP", encounter, key)
end

Test("a guild raid is recorded once, with members, bosses and epic loot", function()
    local world = wow.NewWorld()
    local lead, officer = world.Join("Anna Stone"), world.Join("Bert Hill")
    local member = world.Join("Cora Lake", { rank = 3 })
    local absent = world.Join("Dirk Moor", { rank = 3 })
    world.Run(20)
    local all = { lead, officer, member }
    EnterRaid(world, all, lead)
    lead.Fire("ENCOUNTER_END", 1, "Boss 1", 1, 10, 0) -- a wipe
    Kill(world, all, 1)
    for _, client in ipairs(all) do
        Drop(client, 1, 1, EPIC)
        Drop(client, 1, 1, EPIC, "Cora") -- the roll ends; first name only
        client.Fire("ENCOUNTER_LOOT_RECEIVED", 1, EPIC, Link(EPIC), 1, "Cora", "WARRIOR") -- the same drop
        Drop(client, 1, 2, RARE, "Bert")
    end
    table.remove(lead.raid.members, 3) -- Cora leaves
    LeaveRaid(member)
    Kill(world, { lead, officer }, 2)
    Equal(#absent.ns.History.List(), 0, "nothing sent from inside")
    LeaveRaid(lead)
    LeaveRaid(officer)
    world.Run(200)

    local list = absent.ns.History.List()
    Equal(#list, 1, "records")
    Equal(#absent.ns.Store.List("H"), 1, "shared records")
    local data = list[1].d
    Equal(list[1].a, "Anna Stone", "recorded by the leader")
    Equal(#data.b, 2, "bosses")
    Equal(#data.m, 3, "members")
    Equal(data.m[3].n .. data.m[3].k, "Cora Lake1", "Cora's kills")
    Equal(data.m[1].k, 2, "Anna's kills")
    Equal(#data.l, 1, "epic drops")
    Equal(data.l[1].w, "Cora Lake", "winner's full name")
    Equal(data.l[1].b, "Boss 1", "dropped by")
    AssertInSync(world)
end)

Test("going back in updates the record and keeps corrections", function()
    local world = wow.NewWorld()
    local lead, other = world.Join("Anna Stone"), world.Join("Bert Hill", { rank = 3 })
    world.Run(20)
    EnterRaid(world, { lead, other }, lead)
    Kill(world, { lead }, 1)
    Drop(lead, 1, 1, EPIC)
    Drop(lead, 1, 2, EPIC, "Bert")
    LeaveRaid(lead)
    world.Run(30)
    local History = lead.ns.History
    local record = History.List()[1]
    Equal(#record.d.l, 2, "drops")
    History.RemoveLoot(record.id, 2)
    assert(History.AddLoot(record.id, { n = "Trade item" }, "Bert Hill"), "added by hand")
    Equal(other.ns.History.AddLoot(record.id, { n = "Fake" }, "Me"), nil, "someone else's edit")
    -- Saved data survives a reload, and the open roll ends.
    world.Logout(lead)
    for index = #world.clients, 1, -1 do
        if world.clients[index] == lead then table.remove(world.clients, index) end
    end
    lead = world.Join("Anna Stone", { db = lead.api.GuildManagerDB })
    EnterRaid(world, { lead, other }, lead)
    Drop(lead, 1, 1, EPIC, "Anna")
    Kill(world, { lead }, 2)
    LeaveRaid(lead)
    LeaveRaid(other)
    world.Run(60)
    local list = other.ns.History.List()
    Equal(#list, 1, "still one record")
    local data = list[1].d
    Equal(#data.b, 2, "bosses")
    Equal(#data.l, 2, "removed loot stays removed")
    Equal(data.l[1].w, "Anna Stone", "late winner")
    Equal(data.l[2].n, "Trade item", "added loot")
    lead.ns.History.Remove(lead.ns.History.List()[1])
    world.Run(5)
    Equal(#other.ns.History.List() + #lead.ns.History.List(), 0, "deleted for everyone")
end)

Test("pickup groups and ranks without permission are not shared", function()
    local world = wow.NewWorld()
    local lead, member = world.Join("Anna Stone"), world.Join("Bert Hill", { rank = 3 })
    world.Run(20)
    EnterRaid(world, { lead }, lead, 5)
    Kill(world, { lead }, 1)
    LeaveRaid(lead)
    EnterRaid(world, { member }, member)
    Kill(world, { member }, 1)
    LeaveRaid(member)
    world.Run(200)
    Equal(#lead.ns.Store.List("H") + #member.ns.Store.List("H"), 0, "shared records")
end)

Test("whoever saw more adds what the leader missed, and two groups stay apart", function()
    local world = wow.NewWorld()
    local lead, officer = world.Join("Anna Stone"), world.Join("Bert Hill")
    local second = world.Join("Cora Lake")
    world.Run(20)
    EnterRaid(world, { lead, officer }, lead)
    EnterRaid(world, { second }, second)
    Kill(world, { lead, officer, second }, 1)
    LeaveRaid(lead)
    LeaveRaid(second)
    Kill(world, { officer }, 2)
    LeaveRaid(officer)
    world.Run(200)
    local list = lead.ns.History.List()
    Equal(#list, 2, "one per group")
    local most = math.max(#list[1].d.b, #list[2].d.b)
    Equal(most, 2, "the fuller record is shown")
end)

Test("history outlives the shared copy and its author's rank", function()
    local world = wow.NewWorld()
    local lead, other = world.Join("Anna Stone"), world.Join("Bert Hill", { rank = 3 })
    world.Run(20)
    EnterRaid(world, { lead, other }, lead)
    Kill(world, { lead }, 1)
    LeaveRaid(lead)
    LeaveRaid(other)
    world.Run(60)
    world.SetRank("Anna Stone", 3)
    world.UpdateRoster()
    Equal(#other.ns.History.List(), 1, "after a demotion")
    local late = world.Join("Cora Lake", { rank = 3 })
    world.Run(60)
    Equal(#late.ns.History.List(), 0, "not accepted from a rank without permission")
    world.now = world.now + 100 * DAY
    world.Run(1)
    other.ns.Store.Digest() -- drops expired records
    Equal(#other.ns.Store.List("H"), 0, "shared copy")
    Equal(#other.ns.History.List(), 1, "own copy")
end)

Test("the player can start and stop the combat log", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone")
    world.Run(20)
    local CombatLog = a.ns.CombatLog
    CombatLog.SetRecording(true)
    Equal(a.logging, true, "started outside")
    EnterRaid(world, { a }, a)
    LeaveRaid(a)
    world.Run(400)
    Equal(a.logging, true, "runs until stopped")
    a.logCalls = 0
    Equal(CombatLog.SetRecording(false), false, "refused by the game")
    Equal(CombatLog.IsRecording(), true, "still on")
    a.logCalls = nil
    CombatLog.SetRecording(false)
    Equal(a.logging, false, "stopped")

    a.ns.SetSetting("recordCombatLog", true)
    EnterRaid(world, { a }, a)
    Equal(a.logging, true, "automatic")
    Equal(CombatLog.StopsAfter(), "raid", "stops itself")
    CombatLog.SetRecording(false)
    LeaveRaid(a)
    world.Run(30)
    EnterRaid(world, { a }, a)
    Equal(a.logging, false, "stays off after running back")
    CombatLog.SetRecording(true)
    LeaveRaid(a)
    world.Run(400)
    Equal(a.logging, false, "started again, and stopped after the raid")
    world.now = world.now + 7 * 3600
    EnterRaid(world, { a }, a)
    Equal(a.logging, true, "automatic again the next time")
end)

Test("stats of boss fights are copied from the game's meter after combat", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    local Fights = a.ns.Fights
    Fight(world, a, 1, 30, 1, { [0] = { { "Anna Stone", 9000 } } })
    a.inCombat = false
    world.Run(60)
    Equal(#Fights.List(), 0, "not in a raid")

    EnterRaid(world, { a, b }, a)
    Fight(world, a, 7, 100, 0, {
        [0] = { { "Anna Stone", 50000, { { spellID = 5, totalAmount = 20000 }, { spellID = 6, totalAmount = 30000 } } },
            { "Bert Hill", 30000 }, { nil, 99999 } },
        [9] = { { "Bert Hill", 0 }, { "Bert Hill", 0 } },
    })
    world.Run(60)
    Equal(#Fights.List(), 0, "still in combat")
    a.inCombat, a.secret = false, true
    world.Run(60)
    Equal(#Fights.List(), 0, "numbers still hidden")
    a.secret = false
    world.Run(10)
    local wipe = Fights.List()[1]
    Equal(wipe.n .. "," .. wipe.l .. "," .. tostring(wipe.k), "Boss 7,100,nil", "wipe")
    Equal(#wipe.p, 2, "players, not creatures")
    Equal(Fights.Total(wipe, "x"), 2, "each death counts")
    local rows = Fights.Table(wipe, "d")
    Equal(rows[1].player.n .. " " .. rows[1].rate .. " " .. rows[1].share, "Anna Stone 500 0.625", "first")
    Equal(rows[1].ofBest, nil, "no kill to compare with")
    Equal(Fights.Spells(rows[1].player, "d")[1].id, 6, "top spell")

    Fight(world, a, 7, 50, 1, { [0] = { { "Anna Stone", 40000 }, { "Bert Hill", 50000 } } })
    a.inCombat = false
    world.Run(10)
    Equal(#Fights.List(), 2, "both kept")
    Equal(Fights.Table(wipe, "d")[1].ofBest, 0.5, "against the best of the class on a kill")
    Equal(Fights.Table(Fights.List()[1], "d")[2].ofBest, 0.8, "second on the kill")
    Equal(Fights.Best(wipe, "d", nil, "Anna Stone"), 800, "her own best")
    assert(Fights.Export(wipe):find("Anna Stone,WARRIOR,50000,500.0", 1, true), "export")

    -- Several fights without leaving combat, one the meter doesn't know.
    Fight(world, a, 8, 20, 0, { [0] = { { "Anna Stone", 1000 } } })
    Fight(world, a, 8, 40, 0, { [0] = { { "Anna Stone", 2000 } } })
    a.Fire("ENCOUNTER_END", 9, "Boss 9", 1, 10, 1)
    a.inCombat = false
    a.Fire("PLAYER_REGEN_ENABLED")
    world.Run(60)
    local list = Fights.List()
    Equal(list[3].p[1].d .. " " .. list[2].p[1].d, "1000 2000", "each its own numbers")
    Equal(list[1].n .. #list[1].p, "Boss 90", "kept without stats")

    a.ns.SetSetting("recordFights", false)
    Fight(world, a, 7, 20, 1, {})
    a.inCombat = false
    world.Run(60)
    Equal(#Fights.List(), 5, "turned off")
    a.ns.SetSetting("recordFights", true)
    for _ = 1, 150 do a.Fire("ENCOUNTER_END", 9, "Boss 9", 1, 10, 0) end
    world.Run(60)
    Equal(#Fights.List(), 150, "limit")
    Equal(Fights.List()[149].n .. Fights.List()[150].n, "Boss 9Boss 7", "kills are kept longest")
end)

Test("dungeon runs keep their bosses and trash together", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    local Fights = a.ns.Fights
    Trash(world, a, 10, { [0] = { { "Anna Stone", 500 } } })
    a.inCombat = false
    world.Run(20)
    Equal(#Fights.List(), 0, "nothing outside")

    EnterDungeon(world, { a, b })
    local function Rest()
        a.inCombat = false
        a.Fire("PLAYER_REGEN_ENABLED")
        world.Run(15)
    end
    Trash(world, a, 20, { [0] = { { "Anna Stone", 1000 }, { "Bert Hill", 3000 } } })
    a.Fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, #a.meter)
    Rest()
    a.Fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, #a.meter) -- a late update of a fight we have
    Trash(world, a, 10, { [0] = { { "Bert Hill", 500 } } })
    Rest()
    Fight(world, a, 21, 60, 0, { [0] = { { "Anna Stone", 6000 } } })
    a.Fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, #a.meter) -- still the boss's
    Rest()
    Fight(world, a, 21, 50, 1, { [0] = { { "Anna Stone", 10000 } }, [9] = { { "Bert Hill", 0 } } })
    Rest()
    local run = Fights.Runs("dungeon")[1]
    Equal(#Fights.Runs("all") .. #Fights.Runs("raid"), "10", "one run, not a raid")
    Equal(run.z .. run.kills .. run.wipes .. #run.fights, "Scholomance113", "the run")
    local trash = run.fights[3]
    Equal(trash.n .. " " .. trash.l .. " " .. Fights.Total(trash, "d"), "Trash 30 4500", "trash is added up")
    Equal(trash.p[1].c, "WARRIOR", "party members are known")
    local whole = Fights.Whole(run)
    Equal(whole.l .. " " .. Fights.Total(whole, "d") .. " " .. Fights.Total(whole, "x"), "140 20500 1", "whole run")
    Equal(Fights.Table(whole, "d")[1].ofBest, nil, "only bosses compare")
    Equal(Fights.Total(trash, "d"), 4500, "adding up changes nothing")

    Fight(world, a, 21, 40, 1, { [0] = { { "Anna Stone", 10000 } } })
    Rest()
    Equal(#Fights.Runs("all"), 2, "killing the same boss again is a new run")
    Fights.RemoveRun(Fights.Runs("all")[2])
    Equal(#Fights.List(), 1, "deleted together")
    world.now = world.now + 3 * 3600
    Trash(world, a, 10, { [0] = { { "Anna Stone", 500 } } })
    Rest()
    Equal(#Fights.Runs("all"), 2, "much later")

    -- Difficulties don't compare, and raids have their own room
    a.raid.difficulty = 2
    Fight(world, a, 21, 40, 0, { [0] = { { "Anna Stone", 10000 } } })
    Rest()
    Equal(Fights.Table(Fights.List()[1], "d")[1].ofBest, nil, "another difficulty")
    a.raid.difficulty, a.raid.kind, a.raid.map, a.raid.name = 1, nil, 900, "Barrow Deeps"
    for _ = 1, 160 do a.Fire("ENCOUNTER_END", 9, "Boss 9", 1, 10, 0) end
    a.inCombat = false
    world.Run(60)
    Equal(#Fights.List(), 153, "150 of the raid, and the dungeons")
    table.insert(a.ns.db.fights, 1, { e = 1, n = "Old", z = "Barrow Deeps", at = 1000, k = true, l = 5, p = {} })
    table.insert(a.ns.db.fights, 2, { e = 2, n = "Old", z = "Barrow Deeps", at = 2000, k = true, l = 5, p = {} })
    local runs = Fights.Runs("raid")
    Equal(#runs .. runs[2].kills, "22", "fights saved by 0.6.0 are grouped by time")
    Equal(Fights.RunDuring("Barrow Deeps", 990, 1500).id, 1000, "found by the time of a raid")
    Equal(Fights.RunDuring("Barrow Deeps", 5000, 6000), nil, "no such raid")
end)

Test("the combat log is recorded in dungeons, if chosen", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone")
    world.Run(20)
    a.ns.SetSetting("recordCombatLog", true)
    EnterDungeon(world, { a })
    LeaveRaid(a)
    world.Run(400)
    a.logging = false
    a.raid = { map = 289, name = "Scholomance", kind = "party", members = { { name = "Anna Stone" } } }
    a.Fire("PLAYER_ENTERING_WORLD")
    world.Run(2)
    Equal(a.logging, false, "raids only")
    a.ns.SetSetting("recordDungeonLog", true)
    Equal(a.logging, true, "turned on inside")
    Equal(a.ns.CombatLog.StopsAfter(), "dungeon", "stops itself")
    a.ns.SetSetting("recordCombatLog", false)
    Equal(a.logging, true, "the raid setting doesn't matter here")
    LeaveRaid(a)
    world.Run(400)
    Equal(a.logging, false, "stopped after leaving")
    EnterRaid(world, { a }, a)
    Equal(a.logging, false, "not in raids")
    LeaveRaid(a)
    a.ns.db.startedLog, a.logging = true, true -- saved by 0.6.0
    Equal(a.ns.CombatLog.StopsAfter(), "raid", "old save")
    a.ns.CombatLog.Check()
    Equal(a.logging, false, "stopped")
end)

Test("the combat log is recorded in raids and then stopped", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    local function Said(client, text)
        for _, line in ipairs(client.prints) do
            if line:find(text, 1, true) then return true end
        end
        return false
    end
    a.ns.db.recordCombatLog = true
    EnterRaid(world, { a, b }, a)
    Equal(a.logging, true, "on in the raid")
    Equal(b.logging, nil, "off unless chosen")
    assert(Said(a, "Advanced Combat Logging"), "warned")
    LeaveRaid(a) -- released after a wipe
    world.Run(120)
    EnterRaid(world, { a }, a)
    LeaveRaid(a)
    world.Run(240)
    Equal(a.logging, true, "still on for a while")
    a.logCalls = 0
    world.Run(70)
    Equal(a.logging, true, "refused by the game")
    a.logCalls = nil
    world.Run(20)
    Equal(a.logging, false, "tried again")
    assert(Said(a, "Stopped recording"), "told what to do")

    a.logging = true -- started by the player
    EnterRaid(world, { a }, a)
    LeaveRaid(a)
    world.Run(400)
    Equal(a.logging, true, "left alone")
    a.logging, a.logCalls = false, 0
    EnterRaid(world, { a }, a)
    a.logCalls = nil
    world.Run(12)
    Equal(a.logging, true, "starting is tried again too")
    a.ns.db.recordCombatLog = false
    a.ns.CombatLog.Check()
    Equal(a.logging, false, "setting turned off")
end)

Test("combat log links are shared, by those who may record raids", function()
    local world = wow.NewWorld()
    local lead, officer = world.Join("Anna Stone"), world.Join("Bert Hill")
    local member = world.Join("Cora Lake", { rank = 3 })
    world.Run(20)
    local Clean = lead.ns.History.CleanLink
    Equal(Clean(" https://www.warcraftlogs.com/reports/aB3x?fight=2 "), "https://www.warcraftlogs.com/reports/aB3x", "tidied")
    Equal(Clean("http://forever.WarcraftLogs.com/reports/a:B3#x"), "https://forever.warcraftlogs.com/reports/a:B3", "other hosts")
    for _, bad in ipairs({ "nonsense", "https://evilwarcraftlogs.com/reports/a", "https://warcraftlogs.com.evil.com/reports/a",
        "https://evil.com/warcraftlogs.com/reports/a", "https://www.warcraftlogs.com/" }) do
        Equal(Clean(bad), nil, bad)
    end

    EnterRaid(world, { lead, officer, member }, lead)
    Kill(world, { lead }, 1)
    Drop(lead, 1, 1, EPIC, "Cora")
    for _, client in ipairs({ lead, officer, member }) do LeaveRaid(client) end
    world.Run(30)
    local function Record(client) return client.ns.History.List()[1] end
    local one, two = "https://www.warcraftlogs.com/reports/one", "https://www.warcraftlogs.com/reports/two"
    Equal(member.ns.History.SetLink(Record(member), one), false, "rank without permission")
    Equal(officer.ns.History.SetLink(Record(officer), one), true, "a raid someone else recorded")
    world.Run(3)
    Equal(#member.ns.History.List(), 1, "not a raid of its own")
    Equal(Record(member).a, "Anna Stone", "the full record is shown")
    Equal(table.concat({ member.ns.History.Link(Record(member)) }, " "), one .. " Bert Hill", "link and who added it")
    lead.ns.History.SetLink(Record(lead), two)
    world.Run(3)
    Equal(member.ns.History.Link(Record(member)), two, "the newest counts")
    Equal(#Record(member).d.l, 1, "loot kept")

    EnterRaid(world, { lead }, lead)
    Kill(world, { lead }, 2)
    LeaveRaid(lead)
    world.Run(30)
    Equal(#Record(member).d.b, 2, "went back in")
    Equal(Record(member).d.u, two, "the link stays")

    lead.ns.History.SetLink(Record(lead), nil)
    world.Run(3)
    Equal(member.ns.History.Link(Record(member)), one, "Bert's link is back")
    officer.ns.History.SetLink(Record(officer), nil)
    world.Run(3)
    Equal(member.ns.History.Link(Record(member)), nil, "removed")
    officer.ns.History.SetLink(Record(officer), one)
    world.Run(3)
    lead.ns.History.Remove(Record(lead))
    world.Run(3)
    Equal(#member.ns.History.List(), 0, "a link alone isn't a raid")
    AssertInSync(world)
end)

Test("a raid exports as a table", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone")
    world.Run(20)
    EnterRaid(world, { a }, a)
    Kill(world, { a }, 1)
    Drop(a, 1, 1, EPIC, "Anna")
    LeaveRaid(a)
    world.Run(30)
    local History = a.ns.History
    History.AddLoot(History.List()[1].id, { n = '=Sum, "odd"' }, "Anna Stone")
    local text = History.Export(History.List()[1])
    for _, line in ipairs({ "Barrow Deeps,", "Boss 1,20", "Anna Stone,Anna Stone,WARRIOR,1,1", "Item 19001,19001,1,Anna Stone,Boss 1",
        [["'=Sum, ""odd""",,1,Anna Stone,]] }) do
        assert(text:find("\n" .. line, 1, true), "missing: " .. line .. " in:\n" .. text)
    end
end)

Test("lockouts are shared and checked against raids", function()
    local world = wow.NewWorld()
    local lead, b, c = world.Join("Anna Stone"), world.Join("Bert Hill"), world.Join("Cora Lake")
    world.Run(20)
    local WEEK, HYJAL = 7 * DAY, 2981
    local function Plan(client, start, key)
        return client.ns.Raids.Save(nil, { t = "Raid", s = start, pf = key, T = 0, H = 0, D = 9, n = "", c = {} })
    end
    local soon, later = Plan(lead, wow.RESET - DAY, "hyjal"), Plan(lead, wow.RESET + DAY, "hyjal")
    local other = Plan(lead, wow.RESET - DAY, "onyxia")
    b.saved = { { map = HYJAL, id = 7, ends = wow.RESET, killed = 8 }, { map = 249, id = 8, ends = world.now - 5, killed = 1 },
        { map = 409, id = 9, ends = wow.RESET, killed = 1 } }
    b.Fire("PLAYER_ENTERING_WORLD")
    world.Run(20)
    local Lockouts = lead.ns.Lockouts
    Equal(Lockouts.Describe("Bert Hill"), "Hyjal Summit (8 bosses)", "only current locks of known raids")
    assert(Lockouts.Problem("Bert Hill", soon):find("^Saved to Hyjal Summit until"), "saved")
    Equal(Lockouts.Problem("Bert Hill", later), nil, "after the reset")
    Equal(Lockouts.Problem("Bert Hill", other), nil, "each raid has its own")
    Equal(Lockouts.Problem("Cora Lake", soon), nil, "not saved")
    local before = lead.ns.Store.Get("Bert Hill/member").r
    b.Fire("PLAYER_ENTERING_WORLD")
    world.Run(20)
    Equal(lead.ns.Store.Get("Bert Hill/member").r, before, "nothing new, nothing sent")
    lead.saved = { { map = HYJAL, id = 7, ends = wow.RESET, killed = 8 } }
    lead.Fire("PLAYER_ENTERING_WORLD")
    world.Run(20)
    Equal(Lockouts.Problem("Bert Hill", soon), nil, "saved to the leader's run")
    assert(Lockouts.Problem("Anna Stone", soon):find("continue that run"), "the leader is told")

    -- Two raids of a kind in one week
    c.ns.Raids.SignUp(soon, "D", "y", "")
    local rival, second = Plan(b, wow.RESET - DAY / 2, "hyjal"), Plan(lead, wow.RESET - DAY / 2, "hyjal")
    world.Run(3)
    assert(Lockouts.Problem("Cora Lake", rival):find("^Also signed up for Raid"), "same week, other leader")
    Equal(Lockouts.Problem("Cora Lake", second), nil, "second evening of the same leader")
    Equal(Lockouts.Problem("Cora Lake", Plan(b, wow.RESET + 1, "hyjal")), nil, "next week")
    Equal(Lockouts.Problem("Cora Lake", Plan(b, wow.RESET - DAY, nil)), nil, "unknown raid")

    Equal(Lockouts.ResetOn(wow.RESET - 3 * WEEK), wow.RESET - 3 * WEEK, "every week")
    Equal(Lockouts.ResetOn(wow.RESET + 2 * DAY), nil, "not on other days")
    world.now = wow.RESET + 1
    world.Run(1)
    assert(Lockouts.Describe("Bert Hill"):find("Nothing this week"), "over")
end)

-- Market -----------------------------------------------------------------------

Test("claims reserve items in order, and the owner settles them", function()
    local world = wow.NewWorld()
    local a, b, c = world.Join("Anna Stone"), world.Join("Bert Hill", { rank = 3 }), world.Join("Cora Lake")
    world.Run(20)
    local Market = a.ns.Market
    local id = Market.Save(nil, { ty = "w", it = { i = 13510, n = "Flask", q = 10 }, pr = 0, n = "", g = true }).id
    world.Run(3)
    local function Get(client) return client.ns.Store.Get(id) end
    Equal((Market.Status(Get(a))), "open", "new")
    b.ns.Market.Claim(Get(b), 6, "")
    world.Run(3)
    local status, claimed = c.ns.Market.Status(Get(c))
    Equal(status .. claimed, "part6", "partly claimed")
    c.ns.Market.Claim(Get(c), 6, "")
    world.Run(3)
    local claims = Market.Claims(Get(a))
    Equal(claims[1].name .. claims[1].given .. claims[2].name .. claims[2].given, "Bert Hill6Cora Lake4", "reserved")
    Equal((b.ns.Market.Status(Get(b))), "pending", "all claimed")

    b.ns.Market.Complete(Get(b), "Cora Lake")
    Equal(Get(b).d.it.q, 10, "only the owner settles claims")
    Market.Release(Get(a), "Bert Hill")
    world.Run(3)
    Equal(b.ns.Market.MyClaim(Get(b)), nil, "released")
    Equal((select(2, c.ns.Market.Claims(Get(c)))), 4, "left after the release")
    Market.Complete(Get(a), "Cora Lake")
    world.Run(3)
    Equal(Get(c).d.it.q, 4, "still needed")
    Equal((c.ns.Market.Status(Get(c))), "open", "open again")
    b.ns.Market.Claim(Get(b), 9, "")
    world.Run(3)
    Equal((Market.Status(Get(a))), "pending", "claiming again after a release")
    Market.Complete(Get(a), "Bert Hill")
    world.Run(3)
    Equal(#c.ns.Market.Board().g, 0, "closed once everything is done")
    AssertInSync(world)
end)

Test("the market sorts listings, and only some ranks post guild requests", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone"), world.Join("Bert Hill", { rank = 3 })
    world.Run(20)
    local function Post(client, listingType, name, isGuild)
        world.Run(2)
        return client.ns.Market.Save(nil, { ty = listingType, it = { n = name, q = 1 }, pr = 0, n = "", g = isGuild })
    end
    Post(a, "s", "Sword")
    Post(b, "w", "Herbs", true)
    local flask
    Post(a, "w", "Potion", true)
    flask = Post(a, "w", "Flask", true)
    world.Run(2)
    -- A changed addon could still set the flag.
    b.ns.Store.Put("L", b.ns.Store.NewId(), nil,
        { ty = "w", it = { n = "Gold", q = 1 }, pr = 0, n = "", g = true }, world.now + DAY)
    world.Run(3)
    b.ns.Market.Claim(b.ns.Store.Get(flask.id), 1, "")
    world.Run(3)
    local text, board = "", a.ns.Market.Board()
    for _, key in ipairs({ "g", "w", "s" }) do
        text = text .. key .. ":"
        for _, listing in ipairs(board[key]) do text = text .. listing.d.it.n .. ";" end
    end
    Equal(text, "g:Potion;Flask;w:Gold;Herbs;s:Sword;", "newest first, pending last")
    board = a.ns.Market.Board("sword")
    Equal(#board.g + #board.w .. #board.s, "01", "search")
end)

-- Professions ------------------------------------------------------------------

local ALCHEMY, HERBALISM = 171, 182

local function Learn(client, professions)
    client.professions, client.slots = professions, {}
    -- As in the game, a missing slot is a gap.
    for index in ipairs(professions) do client.slots[index == 1 and 1 or index + 1] = index end
    client.Fire("SKILL_LINES_CHANGED")
end

local function OpenWindow(world, client, index, linked)
    client.window, client.linked = index, linked
    client.Fire("TRADE_SKILL_SHOW")
    world.Run(1)
    client.window, client.linked = nil, nil
end

Test("professions and recipes reach the guild", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    local alchemy = { line = ALCHEMY, name = "Alchemy", rank = 280, recipes = { [250328] = false } }
    for id = 17550, 17850 do alchemy.recipes[id] = true end
    Learn(a, { alchemy, { line = HERBALISM, name = "Herbalism", rank = 300, recipes = {} } })
    world.Run(12)
    local Professions = b.ns.Professions
    local entry = Professions.List()[1].d.p[1]
    Equal(entry.k, 280, "skill")
    Equal(Professions.Recipes(entry), nil, "recipes before the window was opened")
    Equal(table.concat(a.ns.Professions.Unread(), ","), "Alchemy", "still to open")

    b.professions = { { line = ALCHEMY, name = "Alchemy", rank = 1, recipes = { [1] = true } } }
    OpenWindow(world, b, 1, true)
    Equal(#Professions.List(), 1, "someone else's linked window is ignored")

    OpenWindow(world, a, 1)
    world.Run(3)
    entry = Professions.List()[1].d.p[1]
    local ids = Professions.Recipes(entry)
    Equal(#ids, 301, "learned recipes only")
    Equal(ids[1] .. "-" .. ids[301], "17550-17850", "recipe IDs")
    Equal(#a.ns.Professions.Unread(), 0, "nothing left to open")

    a.Fire("NEW_RECIPE_LEARNED", 250328)
    world.Run(20)
    ids = Professions.Recipes(Professions.List()[1].d.p[1])
    Equal(ids[302], 250328, "new recipe without opening the window")
    AssertInSync(world)
end)

Test("specializations are shared, named and searchable", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    Learn(a, { { line = 164, name = "Blacksmithing", rank = 300, recipes = {} },
        { line = 165, name = "Leatherworking", rank = 225, recipes = {} } })
    world.Run(12)
    local Professions = b.ns.Professions
    local function Special(index) return Professions.Specialization(Professions.List()[1].d.p[index]) end
    Equal(Special(1), nil, "none yet")
    a.knownSpells = { [9787] = true, [10660] = true, [20222] = true } -- an engineer's is out of place
    a.Fire("SPELLS_CHANGED")
    world.Run(12)
    Equal(Special(1) .. "/" .. Special(2), "Weaponsmith/Tribal", "shared at once")
    a.knownSpells[17040] = true
    a.Fire("SPELLS_CHANGED")
    world.Run(12)
    Equal(Special(1), "Master Hammersmith", "replaces Weaponsmith")
    Equal(#Professions.Groups("hammer"), 1, "found by specialization")
    world.spells[10660] = "Stammeslederverarbeitung"
    Equal(Special(2), "Stammeslederverarbeitung", "the game's own name")
    AssertInSync(world)
end)

Test("skill gains are shared now and then, not at every point", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    local skill = { line = ALCHEMY, name = "Alchemy", rank = 1, recipes = {} }
    Learn(a, { skill })
    world.Run(12)
    local first = b.ns.Professions.List()[1].r
    for rank = 2, 20 do
        skill.rank = rank
        a.Fire("SKILL_LINES_CHANGED")
        world.Run(10)
    end
    Equal(b.ns.Professions.List()[1].r, first, "not shared yet")
    world.Run(800)
    Equal(b.ns.Professions.List()[1].d.p[1].k, 20, "caught up")
end)

Test("professions survive a slow login and end when someone leaves the guild", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    Learn(a, { { line = ALCHEMY, name = "Alchemy", rank = 300, recipes = { [17550] = true } } })
    OpenWindow(world, a, 1)
    world.Run(12)
    a.slots = {} -- the game hasn't loaded them
    a.Fire("PLAYER_ENTERING_WORLD")
    world.Run(12)
    Equal(#b.ns.Professions.Recipes(b.ns.Professions.List()[1].d.p[1]), 1, "kept")
    assert(b.ns.Permissions.IsOnline("Anna Stone"), "online")
    world.Logout(a)
    world.UpdateRoster()
    assert(not b.ns.Permissions.IsOnline("Anna Stone"), "offline")
    table.remove(world.members, 1)
    world.UpdateRoster()
    Equal(#b.ns.Professions.List(), 0, "left the guild")
end)

Test("specs, gear and attunements reach the guild", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone", { class = "DRUID" }), world.Join("Bert Hill")
    a.Fire("PLAYER_ENTERING_WORLD")
    world.Run(20)
    local Members = b.ns.Members
    local function Anna() return Members.List("all", "anna")[1] end
    Equal(Anna().d.l .. "/" .. Anna().d.i, "60/55", "level and item level")
    Equal(Anna().d.s, nil, "no spec until one is chosen")

    a.ns.Members.ChooseSpec("s", "bear")
    a.ns.Members.ChooseSpec("o", "restodru")
    a.ns.Members.ChooseSpec("o", "fury") -- another class
    Equal(a.ns.Members.Mine().o, nil, "only our own class")
    a.ns.Members.ChooseSpec("o", "restodru")
    world.Run(3)
    Equal(Anna().d.s .. "/" .. Anna().d.o, "bear/restodru", "specs")
    a.ns.Profiles.RememberSpec("cat")
    Equal(a.ns.Members.Mine().s, "bear", "looking at other consumables keeps the primary spec")
    local MySpec = a.ns.Profiles.MySpec
    Equal(MySpec().key .. MySpec("T").key .. MySpec("H").key .. MySpec("D").key, "bearbearrestodrucat",
        "consumables follow the dual spec")
    local match, other = Members.SpecsFor("Anna Stone", "H")
    Equal(match.key .. "/" .. other.key, "restodru/bear", "signed up as a healer, could tank")
    match, other = Members.SpecsFor("Anna Stone", "D")
    Equal(match, nil, "no damage spec")
    Equal(Members.SpecsFor("Bert Hill", "D"), nil, "nothing chosen")

    a.itemCounts[16309] = 1
    a.keyring = { 13704 }
    a.Fire("BAG_UPDATE_DELAYED")
    world.Run(12)
    Equal(table.concat(Anna().d.a, ","), "onyxia,scholo", "amulet in the bags, key in the key ring")
    local function Count(filter, search) return #Members.List(filter, search or "") end
    Equal(Count("T") .. Count("H") .. Count("D"), "110", "by role, either spec")
    Equal(Count("+onyxia") .. Count("-onyxia") .. Count("-sm"), "101", "by attunement")
    Equal(Count("all", "druid") .. Count("all", "bear") .. Count("all", "mage"), "110", "search")

    local before = Anna().r
    a.level, a.itemLevel = 61, 60
    a.Fire("PLAYER_LEVEL_UP")
    world.Run(60)
    Equal(Anna().r, before, "gear and level wait")
    world.Run(15 * 60)
    Equal(Anna().d.l .. "/" .. Anna().d.i, "61/60", "caught up")
    AssertInSync(world)

    -- What another addon could send
    a.ns.Store.Put("M", "Anna Stone/member", nil, { c = "MAGE", l = 60, s = "bear", a = { "onyxia", "nonsense" } },
        world.now + 90 * DAY)
    world.Run(3)
    Equal(Anna().d.s, nil, "spec of another class dropped")
    Equal(table.concat(Anna().d.a, ","), "onyxia", "unknown attunement dropped")
    world.Logout(a)
    table.remove(world.members, 1)
    world.UpdateRoster()
    Equal(Anna(), nil, "left the guild")
end)

Test("attendance counts recent guild raids", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    EnterRaid(world, { a, b }, a)
    Kill(world, { a, b }, 7)
    LeaveRaid(a)
    LeaveRaid(b)
    world.Run(30)
    local function Attendance(name) return table.concat({ b.ns.Members.Attendance(name) }, "/", 1, 2) end
    Equal(Attendance("Anna Stone"), "1/1", "was there")
    Equal(Attendance("Cora Lake"), "0/1", "was not")
    world.now = world.now + 31 * DAY
    Equal(Attendance("Anna Stone"), "0/0", "too long ago")
end)

-- Interface --------------------------------------------------------------------

local function Click(client, text)
    for _, frame in ipairs(client.frames) do
        if frame._text == text and frame._scripts.OnClick and frame:IsVisible() then
            frame._scripts.OnClick(frame, "LeftButton")
            return
        end
    end
    error("no visible button called " .. text, 2)
end

local function Shows(client, text)
    for _, frame in ipairs(client.frames) do
        if frame._text:find(text, 1, true) and frame:IsVisible() then return true end
    end
    return false
end

local function Box(client, hint)
    for _, frame in ipairs(client.frames) do
        if frame.Instructions and frame.Instructions._text:find(hint, 1, true) and frame:IsVisible() then
            return frame
        end
    end
    error("no visible box: " .. hint, 2)
end

local function Choose(client, option)
    for _, frame in ipairs(client.frames) do
        for _, entry in ipairs(frame.options and frame:IsVisible() and frame.options or {}) do
            if entry.name == option then
                -- Open the list and click the row, as a player would.
                frame._scripts.OnClick(frame)
                for _, row in ipairs(client.frames) do
                    if row.item == entry and row:IsVisible() then
                        row._scripts.OnClick(row)
                        assert(not row:IsVisible(), "the list closes")
                        return
                    end
                end
                error("the list has no row for " .. option, 2)
            end
        end
    end
    error("no visible menu with " .. option, 2)
end

Test("the window works from creating a raid to replying to a request", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone", { rank = 1 }), world.Join("Bert Hill", { rank = 3, class = "PRIEST" })
    world.Run(20)
    for _, client in ipairs({ a, b }) do client.env.SlashCmdList.GUILDMANAGER("") end
    world.Run(1)
    assert(Shows(a, "step 1 of 4") and Shows(a, "Messages work"), "setup opens first")
    assert(Shows(a, "1 other member with the addon"), "sync check")
    Learn(a, { { line = ALCHEMY, name = "Alchemy", rank = 300, recipes = { [17627] = true, [17628] = true } },
        { line = HERBALISM, name = "Herbalism", rank = 5, recipes = {} } })
    Click(a, "Next")
    assert(Shows(a, "Level 60, item level 55") and Shows(a, "Upper Blackrock Spire"), "character step")
    Choose(a, "Protection Warrior")
    Choose(a, "Choose...")
    Choose(a, "Fury Warrior")
    Click(a, "Next")
    assert(Shows(a, "Click Open to share") and Shows(a, "No recipes to share"), "professions step")
    Click(a, "Open")
    world.Run(2)
    a.window = nil
    assert(Shows(a, "2 recipes shared"), "read during setup")
    Click(a, "Next")
    assert(Shows(a, "What each rank can do"), "ranks step")
    Click(a, "Previous")
    Click(a, "Next")
    Click(a, "Finish")
    Click(b, "Close setup")
    for _ = 1, 2 do a.env.SlashCmdList.GUILDMANAGER("") end -- close and open
    assert(Shows(a, "No raids planned."), "setup only opens by itself once")

    assert(Shows(b, "Your rank can't create raids") and not Shows(b, "Raid profiles"), "Bert has no permission")
    assert(not Shows(b, "Management"), "only officers see that tab")
    Click(a, "Management")
    assert(Shows(a, "Create raids") and Shows(a, "Sell items"), "permission columns")
    local function Toggle(rank, key, isOn)
        for _, frame in ipairs(a.frames) do
            if frame.rank == rank and frame.boxes and frame:IsVisible() then
                frame.boxes[key]:SetChecked(isOn)
                frame.boxes[key]._scripts.OnClick(frame.boxes[key])
                frame.boxes[key]._scripts.OnEnter(frame.boxes[key])
            end
        end
    end
    Toggle(3, "raid", true)
    Toggle(3, "guild", true)
    Toggle(3, "sell", false)
    world.Run(3)
    Click(b, "Market")
    Click(b, "For sale")
    assert(Shows(b, "Your rank can't post here. Allowed: Guild Master, Officer"), "Bert can't sell")
    assert(not Shows(b, "Sell something"), "no button either")
    Click(b, "Raids")
    Click(a, "Raids")
    world.Run(3)
    assert(not Shows(b, "Your rank can't create raids"), "Bert now has permission")

    Click(a, "New raid")
    local title = Box(a, "Name shown")
    Equal(title:GetText(), "Barrow Deeps", "default title")
    title:SetText("")
    Click(a, "Save raid")
    assert(Shows(a, "Give the raid a name."), "missing title error")
    Choose(a, "Hyjal Summit (20)")
    Choose(a, "Onyxia's Lair (40)")
    Equal(title:GetText(), "Onyxia's Lair", "title follows the raid")
    assert(Shows(a, "Drakefire Amulet|r x1") and Shows(a, "Raid total"), "default items")
    assert(not Shows(a, "Frost Protection"), "items of the previous choice are gone")
    local dateBox, timeBox = Box(a, "30 Dec"), Box(a, "20:00")
    dateBox:SetText("someday")
    assert(Shows(a, "Write the date like"), "unknown date")
    Click(a, "Save raid")
    assert(Shows(a, "Check the date and time."), "not saved")
    dateBox:SetText("tomorrow")
    timeBox:SetText("9")
    assert(Shows(a, "09:00 your time"), "preview")
    timeBox:SetText("9pmm")
    assert(Shows(a, "Write the time like"), "unknown time")
    timeBox:SetText("9pm")
    Click(a, "Pick a day")
    local target = os.date("*t", a.ns.Dates.AddDays(a.ns.Now(), 2))
    if target.month ~= os.date("*t", a.ns.Dates.AddDays(a.ns.Now(), 1)).month then Click(a, ">") end
    for _, frame in ipairs(a.frames) do
        if frame.day and frame.raids and frame:IsVisible() then
            frame._scripts.OnEnter(frame)
            if os.date("*t", frame.day).day == target.day then frame._scripts.OnClick(frame) break end
        end
    end
    Equal(dateBox:GetText(), a.ns.Dates.Text(a.ns.Now() + 2 * DAY), "picked day")
    assert(Shows(a, "21:00 your time") and not Shows(a, ">"), "calendar closed")
    a.hooks.HandleModifiedItemClick("|cffffffff|Hitem:13510::|h[Flask of Titans]|h|r")
    Choose(a, "Warriors")
    Click(a, "Add")
    Choose(a, "Everyone")
    Box(a, "type an item"):SetText("Onyxia Scale Cloak") -- left in the box on purpose
    Click(a, "Save raid")
    world.Run(3)

    assert(Shows(b, "Onyxia"), "Bert sees the raid")
    Click(b, "Calendar")
    for _ = 1, 2 do
        if not Shows(b, "0/40") then Click(b, "Next >") end
    end
    assert(Shows(b, "0/40"), "the raid is in the calendar")
    for _, frame in ipairs(b.frames) do
        if frame.raid and frame.count and frame:IsVisible() then frame._scripts.OnClick(frame) break end
    end
    assert(Shows(b, "Whisper leader"), "clicking a raid opens it")
    Click(a, "Calendar")
    Click(a, "Next >")
    Click(a, "+ Raid")
    assert(Shows(a, "New raid") and Shows(a, "20:00 your time (20:00 server time)"), "form for that day")
    Click(a, "Back")
    assert(Shows(b, "Needs 3 tanks, 10 healers, 27 damage"), "open spots")
    Click(b, "Sign up")
    world.Run(3)
    assert(Shows(a, "Bert Hill"), "Anna sees Bert")
    Click(a, "Standby")
    world.Run(5)
    assert(Shows(a, "Standby (1)"), "standby group")
    assert(Shows(b, "You are standby #1"), "Bert sees his place")
    Click(a, "Confirm")
    world.Run(3)
    assert(Shows(b, "Confirmed"), "Bert sees the confirmation")
    Click(a, "Invite roster")
    Equal(a.invited[1], "Bert Hill", "invited")

    b.itemCounts[16309] = 1
    b.Fire("BAG_UPDATE_DELAYED")
    world.Run(1)
    Click(b, "Required items")
    assert(Shows(b, "You have 1 / 1"), "item count")
    assert(Shows(b, "Bring your own") and Shows(b, "For the whole raid"), "sections")
    assert(Shows(b, "0 of 1 players bring theirs") and Shows(b, "0 of 1 committed"), "nobody committed")
    Click(b, "I'll bring it")
    world.Run(3)
    assert(Shows(b, "1 of 1 players bring theirs") and Shows(b, "Undo"), "Bert brings one")
    assert(Shows(b, "2 items to confirm"), "what's left")
    for _, client in ipairs({ a, b }) do
        for _, frame in ipairs(client.frames) do
            if frame.commit and frame:IsVisible() then frame._scripts.OnEnter(frame) end
        end
    end
    Click(b, "Undo")
    world.Run(3)
    assert(Shows(b, "0 of 1 players bring theirs"), "undone")
    assert(not Shows(b, "Flask of Titans"), "warrior item hidden from a priest")
    assert(Shows(b, "Recommended for"), "class list")
    Choose(b, "Fury Warrior")
    assert(Shows(b, "Flask of Titans"), "warrior item shown for a warrior")
    assert(Shows(b, "Mighty Rage Potion|r x5"), "warrior consumables")
    Choose(b, "Holy Priest")
    assert(Shows(b, "Flask of Distilled Wisdom|r x1"), "priest consumables")
    assert(Shows(b, "Onyxia Scale Cloak"), "typed item was kept")
    Click(b, "Ask guild")
    assert(Shows(b, "New request") and Shows(b, "Guild request, such"), "request form")
    Equal(Box(b, "Optional"):GetText(), "For Onyxia's Lair", "note names the raid")
    Box(b, "type its name"):SetText("Onyxia Scale Cloak")
    Click(b, "Post")
    world.Run(3)
    Click(a, "Required items")
    Click(a, "Ask guild") -- as the raid's leader
    Click(a, "Post")
    world.Run(3)
    assert(Shows(b, "Guild requests (1)") and Shows(b, "Requests (1)"), "counts on the tabs")
    assert(Shows(b, "Requested by Bert Hill") and not Shows(b, "Guild request by"), "one kind per tab")
    assert(Shows(a, "Guild request by Anna Stone"), "guild request")
    Click(a, "Requests (1)")
    local function OpenListing(client, author)
        for _, frame in ipairs(client.frames) do
            local listing = frame.item and frame.item.listing
            if listing and listing.k == "L" and listing.a == author and frame:IsVisible() then
                frame._scripts.OnClick(frame)
                return
            end
        end
        error("no listing by " .. author, 2)
    end
    OpenListing(a, "Bert Hill")
    assert(Shows(a, "Requested by Bert Hill") and not Shows(a, "Pending"), "Anna sees the request")
    Click(a, "I can help")
    world.Run(3)
    assert(Shows(a, "you claimed 2") and Shows(b, "Anna Stone x2"), "both see the claim")
    assert(Shows(a, "Pending") and Shows(b, "Pending"), "pending")
    Click(b, "Release")
    world.Run(3)
    assert(not Shows(a, "Pending") and Shows(a, "I can help"), "released")
    Click(a, "I can help")
    world.Run(3)
    Click(b, "Done")
    world.Run(3)
    assert(Shows(a, "No open requests."), "request done")
    Click(a, "Guild requests (1)")
    Click(a, "Close listing")
    world.Run(3)
    Click(b, "Guild requests")
    assert(Shows(b, "The guild needs nothing right now."), "guild request closed")
    Click(a, "For sale")
    Click(a, "Sell something")
    assert(not Shows(a, "Guild request, such"), "not for sales")
    local form
    for _, frame in ipairs(a.frames) do
        if frame.listingType and frame:IsVisible() then form = frame end
    end
    assert(not form.slot.icon:IsShown() and not form.slot.glow:IsShown(), "empty slot")
    a.cursor = { "item", 13510, "|cffffffff|Hitem:13510::|h[Flask of Titans]|h|r" }
    a.Fire("CURSOR_CHANGED")
    assert(form.slot.glow:IsShown(), "slot lights up while dragging")
    form.slot._scripts.OnReceiveDrag(form.slot)
    a.Fire("CURSOR_CHANGED")
    Equal(form.itemBox:GetItem(), 13510, "item dropped in the slot")
    assert(form.slot.icon:IsShown() and not form.slot.glow:IsShown(), "icon in the slot")
    form.slot._scripts.OnEnter(form.slot)
    form.slot._scripts.OnClick(form.slot, "RightButton")
    assert(not form.slot.icon:IsShown(), "right-click empties it")
    form.slot._scripts.OnEnter(form.slot)
    form.itemBox:SetText("Arcanite Bar")
    form.quantity:SetText("10")
    for index, amount in ipairs({ "12", "50", "" }) do form.price.boxes[index]:SetText(amount) end
    Click(a, "Post")
    world.Run(3)
    Click(b, "For sale (1)")
    assert(Shows(b, "|cffffd70012g|r |cffc7c7cf50s|r each"), "price in the list")
    assert(Shows(b, "|cffffd700125g|r"), "price of all")
    Click(a, "Edit")
    Equal(form.price.boxes[1]:GetText() .. "/" .. form.price.boxes[2]:GetText() .. "/"
        .. form.price.boxes[3]:GetText(), "12/50/", "price when editing")
    Click(a, "Back")
    Click(a, "Close listing")
    Click(a, "Raids")
    Click(a, "Edit")
    Click(a, "Back")
    Click(a, "Cancel raid")
    world.Run(3)
    Click(b, "Raids")
    assert(Shows(b, "No raids planned."), "raid cancelled")
    -- History
    Click(a, "History")
    assert(Shows(a, "No past raids yet."), "empty history")
    EnterRaid(world, { a, b }, a)
    Kill(world, { a, b }, 7)
    Drop(a, 7, 1, EPIC, "Bert")
    LeaveRaid(a)
    LeaveRaid(b)
    world.Run(30)
    Click(b, "History")
    assert(Shows(b, "1 boss, 2 players, 1 drop"), "summary")
    assert(Shows(b, "Item 19001") and Shows(b, "from Boss 7"), "loot")
    assert(not Shows(b, "Add loot") and not Shows(b, "Delete record"), "others can't edit")
    Click(b, "Members")
    assert(Shows(b, "All bosses"), "attendance")
    Click(b, "Bosses")
    assert(Shows(b, "1. Boss 7"), "boss list")
    Box(a, "type an item"):SetText("Old Sword")
    Box(a, "Who got it"):SetText("Anna Stone")
    Click(a, "Add loot")
    world.Run(3)
    Click(b, "Loot")
    assert(Shows(b, "Old Sword"), "loot added by hand")
    Click(a, "Remove")
    world.Run(3)
    assert(not Shows(b, "Item 19001"), "loot removed")
    Click(a, "Delete record")
    world.Run(3)
    assert(Shows(b, "No past raids yet."), "record deleted")
    -- Guild
    Click(b, "Members")
    Click(b, "Professions")
    world.spells = { [17627] = "Flask of Distilled Wisdom", [17628] = "Flask of Supreme Power",
        [20015] = "Enchant Cloak" }
    Learn(a, { { line = ALCHEMY, name = "Alchemy", rank = 300, recipes = { [17627] = true, [17628] = true } },
        { line = HERBALISM, name = "Herbalism", rank = 5, recipes = {} } })
    Learn(b, { { line = 333, name = "Enchanting", rank = 250, recipes = { [20015] = true } },
        { line = HERBALISM, name = "Herbalism", rank = 100, recipes = {} } })
    world.Run(12)
    local groups = b.ns.Professions.Groups("")
    Equal(groups[1].name .. groups[2].name .. groups[3].name, "AlchemyEnchantingHerbalism", "professions by name")
    Equal(groups[3].members[1].record.a, "Bert Hill", "higher skill first")
    Equal(#groups[3].members, 2, "members of one profession")
    assert(Shows(b, "-  Alchemy") and Shows(b, "2 members"), "headings")
    Click(b, "Setup")
    assert(Shows(b, "step 1 of 3"), "setup again")
    Click(b, "Members") -- a tab closes it, back to the same view
    assert(Shows(b, "share your recipes for: Enchanting"), "own reminder")
    OpenWindow(world, a, 1)
    OpenWindow(world, b, 1)
    world.Run(3)
    assert(not Shows(b, "share your recipes for"), "reminder gone")
    assert(Shows(b, "Flask of Supreme Power") and Shows(b, "(2 recipes)"), "first member is selected")
    assert(Shows(b, "Also: Herbalism 5"), "other professions")

    local function ClickRow(client, text, line)
        for _, frame in ipairs(client.frames) do
            local item = frame.item
            if item and frame:IsVisible() and (item.group and item.group.name == text
                or item.entry and item.record.a == text and item.entry.s == line) then
                frame._scripts.OnClick(frame)
                return
            end
        end
        error("no row for " .. text, 2)
    end
    for _, frame in ipairs(b.frames) do
        if frame._text == "Flask of Supreme Power" and frame:IsVisible() then
            frame._parent._scripts.OnEnter(frame._parent)
        end
    end
    ClickRow(b, "Bert Hill", 333)
    assert(Shows(b, "Enchant Cloak") and not Shows(b, "Flask of Supreme Power"), "another member")
    ClickRow(b, "Bert Hill", HERBALISM)
    assert(Shows(b, "Herbalism has no recipes."), "gathering")
    ClickRow(b, "Alchemy")
    assert(Shows(b, "+  Alchemy"), "collapsed")
    local search = Box(b, "Search for a recipe")
    search:SetText("supreme")
    assert(Shows(b, "-  Alchemy") and Shows(b, "1 match"), "search opens headings")
    assert(Shows(b, "Flask of Supreme Power") and not Shows(b, "Flask of Distilled Wisdom"), "matching recipes")
    assert(not Shows(b, "-  Enchanting"), "others are hidden")
    Click(b, "Whisper")
    Equal(b.whispers[#b.whispers], "Anna Stone", "whisper")
    search:SetText("enchanting")
    assert(Shows(b, "-  Enchanting") and Shows(b, "Enchant Cloak"), "search by profession")
    Click(b, "Clear")
    assert(Shows(b, "Herbalism has no recipes."), "own choice is back")
    -- Members
    for _, client in ipairs({ a, b }) do client.Fire("PLAYER_ENTERING_WORLD") end
    world.Run(12)
    Click(b, "Characters")
    assert(Shows(b, "Showing 2. 2 of 2 guild members"), "count")
    assert(Shows(b, "Fury") and Shows(b, "60, item level 55") and Shows(b, "Alchemy 300, Herbalism 5"), "Anna's details")
    assert(Shows(b, "None recorded in the last 30 days"), "attendance")
    Choose(b, "Has: Drakefire Amulet")
    assert(Shows(b, "Showing 1.") and Shows(b, "Set specs") and not Shows(b, "Fury"), "only Bert has the amulet")
    Click(b, "Set specs")
    assert(Shows(b, "step 2 of 3: Your character"), "straight to that step")
    Choose(b, "Holy Priest")
    Click(b, "Members")
    assert(Shows(b, "Holy"), "own spec")
    Choose(b, "Tanks")
    assert(Shows(b, "Nobody matches."), "no tanks")
    Click(b, "Professions")
    ClickRow(b, "Alchemy")
    ClickRow(b, "Anna Stone", ALCHEMY)
    local function CountRequestable()
        world.Run(1)
        local count = 0
        for _, frame in ipairs(b.frames) do
            if frame._text == "+" and frame:IsVisible() then count = count + 1 end
        end
        return count
    end
    Equal(CountRequestable(), 2, "both recipes")
    for bind, expected in pairs({ [1] = 1, [2] = 2, [4] = 1 }) do -- on pickup, on equip, quest item
        b.binds[17628] = bind
        b.ns.Fire("changed")
        Equal(CountRequestable(), expected, "binding " .. bind)
        Equal(Shows(b, "BoP"), expected == 1, "label for binding " .. bind)
    end
    b.binds[17628] = nil
    b.ns.Fire("changed")
    world.Run(1)
    Click(b, "+")
    assert(Shows(b, "New request"), "request form")
    -- The simulated game gives recipes with an even number an item.
    local requested = Box(b, "type its name"):GetText()
    assert(requested:find("^Flask of"), "item filled in")
    Equal(Box(b, "Optional"):GetText(), "Anna Stone can make this", "note names the crafter")
    Click(b, "Post")
    world.Run(3)
    assert(Shows(b, "Requests (1)") and Shows(b, requested), "posted")
    Click(b, "Close listing")
    Click(b, "Members")
    ClickRow(b, "Bert Hill", 333)
    assert(Shows(b, "Enchant Cloak"), "own recipes")
    Click(b, "+")
    Equal(Box(b, "type its name"):GetText(), "Enchant Cloak", "an enchant is requested by name")
    Equal(Box(b, "Optional"):GetText(), "", "no note about ourselves")
    Click(b, "Back")
    Click(a, "Sync now")
    a.env.SlashCmdList.GUILDMANAGER("status")
    a.env.SlashCmdList.GUILDMANAGER("settings")

    for name in pairs(a.missingGlobals) do
        assert(name == "GuildManagerDB" or name == "GuildManagerLogData", "undefined global: " .. name)
    end
    for name in pairs(a.writes) do
        assert(name:match("^GuildManager") or name:match("^SLASH_GUILDMANAGER"), "global written: " .. name)
    end
end)

Test("a dual spec shows in raids", function()
    local world = wow.NewWorld()
    local lead, druid = world.Join("Anna Stone"), world.Join("Bert Hill", { class = "DRUID" })
    world.Run(20)
    druid.specGroups = 1
    druid.env.SlashCmdList.GUILDMANAGER("")
    world.Run(1)
    Click(druid, "Next")
    assert(Shows(druid, "Dual spec isn't unlocked yet."), "locked")
    druid.specGroups = 2
    druid.ns.Fire("changed")
    world.Run(1)
    assert(not Shows(druid, "Dual spec isn't unlocked yet."), "unlocked")
    Click(druid, "Close setup")
    druid.ns.Members.ChooseSpec("s", "bear")
    druid.ns.Members.ChooseSpec("o", "restodru")
    local raid = lead.ns.Raids.Save(nil, { t = "Small raid", s = lead.ns.Now() + DAY, T = 1, H = 1, D = 0, n = "", c = {} })
    lead.ns.Raids.SignUp(raid, "T", "y", "")
    world.Run(3)
    assert(Shows(druid, "Tank is full. Your Restoration spec would get a spot."), "hint")
    druid.ns.Raids.SignUp(raid, "H", "y", "")
    world.Run(3)
    lead.env.SlashCmdList.GUILDMANAGER("")
    Click(lead, "Close setup")
    world.Run(1)
    local switchable = {}
    for _, frame in ipairs(lead.frames) do
        if frame.other and frame:IsVisible() and frame.item.signup then
            if frame.other:IsShown() then table.insert(switchable, frame.item.name) end
            frame._scripts.OnEnter(frame)
        end
    end
    Equal(table.concat(switchable, ","), "Bert Hill", "who can switch roles")
end)

Test("logs and exports work from the window", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone"), world.Join("Bert Hill", { rank = 3 })
    world.Run(20)
    a.ns.db.recordCombatLog = true
    a.ns.Members.Share()
    local raid = PlanRaid(b.ns.Permissions.Can("Bert Hill", "raid") and b or a, "Molten Core")
    world.Run(3)
    b.env.SlashCmdList.GUILDMANAGER("")
    Click(b, "Close setup")
    world.Run(1)
    assert(Shows(b, "Nobody records the log"), "nobody is coming yet")
    a.ns.Raids.SignUp(raid, "D", "y", "")
    world.Run(3)
    assert(Shows(b, "Log: Anna Stone"), "known before the raid")

    EnterRaid(world, { a, b }, a)
    Kill(world, { a }, 1)
    LeaveRaid(a)
    LeaveRaid(b)
    world.Run(30)
    a.env.SlashCmdList.GUILDMANAGER("")
    Click(a, "Close setup")
    world.Run(1)
    for _, client in ipairs({ a, b }) do Click(client, "History") end
    world.Run(1)
    assert(not Shows(b, "Add log link") and not Shows(b, "Copy log link"), "rank without permission")
    a.typed = "https://example.com/reports/abc"
    Click(a, "Add log link")
    assert(not Shows(a, "Copy log link"), "another site")
    a.typed = "https://www.warcraftlogs.com/reports/abc"
    Click(a, "Add log link")
    world.Run(3)
    Click(b, "Copy log link")
    assert(Shows(b, "https://www.warcraftlogs.com/reports/abc"), "link to copy")
    Click(b, "Export")
    assert(Shows(b, "Player,Main,Class"), "table to copy")
    a.typed = "none"
    Click(a, "Change log link")
    world.Run(3)
    assert(Shows(a, "Add log link") and not Shows(b, "Copy log link"), "removed")
    assert(Shows(a, "Stats") and not Shows(b, "Stats"), "only for those who have some")
    Click(a, "Stats")
    world.Run(1)
    assert(Shows(a, "1 kill in") and Shows(a, "Raids"), "the raid's own stats")
end)

Test("the window warns about lockouts and shows the reset", function()
    local world = wow.NewWorld()
    local lead, b = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    b.saved = { { map = 2981, id = 7, ends = wow.RESET, killed = 8 } }
    b.Fire("PLAYER_ENTERING_WORLD")
    local raid = lead.ns.Raids.Save(nil, { t = "Hyjal", s = wow.RESET - DAY, pf = "hyjal", T = 0, H = 0, D = 9, n = "", c = {} })
    world.Run(20)
    for _, client in ipairs({ lead, b }) do
        client.env.SlashCmdList.GUILDMANAGER("")
        Click(client, "Close setup")
    end
    world.Run(1)
    assert(Shows(b, "Saved to Hyjal Summit until"), "told before signing up")
    local confirm, question = b.env.StaticPopup_ShowCustomGenericConfirmation, nil
    b.api.StaticPopup_ShowCustomGenericConfirmation = function(data) question = data end
    Click(b, "Sign up")
    assert(question.text_arg1:find("Answer anyway?", 1, true), "asked")
    Equal(b.ns.Raids.MySignup(raid), nil, "not signed up yet")
    b.api.StaticPopup_ShowCustomGenericConfirmation = confirm
    question.callback()
    world.Run(3)
    assert(Shows(lead, "! marks 1 to check") and Shows(lead, "|cffff8040!|r Bert Hill"), "the leader sees it")
    Click(b, "Calendar")
    if not Shows(b, "Reset ") then Click(b, "Next >") end
    assert(Shows(b, "Reset " .. os.date("%H:%M", wow.RESET)), "reset in the calendar")
end)

Test("alts are shown with their main", function()
    local world = wow.NewWorld()
    local bert, anna = world.Join("Bert Hill"), world.Join("Anna Stone")
    world.SetRank("Cora Lake", 3)
    world.SetRank("Dean Moor", 3)
    world.Run(20)
    anna.env.SlashCmdList.GUILDMANAGER("")
    Click(anna, "Next")
    assert(Shows(anna, "Not linked."), "opt in")
    Box(anna, "Name of your main"):SetText("Nobody")
    Click(anna, "Save")
    assert(Shows(anna, "Nobody in the guild is called Nobody."), "unknown name")
    Equal(anna.ns.Members.OwnMain(), nil, "nothing saved")
    Box(anna, "Name of your main"):SetText("anna stone")
    Click(anna, "Save")
    assert(Shows(anna, "This is your main."), "any case")
    anna.Fire("PLAYER_ENTERING_WORLD")
    world.Run(12)

    -- The same account, on another character
    local annas = PlanRaid(anna, "Onyxia's Lair")
    local listing = anna.ns.Market.Save(nil, { ty = "w", it = { n = "Copper Ore", q = 2 }, pr = 0, n = "" })
    world.Run(3)
    local saved = world.Logout(anna)
    local cora = world.Join("Cora Lake", { db = saved, rank = 3 })
    cora.Fire("PLAYER_ENTERING_WORLD")
    bert.Fire("PLAYER_ENTERING_WORLD")
    world.Run(60)
    local Members = bert.ns.Members
    Equal(Members.MainOf("Cora Lake"), "Anna Stone", "linked by itself")
    Equal(Members.OnlineAs("Anna Stone"), "Cora Lake", "online on the alt")
    Equal(#Members.People(), 2, "players")
    Equal(#Members.List("all", "anna"), 2, "searching for the main finds the alt")
    Equal(bert.ns.Permissions.Can("Cora Lake", "raid"), false, "an alt keeps its own rank")

    bert.env.SlashCmdList.GUILDMANAGER("")
    Click(bert, "Close setup")
    world.Run(1)
    Click(bert, "Members")
    assert(Shows(bert, "On alt") and not Shows(bert, "Cora Lake |cff888888(alt)|r"), "one row per player")
    Click(bert, "+")
    assert(Shows(bert, "Cora Lake |cff888888(alt)|r"), "opened")
    Click(bert, "-")
    assert(Shows(bert, "Online as Cora Lake"), "Anna's details")
    Click(bert, "Whisper")
    Equal(bert.whispers[#bert.whispers], "Cora Lake", "whisper goes to the character they are on")
    local search = Box(bert, "Search for a member")
    search:SetText("cora")
    assert(Shows(bert, "Showing 1.") and Shows(bert, "Alt of"), "found by the alt's name")

    -- Whispers about a raid or listing follow its author to the alt
    local function Open(id)
        for _, frame in ipairs(bert.frames) do
            local item = frame.item
            if item and (item.listing or item).id == id and frame:IsVisible() then return frame._scripts.OnClick(frame) end
        end
        error("no row for " .. id, 2)
    end
    bert.whispers = {}
    Click(bert, "Raids")
    Open(annas.id)
    Click(bert, "Whisper leader")
    Click(bert, "Market")
    Open(listing.id)
    Click(bert, "Whisper")
    Equal(table.concat(bert.whispers, ", "), "Cora Lake, Cora Lake", "raid leader and listing")

    -- Two characters in one raid
    local raid = PlanRaid(bert, "Molten Core")
    world.Run(3)
    cora.ns.Raids.SignUp(raid, "D", "y", "")
    world.Run(3)
    saved = world.Logout(cora)
    anna = world.Join("Anna Stone", { db = saved })
    world.Run(30)
    anna.env.SlashCmdList.GUILDMANAGER("")
    anna.ns.Raids.Cancel(annas.id)
    world.Run(1)
    Click(anna, "Raids")
    assert(Shows(anna, "Also signed up: Cora Lake."), "told before signing up twice")
    anna.ns.Raids.SignUp(raid, "H", "m", "")
    world.Run(3)
    for _, entry in ipairs(bert.ns.Raids.Roster(raid)) do
        Equal(entry.others[1], entry.name == "Anna Stone" and "Cora Lake" or "Anna Stone", "the other character")
    end
    Click(bert, "Raids")
    assert(Shows(bert, "! marks 2"), "the leader is told")
    anna.ns.Raids.SignUp(raid, "H", "n", "")
    world.Run(3)
    Equal(bert.ns.Raids.Roster(raid)[1].others, nil, "only one is coming")

    -- Another main: until the old alt logs in, it still points at the old main
    anna.ns.Members.ChooseMain("Bert Hill")
    world.Run(3)
    Equal(Members.MainOf("Cora Lake"), "Bert Hill", "through the old main")
    bert.ns.Members.ChooseMain("Cora Lake")
    world.Run(3)
    for _, name in ipairs({ "Anna Stone", "Bert Hill", "Cora Lake" }) do
        Equal(Members.MainOf(name) .. anna.ns.Members.MainOf(name), "Anna StoneAnna Stone", "a circle, same for all")
    end
    anna.ns.Members.ChooseMain("")
    world.Run(3)
    Equal(Members.MainOf("Anna Stone"), "Anna Stone", "unlinked")
    AssertInSync(world)
end)

Test("items chosen before signing up are sent with it", function()
    local world = wow.NewWorld()
    local lead, b = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    local bot = { i = 18232, n = "Repair Bot", q = 5, f = "RAID" }
    local raid = lead.ns.Raids.Save(nil, { t = "Raid", s = lead.ns.Now() + DAY, T = 0, H = 0, D = 1, n = "", c = { bot } })
    world.Run(3)
    b.env.SlashCmdList.GUILDMANAGER("")
    Click(b, "Close setup")
    world.Run(1)
    Click(b, "Required items")
    assert(Shows(b, "Your choices are sent when you sign up."), "hint")
    b.typed = "nonsense"
    Click(b, "I'll bring it")
    assert(not Shows(b, "you bring"), "not a number")
    b.typed = "3"
    Click(b, "I'll bring it")
    assert(Shows(b, "0 of 5 committed|r, you bring 3"), "chosen, not sent")
    Equal(b.ns.Raids.MySignup(raid), nil, "still not signed up")
    Click(b, "Sign up")
    world.Run(3)
    assert(Shows(b, "3 of 5 committed|r, you bring 3"), "sent")
    Equal(lead.ns.Raids.Commitments(lead.ns.Raids.Roster(raid), bot).done, 3, "the leader sees it")
end)

Test("raid profiles are edited in the window", function()
    local world = wow.NewWorld()
    local a, officer = world.Join("Anna Stone", { rank = 1 }), world.Join("Omar Officer", { rank = 2 })
    world.Run(20)
    for _, client in ipairs({ a, officer }) do
        client.env.SlashCmdList.GUILDMANAGER("")
        Click(client, "Close setup")
    end
    world.Run(1)
    Click(officer, "Management")
    assert(Shows(officer, "Only the guild master can change this."), "officers look")
    world.SetRank("Omar Officer", 3)
    world.UpdateRoster()
    world.Run(1)
    assert(not Shows(officer, "Management") and Shows(officer, "No raids planned."), "demoted while looking")

    Click(a, "Raid profiles")
    assert(Shows(a, "The addon's default list.") and Shows(a, "Greater Frost Protection Potion"), "defaults")
    Click(a, "Remove")
    assert(Shows(a, "Not saved yet.") and not Shows(a, "Greater Frost Protection Potion"), "removed")
    Choose(a, "Raid total")
    Box(a, "type an item"):SetText("Big Feast")
    Click(a, "Add")
    Choose(a, "Recommended items")
    Choose(a, "Fury Warrior")
    assert(Shows(a, "Mighty Rage Potion") and not Shows(a, "Raid total"), "spec list")
    Box(a, "type an item"):SetText("Lucky Charm") -- not added on purpose
    officer.ns.Permissions.Can = function() return true end
    officer.ns.RaidProfiles.Save("barrow", { s = {} })
    world.SetRank("Omar Officer", 2)
    world.UpdateRoster()
    world.Run(3)
    Click(a, "Save profiles")
    assert(Shows(a, "Someone else just changed Barrow Deeps."), "conflict")
    Click(a, "Save profiles")
    world.Run(3)
    Click(a, "New raid")
    assert(Shows(a, "Big Feast x1  |cff888888Raid total"), "new raids start with it")
    assert(not Shows(a, "Greater Frost Protection Potion"), "and without what was removed")
    Click(a, "Save raid")
    world.Run(3)
    Click(officer, "Required items")
    Choose(officer, "Fury Warrior")
    assert(Shows(officer, "Lucky Charm"), "recommended for everyone in the guild")
    Click(a, "Raid profiles")
    Choose(a, "Required items")
    assert(Shows(a, "Changed by your guild.  Last saved by Anna Stone"), "status")
    Click(a, "Use default list")
    assert(Shows(a, "Greater Frost Protection Potion"), "default again")
    Click(a, "Back")
    Click(a, "Edit")
    local before = a.ns.Raids.List()[1].d.s
    Click(a, "Save raid")
    Equal(a.ns.Raids.List()[1].d.s, before, "editing without touching the time keeps it")
end)

Test("the logging view records and shows boss fights", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone")
    world.Run(20)
    a.env.SlashCmdList.GUILDMANAGER("")
    Click(a, "Close setup")
    world.Run(1)
    Click(a, "Logging")
    assert(Shows(a, "The combat log is off.") and Shows(a, "No fights yet."), "empty")
    Click(a, "Start recording")
    world.Run(1)
    Equal(a.logging, true, "started")
    assert(Shows(a, "Runs until you stop it") and Shows(a, "needs the game's Advanced"), "status")
    Click(a, "Turn on")
    world.Run(1)
    Equal(a.cvars.advancedCombatLogging, "1", "option")
    assert(not Shows(a, "Turn on"), "nothing to fix")
    a.cvars.damageMeterEnabled = "0"
    a.ns.Fire("changed")
    world.Run(1)
    assert(Shows(a, "damage meter, which is off"), "meter off")
    Click(a, "Turn on")
    Click(a, "Stop recording")
    world.Run(1)
    Equal(a.logging, false, "stopped")
    a.env.SlashCmdList.GUILDMANAGER("log")
    Equal(a.logging, true, "by command")
    for _, frame in ipairs(a.frames) do
        if frame._kind == "CheckButton" and frame:IsVisible() and not frame._checked then
            frame._checked = true
            frame._scripts.OnClick(frame)
        end
    end
    Equal(a.ns.db.recordCombatLog and a.ns.db.recordDungeonLog, true, "automatic")

    EnterRaid(world, { a }, a)
    Fight(world, a, 7, 100, 1, { [0] = { { "Anna Stone", 50000, { { spellID = 5, totalAmount = 50000 } } } },
        [9] = { { "Anna Stone", 0 } } })
    a.inCombat = false
    world.Run(10)
    Trash(world, a, 20, { [0] = { { "Anna Stone", 10000 } } })
    a.inCombat = false
    world.Run(20)
    local function ClickRow(isRow)
        for _, frame in ipairs(a.frames) do
            if frame.item and frame.item.run and frame:IsVisible() and isRow(frame.item) then
                return frame._scripts.OnClick(frame)
            end
        end
        error("no such row", 2)
    end
    local function IsRun(item) return not item.fight end
    assert(Shows(a, "1 kill in 2:00, 500 damage per second, 1 death") and Shows(a, "Trash"), "whole run")
    ClickRow(IsRun)
    world.Run(1)
    assert(not Shows(a, "Trash") and Shows(a, "+  Barrow Deeps"), "closed")
    ClickRow(IsRun)
    world.Run(1)
    assert(Shows(a, "-  Barrow Deeps"), "opened")
    ClickRow(function(item) return item.fight and item.fight.tr end)
    world.Run(1)
    assert(Shows(a, "All trash in 0:20"), "trash")
    Choose(a, "Dungeons, 5 players")
    world.Run(1)
    assert(Shows(a, "No fights yet."), "no dungeons")
    Click(a, "Raids")
    world.Run(1)
    Click(a, "Raid logs")
    world.Run(1)
    ClickRow(function(item) return item.fight and item.fight.e == 7 end)
    world.Run(1)
    assert(Shows(a, "Boss 7") and Shows(a, "1:40") and Shows(a, "500 damage per second, 1 death"), "fight")
    assert(Shows(a, "50.0K") and Shows(a, "100%"), "row")
    for _, frame in ipairs(a.frames) do
        if frame.cells and frame.item and frame:IsVisible() then frame._scripts.OnEnter(frame) end
    end
    Choose(a, "Deaths")
    assert(Shows(a, "Deaths") and not Shows(a, "Per second"), "another list")
    Choose(a, "Dispels")
    assert(Shows(a, "Nobody in this fight."), "none")
    Click(a, "Export")
    Click(a, "Delete")
    world.Run(1)
    assert(Shows(a, "0 kills in 0:20") and Shows(a, "Trash"), "one deleted")
    Click(a, "Delete")
    world.Run(1)
    assert(Shows(a, "No fights yet."), "run deleted")
    LeaveRaid(a)
end)

Test("own stats are kept in the open world, if chosen", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    local Fights = a.ns.Fights
    local function Solo(seconds)
        Trash(world, a, seconds, {
            [0] = { { "Anna Stone", 3000, { { spellID = 5, totalAmount = 3000 } } }, { "Bert Hill", 9000 } },
            [7] = { { "Anna Stone", 400 } }, [9] = { { "Anna Stone", 0, at = 8 }, { "Bert Hill", 0 } },
            [10] = { { nil, 2000, enemy = "Wolf" }, { nil, 1000, enemy = "Rat" } },
        })
        a.inCombat = false
        a.Fire("PLAYER_REGEN_ENABLED")
        world.Run(15)
    end
    Solo(10)
    Equal(#Fights.List(), 0, "off at first")
    a.ns.SetSetting("recordWorldFights", true)
    Solo(10)
    Solo(20)
    local list = Fights.List()
    Equal(#list .. list[1].n .. list[1].l, "2Wolf and 1 more20", "each fight on its own")
    Equal(#list[1].p .. list[1].p[1].n .. list[1].p[1].d, "1Anna Stone3000", "only the player")
    Equal(Fights.Spells(list[1].p[1], "d")[1].id, 5, "with spells")
    Equal(#list[1].y .. list[1].y[1].t, "18", "and deaths")

    -- A fight outside in the middle of a dungeon doesn't split it, nor the other way round.
    EnterDungeon(world, { a, b })
    Solo(10)
    LeaveRaid(a)
    Solo(10)
    EnterDungeon(world, { a, b })
    Solo(10)
    Equal(#Fights.Runs("dungeon") .. #Fights.Runs("world") .. #Fights.Runs("raid"), "110", "one run of each")
    Equal(#Fights.Runs("dungeon")[1].fights[1].p, 2, "the whole group in dungeons")
    Equal(#Fights.Runs("world")[1].fights, 3, "fights outside")
    a.raid.kind = "pvp"
    Solo(10)
    Equal(#Fights.Runs("world")[1].fights, 3, "no battlegrounds")
    LeaveRaid(a)
    Fights.StartNewRun()
    Solo(10)
    Equal(#Fights.Runs("world"), 2, "a new run")

    a.env.SlashCmdList.GUILDMANAGER("")
    Click(a, "Close setup")
    Click(a, "Logging")
    Choose(a, "Open world")
    world.Run(1)
    assert(Shows(a, "1 fight in 0:10, 300 damage per second, 1 death"), "whole run")
    assert(Shows(a, "Wolf and 1 more") and not Shows(a, "Wipe") and not Shows(a, "kill"), "no kills or wipes")
    for _ = 1, 160 do Solo(5) end
    Equal(#Fights.Runs("dungeon"), 1, "dungeons keep their own room")
    Equal(#Fights.List(), 151, "limit")
end)

Test("a small window controls the recording", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone")
    world.Run(20)
    local CombatLog, Fights = a.ns.CombatLog, a.ns.Fights
    a.ns.SetSetting("recordCombatLog", true)
    assert(not Shows(a, "Not recording"), "closed at first")
    EnterRaid(world, { a }, a)
    assert(Shows(a, "Recording") and Shows(a, "Pause"), "opens by itself")
    Click(a, "Pause")
    Equal(a.logging, false, "paused")
    assert(Shows(a, "Paused") and Shows(a, "Resume"), "shows it")
    LeaveRaid(a)
    world.Run(30)
    EnterRaid(world, { a }, a)
    Equal(a.logging, false, "stays paused after running back")
    Click(a, "Resume")
    Equal(a.logging, true, "resumed")
    Equal(CombatLog.StopsAfter(), "raid", "still stops itself")

    Fight(world, a, 7, 50, 0, {})
    a.inCombat = false
    world.Run(10)
    a.logCalls = 1
    Click(a, "New")
    Equal(a.logging, false, "off for a moment")
    assert(Shows(a, "Recording"), "but not stopped")
    a.logCalls = nil
    world.Run(12)
    Equal(a.logging, true, "on again")
    Equal(CombatLog.StopsAfter(), "raid", "nothing else changed")
    Fight(world, a, 7, 50, 0, {})
    a.inCombat = false
    world.Run(10)
    Equal(#Fights.Runs("all"), 2, "a new run")
    a.logCalls = 1
    Click(a, "New")
    a.logCalls = nil
    Click(a, "Stop")
    world.Run(12)
    Equal(a.logging, false, "stopping wins")
    assert(Shows(a, "Not recording") and Shows(a, "Start"), "stays to start again")
    Click(a, "Start")
    Equal(a.logging, true, "started")
    a.logCalls = 0
    Click(a, "Pause")
    Equal(CombatLog.State(), "on", "refused by the game")
    a.logCalls = nil
    Click(a, "Pause")
    LeaveRaid(a)
    world.Run(400)
    Equal(CombatLog.State(), "off", "a pause ends after leaving")
    a.Fire("PLAYER_ENTERING_WORLD")
    assert(not Shows(a, "Not recording"), "gone after a loading screen")

    a.env.LoggingCombat(true) -- /combatlog
    world.Run(12)
    assert(Shows(a, "Recording"), "opens for /combatlog")
    a.env.SlashCmdList.GUILDMANAGER("controls")
    assert(not Shows(a, "Recording"), "hidden")
    Equal(a.logging, true, "still recording")
    a.ns.Fire("changed")
    assert(not Shows(a, "Recording"), "stays hidden")
    a.ns.SetSetting("showLogControls", false)
    CombatLog.SetRecording(false)
    CombatLog.SetRecording(true)
    assert(not Shows(a, "Recording"), "turned off")
end)

Test("dungeons with more than 5 players are listed apart", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone")
    world.Run(20)
    EnterDungeon(world, { a })
    local Fights, members = a.ns.Fights, a.raid.members
    local function Pull(isBoss, size)
        for index = 2, 10 do
            members[index] = index <= size and { name = "Member " .. string.char(64 + index), class = "MAGE" } or nil
        end
        if isBoss then
            Fight(world, a, 21, 30, 0, { [0] = { { "Anna Stone", 6000 } } })
        else
            Trash(world, a, 10, { [0] = { { "Anna Stone", 500 } } })
        end
        a.inCombat = false
        a.Fire("PLAYER_REGEN_ENABLED")
        world.Run(15)
    end
    local function Kinds() return #Fights.Runs("dungeon") .. #Fights.Runs("large") .. #Fights.Runs("raid") .. " " .. Fights.Runs("all")[1].size end
    Pull(false, 4)
    Pull(true, 5)
    Equal(Kinds(), "100 5", "a dungeon")
    Pull(false, 10) -- the rest arrive
    Equal(Kinds(), "010 10", "a large group")
    Pull(true, 3)
    Equal(Kinds(), "010 10", "also when some have left")
    a.ns.ToggleWindow()
    Click(a, "Logging")
    world.Run(1)
    assert(Shows(a, "10 players") and not Shows(a, "Raid of"), "in the list")
    a.raid.kind, a.raid.map, a.raid.name = nil, 900, "Barrow Deeps"
    Pull(true, 10)
    Equal(Kinds(), "011 10", "a raid")
    world.Run(1)
    assert(Shows(a, "Raid of 10"), "marked as one")
    Fights.Remove(Fights.List()[1])

    -- Saved by an older version
    for _, fight in ipairs(a.ns.db.fights) do
        fight.s = nil
        for index = 1, fight.tr and 11 or 5 do fight.p[index] = { n = "Member " .. index, c = "MAGE", d = 1 } end
    end
    Equal(Kinds(), "100 5", "trash also lists players who were replaced")
    for _, fight in ipairs(a.ns.db.fights) do
        for index = 6, 10 do fight.p[index] = { n = "Member " .. index, c = "MAGE", d = 1 } end
    end
    Equal(Kinds(), "010 10", "by the players of a boss fight")
end)

-- A spell in the game's meter, by or against a unit.
local function Spell(id, amount, unit, avoidable, class)
    return { spellID = id, totalAmount = amount, isAvoidable = avoidable or false,
        combatSpellDetails = { unitName = unit, unitClassFilename = class or "" } }
end

local function Hit(event, name, amount, left, at, caster)
    return { event = event, spellName = name, amount = amount, currentHP = left, timestamp = at, sourceName = caster }
end

Test("a hunter's Feign Death isn't a death", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone", { class = "HUNTER" }), world.Join("Bert Hill")
    world.Run(20)
    EnterDungeon(world, { a, b })
    local function Feign()
        for _, isFeigning in ipairs({ true, true, false }) do
            a.isFeigning = isFeigning
            a.Fire("UNIT_FLAGS", "player")
        end
    end
    a.recaps[1] = { Hit("SWING_DAMAGE", nil, 100, 1800, 1000, "Rat") } -- of 2000
    a.recaps[2] = { Hit("SWING_DAMAGE", nil, 100, 900, 1000, "Rat") }
    a.recaps[3] = { Hit("SWING_DAMAGE", nil, 700, 600, 1000, "Rat") }
    -- Returns the recaps of the deaths it kept.
    local function Deaths(feigns, recaps, victim)
        local lines = {}
        for index, recap in ipairs(recaps) do lines[index] = { victim or "Anna Stone", 0, recap = recap, at = index } end
        local id = #a.meter + 1
        a.Fire("ENCOUNTER_START", id, "Boss " .. id, 1, 10)
        for _ = 1, feigns do Feign() end
        Fight(world, a, id, 30, 1, { [0] = { { "Anna Stone", 6000 }, { "Bert Hill", 4000 } }, [9] = lines })
        a.inCombat = false
        a.Fire("PLAYER_REGEN_ENABLED")
        world.Run(15)
        local fight, kept = a.ns.Fights.List()[1], {}
        for index, row in ipairs(a.ns.Fights.Deaths(fight)) do kept[index] = tostring(row.death.t) end
        Equal(a.ns.Fights.Total(fight, "x"), #kept, "deaths counted and listed")
        return table.concat(kept, " ")
    end
    Equal(Deaths(0, { 1, 2, 3 }), "2 3", "plenty of health left")
    Equal(Deaths(1, { 3, 2 }), "1", "seen feigning")
    Equal(Deaths(2, { 3 }), "1", "a deadly hit")
    Equal(Deaths(0, { 0, 2 }), "1 2", "in doubt")
    Equal(Deaths(1, { 0 }), "", "seen, without a recap")
    Equal(Deaths(1, { 1 }, "Bert Hill"), "1", "only hunters feign")
end)

Test("fights keep what hurt the group, damage by target and causes of death", function()
    local world = wow.NewWorld()
    world.spells = { [11] = "Shadow Bolt", [12] = "Void Zone" }
    local a, b = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    local Fights = a.ns.Fights
    EnterDungeon(world, { a, b })
    a.env.ACTION_ENVIRONMENTAL_DAMAGE_FALLING = "Falling"
    a.recaps[1] = { Hit("SPELL_DAMAGE", "Shadow Bolt", 900, 500, 1000.5, "Gandling"),
        Hit("SWING_DAMAGE", nil, 300, 800, 999, "Rat"), }
    for index = 3, 9 do a.recaps[1][index] = Hit("SWING_DAMAGE", nil, 1, 900, 990, "Rat") end
    a.recaps[2] = { Hit("ENVIRONMENTAL_DAMAGE", nil, 5000, 2000, 1010) }
    a.recaps[2][1].environmentalType = "Falling"
    local function Sources()
        return {
            [0] = { { "Anna Stone", 6000 }, { "Bert Hill", 4000 } },
            [4] = { { "Bert Hill", 700, { Spell(20, 700) } } },
            [7] = { { "Anna Stone", 1500, { Spell(11, 1000, "Gandling"), Spell(1, 500, "Rat") } },
                { "Bert Hill", 1500, { Spell(12, 1200, "Gandling", true), Spell(1, 300, "Gandling") } } },
            [8] = { { "Bert Hill", 1200, { Spell(12, 1200, "Gandling", true) } } },
            [9] = { { "Bert Hill", 0, recap = 2, at = 65.4 }, { "Anna Stone", 0, recap = 1, at = 30 }, { "Anna Stone", 0 } },
            [10] = { { nil, 7000, { Spell(5, 4000, "Anna", false, "WARRIOR"), Spell(6, 1000, "Anna", false, "WARRIOR"),
                Spell(5, 2000, "Bert") }, enemy = "Gandling" },
                { nil, 1000, {}, enemy = "Rat" }, { nil, 2000, { Spell(5, 2000, "Bert") }, enemy = "Rat" } },
        }
    end
    local function Rest()
        a.inCombat = false
        a.Fire("PLAYER_REGEN_ENABLED")
        world.Run(15)
    end
    Fight(world, a, 7, 100, 1, Sources())
    Rest()
    local fight = Fights.List()[1]
    Equal(Fights.Total(fight, "a") .. " " .. Fights.Total(fight, "o"), "700 1200", "absorbs and avoidable damage")
    Equal(Fights.Spells(Fights.Table(fight, "o")[1].player, "o")[1].id, 12, "from which ability")
    Equal(fight.p[1].source, nil, "nothing of the game's is kept")

    local rows = Fights.Hurt(fight)
    Equal(rows[1].spell.i .. tostring(rows[1].spell.o) .. rows[1].value .. rows[1].share, "12true12000.4", "worst spell")
    Equal(rows[3].spell.i .. "," .. rows[3].spell.u .. "," .. rows[3].value, "1,,800", "several enemies")
    rows = Fights.Targets(fight)
    Equal(#rows .. rows[1].enemy.n .. rows[1].share .. rows[2].enemy.n .. rows[2].value, "2Gandling0.7Rat3000", "targets")
    Equal(rows[1].enemy.p[1].n .. rows[1].enemy.p[1].a .. rows[1].enemy.p[1].c, "Anna5000WARRIOR", "who hit it")

    local split = Fights.Split(fight, { n = "Bert" })
    Equal(#split .. split[1].enemy .. split[1].amount .. split[2].enemy .. split[2].amount, "2Gandling2000Rat2000", "one player's targets")
    rows = Fights.Deaths(fight)
    Equal(#rows .. rows[1].death.n .. rows[1].death.t, "3Anna Stone30", "first death")
    local hits = rows[1].death.h
    Equal(#hits .. hits[1].n .. hits[1].u .. hits[1].a .. " " .. hits[1].l, "5Shadow BoltGandling900 25", "deadly hit")
    Equal(hits[2].n .. hits[2].b, "Melee1.5", "the one before")
    Equal(rows[2].death.h[1].n .. rows[2].death.t, "Falling65", "no attacker")
    Equal(#rows[3].death.h, 0, "no recap")
    local text = Fights.Export(fight)
    assert(text:find("Gandling,7000", 1, true) and text:find("Void Zone,Gandling,1200,Yes", 1, true), "export")
    assert(text:find("Anna Stone,Boss 7,30,Shadow Bolt,Gandling,900", 1, true), "export of deaths")

    for _ = 1, 5 do
        Trash(world, a, 10, Sources())
        Rest()
    end
    local run = Fights.Runs("all")[1]
    local trash = run.fights[2]
    Equal(#trash.y .. tostring(trash.y[1].t) .. Fights.Total(trash, "x"), "10nil15", "trash keeps some deaths")
    Equal(Fights.Targets(trash)[1].value .. " " .. Fights.Hurt(trash)[1].value, "35000 6000", "trash is added up")
    local whole = Fights.Whole(run)
    Equal(Fights.Targets(whole)[1].value .. " " .. Fights.Hurt(whole)[1].value, "42000 7200", "whole run")
    Equal(#Fights.Deaths(whole) .. whole.y[1].f.n, "13Boss 7", "and its deaths")
    Equal(fight.g[1].a .. " " .. fight.w[1].a, "7000 1200", "adding up changes nothing")

    a.env.SlashCmdList.GUILDMANAGER("")
    Click(a, "Close setup")
    Click(a, "Logging")
    world.Run(1)
    local function Hover()
        for _, frame in ipairs(a.frames) do
            if frame.cells and frame.item and frame:IsVisible() then frame._scripts.OnEnter(frame) end
        end
    end
    Choose(a, "Damage by target")
    assert(Shows(a, "Enemy") and Shows(a, "Gandling") and Shows(a, "42.0K"), "targets")
    Hover()
    Choose(a, "What hurt us")
    assert(Shows(a, "Void Zone") and Shows(a, "Yes"), "spells")
    Hover()
    Choose(a, "Causes of death")
    assert(Shows(a, "Shadow Bolt, Gandling") and Shows(a, "0:30") and Shows(a, "Shows 13 of 18 deaths"), "deaths")
    Hover()
    for _, frame in ipairs(a.frames) do
        if frame.item and frame.item.fight == fight and frame:IsVisible() then
            frame._scripts.OnClick(frame)
            break
        end
    end
    world.Run(1)
    assert(not Shows(a, "of 18 deaths") and Shows(a, "1:05"), "deaths of one fight")
    Hover()
    Choose(a, "Damage by target")
    Hover()
    fight.w, fight.g, fight.y = nil, nil, nil -- saved before these existed
    Choose(a, "Causes of death")
    assert(Shows(a, "saved without causes of death"), "older fight")
    Choose(a, "What hurt us")
    assert(Shows(a, "no spells that hurt"), "older fight's spells")
    Choose(a, "Absorbs")
    assert(Shows(a, "700"), "absorbs")
end)

Test("market listings are grouped by purpose", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone", { rank = 1 }), world.Join("Bert Hill")
    world.Run(20)
    for _, client in ipairs({ a, b }) do
        client.itemClasses[100], client.itemClasses[101] = 2, 7
        client.env.SlashCmdList.GUILDMANAGER("")
    end
    local function Post(name, itemID, purpose)
        world.Run(2)
        return a.ns.Market.Save(nil, { ty = "w", it = { i = itemID, n = name, q = 1 }, pr = 0, n = "", u = purpose })
    end
    Post("Sword", 100) -- as from an older version
    Post("Ore", 101)
    local forRaid = Post("Potion", 13510, "raid")
    Post("Axe", 100)
    Post("Mystery", nil, "later") -- a purpose from a newer version
    Equal(Post("Trinket", nil, "gear|cffff0000").d.u, nil, "nonsense")
    world.Run(3)
    local text = ""
    for _, group in ipairs(b.ns.Market.Groups(b.ns.Market.Board().w, "purpose")) do
        text = text .. group.name .. ":"
        for _, listing in ipairs(group.listings) do text = text .. listing.d.it.n .. ";" end
    end
    Equal(text, "Raid:Potion;Gear:Axe;Sword;Crafting:Ore;Other:Trinket;Mystery;", "groups")
    Equal(#b.ns.Market.Board("crafting").w, 1, "search by purpose")

    b.ns.Market.Claim(b.ns.Store.Get(forRaid.id), 1, "")
    world.Run(3)
    Click(b, "Close setup")
    Click(b, "Market")
    Click(b, "Requests (6)")
    world.Run(1)
    assert(Shows(b, "2 listings") and Shows(b, "1 listing, 1 pending"), "counts")
    assert(Shows(b, "Axe") and Shows(b, "Sword"), "open at first")
    local function ClickGroup(name)
        for _, frame in ipairs(b.frames) do
            if frame.item and frame.item.group and frame.item.group.name == name and frame:IsVisible() then
                frame._scripts.OnEnter(frame)
                frame._scripts.OnClick(frame)
                return
            end
        end
        error("no group " .. name)
    end
    ClickGroup("Gear")
    assert(not Shows(b, "Axe") and Shows(b, "Ore") and Shows(b, "2 listings"), "closed")
    local search = Box(b, "Search for an item or member")
    search:SetText("axe")
    search._scripts.OnTextChanged(search)
    assert(Shows(b, "Axe"), "a search opens it")
    search:SetText("")
    search._scripts.OnTextChanged(search)
    assert(not Shows(b, "Sword"), "closed again")
    ClickGroup("Gear")
    assert(Shows(b, "Axe"), "open again")
    AssertInSync(world)
end)

Test("the market form suggests a purpose until one is chosen", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone", { rank = 1 })
    world.Run(20)
    a.itemClasses[100] = 2
    a.env.SlashCmdList.GUILDMANAGER("")
    Click(a, "Close setup")
    local function Posted(name)
        Click(a, "Post")
        world.Run(1)
        for _, listing in ipairs(a.ns.Store.List("L")) do
            if listing.d.it.n == name then return listing end
        end
    end
    a.ns.OpenRequestForm({ item = { i = 100, n = "Sword", q = 1 } })
    assert(Shows(a, "Gear"), "from the item")
    local sword = Posted("Sword")
    Equal(sword.d.u, "gear", "suggested")
    a.ns.OpenRequestForm({ item = { i = 100, n = "Axe", q = 1 }, purpose = "raid" })
    Equal(Posted("Axe").d.u, "raid", "from a raid")
    a.ns.OpenRequestForm({ item = { i = 100, n = "Bow", q = 1 } })
    Choose(a, "Quest")
    local box = Box(a, "Or type its name")
    box:SetItem(13510, "Flask of Titans")
    Equal(Posted("Flask of Titans").d.u, "quest", "the player's choice stays")
    a.ns.Market.Claim(sword, 1, "")
    a.ns.Market.Save(sword.id, { ty = "w", it = { i = 100, n = "Sword", q = 2 }, pr = 0, n = "", u = "quest" })
    a.ns.Market.Complete(a.ns.Store.Get(sword.id), "Anna Stone")
    Equal(a.ns.Store.Get(sword.id).d.it.q .. a.ns.Store.Get(sword.id).d.u, "1quest", "kept when part is done")
end)

Test("mailed items show as in the mail", function()
    local world = wow.NewWorld()
    local a, b, c = world.Join("Anna Stone"), world.Join("Bert Hill"), world.Join("Cora Lake")
    world.Run(20)
    local function Send(client, to, items, event)
        client.mail = items
        client.hooks.SendMail(to, "Subject", "")
        client.mail = nil
        client.Fire(event or "MAIL_SEND_SUCCESS")
        world.Run(3)
    end
    local function Status(client, id)
        local status, claimed, mailed = client.ns.Market.Status(client.ns.Store.Get(id))
        return status .. claimed .. "/" .. mailed
    end
    local function Told(client, text)
        return table.concat(client.prints, "\n"):find(text, 1, true) ~= nil
    end
    local wanted = a.ns.Market.Save(nil, { ty = "w", it = { i = 13510, n = "Flask", q = 10 }, pr = 0, n = "" }).id
    world.Run(3)
    b.ns.Market.Claim(b.ns.Store.Get(wanted), 6, "")
    world.Run(3)
    c.ns.Market.Claim(c.ns.Store.Get(wanted), 4, "")
    world.Run(3)
    Send(b, "Anna Stone", { { "Flask of Titans", 13510, 2 } }, "MAIL_FAILED")
    Send(b, "Cora Lake", { { "Flask of Titans", 13510, 2 } })
    Send(b, "Anna Stone", { { "Linen Cloth", 2589, 2 } })
    b.Fire("MAIL_SEND_SUCCESS")
    Equal(Status(a, wanted), "pending10/0", "failed, someone else, something else")
    Send(b, "anna stone ", { { "Flask of Titans", 13510, 1 }, { "Linen Cloth", 2589, 9 }, { "Flask of Titans", 13510, 1 } })
    Equal(Status(a, wanted), "pending10/2", "some of it")
    assert(Told(a, "Bert Hill mailed you Flask x2 for your request."), "told")
    -- The rest goes to an alt of hers.
    local Characters = b.ns.Members.Characters
    b.ns.Members.Characters = function(name)
        return name == "Anna Stone" and { "Anna Stone", "Dean Moor" } or Characters(name)
    end
    Send(b, "Dean Moor", { { "Flask of Titans", 13510, 20 } })
    Equal(Status(c, wanted), "pending10/6", "no more than claimed")
    assert(Told(a, "Bert Hill mailed you Flask x4"), "told of the rest")
    a.env.SlashCmdList.GUILDMANAGER("")
    Click(a, "Close setup")
    Click(a, "Market")
    world.Run(1)
    assert(Shows(a, "6 of 10 in mail") and Shows(a, "Bert Hill x6") and Shows(a, ", in the mail"), "in the window")
    Send(c, "Anna Stone", { { "Flask of Titans", 13510, 4 } })
    assert(Shows(a, "In the mail"), "all of it")
    a.ns.Market.Complete(a.ns.Store.Get(wanted), "Bert Hill")
    world.Run(3)
    Equal(Status(b, wanted), "pending4/4", "Bert's part is done")

    local sale = a.ns.Market.Save(nil, { ty = "s", it = { n = "Sword", q = 2 }, pr = 5, n = "" }).id
    world.Run(3)
    b.ns.Market.Claim(b.ns.Store.Get(sale), 1, "")
    world.Run(3)
    Send(b, "Anna Stone", { { "Sword", 100, 1 } }) -- the buyer's mail doesn't count
    Equal(Status(a, sale), "part1/0", "not by the buyer")
    Send(a, "Bert Hill", { { "Sword", 100, 1 } })
    Equal(Status(c, sale), "part1/1", "the seller's does")
    assert(Told(b, "Anna Stone mailed you Sword x1.") and not Told(c, "mailed you Sword"), "only the buyer is told")
    a.ns.Market.Save(sale, { ty = "s", it = { n = "Sword", q = 2 }, pr = 9, n = "" })
    Equal(Status(a, sale), "part1/1", "kept after an edit")
    a.ns.Market.Complete(a.ns.Store.Get(sale), "Bert Hill")
    world.Run(3)
    b.ns.Market.Claim(b.ns.Store.Get(sale), 1, "")
    world.Run(3)
    Equal(Status(a, sale), "pending1/0", "a new claim starts again")
    AssertInSync(world)
end)

Test("the market can group by player and by profession", function()
    local world = wow.NewWorld()
    local a, b, c = world.Join("Anna Stone"), world.Join("Bert Hill"), world.Join("Cora Lake")
    world.spells = { [301] = "Enchant Boots", [200] = "Mail Boots", [202] = "Gold Bar", [204] = "Potion" }
    world.Run(20)
    Learn(a, { { line = 164, name = "Blacksmithing", rank = 300, recipes = { [200] = true } } })
    OpenWindow(world, a, 1)
    Learn(b, { { line = 333, name = "Enchanting", rank = 300, recipes = { [301] = true } },
        { line = 186, name = "Mining", rank = 300, recipes = { [202] = true } } })
    OpenWindow(world, b, 1)
    OpenWindow(world, b, 2)
    Learn(c, { { line = 164, name = "Blacksmithing", rank = 300, recipes = { [200] = true } } })
    OpenWindow(world, c, 1)
    world.Run(20)
    for _, client in ipairs({ a, b, c }) do
        for id, kind in pairs({ [13468] = 9, [12363] = 11, [12360] = 7, [7067] = 10 }) do
            client.itemClasses[id], client.itemTypes[id] = 7, kind
        end
    end
    local function Post(client, name, itemID)
        world.Run(2)
        client.ns.Market.Save(nil, { ty = "w", it = { i = itemID, n = name, q = 1 }, pr = 0, n = "" })
    end
    Post(a, "Mail Boots", 200)
    Post(a, "Gold Bar", 202) -- smelted
    Post(b, "Black Lotus", 13468)
    Post(b, "Arcane Crystal", 12363) -- a gem
    Post(b, "Arcanite Bar", 12360) -- labelled as metal, but not mined
    Post(c, "Elemental Earth", 7067)
    Post(c, "Enchant Boots")
    world.Run(3)
    local function Groups(client, grouping)
        local text = ""
        for _, group in ipairs(client.ns.Market.Groups(client.ns.Market.Board().w, grouping)) do
            text = text .. group.name .. (group.isOwn and "*:" or ":")
            for _, listing in ipairs(group.listings) do text = text .. listing.d.it.n .. ";" end
        end
        return text
    end
    Equal(Groups(a, "craft"), "Blacksmithing*:Mail Boots;Enchanting:Enchant Boots;"
        .. "Gathering:Arcane Crystal;Black Lotus;Gold Bar;No known crafter:Elemental Earth;Arcanite Bar;", "a smith")
    Equal(Groups(b, "craft"), "Enchanting*:Enchant Boots;Gathering*:Arcane Crystal;Black Lotus;Gold Bar;"
        .. "Blacksmithing:Mail Boots;No known crafter:Elemental Earth;Arcanite Bar;", "a miner")
    Equal(Groups(b, "player"), "Bert Hill*:Arcanite Bar;Arcane Crystal;Black Lotus;Anna Stone:Gold Bar;Mail Boots;"
        .. "Cora Lake:Enchant Boots;Elemental Earth;", "own first")
    a.ns.Members.MainOf = function(name) return name == "Cora Lake" and "Bert Hill" or name end
    Equal(Groups(a, "player"), "Anna Stone*:Gold Bar;Mail Boots;Bert Hill:Enchant Boots;Elemental Earth;Arcanite Bar;"
        .. "Arcane Crystal;Black Lotus;", "alts under their main")

    b.env.SlashCmdList.GUILDMANAGER("")
    Click(b, "Close setup")
    Click(b, "Market")
    world.Run(1)
    assert(Shows(b, "Gear") or Shows(b, "Crafting"), "by purpose at first")
    Choose(b, "By profession")
    assert(Shows(b, "Enchanting") and Shows(b, "you have this") and Shows(b, "No known crafter"), "headings")
    assert(Shows(b, "and 1 other can make this") and Shows(b, "You can make this"), "crafters")
    Choose(b, "By player")
    assert(Shows(b, "Yours") and not Shows(b, "can make this"), "players")
    Equal(b.ns.db.marketGrouping, "player", "remembered")
    Learn(c, { { line = 171, name = "Alchemy", rank = 300, recipes = { [204] = true } } })
    OpenWindow(world, c, 1)
    world.Run(20)
    Post(a, "Potion", 204)
    world.Run(3)
    assert(Groups(b, "craft"):find("Alchemy:Potion;", 1, true), "recipes learned later")
end)

Test("quest items can be requested", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.spells = { [22926] = "Cured Rugged Hide" }
    world.Run(20)
    Learn(b, { { line = 165, name = "Leatherworking", rank = 300, recipes = { [22926] = true } } })
    OpenWindow(world, b, 1)
    world.Run(12)
    local function Item(text, have, needed, finished)
        return { text = text, type = "item", numFulfilled = have, numRequired = needed, finished = finished or false }
    end
    a.quests = {
        { title = "Eastern Plaguelands" }, -- a heading of the quest log
        { title = "Anthion's Strange Request", objectives = {
            Item("0/3 Dark Iron Bar", 0, 3), Item("Enchanted Leather: 5/20", 5, 20), Item("1/4 Cured Rugged Hide", 1, 4),
            Item("3/3 Mooncloth", 3, 3, true), Item("0/1 Flask of Titans", 0, 1), Item("", 0, 1),
        } },
        { title = "Kill things", objectives = {
            { text = "0/10 Ghoul slain", type = "monster", numFulfilled = 0, numRequired = 10, finished = false },
        } },
    }
    a.itemCounts[13510] = 1 -- the flask is in the bank
    local quests = a.ns.Quests.List()
    Equal(#quests, 1, "quests that need items")
    local names = {}
    for _, item in ipairs(quests[1].items) do table.insert(names, item.n .. " " .. item.q) end
    Equal(table.concat(names, ","), "Dark Iron Bar 3,Enchanted Leather 15,Cured Rugged Hide 3", "still missing")
    Equal(quests[1].items[3].crafters[1], "Bert Hill", "crafter")
    Equal(quests[1].items[3].i, 22926, "item known through the recipe")
    Equal(quests[1].items[1].i, 11371, "item known by name")
    Equal(a.ns.FindItem("Dark Iron Ore"), 11370, "the ore that recipes use")
    Equal(a.ns.FindItem("Dark Iron"), nil, "part of a name")
    Equal(a.ns.FindItem("13510"), nil, "a number")
    local icon = a.ns.UI.ItemIcon
    a.env.C_Item.GetItemIconByID = function(id) return "icon " .. id end
    Equal(icon({ n = "MOONCLOTH" }), "icon 14342", "icon by name")
    Equal(icon({ n = "Nonsense" }), a.ns.UI.QUESTION_ICON, "unknown name")

    a.env.SlashCmdList.GUILDMANAGER("")
    Click(a, "Close setup")
    world.Run(1)
    Click(a, "Market")
    assert(not Shows(a, "From a quest"), "only for requests")
    Click(a, "Requests")
    Click(a, "From a quest")
    assert(Shows(a, "Anthion's Strange Request") and Shows(a, "You have 5 of 20."), "list")
    assert(Shows(a, "Made by: Bert Hill"), "crafter shown")
    Click(a, "Request")
    Equal(Box(a, "type its name"):GetText(), "Dark Iron Bar", "form filled in")
    Equal(Box(a, "Optional"):GetText(), "For the quest Anthion's Strange Request", "note")
    Click(a, "Post")
    assert(Shows(a, "Items for your quests") and Shows(a, "Requested 3"), "back in the list, marked")
    a.binds[22926] = 1
    a.Fire("QUEST_LOG_UPDATE")
    world.Run(1)
    assert(Shows(a, "BoP") and not Shows(a, "Request all"), "one left, so no button for all")
    a.binds[22926] = nil
    a.Fire("QUEST_LOG_UPDATE")
    world.Run(1)
    Click(a, "Request all")
    world.Run(3)
    Equal(#b.ns.Market.Board().w, 3, "each item once")
    assert(not Shows(a, "Request all"), "nothing left")
    Click(a, "Back")
    a.quests = {}
    Click(a, "From a quest")
    assert(Shows(a, "None of your quests need items"), "empty")
end)

-- The icon that a right-click on a quest or material shows, or nil.
local function RequestIcon(client)
    for _, frame in ipairs(client.frames) do
        if frame.opened and frame.onClick and frame:IsVisible() then return frame end
    end
end

Test("items can be requested from a quest's right-click", function()
    local world = wow.NewWorld()
    local a, c = world.Join("Anna Stone"), world.Join("Cora Lake", { guild = false })
    world.Run(20)
    local function Item(text, needed)
        return { text = text, type = "item", numFulfilled = 0, numRequired = needed, finished = false }
    end
    for _, client in ipairs({ a, c }) do
        client.quests = {
            { title = "Strange Request", objectives = { Item("0/3 Dark Iron Bar", 3), Item("0/2 Mooncloth", 2) } },
            { title = "Other Request", objectives = { Item("0/5 Linen Cloth", 5) } },
            { title = "Kill things", objectives = {
                { text = "0/10 Ghoul slain", type = "monster", numFulfilled = 0, numRequired = 10, finished = false },
            } },
        }
    end
    c.hooks.QuestMapLogTitleButton_CreateContextMenu({ questID = 1 })
    assert(not RequestIcon(c), "no guild")
    a.hooks.QuestMapLogTitleButton_CreateContextMenu({ questID = 3 })
    a.hooks.QuestMapLogTitleButton_CreateContextMenu({})
    a.hooks.OnBlockHeaderClick(nil, { id = 1 }, "LeftButton")
    assert(not RequestIcon(a), "only for quests that need items")
    a.hooks.OnBlockHeaderClick(nil, { id = 1 }, "RightButton")
    assert(RequestIcon(a), "from the tracker")
    a.Fire("GLOBAL_MOUSE_DOWN", "LeftButton")
    assert(not RequestIcon(a), "a click elsewhere")
    a.hooks.QuestMapLogTitleButton_CreateContextMenu({ questID = 2 })
    world.Run(5)
    a.hooks.QuestMapLogTitleButton_CreateContextMenu({ questID = 1 })
    world.Run(5)
    assert(RequestIcon(a), "the earlier one's time doesn't count")
    world.Run(5)
    assert(not RequestIcon(a), "goes away by itself")
    a.hooks.QuestMapLogTitleButton_CreateContextMenu({ questID = 1 })
    local button = RequestIcon(a)
    button._scripts.OnEnter(button)
    button._scripts.OnClick(button)
    world.Run(1)
    assert(not RequestIcon(a) and Shows(a, "Items for a quest"), "the list")
    assert(Shows(a, "Dark Iron Bar") and Shows(a, "Mooncloth") and not Shows(a, "Linen Cloth"), "only that quest")
    Click(a, "Request")
    Click(a, "Post")
    world.Run(1)
    assert(Shows(a, "Items for a quest") and Shows(a, "Requested 3"), "back in the list")
    Equal(a.ns.Store.List("L")[1].d.u, "quest", "purpose")
end)

Test("materials can be requested from the profession window", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone")
    world.Run(20)
    local names = { [14048] = "Bolt of Runecloth", [14341] = "Rune Thread", [7078] = "Essence of Fire" }
    a.env.C_Item.GetItemNameByID = function(id) return names[id] end
    a.env.C_TradeSkillUI.GetRecipeSchematic = function()
        local slots = {}
        for _, reagent in ipairs({ { 14048, 5 }, { 14341, 1 }, { 7078, 2 } }) do
            table.insert(slots, { required = true, quantityRequired = reagent[2], reagents = { { itemID = reagent[1] } } })
        end
        return { icon = 1, outputItemID = 9, reagentSlotSchematics = slots }
    end
    a.itemCounts[14048], a.itemCounts[14341], a.binds[7078] = 2, 8, 1
    local form, slots = a.env.ProfessionsFrame.CraftingPage.SchematicForm, {}
    for index, id in ipairs({ 14048, 14341, 7078 }) do
        slots[index] = { Button = a.NewFrame("Button", form), GetReagentSlotSchematic = function()
            return { reagents = { { itemID = id } } }
        end }
    end
    form.recipeSchematic, form.reagentSlots = { recipeID = 18407, name = "Runecloth Gloves" }, { [1] = slots }
    a.hooks.Init(form)
    local function Press(index, mouseButton)
        slots[index].Button._mouseOver = true
        slots[index].Button._scripts.OnEnter(slots[index].Button)
        a.Fire("GLOBAL_MOUSE_DOWN", mouseButton or "RightButton")
        slots[index].Button._mouseOver = false
        local icon = RequestIcon(a)
        if not icon then return false end
        icon._scripts.OnEnter(icon)
        icon._scripts.OnClick(icon)
        assert(not RequestIcon(a), "gone after a click")
        world.Run(1)
        return true
    end
    assert(not Press(1, "LeftButton"), "only the right button")
    a.Fire("GLOBAL_MOUSE_DOWN", "RightButton")
    assert(not RequestIcon(a), "only on a material")
    slots[1].Button._mouseOver = true
    a.Fire("GLOBAL_MOUSE_DOWN", "RightButton")
    slots[1].Button._mouseOver = false
    assert(RequestIcon(a) and not Shows(a, "New request"), "the icon first")
    a.Fire("GLOBAL_MOUSE_DOWN", "LeftButton")
    assert(not RequestIcon(a), "a click elsewhere")
    Press(1)
    assert(Shows(a, "New request") and Shows(a, "Crafting"), "form")
    Equal(Box(a, "Optional"):GetText(), "To make Runecloth Gloves", "note")
    Click(a, "Post")
    world.Run(1)
    local listing = a.ns.Store.List("L")[1]
    Equal(listing.d.it.n .. listing.d.it.q .. listing.d.u, "Bolt of Runecloth3craft", "what is missing")
    Press(1)
    assert(not Shows(a, "New request") and Shows(a, "Close listing"), "already requested")
    assert(not Press(3), "binds when picked up")
    Press(2)
    Click(a, "Post")
    Equal(#a.ns.Store.List("L"), 2, "one we have enough of")
    a.shift = true
    Press(1)
    assert(Shows(a, "Ingredients for a recipe") and Shows(a, "Runecloth Gloves"), "all materials")
end)

Test("the ingredients of a recipe can be requested", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.spells = { [22926] = "Cured Rugged Hide" }
    world.Run(20)
    Learn(b, { { line = 165, name = "Leatherworking", rank = 300, recipes = { [22926] = true } } })
    OpenWindow(world, b, 1)
    world.Run(12)
    local reagents = { { 8170, 4 }, { 14341, 2 }, { 14342, 1 } }
    local itemNames = { [22926] = "Cured Rugged Hide", [8170] = "Rugged Leather", [14341] = "Rune Thread" }
    a.env.C_TradeSkillUI.GetRecipeSchematic = function(id)
        local slots = {}
        for _, reagent in ipairs(reagents) do
            table.insert(slots, { required = true, quantityRequired = reagent[2], reagents = { { itemID = reagent[1] } } })
        end
        return { icon = 1, outputItemID = id, reagentSlotSchematics = slots }
    end
    a.env.C_Item.GetItemNameByID = function(id) return itemNames[id] end
    a.itemCounts[8170], a.itemCounts[14341] = 3, 2
    a.binds[22926] = 1

    a.env.SlashCmdList.GUILDMANAGER("")
    Click(a, "Close setup")
    world.Run(1)
    Click(a, "Members")
    Click(a, "Professions")
    assert(Shows(a, "BoP") and Shows(a, "Mats"), "also for an item that can't be requested")
    Click(a, "Mats")
    assert(Shows(a, "Ingredients for a recipe") and Shows(a, "Cured Rugged Hide"), "list")
    assert(Shows(a, "Rugged Leather|r x1") and Shows(a, "You have 3 of 4."), "one missing")
    assert(Shows(a, "Have it") and Shows(a, "Loading") and not Shows(a, "Request all"), "only one to request")
    itemNames[14342] = "Mooncloth"
    for _, frame in ipairs(a.frames) do
        if frame._text == "1" and frame._kind == "EditBox" and frame:IsVisible() then frame:SetText("5") end
    end
    assert(Shows(a, "Rugged Leather|r x17") and Shows(a, "Rune Thread|r x8") and Shows(a, "Mooncloth|r x5"), "five times")
    Click(a, "Request")
    Equal(Box(a, "Optional"):GetText(), "To make Cured Rugged Hide", "note")
    Click(a, "Back")
    assert(Shows(a, "Rugged Leather|r x17"), "back in the list, still five times")
    Click(a, "Request")
    Click(a, "Post")
    assert(Shows(a, "Requested 17"), "marked")
    Click(a, "Request all")
    world.Run(3)
    local posted = {}
    for _, listing in ipairs(b.ns.Market.Board().w) do table.insert(posted, listing.d.it.n .. " " .. listing.d.it.q) end
    table.sort(posted)
    Equal(table.concat(posted, ","), "Mooncloth 5,Rugged Leather 17,Rune Thread 8", "Bert sees them")
    Click(a, "From a quest")
    assert(Shows(a, "Items for your quests") and not Shows(a, "Times to craft"), "quests are separate")
    Click(a, "Back")
    Click(a, "Members")
end)

-- What the log viewer's Copy for addon makes, in the test's stand-in for Base64.
local function LogText(json)
    return "GML1:" .. (json:gsub(".", function(char) return ("%02x"):format(char:byte()) end))
end

Test("pasted log data is added to the fight it belongs to, and drawn", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone")
    world.Run(20)
    EnterDungeon(world, { a })
    for _ = 1, 2 do -- two pulls of the same boss
        Fight(world, a, 21, 60, 0, { [0] = { { "Anna Stone", 6000 } } })
        a.inCombat = false
        a.Fire("PLAYER_REGEN_ENABLED")
        world.Run(300)
    end
    local LogData, list = a.ns.LogData, a.ns.Fights.List()
    Equal(#list, 2, "pulls")
    local function Entry(id, at, more)
        return ('{"e":%d,"n":"Boss","at":%d,"l":60,"s":20,"d":[100,0,250],"t":[1,2,3],"h":[0,0,0],"p":[{"n":"Anna |cffStone",'
            .. '"h":"-yA","w":"yyZ","k":"Rage","m":0,"x":[41.5]}],"a":[{"n":"Boss","s":"Fire \\"Nova\\"","t":[5.2,30]}],'
            .. '"u":[{"n":"Boss","b":1,"r":[{"s":"Sunder","f":"Anna","d":1,"p":50,"c":2,"w":[0,15,30,45]}]},'
            .. '{"n":"Anna","r":[{"s":"Shout","f":"self","p":100,"c":1,"w":[0,60]}]}]%s}'):format(id, at, more or "")
    end
    local text = LogText('{"v":1,"f":[' .. Entry(21, list[2].at + 3) .. "," .. Entry(21, list[2].at + 4000) .. ","
        .. Entry(99, list[2].at) .. "]}")
    Equal(table.concat({ LogData.Add(text) }, " "), "1 0 2", "added, known and unmatched")
    Equal(table.concat({ LogData.Add(text:sub(1, 40) .. "\n" .. text:sub(41)) }, " "), "0 1 2", "again, with a line break")
    Equal(list[1].log, nil, "the other pull")
    local log = list[2].log
    Equal(log.p[1].n, "Anna cffStone", "names are cleaned")
    Equal(tostring(LogData.Level(log.p[1].h, 1)) .. LogData.Level(log.p[1].h, 2) .. LogData.Level(log.p[1].h, 3), "nil10", "levels")
    Equal(LogData.Level("Zat", 2) .. " " .. LogData.Level("Zat", 3), "0.52 0.9", "levels between")
    for _, wrong in ipairs({ "", "hello", "GML1:zz", LogText('{"v":2,"f":[]}'), LogText('{"v":1'), LogText("[]") }) do
        Equal(LogData.Add(wrong), nil, "refused: " .. wrong)
    end
    Equal(LogData.Add(LogText('{"v":1,"f":[5,{"e":21,"at":1},{"e":21,"at":1,"l":90000,"s":1}]}')), 0, "nonsense is skipped")

    a.env.SlashCmdList.GUILDMANAGER("")
    a.ns.OpenLogging("all")
    world.Run(1)
    Choose(a, "Timeline: health")
    world.Run(1)
    assert(Shows(a, "Select one of the boss fights"), "a whole run has none")
    local function ClickRow(fight)
        for _, frame in ipairs(a.frames) do
            if frame.item and frame.item.fight == fight and frame:IsVisible() then
                frame._scripts.OnClick(frame)
                world.Run(1)
                return
            end
        end
        error("no row of this fight", 2)
    end
    ClickRow(list[1])
    assert(Shows(a, "Nothing from the combat log was added"), "what to do")
    ClickRow(list[2])
    assert(Shows(a, "with log data") and Shows(a, "Health, lowest first") and Shows(a, "died at 0:41"), "timeline")
    assert(Shows(a, 'Fire "Nova"') and Shows(a, "up to 250 per second") and Shows(a, "0:30"), "abilities and axis")
    -- Every row's tooltip, inside the chart and on its name
    local function PointAtAll()
        local count = 0
        for _, x in ipairs({ 5, 155, 400 }) do
            a.api.GetCursorPosition = function() return x, 5 end
            for _, frame in ipairs(a.frames) do
                if frame.marks and frame:IsVisible() then
                    frame._scripts.OnEnter(frame)
                    frame._scripts.OnUpdate(frame)
                    frame._scripts.OnLeave(frame)
                    count = count + 1
                end
            end
        end
        a.api.GameTooltip:Hide()
        return count
    end
    Equal(PointAtAll(), 21, "rows, three times")
    Choose(a, "Timeline: mana")
    world.Run(1)
    assert(Shows(a, "Mana, rage or energy") and Shows(a, "Rage"), "power")
    Choose(a, "Uptime on enemies")
    world.Run(1)
    assert(Shows(a, "Sunder") and Shows(a, "50%") and Shows(a, "2x") and not Shows(a, "Shout"), "debuffs")
    PointAtAll()
    Choose(a, "Uptime on players")
    world.Run(1)
    assert(Shows(a, "Shout") and Shows(a, "their own") and not Shows(a, "Sunder"), "buffs")
    Choose(a, "Damage")
    world.Run(1)
    assert(not Shows(a, "Shout") and Shows(a, "6000"), "back to a list")

    -- Interrupts
    Choose(a, "Interrupts")
    world.Run(1)
    assert(Shows(a, "stopped by a stun"), "what counts")
    Choose(a, "Missed interrupts")
    world.Run(1)
    assert(Shows(a, "from before missed interrupts"), "log data of an older version")
    local missed = LogText('{"v":1,"f":[' .. Entry(21, list[2].at, ',"m":[{"n":"Anna Stone","s":"Kick","e":"Boss","r":"Parried","t":15.5},5]')
        .. "]}")
    Equal(table.concat({ LogData.Add(missed) }, " "), "1 0 0", "replaces the older data")
    Equal(table.concat({ LogData.Add(text) }, " "), "0 1 2", "which doesn't come back")
    local older = LogText('{"v":1,"f":[' .. Entry(21, list[2].at):gsub('"l":60', '"l":50') .. "]}")
    Equal(table.concat({ LogData.Add(older) }, " "), "0 1 0", "nor if its fight ended with the boss")
    world.Run(1)
    assert(Shows(a, "Kick: Parried") and Shows(a, "0:15") and Shows(a, "no cast to cut off"), "a missed interrupt")
    PointAtAll()
    local whole = a.ns.Fights.Missed(a.ns.Fights.Whole(a.ns.Fights.Runs("all")[1]))
    Equal(#whole .. whole[1].try.c .. whole[1].try.f.n, "1WARRIORBoss 21", "of the whole run")
    Equal(a.ns.Fights.Missed(list[1]), nil, "a fight without log data")

    -- The paste window
    list[2].log = nil
    Click(a, "Add log data")
    Click(a, "Add")
    assert(Shows(a, "Nothing was pasted yet"), "empty")
    local paste
    for _, frame in ipairs(a.frames) do
        if frame._kind == "EditBox" and frame._parent._kind == "ScrollFrame" and frame:IsVisible() then paste = frame end
    end
    local function Paste(pasted)
        for index = 1, #pasted do paste._scripts.OnChar(paste, pasted:sub(index, index)) end
        world.Run(1)
    end
    Paste("x")
    assert(paste:IsVisible(), "typing isn't pasting")
    Paste(("x"):rep(100))
    assert(Shows(a, "isn't text from the log viewer") and paste:IsVisible(), "something else")
    Paste(text)
    assert(list[2].log and not paste:IsVisible(), "added as soon as it's pasted")
    list[2].log = nil
    Click(a, "Add log data")
    paste:SetText(text) -- if the game doesn't tell letter by letter
    Click(a, "Add")
    assert(list[2].log and not paste:IsVisible(), "with the button")
end)

Test("a dropdown's list closes when it should", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone")
    world.Run(20)
    a.env.SlashCmdList.GUILDMANAGER("")
    a.ns.OpenLogging("all")
    world.Run(1)
    local dropdown
    for _, frame in ipairs(a.frames) do
        if frame.options and frame:IsVisible() and frame.options[1].name == "Everything" then dropdown = frame end
    end
    local function Press() dropdown._scripts.OnClick(dropdown) end
    Press()
    assert(Shows(a, "Open world"), "open")
    Press()
    assert(not Shows(a, "Open world"), "a second click closes it")
    Press()
    dropdown._mouseOver = true
    a.Fire("GLOBAL_MOUSE_DOWN", "LeftButton")
    assert(Shows(a, "Open world"), "pressing its own button leaves that to the click")
    dropdown._mouseOver = false
    a.Fire("GLOBAL_MOUSE_DOWN", "LeftButton")
    assert(not Shows(a, "Open world"), "a click elsewhere")
    Choose(a, "Raids")
    Equal(dropdown.value .. dropdown.label:GetText(), "raidRaids", "chosen and shown")
    -- The game's own menus must stay untouched, or it blocks marking and promoting players.
    for _, frame in ipairs(a.frames) do assert(frame._kind ~= "DropdownButton", "the game's dropdown is used") end
end)

Test("the Info tab shows how things stand", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone", { rank = 3 })
    local lone = world.Join("Bert Hill", { guild = false })
    world.Run(20)
    a.env.SlashCmdList.GUILDMANAGER("")
    Click(a, "Info")
    world.Run(1)
    for _, text in ipairs({ "Version 1.2.3", "Anna Stone", "Test Guild, Member", "Not finished", "Requests, Sell items",
        "0 planned raids, 0 market listings", "0 fights, 0 with log data", "Off", "/gman controls" }) do
        assert(Shows(a, text), text)
    end
    assert(not Shows(a, "Create raids"), "not allowed")
    assert(not Shows(a, "Log helper"), "only if there is one")
    lone.env.SlashCmdList.GUILDMANAGER("")
    Click(lone, "Info")
    world.Run(1)
    assert(Shows(lone, "Version 1.2.3") and Shows(lone, "Only the Logging tab works") and not Shows(lone, "You may"), "no guild")
end)

local function Notices(client)
    local count = 0
    for _, text in ipairs(client.prints) do
        if text:find("is out, and you have", 1, true) then count = count + 1 end
    end
    return count
end

Test("an old version hears of a newer one, once", function()
    local world = wow.NewWorld()
    -- Most are old, so the one who happens to answer a login may be too.
    for index = 1, 8 do world.Join("Old Number" .. index, { version = "0.9.0" }) end
    local new = world.Join("Anna Stone", { version = "0.10.0" })
    world.Run(60)
    for index = 1, 8 do Equal(Notices(world.clients[index]), 1, "notice " .. index) end
    Equal(Notices(new), 0, "the newest one")
    for index = 1, 5 do
        local late = world.Join("Late Number" .. index, { version = "0.9.0" })
        world.Run(40)
        Equal(Notices(late), 1, "someone who logs in later")
    end
    local late = world.Join("Bert Hill", { version = "0.9.0" })
    world.Run(40)
    late.env.SlashCmdList.GUILDMANAGER("")
    Click(late, "Info")
    world.Run(1)
    assert(Shows(late, "Version 0.9.0") and Shows(late, "Version 0.10.0 is out"), "on the Info tab")
    Click(late, "Download link")
    local isOffered = false
    for _, frame in ipairs(late.frames) do
        if frame._kind == "EditBox" and frame:GetText() == late.ns.Version.LINK then isOffered = true end
    end
    assert(isOffered, "link to copy")
    local saved = world.Logout(late)
    local again = world.Join("Bert Hill", { version = "0.9.0", db = saved })
    world.Run(40)
    Equal(Notices(again), 0, "not told again")
    Equal(again.ns.Version.Newest(), "0.10.0", "still known")
    world.Logout(again)
    world.Join("Cora Lake", { version = "0.11.0" })
    again = world.Join("Bert Hill", { version = "0.9.0", db = saved })
    world.Run(40)
    Equal(Notices(again), 1, "told of the next one")
end)

Test("a test copy or a nonsense version tells nobody", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone", { version = "1.0.0" })
    local dev = world.Join("Bert Hill", { version = "1.1.0-dev" })
    world.Join("Cora Lake", { version = "newest" })
    world.Run(60)
    Equal(Notices(a), 0, "notices")
    for _, version in ipairs({ 5, {}, "1", "9999.0.0", "2.0.0|cffff0000", "1.0.0", "0.9.9" }) do a.ns.Version.Heard(version) end
    Equal(Notices(a), 0, "nonsense")
    dev.ns.Version.Heard("1.1.0")
    Equal(Notices(dev), 0, "the version being tested")
    dev.ns.Version.Heard("1.1.1")
    Equal(Notices(dev), 1, "a later one")
end)

Test("the log helper's data is read at login", function()
    local world = wow.NewWorld()
    local fight = { e = 21, n = "Boss", z = "Scholomance", at = world.now, l = 60, p = {}, d = true, run = 1 }
    local text = LogText(('{"v":1,"f":[{"e":21,"at":%d,"l":60,"s":60,"d":[5],"t":[],"h":[],"p":[],"a":[],"u":[]}]}'):format(world.now))
    local a = world.Join("Anna Stone", { db = { fights = { fight } }, logData = { text } })
    Equal(fight.log.d[1], 5, "added")
    Equal(a.api.GuildManagerLogData, nil, "not kept twice")
    assert(table.concat(a.prints, "\n"):find("Added timelines and uptimes to 1 boss fight", 1, true), "says so")
    local again = world.Join("Bert Hill", { db = a.api.GuildManagerDB, logData = { text } })
    assert(not table.concat(again.prints, "\n"):find("Added timelines", 1, true), "only once")
end)

Test("someone without a guild gets a message, not an error", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone", { guild = false })
    world.Run(20)
    a.env.SlashCmdList.GUILDMANAGER("")
    world.Run(1)
    assert(Shows(a, "Join a guild"), "message")
    Click(a, "Logging")
    world.Run(1)
    assert(not Shows(a, "Join a guild") and Shows(a, "Start recording"), "logging works without one")
    Equal(world.sent, 0, "messages sent")
end)

local failed = 0
for _, test in ipairs(tests) do
    math.randomseed(12345) -- each test alone, so the order doesn't matter
    local ok, message = pcall(test.fn)
    print((ok and "ok    " or "FAIL  ") .. test.name .. (ok and "" or "\n      " .. tostring(message)))
    if not ok then failed = failed + 1 end
end
print(("%d passed, %d failed"):format(#tests - failed, failed))
if PRINT_METHODS then
    local names = {}
    for name in pairs(wow.usedMethods) do table.insert(names, name) end
    print("METHODS " .. table.concat(names, " "))
end
if failed > 0 then error("tests failed", 0) end
