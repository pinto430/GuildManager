// The Timeline and Uptime views of a fight. Like the rest of the page, they only ever set names as text.
"use strict";

const GUTTER = 190;       // pixels left of a chart, for names
const RIGHT = 14;
const MOST_ABILITIES = 15; // rows; the rest is only counted
const TIP_PLAYERS = 5;

const clock = (seconds) => Math.floor(seconds / 60) + ":" + String(Math.floor(seconds % 60)).padStart(2, "0");

function svg(tag, attributes, text) {
    const element = document.createElementNS("http://www.w3.org/2000/svg", tag);
    for (const name in attributes) element.setAttribute(name, attributes[name]);
    if (text !== undefined) element.textContent = text;
    return element;
}

// Cuts a text to a width, with the whole text on hover.
function fitted(parent, attributes, text, width) {
    const label = svg("text", attributes, text);
    parent.append(label);
    let length = text.length;
    while (length > 1 && label.getComputedTextLength() > width) label.textContent = text.slice(0, --length).trimEnd() + "…";
    if (length < text.length) label.append(svg("title", {}, text));
    return label;
}

// The next round number.
function niceTop(value) {
    const power = 10 ** Math.floor(Math.log10(Math.max(1, value)));
    return [1, 1.5, 2, 3, 4, 6, 8, 10].map((factor) => factor * power).find((top) => top >= value);
}

// Seconds between the labels of a time axis.
const tickStep = (seconds, width) =>
    [5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600].find((step) => width * step / seconds >= 60) || 7200;

function timeAxis(root, seconds, width, top, bottom) {
    const step = tickStep(seconds, width);
    for (let at = 0; at <= seconds; at += step) {
        const x = GUTTER + at / seconds * width;
        root.append(svg("line", { x1: x, x2: x, y1: top, y2: bottom, class: "grid" }),
            svg("text", { x, y: bottom + 16, class: "axis", "text-anchor": "middle" }, clock(at)));
    }
}

// Draws a fight over time. what is "health" or "power".
function drawTimeline(place, reader, fight, withStrangers, what) {
    place.replaceChildren();
    const full = Math.max(480, place.clientWidth), width = full - GUTTER - RIGHT;
    const data = LogReader.timeline(reader, fight, withStrangers, Math.floor(width / 5));
    const { step, seconds, times } = data, slot = width * step / seconds;
    const left = (index) => GUTTER + times[index] / seconds * width;
    const root = svg("svg", { width: full, class: "chart", tabindex: 0, role: "img",
        "aria-label": "Timeline of the fight. Use the left and right arrow keys to move through it. The same numbers are in the table below." });
    place.append(root);
    let y = 8;
    const marks = svg("g", {});

    for (const [metric, title] of [["damage", "Damage per second"], ["taken", "Taken per second"], ["healing", "Healing per second"]]) {
        const high = Math.max(...data[metric]), top = niceTop(high), height = 64;
        marks.append(svg("line", { x1: GUTTER, x2: full - RIGHT, y1: y + height, y2: y + height, class: "grid" }));
        root.append(svg("text", { x: 0, y: y + 14, class: "name" }, title),
            svg("text", { x: GUTTER - 6, y: y + 9, class: "axis", "text-anchor": "end" }, number(top)),
            svg("text", { x: GUTTER - 6, y: y + height, class: "axis", "text-anchor": "end" }, "0"));
        data[metric].forEach((value, index) => {
            const tall = value / top * height, wide = Math.min(24, Math.max(1, slot - 2)), round = Math.min(4, wide / 2, tall);
            if (!(tall > 0)) return;
            const x = left(index) + (slot - wide) / 2, base = y + height;
            marks.append(svg("path", { class: metric, d: `M${x},${base}v${round - tall}q0,${-round} ${round},${-round}`
                + `h${wide - 2 * round}q${round},0 ${round},${round}v${tall - round}z` }));
        });
        y += height + 18;
    }

    const heading = (text) => { root.append(svg("text", { x: 0, y: y + 12, class: "name" }, text)); y += 22; };
    if (data.players.length) heading(what === "health" ? "Health, lowest first" : "Mana, rage or energy");
    for (const player of data.players) {
        const height = 30, values = player[what], base = y + height;
        const note = what === "health" ? (player.deaths.length ? "died" : "lowest " + Math.round(player.lowest * 100) + "%") : player.powerName;
        fitted(root, { x: 0, y: y + 14, class: "label" }, player.name, GUTTER - 10);
        root.append(svg("text", { x: 0, y: y + 27, class: "axis" }, note));
        marks.append(svg("line", { x1: GUTTER, x2: full - RIGHT, y1: base, y2: base, class: "grid" }));
        let path = "", first = null;
        values.forEach((value, index) => {
            if (value === null) return;
            const at = base - value * (height - 3);
            path += first === null ? `M${left(index)},${at}` : `V${at}`;
            if (first === null) first = left(index);
            path += `H${index + 1 < times.length ? left(index + 1) : full - RIGHT}`;
        });
        if (first !== null) {
            marks.append(svg("path", { class: "area " + what, d: `${path}V${base}H${first}z` }), svg("path", { class: "line " + what, d: path }));
        }
        for (const death of player.deaths) {
            const x = GUTTER + death / seconds * width;
            marks.append(svg("path", { class: "death", d: `M${x - 4},${base - 9}l8,8m0,-8l-8,8` }),
                svg("text", { x: x + 8, y: base - 2, class: "axis" }, "died"));
        }
        y += height + 8;
    }

    const shown = data.abilities.slice(0, MOST_ABILITIES);
    if (shown.length) { y += 6; heading("Enemy abilities"); }
    const enemies = new Set(shown.map((ability) => ability.enemy));
    for (const ability of shown) {
        const middle = y + 10;
        fitted(root, { x: 0, y: y + 14, class: "label" }, enemies.size > 1 ? `${ability.enemy}: ${ability.spell}` : ability.spell, GUTTER - 10);
        marks.append(svg("line", { x1: GUTTER, x2: full - RIGHT, y1: middle, y2: middle, class: "grid" }));
        for (const time of ability.times) marks.append(svg("circle", { class: "cast", cx: GUTTER + time / seconds * width, cy: middle, r: 5 }));
        y += 22;
    }
    const rest = data.abilities.length - shown.length;
    if (rest) { root.append(svg("text", { x: 0, y: y + 14, class: "axis" }, `and ${rest} more in the table below`)); y += 22; }

    timeAxis(root, seconds, width, 8, y);
    root.append(marks);
    root.setAttribute("height", y + 24);

    const cross = svg("line", { y1: 8, y2: y, class: "cross", visibility: "hidden" });
    const tip = make("div", undefined, "tip");
    tip.hidden = true;
    root.append(cross);
    place.append(tip);
    const castsAt = (index) => data.abilities.flatMap((ability) => ability.times
        .filter((time) => Math.min(times.length - 1, Math.floor(time / step)) === index).map(() => ability));
    let current = -1;
    function point(index) {
        current = Math.max(0, Math.min(times.length - 1, index));
        const x = left(current) + slot / 2;
        cross.setAttribute("x1", x);
        cross.setAttribute("x2", x);
        cross.setAttribute("visibility", "visible");
        const row = (value, name, kind) => {
            const line = make("div");
            line.append(make("i", "", kind), make("b", value), " " + name);
            return line;
        };
        const low = data.players.filter((player) => player[what][current] !== null)
            .sort((a, b) => a[what][current] - b[what][current]);
        tip.replaceChildren(make("div", clock(times[current]) + (step > 1 ? " to " + clock(Math.min(seconds, times[current] + step)) : ""), "quiet"),
            row(number(data.damage[current]), "damage per second", "damage"), row(number(data.taken[current]), "taken per second", "taken"),
            row(number(data.healing[current]), "healing per second", "healing"),
            ...low.slice(0, TIP_PLAYERS).map((player) => row(Math.round(player[what][current] * 100) + "%", player.name, what)),
            ...[...new Set(castsAt(current))].slice(0, 6).map((ability) => row(ability.spell, ability.enemy, "cast")));
        tip.hidden = false;
        tip.style.left = Math.max(0, x + 14 + tip.offsetWidth > full ? x - 14 - tip.offsetWidth : x + 14) + "px";
    }
    const away = () => { tip.hidden = true; cross.setAttribute("visibility", "hidden"); };
    root.addEventListener("pointermove", (event) => {
        const box = root.getBoundingClientRect(), x = event.clientX - box.left - GUTTER;
        if (x < 0) return away();
        tip.style.top = Math.max(0, event.clientY - box.top + 12) + "px";
        point(Math.floor(x / slot));
    });
    root.addEventListener("pointerleave", away);
    root.addEventListener("blur", away);
    root.addEventListener("keydown", (event) => {
        const move = { ArrowLeft: -1, ArrowRight: 1 }[event.key];
        if (!move) return;
        event.preventDefault();
        tip.style.top = "8px";
        point(current + move);
    });

    // The same as a table, made when it is opened.
    const details = make("details"), box = make("div", undefined, "wide");
    details.append(make("summary", "Show as a table"), box);
    details.addEventListener("toggle", () => {
        if (!details.open || box.firstChild) return;
        const table = make("table"), head = make("tr");
        for (const name of ["Time", "Damage", "Taken", "Healing", ...data.players.map((player) => player.name), "Enemy abilities"]) head.append(make("th", name));
        table.append(head);
        times.forEach((time, index) => {
            const line = make("tr");
            for (const text of [clock(time), number(data.damage[index]), number(data.taken[index]), number(data.healing[index]),
                ...data.players.map((player) => player[what][index] === null ? "" : Math.round(player[what][index] * 100) + "%"),
                castsAt(index).map((ability) => `${ability.enemy}: ${ability.spell}`).join(", ")]) line.append(make("td", text));
            table.append(line);
        });
        box.append(table);
    });
    place.append(details);
}

// Draws how long a target had each buff or debuff, and when.
function drawUptime(place, reader, fight, target, isDebuff) {
    place.replaceChildren();
    const rows = target ? LogReader.uptimes(reader, fight, target, isDebuff) : [];
    if (!rows.length) {
        place.append(make("p", target ? `${target.name} had no ${isDebuff ? "debuffs" : "buffs"} in this fight.` : "Nobody was seen in this fight.", "quiet"));
        return;
    }
    const seconds = Math.max(1, (fight.end - fight.start) / 1000);
    const table = make("table", undefined, "uptime"), head = make("tr");
    for (const name of [isDebuff ? "Debuff" : "Buff", "From", `When (0:00 to ${clock(seconds)})`, "Uptime", "Times"]) head.append(make("th", name));
    table.append(head);
    for (const row of rows) {
        const line = make("tr"), when = make("td"), strip = make("div", undefined, "strip");
        for (const [from, to] of row.parts) {
            const part = make("span");
            part.style.left = from / seconds * 100 + "%";
            part.style.width = `max(2px, ${(to - from) / seconds * 100}% - 1px)`;
            part.title = `${row.spell}: ${clock(from)} to ${clock(to)}`;
            strip.append(part);
        }
        when.append(strip);
        line.append(make("td", row.spell), make("td", row.source), when, make("td", percent(row.share)), make("td", number(row.times)));
        table.append(line);
    }
    place.append(table);
}
