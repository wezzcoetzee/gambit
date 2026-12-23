import AVFoundation

enum Sound: String {
    case move, capture, correct, wrong, win

    static let settingKey = "sound"

    @MainActor private static var players: [Sound: AVAudioPlayer] = [:]

    @MainActor func play() {
        guard UserDefaults.standard.object(forKey: Self.settingKey) as? Bool ?? true else { return }
        if Self.players.isEmpty {
            #if os(iOS)
            // Plays under the learner's music and obeys the silent switch.
            try? AVAudioSession.sharedInstance().setCategory(.ambient)
            #endif
        }
        if Self.players[self] == nil, let url = Bundle.main.url(forResource: rawValue, withExtension: "wav") {
            Self.players[self] = try? AVAudioPlayer(contentsOf: url)
        }
        Self.players[self]?.currentTime = 0
        Self.players[self]?.play()
    }
}
