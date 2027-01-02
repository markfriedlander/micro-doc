// Can the app draw this? Compiled together with app/Shared/LineDrawing.swift, the very code that
// draws on the phone. Names the SVG files it can't read, and fails if there are any.
//   swiftc tools/check_drawings.swift app/Shared/LineDrawing.swift -o check && ./check a.svg b.svg …
//   ./check --png WIDTH in.svg out.png     the drawing as the phone would show it, black on clear
import Foundation
import ImageIO

@main struct Check {
    static func main() {
        let a = CommandLine.arguments
        if a.count == 5, a[1] == "--png", let wide = Int(a[2]) {
            guard let d = LineDrawing(file: URL(fileURLWithPath: a[3])) else { print("can't be drawn: \(a[3])"); exit(1) }
            let high = Int((CGFloat(wide) / d.aspect).rounded())
            let c = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.translateBy(x: 0, y: CGFloat(high)); c.scaleBy(x: 1, y: -1)
            d.draw(in: c, CGRect(x: 0, y: 0, width: wide, height: high), ink: CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            let out = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[4]) as CFURL, "public.png" as CFString, 1, nil)!
            CGImageDestinationAddImage(out, c.makeImage()!, nil); exit(CGImageDestinationFinalize(out) ? 0 : 1)
        }
        let bad = a.dropFirst().filter { LineDrawing(file: URL(fileURLWithPath: $0)) == nil }
        for f in bad { print("can't be drawn: \(f)") }
        exit(bad.isEmpty ? 0 : 1)
    }
}
