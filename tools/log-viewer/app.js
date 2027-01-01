// The page: opens a log, lists its fights, and shows one of them. Names in a log come from other
// players, so they are only ever set as text.
"use strict";

const $ = (id) => document.getElementById(id);
let log = null, selected = null;

function make(tag, text, className) {
    const element = document.createElement(tag);
    if (text !== undefined) element.textContent = text;
    if (className) element.className = className;
    return element;
}

const number = (value) => Math.round(value).toLocaleString();
const withStrangers = () => $("strangers").checked;
const isListed = (fight) => fight.isBoss || log.playersIn(fight, withStrangers()).length > 0;
const percent = (value) => (value * 100).toFixed(1) + "%";

function length(fight) {
    const seconds = Math.round(LogReader.seconds(fight));
    return Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0");
}

function showFights() {
    const items = log.fights.filter(isListed).map((fight) => {
        const button = make("button", undefined, "fight" + (fight === selected ? " selected" : ""));
        const result = fight.isKill === null ? "" : fight.isKill ? "Kill" : "Wipe";
        button.append(make("strong", fight.name), make("span", result, result.toLowerCase()),
            make("small", [fight.zone, fight.isBoss && log.playersIn(fight, false).length + " players", log.recording > 1 && "recording " + fight.recording, new Date(fight.start).toLocaleString(), length(fight)].filter(Boolean).join(", ")));
        button.addEventListener("click", () => { selected = fight; refresh(); });
        return button;
    });
    $("fights").replaceChildren(...(items.length ? items : [make("p", "No fights of your group were found in this file.")]));
}

function showMissed() {
    const rows = selected ? LogReader.missedInterrupts(log, selected, withStrangers()) : [];
    const line = (tag, texts) => {
        const row = make("tr");
        row.append(...texts.map((text) => make(tag, text)));
        return row;
    };
    $("head").replaceChildren(line("th", ["Player", "Time", "Ability", "Result"]));
    $("rows").replaceChildren(...rows.map((row) => line("td", [row.name, Math.floor(row.second / 60) + ":"
        + String(Math.floor(row.second % 60)).padStart(2, "0"), `${row.spell} on ${row.enemy}`, row.reason])));
    $("nothing").hidden = rows.length > 0;
}

function showTable() {
    for (const element of document.querySelectorAll("[data-metric]")) element.hidden = !element.dataset.metric.split(" ").includes($("metric").value);
    if ($("metric").value === "missed") return showMissed();
    const metric = METRICS.find((entry) => entry.key === $("metric").value);
    const rows = selected ? LogReader.table(log, selected, metric.key, withStrangers()) : [];
    const head = make("tr");
    for (const name of ["Player", metric.name, metric.isRate ? "Per second" : "", "Share"]) head.append(make("th", name));
    $("head").replaceChildren(head);
    $("rows").replaceChildren(...rows.flatMap((row) => {
        const line = make("tr");
        const name = make("td"), details = make("details");
        details.append(make("summary", row.name));
        for (const [spell, amount] of row.spells.slice(0, 10)) {
            details.append(make("div", `${spell}: ${number(amount)} (${percent(amount / row.amount)})`, "spell"));
        }
        name.append(details);
        const share = make("td", percent(row.share), "share");
        share.style.setProperty("--share", percent(row.amount / rows[0].amount));
        line.append(name, make("td", number(row.amount)), make("td", metric.isRate ? number(row.rate) : ""), share);
        return [line];
    }));
    $("nothing").hidden = rows.length > 0;
}

// Fills a list of choices, and keeps the chosen one if it is still there.
function fill(select, names) {
    const chosen = select.value;
    select.replaceChildren(...names.map((name) => new Option(name)));
    if (names.includes(chosen)) select.value = chosen;
}

function showView() {
    const view = $("view").value;
    $("title").textContent = selected ? `${selected.name} (${length(selected)})` : "";
    for (const element of document.querySelectorAll("[data-view]")) element.hidden = element.dataset.view !== view;
    if (view === "table") showTable();
    if (!selected || view === "table") return $("chart").replaceChildren();
    if (view === "timeline") return drawTimeline($("chart"), log, selected, withStrangers(), $("what").value);
    const targets = LogReader.targets(log, selected, withStrangers());
    fill($("target"), targets.map((target) => target.name));
    const target = targets.find((entry) => entry.name === $("target").value);
    // What the group puts on enemies are debuffs, and on itself buffs.
    if (target && $("target").dataset.shown !== target.name) $("kind").value = target.isEnemy ? "debuffs" : "buffs";
    $("target").dataset.shown = target ? target.name : "";
    drawUptime($("chart"), log, selected, target, $("kind").value === "debuffs");
}

function refresh() {
    if (!selected || !isListed(selected)) selected = log.fights.find((fight) => fight.isBoss) || log.fights.find(isListed) || null;
    showFights();
    showView();
}

async function open(file) {
    $("status").textContent = `Reading ${file.name}...`;
    $("results").hidden = true;
    const reader = new LogReader(new Date(file.lastModified || Date.now()).getFullYear());
    try {
        await readLog(file, reader, (done) => { $("status").textContent = `Reading ${file.name}: ${percent(done)}`; });
    } catch (error) {
        $("status").textContent = `${file.name} couldn't be read: ${error.message}`;
        return;
    }
    log = reader;
    selected = null;
    $("text").hidden = true;
    $("status").textContent = `${file.name}: ${number(log.lines)} lines`
        + (log.unreadCount ? `, ${number(log.unreadCount)} couldn't be read. See Format check.` : ".");
    $("format").textContent = log.formatReport();
    $("results").hidden = false;
    refresh();
}

async function copyForAddon() {
    const count = exportable(log).length, note = $("copied"), box = $("text");
    if (!count) { note.textContent = "This log has no finished boss fights."; return; }
    box.value = (await exportText(log)).replace(/.{100}/g, "$&\n"); // the game copes better with short lines
    let isCopied = true;
    try { await navigator.clipboard.writeText(box.value); } catch { isCopied = false; }
    box.hidden = isCopied;
    if (!isCopied) box.select();
    note.textContent = (isCopied ? `Copied ${count === 1 ? "1 boss" : count + " bosses"}.` : "Press Ctrl+C to copy the selected text.")
        + " In the game, open Guild Manager, Logging, Add log data, and press Ctrl+V.";
}

for (const metric of METRICS) $("metric").append(new Option(metric.name, metric.key));
$("metric").append(new Option("Missed interrupts", "missed"));
for (const id of ["view", "metric", "what", "target", "kind"]) $(id).addEventListener("change", showView);
let resizing;
window.addEventListener("resize", () => {
    clearTimeout(resizing);
    resizing = setTimeout(() => { if (selected && $("view").value === "timeline") showView(); }, 150);
});
$("copy").addEventListener("click", copyForAddon);
$("strangers").addEventListener("change", refresh);
$("file").addEventListener("change", (event) => { if (event.target.files[0]) open(event.target.files[0]); });
$("example").addEventListener("click", () => open(new File([SAMPLE], "Example")));
document.addEventListener("dragover", (event) => event.preventDefault());
document.addEventListener("drop", (event) => {
    event.preventDefault();
    if (event.dataTransfer.files[0]) open(event.dataTransfer.files[0]);
});
if (location.hash === "#example") $("example").click();
