import AppKit

// Renders a 1024x1024 app icon (no transparency): dark navy gradient + "♪".
let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"
let size = NSSize(width: 1024, height: 1024)
let image = NSImage(size: size)
image.lockFocus()

let rect = NSRect(origin: .zero, size: size)
let gradient = NSGradient(colors: [
    NSColor(red: 0.48, green: 0.30, blue: 1.0, alpha: 1),
    NSColor(red: 0.05, green: 0.06, blue: 0.10, alpha: 1)
])!
gradient.draw(in: rect, angle: -60)

// Soft glow circle behind the digits.
NSColor(red: 1.0, green: 0.37, blue: 0.48, alpha: 0.22).setFill()
NSBezierPath(ovalIn: NSRect(x: 212, y: 212, width: 600, height: 600)).fill()

let text = "♪" as NSString
let font = NSFont.systemFont(ofSize: 560, weight: .heavy)
let attrs: [NSAttributedString.Key: Any] = [
    .font: font,
    .foregroundColor: NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1)
]
let textSize = text.size(withAttributes: attrs)
text.draw(at: NSPoint(x: (1024 - textSize.width) / 2, y: (1024 - textSize.height) / 2),
          withAttributes: attrs)
image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("icon render failed")
}
try png.write(to: URL(fileURLWithPath: outPath))
print("icon written to \(outPath)")
