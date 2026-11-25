import AppKit
import CoreText

// Renders the 1024 px app icon to PNG: render <mac|ios> <out.png>.
// The design is a gold knight over a faint 5x5 board. `mac` draws it inside the standard macOS
// squircle with transparent margins; `ios` fills an opaque square, because iOS applies its own mask.
let size: CGFloat = 1024
let platform = CommandLine.arguments[1]
let out = CommandLine.arguments[2]

func srgb(_ hex: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
let darkSquare = srgb(0x151515)
let lightSquare = srgb(0x262626)
let goldTop = srgb(0xF2D57E)
let goldBottom = srgb(0xC99E33)
let outline = srgb(0x0D0D0D)

let px = Int(size)
guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: (platform == "ios" ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue)
else { fatalError("bitmap") }

let art: CGRect
switch platform {
case "mac":
    art = CGRect(x: 0, y: 0, width: size, height: size).insetBy(dx: size * 0.1, dy: size * 0.1)
    ctx.addPath(CGPath(roundedRect: art, cornerWidth: art.width * 0.224, cornerHeight: art.width * 0.224, transform: nil))
    ctx.clip()
case "ios":
    art = CGRect(x: 0, y: 0, width: size, height: size)
default:
    fatalError("unknown platform \(platform)")
}
let unit = art.width / 100 // the mocks were drawn on a 100-unit canvas

// Board. The top-left square is the lighter one; CoreGraphics counts rows from the bottom.
let square = art.width / 5
for row in 0..<5 {
    for column in 0..<5 {
        ctx.setFillColor((4 - row + column).isMultiple(of: 2) ? lightSquare : darkSquare)
        ctx.fill(CGRect(x: art.minX + CGFloat(column) * square, y: art.minY + CGFloat(row) * square,
                        width: square, height: square))
    }
}

// Knight: the same Unicode glyph the app's board uses, as a path so it can take a gradient.
let font = CTFontCreateWithName("Apple Symbols" as CFString, 78 * unit, nil)
var character: UniChar = 0x265E
var glyph: CGGlyph = 0
guard CTFontGetGlyphsForCharacters(font, &character, &glyph, 1),
      let glyphPath = CTFontCreatePathForGlyph(font, glyph, nil) else { fatalError("no knight glyph") }
let bounds = glyphPath.boundingBoxOfPath
var place = CGAffineTransform(translationX: art.midX - bounds.midX, y: art.midY - bounds.midY)
guard let knight = glyphPath.copy(using: &place) else { fatalError("knight transform") }

ctx.addPath(knight)
ctx.setStrokeColor(outline)
ctx.setLineWidth(1.2 * unit)
ctx.setLineJoin(.round)
ctx.strokePath()

ctx.saveGState()
ctx.addPath(knight)
ctx.clip()
let gold = CGGradient(colorsSpace: nil, colors: [goldTop, goldBottom] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gold, start: CGPoint(x: 0, y: art.maxY - 10 * unit), end: CGPoint(x: 0, y: art.minY + 10 * unit), options: [])
ctx.restoreGState()

guard let image = ctx.makeImage(),
      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { fatalError("encode") }
try! png.write(to: URL(fileURLWithPath: out))
