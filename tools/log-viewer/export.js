// Boss fights as text for the addon, which can't read the log itself. Its Logging/LogData.lua reads this.
//
// The text is "GML1:", then Base64 of zlib-compressed JSON: { v: 1, f: [fight] }. A fight is
//   { e: encounter ID, n: name, at: when it ended in seconds since 1970, l: length in seconds,
//     s: seconds per column, d, t, h: damage, damage taken and healing per second, for each column,
//     p: players [{ n: name, h: health, w: mana, rage or energy, k: which of those, m: lowest health in %,
//        x: [seconds of deaths] }], lowest health first,
//     a: enemy abilities [{ n: enemy, s: spell, t: [seconds] }],
//     m: missed interrupts [{ n: player, s: ability, e: enemy, r: what came of it, t: seconds }],
//     u: buffs and debuffs [{ n: whose, b: 1 for an enemy, r: [{ s: spell, f: from, d: 1 for a debuff,
//        p: uptime in %, c: times gained, w: [from, to, from, to, ... in seconds] }] }] }
// h and w of a player have a letter per column, from A for 0% in steps of 2% to y for 100%, or - if unknown.
"use strict";

const EXPORT_COLUMNS = 100, EXPORT_FIGHTS = 40, EXPORT_ABILITIES = 15, EXPORT_ENEMIES = 4, EXPORT_PARTS = 40, EXPORT_MISSED = 80;
const LEVELS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxy";

function exportFight(reader, fight) {
    const line = LogReader.timeline(reader, fight, false, EXPORT_COLUMNS);
    const whole = (values) => values.map(Math.round), tenth = (value) => Math.round(value * 10) / 10;
    const letters = (values) => values.map((value) => value === null ? "-" : LEVELS[Math.round(value * 50)]).join("");
    const isLarge = line.players.length > 5; // a raid has many more buffs than fit
    const rows = (target, isDebuff, most) => LogReader.uptimes(reader, fight, target, isDebuff).slice(0, most).map((row) => ({
        s: row.spell, f: row.source, d: isDebuff ? 1 : undefined, p: Math.round(row.share * 100), c: row.times,
        w: row.parts.slice(0, EXPORT_PARTS).flat().map(tenth),
    }));
    const targets = LogReader.targets(reader, fight, false);
    const wanted = [...targets.filter((target) => target.isEnemy).slice(0, EXPORT_ENEMIES), ...targets.filter((target) => !target.isEnemy)];
    return {
        e: fight.encounter, n: fight.name, at: Math.round(fight.endedAt / 1000), l: line.seconds, s: line.step,
        d: whole(line.damage), t: whole(line.taken), h: whole(line.healing),
        p: line.players.map((player) => ({
            n: player.name, h: letters(player.health), w: letters(player.power), k: player.powerName,
            m: Math.round(player.lowest * 100), x: player.deaths,
        })),
        a: line.abilities.slice(0, EXPORT_ABILITIES).map((ability) => ({
            n: ability.enemy, s: ability.spell, t: ability.times.slice(0, EXPORT_COLUMNS).map(tenth),
        })),
        m: LogReader.missedInterrupts(reader, fight, false).slice(0, EXPORT_MISSED).map((entry) => ({
            n: entry.name, s: entry.spell, e: entry.enemy, r: entry.reason, t: tenth(entry.second),
        })),
        u: wanted.map((target) => ({
            n: target.name, b: target.isEnemy ? 1 : undefined,
            r: target.isEnemy ? [...rows(target, true, 12), ...rows(target, false, 4)]
                : [...rows(target, false, isLarge ? 5 : 10), ...rows(target, true, isLarge ? 3 : 5)],
        })).filter((target) => target.r.length),
    };
}

// The bosses of a log that have ended, the latest ones if there are very many.
const exportable = (reader) => reader.fights.filter((fight) => fight.isBoss && fight.isKill !== null).slice(-EXPORT_FIGHTS);

async function exportText(reader) {
    const json = JSON.stringify({ v: 1, f: exportable(reader).map((fight) => exportFight(reader, fight)) });
    const packed = new Blob([json]).stream().pipeThrough(new CompressionStream("deflate")); // that is zlib
    const bytes = new Uint8Array(await new Response(packed).arrayBuffer());
    let binary = "";
    for (let start = 0; start < bytes.length; start += 8192) binary += String.fromCharCode(...bytes.subarray(start, start + 8192));
    return "GML1:" + btoa(binary);
}
