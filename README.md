# Openings

A chess opening trainer for iPhone, iPad and Mac. Each opening is a tree: the main line, the
replies your opponent is likely to play, why each move is played, and a plan for the position
you reach.

- **Learn**: walk the tree. Every position lists the moves that follow and how common they are.
- **Spar**: play the opening against a scripted opponent. It tries replies you haven't played
  yet, then the common ones, and can replay a line or move on to another from its last fork.
- **Review**: every move you have played comes back on a spaced schedule, a missed one at once.
  A quiet notification (provisional, so there is no permission prompt) says when moves are due.

<p>
  <img src="docs/screenshots/iphone/01-home.png" width="160" alt="Home: openings with progress and moves due">
  <img src="docs/screenshots/iphone/02-learn.png" width="160" alt="Learn: the Italian after 3.Bc4, with Black's replies">
  <img src="docs/screenshots/iphone/03-learn-black.png" width="160" alt="Learn as Black: the Caro-Kann after 1.e4">
  <img src="docs/screenshots/iphone/04-spar.png" width="160" alt="Spar: the learner's move against the opponent's reply">
  <img src="docs/screenshots/iphone/05-review.png" width="160" alt="Review: a due move answered right first time">
</p>

<p>
  <img src="docs/screenshots/ipad/02-learn.png" width="410" alt="Learn on iPad, board and panel side by side">
  <img src="docs/screenshots/ipad/04-spar.png" width="410" alt="Spar on iPad">
</p>

## Run

```sh
xcodegen generate        # creates Openings.xcodeproj from project.yml
open Openings.xcodeproj  # run the Openings scheme on a simulator or My Mac
```

```sh
cd OpeningKit && swift test                                                # rules and content
xcodebuild test -project Openings.xcodeproj -scheme Openings -destination 'platform=macOS'  # app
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
throwaway Xcode project, seeds some progress, and plays through Home, Learn (White and Black),
Spar and Review. It creates its own two simulators, sets the status bar to 9:41, and deletes them
when it's done. Run it again after a visible change; the README shows these files.

## Icon

The icon is drawn in code. `scripts/icon/make-icon.sh` renders `scripts/icon/render.swift` into
`App/Assets.xcassets/AppIcon.appiconset`, which is checked in: one full-bleed image for iOS and
the rounded macOS icon at every size. Run it again after changing the drawing.

## Layout

| Path | What |
|---|---|
| `OpeningKit/Sources/OpeningKit/Chess` | Board, legal move generation, algebraic notation |
| `OpeningKit/Sources/OpeningKit/Content` | Opening tree model and loader |
| `OpeningKit/Sources/OpeningKit/Review` | Spaced repetition schedule |
| `OpeningKit/Sources/OpeningKit/Resources` | One JSON file per opening |
| `App` | SwiftUI app, shared by iOS and macOS |
| `AppTests` | Drill and review behaviour, run on macOS |
| `scripts` | Mac DMG build, the icon renderer and the App Store screenshots |
| `docs/screenshots` | App Store screenshots, shown above |

## Adding an opening

Add a JSON file to `Resources`. The file name sets its position in the list. An opening is a
flat list of lines, and each line continues from the moves in `from`, so shared moves are
written once:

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

`weight` is how often the opponent plays that reply relative to its siblings, and must be above
zero. The tests fail if a move is illegal or a weight is not positive, or if a line ends on the
opponent's move or without a plan.
