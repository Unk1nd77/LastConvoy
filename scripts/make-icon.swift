import AppKit

// Original code-drawn icon; no external assets.
let size = 1024
let space = CGColorSpaceCreateDeviceRGB()
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                        bytesPerRow: size * 4, space: space,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func color(_ hex: UInt32) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}
func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ hex: UInt32, radius: CGFloat = 0) {
    context.setFillColor(color(hex))
    context.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.fillPath()
}
rect(0, 0, 1024, 1024, 0x102328)
let road = CGMutablePath()
road.move(to: CGPoint(x: 100, y: 0)); road.addLine(to: CGPoint(x: 367, y: 1024))
road.addLine(to: CGPoint(x: 657, y: 1024)); road.addLine(to: CGPoint(x: 924, y: 0)); road.closeSubpath()
context.setFillColor(color(0x2F4548)); context.addPath(road); context.fillPath()
for y in stride(from: 60, through: 930, by: 170) { rect(501, CGFloat(y), 22, 90, 0xFFBF65, radius: 8) }
for (x, y) in [(CGFloat(245), CGFloat(300)), (CGFloat(575), CGFloat(300)), (CGFloat(410), CGFloat(565))] {
    rect(x + 12, y - 12, 185, 200, 0x09181D, radius: 20)
    rect(x + 25, y - 65, 49, 92, 0x132F37, radius: 12)
    rect(x + 105, y - 65, 49, 92, 0x132F37, radius: 12)
    rect(x, y + 22, 180, 134, 0x55E1C5, radius: 23)
    rect(x + 33, y + 102, 115, 117, 0x243D45, radius: 23)
    rect(x + 25, y + 145, 132, 78, 0x6FEBD1, radius: 23)
    rect(x + 159, y + 72, 28, 145, 0x0C2028, radius: 9)
}
let image = context.makeImage()!
let bitmap = NSBitmapImageRep(cgImage: image)
let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
try bitmap.representation(using: .png, properties: [:])!.write(to: output)
