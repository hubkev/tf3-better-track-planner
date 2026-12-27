# Better Track Planner

A mod for Transport Fever 3. Plan a whole rail line with waypoints, change it until it fits,
and build it in one click.

The track tool of the game builds piece by piece. Better Track Planner turns that around:
nothing is built and nothing costs money until you confirm the finished path.

## Features

- **Long lines in one go.** Set waypoints across the map, drag them, add or remove them.
- **Bridges and fly-overs.** Click the button of a section to make it a bridge. It sits level, 12 m
  above the tracks and streets it crosses, and the ramps on both sides are worked out for you.
- **Tunnels and underpasses.** Click again for a tunnel: it goes 12 m below what it crosses.
  Where there is less than 9 m of ground above the track, it runs in a cutting.
- **Crossings on the ground.** Where a section on the ground crosses a street or another track,
  it is joined to it at the street's or track's height.
- **Straight or curved sections.** A second button makes a section a straight line; the sections
  next to it take the bend.
- **Parallel tracks.** A waypoint snaps one track distance beside an existing track, and a
  section between two such waypoints can follow that track round its curves.
- **Slope and speed before you build.** The path is coloured by slope, with signs for the slope of
  each stretch and the speed its curves allow.
- **Everything on the path.** Height handle and reset sit above the selected waypoint, two
  buttons beside each section (ground / bridge / tunnel, and curve / straight), build and cancel
  at the end of the path.
- **Joins existing tracks**, also in the middle of a segment.
- **Real preview** of tracks, bridges and tunnels, with cost and what is in the way.
- **Underground view** from the toolbar, as in the game's own track tool.
- English and German.

## Install

From the Mod Hub in the game, or by hand:

1. In the game: Settings > Advanced > open the user data folder
   (Steam on Windows: `...\Steam\userdata\<Steam ID>\3493540\local\`).
2. Copy the folder `better_track_planner` into the subfolder `staging_area`.
3. Activate the mod for your savegame (mod list of a new game, or when loading).
4. Open the rail construction menu and pick Better Track Planner.

## Use

- **Toolbar**, in groups. The track: catenary. The view: slope limit, guides, underground. Below
  them one row of the game's own pictures: the track type, and the bridge and the tunnel that are
  used when needed. The track types are those the year offers, also those of other mods.
- Click on the ground: set a waypoint. Click on the path: insert one. Drag: move it.
- While you draw, the path runs on to the cursor and shows where the next click takes it.
  Right click in the open: stop drawing. The path stays, and nothing follows the cursor while
  you change it, no click in the open sets a waypoint, and no rings show on existing tracks.
  The plus beside the tick at the last waypoint takes drawing up again. Close to the last
  waypoint the path does not lead to the cursor, so its buttons can be reached.
  While you draw, the two buttons of the section that comes next stand at the last waypoint:
  choose bridge or tunnel, straight or curve, before you set its end.
  From a track the path leaves the way the track runs: chosen straight, the section runs on in
  the track's line, and its end is put on that line.
  What you chose last stays chosen for the section after it. A straight section after a straight
  one runs on in its line: several of them are one long straight, whatever their heights and
  whether they are ground, bridge or tunnel.
  A right click in the open steps back as in the game's own track tool: first it closes an open
  menu or stops drawing, the next one closes the tool. Esc closes the tool at once. The path is kept.
- **Guides** (toolbar switch, on at first): while you draw, dashed lines run from the last waypoint
  straight on and at 45 and 90 degrees, and in curve mode arcs for the track's top speed and two
  speeds below it, each with its speed. The next waypoint snaps to the guide it is close to; the
  nearer a guide is to the cursor, the stronger it shows. A section set on an arc is that arc and is
  locked, so it keeps its radius.
- **Lock a section**: the padlock beside a section keeps it as it is, whatever you change elsewhere:
  the path runs through its two waypoints as before. The section itself can still be changed. Make
  it a bridge, a tunnel or straight, move or remove its waypoints, put one in: it follows and stays
  locked, and the change ends at the sections next to it.
- Zoomed in, a waypoint also snaps beside a street, where a track along its edge lies.
- A waypoint set beside the same run of track or street as the one before it makes the section
  between them follow it at once. Choose curve or straight at the section to change that.
- Move the cursor onto a waypoint to get its buttons above it, in one row: remove | height
  handle (drag) | back to the ground. A right click on a waypoint removes it as well.
- A path off the ground has a pale shadow on the ground right under it, along its whole length:
  the gap between the two is how high it is. Each waypoint off the ground has the shadow of its
  ring there too, with a thin line down to it, and its height is written beside it: right of
  the ring, or left of it or below it where the path runs to the right. A waypoint on the ground
  shows its height only while it is selected.
- Beside the middle of each section: its sign, and under it its buttons. Click one of the first two and its choices
  open as a list, each with its name, always in the same order; the one in force lies under the
  cursor. The list keeps clear of the path, where the game's preview of the track would cover
  it: it moves to the side, or hangs down from its button or stands on it instead. The left one
  makes the section ground, bridge or tunnel; neighbouring sections
  of one kind are one bridge or tunnel. The right one makes it a curve or straight.
  A path that starts on a bridge or in a tunnel begins as one: its first section takes the kind of
  the track it starts from, until you choose another. While it is a bridge or a tunnel, the next waypoint
  starts at the height of that track, so the path goes on level.
- A track on a bridge or in a tunnel is taken where you see it: point at the track itself, not at
  the ground below or above it. The ground under a bridge stays free, and a track that passes
  under the bridge is taken there.
- Zoomed in, a waypoint 2.5 to 7.5 m beside an existing track snaps to one track distance from
  it, at the track's height. Where both ends of a section are beside the same run of track, on
  the same side, the right button has a third choice: the section follows that track.
- Yellow ring on a street or a track: the section on the ground is joined to it there, as a
  level crossing with a street, as a crossing of tracks with a track. Within 4 m of a node of
  the street or track the path runs through that node, if only two edges meet there and run
  straight through; a corner or a junction takes no crossing. A track with signals on it is crossed too, each signal
  staying on its part of the track, but not within 4 m of a signal. Not where a stop, a sign or
  a waypoint stands on it, not on a bridge, and not at an angle flatter than about 15 degrees: make
  the section a bridge or a tunnel there.
  Where a street is laid again in parts, the build asks the game to tidy the street graph
  (`Context.cleanupStreetGraph`), as the game's own tool does: without it the game refuses a
  level crossing at a flat angle near an end of its piece of street. The game's preview does
  not know of this setting, so where it refuses such a path the mod asks the game's check
  (`makeProposalData`) with the build's settings and goes by that; the preview's own drawing
  may then stay red though the path can be built.
- Hold the cursor on a button to read what it does.
- Where the game refuses the path, a red sign with "!" stands on it and that stretch is hatched
  with short red strokes across the track: red on the line itself is a slope.
  The text at the cursor names the section and the reason: what is in the way, a curve too
  tight, the steepest stretch. The game itself names no place; where the mod cannot find
  one, it shows only what the game says.
- Rings on existing tracks: start or end there to join them.
- Path colour: green / yellow / red by slope.
- Signs and buttons are white on dark. A colour says that something is not as it is by default:
  the slope on a sign in yellow or red, a button filled for a bridge, a tunnel, a straight or a
  lock. The one green button builds; the two red pictures take something away.
- The sign of a section and its buttons are one thing, a card on one dark plate: on top the
  speed and, beside it, the slope; right under them the row of buttons, as wide as the sign. It
  stands beside the middle of the section, never on the path, as near to it as the path on the
  screen lets it. A card that had to give way, across the path or a whole row of buttons
  away from it, has a thin line to the middle of its section. With the cursor on a button, or with its menu open,
  the section has a white core in its line. A section too short on the screen for its buttons
  has its sign alone, on the same side. The small signs of the stretches of a section stand on
  the other side of the path.
- The buttons at a waypoint and at the end of the path move to the side where the path runs
  through their place. The sign and buttons of a section move away from the path or across it
  where they would lie on other buttons.
- Signs and buttons are the same size on the screen wherever they are, near the camera or far
  from it, and they do not grow when the camera comes close: only the rings of the waypoints
  keep a least size on the map. A section that looks too short for its buttons or its sign has
  none: closer in, or seen more from the side, it has.
- Tick at the last waypoint: build everything. Cross: drop the path.
- If the game refuses the build, nothing is built and the path stays.

One track per path. There is no undo after the build, so save first.

The mod setting "Debug log" writes what the mod plans and builds to
`...\local\crash_dump\stdout.txt` (lines with `[BetterTrackPlanner]`). It is off by default;
failures inside the mod are always logged once.

## Feedback

Bugs and ideas: [issues](https://github.com/hubkev/tf3-better-track-planner/issues). For a bug, turn on the mod setting
"Debug log", repeat the step and attach the `[BetterTrackPlanner]` lines of `stdout.txt`.

## Development

```
git clone https://github.com/hubkev/tf3-better-track-planner.git
```

### Layout

| Path | Contents |
| --- | --- |
| `better_track_planner/` | The mod, exactly as the game loads and uploads it |
| `better_track_planner/content/better_track_planner/better_track_planner.script.lua` | Entry: loads the modules below, holds the toolbar |
| `better_track_planner/content/better_track_planner/btp_core.lua` | Log, settings, shared state, what is read from the game |
| `better_track_planner/content/better_track_planner/btp_path.lua` | The path: snapping to tracks and streets, sections, crossings, the plan |
| `better_track_planner/content/better_track_planner/btp_edit.lua` | Working on the path: places of buttons, picking, changes |
| `better_track_planner/content/better_track_planner/btp_build.lua` | The proposal to the game: build, preview, what the game refuses |
| `better_track_planner/content/better_track_planner/btp_guides.lua` | The guides: lines and arcs that the next waypoint snaps to while drawing |
| `better_track_planner/content/better_track_planner/btp_draw.lua` | The drawing over the world: lines, signs, buttons, menu |
| `better_track_planner/content/better_track_planner/btp_input.lua` | Texts at the cursor, mouse, the step of each frame, the recipe |
| `better_track_planner/content/better_track_planner/tp_geometry.lua` | Path geometry: curves, height profile, crossings (no game API) |
| `better_track_planner/content/better_track_planner/tp_glyphs.lua` | Digits and icons of the overlay (generated, see below) |
| `better_track_planner/content/gui/better_track_planner/better_track_planner.css.lua` | Style for the game's menus: the size of the track picture in the toolbar |
| `better_track_planner/strings.json` | Texts, English and German |
| `better_track_planner/_metadata/` | Mod Hub page: description, cover (`0.png`), gallery, mod.io id |
| `tests/` | Tests against a stand-in for the game, by subject, and a renderer for the overlay (see Tests) |
| `tools/` | Helper scripts, and the artwork of the icons in `tools/icons/` |

### Link the working copy into the game

The game loads local mods from its staging area. Link the mod folder there once, instead of
copying it after every change:

```
tools\link-staging.bat
```

This creates a directory junction `staging_area\better_track_planner` that points to
`better_track_planner` in this repository. A folder that already exists there is moved to
`.staging-backup/` first. The game also writes into the mod folder when it uploads
(`mod.json`, `_metadata/mod.io_fileid.txt`), so those changes show up in `git status`.

Reloading a savegame is enough to pick up changes to the scripts.

### Tests

The tests run the mod's Lua files against a stand-in for the game under Lua 5.1, Lua 5.4 and
LuaJIT. They need Python 3 and [lupa](https://pypi.org/project/lupa/):

```
pip install lupa
python tests/run.py
```

Every file in `tests/cases` is a test of its own, by subject. Each runs in a fresh Lua state, and
all of them run side by side, so a failure names its file and stops no other. A summary comes last.
`python tests/run.py -k lead` runs only the files with `lead` in their name, `--runtime lua54`
only that runtime.

| Path | What it holds |
|---|---|
| `tests/cases/*.lua` | The tests, one file per subject |
| `tests/support/check.lua` | What every test starts from: the count of checks, and a clock that a test puts forward instead of waiting |
| `tests/support/game_api.lua` | The stand-in for the game: the parts of its Lua API that the mod uses, over a small world that the tests fill. It knows nothing of this mod |
| `tests/support/tool.lua` | The mod loaded against that stand-in and put up as a tool, with the mouse and what the tool says |
| `tests/support/after.lua` | What every test ends with: nothing inside the mod has failed on the way |
| `tests/scene.lua` | The scene that `tests/render.py` draws |

A new test file needs no entry anywhere: put it into `tests/cases`. It starts with an empty world
and no path, and must not rely on another file.

`tests/render.py` draws the overlay of the test scene to a PNG (needs Pillow as well):

```
python tests/render.py better_track_planner out/overlay.png 150 8930 170 150 9030 109
```

Two more arguments choose what the scene shows: `2 span` or `2 shape` (the open menu of that
section), `40 guides`, `0 lead`, `2 lock`, `0 fault`.

The stub is a model of the game, not the game: what passes here still has to be tried in it.

### Digits and icons

The overlay of the mod can only draw lines, so digits and icons are stored as narrow filled
columns in `tp_glyphs.lua`. That file is generated:

```
pip install pillow
python tools/make_glyphs.py [path to a .ttf]
```

The icons come from `tools/icons/<name>.png` (256 x 256, opaque where the icon is; the colour
comes from the button). The writing is rendered from a font file, by default Carlito Bold: the
digits and units of the signs, and the letters of the menu's words in every language of
`strings.json`. Run the tool again after changing those words.

### Publish

1. Raise `revision` in `better_track_planner/mod.json`.
2. In the game: Mod Hub > My Mods > Better Track Planner > Upload.
3. Commit what the upload changed, and tag the release.

## License

[MIT](LICENSE). Clone it, change it, build on it, also in your own mods. The licence asks you to
keep the copyright notice; a mention of Better Track Planner where you use it is appreciated.

The screenshots in `better_track_planner/_metadata/` show Transport Fever 3 by Urban Games and
are not covered by the licence. The shapes of the digits in `tp_glyphs.lua` are rendered from
the font Carlito, which is under the SIL Open Font License 1.1.

## AI disclosure

The code, texts and icons of this mod were written by an AI assistant (Claude by Anthropic)
under the author's direction. The author designed the features and tested them in the game.
