// Rasterise a house-style SVG diagram to a transparent PNG mask (black ink on clear).
// The app renders it as a template image tinted with the theme ink, so one file
// works in paper and dark modes.  Usage: swift tools/svg2png.swift in.svg out.png [heightPx]
import AppKit

let args = CommandLine.arguments
guard args.count >= 3 else { print("usage: svg2png in.svg out.png [heightPx]"); exit(2) }
var svg = try String(contentsOfFile: args[1], encoding: .utf8)
svg = svg.replacingOccurrences(of: "currentColor", with: "#000000")
guard let image = NSImage(data: Data(svg.utf8)) else { print("could not parse svg"); exit(1) }
let targetH = args.count > 3 ? CGFloat(Double(args[3]) ?? 900) : 900
let scale = targetH / image.size.height
let w = Int(image.size.width * scale), h = Int(targetH)
guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { exit(1) }
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor.clear.set()
NSRect(x: 0, y: 0, width: w, height: h).fill()
image.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
NSGraphicsContext.restoreGraphicsState()
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
print("wrote \(args[2]) \(w)x\(h)")
