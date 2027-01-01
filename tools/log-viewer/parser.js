// Reads the game's combat log (WoWCombatLog-*.txt) and adds it up per fight. No page code in here.
//
// LAYOUT was checked against logs of Forever 1.60.1 (log version 22) from the open world and a dungeon.
// Those had no deaths of players, so those still follow https://warcraft.wiki.gg/wiki/COMBAT_LOG_EVENT. The page's Format check shows what a file looks like.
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
    advanced: { unitGUID: 0, ownerGUID: 1, health: 2, maxHealth: 3, powerType: 10, power: 11, maxPower: 12 },
    // Then these, depending on how the event's name ends. The file has a second amount, before
    // modifiers, that the addon version of the event lacks. The amount includes overkill, which is -1 for none.
    damage: { amount: 0, overkill: 2 },
    heal: { amount: 0, overhealing: 2 },
};

const NO_GUID = "0000000000000000";
const isGuid = (text) => text === NO_GUID || /^[A-Z][A-Za-z]+-[0-9A-F-]+$/.test(text || "");
const isPlayer = (guid) => guid !== undefined && guid.startsWith("Player-");
const IN_GROUP = 0x7;          // of a unit's flags: the player's own, in the party, or in the raid
const LONGEST_PAUSE = 10000;   // milliseconds without damage or healing that still count as combat
// Abilities made for interrupting, and ones used just as much for other things. By name, so only in English logs.
const INTERRUPTS = new Set(["Counterspell", "Kick", "Pummel", "Shield Bash", "Silence", "Silencing Shot", "Spell Lock"]);
const PART_TIME_INTERRUPTS = new Set(["Earth Shock", "Feral Charge"]);
const LONGEST_CAST = 4000;     // milliseconds after its start that an enemy's cast may still be going on
const INTERRUPT_DELAY = 1000;  // most milliseconds between such an ability and what came of it
const MISSES = { ABSORB: "Absorbed", BLOCK: "Blocked", DEFLECT: "Deflected", DODGE: "Dodged", EVADE: "Evaded", IMMUNE: "Immune",
    MISS: "Missed", PARRY: "Parried", REFLECT: "Reflected", RESIST: "Resisted" };
const LONGEST_LULL = 5000;     // milliseconds without a hit by or on an add after which it is out of the fight
const STEPS = [1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 1800, 3600]; // seconds one column of the timeline may cover
const POWERS = { 0: "Mana", 1: "Rage", 2: "Focus", 3: "Energy" };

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
    // Advanced fields start with the GUIDs of a unit and its owner. SPELL_ABSORBED has one here too, but then a name.
    if (isGuid(first) && isGuid(entry.fields[index + 1])) {
        for (const name in LAYOUT.advanced) data[name] = entry.fields[index + LAYOUT.advanced[name]];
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
        this.bosses = [];          // the encounters going on. Two can overlap, and then share what happens.
        this.other = null;         // everything between encounters in the current zone
        this.time = 0;             // of the latest event
        this.began = 0;            // when the current recording did
        this.seen = new Map();     // GUID -> when it first appeared in this recording
        this.casting = new Map();  // GUID of an enemy -> when it began the cast that isn't finished yet
        this.lastTry = new Map();  // GUID of a player or pet -> its latest try at interrupting
        this.auras = new Map();    // GUID -> Map of { spell, source, isDebuff, parts: [{ from, to }] }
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
            this.began = this.starts.shift();
            this.recording++;
            this.other = null;
            this.forget();
        }
        if (entry.event !== "COMBAT_LOG_VERSION") this.time = entry.time;
        if (this.bosses.some((fight) => fight.adds)) this.dropFinished(entry.time);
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
            name, zone: this.zone, recording: this.recording, encounter: null, start: time, end: time, active: 0, isBoss, isKill: null,
            endedAt: null,      // when the boss died or won. Its adds can make the fight last until later.
            adds: null,         // GUIDs of those, once the boss is dead
            players: new Map(),
            series: new Map(),  // player's GUID -> what they did and how they were, by second of the fight
            enemies: new Map(), // GUID -> { name, amount: damage by the group, from, to, isDead }
            casts: [],          // by anything but players: { time, guid, spell }
            deaths: [],         // of players: { time, guid }
            tries: [],          // at interrupting: { time, guid: the player's, spell, target, enemy, isCasting, result }
        };
        this.fights.push(fight);
        return fight;
    }

    // The fights going on, if any.
    current() {
        return this.bosses.length ? this.bosses : this.other ? [this.other] : [];
    }

    // The fights an event belongs to.
    fightsAt(time) {
        if (!this.bosses.length && !this.other) this.other = this.newFight("Outside boss fights", time, false);
        for (const fight of this.current()) {
            const pause = time - fight.end;
            if (pause > 0 && pause <= LONGEST_PAUSE) fight.active += pause;
            if (!fight.adds) fight.end = time;
        }
        return this.current();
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
        for (const fight of this.fightsAt(time)) {
            const series = this.seriesOf(fight, player)[metric], second = LogReader.secondOf(fight, time);
            if (series) series[second] = (series[second] || 0) + amount;
            if (!fight.players.has(player)) fight.players.set(player, { guid: player, totals: {}, spells: {} });
            const { totals, spells } = fight.players.get(player);
            totals[metric] = (totals[metric] || 0) + amount;
            if (spell) {
                const list = spells[metric] = spells[metric] || new Map();
                list.set(spell, (list.get(spell) || 0) + amount);
            }
        }
    }

    static secondOf(fight, time) {
        return Math.max(0, Math.floor((time - fight.start) / 1000));
    }

    seriesOf(fight, guid) {
        if (!fight.series.has(guid)) {
            fight.series.set(guid, { damage: [], healing: [], taken: [], health: [], power: [], powerType: null });
        }
        return fight.series.get(guid);
    }

    // Remembers a player's lowest health and latest mana, rage or energy of each second, from 0 to 1.
    vitals(time, data) {
        if (!isPlayer(data.unitGUID)) return;
        const health = data.health / data.maxHealth, power = data.power / data.maxPower;
        for (const fight of this.current()) {
            const series = this.seriesOf(fight, data.unitGUID), second = LogReader.secondOf(fight, time);
            if (health >= 0 && health <= 1) series.health[second] = Math.min(health, series.health[second] ?? 1);
            if (power >= 0 && power <= 1) {
                series.power[second] = power;
                series.powerType = data.powerType;
            }
        }
    }

    // Remembers that a player or pet used an ability that interrupts.
    tries(time, data) {
        const guid = this.playerOf(data.sourceGUID), spell = data.spellName;
        if (!guid || this.playerOf(data.destGUID) || !INTERRUPTS.has(spell) && !PART_TIME_INTERRUPTS.has(spell)) return;
        const entry = {
            time, guid, spell, target: data.destGUID, enemy: data.destName, result: null,
            isCasting: time - this.casting.get(data.destGUID) <= LONGEST_CAST,
        };
        this.lastTry.set(data.sourceGUID, entry);
        for (const fight of this.current()) fight.tries.push(entry);
    }

    // What came of it. An interrupt is logged under another name for some abilities, such as Silence.
    tried(time, data, result) {
        const entry = this.lastTry.get(data.sourceGUID);
        if (!entry || entry.target !== data.destGUID || time - entry.time > INTERRUPT_DELAY) return;
        if (result === "Interrupted" || !entry.result && entry.spell === data.spellName) entry.result = result;
    }

    // Tries that interrupted nothing: [{ second, name, spell, enemy, reason }]. Abilities with other uses count only
    // while the enemy was casting.
    static missedInterrupts(reader, fight, withStrangers) {
        return fight.tries.filter((entry) => entry.result !== "Interrupted" && (withStrangers || reader.group.has(entry.guid))
            && (entry.isCasting || !PART_TIME_INTERRUPTS.has(entry.spell))).map((entry) => ({
            second: (entry.time - fight.start) / 1000, name: reader.names.get(entry.guid) || entry.guid,
            spell: entry.spell, enemy: entry.enemy, reason: entry.result || "Stopped nothing",
        }));
    }

    // Remembers something the group fights.
    enemy(time, guid, name, amount) {
        for (const { enemies } of this.fightsAt(time)) {
            if (!enemies.has(guid)) enemies.set(guid, { name, amount: 0, from: time, to: time, isDead: false });
            const enemy = enemies.get(guid);
            enemy.amount += amount;
            enemy.to = Math.max(enemy.to, time);
        }
        this.extend(time, guid);
    }

    // A boss that is dead while its adds fight on stays a fight until they are dead too.
    extend(time, guid) {
        for (const fight of this.bosses) if (fight.adds && fight.adds.has(guid)) fight.end = Math.max(fight.end, time);
    }

    dropFinished(time) {
        this.bosses = this.bosses.filter((fight) => !fight.adds || [...fight.adds].some((guid) => {
            const add = fight.enemies.get(guid);
            return !add.isDead && time - add.to <= LONGEST_LULL;
        }));
    }

    // Follows buffs and debuffs. One that is refreshed or removed without having been applied was there before
    // its target came into view.
    aura(time, data, change) {
        if (!this.auras.has(data.destGUID)) this.auras.set(data.destGUID, new Map());
        const auras = this.auras.get(data.destGUID), key = data.spellId + "|" + data.sourceGUID;
        if (!auras.has(key)) {
            const source = data.sourceGUID === data.destGUID ? "self"
                : data.sourceGUID === NO_GUID ? "unknown" : isPlayer(data.sourceGUID) ? cleanName(data.sourceName) : data.sourceName;
            auras.set(key, { spell: data.spellName, source, isDebuff: data.rest[0] === "DEBUFF", parts: [] });
        }
        const parts = auras.get(key).parts;
        let last = parts[parts.length - 1];
        if (last && last.to !== null && last.to < this.began) last = undefined; // of an earlier recording
        if (!last || last.to !== null) {
            const isNew = change === "APPLIED" || last;
            // Removed twice, or a late refresh of one that ended: nothing to learn from it.
            if (!isNew || change === "APPLIED") {
                parts.push(last = { from: isNew ? time : this.seen.get(data.destGUID), to: null });
            }
        }
        if (change === "REMOVED" && last.to === null) last.to = time;
    }

    endAuras(guid, time) {
        for (const aura of (this.auras.get(guid) || new Map()).values()) {
            const last = aura.parts[aura.parts.length - 1];
            if (last && last.to === null) last.to = time;
        }
    }

    // Between two recordings anything may have happened.
    forget() {
        for (const guid of this.auras.keys()) this.endAuras(guid, this.time);
        this.seen.clear();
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

        for (const guid of [data.sourceGUID, data.destGUID]) if (!this.seen.has(guid)) this.seen.set(guid, time);

        const spell = data.spellName || (event.startsWith("SWING_") ? "Melee" : data.environment);
        if (event === "SPELL_SUMMON") {
            this.owners.set(data.destGUID, data.sourceGUID);
        } else if (event.endsWith("_DAMAGE") || event === "DAMAGE_SPLIT" || event === "DAMAGE_SHIELD") {
            // SWING_DAMAGE_LANDED repeats SWING_DAMAGE, so it isn't counted.
            const amount = data.rest[LAYOUT.damage.amount] - Math.max(0, data.rest[LAYOUT.damage.overkill] || 0);
            if (!this.playerOf(data.destGUID)) this.count(time, data.sourceGUID, "damage", amount, spell);
            if (isPlayer(data.destGUID)) this.count(time, data.destGUID, "taken", amount, spell);
            const [source, target] = [this.playerOf(data.sourceGUID), this.playerOf(data.destGUID)];
            if (this.group.has(source) && !target) this.enemy(time, data.destGUID, data.destName, amount);
            if (this.group.has(target) && !source && data.sourceGUID !== NO_GUID) this.enemy(time, data.sourceGUID, data.sourceName, 0);
        } else if (event.endsWith("_HEAL")) {
            const amount = data.rest[LAYOUT.heal.amount] - (Number(data.rest[LAYOUT.heal.overhealing]) || 0);
            this.count(time, data.sourceGUID, "healing", amount, spell);
        } else if (event === "SPELL_INTERRUPT") {
            this.tried(time, data, "Interrupted");
            this.casting.delete(data.destGUID);
            this.count(time, data.sourceGUID, "interrupts", 1, spell);
        } else if (event === "SPELL_DISPEL") {
            this.count(time, data.sourceGUID, "dispels", 1, spell);
        } else if (event === "SPELL_MISSED") {
            this.tried(time, data, MISSES[data.rest[0]] || "Missed");
        } else if (event === "SPELL_CAST_START") {
            if (!this.playerOf(data.sourceGUID)) this.casting.set(data.sourceGUID, time);
        } else if (event === "SPELL_CAST_SUCCESS") {
            this.tries(time, data);
            this.casting.delete(data.sourceGUID);
            if (!this.playerOf(data.sourceGUID)) {
                for (const fight of this.current()) fight.casts.push({ time, guid: data.sourceGUID, spell });
            }
        } else if (event.startsWith("SPELL_AURA_") && !event.startsWith("SPELL_AURA_BROKEN")) {
            // APPLIED, APPLIED_DOSE, REMOVED_DOSE, REFRESH and REMOVED
            this.aura(time, data, event.slice("SPELL_AURA_".length));
        }
        this.vitals(time, data);
        // TO DO: absorbs (SPELL_ABSORBED), and what killed someone.
    }

    // Remembers a player.
    meet(guid, name, flags) {
        if (!isPlayer(guid)) return;
        this.names.set(guid, cleanName(name));
        if (Number(flags) & IN_GROUP) this.group.add(guid);
    }

    died(entry) {
        if (entry.fields[entry.fields.length - 1] === "1") return; // a hunter's Feign Death
        const [guid, name, flags] = ["destGUID", "destName", "destFlags"].map((key) => entry.fields[LAYOUT.base.indexOf(key)]);
        if (isPlayer(guid)) {
            this.meet(guid, name, flags);
            this.count(entry.time, guid, "deaths", 1);
            for (const fight of this.fightsAt(entry.time)) {
                fight.deaths.push({ time: entry.time, guid });
                this.seriesOf(fight, guid).health[LogReader.secondOf(fight, entry.time)] = 0;
            }
        } else {
            for (const { enemies } of this.current()) {
                const enemy = enemies.get(guid);
                if (enemy) [enemy.to, enemy.isDead] = [entry.time, true];
            }
            this.extend(entry.time, guid);
            this.endAuras(guid, entry.time);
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

    // A fight in columns of equal length, at most maxColumns:
    //   { step: seconds per column, times: second each starts at, damage, healing, taken: per second,
    //     players: [{ name, health, power, powerName, lowest, deaths: [second] }], lowest health first,
    //     abilities: [{ enemy, spell, times: [second] }], those of the most damaged enemy first }
    // health and power are from 0 to 1, keep their last value, and are null until first known.
    static timeline(reader, fight, withStrangers, maxColumns) {
        const seconds = LogReader.secondOf(fight, fight.end) + 1;
        const step = STEPS.find((size) => seconds / size <= maxColumns) || Math.ceil(seconds / maxColumns);
        const times = Array.from({ length: Math.ceil(seconds / step) }, (_, index) => index * step);
        const guids = new Set(reader.playersIn(fight, withStrangers).map((player) => player.guid));
        const result = { step, seconds, times, players: [] };
        for (const metric of ["damage", "healing", "taken"]) {
            result[metric] = times.map((from) => {
                let sum = 0;
                for (const guid of guids) {
                    const series = fight.series.get(guid)[metric];
                    for (let second = from; second < from + step; second++) sum += series[second] || 0;
                }
                return sum / Math.min(step, seconds - from);
            });
        }
        const carry = (series, pick) => {
            let last = null;
            return times.map((from) => {
                const known = series.slice(from, from + step).filter((value) => value !== undefined);
                const shown = known.length ? pick(known) : last;
                if (known.length) last = known[known.length - 1];
                return shown;
            });
        };
        for (const guid of guids) {
            const series = fight.series.get(guid);
            const health = carry(series.health, (known) => Math.min(...known));
            result.players.push({
                name: reader.names.get(guid) || guid, health,
                power: carry(series.power, (known) => known[known.length - 1]),
                powerName: POWERS[series.powerType] || "Power",
                lowest: Math.min(1, ...health.filter((value) => value !== null)),
                deaths: fight.deaths.filter((death) => death.guid === guid).map((death) => LogReader.secondOf(fight, death.time)),
            });
        }
        result.players.sort((a, b) => a.lowest - b.lowest || a.name.localeCompare(b.name));

        const abilities = new Map(), damage = new Map();
        for (const enemy of fight.enemies.values()) damage.set(enemy.name, (damage.get(enemy.name) || 0) + enemy.amount);
        for (const cast of fight.casts) {
            const enemy = fight.enemies.get(cast.guid);
            if (!enemy || cast.time > fight.end) continue;
            const key = enemy.name + "|" + cast.spell;
            if (!abilities.has(key)) abilities.set(key, { enemy: enemy.name, spell: cast.spell, times: [] });
            abilities.get(key).times.push((cast.time - fight.start) / 1000);
        }
        result.abilities = [...abilities.values()].sort((a, b) =>
            damage.get(b.enemy) - damage.get(a.enemy) || a.enemy.localeCompare(b.enemy) || a.times[0] - b.times[0]);
        return result;
    }

    // Whose buffs and debuffs can be looked at: enemies with the most damaged first, then players. Enemies of
    // the same name are one. { name, isEnemy, windows: [{ guid, from, to }] } with the time each was there.
    static targets(reader, fight, withStrangers) {
        const enemies = new Map();
        for (const [guid, enemy] of fight.enemies) {
            if (!enemies.has(enemy.name)) enemies.set(enemy.name, { name: enemy.name, isEnemy: true, amount: 0, windows: [] });
            const target = enemies.get(enemy.name);
            target.amount += enemy.amount;
            target.windows.push({ guid, from: enemy.from, to: fight.isBoss && !enemy.isDead ? fight.end : enemy.to });
        }
        const players = reader.playersIn(fight, withStrangers).map(({ guid }) => ({
            name: reader.names.get(guid) || guid, isEnemy: false, windows: [{ guid, from: fight.start, to: fight.end }],
        }));
        return [...[...enemies.values()].sort((a, b) => b.amount - a.amount),
            ...players.sort((a, b) => a.name.localeCompare(b.name))];
    }

    // How long a target had each buff or debuff, longest first:
    //   { spell, source, share: 0 to 1 of the time it was there, times: how often it was gained, parts: [[from, to]] }
    // parts are in seconds of the fight. With several enemies of a name, they say when any of them had it.
    static uptimes(reader, fight, target, isDebuff) {
        const merge = (parts) => {
            const merged = [];
            for (const [from, to] of parts.sort((a, b) => a[0] - b[0])) {
                const last = merged[merged.length - 1];
                if (last && from <= last[1]) last[1] = Math.max(last[1], to); else merged.push([from, to]);
            }
            return merged;
        };
        const rows = new Map();
        let total = 0;
        for (const { guid, from, to } of target.windows) {
            total += to - from;
            const own = new Map(); // ranks of a spell have different IDs, but are one here
            for (const aura of (reader.auras.get(guid) || new Map()).values()) {
                if (aura.isDebuff !== isDebuff) continue;
                const key = aura.spell + "|" + aura.source;
                for (const part of aura.parts) {
                    const [start, end] = [Math.max(from, part.from), Math.min(to, part.to ?? reader.time)];
                    if (end <= start) continue;
                    if (!own.has(key)) own.set(key, { aura, parts: [] });
                    own.get(key).parts.push([start, end]);
                }
            }
            for (const [key, { aura, parts }] of own) {
                if (!rows.has(key)) rows.set(key, { spell: aura.spell, source: aura.source, time: 0, times: 0, parts: [] });
                const row = rows.get(key), merged = merge(parts);
                row.times += merged.length;
                for (const part of merged) row.time += part[1] - part[0];
                row.parts.push(...merged);
            }
        }
        return [...rows.values()].map(({ spell, source, time, times, parts }) => ({
            spell, source, share: time / total, times,
            parts: merge(parts).map((part) => part.map((at) => (at - fight.start) / 1000)),
        })).sort((a, b) => b.share - a.share || a.spell.localeCompare(b.spell));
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
        if (entry.fields[1] !== this.zone) [this.other, this.bosses] = [null, []];
        this.zone = entry.fields[1];
    },
    ENCOUNTER_START(entry) {
        const fight = this.newFight(entry.fields[1], entry.time, true);
        fight.encounter = Number(entry.fields[0]);
        this.bosses = [...this.bosses.filter((other) => !other.adds && other.encounter !== fight.encounter), fight];
        this.other = null;
    },
    ENCOUNTER_END(entry) {
        const encounter = Number(entry.fields[0]);
        const fight = this.bosses.find((boss) => boss.encounter === encounter) || this.newFight(entry.fields[1], entry.time, true);
        fight.encounter = encounter;
        fight.end = fight.endedAt = entry.time;
        fight.isKill = entry.fields[4] === "1";
        // With another boss still up, the adds are as likely that one's.
        if (fight.isKill && this.bosses.length === 1) {
            fight.adds = new Set(fight.enemies.keys());
            this.dropFinished(entry.time);
        } else {
            this.bosses = this.bosses.filter((boss) => boss !== fight);
        }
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
