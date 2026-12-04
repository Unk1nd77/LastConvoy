import SwiftUI
#if canImport(ConvoyKit)
import ConvoyKit
#endif

@main
struct LastConvoyApp: App {
    init() {
        if let index = CommandLine.arguments.firstIndex(of: "--render-motion"), CommandLine.arguments.count > index + 1 {
            do {
                try PreviewExporter.exportMotion(to: CommandLine.arguments[index + 1])
                exit(0)
            } catch {
                print("Motion export error: \(error)"); exit(1)
            }
        }
        if let index = CommandLine.arguments.firstIndex(of: "--render-previews"), CommandLine.arguments.count > index + 1 {
            do {
                try PreviewExporter.export(to: CommandLine.arguments[index + 1])
                exit(0)
            } catch {
                print("Preview error: \(error)")
                exit(1)
            }
        }
    }
    var body: some Scene {
        WindowGroup("Последний конвой") {
            ConvoyRootView()
        }
        .defaultSize(width: 430, height: 860)
        .windowResizability(.contentSize)
    }
}
