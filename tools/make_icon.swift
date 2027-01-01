// Turn the supplied rounded, white-bordered icon render into full-bleed square
// iOS artwork: paint black, then draw the source clipped to a rounded rect inset
// inside its own border (iOS applies the corner mask itself).
// The app's icon since 2026-12-31 was made another way; this script made the one before it.
// Usage: swift tools/make_icon.swift design/icon-source.webp out.png
import AppKit
let a = CommandLine.arguments
guard let src = NSImage(contentsOfFile: a[1]), let cg = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else { exit(1) }
let S = 1024, W = CGFloat(cg.width)
let ctx = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))
let k = CGFloat(S) / W
let inset = 60 * k, radius = 250 * k
ctx.addPath(CGPath(roundedRect: CGRect(x: inset, y: inset, width: CGFloat(S) - 2 * inset, height: CGFloat(S) - 2 * inset),
                   cornerWidth: radius, cornerHeight: radius, transform: nil))
ctx.clip()
ctx.interpolationQuality = .high
ctx.draw(cg, in: CGRect(x: 0, y: 0, width: S, height: S))
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
print("wrote \(a[2])")
