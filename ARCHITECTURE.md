# Architecture

Openings is a chess opening trainer for iPhone, iPad and Mac. One SwiftUI app sits on a local Swift package, `OpeningKit`, which holds the chess rules, the engine, the opening content and the review schedule. There is no server: content ships in the app and progress is saved on the device.

[README.md](README.md) covers the features, how to run and test it, the build scripts, and the format of an opening file.

## Topology

```mermaid
flowchart LR
    subgraph app["App (SwiftUI)"]
        views["Screens"]
        models["DrillModel, GameModel, RushModel, WeakSpot"]
        coach["Coach"]
        store["ProgressStore"]
        reminder["Reminder"]
    end
    subgraph kit["OpeningKit package"]
        content["Content"]
        chess["Chess"]
        engine["Engine"]
        review["Review"]
    end
    json[("Bundled opening JSON")]
    defaults[("UserDefaults")]
    notifications["Notification Centre"]

    views -->|"drive"| models
    views -->|"loads openings once"| content
    content -->|"reads"| json
    content -->|"validates moves"| chess
    models -->|"records answers and wins"| store
    models -->|"picks and judges moves"| engine
    models -->|"asks why a move is bad"| coach
    views -->|"critiques off-book moves in Learn"| coach
    coach -->|"compares with book moves"| engine
    engine -->|"generates legal moves"| chess
    store -->|"grades cards"| review
    store -->|"persists"| defaults
    views -->|"saves settings and Learn position"| defaults
    views -->|"schedules on background"| reminder
    reminder -->|"reads due moves"| store
    reminder -->|"one pending request"| notifications
```

| Part | Job | Where |
|---|---|---|
| Screens | Navigation, board and panels | `App/*View.swift`, starting at [App/OpeningsApp.swift](App/OpeningsApp.swift) |
| Drill | A scripted run through an opening, behind Spar, Review and weak-line practice | [App/DrillModel.swift](App/DrillModel.swift) |
| Play on | The game against the engine after a line ends | [App/GameModel.swift](App/GameModel.swift) |
| Rush | Timed positions drawn from moves already played | [App/RushModel.swift](App/RushModel.swift) |
| Weak spots | Ranks the stretches between forks by recent accuracy | [App/WeakSpots.swift](App/WeakSpots.swift) |
| Coach | Turns engine scores into a sentence and a punishing reply | [App/Coach.swift](App/Coach.swift) |
| ProgressStore | The one owner of review cards, streak days, wins and Rush best | [App/ProgressStore.swift](App/ProgressStore.swift) |
| Reminder | One quiet notification for the next due moves | [App/Reminder.swift](App/Reminder.swift) |
| OpeningKit | `Content`, `Chess`, `Engine` and `Review`, with no UI code | [OpeningKit/Sources/OpeningKit](OpeningKit/Sources/OpeningKit) |

## Main flow

A move in Spar or Review. `DrillModel` follows a script of moves down the opening tree and grades what the learner plays.

```mermaid
sequenceDiagram
    actor L as Learner
    participant D as DrillModel
    participant S as ProgressStore
    participant C as Coach and Engine

    L->>D: plays a move
    alt the expected move
        D->>S: record it, clean or not
        S->>S: grade the card and save
        opt the move has a quiz and its reason is due, or new and no help was needed
            D->>L: ask why
            L->>D: picks a reason
            D->>S: record the idea
        end
        D->>D: play the opponent's scripted or weighted reply
    else another move the opening has here
        D->>L: say the drill follows a different line
    else a move outside the opening
        D->>C: critique it (off the main actor)
        C-->>D: what it costs and the reply that punishes it
        D->>L: show the critique
    end
```

In Review only the moves that are due are graded. The moves leading up to them are context, though a reason never asked before can still be asked and recorded on one. In Spar, past the end of the script, any move in the opening is accepted and the opponent favours replies that lead to moves never played.

## Review card lifecycle

Each learner move has a card, and so does the reason behind it when the opening asks for one.

```mermaid
stateDiagram-v2
    [*] --> New
    New --> Learned: "answered correctly"
    New --> Due: "missed"
    Learned --> Due: "due date passes"
    Learned --> Due: "missed"
    Due --> Learned: "answered correctly"
```

The intervals are in [Scheduler.swift](OpeningKit/Sources/OpeningKit/Review/Scheduler.swift). A correct answer before the due date leaves the card unchanged. A card that falls due by time keeps its streak, so it still counts as learned in progress bars; a missed card has a streak of zero and does not.

## Boundaries and constraints

- **Move ids are the key to saved progress.** An id is the opening's `id` plus its moves in SAN without `+`, `#`, `!` or `?`. Changing an opening's `id` or a move in a line orphans the cards below it. Editing text, weights or file order does not.
- **Saved formats need care.** If `cards` no longer decodes, `ProgressStore` moves it to `cards.unreadable-<timestamp>` and starts empty. Recent answers, wins and wrong moves have no such net: data that fails to decode reads as empty and is overwritten by the next save.
- **One bad opening file stops the app.** `Library.load()` throws on an illegal move, an unreachable arrow and similar mistakes, and the app then shows only an error screen. Run the package tests after editing content; they also check rules the loader does not.
- **Engine searches block their thread.** Call them from a `@concurrent` function, never on the main actor. They stop on task cancellation or a time budget, so results can differ between devices.
- **`applying(_:)` trusts its input.** Pass it only moves from `legalMoves()`.
- **Position equality drives repetition.** `Position` has no move counters, so `GameModel` detects threefold repetition and the fifty-move rule from the game's history.

## Key decisions

- **A small built-in engine on the app's own move rules**, so legality has one source of truth.
- **The board is a SIMD vector, not an array**, so the engine can copy positions without allocating.
- **Provisional notification permission**, so the app never shows a permission prompt. The reminder lands quietly in Notification Centre.
- **Opening files are flat lists of lines that merge into a tree**, so shared moves are written once.
