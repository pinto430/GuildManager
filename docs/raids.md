# Raid defaults

The defaults are in [Profiles.lua](../GuildManager/Raids/Profiles.lua). Checked December 28, 2026.

## Raids

| Raid | Players | Tanks / healers / damage | Each player | Raid total |
|---|---|---|---|---|
| Barrow Deeps | 10 | 2 / 3 / 5 | 2 each of Greater Frost, Nature and Arcane Protection Potion | 1 Field Repair Bot 74A |
| Hyjal Summit | 20 | 2 / 5 / 13 | 4 Greater Nature and 2 Greater Shadow Protection Potion | 2 Field Repair Bot 74A |
| Onyxia's Lair | 40 | 3 / 10 / 27 | Drakefire Amulet, 2 Greater Fire Protection Potion | 1 Field Repair Bot 74A |

- **Raids and sizes** are official. All three opened December 9, 2026.
- **Spots are starting points.** Blizzard recommends no numbers. Community guides suggest 1-2
  tanks and 2-3 healers for Barrow Deeps, 1-2 and 4-5 for Hyjal Summit, and 2-3 and 8-12 for
  Onyxia. The defaults use the safer end for the two new raids.
- **Protection potions** match the damage named in Warcraft Tavern's boss guides. Only the fire
  potion for Onyxia is recommended by a guide; the rest, and all amounts, are our suggestion.
  Not every boss guide was checked.
  - Barrow Deeps: Frost (Well of Sorrow), Nature (Khalith), Arcane (Amethrax)
  - Hyjal Summit: Nature (Bandalar, Ancient of Decay, Old Gloomlurker, Gharalis), Shadow
    (Gharalis, Basaltus)
- **Repair bots** are our suggestion too.
- **The Drakefire Amulet** is required to enter Onyxia's Lair.

## Lockouts

- **Weekly, together.** [Blizzard](https://news.blizzard.com/en-us/article/24320506/world-of-warcraft-forever-raids-go-live-december-9):
  all raids in a region reset at the same time each week. Americas Tuesday 7:00 PST, Europe Wednesday 5:00 CET, Korea
  Thursday 8:00 KST, Taiwan Thursday 7:00 CST. The addon asks the game for the time instead (GetSecondsUntilWeeklyReset).
- **One lock per raid.** The game's MapDifficulty table (1.60.1.71619) gives each of the three raids a weekly
  interval and a lock of its own, so one raid doesn't lock another.
- **Not official:** players report that the first boss kill saves a character to that group's run, as in
  Classic. That is why the addon warns instead of refusing, and accepts a lock with the same ID as the leader's.
- **Known bug:** according to fan sites, the Group Finder may still show last week's lock. The addon reads the
  list behind the Raid Info window, and ignores locks that have ended.

## Class lists

Each of the 28 specs has a flask, elixirs, food, a weapon oil or stone, and potions.

- The "Natural" flasks only work fully in the Hyjal raids. For Onyxia, those specs get Flask
  of the Titans instead.
- **Amounts are our own estimate,** based on how long each effect lasts and a raid of 2 hours
  (Barrow Deeps), 3 hours (Hyjal Summit) or 1 hour (Onyxia).
- Rogue poisons, shaman weapon imbues and cheaper alternatives are not listed.

## The guild's own lists

These defaults are only a start. Ranks with the "Raid profiles" permission can replace the
required items of a raid, and the recommended ones per spec. Each editor has their own record
with the whole profile of a raid; the newest by someone with permission counts. Lists nobody
changed keep following Profiles.lua.

## Commitments

What someone brings is part of their sign-up. An item per player counts players, a raid total
counts items. Only players with a spot count; those on standby are listed but don't. Answering
"Can't come" clears it.

## Who gets a spot

For each role, in this order:

1. Players the leader confirmed, even if that goes over the number of spots.
2. Sign-ups, earliest first, until the spots are full.
3. Standby: sign-ups that found the role full, then people who chose "Standby only", then
   people the leader moved to standby. Only the first group moves up by itself.

Changing a note keeps your place in line. Changing role or status puts you at the back. The
result isn't stored: every addon works it out from the same records. A raid with 0 spots for
every role has no limit. Invites only go to people with a spot.

## Adding a raid

Two more raids are announced for spring 2027 and others for summer. Add an entry to
`Profiles.RAIDS` with a new `key`, and never change or reuse a key: raids already planned
refer to it. Then run the tests, which check that the spots add up to the raid size.

## Sources

- [The first three raids are live](https://blizzardwatch.com/2026/12/09/the-first-three-world-of-warcraft-forever-raids-launch-on-december-9-heres-where-to-find-the-entrances/), Blizzard Watch
- [Raids list](https://wowforeverguides.com/raids), fan site citing Blizzard's announcements
- [Consumables by class and spec](https://www.hardcorehelper.com/forever/guides/wow-forever-raid-consumables-by-class), Hardcore Helper, updated December 8, 2026
- [Raid consumables](https://raiddex.com/en/wow-forever/guides/raid-consumables), Raiddex (Chillhowl)
- [Onyxia's Lair guide](https://www.warcrafttavern.com/forever/guides/onyxias-lair/), Warcraft Tavern
