# Openings

A chess opening trainer for iPhone, iPad and Mac. Each opening is a tree: the main line, the
replies your opponent is likely to play, why each move is played, and a plan for the position
you reach.

- **Learn**: walk the tree. Every position lists the moves that follow and how common they are.
- **Spar**: play the opening against a scripted opponent. It tries replies you haven't played
  yet, then the common ones, and can replay a line or move on to another from its last fork.
- **Coach**: play a wrong move and the board shows the reply that punishes it, with what it costs.
  Hints come in three steps: the idea (free), the piece, then the move.
- **Why**: on key moves the coach asks for the reason too, then draws it on the board. A reason you
  miss comes back in Review like a missed move.
- **Play on**: a line ends where the game begins, so carry on against the built-in engine. Beat
  Casual, Club and Strong to win an opening's three crowns. The first two warn you before a blunder.
- **Review**: every move you have played comes back on a spaced schedule, a missed one at once.
  A quiet notification (provisional, so there is no permission prompt) says when moves are due.
- **Rush**: 90 seconds and three lives to answer positions from the openings you know. Misses go
  to Review.
- **What to work on**: your lines ranked by recent accuracy, with the mistake you make most in each.
  Practise the weakest from just before it goes wrong.

Ten openings make a full repertoire. White: the Italian, London and Vienna, plus an answer to the
Sicilian, French, Caro-Kann and the sidelines. Black: the Caro-Kann against 1.e4, and the Queen's
Gambit Declined or King's Indian against 1.d4. Each has its own colour, which its board takes on.

<p>
  <img src="docs/screenshots/iphone/01-home.png" width="160" alt="Home: streak, what to learn next, Review, Rush and the openings">
  <img src="docs/screenshots/iphone/02-learn.png" width="160" alt="Learn: the Italian after 3.Bc4, with Black's replies">
  <img src="docs/screenshots/iphone/06-coach.png" width="160" alt="Coach: an arrow shows the reply that punishes a wrong move">
  <img src="docs/screenshots/iphone/08-game.png" width="160" alt="Play on: a warning before a blunder against the engine">
  <img src="docs/screenshots/iphone/09-rush.png" width="160" alt="Rush: a position, the score, lives and the clock">
</p>

<p>
  <img src="docs/screenshots/iphone/10-hint.png" width="160" alt="Hint: the idea behind the move, with its squares in yellow">
  <img src="docs/screenshots/iphone/11-why.png" width="160" alt="Why: the reason for c3, with arrows to the squares it controls">
  <img src="docs/screenshots/iphone/12-weak-spots.png" width="160" alt="What to work on: lines ranked by recent accuracy">
</p>

<p>
  <img src="docs/screenshots/ipad/01-home.png" width="410" alt="Home on iPad">
  <img src="docs/screenshots/ipad/08-game.png" width="410" alt="Play on, on iPad">
</p>

## Run

```sh
xcodegen generate        # creates Openings.xcodeproj from project.yml
open Openings.xcodeproj  # run the Openings scheme on a simulator or My Mac
```

```sh
(cd OpeningKit && swift test)  # rules, content and engine
# app, signed ad hoc so it needs no team
xcodebuild test -project Openings.xcodeproj -scheme Openings -destination 'platform=macOS,arch=arm64' \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
```

## Build for Mac

```sh
scripts/build-dmg.sh [version]   # writes dist/Openings-<version>.dmg
```

It builds a Release app for macOS, signed ad hoc, and packs it in a DMG with an Applications
shortcut. Without a version it uses `MARKETING_VERSION` from `project.yml`. The app is not
notarized, so on another Mac the first launch needs Open Anyway in System Settings, Privacy &
Security, or `xattr -dr com.apple.quarantine /Applications/Openings.app`.

## Screenshots

```sh
scripts/screenshots/make-screenshots.sh   # writes docs/screenshots/{iphone,ipad}
```

It takes the App Store screenshots: iPhone 6.9" (1320×2868, portrait) and iPad 13" (2752×2064,
landscape). It builds the app with the UI test in `scripts/screenshots/StoreShots.swift` in a
throwaway Xcode project, seeds some progress, and plays through every screen. It creates its own two simulators, sets the status bar to 9:41, and deletes them
when it's done. Run it again after a visible change; the README shows these files.

## Icon

The icon is drawn in code. `scripts/icon/make-icon.sh` renders `scripts/icon/render.swift` into
`App/Assets.xcassets/AppIcon.appiconset`, which is checked in: one full-bleed image for iOS and
the rounded macOS icon at every size. Run it again after changing the drawing.

## Layout

[ARCHITECTURE.md](ARCHITECTURE.md) explains how these fit together.

| Path | What |
|---|---|
| `OpeningKit/Sources/OpeningKit/Chess` | Board, legal move generation, algebraic notation |
| `OpeningKit/Sources/OpeningKit/Content` | Opening tree model and loader |
| `OpeningKit/Sources/OpeningKit/Engine` | The chess engine behind the coach and Play on |
| `OpeningKit/Sources/OpeningKit/Review` | Spaced repetition schedule |
| `OpeningKit/Sources/OpeningKit/Resources` | One JSON file per opening |
| `App` | SwiftUI app, shared by iOS and macOS |
| `AppTests` | Drill, review, game and Rush behaviour, run on macOS |
| `scripts` | Mac DMG build, the icon renderer, the sound effects and the App Store screenshots |
| `docs/screenshots` | App Store screenshots, shown above |

## Adding an opening

Add a JSON file to `Resources`. The file name sets its position in the list. An opening is a
flat list of lines, and each line continues from the moves in `from`, so shared moves are
written once. `hue` (0 to 1) is its colour; stay away from red and gold, which the board uses for
wrong and last moves:

```json
{
  "from": "e4 e5 Nf3 Nc6 Bc4",
  "moves": [
    { "san": "Nf6", "name": "Two Knights", "weight": 40, "why": "Black attacks e4 at once." },
    { "san": "d3", "why": "The solid answer." }
  ],
  "plan": { "title": "Same setup", "ideas": ["Castle, then Re1."] }
}
```

Three optional fields teach the idea behind one of the learner's moves:

```json
{
  "san": "c3", "why": "Prepares d4 and takes b4 and d4 away from Black's pieces.",
  "hint": "You want to play d4 next. Which quiet move prepares it and covers b4 as well?",
  "arrows": "c3b4 c3d4",
  "quiz": { "answer": "It prepares d4 and covers b4", "wrong": ["It defends the e4 pawn", "It defends the bishop on c4"] }
}
```

`hint` replaces `why` as the first hint. The first hint must not name the move or its square, so
without a `hint` that applies to the `why` of every learner's move (castling gets a stock hint). Each
arrow starts at one of the mover's pieces and ends on a square it attacks or defends once the move is
played. A `quiz` needs two different `wrong` reasons, and the tests also fail if one that says
"attacks the" or "defends the" is true.

`weight` is how often the opponent plays that reply relative to its siblings, and must be above
zero. Replies are listed
most common first. The tests fail if a move is illegal or a weight is not positive, or if a line ends on the
opponent's move or without a plan.
