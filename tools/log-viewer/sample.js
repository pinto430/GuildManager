// A made-up log in the game's format, for the example button and the tests.
"use strict";
const SAMPLE = (() => {
    const anna = 'Player-1-0A,"Anna-Stone-PvP-US",0x511,0x80000000', bert = 'Player-1-0B,"Bert-Hill-PvP-US",0x512,0x80000000';
    const stranger = 'Player-1-0C,"Cora-Lake-PvP-US",0x518,0x80000000', rat = 'Creature-0-1-2-3-4-70,"Rat",0x10a48,0x80000000';
    const boss = 'Creature-0-1-2-3-4-5F,"Kirtonos, the Herald",0x10a48,0x80000000', wolf = 'Pet-0-1-2-3-4-6A,"Wolf",0x1111,0x80000000';
    const none = '0000000000000000,nil,0x80000000,0x80000000';
    const header = "COMBAT_LOG_VERSION,22,ADVANCED_LOG_ENABLED,1,BUILD_VERSION,1.60.1,PROJECT_ID,18";
    const advanced = (unit, owner) => [unit, owner || "0000000000000000",
        "900,1000,50,10,300,0,0,0,1,40,100,0,1.50,-2.50,476,3.1000,60"].join(",");
    const swing = (source, target, unit, amount) => `SWING_DAMAGE,${source},${target},${unit},${amount},1,0,0,0,nil,nil,nil`;
    const lines = [
        ["15:10", header],
        ["15:12", 'ZONE_CHANGE,289,"Scholomance",1'],
        ["15:14", swing(bert, rat, advanced("Player-1-0B"), "100,120,-1")],
        ["15:16", 'ENCOUNTER_START,451,"Kirtonos, the Herald",1,5,289'],
        ["15:17", `SPELL_AURA_APPLIED,${anna},${boss},12654,"Ignite",0x4,DEBUFF`],
        ["15:18", `SPELL_DAMAGE,${anna},${boss},133,"Fireball",0x4,${advanced("Creature-0-1-2-3-4-5F")},6000,6100,-1,4,0,0,0,1,nil,nil,ST`],
        ["15:20", `SPELL_PERIODIC_DAMAGE,${anna},${boss},133,"Fireball",0x4,${advanced("Creature-0-1-2-3-4-5F")},1000,1000,-1,4,0,0,0,nil,nil,nil,ST`],
        ["15:21", `SPELL_AURA_REFRESH,${bert},${bert},6673,"Battle Shout",0x1,BUFF`], // had it before the log began
        ["15:22", swing(bert, boss, advanced("Player-1-0B"), "4000,4400,-1")],
        ["15:22", swing(bert, boss, advanced("Creature-0-1-2-3-4-5F"), "4000,4400,-1").replace("DAMAGE", "DAMAGE_LANDED")],
        ["15:24", swing(wolf, boss, advanced("Pet-0-1-2-3-4-6A", "Player-1-0B"), "1200,1200,200")], // 200 too much
        ["15:25", `SPELL_ABSORBED,${boss},${anna},${bert},10901,"Power Word: Shield",0x2,200,900,nil`],
        ["15:26", swing(boss, anna, advanced("Creature-0-1-2-3-4-5F"), "700,900,-1")],
        ["15:26", `SPELL_AURA_REMOVED,${bert},${bert},6673,"Battle Shout",0x1,BUFF`],
        ["15:27", `SPELL_AURA_REMOVED,${anna},${boss},12654,"Ignite",0x4,DEBUFF`],
        ["15:28", `SPELL_CAST_SUCCESS,${boss},${none},12889,"Curse of Tongues",0x20,${advanced("Creature-0-1-2-3-4-5F")}`],
        ["15:28", `SPELL_HEAL,${bert},${anna},2050,"Heal",0x2,${advanced("Player-1-0A")},800,800,300,0,nil`],
        ["15:30", `SPELL_INTERRUPT,${bert},${boss},6552,"Pummel",0x1,12889,"Curse of Tongues",32`],
        ["15:31", `SPELL_CAST_SUCCESS,${bert},${boss},6552,"Pummel",0x1,${advanced("Player-1-0B")}`],
        ["15:31", `SPELL_MISSED,${bert},${boss},6552,"Pummel",0x1,PARRY,nil,ST`],
        ["15:32", `ENVIRONMENTAL_DAMAGE,${none},${anna},${advanced("Player-1-0A")},Falling,250,250,0,1,0,0,0,nil,nil,nil`],
        ["15:32", `UNIT_DIED,${none},${bert},1`], // Feign Death
        ["15:34", `UNIT_DIED,${none},${anna},0`],
        ["15:36", 'ENCOUNTER_END,451,"Kirtonos, the Herald",1,5,1,20000'],
        ["20:00", header], // of a second recording, before the last event of the first one
        ["15:40", swing(stranger, rat, advanced("Player-1-0C"), "50,50,-1")],
        ["20:05", swing(anna, rat, advanced("Player-1-0A"), "100,100,-1")],
        ["20:08", swing(stranger, rat, advanced("Player-1-0C"), "300,300,-1")],
        ["20:09", swing(anna, rat, advanced("Player-1-0A"), "100,100,-1")],
        ["25:00", swing(anna, rat, advanced("Player-1-0A"), "200,200,-1")],
    ];
    return lines.map(([time, text]) => `12/30/2026 20:${time}.500-5  ${text}`).join("\r\n") + "\r\n";
})();
