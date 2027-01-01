# How syncing works

## Choosing a channel

Addons have no internet access, so data can only travel between players in the game.

| Option | Verdict |
|---|---|
| **Hidden guild addon messages** | **Used.** Reaches every online member at once, isn't shown in chat, and only guild members can send. |
| Addon whispers | Not limited outdoors, but one copy per person. Anyone could send one, so every sender would need checking. |
| Custom chat channel | Has to be joined and managed, and isn't limited to the guild. |
| Guild notes, message of the day | Very small, visible, and limited to certain ranks. |

## Limits in the game

- 255 bytes per message.
- About 10 messages at once per addon, then 1 per second.
- No addon messages during a "chat lockdown": dungeons, raids, boss fights, PvP matches.
- Trial accounts can't send.

Records are packed with the game's own functions (`C_EncodingUtil`: CBOR, Deflate, Base64),
so no libraries are needed. The addon sends at most 1 message per second after a burst of 8.

## Records

Everything is a small record with one author. A sign-up is its own record, owned by the
person signing up. No two people ever edit the same record, so there is nothing to merge:
**the highest revision wins**. Deleting leaves a marker until expiry, so an old copy can't
return from someone who was offline.

## Messages

| Type | Meaning |
|---|---|
| `H` hello | 16 numbers that summarise all records |
| `I` index | IDs and revisions, only for the parts that differ |
| `W` want | IDs the sender is missing |
| `D` data | The records |

1. At login (after 4 to 10 seconds) you send a hello.
2. If someone's summary differs, one member answers with an index.
   If nothing differs and you have just logged in, one member answers with a hello instead, so
   you know that syncing works.
3. Everyone compares. Those with newer records send them, and those missing records ask.
4. New changes skip all this and go out as data at once.

Replies wait a random moment and are dropped if someone else answers first. The periodic
hello is also postponed when someone else sent an identical one. In the simulation, 25
members in sync send at most 40 messages in 30 minutes in total.

Hellos and indexes also carry the sender's addon version, so members learn of a newer one. If an old copy logs in
and nobody with a newer one has spoken after 7 to 12 seconds, one of them sends a hello.

If a message is lost, the summaries still differ, so the next hello repairs it.

## Names

Forever characters have a surname. `UnitName` returns it where other versions return the
realm, and messages arrive from `First Surname`. The addon uses the full name everywhere.
Saved data is per account, because per-character files are shared by characters with the
same first name.

## Permissions

The guild master's choice is a record like any other. Each addon checks a post's author
against the guild roster and hides raids and listings from ranks without permission, so changing your own
copy of the addon doesn't help. Settings count only if their author is guild master now.
Hidden raids are still stored and passed on. That keeps everyone's records equal, and makes
them appear if permission is given later. If the roster can't be read, nothing is hidden.

## Raid history

[History.lua](../GuildManager/Raids/History.lua) records boss kills (`ENCOUNTER_END`), the group at
each kill, and loot from the roll history (`C_LootHistory`) and `ENCOUNTER_LOOT_RECEIVED`.
Loot chat lines can't be used, because the game hides their text from addons inside raids. So
master loot may be missing, and can be added by hand.

- **One record per raid.** The leader shares 10 seconds after leaving, others after 1 to 2
  minutes, and only if they saw more. If two records of a raid exist, only the fuller one is listed.
- **Log links.** Only a record's author can change it. So a link from someone else is a record of
  their own, with the same members but no bosses. It is matched to the raid and never listed.
- **A lasting copy.** Shared records expire after 90 days. Each member also keeps a copy of
  every record they accepted, which stays even if its author loses their rank.

## Professions

[Professions.lua](../GuildManager/Members/Professions.lua) keeps one record per character: skill levels
(`GetProfessions`) and the IDs of learned recipes (`C_TradeSkillUI`), stored as differences to
keep them small, and known specializations (as spells, `C_SpellBook`). Names, icons and reagents come from each player's own game. New recipes are
shared at once, skill gains at most every 15 minutes. Recipes in someone else's linked window
are ignored.

## Members

[Members.lua](../GuildManager/Members/Members.lua) keeps one record per character: class, level, item level,
primary and secondary spec, and which attunement items it has. A new key or spec is shared at
once, level and gear at most every 15 minutes. An alt's record names its main. Nobody can check that, so
it only groups characters on screen and never gives permissions. 0.4.0 drops the name when it passes a
record on; it comes back with the alt's next change. Attendance isn't shared; each addon counts it from
the raid history.

## Trust

A record's ID contains its author, and the addon only edits your own records. But members
pass on each other's data, and a passed-on record can't be proven genuine. Someone who
modifies the addon could fake a post by another member. The game offers nothing to prevent
this, so treat posts like guild chat, not like a contract.

## Changing the format

If a change would confuse older versions, raise the number in `PREFIX` in
[Comm.lua](../GuildManager/Core/Comm.lua). Old and new versions then ignore each other.

## Sources

- [SendAddonMessage](https://warcraft.wiki.gg/wiki/API:C_ChatInfo.SendAddonMessage) and
  [Secret Values](https://warcraft.wiki.gg/wiki/Secret_Values), Warcraft Wiki: limits and lockdown
- [Blizzard's interface code for Forever](https://github.com/Gethe/wow-ui-source/tree/forever),
  build 1.60.1.71619: functions, templates and result codes
- [Forever name format](https://github.com/jprons02/innkeepers-ledger/issues/75), reported by
  another addon's author from the beta
