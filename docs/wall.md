# The wall

One window that shows several games. Each game is still a program of its
own, so one that crashes takes nothing else down. It is a prototype and
runs on macOS only.

## From the launcher

With two accounts or more, tick **Show all games in one window** under the
list of accounts. Games you start from then on share a window. Closing it
closes all of its games. If it crashes and does not come back, **Open the
window** brings it back with the games that still run.

Restart on a game's tile signs in and starts the game again. The launcher
comes forward only if it needs a password or a code, or if the start fails.

## By hand

Build it with `python3 tools/build_posix.py wall`, then start it:

```bash
build/wall --name main
```

Start each game with `FFXI_WALL=<wall>:<key>`. The key names the game's
tile, so give each account its own:

```bash
FFXI_WALL=main:alice build/host64 --game <FFXI folder> --server <name>
```

The order does not matter. A game with no wall for 10 seconds opens its own
window, and goes back into the wall once there is one.

## The active game

The active game is the large one, with a bright border. It gets the keyboard
and the mouse, and it is the only one you hear. The others are small, beside
it or below it, wherever the large picture loses less. They are drawn at the
size they are shown, which takes less memory.

| Keys | |
| --- | --- |
| Ctrl+<code>&#96;</code> | Next game |
| Ctrl+Shift+<code>&#96;</code> | Previous game |
| Cmd+1 to Cmd+9 | That game |
| Cmd+B | Input to every game, on or off |
| Cmd+Return | One large game, or all the same size |

A click on another game makes it the active, large one. That click does not reach the game.
Keys still held are released in the old game first.

Change a key with `--key next=ctrl+tab`. The names are `next`, `previous`,
`layout`, `all` and `game`. `all` is input to every game. `game` takes only the
modifiers, such as `--key game=ctrl+alt`. macOS may use Cmd+<code>&#96;</code> itself.

## Input to every game

Cmd+B sends all you type, click and scroll to every game at once, until you
press it again. All borders turn orange meanwhile. A click lands at the same
spot in each game. You still hear only the active one, and a click on a small
game still only makes it the active one.

## When something goes wrong

| What happens | What you see |
| --- | --- |
| A game crashes | Its last picture, dimmed, with Restart and Close. If it was the active game, no game gets input until you choose one. |
| A game freezes | After 5 seconds: Wait, or Force restart. The wall never ends a game by itself. |
| The wall crashes | The games play on. A new wall gets them back in the same places. The launcher opens one by itself. |
| You close the wall | Every game in it is closed at once, without logging out. |

Without the launcher, Restart needs `--restart <program>`. The wall runs it with the tile's key,
and it starts the game again with the same `FFXI_WALL`. Without it the tile
offers only Close.

## How it works

- `host/wall/wall_game.m` is the game's side. The game draws into one of
  three pictures both programs can see (IOSurface).
- `host/wall/main.c` is the wall. It copies each new picture and gives the
  game's back, so a tile keeps its last picture after a crash.
- `host/wall/link.h` lists the messages between them.
- `launcher/src-tauri/src/wall.rs` starts the wall with `--launcher`. The
  wall then prints `restart <key>` and `closed`, and reads `closing <key>`,
  `failed <key>` and `idle` from standard input. It ends with its last game.
- A game never waits long for the wall, and the wall never waits for a game.

## Not done yet

- Gamepads.
- Windows and Linux.

## Tests

`python3 tools/build_posix.py walltest` tests the layouts and the order of
games. For live tests, `--background --commands` opens no window and reads
commands from standard input. `command()` in `main.c` lists them.
