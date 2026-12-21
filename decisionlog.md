# Development decisions

Updated: 2026-12-21

## Current checkpoint
Pre-alpha Godot 4 typing roguelite. README confirms 4 weapons, 3 effects, 2 reactions, 29 run upgrades, priority enemies, elite and boss. Latest discussed milestone is PR #4 (clustered hordes); its gameplay still needs a player test.

## Accepted decisions
- Typing powers combat; correct input triggers attacks.
- Normal enemy HP stays fixed per type, not scaled by wave or elapsed time. Tough enemy types retain distinct HP and mechanics.
- Scale difficulty through larger, denser hordes. Spawn compact packs/pulses rather than a steady trickle; occasional opposing fronts. Do not reduce hordes merely because a run fails.
- Strengthen in-run damage and crowd coverage together: piercing, multishot, chains, explosions and elemental reactions. Later ranks should feel increasingly powerful; cards show actual gains.
- Offer damage and crowd coverage choices when eligible. Latest reported implementation: 29 cards including 11 damage cards; pulses up to 100 enemies in wave 9 and 120 in wave 10.
- Preserve wave XP totals during horde changes. No automatic between-wave healing.
- Keep priority and boss mechanics intact; maintain readable combat even with dense effects.
- shatAAAAp! demo is a reference for horde pulses and upgrade curves, not a source of exact balance targets.

## Playtest history
- Initial run: died wave 7, level 9, 120 kills, 81 WPM.
- Fixed HP/larger hordes: died wave 7, 131 kills, 76 WPM.
- Stronger crowd upgrades: reached wave 9; player reported stronger attacks but insufficient coverage and health.
- After stronger rank scaling: cleared all 10 waves, level 16, 1004 kills, 72 WPM, 95.4% accuracy, 42 HP remaining.
- Clustered horde update followed that clear; no subsequent player result recorded.

## Next development stage
1. Playtest clustered hordes, especially waves 7–10: reaction propagation, damage growth, readability and performance.
2. Polish combat feedback: distinguish weapon impacts, deaths, Shatter and Overload.
3. Add run/build summary with weapons, upgrade ranks and damage contributions.
4. Prototype an authored story encounter: typed narrative, final warning (e.g. “Here they are. Are you ready?”), completion triggers horde and random combat words, then narrative resumes. Story controls encounter timing and composition; survival uses escalating waves. Important narrative should not compete with active combat.
5. Later: permanent progression and final difficulty tuning. Fresh profiles should find waves 3–4 very difficult without permanent upgrades. Candidate upgrades: starting damage/HP/armor, rerolls, banishes, extra choices, starting loadouts and unlocks. These are ideas, not approved implementations.

## Handoff notes
Prioritize satisfying combat before final balance. Do not add between-wave healing. Do not implement permanent upgrades yet. The latest reported PR details and test results are historical conversation records; recheck source and run tests before further code changes. This log is a documentation-only checkpoint.

## 2026-12-21 — Spread pulse ranks and steer crowds laterally
All four baseline suites passed on Godot 4.8. A 32 px trial broke adjacency. Centered rows at 28 px retain neighbors while widening entry and splitting two of three late pulses. Pulse suite passed including width and Shatter. No blocker. Profile neighbor cost in step 5 after feedback work.

## 2026-12-21 — Layer weapon cues and distinct reaction bursts
Weapon-colored impacts, death sparks, bounded waves and synthesized voices distinguish bursts. F6 scales secondary feedback and shake while keeping attack lines. Crowd checks passed. Headless playback skipped after shutdown leaks. Listening and readability remain manual. Next audit ranks.

## 2026-12-21 — Pair status and spread cards with weapon bonuses
Reviewed 29 cards. Retained growing multipliers and added base damage before scaling, pierce and pellets to offset narrower spread and chance-only picks. Clarified caps and wording. Rank 77 and combat 322 passed. No blocker. Tune only after playtests. Next track sources.

## 2026-12-21 — Report effective damage, lethal sources and ordered picks
Count post-lock HP loss once. Assign splash to pistol, ticks to Burn and purges to commands. Both outcomes share typing metrics and Tab history. Summary and combat suites passed including repeated queue drain and overkill. No blocker. Next benchmark dense play.

## 2026-12-21 — Bound neighbor searches and reuse area hit indices
Godot 4.8 headless, 336 bodies over 20 steps and 12 overlapping areas. Grid and reverse indexed hits with one shield lookup cut sampled movement 14019 to 3154 us and burst 82007 to 10528 us. Both dealt 1152. Crowd 322 passed. No blocker. Synthetic timing excludes rendering. Next verify launch and regressions.

## 2026-12-21 — Freeze combat on death and verify core regression paths
Stopped post-death hits, isolated visual randomness, compacted particles while retaining XP and documented controls. Added overlap, death, Tab, F6 and XP checks. Corrected test assumption that cosmetic sparks carried XP. Godot 4.8 full headless suite passed (combat 322, pulses 25331, ranks 77, balance 1000 plans, summary and profile). Main scene ran 180 frames with exit 0. No implementation blocker. Local commits use Codex identity because Git lacked one. Next human test waves 7-10, audio, typing latency and both outcomes before story work.
