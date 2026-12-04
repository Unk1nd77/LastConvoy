import Foundation

/// Ground-plane geometry shared by the simulation, models and debug overlay.
public struct CombatPoint: Equatable {
    public var x: Double
    public var z: Double
    public init(x: Double, z: Double) { self.x = x; self.z = z }
}

public struct CombatBox {
    public var halfWidth: Double
    public var halfDepth: Double
    public var offsetZ: Double
    public init(halfWidth: Double, halfDepth: Double, offsetZ: Double = 0) {
        self.halfWidth = halfWidth; self.halfDepth = halfDepth; self.offsetZ = offsetZ
    }
    /// Earliest intersection on a relative-motion segment, including grazing hits.
    /// Returns nil for a near miss; handles stationary and overlapping objects.
    public func entry(from: CombatPoint, to: CombatPoint, paddingX: Double = 0, paddingZ: Double = 0) -> Double? {
        var lower = 0.0, upper = 1.0
        let axes = [(from.x, to.x - from.x, halfWidth + paddingX),
                    (from.z - offsetZ, to.z - from.z, halfDepth + paddingZ)]
        for (origin, velocity, extent) in axes {
            if abs(velocity) < 1e-10 {
                if abs(origin) > extent { return nil }
            } else {
                let a = (-extent - origin) / velocity
                let b = (extent - origin) / velocity
                lower = max(lower, min(a, b)); upper = min(upper, max(a, b))
                if lower > upper { return nil }
            }
        }
        return lower
    }
}

public enum SquadFormation {
    public static let body = CombatBox(halfWidth: 0.17, halfDepth: 0.17)
    public static let muzzle = CombatPoint(x: 0.20, z: -0.57)
    public static func columns(for count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(count, min(8, max(3, Int(ceil(sqrt(Double(count) * 1.4))))))
    }
    public static func positions(count: Int) -> [CombatPoint] {
        let columns = columns(for: count)
        guard columns > 0 else { return [] }
        return (0..<count).map { i in
            let row = i / columns
            let inRow = min(columns, count - row * columns)
            return CombatPoint(x: (Double(i % columns) - Double(inRow - 1) / 2) * 0.37, z: Double(row) * 0.39)
        }
    }
    public static func firstContact(positions: [CombatPoint], playerFromX: Double, playerToX: Double, playerZ: Double,
                                    objectFrom: CombatPoint, objectTo: CombatPoint, box: CombatBox) -> CombatPoint? {
        positions.first { soldier in
            let from = CombatPoint(x: playerFromX + soldier.x - objectFrom.x, z: playerZ + soldier.z - objectFrom.z)
            let to = CombatPoint(x: playerToX + soldier.x - objectTo.x, z: playerZ + soldier.z - objectTo.z)
            return box.entry(from: from, to: to, paddingX: body.halfWidth, paddingZ: body.halfDepth) != nil
        }
    }
}

extension Entity {
    public var hitbox: CombatBox {
        switch kind {
        case .raider: return CombatBox(halfWidth: 0.32, halfDepth: 0.16)
        case .heavy: return CombatBox(halfWidth: 1.20, halfDepth: 0.68, offsetZ: 0.26)
        case .boss: return CombatBox(halfWidth: 2.10, halfDepth: 1.20, offsetZ: 0.45)
        case .barricade: return CombatBox(halfWidth: 1.04, halfDepth: 0.36)
        case .specialist: return CombatBox(halfWidth: 1.08, halfDepth: 0.21, offsetZ: 0.60)
        case .weaponCrate: return CombatBox(halfWidth: 0.90, halfDepth: 0.67)
        case .barrel: return CombatBox(halfWidth: 0.33, halfDepth: 0.33)
        case .rocket: return CombatBox(halfWidth: radius, halfDepth: 0.70)
        case .recruitTile: return CombatBox(halfWidth: 0.925, halfDepth: 0.475)
        case .recruits, .weapon: return CombatBox(halfWidth: radius, halfDepth: 0.75)
        }
    }
}
