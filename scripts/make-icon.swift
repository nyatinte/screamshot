import AppKit
import CoreGraphics
import Foundation

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "assets/icon-1024.png"
let size = 1024
let cs = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
ctx.translateBy(x: 0, y: CGFloat(size))
ctx.scaleBy(x: 1, y: -1)
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)
ctx.interpolationQuality = .high

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xff) / 255
    let g = CGFloat((hex >> 8) & 0xff) / 255
    let b = CGFloat(hex & 0xff) / 255
    return CGColor(red: r, green: g, blue: b, alpha: alpha)
}

let tile = CGPath(roundedRect: CGRect(x: 0, y: 0, width: 1024, height: 1024), cornerWidth: 224, cornerHeight: 224, transform: nil)
ctx.saveGState()
ctx.addPath(tile)
ctx.clip()
let bg = CGGradient(colorsSpace: cs, colors: [rgb(0x2a1116), rgb(0x140c0e), rgb(0x0b0b0c)] as CFArray, locations: [0, 0.55, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 0), end: CGPoint(x: 512, y: 1024), options: [])
let glow = CGGradient(colorsSpace: cs, colors: [rgb(0xdc1f3a, 0.34), rgb(0xdc1f3a, 0.0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 520), startRadius: 0, endCenter: CGPoint(x: 512, y: 520), endRadius: 520, options: [])
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tile)
ctx.setStrokeColor(rgb(0xdc1f3a, 0.28))
ctx.setLineWidth(10)
ctx.strokePath()
ctx.restoreGState()

let center = CGPoint(x: 512, y: 634.75)
let radius: CGFloat = 276.5
let tip = CGPoint(x: 512, y: 139.4)
let tipR: CGFloat = 35
let leftT = CGPoint(x: 282.75, y: 480.75)
let rightT = CGPoint(x: 741.25, y: 480.75)
let drop = CGMutablePath()
drop.move(to: leftT)
drop.addArc(tangent1End: tip, tangent2End: rightT, radius: 70)
drop.addLine(to: rightT)
let a0 = atan2(rightT.y - center.y, rightT.x - center.x)
let a1 = atan2(leftT.y - center.y, leftT.x - center.x) + 2 * .pi
drop.addArc(center: center, radius: radius, startAngle: a0, endAngle: a1, clockwise: false)
drop.closeSubpath()

ctx.saveGState()
ctx.addPath(drop)
ctx.clip()
let dropFill = CGGradient(colorsSpace: cs, colors: [rgb(0xff4356), rgb(0xdc1f3a), rgb(0xa60f25)] as CFArray, locations: [0, 0.52, 1])!
ctx.drawLinearGradient(dropFill, start: CGPoint(x: 512, y: 139), end: CGPoint(x: 512, y: 912), options: [])
let sheen = CGGradient(colorsSpace: cs, colors: [rgb(0xffffff, 0.26), rgb(0xffffff, 0.0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(sheen, startCenter: CGPoint(x: 430, y: 470), startRadius: 0, endCenter: CGPoint(x: 430, y: 470), endRadius: 270, options: [])
ctx.restoreGState()

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 30, color: rgb(0x000000, 0.35))
ctx.addPath(drop)
ctx.setStrokeColor(rgb(0xffffff, 0.10))
ctx.setLineWidth(4)
ctx.strokePath()
ctx.restoreGState()

let baseFont = NSFont.systemFont(ofSize: 350, weight: .heavy)
let desc = baseFont.fontDescriptor.withDesign(.rounded) ?? baseFont.fontDescriptor
let font = NSFont(descriptor: desc, size: 350) ?? baseFont
let attrs: [NSAttributedString.Key: Any] = [
    .font: font,
    .foregroundColor: NSColor(calibratedRed: 1.0, green: 0.975, blue: 0.975, alpha: 1.0),
    .kern: -6.0,
]
let letter = NSAttributedString(string: "S", attributes: attrs)
let ls = letter.size()
let ns = NSGraphicsContext(cgContext: ctx, flipped: true)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = ns
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 8), blur: 18, color: rgb(0x4a0712, 0.55))
letter.draw(at: NSPoint(x: 512 - ls.width / 2, y: 652 - ls.height / 2))
ctx.restoreGState()
NSGraphicsContext.restoreGraphicsState()

guard let image = ctx.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: image)
guard let data = rep.representation(using: .png, properties: [:]) else { exit(1) }
try data.write(to: URL(fileURLWithPath: outPath))
