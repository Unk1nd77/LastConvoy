import SwiftUI
import Combine
import QuartzCore
import AVFoundation
#if canImport(ConvoyCore)
import ConvoyCore
#endif

@MainActor
final class GameSession: ObservableObject {
    let game = Game()
    let world = WorldRenderer()
    @Published var phase: RunPhase = .ready
    @Published var progress: PlayerProgress
    @Published var squad = 6
    @Published var power = 18
    @Published var weapon = 1
    @Published var specialists = 0
    @Published var routeProgress = 0.0
    @Published var bossHP: Double?
    @Published var cooldown = 0.0
    @Published var toast = ""
    @Published var toastIsDamage = false
    @Published var damageFlash = false
    @Published var score = 0
    @Published var reward = 0
    @Published var kills = 0
    @Published var combo = 0
    @Published var overdrive = 0.0
    @Published var threat = 0.0
    @Published var stage = 1
    @Published var showSettings = false
    @Published var showWorkshop = false
    private let store = ProgressStore()
    private let audio = GameAudio()
    private var timer: AnyCancellable?
    private var lastTime: Double?
    private var toastExpiry = 0.0
    private var flashExpiry = 0.0
    private var recorded = false
    private var dragOrigin: Double?
    #if os(macOS)
    var snapshotImage: NSImage?

    func preparePreview(seconds: Double) {
        timer?.cancel()
        if seconds > 0 {
            start()
            // Captures are reproducible and do not inherit a player's purchased upgrades.
            game.start(seed: 43)
            var captureEvents: [GameEvent] = []
            for tick in 0..<Int(seconds * 60) {
                if tick % 9 == 0 { PlaytestDriver.steer(game) }
                game.update(delta: 1.0 / 60)
                let events = game.drainEvents()
                if tick >= Int(seconds * 60) - 3 { captureEvents.append(contentsOf: events) }
            }
            publish()
            phase = game.phase
            world.sync(game, events: captureEvents)
            toast = ""
        }
    }
    #endif

    init() {
        progress = store.load()
        timer = Timer.publish(every: 1.0 / 60, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.tick() }
    }

    func start() {
        world.reset()
        game.start(armor: progress.armor, seed: UInt64(42 + progress.runs))
        phase = .running; recorded = false; lastTime = nil; dragOrigin = nil
        toast = "ВЕДИТЕ ПАЛЬЦЕМ · СТРЕЛЬБА АВТОМАТИЧЕСКИ"
        toastExpiry = CACurrentMediaTime() + 5
        toastIsDamage = false; damageFlash = false
        world.scene.isPaused = false
        publish()
        world.sync(game, events: [])
    }
    func pause() {
        guard phase == .running else { return }
        game.pause(); phase = game.phase; lastTime = nil; dragOrigin = nil
        world.scene.isPaused = true
    }
    func resume() {
        game.resume(); phase = game.phase; lastTime = nil
        world.scene.isPaused = false
    }
    func menu() {
        game.returnToMenu(); phase = .ready; toast = ""; dragOrigin = nil
        damageFlash = false; world.scene.isPaused = false; world.showAttractMode()
    }
    func drag(translation: CGFloat, width: CGFloat) {
        guard phase == .running else { return }
        if dragOrigin == nil { dragOrigin = game.playerX }
        game.steer(to: (dragOrigin ?? 0) + Double(translation / max(1, width)) * 11)
    }
    func endDrag() { dragOrigin = nil }
    func ability() { game.activateAbility() }
    func upgrade() { if progress.upgrade() { store.save(progress) } }
    func saveSettings() { store.save(progress) }

    private func tick() {
        let now = CACurrentMediaTime()
        defer { lastTime = now }
        guard phase == .running else { return }
        game.update(delta: lastTime.map { now - $0 } ?? 1.0 / 60)
        let events = game.drainEvents()
        world.sync(game, events: events)
        for event in events {
            if !event.text.isEmpty && event.source != .recruitTile {
                toast = event.text; toastExpiry = now + 2
                toastIsDamage = event.kind == .hurt
            }
            if event.kind == .hurt { damageFlash = true; flashExpiry = now + 0.18 }
            if progress.sound { audio.play(event.kind) }
            #if os(iOS)
            if progress.haptics {
                switch event.kind {
                case .hurt: UINotificationFeedbackGenerator().notificationOccurred(.error)
                case .pickup, .victory: UINotificationFeedbackGenerator().notificationOccurred(.success)
                case .ability: UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                default: break
                }
            }
            #endif
        }
        if now > toastExpiry { toast = "" }
        if now > flashExpiry { damageFlash = false }
        publish()
        if game.phase == .won || game.phase == .lost {
            if !recorded {
                recorded = true
                reward = game.reward
                progress.record(score: game.score, reward: reward, won: game.phase == .won)
                store.save(progress)
            }
            phase = game.phase
            // Give the last burst time to finish; simulation itself is already stopped.
        }
    }

    private func publish() {
        if squad != game.squad { squad = game.squad }
        if power != game.firepower { power = game.firepower }
        if weapon != game.weaponLevel { weapon = game.weaponLevel }
        if specialists != game.specialists { specialists = game.specialists }
        routeProgress = game.progress
        bossHP = game.boss.map { $0.hp / $0.maxHP }
        cooldown = game.abilityCooldown
        score = game.score; kills = game.kills
        combo = game.combo; overdrive = game.overdrive; threat = game.threat; stage = game.stage
    }
}

/// Small synthesized effects: no downloads, licensed samples or background music.
@MainActor
private final class GameAudio {
    private var players: [String: AVAudioPlayer] = [:]
    private var lastShot = 0.0
    private var lastExplosion = 0.0

    init() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
        #endif
        for (name, frequency, length) in [("shot", 120.0, 0.065), ("pickup", 920.0, 0.09),
                                          ("hurt", 65.0, 0.18), ("ability", 150.0, 0.45), ("explosion", 60.0, 0.25),
                                          ("overdrive", 470.0, 0.35), ("warning", 610.0, 0.15)] {
            if let player = try? AVAudioPlayer(data: Self.wave(frequency: frequency, duration: length, noise: name == "shot" || name == "explosion")) {
                player.volume = name == "shot" ? 0.16 : 0.30
                player.prepareToPlay(); players[name] = player
            }
        }
    }
    func play(_ kind: GameEvent.Kind) {
        let name: String
        switch kind {
        case .shot:
            guard CACurrentMediaTime() - lastShot > 0.075 else { return }
            lastShot = CACurrentMediaTime(); name = "shot"
        case .pickup, .victory: name = "pickup"
        case .hurt, .defeat: name = "hurt"
        case .ability, .boss: name = "ability"
        case .explosion, .destroyed:
            guard CACurrentMediaTime() - lastExplosion > 0.14 else { return }
            lastExplosion = CACurrentMediaTime(); name = "explosion"
        case .overdrive: name = "overdrive"
        case .warning: name = "warning"
        default: return
        }
        players[name]?.currentTime = 0
        players[name]?.play()
    }
    private static func wave(frequency: Double, duration: Double, noise: Bool) -> Data {
        let rate = 22050
        let count = Int(Double(rate) * duration)
        var data = Data()
        func string(_ s: String) { data.append(contentsOf: s.utf8) }
        func u32(_ value: UInt32) { var v = value.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
        func u16(_ value: UInt16) { var v = value.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
        string("RIFF"); u32(UInt32(36 + count * 2)); string("WAVEfmt ")
        u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        string("data"); u32(UInt32(count * 2))
        for i in 0..<count {
            let t = Double(i) / Double(rate)
            let envelope = pow(1 - Double(i) / Double(count), 2)
            let grain = sin(Double(i * 73) * 19.127) * cos(Double(i * 31) * 7.31)
            let signal = sin(t * frequency * 2 * .pi * (1 - t * 2)) * (noise ? 0.55 : 1) + (noise ? grain * 0.45 : 0)
            let sample = Int16(signal * envelope * 21000)
            u16(UInt16(bitPattern: sample))
        }
        return data
    }
}
