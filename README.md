# Spelldown Helper

A small Mac app that reads Plato's Spelldown from your iPhone screen through the Mac camera
and suggests words for all four boxes.

![The app window: an opened screenshot on the left with the four boxes outlined, and four panels on the right with the tiles read, words left and suggestions](docs/images/main-window.jpg)

> **Unofficial.** This project is not affiliated with or endorsed by Plato. Plato's
> [community guidelines](https://platoapp.com/en/community) prohibit "using a third-party
> program to artificially increase your skill or knowledge", so using it in a real match
> goes against those rules.

## What it does

- Reads all four boxes (five letters, six tries each) from the camera or from an image file.
- For each box, shows how many words still fit, the five likeliest answers and the best guess
  for points, and marks the box to play.
- Handles a mirrored camera picture.
- Lets you correct a misread tile.
- Runs entirely on the Mac: no LLM, no network, no third-party dependencies.

## Build and run

Needs macOS 14 or later and Swift 6.0 or later (Xcode or the Command Line Tools).
It has been built with Swift 6.3; macOS 14 itself has not been tried.

```sh
scripts/build-app.sh
open "build/Spelldown Helper.app"
```

The app can be moved anywhere, for example to Applications. Allow camera access when asked.
It is signed ad hoc, so macOS may ask again after a rebuild.

## How to use it

1. Hold the phone to the camera with all four boxes in view. Boxes that are read get an outline.
2. Read the panels. **PLAY THIS** marks the best box.
3. Wrong tile? Click it and set the letter or color. Your fix stays until a new game.

   ![The correction popover open on a yellow tile, with a letter field, a color choice and an Apply button](docs/images/tile-correction.jpg)

4. **New game** clears the boards and your fixes.
5. **Camera** picks a built-in, external or Continuity camera. **Flip** is Auto, Normal or Flipped.
6. **Open image…** reads a screenshot or photo instead. It stays on screen until you press
   **Back to camera** or the camera reads a different game.
7. **Stop camera**, at the bottom left, turns the camera off while you are not using it. The boards
   and suggestions stay, and **Open image…**, **New game** and tile fixes still work. The camera
   stays off until you press **Start camera** (or quit and reopen the app).

A tilted, mirrored picture being read (a simulated camera picture from `fixtures/`):

![The app reading a tilted and mirrored picture of a phone, with the status line saying it is a flipped picture](docs/images/mirrored-camera-picture.jpg)

## How it works

**Reading tiles.** The app finds the tile squares in a frame, fits them to the known 2x2
arrangement of 6x5 grids and straightens the picture. It then reads each cell: the color
relative to the empty cells and page, and the letter by matching it against A–Z drawn in
Open Sans Bold. It reads both ways round to handle a mirrored picture. From the camera, a row
counts only when all five tiles are colored and it reads the same in at least 3 of the last
5 usable frames.

**The word pool.** It starts from a fixed list of 14,855 five-letter words
(`Resources/words.tsv`). For every guess on a box, the app works out what colors each word
*would* give if it were the answer: greens first, then yellows left to right, limited by how
many of that letter are left, everything else gray. A word stays only if that matches the
colors on screen for every guess. Gray letters are never just deleted, so repeated letters are
handled correctly. The same tiles always give the same pool.

**Ranking.** Each remaining word is weighted by how common it is in everyday English and
whether it was an original Wordle answer: `10^(score/2) × (answer ? 1 : 0.05)`. The "best for
points" guess maximizes the expected score over that pool: new letter in the right place 15,
known letter moved to the right place 10, new letter in the wrong place 5, solving +20.

## Tests

```sh
scripts/test.sh
```

With only the Command Line Tools, plain `swift test` builds but runs nothing; the script adds
what is missing. The image tests take a few minutes in a debug build.

The pictures in `fixtures/` are one screenshot layout plus **simulated** camera pictures (tilt,
warm light, glare, blur, mirroring). The app has been tried by hand with a real phone, but
accuracy with a real camera has not been measured.

## Project layout

| Path | Contents |
| --- | --- |
| `Sources/SpelldownCore` | Words, feedback, solver, scoring and board reading |
| `Sources/SpelldownHelper` | The app: camera and window |
| `Tests/`, `fixtures/` | Tests, test pictures and their expected reading |
| `Resources/` | Word list, font and font licence |
| `scripts/` | Build and test scripts |
| `docs/images/` | Pictures in this README |
| `BRIEF.md` | The original build brief |

The README pictures are the app's own window, captured by a developer option that exists only
in debug builds (`Sources/SpelldownHelper/DevSnapshot.swift`).

## Limits

- The ranking is a judgement. Plato's answer list is not public, so the percentages are
  estimates, and an unusual answer may rank low or, rarely, be missing from the list.
- Reading was built against one screenshot layout. Strong glare, blur, steep angles or a small
  phone in the frame can cause misreads. Hold the phone close and steady, and click to correct.
- It reads only five-letter, four-box Spelldown. It does not track turns or the opponent.

## Data and font credits

| What | Source | Licence |
| --- | --- | --- |
| Word list | [tabatkins/wordle-list](https://github.com/tabatkins/wordle-list) | MIT |
| Original Wordle answers | Answer list from [3b1b/videos](https://github.com/3b1b/videos) by 3Blue1Brown | [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/) (non-commercial) |
| Word frequency | [wordfreq](https://github.com/rspeer/wordfreq) | Code Apache 2.0, data [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) |
| Font | Open Sans | [SIL Open Font License 1.1](Resources/OpenSans-OFL.txt) |

No licence has been chosen for the app's own code yet.
