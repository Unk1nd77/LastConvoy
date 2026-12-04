// Deterministic input driver for balance checks and offscreen captures.
// It uses public controls only; it cannot change health, rewards or spawn state.
public enum PlaytestDriver {
    public static func steer(_ game: Game, useAbility: Bool = true) {
        guard game.phase == .running else { return }
        var best = -Double.infinity
        var destination = game.playerX
        let halfSquad = (Double(SquadFormation.columns(for: game.squad) - 1) * 0.37 / 2) + SquadFormation.body.halfWidth
        for x in [-2.85, -1.4, 0.0, 1.4, 2.85] {
            var value = -abs(x - game.playerX) * 1.3
            for e in game.entities {
                let dx = abs(x - e.x)
                if e.kind == .recruitTile && dx < 0.8 && e.z > -10 && e.z < 3 {
                    value += (game.squad < 28 ? 11 : 4) * (e.z > -4 ? 2 : 1)
                }
                if e.canTakeDamage && e.z > -23 && e.z < 2 && dx < 1.0 {
                    switch e.kind {
                    case .boss: value += 95
                    case .weaponCrate: value += game.weaponLevel < 4 ? 42 : 12
                    case .specialist: value += game.specialists < 3 ? 38 : 10
                    case .barrel: value += 16
                    case .heavy: value += 22
                    default: value += 2.5 + max(0, e.z + 12) * 0.2
                    }
                }
                if e.kind == .rocket && e.z > -9 && dx < e.hitbox.halfWidth + halfSquad + 0.15 { value -= 160 }
                if (e.kind == .raider || e.kind == .heavy || e.kind == .barricade || e.kind == .specialist) && e.z > -2 && e.z < 5.0 && dx < e.hitbox.halfWidth + halfSquad {
                    value -= e.kind == .raider ? 22 : 85
                }
            }
            for warning in game.warningLanes where abs(x - warning) < 0.85 + halfSquad + 0.1 { value -= 130 }
            if value > best { best = value; destination = x }
        }
        game.steer(to: destination)
        let targets = game.entities.filter { $0.canTakeDamage && $0.z > -21 }
        if useAbility && game.abilityCooldown <= 0 && (game.threat > 0.24 || targets.count > 24 || game.boss?.canTakeDamage == true) {
            game.activateAbility()
        }
    }
}
