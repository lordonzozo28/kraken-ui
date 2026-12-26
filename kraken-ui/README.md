# Kraken UI

A touch interface for FINAL FANTASY XI, built on
[XI on Anything](https://github.com/ff-on-anything/xi-on-anything). It runs on iPhone and iPad,
and on Android handhelds with two screens like the **AYN Thor**. It was made on an iPhone Duo
(folding phone), an iPad and a Thor. It works on a regular iPhone too.

It sends nothing to the game server that the game itself wouldn't send. There's no automation and
no botting, and it doesn't change the game files.

## What you get

- **Three play modes** behind one menu: full touch, a classic on-screen controller, or the plain
  game for a Bluetooth controller. See [The three modes](#the-three-modes).
- **Bands**: swipeable pages of big tiles for your weapon skills, abilities and spells, with
  recast timers, TP glow, skillchain closers and magic burst prompts. The
  [base band](#base-band-every-job-no-setup) sets itself up for every job.
- **Full UI**: the game's menus redrawn for touch. A party rail, targets, chat and bags, plus
  pages for Items, Equipment, Map, Magic, Party, Merits, Records of Eminence, Synthesis, Travel,
  Treasure, Macros and Config. Shops, the auction house, trades and NPC choices open as touch
  windows, and a search finds any page, item or spell.
- **Gear Builder**: pick and compare gear for a set by touch.
- **Trust sets**: save groups of Trusts and call them with one tap.
- **Readout**: your target, its distance and HP, the open skillchain and your last hit.
- **Matte black Touch Controller**: a black dual-analog pad painted as one piece, with 3D sticks,
  quick keys and the band inside a glass screen. See [Touch Controller](#touch-controller).
- **TParty**: party TP and your target's HP% on the game's own windows.
- **Keeps you connected**: the game stays online with the screen locked (iPhone, iPad) or closed
  (Thor).

Kraken UI is two parts:

- **App changes** in this fork's `host/` and `platforms/` folders: the on-screen controls, the
  Kraken UI menu, the layer Full UI draws on, phone, iPad and two-screen layouts, a controller
  remap, and the keepalive. You build the app from this fork the same way you build XI on Anything.
- **Add-ons** in `kraken-ui/ashita/addons`. These are Ashita-style Lua add-ons that run on
  XI on Anything's add-on host: Full UI, the bands, the readout and trust sets.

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

## Touch Controller

The Touch Controller has a **matte black** look, on by default (Layout > Customize > Matte black pad
turns it back to crystal).

- **The pad is one painting**: D-pad, face buttons, two sticks, four quick keys and a wide Type
  key, with the band in a glass screen above them. The keys show icons; the corner buttons are More
  and the mode switch ("UI").
- **3D sticks**: they tilt in layers under your thumb and spring back. A touch in the bottom strip
  of the screen starts no stick, so the iPhone's own swipe up still works.
- **Sideways**: turn the phone and the pad becomes one strip, with the band in its glass.
- **Bands in five tabs**: Fight, Job abilities, Magic, Items and Pet, with big square tiles. A long
  spell list opens as a menu by kind. Only what your character can use right now is shown
  (`/bands all on` shows everything; `/bands` lists the switches).
- **Keyboard**: the bar over the iPhone keyboard has a hide key, and a swipe down on the bar puts the
  keyboard away. A keyboard nobody types into goes away by itself after 4 seconds.
- **Status bar**: the iPhone's clock and Wi-Fi pill are hidden while you play.

Also new across Kraken UI: **Layout > Screen > Large text** for bigger names, timers and HP numbers;
party rows that put the member to heal first in view; and enemy HP bars coloured by whose fight it
is.

## TParty and the recast bars

- **TParty** (`/addon load tparty`) puts each party member's TP and your target's HP% beside the
  game's own party, alliance and target windows. It follows them when you turn or fold the phone.
  `/tparty on | off`, `/tparty tp on | off` and `/tparty target on | off` switch its parts.
- **timersoff** (`/addon load timersoff`) turns off the app's built-in recast bars once, for players
  who use the band's own timers. Config > Addons > timers > On brings them back after a restart.

## AYN Thor and other two-screen handhelds

On an Android handheld with a second screen, Kraken UI splits the game across both.

- **Top screen:** the game, edge to edge, as it looks on a PC. Its picture stays above the
  navigation bar.
- **Bottom screen:** your bands and Full UI's pages, with the Status box at the right.
- **Kraken button** (bottom right corner): opens the Kraken sheet. It has big tiles for Trusts, quick
  actions, Edit band, Gear builder and bands on or off. The Kraken UI menu opens here too.
- **Keyboard button** (left of the Kraken button): opens the game's chat line and the keyboard.
- **Sign-in:** when the game asks for your one-time password, the bottom screen shows a number pad.
- **Stays connected** when you close the Thor or switch apps.

The controller keeps driving the game the whole time: a touch on the bottom screen never takes it
away. Full UI's Touch mode is not offered here, since the game always has the top screen.

To set it up:

1. Build and install the Android app from this fork (see
   [docs/platforms/android.md](../docs/platforms/android.md)).
2. On a Windows PC with `adb`, plug in the Thor and run `tools\thor_addons.ps1`. It copies the
   add-ons over and turns them on. They load the next time the game starts. It takes Ashita's own
   libraries from `C:\Ashita\addons`; pass `-Ashita <folder>` if yours are elsewhere.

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
   On the Thor, `tools\thor_addons.ps1` does this step for you.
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

`tparty` is atom0s's TParty from the Ashita project, changed for the phone. It keeps its own
licence, the GNU GPL version 3 ([tparty/LICENSE.md](ashita/addons/tparty/LICENSE.md)), and its
original credit.

FINAL FANTASY XI is a trademark of Square Enix. This project is not affiliated with or endorsed by
Square Enix.

## Support

Kraken UI is free and stays free. Every feature is in this repository, and nothing is paywalled or
held back for supporters. If it makes the game better for you, you can leave a tip on
[Ko-fi](https://ko-fi.com/lordonzozo). Tips are thanks, not payment: they buy nothing extra.
