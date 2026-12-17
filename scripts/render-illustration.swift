import AppKit
import WebKit

// Rasterize authored SVG filters/masks with WebKit instead of the asset compiler.
// Usage: swift scripts/render-illustration.swift input.svg output.png pixelWidth
let input = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])
let pixelWidth = Double(CommandLine.arguments[3])!
let data = try Data(contentsOf: input)
let source = String(decoding: data, as: UTF8.self)
let regex = try NSRegularExpression(pattern: #"viewBox="([^"]+)""#)
let match = regex.firstMatch(in: source, range: NSRange(source.startIndex..., in: source))!
let box = source[Range(match.range(at: 1), in: source)!].split(separator: " ").compactMap { Double($0) }
let pixelHeight = ceil(pixelWidth * box[3] / box[2])
let app = NSApplication.shared
let web = WKWebView(frame: NSRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
web.setValue(false, forKey: "drawsBackground")
let window = NSWindow(contentRect: web.frame, styleMask: .borderless, backing: .buffered, defer: false)
window.contentView = web
let html = """
<html><head><style>html,body{margin:0;background:transparent;overflow:hidden}img{display:block;width:100%;height:auto}</style></head>
<body><img src="data:image/svg+xml;base64,\(data.base64EncodedString())"></body></html>
"""
web.loadHTMLString(html, baseURL: nil)
func pump() { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
var loaded = false
let deadline = Date().addingTimeInterval(15)
while !loaded && Date() < deadline {
    var checked = false
    web.evaluateJavaScript("document.images.length === 1 && document.images[0].complete && document.images[0].naturalWidth > 0") { value, _ in
        loaded = value as? Bool == true
        checked = true
    }
    while !checked && Date() < deadline { pump() }
}
precondition(loaded, "SVG did not load")
var done = false
var failure: Error?
web.takeSnapshot(with: nil) { image, error in
    do {
        if let error { throw error }
        guard let image else { fatalError("Missing snapshot") }
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(pixelWidth), pixelsHigh: Int(pixelHeight),
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        NSGraphicsContext.restoreGraphicsState()
        try bitmap.representation(using: .png, properties: [:])!.write(to: output)
        print("Rendered \(output.lastPathComponent): \(Int(pixelWidth)) × \(Int(pixelHeight))")
    } catch { failure = error }
    done = true
}
while !done { pump() }
if let failure { throw failure }
