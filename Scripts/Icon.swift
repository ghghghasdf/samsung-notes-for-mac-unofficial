import AppKit
import ImageIO

// Generate standard and Retina representations from the approved artwork.
// The opaque tile is centred at (640, 640) in the nominal 1280 px canvas.
// Clip only the outer fringe so transparent specks don't show on a dark Dock.
let arguments = CommandLine.arguments
guard arguments.count == 3,
      let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: arguments[1]) as CFURL, nil),
      let artwork = CGImageSourceCreateImageAtIndex(source, 0, nil),
      artwork.width == 1254, artwork.height == 1254 else {
    fatalError("Expected the original 1254 × 1254 OrangeScroll.png")
}
let output = URL(fileURLWithPath: arguments[2], isDirectory: true)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let mask = CGMutablePath()
// Continuous corners follow the edge of the white tile in source pixels.
for corner in 0..<4 {
    let transform = CGAffineTransform(translationX: 640, y: 640)
        .rotated(by: CGFloat(corner) * .pi / 2)
        .translatedBy(x: -640, y: -640)
    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x, y: y).applying(transform)
    }
    let start = point(128, 440)
    if corner == 0 { mask.move(to: start) } else { mask.addLine(to: start) }
    mask.addCurve(to: point(206, 206), control1: point(128, 328), control2: point(158, 254))
    mask.addCurve(to: point(440, 128), control1: point(254, 158), control2: point(328, 128))
}
mask.closeSubpath()

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = .high
        context.scaleBy(x: CGFloat(pixels) / 1280, y: CGFloat(pixels) / 1280)
        context.addPath(mask)
        context.clip()
        context.draw(artwork, in: CGRect(x: 0, y: 1280 - artwork.height,
                                         width: artwork.width, height: artwork.height))
        let suffix = scale == 2 ? "@2x" : ""
        let path = output.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        let rep = NSBitmapImageRep(cgImage: context.makeImage()!)
        try rep.representation(using: .png, properties: [:])!.write(to: path)
    }
}
