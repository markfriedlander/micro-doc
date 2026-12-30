// Reads the text in a scanned PDF (pages that are pictures) with the Mac's own Vision framework.
//   swift tools/ocr_pdf.swift file.pdf [max pages]   -> text on stdout
// Used by tools/check_quotes.py only when pdftotext finds no text at all. Nothing leaves the Mac.
import Foundation
import PDFKit
import Vision

let args = CommandLine.arguments
guard args.count > 1, let doc = PDFDocument(url: URL(fileURLWithPath: args[1])) else { exit(1) }
let limit = args.count > 2 ? Int(args[2]) ?? 40 : 40
for n in 0..<min(doc.pageCount, limit) {
    guard let page = doc.page(at: n) else { continue }
    let box = page.bounds(for: .mediaBox), scale: CGFloat = 3
    let w = Int(box.width * scale), h = Int(box.height * scale)
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { continue }
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.scaleBy(x: scale, y: scale)
    page.draw(with: .mediaBox, to: ctx)
    guard let image = ctx.makeImage() else { continue }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false   // report what is printed, don't guess words
    try? VNImageRequestHandler(cgImage: image).perform([request])
    for line in request.results ?? [] { print(line.topCandidates(1).first?.string ?? "") }
    print("")
}
