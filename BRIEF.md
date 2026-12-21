# Spelldown helper: build brief

A small, clean, native Mac app. The user holds an iPhone running Plato's Spelldown up to the Mac camera. The app reads all four boxes live and suggests words for each.
No LLM, no network, no third-party dependencies. Swift Package, SwiftUI + AVFoundation, macOS 14 or later (lower only if the Mac needs it).

## Layout
- `Sources/SpelldownCore`: pure logic, no UI. Words, feedback, solver, scoring, board reading from a pixel buffer/CGImage, frame agreement.
- `Sources/SpelldownHelper`: the app (camera, window).
- `Resources/`: `words.tsv` (word, everyday-use score 0-8 (log10 scale), 1 if an original Wordle answer) and `OpenSans.ttf` (variable font, OFL; the game's letters match weight 700).
- `Tests/`, with images in `fixtures/`; truth in `fixtures/expected.json`.
- `scripts/build-app.sh`: makes `build/Spelldown Helper.app` with an Info.plist (NSCameraUsageDescription), resources included, signed ad hoc. The app must work when moved to another folder.
- `README.md`: how to run, how it works, limits, sources of the word data (github.com/tabatkins/wordle-list, 3b1b's Wordle answer list, wordfreq).

## Game rules
- Four boxes, five-letter words, six attempts per box, shared by both players. One guess on one box per 35-second turn.
- New letter in right place 15, known letter (was yellow) in right place 10, new letter in wrong place 5, nothing for repeats, solving +20. Example in the fixtures: FLANK scored +0 because the green A was already known.
- Purple and orange bars left of a row show who played it. Ignore them.

## Word engine
- `feedback(guess, answer)`: greens first, then yellows left to right limited by the remaining letter count, rest gray.
- A word stays possible only if `feedback(g, word)` equals the seen colors for every guess on that box. Never delete gray letters directly.
- Likelihood = `10^(score/2) * (isAnswer ? 1 : 0.05)`. These constants are a judgement; keep them in one place.
- Per box: number of words left, top 5 likely answers, best guess for points (expected points over the possible words, weighted by likelihood, using the scoring above and what is already revealed; consider non-answers too), and mark the best box to play overall.
- If no words fit, say "Check the tiles" for that box instead of showing nothing.
- Update all four boxes in under 200 ms in a release build, off the main thread.
- Expected counts on the fixtures: 255, 8, 1 (swish), 3 (cache first), in order top-left, top-right, bottom-left, bottom-right. CARES xxxgx + FLEET xyygx gives 28.

## Reading the boxes
Geometry in the 1125 x 2436 screenshot (use ratios, other iPhones differ in height):
- Tile centers: x = 207 + 73.5*col (left boxes), 623 + 73.5*col (right boxes); y = 766 + 73.3*row (top), 1335 + 73.3*row (bottom). Tile side about 67.
- Box outlines: x 157-551 and 573-967; y 648-1195 and 1218-1765.
- The LAST MOVE row under the boxes also has five tiles. It must never be read as a guess.
- RGB: gray 103,111,133; yellow 247,204,115; green 95,179,156; empty 30,37,44 with outline 123,136,140; page 20,26,31. Letters are white on gray and dark on yellow/green.

Suggested method: find tile/cell squares, fit them to the known 2x2 x 6x5 lattice with a robust homography, rectify, then read each cell. Classify colors relative to the empty cells/page so a warm or bluish camera still works. Match letters by normalized correlation against A-Z rendered from OpenSans 700 (tested: 60 of 60 right on the clean screenshot, smallest margin 0.09). Fit letter size before comparing; I is narrow.
- Mirroring: the picture may be flipped left to right. Read both ways and keep the one whose letters match best. Add a manual flip button (Auto / Normal / Flipped).
- A filled row counts only if all five tiles are colored. A half-typed row (letters on empty tiles) is ignored. A box may already be solved (all-green row): show it as solved.
- Accept a row after it reads the same in at least 3 of the last 5 usable frames. Lose tracking gracefully: keep the last good boards when the phone leaves the view.
- Reset boards when a new game clearly starts (rows gone or different for many stable frames) and by a "New game" button.
- Fixtures: `clean.png` plus six simulated camera pictures (tilt, warm light, glare, small and blurry, mirrored). They are simulated, not real camera photos. Report per-file tile accuracy honestly. Do not weaken tests or special-case the fixtures.

## Window
- Live preview left (with the detected boxes outlined), 2x2 suggestion panels right, in the game's order. Native, quiet, dark-friendly; readable from arm's length.
- Each panel: the read tiles, words left, top 5 answers, best-points guess. Best box marked.
- Click a tile to correct its letter or color. Corrections win over the camera until New game.
- Camera picker (built-in and external), flip control, New game, clear message when camera permission is denied.
- Off-camera testing: "Open image…" that reads a still file through the same path.

## Done when
`swift test` passes, a release app builds and launches on this Mac, and the reading accuracy for each fixture is reported.
