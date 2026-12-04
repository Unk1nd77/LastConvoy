import SceneKit
#if canImport(ConvoyCore)
import ConvoyCore
#endif
#if os(macOS)
import AppKit
typealias PlatformColor = NSColor
typealias SceneScalar = CGFloat
#else
import UIKit
typealias PlatformColor = UIColor
typealias SceneScalar = Float
#endif

/// SceneKit is isolated here so the MVP renderer can later be replaced.
@MainActor
final class WorldRenderer {
    let scene = SCNScene()
    let camera = SCNNode()
    private let squadRoot = SCNNode()
    private var actors: [Int: SCNNode] = [:]
    private var projectiles: [Int: SCNNode] = [:]
    private var soldiers: [SCNNode] = []
    private var roadMarks: [SCNNode] = []
    private var scenery: [SCNNode] = []
    private let warning = SCNNode()
    private let secondaryWarning = SCNNode()
    var showsHitboxes = false
    private let debugRoot = SCNNode()
    private var debugRects: [Int: SCNNode] = [:]
    private var smokeTexture: CGImage?
    private var lastCount = -1
    private var lastSpecialists = -1
    private let teal = PlatformColor(hex: 0x52E2CD)
    private let pink = PlatformColor(hex: 0xF45D74)
    private let orange = PlatformColor(hex: 0xFFBC66)
    private let steel = PlatformColor(hex: 0x273F49)
    private var materialCache: [String: SCNMaterial] = [:]
    private let effects = SCNNode()
    private var geometryCache: [String: SCNGeometry] = [:]
    private var shake = 0.0
    private var lastTime = 0.0
    private var damageLabels = 0
    private var overdriveActive = false
    private var muzzleFlashes: [SCNNode] = []
    private var shotFlash = 0.0
    private var prototype: [String: SCNNode] = [:]

    init() {
        scene.background.contents = PlatformColor(hex: 0xD2C6A2)
        scene.fogColor = PlatformColor(hex: 0xD2C6A2)
        scene.fogStartDistance = 42
        scene.fogEndDistance = 76
        setupCamera()
        setupWorld()
        scene.rootNode.addChildNode(squadRoot)
        scene.rootNode.addChildNode(effects)
        scene.rootNode.addChildNode(debugRoot)
        let warningGeometry = SCNBox(width: 1.9, height: 0.025, length: 19, chamferRadius: 0)
        warningGeometry.materials = [material(PlatformColor(hex: 0xF45962), glow: true)]
        warning.geometry = warningGeometry
        warning.position = SCNVector3(0, 0.02, -4)
        warning.opacity = 0
        scene.rootNode.addChildNode(warning)
        secondaryWarning.geometry = SCNBox(width: 1.4, height: 0.025, length: 19, chamferRadius: 0)
        secondaryWarning.geometry?.materials = warningGeometry.materials
        secondaryWarning.position = warning.position
        secondaryWarning.opacity = 0
        scene.rootNode.addChildNode(secondaryWarning)
        smokeTexture = softParticle()
        showAttractMode()
    }

    func reset() {
        actors.values.forEach { $0.removeFromParentNode() }
        projectiles.values.forEach { $0.removeFromParentNode() }
        scene.rootNode.childNodes.filter { $0.name == "effect" }.forEach { $0.removeFromParentNode() }
        effects.childNodes.forEach { $0.removeFromParentNode() }
        actors = [:]; projectiles = [:]; lastCount = -1
        shake = 0; lastTime = 0; shotFlash = 0
        camera.position = SCNVector3(0, 16, 18)
        warning.opacity = 0
        secondaryWarning.opacity = 0
        debugRoot.childNodes.forEach { $0.removeFromParentNode() }; debugRects = [:]
    }

    func showAttractMode() {
        reset()
        syncSquad(count: 9, x: 0, elapsed: 0, specialists: 1)
        let boss = robot(heavy: true)
        boss.scale = SCNVector3(2.3, 2.3, 2.3)
        boss.position = SCNVector3(0, 0, -15)
        scene.rootNode.addChildNode(boss)
        actors[-1] = boss
        for i in 0..<48 {
            let enemy = robot(heavy: false)
            enemy.scale = SCNVector3(0.55, 0.65, 0.55)
            enemy.position = SCNVector3(Float(i % 8) * 0.5 - 1.75, 0, Float(-3 - (i / 8)))
            scene.rootNode.addChildNode(enemy)
            actors[-i - 2] = enemy
        }
    }

    func sync(_ game: Game, events: [GameEvent]) {
        let dt = max(0, min(0.1, game.elapsed - lastTime))
        lastTime = game.elapsed
        shake = max(0, shake - dt * 1.7)
        shotFlash = max(0, shotFlash - dt)
        overdriveActive = game.overdrive > 0
        damageLabels = 0
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        syncSquad(count: game.squad, x: game.playerX, elapsed: game.elapsed, specialists: game.specialists)
        camera.position = SCNVector3(Float(sin(game.elapsed * 93) * shake * 0.20),
                                     Float(16 + cos(game.elapsed * 87) * shake * 0.12), 18)
        muzzleFlashes.forEach { $0.isHidden = shotFlash <= 0 }
        for (i, node) in roadMarks.enumerated() {
            node.position.z = SceneScalar(-48 + (Double(i / 2) * 5 + game.distance).truncatingRemainder(dividingBy: 60))
        }
        for (i, node) in scenery.enumerated() {
            node.position.z = SceneScalar(-55 + (Double(i) * 5.7 + game.distance).truncatingRemainder(dividingBy: 70))
        }
        let ids = Set(game.entities.map(\.id))
        for id in Array(actors.keys) where !ids.contains(id) {
            actors.removeValue(forKey: id)?.removeFromParentNode()
        }
        for entity in game.entities {
            let node: SCNNode
            if let existing = actors[entity.id] { node = existing }
            else {
                node = makeEntity(entity)
                actors[entity.id] = node
                scene.rootNode.addChildNode(node)
            }
            node.position = SCNVector3(Float(entity.x), 0, Float(entity.z))
            if entity.kind == .rocket { node.position.y = 0.6 }
            if entity.kind == .raider || entity.kind == .heavy {
                node.eulerAngles.z = SceneScalar(sin(game.elapsed * 10 + Double(entity.id))) * 0.065
                node.position.y = SceneScalar(abs(sin(game.elapsed * 8 + Double(entity.id)))) * 0.08
            }
            if entity.kind == .heavy {
                node.eulerAngles.x = entity.z > -7 ? -0.18 : 0
            }
            if entity.kind == .specialist || entity.kind == .barricade {
                let blocks = node.childNode(withName: "blocks", recursively: false)?.childNodes ?? []
                let remaining = Int(ceil(entity.hp / entity.maxHP * Double(blocks.count)))
                for (index, block) in blocks.enumerated() {
                    if index >= remaining && !block.isHidden {
                        block.isHidden = true
                        if effects.childNodes.count < 160 {
                            let point = block.convertPosition(SCNVector3Zero, to: scene.rootNode)
                            burst(x: Double(point.x), z: Double(point.z), color: entity.kind == .specialist ? teal : orange, count: 2)
                        }
                    }
                }
            }
            if let fill = node.childNode(withName: "healthFill", recursively: true) {
                fill.scale.x = SceneScalar(max(0.01, entity.hp / entity.maxHP))
            }
            if let hpNode = node.childNode(withName: "hp", recursively: true),
               let text = hpNode.geometry as? SCNText {
                let value = "\(max(0, Int(ceil(entity.hp))))"
                if text.string as? String != value { text.string = value; centerText(hpNode) }
            }
        }
        let bulletIDs = Set(game.bullets.map(\.id))
        for id in Array(projectiles.keys) where !bulletIDs.contains(id) {
            projectiles.removeValue(forKey: id)?.removeFromParentNode()
        }
        for bullet in game.bullets {
            let node: SCNNode
            if let existing = projectiles[bullet.id] { node = existing }
            else {
                node = box(0.085, 0.07, overdriveActive ? 1.45 : 1.05, color: overdriveActive ? orange : teal, glow: true)
                projectiles[bullet.id] = node
                scene.rootNode.addChildNode(node)
            }
            // Simulation tracks the leading tip, not the middle of the tracer.
            let length = (node.geometry as? SCNBox)?.length ?? 1.05
            node.position = SCNVector3(Float(bullet.x), 0.7, Float(bullet.z + Double(length) / 2))
        }
        if let x = game.warningX {
            warning.position.x = SceneScalar(x)
            warning.opacity = 0.22 + 0.17 * abs(sin(game.elapsed * 16))
        } else { warning.opacity = 0 }
        if game.warningLanes.count > 1 {
            secondaryWarning.position.x = SceneScalar(game.warningLanes[1])
            secondaryWarning.opacity = warning.opacity
        } else { secondaryWarning.opacity = 0 }
        syncHitboxes(game)
        SCNTransaction.commit()
        // Per-frame budgets keep crowded battles from allocating unbounded effects.
        for event in events { effect(event) }
    }

    private func setupCamera() {
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 52
        camera.camera?.zFar = 110
        camera.camera?.wantsHDR = true
        camera.camera?.wantsExposureAdaptation = false
        camera.camera?.exposureOffset = -0.1
        camera.camera?.bloomIntensity = 0.4
        camera.camera?.bloomThreshold = 0.9
        camera.camera?.bloomBlurRadius = 5
        camera.position = SCNVector3(0, 16, 18)
        camera.look(at: SCNVector3(0, 0, -8))
        scene.rootNode.addChildNode(camera)
        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 1450
        sun.light?.color = PlatformColor(hex: 0xFFE1B2)
        sun.light?.castsShadow = true
        sun.light?.shadowMapSize = CGSize(width: 1024, height: 1024)
        sun.light?.shadowColor = PlatformColor.black.withAlphaComponent(0.23)
        sun.light?.shadowRadius = 3
        sun.eulerAngles = SCNVector3(-Float.pi / 3, -0.55, 0)
        scene.rootNode.addChildNode(sun)
        let ambient = SCNNode()
        ambient.light = SCNLight(); ambient.light?.type = .ambient
        ambient.light?.intensity = 450
        ambient.light?.color = PlatformColor(hex: 0xB5CFD4)
        scene.rootNode.addChildNode(ambient)
    }

    private func setupWorld() {
        let ground = box(150, 0.4, 160, color: PlatformColor(hex: 0xCEAD77))
        ground.position = SCNVector3(0, -0.45, -35)
        scene.rootNode.addChildNode(ground)
        let road = box(10, 0.2, 105, color: PlatformColor(hex: 0x596565))
        road.position = SCNVector3(0, -0.12, -35)
        let asphalt = SCNMaterial()
        asphalt.diffuse.contents = roadTexture()
        asphalt.diffuse.wrapS = .repeat; asphalt.diffuse.wrapT = .repeat
        asphalt.diffuse.contentsTransform = SCNMatrix4MakeScale(1, 10, 1)
        asphalt.roughness.contents = 1
        road.geometry = road.geometry?.copy() as? SCNGeometry
        road.geometry?.materials = [asphalt]
        scene.rootNode.addChildNode(road)
        for side in [-1.0, 1.0] {
            let edge = box(0.13, 0.025, 105, color: orange)
            edge.position = SCNVector3(Float(side * 4.55), 0.008, -35)
            scene.rootNode.addChildNode(edge)
            let rail = box(0.24, 0.35, 105, color: PlatformColor(hex: 0x89938B))
            rail.position = SCNVector3(Float(side * 5.15), 0.08, -35)
            scene.rootNode.addChildNode(rail)
        }
        for i in 0..<24 {
            let dash = box(0.055, 0.01, 1.8, color: PlatformColor(hex: 0xA9B7AA))
            dash.position = SCNVector3(i % 2 == 0 ? -1.65 : 1.65, 0.008, Float(-48 + i / 2 * 5))
            scene.rootNode.addChildNode(dash); roadMarks.append(dash)
        }
        for i in 0..<24 {
            let group = SCNNode()
            let side = i % 2 == 0 ? -1.0 : 1.0
            group.position = SCNVector3(Float(side * (7.0 + Double(i % 3) * 1.5)), 0, Float(-55 + Double(i) * 5.7))
            if i % 6 == 1 {
                let wreck = box(1.7, 0.65, 3.1, color: PlatformColor(hex: 0x5C6858))
                wreck.position.y = 0.55; group.addChildNode(wreck)
                let cab = box(1.4, 0.65, 1.3, color: PlatformColor(hex: 0x798674))
                cab.position = SCNVector3(0, 1.1, -0.55); group.addChildNode(cab)
                let windshield = box(1.15, 0.4, 0.04, color: steel)
                windshield.position = SCNVector3(0, 1.18, 0.12); group.addChildNode(windshield)
                for sx: Float in [-0.9, 0.9] {
                    for sz: Float in [-1, 1] {
                        let wheel = SCNNode(geometry: SCNCylinder(radius: 0.34, height: 0.22))
                        wheel.geometry?.materials = [material(steel)]
                        wheel.eulerAngles.z = .pi / 2
                        wheel.position = SCNVector3(sx, 0.34, sz); group.addChildNode(wheel)
                    }
                }
                group.eulerAngles.y = SceneScalar(i % 3) * 0.3
            } else if i % 4 == 0 {
                let tower = box(1.3, 2.8, 1.5, color: PlatformColor(hex: 0x8A998B))
                tower.position.y = 1.4; group.addChildNode(tower)
                let top = box(1.5, 0.17, 1.7, color: steel)
                top.position.y = 2.85; group.addChildNode(top)
                let window = box(0.85, 0.35, 0.03, color: orange, glow: true)
                window.position = SCNVector3(0, 2.1, 0.77); group.addChildNode(window)
            } else {
                let rock = SCNNode(geometry: SCNPyramid(width: 1.4 + Double(i % 3) * 0.7, height: 1.1, length: 1.8))
                rock.geometry?.materials = [material(PlatformColor(hex: i % 2 == 0 ? 0xAFA589 : 0x9D9C84))]
                rock.eulerAngles.y = SceneScalar(i)
                group.addChildNode(rock)
                if i % 3 == 0 {
                    let post = box(0.1, 3.5, 0.1, color: steel)
                    post.position = SCNVector3(0, 1.7, 1.8); group.addChildNode(post)
                    let lamp = box(0.55, 0.12, 0.24, color: orange, glow: true)
                    lamp.position = SCNVector3(0.15, 3.45, 1.8); group.addChildNode(lamp)
                }
            }
            scene.rootNode.addChildNode(group); scenery.append(group)
        }
    }

    private func syncSquad(count: Int, x: Double, elapsed: Double, specialists: Int) {
        if count != lastCount || specialists != lastSpecialists {
            soldiers.forEach { $0.removeFromParentNode() }
            muzzleFlashes = []
            soldiers = (0..<count).map { i in
                let node = soldier(specialist: i < specialists)
                squadRoot.addChildNode(node); return node
            }
            muzzleFlashes = soldiers.prefix(SquadFormation.columns(for: count)).compactMap { $0.childNode(withName: "muzzle", recursively: false) }
            lastCount = count
            lastSpecialists = specialists
        }
        squadRoot.position = SCNVector3(Float(x), 0, Float(Game.playerZ))
        let positions = SquadFormation.positions(count: count)
        for (i, node) in soldiers.enumerated() {
            node.position = SCNVector3(Float(positions[i].x),
                                       Float(abs(sin(elapsed * 12 + Double(i)))) * 0.045,
                                       Float(positions[i].z))
            if let left = node.childNode(withName: "legL", recursively: false),
               let right = node.childNode(withName: "legR", recursively: false) {
                left.eulerAngles.x = SceneScalar(sin(elapsed * 12 + Double(i))) * 0.3
                right.eulerAngles.x = -left.eulerAngles.x
            }
        }
    }

    private func soldier(specialist: Bool) -> SCNNode {
        let key = specialist ? "specialist" : "soldier"
        if let cached = prototype[key] { return cached.clone() }
        let root = SCNNode()
        let body = box(0.34, 0.4, 0.25, color: specialist ? orange : teal)
        body.position.y = 0.61; root.addChildNode(body)
        let head = SCNNode(geometry: SCNSphere(radius: 0.17))
        (head.geometry as? SCNSphere)?.segmentCount = 8
        head.geometry?.materials = [material(steel)]
        head.position = SCNVector3(0, 0.96, 0); root.addChildNode(head)
        let helmet = SCNNode(geometry: SCNSphere(radius: 0.19))
        (helmet.geometry as? SCNSphere)?.segmentCount = 12
        helmet.geometry?.materials = [material(specialist ? orange : teal)]
        helmet.scale.y = 0.62
        helmet.position = SCNVector3(0, 1.055, 0); root.addChildNode(helmet)
        let visor = box(0.29, 0.08, 0.025, color: PlatformColor(hex: 0xD7F7ED), glow: true)
        visor.position = SCNVector3(0, 0.98, -0.175); root.addChildNode(visor)
        let vest = box(0.27, 0.24, 0.05, color: steel)
        vest.position = SCNVector3(0, 0.63, -0.145); root.addChildNode(vest)
        for sx: Float in [-0.075, 0.075] {
            let pouch = box(0.085, 0.11, 0.05, color: specialist ? orange : teal)
            pouch.position = SCNVector3(sx, 0.60, -0.18); root.addChildNode(pouch)
        }
        let backpack = box(0.22, 0.3, 0.13, color: steel)
        backpack.position = SCNVector3(0, 0.62, 0.2); root.addChildNode(backpack)
        let gun = box(0.1, 0.12, 0.51, color: steel)
        gun.position = SCNVector3(0.2, 0.7, -0.22); root.addChildNode(gun)
        let flash = box(0.16, 0.13, 0.36, color: orange, glow: true)
        flash.name = "muzzle"; flash.position = SCNVector3(Float(SquadFormation.muzzle.x), 0.7, Float(SquadFormation.muzzle.z))
        flash.isHidden = true; root.addChildNode(flash)
        for side: Float in [-1, 1] {
            let arm = SCNNode(geometry: SCNCapsule(capRadius: 0.055, height: 0.28))
            arm.geometry?.materials = [material(specialist ? orange : teal)]
            arm.position = SCNVector3(side * 0.19, 0.63, -0.1)
            arm.eulerAngles.x = -0.6; root.addChildNode(arm)
            let leg = box(0.13, 0.36, 0.16, color: steel)
            leg.name = side < 0 ? "legL" : "legR"
            leg.position = SCNVector3(side * 0.10, 0.22, 0); root.addChildNode(leg)
        }
        prototype[key] = root.clone()
        return root
    }

    private func robot(heavy: Bool) -> SCNNode {
        let key = heavy ? "heavy" : "raider"
        if let cached = prototype[key] { return cached.clone() }
        let root = SCNNode()
        let body = box(0.63, 0.65, 0.45, color: pink)
        body.position.y = 0.85; root.addChildNode(body)
        let head: SCNNode
        if heavy { head = box(0.4, 0.35, 0.34, color: steel) }
        else {
            let shape = SCNSphere(radius: 0.23); shape.segmentCount = 10
            shape.materials = [material(pink)]
            head = SCNNode(geometry: shape)
        }
        head.position.y = 1.36; root.addChildNode(head)
        let visor = box(0.3, 0.07, 0.04, color: orange, glow: true)
        visor.position = SCNVector3(0, 1.38, 0.19); root.addChildNode(visor)
        for side: Float in [-1, 1] {
            let arm = box(0.23, 0.58, 0.27, color: heavy ? steel : pink)
            arm.position = SCNVector3(side * 0.48, 0.82, 0); root.addChildNode(arm)
            let leg = box(0.22, 0.48, 0.29, color: steel)
            leg.position = SCNVector3(side * 0.20, 0.28, 0); root.addChildNode(leg)
            if heavy {
                let shoulder = box(0.4, 0.28, 0.5, color: pink)
                shoulder.position = SCNVector3(side * 0.5, 1.17, 0); root.addChildNode(shoulder)
                let cannon = SCNNode(geometry: SCNCylinder(radius: 0.13, height: 0.58))
                cannon.geometry?.materials = [material(steel)]
                cannon.eulerAngles.x = .pi / 2
                cannon.position = SCNVector3(side * 0.48, 0.75, 0.24); root.addChildNode(cannon)
                let muzzle = box(0.18, 0.16, 0.03, color: orange, glow: true)
                muzzle.position = SCNVector3(side * 0.48, 0.75, 0.53); root.addChildNode(muzzle)
                let boot = box(0.33, 0.17, 0.49, color: steel)
                boot.position = SCNVector3(side * 0.2, 0.12, 0.1); root.addChildNode(boot)
            }
        }
        let core = SCNNode(geometry: SCNCylinder(radius: heavy ? 0.15 : 0.10, height: 0.06))
        core.geometry?.materials = [material(orange, glow: true)]
        core.eulerAngles.x = .pi / 2
        core.position = SCNVector3(0, 0.89, 0.255); root.addChildNode(core)
        // Raiders animate as one rigid body: merge geometry instead of issuing
        // separate draw calls for every arm, leg and visor in a 100+ enemy crowd.
        let flattened = root.flattenedClone()
        prototype[key] = flattened
        return flattened.clone()
    }

    private func makeEntity(_ e: Entity) -> SCNNode {
        switch e.kind {
        case .raider:
            let node = robot(heavy: false)
            node.scale = SCNVector3(0.55, 0.65, 0.55)
            return node
        case .heavy:
            let node = robot(heavy: true)
            node.scale = SCNVector3(1.7, 1.7, 1.7)
            addHealthPlate(to: node, hp: e.hp, height: 1.9, width: 1.2)
            return node
        case .boss:
            let node = robot(heavy: true)
            node.scale = SCNVector3(3, 3, 3)
            addHealthPlate(to: node, hp: e.hp, height: 1.9, width: 1.25)
            return node
        case .rocket:
            let node = SCNNode()
            let body = box(0.24, 0.3, 1.4, color: pink, glow: true); node.addChildNode(body)
            let impactZone = box(e.hitbox.halfWidth * 2, 0.025, e.hitbox.halfDepth * 2, color: pink, glow: true)
            impactZone.opacity = 0.38; impactZone.position.y = -0.55
            node.addChildNode(impactZone)
            let trail = box(0.13, 0.13, 1.6, color: orange, glow: true)
            trail.position.z = -1.05; node.addChildNode(trail)
            return node
        case .recruitTile:
            let root = SCNNode()
            let slab = box(1.85, 0.38, 0.95, color: teal)
            slab.position.y = 0.19; root.addChildNode(slab)
            let plus = label("+1", size: 0.53, color: .white)
            plus.position = SCNVector3(0, 0.41, 0.2)
            plus.eulerAngles.x = -.pi / 2
            root.addChildNode(plus)
            return root
        case .barrel:
            let root = SCNNode()
            let body = SCNNode(geometry: SCNCylinder(radius: 0.33, height: 0.9))
            body.geometry?.materials = [material(orange)]
            body.position.y = 0.45; root.addChildNode(body)
            let stripe = box(0.57, 0.3, 0.04, color: steel)
            stripe.position = SCNVector3(0, 0.5, 0.33); root.addChildNode(stripe)
            let mark = label("!", size: 0.37, color: .white)
            mark.position = SCNVector3(0, 0.4, 0.36); root.addChildNode(mark)
            return root
        case .weaponCrate:
            let root = SCNNode()
            let crate = box(1.75, 1.2, 1.3, color: orange)
            crate.position.y = 0.6; root.addChildNode(crate)
            let band = box(1.8, 0.22, 1.34, color: steel)
            band.position.y = 0.6; root.addChildNode(band)
            let title = label("LVL +1", size: 0.34, color: .white)
            title.position = SCNVector3(0, 1.5, 0.2); root.addChildNode(title)
            addHealthPlate(to: root, hp: e.hp, height: 2.1, width: 1.5)
            return root
        case .recruits, .weapon:
            let root = SCNNode()
            let color = e.kind == .recruits ? teal : orange
            for side: Float in [-1, 1] {
                let post = box(0.13, 2.4, 0.18, color: color, glow: true)
                post.position = SCNVector3(side * 1.7, 1.2, 0); root.addChildNode(post)
            }
            let panel = box(3.5, 0.82, 0.12, color: steel)
            panel.position = SCNVector3(0, 2.3, 0); root.addChildNode(panel)
            let floor = box(3.4, 0.035, 1.5, color: color, glow: true)
            floor.opacity = 0.55; root.addChildNode(floor)
            let title = label(e.kind == .recruits ? "+4" : "LVL +1", size: 0.5, color: color)
            title.position = SCNVector3(0, 2.15, 0.1); root.addChildNode(title)
            return root
        case .barricade, .specialist:
            let root = SCNNode()
            let blocks = SCNNode(); blocks.name = "blocks"; root.addChildNode(blocks)
            if e.kind == .specialist {
                let rescued = soldier(specialist: true)
                rescued.scale = SCNVector3(2.3, 2.3, 2.3)
                rescued.position = SCNVector3(0, 0.15, -0.1)
                rescued.eulerAngles.y = .pi
                root.addChildNode(rescued)
                for row in 0..<8 {
                    for col in 0..<6 {
                        let block = box(0.35, 0.35, 0.4, color: (row + col) % 2 == 0 ? teal : PlatformColor(hex: 0x2BA9B7))
                        block.position = SCNVector3(Float(col) * 0.36 - 0.9, Float(row) * 0.36 + 0.18, 0.6)
                        blocks.addChildNode(block)
                    }
                }
            } else {
                for row in 0..<5 {
                    for col in 0..<5 {
                        let cube = box(0.4, 0.39, 0.72, color: row % 2 == 0 ? orange : PlatformColor(hex: 0xC78950))
                        cube.position = SCNVector3(Float(col - 2) * 0.42, Float(row) * 0.41 + 0.21, 0)
                        blocks.addChildNode(cube)
                    }
                }
            }
            addHealthPlate(to: root, hp: e.hp, height: e.kind == .specialist ? 3.25 : 2.7, width: 1.6)
            return root
        }
    }

    private func addHealthPlate(to root: SCNNode, hp: Double, height: Double, width: Double) {
        let plate = box(width, 0.56, 0.09, color: steel)
        plate.position = SCNVector3(0, Float(height), 0.15); root.addChildNode(plate)
        let title = label("\(Int(hp))", size: 0.38, color: .white)
        title.name = "hp"; title.position = SCNVector3(0, Float(height - 0.15), 0.21)
        root.addChildNode(title)
        let fill = box(width, 0.065, 0.07, color: pink, glow: true)
        fill.name = "healthFill"; fill.position = SCNVector3(0, Float(height + 0.33), 0.15)
        root.addChildNode(fill)
    }

    private func effect(_ event: GameEvent) {
        switch event.kind {
        case .shot:
            shotFlash = 0.055
            muzzleFlashes.forEach { $0.isHidden = false }
        case .hurt: shake = max(shake, 0.65)
        case .ability, .explosion:
            shake = max(shake, event.kind == .ability ? 0.85 : 0.45)
            ring(x: event.x, z: event.z, color: event.kind == .ability ? teal : orange, radius: event.kind == .ability ? 11 : 5)
            burst(x: event.x, z: event.z, color: orange, count: 22)
            smoke(x: event.x, z: event.z, count: 6)
        case .destroyed:
            let large = event.source == .heavy || event.source == .boss
            if large {
                shake = max(shake, 0.75); ring(x: event.x, z: event.z, color: orange, radius: 3)
                smoke(x: event.x, z: event.z, count: 8)
            }
            burst(x: event.x, z: event.z, color: event.source == .raider || large ? pink : teal, count: large ? 22 : 5)
        case .pickup:
            floating(event.text == "+1" ? "+1" : "↑", x: event.x, z: event.z, color: teal, size: 0.65)
            burst(x: event.x, z: event.z, color: teal, count: event.source == .recruitTile ? 3 : 12)
        case .overdrive:
            ring(x: event.x, z: event.z, color: orange, radius: 3)
        case .hit:
            if effects.childNodes.count < 180 {
                let node = box(0.18, 0.18, 0.3, color: .white, glow: true)
                node.position = SCNVector3(Float(event.x), 0.85, Float(event.z))
                effects.addChildNode(node)
                node.runAction(.sequence([.fadeOut(duration: 0.10), .removeFromParentNode()]))
            }
            if damageLabels < 2 && event.source != .raider && event.amount > 0 {
                damageLabels += 1
                floating("\(Int(ceil(event.amount)))", x: event.x, z: event.z, color: .white, size: 0.38)
            }
        default: break
        }
    }

    private func floating(_ text: String, x: Double, z: Double, color: PlatformColor, size: Double) {
        guard effects.childNodes.count < 180 else { return }
        let node = label(text, size: size, color: color)
        node.position = SCNVector3(Float(x), 1.5, Float(z))
        effects.addChildNode(node)
        node.runAction(.sequence([.group([.moveBy(x: 0, y: 1.3, z: 0, duration: 0.6), .fadeOut(duration: 0.65)]), .removeFromParentNode()]))
    }

    private func ring(x: Double, z: Double, color: PlatformColor, radius: Double) {
        guard effects.childNodes.count < 180 else { return }
        let node = SCNNode(geometry: SCNTorus(ringRadius: 0.35, pipeRadius: 0.045))
        node.geometry?.materials = [material(color, glow: true)]
        node.position = SCNVector3(Float(x), 0.18, Float(z))
        effects.addChildNode(node)
        node.runAction(.sequence([.group([.scale(to: radius / 0.35, duration: 0.42), .fadeOut(duration: 0.45)]), .removeFromParentNode()]))
    }

    private func burst(x: Double, z: Double, color: PlatformColor, count: Int) {
        for i in 0..<min(count, max(0, 180 - effects.childNodes.count)) {
            let node = box(0.18, 0.18, 0.2, color: color)
            node.position = SCNVector3(Float(x), 0.7, Float(z)); effects.addChildNode(node)
            let angle = Double(i) * 2.399 + x + z
            let distance = 0.55 + Double(i % 4) * 0.33
            let leap = SCNAction.customAction(duration: 0.55) { n, t in
                let p = Double(t) / 0.55
                n.position = SCNVector3(Float(x + cos(angle) * distance * p), Float(0.7 + sin(p * .pi) * 1.1 - p * 0.6), Float(z + sin(angle) * distance * p))
                n.eulerAngles = SCNVector3(Float(p * 7), Float(p * 4), Float(p * 3))
            }
            node.runAction(.sequence([.group([leap, .sequence([.wait(duration: 0.3), .fadeOut(duration: 0.25)])]), .removeFromParentNode()]))
        }
    }

    private func smoke(x: Double, z: Double, count: Int) {
        for i in 0..<min(count, max(0, 180 - effects.childNodes.count)) {
            let mat = SCNMaterial()
            mat.diffuse.contents = smokeTexture
            mat.lightingModel = .constant; mat.isDoubleSided = true; mat.writesToDepthBuffer = false
            let node = SCNNode(geometry: SCNPlane(width: 1.2, height: 1.2))
            node.geometry?.materials = [mat]
            let angle = Double(i) * 2.4
            node.position = SCNVector3(Float(x + cos(angle) * 0.35), 0.8, Float(z + sin(angle) * 0.35))
            node.constraints = [SCNBillboardConstraint()]
            node.opacity = 0.7; effects.addChildNode(node)
            node.runAction(.sequence([.group([.moveBy(x: cos(angle) * 1.2, y: 1.8, z: sin(angle) * 1.2, duration: 1.1),
                                               .scale(to: 2.7, duration: 1.1), .fadeOut(duration: 1.1)]), .removeFromParentNode()]))
        }
    }

    private func softParticle() -> CGImage? {
        guard let context = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: [PlatformColor(hex: 0x8E8270).withAlphaComponent(0.85).cgColor,
                                                 PlatformColor(hex: 0x393B3A).withAlphaComponent(0).cgColor] as CFArray,
                                        locations: [0, 1]) else { return nil }
        context.drawRadialGradient(gradient, startCenter: CGPoint(x: 32, y: 32), startRadius: 0,
                                   endCenter: CGPoint(x: 32, y: 32), endRadius: 32, options: [])
        return context.makeImage()
    }

    private func roadTexture() -> CGImage? {
        guard let context = CGContext(data: nil, width: 512, height: 512, bitsPerComponent: 8, bytesPerRow: 2048,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(PlatformColor(hex: 0x4E5658).cgColor); context.fill(CGRect(x: 0, y: 0, width: 512, height: 512))
        var state: UInt64 = 37
        func random() -> CGFloat {
            state = state &* 6364136223846793005 &+ 1
            return CGFloat(state >> 33) / CGFloat(UInt32.max >> 1)
        }
        for _ in 0..<6000 {
            let tone = 0.24 + random() * 0.16
            context.setFillColor(CGColor(gray: tone, alpha: 0.3))
            context.fill(CGRect(x: random() * 512, y: random() * 512, width: 0.5 + random() * 1.2, height: 0.8 + random() * 2.5))
        }
        context.setStrokeColor(PlatformColor(hex: 0x27393D).withAlphaComponent(0.4).cgColor)
        context.setLineWidth(0.8)
        for _ in 0..<8 {
            var x = random() * 512, y = random() * 512
            context.move(to: CGPoint(x: x, y: y))
            for _ in 0..<4 { x += random() * 24 - 12; y += random() * 30; context.addLine(to: CGPoint(x: x, y: y)) }
            context.strokePath()
        }
        return context.makeImage()
    }

    private func syncHitboxes(_ game: Game) {
        debugRoot.isHidden = !showsHitboxes
        guard showsHitboxes else { return }
        var seen = Set<Int>()
        func rect(id: Int, x: Double, z: Double, box: CombatBox, height: Double, color: PlatformColor) {
            seen.insert(id)
            let node: SCNNode
            if let existing = debugRects[id] { node = existing }
            else {
                let geometry = SCNBox(width: box.halfWidth * 2, height: height, length: box.halfDepth * 2, chamferRadius: 0)
                let mat = SCNMaterial(); mat.diffuse.contents = color; mat.emission.contents = color
                mat.lightingModel = .constant; mat.fillMode = .lines; mat.readsFromDepthBuffer = false
                geometry.materials = [mat]; node = SCNNode(geometry: geometry)
                debugRects[id] = node; debugRoot.addChildNode(node)
            }
            node.position = SCNVector3(Float(x), Float(height / 2), Float(z + box.offsetZ))
        }
        for e in game.entities {
            let height = e.kind == .boss ? 4.6 : (e.kind == .heavy ? 2.6 : (e.kind == .specialist ? 3 : 1))
            rect(id: e.id, x: e.x, z: e.z, box: e.hitbox, height: height, color: .yellow)
        }
        for (index, pos) in SquadFormation.positions(count: game.squad).enumerated() {
            rect(id: -index - 1, x: game.playerX + pos.x, z: Game.playerZ + pos.z,
                 box: SquadFormation.body, height: 1.1, color: teal)
        }
        for id in Array(debugRects.keys) where !seen.contains(id) { debugRects.removeValue(forKey: id)?.removeFromParentNode() }
    }

    private func box(_ w: Double, _ h: Double, _ l: Double, color: PlatformColor, glow: Bool = false) -> SCNNode {
        let key = "\(w)/\(h)/\(l)/\(color.description)/\(glow)"
        if let cached = geometryCache[key] { return SCNNode(geometry: cached) }
        let geometry = SCNBox(width: w, height: h, length: l, chamferRadius: min(0.035, min(w, h) / 5))
        geometry.materials = [material(color, glow: glow)]
        geometryCache[key] = geometry
        return SCNNode(geometry: geometry)
    }
    private func material(_ color: PlatformColor, glow: Bool = false) -> SCNMaterial {
        let key = "\(color.description)-\(glow)"
        if let cached = materialCache[key] { return cached }
        let mat = SCNMaterial()
        mat.diffuse.contents = color
        mat.roughness.contents = 0.85
        if glow { mat.emission.contents = color; mat.lightingModel = .constant }
        else { mat.lightingModel = .blinn }
        materialCache[key] = mat
        return mat
    }
    private func label(_ string: String, size: Double, color: PlatformColor) -> SCNNode {
        let text = SCNText(string: string, extrusionDepth: 0)
        #if os(macOS)
        text.font = NSFont.monospacedSystemFont(ofSize: 1, weight: .heavy)
        #else
        text.font = UIFont.monospacedSystemFont(ofSize: 1, weight: .heavy)
        #endif
        text.flatness = 0.2
        text.materials = [material(color, glow: true)]
        let node = SCNNode(geometry: text)
        node.scale = SCNVector3(Float(size), Float(size), Float(size))
        centerText(node)
        return node
    }
    private func centerText(_ node: SCNNode) {
        let (min, max) = node.boundingBox
        node.pivot = SCNMatrix4MakeTranslation((min.x + max.x) / 2, min.y, 0)
    }
}

extension PlatformColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                  blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}
