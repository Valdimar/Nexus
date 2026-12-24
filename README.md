# Nexus

The manager for Valdimar's nui addons: GearGrid, Attainment, GearLens, PREMAforge, LimbusLedger,
Ailment, Skillchains (3.2+), and any later addon that carries `nexus_client.lua`.

**Author:** Valdimar @ Phoenix  **Version:** 1.8 (test version, untested in game)  **Commands:** `//nx`, `//nexus`

## What it fixes

nui draws every addon's windows through one shared hook, and normally it draws them in the order the
addons joined it: whatever loaded later covers whatever loaded earlier. A frame's title sits a little
above the frame, so a window placed just under another one gets its title cut off by the other
window's bottom edge. Which window wins depends on load order, not on where the windows are.

Nexus's DLL carries a newer revision of that shared hook. Once it's loaded, it draws **all** the nui
addons (theirs too, without rebuilding them) in an order Nexus picks:

- **Where two windows overlap, the lower one is drawn on top**, so its title shows.
- **The window under the mouse comes to the top** after the mouse rests on it for 0.35 s, so its hover
  box (GearGrid's tooltip, GearLens's breakdown, Attainment's details) isn't hidden under a neighbour.
  It goes back when the mouse leaves. `//nx hover off` turns this off.
- **Pins:** `//nx top <addon>` keeps an addon on top, `//nx bottom <addon>` underneath, `//nx auto
  <addon>` goes back to the rules above.
- Nexus's own panel (and its minimized bar) is ordered like any other window: a window just under it
  is drawn over it, so its title shows; hovering the panel brings it up.

- **Docking (1.1):** an addon can ask Nexus where the other windows are, so it can snap to their
  edges and follow them when they move. Ailment 1.5 is the first that does (`//ail dock`, or drag
  it against another window). See "Window sharing" below.

Nothing leaves or rejoins nui to do this, so no window blinks. Addons that don't carry
`nexus_client.lua` (other people's nui addons) keep nui's usual order, under the managed ones.
Unloading Nexus gives the drawing back to the other addons, in nui's usual order.

## The panel

`//nx` shows or hides it. One row per addon:

```
+---------------------------------------------- Nexus ---+
| 3 running, 1 not                                    -  |
|------------------------------------------------------|
| Ailment       v0.9   Show  Lock  Auto  Reload  Unload |
| Attainment    v1.18  Hide  Lock  Auto  Reload  Unload |
| GearGrid      v0.10  Hide  Unlock  On top  Reload  Unload |
| LimbusLedger  not running                         Load |
|------------------------------------------------------|
| Hover raise: on   Show all   Hide all   Rescan   Reload Nexus   |
+------------------------------------------------------+
```

- **Show / Hide** and **Lock / Unlock** run the addon's own command for it (each addon tells Nexus
  which one), so they do exactly what `//gg hide` or `//att lock` would. They only appear for an
  addon that has that command.
- **Auto / On top / Under** cycles the addon's pin.
- **Reload / Unload / Load** are `//lua r|u|l <addon>`.
- An addon that isn't running shows when it was seen before, or when its folder has
  `nexus_client.lua`.
- An addon that's drawing on nui but hasn't reported in reads **not reporting**, with Reload
  and Unload instead of Load. Nexus asks it to register (`//<its name> nexus hello`) twice, 10 s apart. A version of the addon without
  the Nexus hooks answers "unknown command", so after two asks Nexus stops and the row reads **no Nexus**
  until the addon is reloaded.
- **The small bar is always there** (`Nexus`, how many are running, and a button). Its button is a `-` while
  the big panel is showing and a `+` while it's hidden; click it to hide or show the panel (the panel's own
  `-` does the same). Only the button does it: clicking the rest of a window does nothing. `//nx min` does
  it by command, and it stays that way through reloads and logins.
- The bar and the panel each keep their own spot: drag either one by any empty spot. A first-time bar takes
  the panel's old spot and the panel sits just below it. The **Lock** button on the panel's top line (or `//nx panel lock`) stops dragging both.

| `//nx` / `panel [show\|hide\|min\|lock\|unlock\|reset]` | The panel (`hide` hides the bar too; `reset` also opens the panel and forgets the bar's spot) |
| `min` | Hide the big panel (the bar stays), or show it again |
| `list` | Every managed addon: running or not, version, command, shown/hidden, pin, autoload |
| `show\|hide\|toggle\|lock\|unlock <addon\|all>` | Through the addon's own command |
| `top\|bottom\|auto <addon>` | Pin on top / underneath / back to automatic |
| `load\|unload\|reload <addon\|all>` | `load all` loads every addon found that isn't running |
| `autoload <addon> [on\|off]` | Load it whenever Nexus loads (a few seconds after nui starts); alone: the list |
| `send <addon> <words>` (or `<addon> <words>`) | Runs `//<that addon's command> <words>`: `//nx gg layout 8x2` |
| `hover [on\|off\|<seconds>]` | The window under the mouse comes to the top (default on, 0.35 s) |
| `order` | nui's draw order right now, bottom first (`*` = the module drawing for everyone) |
| `scale ui\|one\|<n>` / `pos <x> <y>` | The panel's size / position |
| `mouse ui\|window` | What the mouse coordinates are read as, as GearGrid's `//gg mouse`: if hover raise or the panel's buttons are off by a factor, switch it |
| `rescan` | Look in the addons folder again |
| `status` | How Nexus is drawing, and whether it drives the frame |
| `reload` | Reload Nexus |

An addon can be named by its name, folder, command, or the start of its name (`//nx hide gear`
works while only one addon starts with "gear").

Settings are in `data/settings.xml`, per character: the panel (and whether it's minimized, and the bar's spot), scale, mouse, hover, pins
(`folder=top`), autoload. `data/known.lua` remembers the addons that have reported in, so the panel
can offer to load them.

## Install

1. Download the repo (Code > Download ZIP, or clone it) and put its contents in a folder named `Nexus` inside `Windower4/addons/`, so you end up with `Windower4/addons/Nexus/Nexus.lua`. (Nexus-Updater does this for you.)
2. **The DLL is included**: `libs/_nexus.dll` is ready to use, there's nothing to build. (To build it yourself, see "Building the DLL" below.)
3. Update the managed addons to the versions that carry `nexus_client.lua`: GearGrid 0.10,
   Attainment 1.18, GearLens 1.13, PREMAforge 5.3, LimbusLedger 2.5 (`//lim`), Ailment 1.5. Their DLLs don't
   need rebuilding: only their Lua changed.
4. In game: `//lua load nexus`. The addons find it within a couple of seconds. Put it in your
   `init.txt` to have it every time; load order doesn't matter.

Without the DLL (if you deleted it), Nexus can still load and unload addons by command, but the addons can't find it and
the draw order can't change.

## Building the DLL

Optional: the repo already has a built `libs/_nexus.dll`.

Same as the other nui addons: `plugin/NexusModule.cpp` plus `plugin/nui/`, MinGW-w64 for 32-bit
Windows (MSYS2, already installed).

1. Unload Nexus if it's loaded (`//lua unload nexus`): the game locks a loaded DLL.
2. Double-click `plugin/build.bat` (expects MSYS2 in `C:\msys64`; set `MSYS2_ROOT` otherwise), or in
   MSYS2 MINGW32 run `sh /c/path/to/Windower4/addons/Nexus/plugin/build.sh`.

It prints `built ../libs/_nexus.dll`.

## How it works

**The draw order.** nui's shared hook (`plugin/nui/UiHook/UiHook.h`) is one patch of the game's
end-of-frame call, shared by every nui DLL in the game through a small block of shared memory: a list
of up to 32 addons, each with a draw function. Whichever addon has the newest *revision* of the hook
runs the frame and calls every addon's draw function. In revision 1 (every nui addon so far) that's in
list order. Each entry already has an `order` field that revision 1 ignores ("a draw order hint for
later revisions").

Nexus's copy is **revision 2**, and that is its only change to nui: its dispatcher sorts the addons
by `order` (lowest first, ties in list order, so all zeros draw exactly as before). Being the newest
revision, it takes over the frame as soon as it joins. Nexus's Lua then sets each managed addon's
`order` (`bus_list` / `bus_order` in `NexusModule.cpp`; a slot is only written while it still holds
the addon it names). When an addon reloads, nui clears its order; Nexus puts it back within half a
second. When Nexus unloads, it clears the orders, and the frame goes back to a revision-1 dispatcher.

**Finding each other** (`nexus_client.lua`, protocol 1). Each managed addon asks its own nui DLL every
couple of seconds who's on the shared hook. When `nexus` is there, it registers with
`//nexus reg ...` (its command, name, version, nui name, folder, and its own commands for show / hide
/ toggle / lock / unlock) and Nexus answers `//<folder> nexus ack`: the addon's full name as a command (`//limbusledger`, not
`//lim`), since two addons can share a short command but not a name. **A managed addon must have its
folder name (lower case) as one of its commands**; all six do. From then on it sends
`//nexus rect ...` (its windows in window pixels, with room for the title, plus whether it's shown
and locked) when something changes, at most every 3 frames, and every 10 seconds anyway. Nexus
forgets an addon after 35 seconds of silence or a `//nexus bye`. Unknown words are ignored on both
sides, so later versions can add to it. With no Nexus loaded, a managed addon sends nothing at all.

**Window sharing** (1.1, for docking). An addon that sends `//nexus watch <cmd> on` is told where
every other *shown* window is: `//<folder> nexus windows <Name>=<x>,<y>,<w>,<h>[+<x>,<y>,<w>,<h>]...`
(or `-` when there are none), in window pixels with room for the title, exactly as each addon reports
its own boxes. It's sent when any of them moves, changes size, shows or hides (checked every 5 frames),
and every 10 seconds anyway; Nexus's own panel is in the list as `Nexus`, and the watcher's own
windows aren't. `//nexus watch <cmd> off` stops it. Only watchers get these, so the other addons see no
change. In `nexus_client.lua`: `nexus.watch(true)`, then `nexus.windows()` gives
`{[name] = {{x, y, w, h}, ...}}`; the addon passes the rest of the command's words on
(`nexus.command(cmd, sub, ...)`). An older `nexus_client.lua` keeps working: it just never watches.

**A new addon** joins by copying `nexus_client.lua` into its folder and adding a few lines (the top
of the file has the template): `setup{}` with its nui module, a function giving its windows' boxes,
and its own commands; then `tick()` every frame, `command(...)` first in its command handler, and
`unload()` when it unloads. No change to Nexus is needed.

## Files

| File | What |
| --- | --- |
| `Nexus.lua` | The manager: who's running, the draw order, the panel, commands |
| `nexus_client.lua` | The master copy of the file each managed addon carries (1.1: `watch` / `windows` for docking) |
| `nui_layer.lua` | nui's `example/layer.lua`: builds drawing commands |
| `plugin/` | The DLL: `NexusModule.cpp`, `nui/` (nui 1.3.1 with the revision-2 dispatcher, marked `NEXUS` in `UiHook.h`), build scripts |
| `libs/` | `_nexus.dll`, the built DLL (in the repo, so you don't have to build it) |
| `data/` | `settings.xml`, `known.lua` |

## Not done / to check in game

- Untested in game. Checked here: the C++ compiles against stubbed Windows headers, the new sort
  was run on its own, and the Lua was run against a mock of Windower and nui with three addons
  (registering, overlap order, moving a window, hover raise, pins, panel buttons, an addon
  reloading, Nexus unloading and reloading).
- Clicks: where two windows overlap, every addon under the mouse still gets the click (as before
  Nexus). The window drawn on top isn't given the click first.
- An addon drawing with its text fallback (no DLL) can't find Nexus, so it isn't listed as running.

## Version history

- **1.8** - The panel's - is a drawn button like the small window's (same box and colours), and the small window's
  button sits 2 px lower in a slightly taller bar, so its top edge is no longer clipped by the title bar.
- **1.7** - A **Lock / Unlock** button on the panel's top line (left of the -) for Nexus's own windows: locked, neither
  the bar nor the panel can be dragged. Same as `//nx panel lock|unlock`; it's saved per character.
- **1.6** - The small bar is always shown; the big panel is a second window beside it. The bar's button swaps
  between `-` (panel showing) and `+` (panel hidden). `//nx pos bar <x> <y>` moves the bar.
- **1.5** - A **Reload Nexus** button on the panel's bottom line (same as `//nx reload` with no addon name; it runs a moment
  later, like every reload).
- **1.4** - Only the - / + button changes the window's size; clicking the rest of the window or the bar no longer
  minimizes or opens it (dragging still moves it).
- **1.3** - The minimized bar is the same size as PREMAforge's (width of its "PREMA Forge" bar, 40 px tall) with the
  same layout: a drawn + button and the "N running" count on one row.
- **1.2** - The minimized bar lines up like PREMAforge's: the "N running" text and the + sit higher (centred under
  the title instead of near the bottom edge), the bar is 5 px shorter, and the + / - buttons get a roomier hover box.
- **1.1** - Window sharing for docking: an addon that asks (`//nexus watch <cmd> on`) is told where every
  other shown window is, when one changes and every 10 s (`//<folder> nexus windows ...`). The master
  `nexus_client.lua` gains `watch()` / `windows()`; older copies keep working unchanged. Ailment 1.5 docks with it.

- **0.9** - The panel keeps its size while an addon reloads: the version column always has room for "not running".
  The statuses are shorter: "not reporting" (loaded, hasn't reported in yet) and "no Nexus" (loaded, a version
  without the Nexus hooks).
- **1.0** - Nexus's own version (`v1.0`) is shown at the right end of the panel's bottom line.
- (GearLens 1.13 and PREMAforge 5.3 / LimbusLedger 2.5 added Show / Hide and Lock / Unlock where those addons
  lacked them; Nexus itself didn't change for that.)
- **0.8** - The panel's buttons sit in fixed columns (Show/Hide, Lock/Unlock, pin, Reload or Load, Unload), so
  every row lines up; a row without a button leaves its column empty.
- **0.7** - Fix: 0.6 asked a silent addon to register every 10 s forever; a PREMAforge without the Nexus hooks
  (another 5.1, made in parallel) answered each time with "unknown command" in chat. Now twice at most, then
  "loaded, no Nexus support" until it's reloaded.
- **0.6** - Fix: after the panel's Reload, PREMAforge came back but never reported in, so Nexus listed it as
  not running and its Load did nothing. Nexus now checks nui's list of drawing addons every 5 s: a known addon
  that's on it but silent is shown as "loaded, not reporting" (Reload / Unload, no Load) and asked to register
  by its full name. `data/known.lua` also keeps each addon's nui name for this.
- **0.5** - Load / Unload / Reload (panel and commands) go through Windower's command queue 0.2 s later
  (`wait 0.2; lua r ...`), never from inside an event every addon is getting. The panel's Reload on Attainment
  crashed the game with heap corruption (0xc0000374); tearing an addon down mid-event is the likely cause.
  Confirmed in game 2026-12-10: Reload on Attainment from the panel no longer crashes.
- **0.4** - Fixes: 0.3's `//lua invoke` calls a Lua function in the addon, not its commands, so no addon ever
  heard back from Nexus: none sent its windows, nothing was reordered, and every row offered "Show". Nexus now
  writes to each addon by its full name (`//geargrid nexus ack`). Nexus's own panel and bar are no longer always
  on top (the bar covered GearGrid's title); they're ordered like the other windows. The minimized bar is wide
  enough for "6 running" and the `+`. Panel buttons run on the next frame instead of inside the click (Reload on
  Attainment crashed the game; this may have been why). `//nx panel <unknown>` no longer hides the panel.
- **0.3** - Fix: Nexus talks to each addon with `//lua invoke <folder>` instead of its command, so an
  addon sharing a command with another one still gets the messages (LimbusLedger and LightLuggage are both
  `//ll`: LightLuggage got LimbusLedger's, chat filled with "Unknown command: nexus", and LimbusLedger kept
  registering). The panel's buttons and `//nx send` go the same way.
- **0.2** - A `-` on the panel minimizes it to a small bar with a `+` (as PREMAforge's window), with its own
  spot; clicking the header line toggles it too. `//nx min`, `//nx panel min`.
- **0.1** - First version: draw order by overlap, hover raise and pins; the panel; list, show / hide /
  lock / unlock, load / unload / reload, autoload, send.

## Credits

Drawing: [nui](https://github.com/jintawk/nui) by jintawk (BSD 3-Clause, see `plugin/NUI-LICENSE`).
