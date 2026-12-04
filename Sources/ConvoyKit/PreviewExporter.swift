#if os(macOS)
import AppKit
import SceneKit
import SwiftUI
import Metal
#if canImport(ConvoyCore)
import ConvoyCore
#endif

@MainActor
public enum PreviewExporter {
    /// Captures the actual 3D renderer and the actual SwiftUI overlay offscreen.
    /// Does not automate the desktop or require Screen Recording permission.
    public static func export(to directory: String) throws {
        _ = NSApplication.shared
        let url = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for (name, seconds) in [("menu", 0.0), ("gameplay", 0.1), ("combat", 23.5), ("boss", 59.0), ("hitboxes", 11.8)] {
            let session = GameSession()
            session.preparePreview(seconds: seconds)
            if name == "hitboxes" { session.world.showsHitboxes = true; session.world.sync(session.game, events: []) }
            let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
            renderer.scene = session.world.scene
            renderer.pointOfView = session.world.camera
            _ = renderer.snapshot(atTime: 0, with: CGSize(width: 430, height: 860), antialiasingMode: .multisampling2X)
            session.snapshotImage = renderer.snapshot(atTime: 0.12, with: CGSize(width: 860, height: 1720), antialiasingMode: .multisampling2X)
            let view = ConvoyRootView(session: session).frame(width: 430, height: 860)
            let imageRenderer = ImageRenderer(content: view)
            imageRenderer.scale = 2
            guard let image = imageRenderer.nsImage, let tiff = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let png = bitmap.representation(using: .png, properties: [:]) else {
                throw NSError(domain: "LastConvoy.Preview", code: 1)
            }
            try png.write(to: url.appendingPathComponent("\(name).png"))
            print("Rendered \(name).png")
        }
    }

    public static func exportMotion(to directory: String) throws {
        _ = NSApplication.shared
        let url = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let session = GameSession()
        session.preparePreview(seconds: 0)
        session.game.start(seed: 42)
        session.world.reset()
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = session.world.scene; renderer.pointOfView = session.world.camera
        let began = CFAbsoluteTimeGetCurrent()
        // Advance to the first mech encounter, then capture six seconds of real simulation.
        for tick in 0..<660 {
            if tick % 9 == 0 { PlaytestDriver.steer(session.game) }
            session.game.update(delta: 1.0 / 60); _ = session.game.drainEvents()
        }
        for frame in 0..<120 {
            try autoreleasepool {
                for step in 0..<3 {
                    let tick = 660 + frame * 3 + step
                    if tick % 9 == 0 { PlaytestDriver.steer(session.game) }
                    session.game.update(delta: 1.0 / 60)
                }
                session.world.sync(session.game, events: session.game.drainEvents())
                let image = renderer.snapshot(atTime: Double(frame) / 20, with: CGSize(width: 430, height: 860), antialiasingMode: .multisampling2X)
                guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
                      let jpeg = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else {
                    throw NSError(domain: "LastConvoy.Motion", code: 1)
                }
                try jpeg.write(to: url.appendingPathComponent(String(format: "frame_%03d.jpg", frame)))
            }
        }
        print("Rendered 120 frames in \(String(format: "%.2f", CFAbsoluteTimeGetCurrent() - began))s (includes offscreen readback and JPEG encoding)")
    }
}
#endif
