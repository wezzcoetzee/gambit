import Foundation
import OpeningKit
import UserNotifications

/// One quiet reminder for when the next moves fall due. It asks for provisional permission, so
/// there is never a prompt: the reminder lands in Notification Centre, where the learner can keep
/// it, promote it or turn it off.
@MainActor
enum Reminder {
    private static let id = "review"

    /// Replaces any pending reminder: one a day on when moves are already due, otherwise one when
    /// the next move falls due, or none when nothing has been played.
    static func schedule(for progress: ProgressStore, moves: [MoveNode]) {
        let due = progress.count(.due, in: moves)
        schedule(at: due > 0 ? .now.addingTimeInterval(20 * 3600) : progress.nextDue)
    }

    private static func schedule(at date: Date?) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard let date else { return }
        Task {
            guard (try? await center.requestAuthorization(options: [.alert, .provisional])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = "Moves to review"
            content.body = "Some of your opening moves are due. A review takes a minute or two."
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(date.timeIntervalSinceNow, 60), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }
}
