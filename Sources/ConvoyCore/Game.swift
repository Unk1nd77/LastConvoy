import Foundation

public enum RunPhase: String { case ready, running, paused, won, lost }
public enum EntityKind: Equatable {
    case raider, heavy, barricade, recruits, weapon, specialist, boss, rocket, recruitTile, weaponCrate, barrel
    public var isTarget: Bool {
        switch self {
        case .raider, .heavy, .barricade, .specialist, .boss, .weaponCrate, .barrel: return true
        default: return false
        }
    }
}

public struct Entity: Identifiable {
    public let id: Int
    public let kind: EntityKind
    public var x: Double
    public var z: Double
    public var hp: Double
    public let maxHP: Double
    public let radius: Double
    public let value: Int
    public let group: Int
    public var canTakeDamage: Bool { kind.isTarget && (kind != .boss || z >= -9.01) }
}

public struct Bullet: Identifiable {
    public let id: Int
    public var x: Double
    public var z: Double
    public let damage: Double
}

public struct GameEvent {
    public enum Kind { case shot, hit, destroyed, pickup, hurt, boss, victory, defeat, ability, explosion, overdrive, warning }
    public let kind: Kind
    public let x: Double
    public let z: Double
    public let text: String
    public var source: EntityKind? = nil
    public var amount: Double = 0
}

/// Deterministic simulation. No UI, timers, rendering or platform dependencies.
public final class Game {
    public static let duration = 50.0
    public static let playerZ = 2.5
    public static let playerLimit = 3.25
    public static let maxSquad = 48
    public private(set) var phase: RunPhase = .ready
    public private(set) var elapsed = 0.0
    public private(set) var distance = 0.0
    public private(set) var playerX = 0.0
    public private(set) var squad = 6
    public private(set) var weaponLevel = 1
    public private(set) var specialists = 0
    public private(set) var kills = 0
    public private(set) var score = 0
    public private(set) var entities: [Entity] = []
    public private(set) var bullets: [Bullet] = []
    public private(set) var bossSpawned = false
    public private(set) var abilityCooldown = 0.0
    public private(set) var warningX: Double?
    public private(set) var warningTime = 0.0
    public private(set) var events: [GameEvent] = []
    public private(set) var seed: UInt64 = 42
    public private(set) var combo = 0
    public private(set) var bestCombo = 0
    public private(set) var overdrive = 0.0
    public private(set) var overdriveCooldown = 0.0
    public private(set) var damageTaken = 0
    public private(set) var totalSpawned = 0
    public private(set) var totalCollected = 0
    public private(set) var bossEnraged = false
    public var warningLanes: [Double] {
        guard let x = warningX else { return [] }
        return bossEnraged ? [x, x > 0 ? x - 1.6 : x + 1.6] : [x]
    }
    public var stage: Int { min(4, 1 + Int(elapsed / 13)) }
    public var threat: Double {
        min(1, Double(entities.filter { ($0.kind == .raider || $0.kind == .heavy || $0.kind == .rocket) && $0.z > -10 }.count) / 14)
    }
    public var roadSpeed: Double { bossSpawned ? 1.4 : 4.8 + Double(stage - 1) * 0.45 }
    public var shotInterval: Double { (0.19 - Double(specialists) * 0.017) * (overdrive > 0 ? 0.62 : 1) }
    private var targetX = 0.0
    private var nextID = 0
    private var accumulator = 0.0
    private var shotTime = 0.0
    private var spawnTime = 0.0
    private var wave = 0
    private var bossAttack = 3.0
    private var invulnerability = 0.0
    private var bossDefeated = false
    private var rewardTime = 0.0
    private var heavyTime = 0.0
    private var comboTime = 0.0
    private var chainKills = 0
    private var rewardWave = 0
    private var bossFightTime = 0.0
    private var bossReinforcements = 0.0
    private var previousPositions: [Int: CombatPoint] = [:]
    private var previousPlayerX = 0.0

    public init() {}

    public var boss: Entity? { entities.first { $0.kind == .boss } }
    public var progress: Double {
        if phase == .won { return 1 }
        if bossSpawned { return 0.85 + 0.15 * (1 - (boss.map { $0.hp / $0.maxHP } ?? 1)) }
        return min(0.85, elapsed / Self.duration * 0.85)
    }
    public var firepower: Int { Int(Double(squad) * damage / shotInterval) }
    public var reward: Int { max(10, score / 10 + (phase == .won ? 100 : 0)) }
    private var damage: Double { (1.45 + Double(weaponLevel - 1) * 0.32) * (overdrive > 0 ? 1.2 : 1) }

    public func start(armor: Int = 0, seed: UInt64 = 42) {
        self.seed = seed
        phase = .running
        elapsed = 0; distance = 0; playerX = 0; targetX = 0
        squad = min(Self.maxSquad, 6 + max(0, armor)); weaponLevel = 1; specialists = 0
        kills = 0; score = 0; nextID = 0; accumulator = 0
        shotTime = 0; spawnTime = 0; wave = 0; bossAttack = 3
        invulnerability = 0; bossDefeated = false; bossSpawned = false
        abilityCooldown = 0; warningX = nil; warningTime = 0
        entities = []; bullets = []; events = []
        combo = 0; bestCombo = 0; overdrive = 0; overdriveCooldown = 0; comboTime = 0; chainKills = 0
        damageTaken = 0; totalSpawned = 0; totalCollected = 0; bossEnraged = false
        rewardTime = 0; heavyTime = 0; rewardWave = 0; bossFightTime = 0; bossReinforcements = 0
        // The three competing targets from the reference are present immediately.
        recruitStrip(x: 2.8, z: -2.5, count: 10)
        add(.specialist, x: -2.75, z: -15, hp: 90, radius: 1.05)
        add(.weaponCrate, x: 2.75, z: -29, hp: 55, radius: 0.95)
        horde(lane: 0, z: -13, rows: 5)
        horde(lane: 0, z: -26, rows: 5)
        add(.barrel, x: 0, z: -11.5, hp: 12, radius: 0.38)
        horde(lane: -1, z: -36, rows: 4)
    }

    public func steer(to x: Double) {
        guard x.isFinite else { return }
        targetX = min(Self.playerLimit, max(-Self.playerLimit, x))
    }
    public func pause() { if phase == .running { phase = .paused; accumulator = 0 } }
    public func resume() { if phase == .paused { phase = .running } }
    public func returnToMenu() { phase = .ready; events = []; warningX = nil }

    public func activateAbility() {
        guard phase == .running, abilityCooldown <= 0 else { return }
        abilityCooldown = 10
        emit(.ability, x: playerX, z: Self.playerZ, text: "ИМПУЛЬС")
        // Screen-wide blast; useful for rescues and for the boss, not gates.
        for index in entities.indices where entities[index].canTakeDamage && entities[index].z > -15 {
            entities[index].hp -= entities[index].kind == .boss ? 350 : 110 + Double(weaponLevel) * 15
        }
        entities.removeAll { $0.kind == .rocket }
        resolveDestroyed()
        finishIfNeeded()
    }

    public func drainEvents() -> [GameEvent] {
        let result = events
        events.removeAll(keepingCapacity: true)
        return result
    }

    public func update(delta: Double) {
        guard phase == .running, delta.isFinite, delta > 0 else { return }
        // Fixed timestep prevents low FPS from tunnelling or changing difficulty.
        accumulator += min(delta, 0.15)
        while accumulator >= 1.0 / 60, phase == .running {
            step(1.0 / 60)
            accumulator -= 1.0 / 60
        }
    }

    private func step(_ dt: Double) {
        previousPlayerX = playerX
        elapsed += dt
        distance += roadSpeed * dt
        playerX += (targetX - playerX) * min(1, dt * 13)
        abilityCooldown = max(0, abilityCooldown - dt)
        invulnerability = max(0, invulnerability - dt)
        overdrive = max(0, overdrive - dt)
        overdriveCooldown = max(0, overdriveCooldown - dt)
        comboTime = max(0, comboTime - dt)
        if comboTime == 0 { combo = 0 }
        if !bossSpawned {
            spawnTime += dt
            if elapsed >= Self.duration { spawnBoss() }
            else {
                let interval = max(1.05, 1.9 - Double(stage) * 0.16)
                if spawnTime >= interval { spawnTime -= interval; spawnWave() }
                rewardTime += dt; heavyTime += dt
                if rewardTime >= 6.8 { rewardTime -= 6.8; spawnRewards() }
                if heavyTime >= 10.5 {
                    heavyTime -= 10.5
                    let lane = (Int(elapsed / 10.5) % 3) - 1
                    add(.heavy, x: Double(lane) * 2.7, z: -30, hp: 260 + Double(stage) * 90, radius: 1.0)
                    emit(.warning, x: Double(lane) * 2.7, z: -28, text: "ТЯЖЁЛЫЙ МЕХ · ПРОБЕЙ БРОНЮ")
                }
            }
        }
        updateAttacks(dt)
        shotTime -= dt
        if shotTime <= 0 {
            shotTime += shotInterval
            fire()
        }
        previousPositions.removeAll(keepingCapacity: true)
        for index in entities.indices {
            previousPositions[entities[index].id] = CombatPoint(x: entities[index].x, z: entities[index].z)
            switch entities[index].kind {
            case .boss:
                entities[index].z = min(-9, entities[index].z + dt * 4)
            case .rocket: entities[index].z += dt * (bossEnraged ? 20 : 16)
            case .raider:
                entities[index].z += dt * (roadSpeed + 0.9)
                if entities[index].z > -9 {
                    let dx = playerX - entities[index].x
                    entities[index].x += max(-1, min(1, dx)) * dt * (0.85 + Double(stage) * 0.12)
                }
            case .heavy: entities[index].z += dt * (entities[index].z > -7 ? 7 : roadSpeed * 0.8)
            default: entities[index].z += dt * roadSpeed
            }
        }
        moveBullets(dt)
        resolveDestroyed()
        resolveContacts()
        entities.removeAll { $0.z > 8 }
        finishIfNeeded()
    }

    private func fire() {
        let columns = SquadFormation.columns(for: squad)
        guard columns > 0 else { return }
        let perBullet = Double(squad) / Double(columns) * damage
        for position in SquadFormation.positions(count: squad).prefix(columns) {
            bullets.append(Bullet(id: identifier(), x: playerX + position.x + SquadFormation.muzzle.x,
                                  z: Self.playerZ + position.z + SquadFormation.muzzle.z, damage: perBullet))
        }
        emit(.shot, x: playerX, z: Self.playerZ, text: "")
    }

    private func moveBullets(_ dt: Double) {
        var consumed = Set<Int>()
        for bulletIndex in bullets.indices {
            let previousZ = bullets[bulletIndex].z
            bullets[bulletIndex].z -= 40 * dt
            let b = bullets[bulletIndex]
            // The nearest intersecting target absorbs the projectile.
            var target: Int?
            var earliest = Double.infinity
            for i in entities.indices {
                let e = entities[i]
                guard e.kind.isTarget && e.hp > 0 else { continue }
                let old = previousPositions[e.id] ?? CombatPoint(x: e.x, z: e.z)
                let from = CombatPoint(x: b.x - old.x, z: previousZ - old.z)
                let to = CombatPoint(x: b.x - e.x, z: b.z - e.z)
                if let t = e.hitbox.entry(from: from, to: to, paddingX: 0.043), t < earliest {
                    target = i; earliest = t
                }
            }
            if let index = target {
                let appliedDamage = entities[index].canTakeDamage ? b.damage : 0
                entities[index].hp -= appliedDamage
                consumed.insert(b.id)
                let impactZ = previousZ + (b.z - previousZ) * earliest
                emit(.hit, x: b.x, z: impactZ, text: "", source: entities[index].kind, amount: appliedDamage)
            }
        }
        bullets.removeAll { consumed.contains($0.id) || $0.z < -48 }
    }

    private func resolveDestroyed() {
        // Remove before resolving explosions so chained barrels can only explode once.
        var destroyed = entities.filter { $0.kind.isTarget && $0.hp <= 0 }
        entities.removeAll { $0.kind.isTarget && $0.hp <= 0 }
        while !destroyed.isEmpty {
          let batch = destroyed; destroyed = []
          for e in batch {
            switch e.kind {
            case .specialist:
                specialists = min(3, specialists + 1)
                squad = min(Self.maxSquad, squad + 3)
                emit(.pickup, x: e.x, z: e.z, text: "ПУЛЕМЁТЧИК · СКОРОСТРЕЛЬНОСТЬ ↑", source: e.kind)
                score += 100
            case .weaponCrate:
                weaponLevel = min(6, weaponLevel + 1)
                emit(.pickup, x: e.x, z: e.z, text: "ОРУЖИЕ · \(weaponLevel) УР.", source: e.kind)
                score += 80
            case .barrel:
                emit(.explosion, x: e.x, z: e.z, text: "", source: e.kind)
                for i in entities.indices where entities[i].canTakeDamage && abs(entities[i].x - e.x) < 4 && abs(entities[i].z - e.z) < 6 {
                    entities[i].hp -= 95
                }
            case .boss: bossDefeated = true; score += 1000
            default:
                kills += 1; combo += 1; chainKills += 1; comboTime = 2.5
                bestCombo = max(bestCombo, combo)
                score += (e.kind == .heavy ? 120 : 10) * min(4, 1 + combo / 15)
                if chainKills >= 22 && overdriveCooldown <= 0 {
                    chainKills = 0; overdrive = 4; overdriveCooldown = 13
                    emit(.overdrive, x: playerX, z: Self.playerZ, text: "ФОРСАЖ · ОГОНЬ ×2")
                }
            }
            emit(.destroyed, x: e.x, z: e.z, text: "", source: e.kind)
          }
          destroyed = entities.filter { $0.kind.isTarget && $0.hp <= 0 }
          entities.removeAll { $0.kind.isTarget && $0.hp <= 0 }
        }
    }

    private func resolveContacts() {
        var consumed = Set<Int>()
        var selectedGroups = Set<Int>()
        let formation = SquadFormation.positions(count: squad)
        for e in entities where e.z > Self.playerZ - 2 && e.z < Self.playerZ + 5 {
            let old = previousPositions[e.id] ?? CombatPoint(x: e.x, z: e.z)
            let touched = SquadFormation.firstContact(positions: formation, playerFromX: previousPlayerX,
                                                       playerToX: playerX, playerZ: Self.playerZ,
                                                       objectFrom: old, objectTo: CombatPoint(x: e.x, z: e.z), box: e.hitbox)
            guard let soldier = touched else { continue }
            if e.kind == .recruitTile {
                consumed.insert(e.id)
                let gained = min(e.value, Self.maxSquad - squad)
                squad += gained; totalCollected += gained; score += 5
                emit(.pickup, x: e.x, z: e.z, text: "+1", source: .recruitTile, amount: Double(gained))
            } else if e.kind == .recruits || e.kind == .weapon {
                guard !selectedGroups.contains(e.group) else { continue }
                selectedGroups.insert(e.group)
                if e.kind == .recruits {
                    let gained = min(e.value, Self.maxSquad - squad)
                    squad += gained
                    emit(.pickup, x: e.x, z: e.z, text: gained > 0 ? "+\(gained) БОЙЦА" : "ОТРЯД ПОЛОН")
                } else {
                    weaponLevel = min(6, weaponLevel + 1)
                    emit(.pickup, x: e.x, z: e.z, text: "ОРУЖИЕ · \(weaponLevel) УР.")
                }
                score += 50
            } else if e.kind != .boss {
                consumed.insert(e.id)
                emit(e.kind == .rocket ? .explosion : .destroyed, x: e.x, z: e.z, text: "", source: e.kind)
                if invulnerability <= 0 {
                    let loss = e.kind == .heavy ? 9 : (e.kind == .rocket ? 5 : (e.kind == .raider ? 2 : 5))
                    squad = max(0, squad - loss)
                    damageTaken += loss; combo = 0; comboTime = 0
                    invulnerability = 0.23
                    emit(.hurt, x: playerX + soldier.x, z: Self.playerZ + soldier.z, text: "−\(loss) БОЙЦА")
                }
            }
        }
        entities.removeAll { consumed.contains($0.id) || (selectedGroups.contains($0.group) && $0.group != 0) }
    }

    private func finishIfNeeded() {
        if squad <= 0 {
            phase = .lost; warningX = nil
            emit(.defeat, x: playerX, z: Self.playerZ, text: "ОТРЯД ПОТЕРЯН")
        } else if bossDefeated {
            phase = .won; warningX = nil; bullets.removeAll(); entities.removeAll()
            emit(.victory, x: playerX, z: Self.playerZ, text: "МАРШРУТ ОТКРЫТ")
        }
    }

    private func spawnWave() {
        wave += 1
        let lane = (wave + Int(seed % 3)) % 3 - 1
        horde(lane: lane, z: -23, rows: 4 + stage)
        if lane != 0 { horde(lane: 0, z: -34, rows: 4) }
        if wave % 2 == 0 { add(.barrel, x: Double(lane) * 2.7, z: -22, hp: 14, radius: 0.42) }
    }

    private func horde(lane: Int, z: Double, rows: Int) {
        for row in 0..<rows {
            for col in 0..<4 {
                let x = Double(lane) * 2.7 + Double(col) * 0.47 - 0.7 + (random() - 0.5) * 0.12
                add(.raider, x: x, z: z - Double(row) * 0.82, hp: 8 + Double(stage) * 3, radius: 0.27)
            }
        }
    }

    private func recruitStrip(x: Double, z: Double, count: Int) {
        for i in 0..<count { add(.recruitTile, x: x, z: z - Double(i) * 1.15, hp: 1, radius: 0.94, value: 1) }
    }

    private func spawnRewards() {
        rewardWave += 1
        let side = rewardWave % 2 == 0 ? 1.0 : -1.0
        recruitStrip(x: side * 2.8, z: -21, count: 9)
        add(.weaponCrate, x: -side * 2.7, z: -24, hp: 70 + Double(stage) * 20, radius: 0.9)
        if rewardWave % 2 == 0 {
            add(.specialist, x: -side * 2.7, z: -35, hp: 140 + Double(stage) * 30, radius: 1.0)
        } else {
            add(.barricade, x: 0, z: -33, hp: 180 + Double(stage) * 40, radius: 1.05)
        }
    }

    private func gatePair(z: Double, group: Int, recruitsOnLeft: Bool) {
        add(.recruits, x: recruitsOnLeft ? -2.25 : 2.25, z: z, hp: 1, radius: 1.8, value: 4, group: group)
        add(.weapon, x: recruitsOnLeft ? 2.25 : -2.25, z: z, hp: 1, radius: 1.8, value: 1, group: group)
    }

    private func spawnBoss() {
        bossSpawned = true
        // Clear leftovers so the boss phase starts with a readable arena.
        entities.removeAll { $0.z < -12 }; bullets.removeAll()
        add(.boss, x: 0, z: -23, hp: 8500, radius: 1.8)
        bossAttack = 0.8; bossReinforcements = 0
        emit(.boss, x: 0, z: -20, text: "СТРАЖ ДОРОГИ")
    }

    private func updateAttacks(_ dt: Double) {
        if bossSpawned {
            guard let boss, boss.z >= -9.01 else { return }
            bossFightTime += dt
            if boss.hp < boss.maxHP * 0.5 && !bossEnraged {
                bossEnraged = true
                emit(.warning, x: 0, z: -9, text: "ЯРОСТЬ · ДВОЙНОЙ ЗАЛП")
            }
            bossReinforcements += dt
            if bossReinforcements >= 5 {
                bossReinforcements = 0
                horde(lane: Int(bossFightTime / 5) % 2 == 0 ? -1 : 1, z: -13, rows: 3)
                recruitStrip(x: Int(bossFightTime / 5) % 2 == 0 ? 2.8 : -2.8, z: -12, count: 5)
            }
        } else if elapsed < 12 { return }
        if warningX != nil {
            warningTime -= dt
            if warningTime <= 0, let x = warningX {
                add(.rocket, x: x, z: -8, hp: 1, radius: 0.85)
                if bossEnraged { add(.rocket, x: x > 0 ? x - 1.6 : x + 1.6, z: -10, hp: 1, radius: 0.6) }
                warningX = nil
            }
        }
        bossAttack -= dt
        if bossAttack <= 0 {
            bossAttack = bossSpawned ? (bossEnraged ? 1.65 : 2.3) : 6.0
            warningX = playerX
            warningTime = bossEnraged ? 0.6 : 0.8
            emit(.warning, x: playerX, z: Self.playerZ, text: "УХОДИ С КРАСНОЙ ПОЛОСЫ")
        }
    }

    private func add(_ kind: EntityKind, x: Double, z: Double, hp: Double, radius: Double,
                     value: Int = 0, group: Int = 0) {
        if kind == .raider { totalSpawned += 1 }
        entities.append(Entity(id: identifier(), kind: kind, x: x, z: z,
                               hp: hp, maxHP: hp, radius: radius, value: value, group: group))
    }
    private func identifier() -> Int { nextID += 1; return nextID }
    private func random() -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Double(seed >> 33) / Double(UInt32.max >> 1)
    }
    private func emit(_ kind: GameEvent.Kind, x: Double, z: Double, text: String, source: EntityKind? = nil, amount: Double = 0) {
        events.append(GameEvent(kind: kind, x: x, z: z, text: text, source: source, amount: amount))
    }
}
