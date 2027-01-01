# Guild Manager

A World of Warcraft: Forever addon for planning guild raids and trading within the guild.
Data is shared directly between guild members who have the addon.

**Status:** 0.7.0, an early version. It is used in the game, but not yet by a whole guild or in a raid. Sharing between
many members is only tested in simulation. See [First test in game](#first-test-in-game).

## Features

- **Raids:** date and time, spots for tanks, healers and damage, notes, and a live count of
  open spots. Members sign up with a role and a note. The leader confirms and invites.
- **Standby:** when a role is full, further sign-ups wait in line and move up by themselves when
  someone drops out. Players can also offer to stand by only.
- **Calendar:** planned raids a week at a time. Click a raid to open it, or plan one on a day.
- **History:** past guild raids with members, bosses killed and epic loot, recorded
  automatically. Whoever recorded a raid can correct its loot.
- **Times:** you plan in your own time. Everyone sees their own time and the server's.
- **Raid profiles:** choosing Barrow Deeps, Hyjal Summit or Onyxia's Lair fills in the spots
  and required items. Leaders can change everything. Ranks with permission can edit the required
  and recommended items of each raid for the whole guild, with the Raid profiles button.
- **Required items:** what each player should bring (everyone, a role or a class) and what the raid
  needs in total. Players commit to items with their sign-up, and everyone sees what is covered. Plus
  recommended consumables for your spec. You see how many you have, bank included, and can
  ask the guild for what's missing.
- **Lockouts:** you are warned before signing up for a raid your character is saved to, and the leader sees
  it too. The calendar has a blue line at the weekly reset.
- **Logging:** start or stop the game's combat log with one button or /gman log, or record raids, dungeons or both
  automatically. A small Control Panel you can drag opens while recording, to pause, resume, stop or start a new one.
  The Logging tab lists your runs of each, with every boss fight, the trash added up, and the whole run:
  damage, healing, absorbs, damage taken, avoidable damage, deaths, interrupts and dispels per player. For bosses
  also their top spells, and how each compares with the best of their class. The same menu has damage by target, which
  spells hurt the group most, and causes of death with the last hits. It can also keep your own stats in the open world. Raids has a shortcut to its logs. Works without a guild.
- **Combat logs:** each player chooses for themselves whether the game writes its combat log while they raid. Upload the file to [Warcraft Logs](https://www.warcraftlogs.com), then use Add log link under
  Raids > History. Everyone can copy the link there, or export the raid as a table.
- **Management:** the guild master chooses what each rank can do: create raids, edit raid
  profiles, record raids, post guild requests, post requests and sell items. Officers can look but
  not change it; others don't see the tab.
- **Market:** guild requests (such as flasks for a raid), personal requests and items for sale, in a tab each and
  grouped by purpose (such as raid, gear or quest), by player, or by the profession that makes the item. Each is marked as open, partly claimed or pending. Others claim how many they want or can supply,
  first come first served. Claimed items show as in the mail when they are sent. The owner marks a claim as done, or
  releases it.
- **Quest items:** From a quest, in the Requests tab, lists what the quests in your log still need, how
  much you have, and who in the guild can make it. Request one item or all of a quest. Right-clicking a quest in the
  game's quest log or tracker or a material in the profession window shows the addon's icon, which opens the request.
- **Professions** (inside Members): every profession with its members below, and their specialization,
  such as Armorsmith or Goblin Engineer. The + next to a recipe starts a request for it.
  Items that bind when picked up show BoP instead. Mats lists the recipe's ingredients and how many you
  have, for as many crafts as you type in. Request one of them or all. Click a member for their recipes, or search
  for a recipe to see who can make it. Hover over a recipe for its reagents.
- **Members:** level, item level, dual spec, professions, attunements and dungeon keys of each
  member, and how many of the last 30 days' raids they joined. Filter by role, or by who has or
  lacks a key. The roster of a raid shows which other role someone can switch to.
- **Alts:** name your main in Setup and your characters are shown together, with who is online on which.
  A raid marks players who signed up on more than one character.
- **Setup:** a short wizard the first time you open the window. It tests syncing, asks for your
  specs, and opens your professions so their recipes can be shared.

- **Sync:** at login, right after every change, and every few minutes.
- Minimap button (drag to move), settings page and chat messages for new posts.

| Command | Does |
|---|---|
| `/gman` | Open or close the window |
| `/gman log` | Start or stop the combat log |
| `/gman controls` | Show or hide the recording Control Panel |
| `/gman sync` | Check for updates now |
| `/gman status` | Show the sync status |
| `/gman setup` | Run the setup again |
| `/gman settings` | Open the settings |

## Good to know

- **Sync only works between members who are online with the addon.** Any member passes on
  everyone's data, so the author doesn't have to be online.
- **Sync pauses inside dungeons, raids and PvP matches.** The game blocks addon messages
  there. It catches up when you leave.
- Trial accounts can't send addon messages, so they can read but not post.
- The guild master and any rank named Fire-Rabbit can always do everything. Until the guild
  master chooses, the rank directly below them can too, and everyone can post requests and sales.
- If a rank loses a permission, its existing raids or listings are hidden for everyone.
- **Ask guild** on a raid you lead makes a guild request, if your rank can post those.
- Who counts as an officer comes from the game's guild settings. Fire-Rabbit always sees Management.
- If two people edit the same raid profile, the last save counts. If its author loses the
  permission or leaves the guild, the previous version or the default list comes back.
- Only the author can edit or cancel a post.
- The game only lists recipes while a profession window is open, so everyone opens each of their
  professions once. Setup has a button for each. New recipes are added as they are learned.
- Only members with the addon appear under Professions, and drop off after 90 days without playing.
- You choose your specs yourself in Setup. The game doesn't tell addons which spec your talents
  amount to. Everything else in the Members tab is read automatically.
- A key counts if it's in your bags, bank or key ring. Only Onyxia's Lair needs an item per player.
- Only members with the addon appear in the Members tab, and drop off after 90 days without playing.
- Posts belong to a character, not an account, and so do ranks and permissions. Linking alts doesn't
  change that.
- Linking is optional and tells the whole guild which characters are yours. It covers the characters on one
  WoW account, each once you log in to it. Others can't check a link, so don't trust it with anything important.
- Raids disappear 12 hours after they start, and listings after 14 days.
- Lockouts only warn, as someone who is saved can still continue the same run. Raids of type Other aren't
  checked. A second raid by the same leader that week counts as the same run.
- Addons can't send files or open web pages, so logs are uploaded by hand and links are copied.
  Warcraft Logs needs Options > Network > Advanced Combat Logging. The addon tells you if it's off.
- The game keeps adding to one combat log file, also after you stop and start or press New. It writes the last events
  late, so close the game before uploading the file.
- A combat log you started yourself runs until you stop it. Only one person needs to record.
- Timelines, uptimes and missed interrupts need the combat log: open it in the log viewer (see Development), press Copy for addon, and paste
  the text with Add log data in the Logging tab. They are added to boss fights you have stats of, and kept for the
  latest 60.
- Addons can't read the combat log. Stats come from the game's own damage meter (Options > Advanced Options), which
  hides its numbers during combat, so a fight appears a few seconds after it. The last 150 of each kind are kept, on your
  computer only. "Of best" compares within your own records. It isn't a Warcraft Logs percentile.
- Only abilities the game itself marks as avoidable count as avoidable damage. Causes of death are kept for the
  first 10 deaths of each boss fight, and the first 10 to a run's trash.
- The game calls Upper Blackrock Spire a dungeon for 5 players. The Logging tab goes by the group instead, and lists
  dungeons with more than 5 players apart. For recording the combat log automatically, they are dungeons.
- Stats in the open world are off until you turn them on in the Logging tab, and hold only your own numbers. In a
  group there, damage by target still counts everyone who hit the enemy. Battlegrounds aren't recorded.
- A run ends when a boss you already killed is fought again, or after 2 hours without a fight (6 in raids, 1 in the open world). Until
  then, trash of a dungeon you reset and started over counts for the run before.
- A raid is recorded if at least half the group is in the guild, and someone whose rank can
  record raids is there with the addon. It is shared after that person leaves the raid.
- History is shared for 90 days. Members keep what they already received, but someone new only
  gets the last 90 days.

## Install

Download the zip from the [latest release](https://github.com/pinto430/GuildManager/releases/latest) and extract its
`GuildManager` folder into `World of Warcraft\_forever_\Interface\AddOns`, then restart the game.

**To update,** do the same again, replacing the old folder. Your saved data stays. From 0.7.0 on, a chat line tells
you when a guild member has a newer version.

**With WowUp** (optional): install from a URL, and paste `https://github.com/pinto430/GuildManager`.

## Development

```
GuildManager/   the addon; this folder is what the game loads
  Core/         startup, saved data, syncing, dates, chat messages, item names
  Raids/        raids, profiles, calendar, history and lockouts
  Logging/      the combat log, and stats of fights
  Market/       requests, sales and quest items
  Members/      characters, alts and professions
  Management/   what each rank may do
  UI/           the main window, setup, settings and shared controls
tests/          simulated guild with several clients
docs/sync.md    how syncing works, and why
docs/raids.md   where the raid defaults come from, and how to update them
scripts/        link.ps1 links the addon into the game folder
tools/          log-viewer: a web page that reads combat logs; not part of the addon
```

Each folder holds both the data code and the windows (`...Pane.lua`) of its section.

Link once with `powershell -ExecutionPolicy Bypass -File scripts\link.ps1`. After that,
save and type `/reload`. Restart the game if you added files or changed the `.toc`.

```
luacheck GuildManager
lua5.1 tests/run.lua
```

GitHub runs both on every push to `main` and every pull request.

**Log viewer:** open `tools/log-viewer/index.html` in a browser and choose a `WoWCombatLog` file. It is read on your
computer only. Each fight can be seen as totals per player, as a timeline (damage, healing, health, mana and enemy
abilities), or by how long buffs and debuffs were up. It was checked against a log of a dungeon, not yet one of a raid. It splits the file at each start of a recording, and hides players outside your group unless you tick a box. Opening `test.html` runs its tests. Copy for addon makes the text that `Logging/LogData.lua` reads; `export.js` explains it.

**To release:** update the version in the `.toc` and [CHANGELOG.md](CHANGELOG.md), commit,
then push a matching tag such as `v0.1.0`. GitHub builds the zip and creates the release.
Members hear of the new version from whoever installs it first. To try a copy among others before its release, end its
version in `-dev`, such as `0.7.0-dev`: it then tells nobody.

### First test in game

The simulation can't check layout or real game behaviour. With `/console scriptErrors 1` on:

1. Open the window: setup should appear. Check that "Messages work", and that Open reads each
   profession's recipes. Compare a few recipes and the count with the game's own window.
2. Open every tab. Create a raid with a required item, edit it, sign up, cancel it.
3. Shift-click and drag an item into the item box, including a stack.
4. With a second guild member on the addon: check that a new raid appears for both within
   seconds, and that names show as "First Surname".
5. As guild master, turn "Create raids" on and off for a rank under Management, and check
   that a member of that rank gains and loses the New raid button.
6. Log one out, change something on the other, log back in, and wait about 30 seconds.
7. Check that the server time next to a raid matches the game clock set to realm time.
8. Kill a raid boss, roll on an epic, leave, and check Raids > History about 10 seconds later
   (up to 2 minutes if you didn't lead). Check names, winner and boss.
9. Enter a dungeon: `/gman status` should say sync is paused. Leave, and check it catches up.
10. In Setup, choose two specs. Check that level, item level and any keys in the Members tab are right.
