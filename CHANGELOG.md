# Changelog

Versions follow [Semantic Versioning](https://semver.org/). Keep the top entry in step
with `## Version` in [GuildManager.toc](GuildManager/GuildManager.toc).

## 0.7.0

- Market listings have a purpose: raid, consumable, gear, quest, crafting or other. Each tab is grouped by it, and a
  group opens and closes with a click. The form suggests one from the item, and requests from a quest, recipe or raid
  fill it in. Listings from older versions are grouped by their item.
- The Market can also group by player, with alts under their main, or by profession. By profession shows who can make
  something, with your own professions first. Herbalism, Mining and Skinning are one group, Gathering.
- Claimed items show as in the mail once they are mailed, and whoever they are for gets a chat message. This needs the
  addon on the sender's side, the character that claimed or listed them, and the recipient's full name.
- Right-click a quest in the quest log or the tracker, or a material in the profession window: if others can give you
  what you need, the addon's icon appears. Click it to request the items from the guild. For a material, shift-click it
  to see everything that recipe needs.
- Logging shows how many players each run had, and can list three kinds apart: raids such as Onyxia's Lair, dungeons
  with more than 5 players such as Upper Blackrock Spire, and dungeons with 5. Runs you already have are sorted too.
- Logging no longer counts a hunter's Feign Death as a death. Runs saved before this keep their count.
- Logging: point at a player in the damage list of a boss fight to see how much went into the boss and how much into
  each kind of add. New fights only, in full.
- Combat log viewer: if adds outlive the boss, the fight lasts until they are dead, as it does in the addon.
- Logging: a note under Interrupts says what the game counts, and Missed interrupts in the same menu lists the kicks
  that were parried, resisted or stopped nothing. That list needs log data, as the timelines do: copy it again from the
  new log viewer for fights that already have some. The viewer lists them for trash too.

## 0.6.1

Never released by itself. Its changes came with 0.7.0.

- When a guild member has a newer version, one chat line tells you, and the Info tab shows it. A button there gives
  the download link to copy. Older versions don't tell.
- The zip's name now ends in -forever, so the addon manager WowUp can recognise it.

## 0.6.0

- Updating from an older version: delete the old GuildManager folder in AddOns first, then restart the game, as
  files moved. Your saved data stays.
- Logging, a new tab: start and stop the combat log with one button or /gman log, and choose to record raids,
  dungeons or both automatically. Stopping it yourself keeps it off when you run back in. Works without a guild.
- A small Control Panel opens when a recording starts, with buttons to pause, resume, stop, and start a new one. A new
  one is also a new run in the stats, but the game keeps writing to the same log file. Drag it where you
  like, or turn it off in the settings. /gman controls opens it.
- Stats of fights in raids and dungeons, grouped by run: each boss kill and wipe, the trash added up, and the
  whole run. They show damage, healing, absorbs, damage taken, avoidable damage, deaths, interrupts and dispels
  per player, and for bosses top spells and a comparison with the best of that class. They come from the game's
  own damage meter after combat, and stay on your computer. Export copies a fight or run as a table. Raids and its
  History link to them.
- Also in the open world, if you tick it: keeps your own stats of fights outside of raids and dungeons, such as
  questing or a training dummy.
- Those stats also show damage by target, which spells hurt the group most, and causes of death: when, the
  deadly hit, and the hits before it.
- Timelines and uptimes of boss fights, from the combat log: health, mana, damage, healing and enemy abilities over
  time, and how long buffs and debuffs were up. Addons can't read that log, so open it in the log viewer in
  tools/log-viewer, press Copy for addon, and paste the text with Add log data in the Logging tab.
- Mats, next to a recipe: lists its ingredients and what you have, for as many crafts as you type in.
  Request them one by one, or all at once. The + still requests the finished item.
- After requesting one item of a quest or recipe, you return to its list for the next one.
- Info, a new tab: the version, your rank and what it lets you do, how syncing is going, the main settings, and the
  chat commands. Works without a guild.
- Fixed: after using one of the addon's dropdowns, the game could block marking or promoting players from their
  right-click menu. The addon now has its own dropdowns.
- Whispering a raid leader, or someone in the Market, now reaches the character they are on.
- Less work each time the window refreshes, most of all in guilds with many raids and listings.

## 0.5.0

- Requests for quests: From a quest, in the Requests tab, lists the items your quests still need and
  who in the guild can make them. Request them one by one, or all of a quest at once.
- Items typed by name, and those quests ask for, now show their icon and tooltip even if you have
  never seen the item. This needs the item's exact English name.
- Alts: choose your main in Setup, once per WoW account. Members then shows one row per player that
  opens to their alts, whispers go to the character they are on, and a raid marks players signed up on
  more than one character. Optional, and it never changes what someone may do.
- Raid lockouts: signing up warns you if that character is saved to the raid, or signed up for another
  leader's raid of the same kind that week. The leader sees a ! on those sign-ups, and Members shows who is
  saved to what. The calendar marks when raids reset.
- Combat logs: a setting records the game's combat log in raids, and a raid shows who records. Ranks that
  can record raids add the Warcraft Logs link to a past raid, for everyone to copy.
- Export, on a past raid: bosses, attendance and loot as a table to paste into a spreadsheet.
- Works together with 0.4.0. Lockouts and links to a main or a log can stay missing for some until everyone updates.

## 0.4.0

- Market tab: replaces For sale and Requests, and adds guild requests. Each has its own inner tab.
  Claims reserve a quantity, and a fully claimed listing shows as pending until its owner marks
  it done or releases the claim. Prices are per item, in gold, silver and copper.
- Management tab: the guild master chooses, per rank, who can create raids, edit raid profiles,
  record raids, post guild requests, post requests and sell items. Only officers see the tab.
  Replaces the Permissions button.
- The market form has a square to drop an item in. It shows the icon and lights up while you drag.
- Professions, inside the Members tab: every profession with its members and their specialization,
  and what each can make. Click + next to a recipe to request it in the Market,
  unless the item binds when picked up. Search for a
  recipe to see who can make it.
- Raid profiles button: allowed ranks edit the items new raids require and those recommended per
  spec, for the whole guild.
- A raid's date and time are typed in, such as "30 Dec" or "Wed" and "20:00" or "8pm". The date can
  also be picked from a calendar.
- Members tab: level, item level, dual spec, professions, raid attendance, attunements and dungeon
  keys of every member with the addon. Filter by role, or by who has or lacks a key.
- Required items: each player's own, plus totals for the whole raid. Players commit to them before
  or after signing up, and everyone sees what is covered and who hasn't confirmed. Fuller default
  lists for all three raids.
- Dual spec: consumables follow the spec that fits the role you signed up for. Raid leaders see
  which other role someone can switch to, and you are told if your other spec would get a spot.
- Setup wizard: checks that syncing works, asks for your specs, reads your recipes, and sets what
  each rank can do. It opens the first time, and from the Setup button or `/gman setup`.
- After login, someone always answers, so the status shows at once whether syncing works.
- Fixed: two posts made in the same second could, rarely, overwrite each other.
- Not compatible with 0.3.0: the two versions ignore each other.

## 0.3.0

- Calendar view on the Raids tab: a week at a time. Click a raid to open it, or a day to plan one.
- Standby: when a role is full, further sign-ups wait in line and move up when a spot opens.
  Players can also offer to stand by only, and leaders can move people either way.
- A chat message when you move up from standby, or back to it.
- History: guild raids are recorded automatically, with members, bosses killed and epic loot.
- Raid times are shown in your own time and in server time. You still plan in your own time.
- Not compatible with 0.2.0: the two versions ignore each other.

## 0.2.0

- Raid profiles for Barrow Deeps, Hyjal Summit and Onyxia's Lair, with default spots and
  required items.
- Recommended consumables for all 28 specs, shown next to what you have.
- Required items can be for everyone, a role or a class.
- Only chosen guild ranks can create raids. The guild master sets this under Permissions.
  The guild master and the Fire-Rabbit rank always can.
- Not compatible with 0.1.0: the two versions ignore each other.

## 0.1.0

First version. Not yet tested in the game.

- Raids: create, edit and cancel; spots per role; sign-ups with role and note; confirm,
  bench and invite the roster.
- Required items per raid, compared with what you carry.
- Sales and requests, with replies.
- Sync between guild members with no server.
- Minimap button, settings page and `/gman`.
