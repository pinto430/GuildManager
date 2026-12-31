// Reads the game's combat log (WoWCombatLog-*.txt) and adds it up per fight. No page code in here.
//
// LAYOUT was checked against a log of Forever 1.60.1 (log version 22) from the open world. That one had no
// bosses, pets, interrupts, dispels or deaths of players, so those still follow
// https://warcraft.wiki.gg/wiki/COMBAT_LOG_EVENT. The page's Format check shows what a file looks like.
"use strict";

const LAYOUT = {
    // A line is "month/day[/year] hour:minute:second.fraction  EVENT,field,field...".
    // These come first in combat events, after the event's name:
    base: ["sourceGUID", "sourceName", "sourceFlags", "sourceRaidFlags", "destGUID", "destName", "destFlags",
        "destRaidFlags"],
    // Then these, depending on how the event's name starts:
    prefixes: [
        ["SWING_", []],
        ["ENVIRONMENTAL_", []], // its cause, such as Falling, follows the advanced fields
        ["RANGE_", ["spellId", "spellName", "spellSchool"]],
        ["SPELL_", ["spellId", "spellName", "spellSchool"]],
        ["DAMAGE_", ["spellId", "spellName", "spellSchool"]],
    ],
    // Then, with Advanced Combat Logging, this many fields about one of the units:
    // health, highest health, attack power, spell power, armor, absorb, two unknown, power type, power,
    // highest power, power cost, x, y, map, facing, level.
    advancedCount: 19,
    advanced: { unitGUID: 0, ownerGUID: 1 },
    // Then these, depending on how the event's name ends. The file has a second amount, before
    // modifiers, that the addon version of the event lacks. The amount includes overkill, which is -1 for none.
    damage: { amount: 0, overkill: 2 },
    heal: { amount: 0, overhealing: 2 },
};

const NO_GUID = "0000000000000000";
const isPlayer = (guid) => guid !== undefined && guid.startsWith("Player-");
const IN_GROUP = 0x7;          // of a unit's flags: the player's own, in the party, or in the raid
const LONGEST_PAUSE = 10000;   // milliseconds without damage or healing that still count as combat

// "Anna-Stone-PvP-US" without the realm
const cleanName = (name) => name.replace(/-[^-]+-[A-Z]{2}$/, "").replace(/-/g, " ");

// Splits at commas, except inside quotes, brackets and parentheses.
function splitFields(text) {
    const fields = [];
    let start = 0, depth = 0, isQuoted = false;
    for (let index = 0; index < text.length; index++) {
        const char = text[index];
        if (char === '"') isQuoted = !isQuoted;
        else if (isQuoted) continue;
        else if (char === "(" || char === "[") depth++;
        else if (char === ")" || char === "]") depth--;
        else if (char === "," && depth === 0) {
            fields.push(text.slice(start, index));
            start = index + 1;
        }
    }
    fields.push(text.slice(start));
    return fields.map((field) => field.length > 1 && field[0] === '"' ? field.slice(1, -1) : field);
}

const TIME = /^(\d+)\/(\d+)(?:\/(\d+))? (\d+):(\d+):(\d+)(?:\.(\d+))?\S*$/;

// { time in milliseconds, event, fields after the event's name }, or null if it isn't a log line.
function parseLine(line, defaultYear) {
    const gap = line.indexOf("  ");
    const match = gap > 0 && TIME.exec(line.slice(0, gap));
    if (!match) return null;
    const [, month, day, year, hour, minute, second, fraction] = match;
    const time = new Date(Number(year || defaultYear), month - 1, day, hour, minute, second).getTime()
        + Math.floor(Number("0." + (fraction || "0")) * 1000);
    const fields = splitFields(line.slice(gap + 2).trimEnd());
    return { time, event: fields.shift(), fields };
}

// Names the fields of a combat event. rest holds what follows the prefix and advanced fields.
function describe(entry) {
    const prefix = LAYOUT.prefixes.find(([start]) => entry.event.startsWith(start));
    if (!prefix) return null;
    const data = {};
    let index = 0;
    for (const name of LAYOUT.base) data[name] = entry.fields[index++];
    for (const name of prefix[1]) data[name] = entry.fields[index++];
    const first = entry.fields[index];
    // Advanced fields start with a GUID, and no other field in this place does.
    if (first === NO_GUID || /^[A-Z][A-Za-z]+-[0-9A-F-]+$/.test(first || "")) {
        data.unitGUID = entry.fields[index + LAYOUT.advanced.unitGUID];
        data.ownerGUID = entry.fields[index + LAYOUT.advanced.ownerGUID];
        index += LAYOUT.advancedCount;
    }
    if (entry.event === "ENVIRONMENTAL_DAMAGE") data.environment = entry.fields[index++];
    data.rest = entry.fields.slice(index);
    return data;
}

const METRICS = [
    { key: "damage", name: "Damage", isRate: true },
    { key: "healing", name: "Healing", isRate: true },
    { key: "taken", name: "Damage taken", isRate: true },
    { key: "deaths", name: "Deaths" },
    { key: "interrupts", name: "Interrupts" },
    { key: "dispels", name: "Dispels" },
];

class LogReader {
    // defaultYear is for logs whose lines have no year.
    constructor(defaultYear) {
        this.year = defaultYear;
        this.header = null;
        this.lines = 0;
        this.unread = [];          // the first few lines that made no sense
        this.unreadCount = 0;
        this.events = new Map();   // name -> { count, sizes: Set of field counts, sample }
        this.names = new Map();    // GUID -> name
        this.owners = new Map();   // pet GUID -> owner GUID
        this.group = new Set();    // GUIDs of players who were in the group at some time
        this.fights = [];
        this.zone = "";
        this.recording = 0;        // how often recording was started so far
        this.starts = [];          // times of starts whose events haven't come yet
        this.boss = null;          // the encounter going on
        this.other = null;         // everything between encounters in the current zone
    }

    // Reads one line of the file.
    add(line) {
        if (line.trim() === "") return;
        this.lines++;
        const entry = parseLine(line, this.year);
        if (!entry) {
            this.unreadCount++;
            if (this.unread.length < 5) this.unread.push(line);
            return;
        }
        this.note(entry, line);
        // The game writes the header of a recording at once, but events in batches. So a header can
        // stand before events that are older.
        while (entry.event !== "COMBAT_LOG_VERSION" && this.starts.length && entry.time >= this.starts[0]) {
            this.starts.shift();
            this.recording++;
            this.other = null;
        }
        const handler = LogReader.handlers[entry.event];
        if (handler) handler.call(this, entry);
        else this.combat(entry);
    }

    // For the format check.
    note(entry, line) {
        let info = this.events.get(entry.event);
        if (!info) this.events.set(entry.event, info = { count: 0, sizes: new Set(), sample: line });
        info.count++;
        info.sizes.add(entry.fields.length);
    }

    newFight(name, time, isBoss) {
        const fight = {
            name, zone: this.zone, recording: this.recording, start: time, end: time, active: 0, isBoss, isKill: null,
            players: new Map(),
        };
        this.fights.push(fight);
        return fight;
    }

    // The fight an event belongs to.
    fightAt(time) {
        const fight = this.boss || (this.other = this.other || this.newFight("Outside boss fights", time, false));
        const pause = time - fight.end;
        if (pause > 0 && pause <= LONGEST_PAUSE) fight.active += pause;
        fight.end = time;
        return fight;
    }

    // How long a fight took. Between bosses, only the time in combat.
    static seconds(fight) {
        return (fight.isBoss ? fight.end - fight.start : fight.active) / 1000;
    }

    // Follows a pet to its player. undefined for anything else.
    playerOf(guid) {
        for (let step = 0; step < 3 && guid !== undefined; step++) {
            if (isPlayer(guid)) return guid;
            guid = this.owners.get(guid);
        }
        return undefined;
    }

    count(time, guid, metric, amount, spell) {
        const player = this.playerOf(guid);
        if (!player || !(amount > 0)) return;
        const players = this.fightAt(time).players;
        if (!players.has(player)) players.set(player, { guid: player, totals: {}, spells: {} });
        const { totals, spells } = players.get(player);
        totals[metric] = (totals[metric] || 0) + amount;
        if (spell) {
            const list = spells[metric] = spells[metric] || new Map();
            list.set(spell, (list.get(spell) || 0) + amount);
        }
    }

    combat(entry) {
        const { event, time } = entry;
        const data = describe(entry);
        if (!data) {
            if (event === "UNIT_DIED") this.died(entry);
            return;
        }
        this.meet(data.sourceGUID, data.sourceName, data.sourceFlags);
        this.meet(data.destGUID, data.destName, data.destFlags);
        if (data.ownerGUID && data.ownerGUID !== NO_GUID) this.owners.set(data.unitGUID, data.ownerGUID);

        const spell = data.spellName || (event.startsWith("SWING_") ? "Melee" : data.environment);
        if (event === "SPELL_SUMMON") {
            this.owners.set(data.destGUID, data.sourceGUID);
        } else if (event.endsWith("_DAMAGE") || event === "DAMAGE_SPLIT" || event === "DAMAGE_SHIELD") {
            // SWING_DAMAGE_LANDED repeats SWING_DAMAGE, so it isn't counted.
            const amount = data.rest[LAYOUT.damage.amount] - Math.max(0, data.rest[LAYOUT.damage.overkill] || 0);
            if (!this.playerOf(data.destGUID)) this.count(time, data.sourceGUID, "damage", amount, spell);
            if (isPlayer(data.destGUID)) this.count(time, data.destGUID, "taken", amount, spell);
        } else if (event.endsWith("_HEAL")) {
            const amount = data.rest[LAYOUT.heal.amount] - (Number(data.rest[LAYOUT.heal.overhealing]) || 0);
            this.count(time, data.sourceGUID, "healing", amount, spell);
        } else if (event === "SPELL_INTERRUPT") {
            this.count(time, data.sourceGUID, "interrupts", 1, spell);
        } else if (event === "SPELL_DISPEL") {
            this.count(time, data.sourceGUID, "dispels", 1, spell);
        }
        // TO DO with a real log: absorbs (SPELL_ABSORBED), auras, casts, and what killed someone.
    }

    // Remembers a player.
    meet(guid, name, flags) {
        if (!isPlayer(guid)) return;
        this.names.set(guid, cleanName(name));
        if (Number(flags) & IN_GROUP) this.group.add(guid);
    }

    died(entry) {
        const [guid, name, flags] = ["destGUID", "destName", "destFlags"].map((key) => entry.fields[LAYOUT.base.indexOf(key)]);
        if (isPlayer(guid)) {
            this.meet(guid, name, flags);
            this.count(entry.time, guid, "deaths", 1);
        }
    }

    // The players of a fight. The log also has strangers nearby, who count only if wanted.
    playersIn(fight, withStrangers) {
        return [...fight.players.values()].filter((player) => withStrangers || this.group.has(player.guid));
    }

    // Rows for a table, highest first: { name, amount, rate, share, spells: [[name, amount]] }.
    static table(reader, fight, metric, withStrangers) {
        const seconds = Math.max(1, LogReader.seconds(fight));
        const players = reader.playersIn(fight, withStrangers).filter((player) => player.totals[metric] > 0);
        const rows = players.map((player) => ({
            name: reader.names.get(player.guid) || player.guid,
            amount: player.totals[metric],
            rate: player.totals[metric] / seconds,
            spells: [...(player.spells[metric] || new Map())].sort((a, b) => b[1] - a[1]),
        }));
        const total = rows.reduce((sum, row) => sum + row.amount, 0);
        for (const row of rows) row.share = row.amount / total;
        return rows.sort((a, b) => b.amount - a.amount);
    }

    // What the file looks like, with players' names and IDs replaced, to check LAYOUT against.
    formatReport() {
        const aliases = new Map();
        const hide = (line) => {
            const alias = (guid) => {
                if (!aliases.has(guid)) aliases.set(guid, "Player" + (aliases.size + 1));
                return aliases.get(guid);
            };
            return line.replace(/(Player-[0-9A-Za-z-]+),"[^"]*"/g, (_, guid) => `Player-${alias(guid)},"${alias(guid)}"`)
                .replace(/Player-\d+-[0-9A-F]+/g, (guid) => "Player-" + alias(guid));
        };
        const lines = [`${this.lines} lines, ${this.unreadCount} unread`, "Header: " + (this.header || "none"), ""];
        for (const [name, info] of [...this.events].sort((a, b) => b[1].count - a[1].count)) {
            lines.push(`${name}: ${info.count}, fields: ${[...info.sizes].sort((a, b) => a - b).join(" or ")}`);
            lines.push("    " + hide(info.sample).slice(0, 600));
        }
        if (this.unread.length) lines.push("", "Lines that couldn't be read:", ...this.unread.map((line) =>
            "    " + hide(line).slice(0, 200)));
        return lines.join("\n");
    }
}

LogReader.handlers = {
    COMBAT_LOG_VERSION(entry) {
        this.header = entry.fields.join(", ");
        this.starts.push(entry.time);
    },
    ZONE_CHANGE(entry) {
        if (entry.fields[1] !== this.zone) this.other = null;
        this.zone = entry.fields[1];
    },
    ENCOUNTER_START(entry) {
        this.boss = this.newFight(entry.fields[1], entry.time, true);
        this.other = null;
    },
    ENCOUNTER_END(entry) {
        const fight = this.boss || this.newFight(entry.fields[1], entry.time, true);
        fight.end = entry.time;
        fight.isKill = entry.fields[4] === "1";
        this.boss = null;
    },
    COMBATANT_INFO() {}, // TO DO: class, spec and gear of each player
};

// Reads a File or Blob piece by piece, as logs can be larger than a page may hold.
async function readLog(file, reader, onProgress) {
    const PIECE = 4 * 1024 * 1024;
    const decoder = new TextDecoder("utf-8");
    let rest = "";
    for (let start = 0; start < file.size; start += PIECE) {
        const bytes = await file.slice(start, start + PIECE).arrayBuffer();
        const lines = (rest + decoder.decode(bytes, { stream: true })).split("\n");
        rest = lines.pop();
        for (const line of lines) reader.add(line);
        onProgress(Math.min(1, (start + PIECE) / file.size));
        await new Promise((resolve) => setTimeout(resolve)); // lets the page redraw
    }
    reader.add(rest + decoder.decode());
    return reader;
}
