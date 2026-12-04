import Foundation
#if canImport(ConvoyCore)
import ConvoyCore
#endif

var count = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fputs("FAIL: \(message)\n", stderr); exit(1) }
    count += 1; print("PASS: \(message)")
}
func advance(_ game: Game, _ seconds: Double) {
    for _ in 0..<Int(seconds * 60) { game.update(delta: 1.0 / 60); _ = game.drainEvents() }
}
let box = CombatBox(halfWidth: 0.32, halfDepth: 0.16)
check(box.entry(from: CombatPoint(x: 0, z: 5), to: CombatPoint(x: 0, z: -5)) != nil,
      "Fast projectile crossing entire enemy cannot tunnel")
check(box.entry(from: CombatPoint(x: 0.37, z: 2), to: CombatPoint(x: 0.37, z: -2), paddingX: 0.043) == nil,
      "Visible near miss outside body and bullet width does not hit")
check(box.entry(from: CombatPoint(x: 0.35, z: 2), to: CombatPoint(x: 0.35, z: -2), paddingX: 0.043) != nil,
      "Tracer edge grazing body counts as a hit")
check(box.entry(from: CombatPoint(x: -2, z: 0), to: CombatPoint(x: 2, z: 0)) != nil,
      "Lateral relative motion across a collider is detected")
check(box.entry(from: CombatPoint(x: 1, z: 0), to: CombatPoint(x: 1, z: 0)) == nil,
      "Stationary separated objects do not collide")
check(box.entry(from: CombatPoint(x: 0, z: 0), to: CombatPoint(x: 0, z: 0)) == 0,
      "Already overlapping bodies register immediately")
let wall = CombatBox(halfWidth: 1.08, halfDepth: 0.21, offsetZ: 0.60)
let wallEntry = wall.entry(from: CombatPoint(x: 0, z: 2), to: CombatPoint(x: 0, z: -2))!
check(abs((2 - 4 * wallEntry) - 0.81) < 0.00001, "Impact is on the front face of the visible rescue wall")
let fullFormation = SquadFormation.positions(count: 48)
check(fullFormation.count == 48 && SquadFormation.positions(count: 0).isEmpty,
      "Shared formation handles empty and full squads")
let flank = fullFormation[7]
let flankObject = CombatPoint(x: flank.x, z: Game.playerZ)
check(SquadFormation.firstContact(positions: fullFormation, playerFromX: 0, playerToX: 0, playerZ: Game.playerZ,
                                  objectFrom: flankObject, objectTo: flankObject, box: box) != nil,
      "Enemy beside the center hits the visible outer soldier in a large squad")
check(SquadFormation.firstContact(positions: SquadFormation.positions(count: 6), playerFromX: 0, playerToX: 0,
                                  playerZ: Game.playerZ, objectFrom: flankObject, objectTo: flankObject, box: box) == nil,
      "Same enemy misses a narrow squad with no soldier at that position")
let rearObject = CombatPoint(x: 0, z: Game.playerZ + 1.95)
check(SquadFormation.firstContact(positions: fullFormation, playerFromX: 0, playerToX: 0, playerZ: Game.playerZ,
                                  objectFrom: rearObject, objectTo: rearObject, box: box) != nil,
      "Rear ranks remain collidable after an enemy passes the frontline")
let game = Game()
check(game.phase == .ready, "New game starts in menu")
game.start()
check(game.squad == 6 && game.phase == .running, "Fresh account starts with six soldiers")
check(game.entities.filter { $0.kind == .raider }.count >= 50, "Reference-style horde present on frame one")
check(game.entities.filter { $0.kind == .recruitTile }.count == 10, "Opening has a ten-tile +1 chain")
check(game.entities.contains { $0.kind == .specialist } && game.entities.contains { $0.kind == .weaponCrate }, "Rescue wall and weapon compete with the horde")
game.update(delta: 1.0 / 60)
let front = SquadFormation.positions(count: 6).prefix(SquadFormation.columns(for: 6))
check(game.bullets.count == front.count && zip(game.bullets, front).allSatisfy {
    abs($0.0.x - ($0.1.x + SquadFormation.muzzle.x)) < 0.00001
}, "Projectiles originate at the rendered frontline muzzle positions")
_ = game.drainEvents()
game.steer(to: -.infinity); advance(game, 0.2)
check(game.playerX.isFinite, "Invalid input is ignored")
game.steer(to: -100); advance(game, 0.5)
check(game.playerX >= -Game.playerLimit, "Squad stays inside the road")
game.pause(); let frozen = game.elapsed
advance(game, 2)
check(game.elapsed == frozen, "Pause freezes simulation")
game.resume(); advance(game, 0.1)
check(game.elapsed > frozen, "Resume advances simulation")
game.start(); game.steer(to: 2.8); advance(game, 3.0)
check(game.totalCollected >= 7, "Holding the +1 strip collects successive tiles")
check(game.weaponLevel >= 2, "Shooting weapon crate improves weapon")
let tiles = game.entities.filter { $0.kind == .recruitTile }.map(\.id)
game.activateAbility()
check(game.abilityCooldown == 10, "Impulse has ten-second cooldown")
game.activateAbility()
check(game.abilityCooldown == 10, "Impulse cannot be used twice")
check(game.entities.filter { $0.kind == .recruitTile }.map(\.id) == tiles, "Impulse does not destroy recruit tiles")
advance(game, 0.5)
check(game.abilityCooldown < 10, "Cooldown advances with simulation time")
game.start(); game.steer(to: -2.75); advance(game, 1.5); game.activateAbility(); advance(game, 0.1)
check(game.specialists >= 1, "Sustained fire breaks the wall and rescues specialist")
game.start(); advance(game, 3)
check(game.kills >= 15, "Barrel chain and auto-fire clear crowds")
game.activateAbility()
check(game.bestCombo >= 22 && game.overdrive > 0, "Kill chain triggers temporary overdrive")
game.start()
check(game.combo == 0 && game.overdrive == 0 && game.weaponLevel == 1 && game.abilityCooldown == 0, "Restart resets temporary powers")

let a = Game(), b = Game()
a.start(seed: 81); b.start(seed: 81)
for _ in 0..<300 { a.update(delta: 1.0 / 60); _ = a.drainEvents() }
for _ in 0..<150 { b.update(delta: 1.0 / 30); _ = b.drainEvents() }
check(abs(a.elapsed - b.elapsed) < 0.001 && a.score == b.score && a.squad == b.squad, "30 and 60 FPS give identical results")

var victories = 0
var completedBossPhases = 0
var peakEnemies = 0
var peakBullets = 0
var minimumKills = Int.max
var longestDrySpell = 0.0
for seed: UInt64 in [42, 43, 44, 45, 46] {
    let run = Game(); run.start(seed: seed)
    var sawHeavy = false, sawWarning = false, sawRage = false, protectedEntrance = true, doubleWarningCorrect = true
    var drySpell = 0.0
    for tick in 0..<12000 {
        if tick % 9 == 0 { PlaytestDriver.steer(run) }
        run.update(delta: 1.0 / 60); _ = run.drainEvents()
        let enemies = run.entities.filter { $0.kind == .raider || $0.kind == .heavy }
        peakEnemies = max(peakEnemies, enemies.count); peakBullets = max(peakBullets, run.bullets.count)
        if enemies.count < 5 && !run.bossSpawned { drySpell += 1.0 / 60 } else { drySpell = 0 }
        longestDrySpell = max(longestDrySpell, drySpell)
        if run.entities.contains(where: { $0.kind == .heavy }) { sawHeavy = true }
        if run.warningX != nil { sawWarning = true }
        if run.bossEnraged { sawRage = true }
        if run.bossEnraged && run.warningX != nil && run.warningLanes.count != 2 { doubleWarningCorrect = false }
        if let boss = run.boss, boss.z < -9.01, boss.hp != boss.maxHP { protectedEntrance = false }
        if run.squad < 0 || run.squad > Game.maxSquad || run.bullets.count > 350 || run.entities.count > 360 {
            check(false, "Simulation object counts stay bounded")
        }
        if run.phase != .running { break }
    }
    if run.phase == .won { victories += 1 }
    if sawRage { completedBossPhases += 1 }
    minimumKills = min(minimumKills, run.kills)
    print("RUN seed=\(seed) \(run.phase) \(Int(run.elapsed))s squad=\(run.squad) kills=\(run.kills) lost=\(run.damageTaken) combo=\(run.bestCombo) recruits=\(run.totalCollected) weapon=\(run.weaponLevel) bossRage=\(sawRage)")
    check(run.phase == .won || run.phase == .lost, "Run \(seed) finishes")
    if run.elapsed > 16 { check(sawHeavy && sawWarning, "Mid-run mechs and aimed attacks precede the boss") }
    check(protectedEntrance, "Boss cannot be killed before entering arena")
    check(doubleWarningCorrect, "Both lanes of enraged boss volley are telegraphed")
    let end = run.elapsed; advance(run, 1)
    check(run.elapsed == end, "Finished game stops")
}
print("BALANCE wins=\(victories)/5 peakEnemies=\(peakEnemies) peakBullets=\(peakBullets) minimumKills=\(minimumKills) longestDrySpell=\(longestDrySpell)s")
check(victories >= 2, "Active fresh-account player can win on multiple seeds")
check(completedBossPhases >= 2, "Runs exercise boss rage and double volleys")
check(peakEnemies >= 70 && longestDrySpell < 3, "Hordes stay dense without long empty stretches")

for lane in [-2.8, 0, 2.8] {
    let idle = Game(); idle.start(); idle.steer(to: lane)
    advance(idle, 120)
    print("CAMP x=\(lane) \(idle.phase) survived=\(Int(idle.elapsed))s kills=\(idle.kills)")
    check(idle.phase == .lost && idle.elapsed < Game.duration, "Camping lane \(lane) fails before boss")
}

var progress = PlayerProgress()
check(!progress.upgrade(), "Cannot buy unaffordable upgrade")
progress.record(score: 1500, reward: 250, won: true)
check(progress.credits == 250 && progress.wins == 1 && progress.bestScore == 1500, "Rewards and record update correctly")
check(progress.upgrade() && progress.armor == 1 && progress.credits == 130, "Upgrade spends correct amount")
let suite = "LastConvoy.Tests.\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: suite)!
let store = ProgressStore(defaults: defaults)
store.save(progress)
check(store.load() == progress, "Save survives reload")
defaults.set(Data("corrupt".utf8), forKey: "last-convoy.progress.v1")
check(store.load() == PlayerProgress(), "Corrupt save recovers safely")
defaults.removePersistentDomain(forName: suite)
print("\n\(count) checks passed.")
