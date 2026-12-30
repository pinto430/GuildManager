// A made-up log in the documented format, for the example button and the tests.
"use strict";
const SAMPLE = (() => {
    const anna = 'Player-1-0A,"Anna Stone",0x511,0x0', bert = 'Player-1-0B,"Bert Hill",0x512,0x0';
    const boss = 'Creature-0-1-2-3-4-5F,"Kirtonos, the Herald",0x10a48,0x0', wolf = 'Pet-0-1-2-3-4-6A,"Wolf",0x1111,0x0';
    const none = '0000000000000000,nil,0x80000000,0x80000000';
    const advanced = (unit, owner) => [unit, owner || "0000000000000000", "900,1000,50,10,300,0,1,40,100,0,1.5,-2.5,476,3.1,60"].join(",");
    const lines = [
        "COMBAT_LOG_VERSION,20,ADVANCED_LOG_ENABLED,1,BUILD_VERSION,1.60.1,PROJECT_ID,1",
        'ZONE_CHANGE,289,"Scholomance",1',
        `SWING_DAMAGE,${bert},Creature-0-1-2-3-4-70,"Rat",0x10a48,0x0,${advanced("Player-1-0B")},100,120,-1,1,0,0,0,nil,nil,nil`,
        'ENCOUNTER_START,451,"Kirtonos, the Herald",1,5,289',
        `SPELL_DAMAGE,${anna},${boss},133,"Fireball",0x4,${advanced("Player-1-0A")},6000,6100,-1,4,0,0,0,1,nil,nil`,
        `SPELL_PERIODIC_DAMAGE,${anna},${boss},133,"Fireball",0x4,${advanced("Player-1-0A")},1000,1000,-1,4,0,0,0,nil,nil,nil`,
        `SWING_DAMAGE,${bert},${boss},${advanced("Player-1-0B")},4000,4400,-1,1,0,0,0,nil,nil,nil`,
        `SWING_DAMAGE_LANDED,${bert},${boss},${advanced("Creature-0-1-2-3-4-5F")},4000,4400,-1,1,0,0,0,nil,nil,nil`,
        `SWING_DAMAGE,${wolf},${boss},${advanced("Pet-0-1-2-3-4-6A", "Player-1-0B")},1000,1000,-1,1,0,0,0,nil,nil,nil`,
        `SWING_DAMAGE,${boss},${anna},${advanced("Creature-0-1-2-3-4-5F")},700,900,-1,1,0,0,0,nil,nil,nil`,
        `SPELL_HEAL,${bert},${anna},2050,"Heal",0x2,${advanced("Player-1-0A")},800,800,300,0,nil`,
        `SPELL_INTERRUPT,${bert},${boss},6552,"Pummel",0x1,12889,"Curse of Tongues",32`,
        `UNIT_DIED,${none},${anna},0`,
        'ENCOUNTER_END,451,"Kirtonos, the Herald",1,5,1,20000',
    ];
    return lines.map((line, index) => `12/30/2026 20:15:${String(index * 2 + 10)}.500  ${line}`).join("\r\n") + "\r\n";
})();
