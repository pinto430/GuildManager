# Guild Manager

A World of Warcraft: Forever addon for planning guild raids and trading within the guild.
Data is shared directly between guild members who have the addon.

**Status:** 0.4.0. The sync logic is tested in simulation, but nothing has been tested in
the game yet. See [First test in game](#first-test-in-game).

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
  and required items. Leaders can change everything.
- **Required items:** what the leader requires (from everyone, a role or a class), plus
  recommended consumables for your spec. You see how many you have, bank included, and can
  ask the guild for what's missing.
- **Permissions:** the guild master chooses which ranks can create raids.
- **Market:** guild requests (such as flasks for a raid), personal requests and items for sale, in a tab each and
  marked as open, partly claimed or pending. Others claim how many they want or can supply,
  first come first served. The owner marks a claim as done, or releases it.
- **Professions:** every profession with its members below. Click a member for their recipes, or search
  for a recipe to see who can make it. Hover over a recipe for its reagents.
- **Setup:** a short wizard the first time you open the window. It tests syncing and opens your
  professions so their recipes can be shared.
- **Sync:** at login, right after every change, and every few minutes.
- Minimap button (drag to move), settings page and chat messages for new posts.

| Command | Does |
|---|---|
| `/gman` | Open or close the window |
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
- The guild master and any rank named Fire-Rabbit can always create raids. Until the guild
  master chooses others, so can the rank directly below them.
- If a rank loses permission, its existing raids are hidden for everyone.
- Guild requests come from ranks that can create raids. **Ask guild** on a raid you lead makes one.
- Only the author can edit or cancel a post.
- The game only lists recipes while a profession window is open, so everyone opens each of their
  professions once. Setup has a button for each. New recipes are added as they are learned.
- Only members with the addon appear in the Professions tab, and drop off after 90 days without playing.
- Posts belong to a character, not an account.
- Raids disappear 12 hours after they start, and listings after 14 days.
- A raid is recorded if at least half the group is in the guild, and someone whose rank can
  create raids is there with the addon. It is shared after that person leaves the raid.
- History is shared for 90 days. Members keep what they already received, but someone new only
  gets the last 90 days.

## Install

Copy the inner `GuildManager` folder into `World of Warcraft\_forever_\Interface\AddOns`,
then restart the game.

## Development

```
GuildManager/   the addon; this folder is what the game loads
tests/          simulated guild with several clients
docs/sync.md    how syncing works, and why
docs/raids.md   where the raid defaults come from, and how to update them
scripts/        link.ps1 links the addon into the game folder
```

Link once with `powershell -ExecutionPolicy Bypass -File scripts\link.ps1`. After that,
save and type `/reload`. Restart the game if you added files or changed the `.toc`.

```
luacheck GuildManager
lua5.1 tests/run.lua
```

GitHub runs both on every push to `main` and every pull request.

**To release:** update the version in the `.toc` and [CHANGELOG.md](CHANGELOG.md), commit,
then push a matching tag such as `v0.1.0`. GitHub builds the zip and creates the release.

### First test in game

The simulation can't check layout or real game behaviour. With `/console scriptErrors 1` on:

1. Open the window: setup should appear. Check that "Messages work", and that Open reads each
   profession's recipes. Compare a few recipes and the count with the game's own window.
2. Open every tab. Create a raid with a required item, edit it, sign up, cancel it.
3. Shift-click and drag an item into the item box, including a stack.
4. With a second guild member on the addon: check that a new raid appears for both within
   seconds, and that names show as "First Surname".
5. As guild master, turn a rank on and off under Permissions, and check that a member of that
   rank gains and loses the New raid button.
6. Log one out, change something on the other, log back in, and wait about 30 seconds.
7. Check that the server time next to a raid matches the game clock set to realm time.
8. Kill a raid boss, roll on an epic, leave, and check Raids > History about 10 seconds later
   (up to 2 minutes if you didn't lead). Check names, winner and boss.
9. Enter a dungeon: `/gman status` should say sync is paused. Leave, and check it catches up.
