# Changelog

Versions follow [Semantic Versioning](https://semver.org/). Keep the top entry in step
with `## Version` in [GuildManager.toc](GuildManager/GuildManager.toc).

## 0.4.0 - unreleased

- Market tab: replaces For sale and Requests, and adds guild requests. Each has its own inner tab.
  Claims reserve a quantity, and a fully claimed listing shows as pending until its owner marks
  it done or releases the claim. Prices are per item, in gold, silver and copper. Ranks that
  can create raids can post guild requests.
- The market form has a square to drop an item in. It shows the icon and lights up while you drag.
- Professions tab: every profession with its members below, and what each can make. Search for a
  recipe to see who can make it.
- Setup wizard: checks that syncing works, reads your recipes, and sets your spec and who can
  create raids. It opens the first time, and from the Setup button or `/gman setup`.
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
