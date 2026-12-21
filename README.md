# Spelldown Helper

A small Mac app that reads Plato's Spelldown from your iPhone screen through the Mac camera
and suggests words for all four boxes. Everything runs on the Mac: no LLM, no network,
no third-party dependencies.

## Run it

Needs macOS 14 or later and the Swift toolchain (Xcode or Command Line Tools).

    scripts/build-app.sh
    open "build/Spelldown Helper.app"

The app can be moved anywhere, for example to Applications. Allow camera access when asked.
It is signed ad hoc, so macOS may ask again after a rebuild.

Tests: use `scripts/test.sh`. With only the Command Line Tools, plain `swift test`
builds but runs nothing.

## Use it

1. Hold the phone to the camera with all four boxes in view. Read boxes are outlined.
2. Each panel shows the tiles as read, how many words still fit, the five likeliest answers
   and the best guess for points. **PLAY THIS** marks the best box.
3. Wrong tile? Click it and fix the letter or color. Your fix wins until a new game.
4. **New game** clears the boards and your fixes.
5. **Camera** picks a built-in, external or Continuity camera. **Flip** is Auto, Normal or Flipped.
6. **Open image…** reads a screenshot or photo instead. It stays on screen until you press
   **Back to camera** or the camera reads a different game.

## How it works

**Reading.** The app finds the tile squares in each frame, fits them to the known
2x2 arrangement of 6x5 grids, straightens the picture, then reads each cell: the color
relative to the empty cells and page, the letter by matching it against A–Z drawn in Open Sans
Bold. It reads both ways round to handle a mirrored picture. A row counts only when all five
tiles are colored and it reads the same in at least 3 of the last 5 usable frames.

**The word pool is deterministic.** It starts from a fixed list of about 14,900 five-letter
words (`Resources/words.tsv`). For every guess on a box, the app works out what colors each
word *would* give if it were the answer: greens first, then yellows left to right, limited by
how many of that letter are left, everything else gray. A word stays only if that matches the
colors on screen for every guess. Gray letters are never just deleted, so repeated letters are
handled correctly. The same tiles always give the same pool.

**Ranking.** Each remaining word is weighted by how common it is in everyday English and
whether it was an original Wordle answer: `10^(score/2) × (answer ? 1 : 0.05)`. The "best for
points" guess maximizes the expected score over that pool: new letter in the right place 15,
known letter moved to the right place 10, new letter in the wrong place 5, solving +20.

## Limits

- The ranking is a judgement. Plato's own answer list is not public, so the percentages are
  estimates, and an unusual answer may rank low or, rarely, be missing from the list.
- Reading was built against one screenshot layout and simulated camera pictures. Strong glare,
  blur, steep angles or a small phone in the frame can cause misreads. Hold the phone close and
  steady, and click to correct.
- It reads only five-letter, four-box Spelldown. It does not track turns or the opponent.

## Word data

- Word list: [tabatkins/wordle-list](https://github.com/tabatkins/wordle-list)
- Original Wordle answers: 3Blue1Brown's answer list
- Word frequency: [wordfreq](https://pypi.org/project/wordfreq/)
- Font: Open Sans, SIL Open Font License (`Resources/OpenSans-OFL.txt`)
