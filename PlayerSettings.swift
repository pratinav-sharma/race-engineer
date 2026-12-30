import Foundation

// Choices worth keeping between launches and across phones. The microphone and
// mute always start off so that neither is a surprise.
struct PlayerSettings: Codable, Equatable {
    var goal = RaceGoal.automatic
    var quiet = false
    var noisyRoom = false
    var tactics = true
    var useAI = true
    var spotter = true

    // The newest change wins when two phones disagree.
    struct Saved: Codable, Equatable {
        var settings = PlayerSettings()
        var changed = 0.0
    }
}

extension PlayerSettings {
    // Choices saved before the spotter existed must still load.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy:CodingKeys.self)
        self.init(goal:try saved.decode(RaceGoal.self,forKey:.goal),quiet:try saved.decode(Bool.self,forKey:.quiet),
                  noisyRoom:try saved.decode(Bool.self,forKey:.noisyRoom),tactics:try saved.decode(Bool.self,forKey:.tactics),
                  useAI:try saved.decode(Bool.self,forKey:.useAI),
                  spotter:try saved.decodeIfPresent(Bool.self,forKey:.spotter) ?? true)
    }
}

struct SettingsShelf {
    private static let key = "player.settings"
    var defaults = UserDefaults.standard

    var saved: PlayerSettings.Saved {
        defaults.data(forKey:Self.key).flatMap { try? JSONDecoder().decode(PlayerSettings.Saved.self,from:$0) } ?? .init()
    }

    func keep(_ saved: PlayerSettings.Saved) {
        if let data = try? JSONEncoder().encode(saved) { defaults.set(data,forKey:Self.key) }
    }

    // Returns false when nothing really changed.
    @discardableResult func note(_ settings: PlayerSettings, at date: Date) -> Bool {
        guard settings != saved.settings else { return false }
        keep(.init(settings:settings,changed:date.timeIntervalSince1970))
        return true
    }

    // The next account to sign in keeps its own choices.
    func release() { keep(.init(settings:saved.settings,changed:0)) }
}
