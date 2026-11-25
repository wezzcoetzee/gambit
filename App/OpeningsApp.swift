import OpeningKit
import SwiftUI

@main
struct OpeningsApp: App {
    @State private var progress = ProgressStore()
    private let library = Result { try Library.load() }

    var body: some Scene {
        WindowGroup {
            Group {
                switch library {
                case .success(let openings):
                    HomeView(openings: openings)
                case .failure(let error):
                    Text("Could not load openings. \(String(describing: error))").padding()
                }
            }
            .environment(progress)
            .tint(Theme.accent)
            .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1040, height: 720)
    }
}
