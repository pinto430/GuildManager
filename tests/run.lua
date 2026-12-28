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
    world.byType = {}
    local late = world.Join("Late Comer")
    world.Run(300)
    Equal(#late.ns.Raids.List(), 40, "raids received")
    local needed = 0 -- messages if every record were sent exactly once
    for _, raid in ipairs(late.ns.Raids.List()) do
        needed = needed + #late.api.C_EncodingUtil.EncodeBase64(late.api.C_EncodingUtil.SerializeCBOR(raid)) / 240
    end
    assert(world.byType.D <= needed * 1.5, ("data messages: %d, needed: %d"):format(world.byType.D, needed))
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

Test("rescheduling asks people to answer again; benching frees a spot", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone"), world.Join("Bert Hill")
    world.Run(20)
    local raid = PlanRaid(a, "Molten Core")
    world.Run(3)
    b.ns.Raids.SignUp(raid, "H", "y", "")
    world.Run(3)
    a.ns.Raids.SetPick(raid, "Bert Hill", "b")
    raid = a.ns.Store.Get(raid.id)
    Equal(a.ns.Raids.Slots(raid).H.filled, 0, "benched healer")
    a.ns.Raids.Save(raid.id, { t = "Molten Core", s = raid.d.s + 3600, H = 5 })
    raid = a.ns.Store.Get(raid.id)
    Equal(a.ns.Raids.Roster(raid)[1].outdated, true, "outdated answer")
    Equal(a.ns.Raids.Roster(raid)[1].pick, "b", "pick survives an edit")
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
    local original = Permissions.CanCreateRaids
    Permissions.CanCreateRaids = function() return true end
    PlanRaid(member, "Sneaky")
    Permissions.CanCreateRaids = original
    world.Run(5)
    Equal(#officer.ns.Raids.List(), 1, "raids others see")

    member.ns.Permissions.SetRank(3, true)
    officer.ns.Permissions.SetRank(3, true)
    world.Run(5)
    Equal(Permissions.CanCreateRaids("Mia Member"), false, "only the guild master can change it")

    master.ns.Permissions.SetRank(3, true)
    master.ns.Permissions.SetRank(2, false)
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
        master.ns.Permissions.SetRank(4, false)
        world.Run(5)
        assert(PlanRaid(rabbit, "Allowed"), rankName)
        world.Run(5)
        Equal(#master.ns.Raids.List(), 1, "raids the guild master sees")
        Equal(rabbit.ns.Permissions.CanEdit(), false, "can change permissions")
    end
end)

Test("permission settings reach new members, and a fake copy is ignored", function()
    local world = wow.NewWorld()
    local master, fake = world.Join("Gina Master", { rank = 1 }), world.Join("Fay Fake", { rank = 3 })
    world.Run(20)
    master.ns.Permissions.SetRank(2, false)
    world.Run(5)
    fake.ns.Store.Put("G", "Fay Fake/settings", nil, { cr = { 2, 3 } }, fake.ns.Now() + DAY)
    world.Run(5)
    world.Logout(master)
    local late = world.Join("Lena Late")
    world.Run(60)
    Equal(late.ns.Permissions.CanCreateRaids("Lena Late"), false, "rank 2")
    Equal(late.ns.Permissions.CanCreateRaids("Fay Fake"), false, "rank 3")
    Equal(late.ns.Permissions.CanCreateRaids("Gina Master"), true, "guild master")
end)

Test("every profile and spec is complete", function()
    local world = wow.NewWorld()
    local Profiles = world.Join("Anna Stone").ns.Profiles
    local covered, count = {}, 0
    for _, raid in ipairs(Profiles.RAIDS) do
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

Test("the window works from creating a raid to replying to a request", function()
    local world = wow.NewWorld()
    local a, b = world.Join("Anna Stone", { rank = 1 }), world.Join("Bert Hill", { rank = 3, class = "PRIEST" })
    world.Run(20)
    for _, client in ipairs({ a, b }) do client.env.SlashCmdList.GUILDMANAGER("") end
    world.Run(1)
    assert(Shows(a, "No raids planned."), "empty list text")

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
            if frame._radios and frame._radios[option] and frame:IsVisible() then
                frame._radios[option]()
                return
            end
        end
        error("no visible menu with " .. option, 2)
    end

    assert(Shows(b, "Your rank can't create raids"), "Bert has no permission")
    Click(b, "Permissions")
    assert(Shows(b, "Only the guild master can change this."), "read-only permissions")
    Click(b, "Back")
    Click(a, "Permissions")
    for _, frame in ipairs(a.frames) do
        if frame.rank == 3 then
            frame:SetChecked(true)
            frame._scripts.OnClick(frame)
        end
    end
    Click(a, "Back")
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
    assert(Shows(a, "Drakefire Amulet|r x1"), "default items")
    assert(not Shows(a, "Frost Protection"), "items of the previous choice are gone")
    Click(a, "+1 day")
    Click(a, "+1 h")
    a.hooks.HandleModifiedItemClick("|cffffffff|Hitem:13510::|h[Flask of Titans]|h|r")
    Choose(a, "Warriors")
    Click(a, "Add")
    Choose(a, "Everyone")
    Box(a, "type an item"):SetText("Onyxia Scale Cloak") -- left in the box on purpose
    Click(a, "Save raid")
    world.Run(3)

    assert(Shows(b, "Onyxia"), "Bert sees the raid")
    assert(Shows(b, "Needs 3 tanks, 10 healers, 27 damage"), "open spots")
    Click(b, "Sign up")
    world.Run(3)
    assert(Shows(a, "Bert Hill"), "Anna sees Bert")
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
    assert(not Shows(b, "Flask of Titans"), "warrior item hidden from a priest")
    assert(Shows(b, "Recommended for"), "class list")
    Choose(b, "Fury Warrior")
    assert(Shows(b, "Flask of Titans"), "warrior item shown for a warrior")
    assert(Shows(b, "Mighty Rage Potion|r x5"), "warrior consumables")
    Choose(b, "Holy Priest")
    assert(Shows(b, "Flask of Distilled Wisdom|r x1"), "priest consumables")
    assert(Shows(b, "Onyxia Scale Cloak"), "typed item was kept")
    Click(b, "Ask guild")
    assert(Shows(b, "New request"), "request form")
    Box(b, "type an item"):SetText("Onyxia Scale Cloak")
    Click(b, "Post")
    world.Run(3)
    Click(a, "Requests")
    world.Run(1)
    assert(Shows(a, "Requested by Bert Hill"), "Anna sees the request")
    Click(a, "I can help")
    world.Run(3)
    assert(Shows(b, "Anna Stone x"), "Bert sees the offer")
    Click(b, "Close listing")
    world.Run(3)
    assert(Shows(a, "No open requests."), "request closed")
    Click(a, "For sale")
    Click(a, "Sell something")
    Click(a, "Back")
    Click(a, "Raids")
    Click(a, "Edit")
    Click(a, "Back")
    Click(a, "Cancel raid")
    world.Run(3)
    Click(b, "Raids")
    assert(Shows(b, "No raids planned."), "raid cancelled")
    Click(a, "Sync now")
    a.env.SlashCmdList.GUILDMANAGER("status")
    a.env.SlashCmdList.GUILDMANAGER("settings")

    for name in pairs(a.missingGlobals) do
        assert(name == "GuildManagerDB", "undefined global: " .. name)
    end
    for name in pairs(a.writes) do
        assert(name:match("^GuildManager") or name:match("^SLASH_GUILDMANAGER"), "global written: " .. name)
    end
end)

Test("someone without a guild gets a message, not an error", function()
    local world = wow.NewWorld()
    local a = world.Join("Anna Stone", { guild = false })
    world.Run(20)
    a.env.SlashCmdList.GUILDMANAGER("")
    world.Run(1)
    assert(Shows(a, "Join a guild"), "message")
    Equal(world.sent, 0, "messages sent")
end)

math.randomseed(12345)
local failed = 0
for _, test in ipairs(tests) do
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
