import Foundation

public struct PlayerProgress: Codable, Equatable {
    public var credits = 0
    public var armor = 0
    public var bestScore = 0
    public var wins = 0
    public var runs = 0
    public var sound = true
    public var haptics = true
    public init() {}
    public var upgradeCost: Int { 120 + armor * 100 }
    public var canUpgrade: Bool { armor < 6 && credits >= upgradeCost }
    @discardableResult public mutating func upgrade() -> Bool {
        guard canUpgrade else { return false }
        credits -= upgradeCost
        armor += 1
        return true
    }
    public mutating func record(score: Int, reward: Int, won: Bool) {
        credits += max(0, reward)
        bestScore = max(bestScore, score)
        runs += 1
        if won { wins += 1 }
    }
}

public final class ProgressStore {
    private let defaults: UserDefaults
    private let key = "last-convoy.progress.v1"
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    public func load() -> PlayerProgress {
        guard let data = defaults.data(forKey: key),
              let progress = try? JSONDecoder().decode(PlayerProgress.self, from: data),
              (0...6).contains(progress.armor), progress.credits >= 0 else { return PlayerProgress() }
        return progress
    }
    public func save(_ progress: PlayerProgress) {
        guard let data = try? JSONEncoder().encode(progress) else { return }
        defaults.set(data, forKey: key)
    }
}
