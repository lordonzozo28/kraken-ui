# Gear Builder: all 15 jobs (BLM + the 14 imports)

Copy `Rinna_100001/` over the phone's `config/addons/luashitacast/Rinna_100001/`. It adds or replaces
`GearBuilder.lua` and `builder/` and never touches a job profile. MD5s are in `Rinna_100001/MD5.txt`.

`switch.lua` is unchanged and lists BLM only, so every other job keeps running its own profile until it is
switched on (`builder/switch.lua`, `{ JOB = 'builder' }`). The rules files are there, ready for the page and for
Try it.

## Checks

Each job's generic engine plus its rules file was compared with the job's own profile in `equiv_job.lua`.
- What it covers: every command and mode, the buffs, what is held, the subjob and the pet, the profile's
  spells, abilities and weapon skills, and pet moves.
- What it compares: every slot, with augments and augment paths, after every handler. Any `/ja` a profile
  queues is compared too.
- What it found: 0 differences for all 15 jobs, and all 5 fallbacks wear what the job's profile wears.

| Job | Source | Steps compared | Differences |
| --- | --- | ---: | ---: |
| BLM | hand (phase 1) | 691,200 (12,800 scenarios) | 0 |
| DRK | Mote | 285,072 | 0 |
| GEO | Mote | 957,696 | 0 |
| PLD | Mote | 110,352 | 0 |
| SAM | Mote | 55,152 | 0 |
| SCH | Mote | 1,409,088 | 0 |
| THF | hand | 164,664 | 0 |
| WAR | hand | 306,360 | 0 |
| DRG | hand | 114,072 | 0 |
| BST | hand | 127,164 | 0 |
| MNK | hand | 146,904 | 0 |
| NIN | hand | 1,054,208 | 0 |
| BRD | hand | 37,200 | 0 |
| PUP | hand | 641,088 | 0 |
| RDM | hand | 14,713,488 | 0 |

`MUTATE=1` (with `MUTATE_ONLY=a-b` to split it across processes; each rule stops at its first difference) turns each rule off in turn and checks that the run notices. Where it does not:
- PLD "Engaged" is unreachable in the profile too, since Offense only has Turtle.
- Some rows put on what is already worn, so turning them off changes nothing:
  - GEO "Stoneskin" and "Dark Magic" (skill tier) are identical to rows above them.
  - GEO's burst row is never reached by the harness.
  - BRD "Song: Gjallarhorn" at midcast follows the precast one.
  - PUP "Weapons for Activate" and "Fast cast (midcast)" do the same.
  - RDM "Saboteur hands": the base enfeebling set already wears Leth. Ganth. +2.

Every other rule of every job is seen.

## Engine pieces the imports added (all generic, all data)

- **New moments:** pet moves; "right after a command" (a mode's or toggle's apply group).
- **Toggles:**
  - Toggles that hold a slot (Hoxne Ampulla). The item is put on once and never swapped out by a set. Options:
    `unlock_to`, `worn_on`, `each_time`.
  - Timed holds (Honor March).
  - Word sets (`dt` / `normal`).
- **Modes and values:**
  - `cycle = false` and `loose = 'next'`.
  - A value's `arg_cmd` (`tauret kraken`).
  - Free-text values (the BST jug).
- **Conditions:**
  - A magic haste estimate (`buff_sum`) and game time.
  - "Target is another player".
  - Worn: one of a list, or an empty slot.
  - Obi for a fixed element.
  - Name starts or ends with.
  - Pet status.
- **Saved weapons:** the held weapons are saved around a cast and put back after (Utsusemi, every BRD cast).
- **Keepers:** PUP's one-press maneuver.
- **Key binds:** only `/bind` and `/unbind`.

Not carried over (they never changed gear): status lines and chat wording.
