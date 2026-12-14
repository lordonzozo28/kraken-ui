# Kraken UI

A touch interface for FINAL FANTASY XI on iPhone and iPad, built on
[XI on Anything](https://github.com/ff-on-anything/xi-on-anything). It was made on an iPhone Duo
(folding phone) and an iPad. It works on a regular iPhone too.

Kraken UI is two parts:

- **App changes** in this fork's `host/` folder. They add the on-screen controls, the Kraken UI menu,
  the layer Full UI draws on, phone and iPad layouts, a controller remap, and the lock-screen keepalive.
  You build the app from this fork the same way you build XI on Anything.
- **Add-ons** in `kraken-ui/ashita/addons`. These are Ashita-style Lua add-ons that run on
  XI on Anything's add-on host: Full UI, the bands, the readout and trust sets.

It sends nothing to the game server that the game itself wouldn't send. There's no automation and
no botting, and it doesn't change the game files.

## The three modes

Kraken UI has one menu, the **Kraken UI menu**. It is the only place to change modes. To open it:

- tap the **Kraken button**, or
- hold **three fingers** still on the screen. This works in every mode, including Game.

| Mode | What you see |
| --- | --- |
| **Touch** | Full UI: the game picture with tappable chips, pages (Items, Equipment, Map, Magic...), and a pad in a drawer. When a game menu opens (an NPC, a shop, quests), the touch pad slides in for it and slides back out when the menu closes. |
| **Touch Controller** | The classic on-screen controller and bands over the game's own menus. |
| **Game** | Only the game and its own menus, for a Bluetooth controller. Nothing of Kraken UI is drawn. |

**A real controller works in every mode.** Press any button and the on-screen pad steps aside.
Touch the screen and it comes back. Connecting a controller never switches modes or opens a pop-up.

Typed commands do the same things: `/ui` lists the modes, `/ui touch`, `/ui pad` and `/ui game`
switch, and `/ui menu` opens the menu.

## Base band: every job, no setup

`baseband` is one band that works for every job. On login and on every job change it reads from the
game what you can do right now and lays it out in pages you swipe through:

- **WS**: the weapon in hand's weapon skills, best first. They turn gold at 1000 TP, and the ones that
  would close the skillchain on your target glow and name what they make.
- **ABILITY**: your job abilities at your main and sub levels. SP abilities take two presses.
- **PET, PACTS, READY, ROLLS, DANCE, RUNES, ARTS**: when your jobs have them.
- **SKY**: elemental nukes as one field. Drag to pick the element and tier, tap CAST.
- **HEAL, BUFF, DEBUFF, DARK, DIVINE, AVATAR, NINJUTSU, SONGS, BLUE, INDI, GEO**: your spells by kind,
  the two best tiers of each.

A mage opens on its main magic, everyone else on WS. Burst nodules rise when your main or sub job can
burst the chain. There are no lists to fill in and no gear profile to write: a new level, spell or
weapon changes the band by itself. If you use LuAshitacast, your profile still swaps as you act.

It draws in the Kraken UI band on iPhone, iPad, Mac and Android, and as a window in Ashita on PC.
Load it with `/addon load baseband` (or add that line to `scripts/default.txt`). `/band` lists the
pages; `/band hide BUFF`, `/band cols 5` and `/band off BLM` (to use another band for a job) are there
too.

## Install

1. Build and install the app from this fork (see [docs/building.md](../docs/building.md) and
   [docs/platforms](../docs/platforms)). Upstream's iOS steps work unchanged.
2. Copy the folders in `kraken-ui/ashita/addons` into the app's `ashita/addons` folder (see
   [docs/addons.md](../docs/addons.md) for where that is).
3. Start the game. Full UI loads with the other add-ons. Hold three fingers on the screen to pick
   a mode.

Some window names and map tables come from your own game install. `tools/build.py` generates them
at build time from the FFXI folder you point it at, so this repository contains none of
Square Enix's files.

## Tests

```bash
bash tools/fullui_preview/suite.sh
```

This runs the add-ons headless against recorded screens, plus the host's C tests. No game or device
is needed. A few checks also read your game install.

## Credits and licence

MIT, the same as XI on Anything (see [LICENSE](../LICENSE)). Some data tables are adapted from other
projects and keep their own notices: Superwarp (BSD), Windower's augment data (BSD), Windower's
SkillChains data (BSD) and atom0s's XiPackets.

FINAL FANTASY XI is a trademark of Square Enix. This project is not affiliated with or endorsed by
Square Enix.

## Support

Kraken UI is free and stays free. Every feature is in this repository, and nothing is paywalled or
held back for supporters. If it makes the game better for you, you can leave a tip on
[Ko-fi](https://ko-fi.com/lordonzozo). Tips are thanks, not payment: they buy nothing extra.
