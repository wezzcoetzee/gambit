# Gambit

A chess opening trainer for iPhone, iPad and Mac, shipped as the **Openings** app. Each opening
is a tree: the main line, the replies your opponent is likely to play, why each move is played,
and a plan for the position you reach.

- **Learn**: walk the tree. Every position lists the moves that follow and how common they are.
- **Spar**: play the opening against a scripted opponent that picks from the common replies.
- **Review**: moves you missed come back on a spaced schedule.

<p>
  <img src="docs/screenshots/home.png" width="240" alt="Opening list">
  <img src="docs/screenshots/tree.png" width="240" alt="Learning the Italian Game">
  <img src="docs/screenshots/drill.png" width="240" alt="Sparring as Black">
</p>

## Openings

| Opening | Side | Level |
|---|---|---|
| Italian Game | White | Beginner |
| London System | White | Beginner |
| Caro-Kann Defence | Black | Beginner |
| Queen's Gambit Declined | Black | Beginner |

## How it fits together

```mermaid
flowchart LR
  JSON["Resources/*.json<br/>one file per opening"] --> Library["Library.load()<br/>builds opening trees"]
  Library --> Position["Chess<br/>legal moves, SAN"]
  Library --> App["SwiftUI app<br/>Learn / Spar"]
  App --> Progress["ProgressStore"]
  Progress --> Scheduler["Review<br/>spaced repetition"]
  Scheduler --> App
```

`OpeningKit` is a plain Swift package with no UI, so the chess rules, content and schedule are
tested on their own. The app target only renders and records progress.

## Requirements

- Xcode 16 or newer (Swift 6)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`
- iOS 17 or macOS 14

## Run

```sh
xcodegen generate        # creates Openings.xcodeproj from project.yml
open Openings.xcodeproj  # run the Openings scheme on a simulator or My Mac
```

```sh
cd OpeningKit && swift test
```

## Build for Mac

```sh
scripts/build-dmg.sh [version]   # writes dist/Openings-<version>.dmg
```

It builds a Release app for macOS, signed ad hoc, and packs it in a DMG with an Applications
shortcut. Without a version it uses `MARKETING_VERSION` from `project.yml`. The app is not
notarized, so on another Mac the first launch needs Open Anyway in System Settings, Privacy &
Security, or `xattr -dr com.apple.quarantine /Applications/Openings.app`.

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
| `scripts` | Mac DMG build and the icon renderer |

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

`weight` is how often the opponent plays that reply relative to its siblings. The tests fail
if a move is illegal, or if a line ends on the opponent's move or without a plan.
