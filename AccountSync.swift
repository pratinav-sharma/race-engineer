import SwiftUI

// Keeps one player's settings and debriefs in step with their account. A failure
// is silent because the phone already has everything, and the next pass retries.
@MainActor final class AccountSync: ObservableObject {
    private let shelf = SettingsShelf()
    private let defaults = UserDefaults.standard
    private var running = false
    private var again = false

    func start(_ radio: Radio) { radio.settings = shelf.saved.settings }

    func changed(_ settings: PlayerSettings) -> Bool { shelf.note(settings,at:Date()) }

    func run(_ account: AccountStore, _ radio: Radio) async {
        guard account.signedIn else { return }
        guard !running else { again = true; return }
        running = true
        defer { running = false }
        repeat {
            again = false
            try? await settings(account,radio)
            try? await debrief(account,radio)
        } while again && account.signedIn
    }

    // Whatever is on the phone belongs to the player who is leaving.
    func release(_ radio: Radio) {
        shelf.release()
        defaults.set(radio.savedReport.session.map(String.init),forKey:"debrief.released")
        defaults.removeObject(forKey:"debrief.sent")
    }

    private func settings(_ account: AccountStore, _ radio: Radio) async throws {
        let remote = try AccountAPI.settings(await account.authorized { .loadSettings(token:$0) })
        let local = shelf.saved
        if let remote, remote.changed > local.changed {
            shelf.keep(remote)
            radio.settings = remote.settings
        } else if local.changed > (remote?.changed ?? 0) {
            _ = try await account.authorized { .saveSettings(token:$0,local) }
        }
    }

    private func debrief(_ account: AccountStore, _ radio: Radio) async throws {
        let report = radio.savedReport
        let released = defaults.string(forKey:"debrief.released")
        if report.hasData, let session = report.session, String(session) != released {
            let calls = (report.calls ?? []).map { "\($0.id)\($0.state.rawValue)\($0.followed == true)" }.joined()
            let stamp = "\(account.session?.email ?? "") \(session) \(report.laps.count) \(report.finished) \(calls)"
            guard defaults.string(forKey:"debrief.sent") != stamp else { return }
            _ = try await account.authorized { .saveDebrief(token:$0,report) }
            defaults.set(stamp,forKey:"debrief.sent")
        } else if let latest = try AccountAPI.debrief(await account.authorized { .loadDebrief(token:$0) }) {
            radio.restore(latest,replacing:report.session)
        }
    }
}
