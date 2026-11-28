import OpeningKit
import SwiftUI

@main
struct OpeningsApp: App {
    @State private var progress = ProgressStore()
    @Environment(\.scenePhase) private var scenePhase
    private let library = Result { try Library.load() }

    var body: some Scene {
        WindowGroup {
            Group {
                switch library {
                case .success(let openings):
                    HomeView(openings: openings)
                case .failure(let error):
                    ContentUnavailableView {
                        Label("Openings could not load", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text("The bundled openings are damaged. Reinstalling the app should fix it.")
                        Text(String(describing: error)).font(.footnote).foregroundStyle(Theme.dim)
                    }
                }
            }
            .environment(progress)
            .tint(.white)
            .preferredColorScheme(.dark)
            #if os(macOS)
            .frame(minWidth: 760, minHeight: 560)
            #endif
        }
        .defaultSize(width: 1040, height: 720)
        // Leaving the app is when a reminder for the next due moves is worth setting.
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, case .success(let openings) = library {
                Reminder.schedule(for: progress, moves: openings.flatMap(\.decisions))
            }
        }
        #if os(macOS)
        .windowResizability(.contentMinSize)
        #endif
    }
}
