# Raid defaults

The defaults are in [Profiles.lua](../GuildManager/Profiles.lua). Checked December 28, 2026.

## Raids

| Raid | Players | Tanks / healers / damage | Required from everyone |
|---|---|---|---|
| Barrow Deeps | 10 | 2 / 3 / 5 | 2 Greater Frost Protection Potion |
| Hyjal Summit | 20 | 2 / 5 / 13 | - |
| Onyxia's Lair | 40 | 3 / 10 / 27 | Drakefire Amulet, 2 Greater Fire Protection Potion |

- **Raids and sizes** are official. All three opened December 9, 2026.
- **Spots are starting points.** Blizzard recommends no numbers. Community guides suggest 1-2
  tanks and 2-3 healers for Barrow Deeps, 1-2 and 4-5 for Hyjal Summit, and 2-3 and 8-12 for
  Onyxia. The defaults use the safer end for the two new raids.
- **Frost potions** help against Chillhowl in Barrow Deeps. They are a suggestion.
- **The Drakefire Amulet** is required to enter Onyxia's Lair.

## Class lists

Each of the 28 specs has a flask, elixirs, food, a weapon oil or stone, and potions.

- The "Natural" flasks only work fully in the Hyjal raids. For Onyxia, those specs get Flask
  of the Titans instead.
- **Amounts are our own estimate,** based on how long each effect lasts and a raid of 2 hours
  (Barrow Deeps), 3 hours (Hyjal Summit) or 1 hour (Onyxia).
- Rogue poisons, shaman weapon imbues and cheaper alternatives are not listed.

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
