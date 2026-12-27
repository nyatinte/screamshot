import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count >= 3 else { exit(2) }
let inputURL = URL(fileURLWithPath: args[1])
let outputURL = URL(fileURLWithPath: args[2])
guard let source = CGImageSourceCreateWithURL(inputURL as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { exit(1) }
let width = image.width
let height = image.height
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
ctx.interpolationQuality = .high
ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
guard let data = ctx.data else { exit(1) }
let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
let side = CGFloat(width)
let margin = 100.0 / 1024.0 * side
let art = side - 2.0 * margin
let half = art / 2.0
let center = side / 2.0
let exponent = 5.0
for y in 0..<height {
    for x in 0..<width {
        let u = abs((CGFloat(x) + 0.5 - center) / half)
        let v = abs((CGFloat(y) + 0.5 - center) / half)
        let f = pow(u, exponent) + pow(v, exponent)
        var coverage: CGFloat
        if f < 0.5 {
            coverage = 1.0
        } else {
            let gradient = exponent * sqrt(pow(u, 2.0 * exponent - 2.0) + pow(v, 2.0 * exponent - 2.0)) * (2.0 / art)
            let distance = (f - 1.0) / max(gradient, 1e-9)
            coverage = min(1.0, max(0.0, 0.5 - distance))
        }
        let index = (y * width + x) * 4
        let alpha = CGFloat(pixels[index + 3]) / 255.0
        let mask = coverage * alpha
        let r = CGFloat(pixels[index]) * coverage
        let g = CGFloat(pixels[index + 1]) * coverage
        let b = CGFloat(pixels[index + 2]) * coverage
        pixels[index] = UInt8(max(0.0, min(255.0, r + 0.5)))
        pixels[index + 1] = UInt8(max(0.0, min(255.0, g + 0.5)))
        pixels[index + 2] = UInt8(max(0.0, min(255.0, b + 0.5)))
        pixels[index + 3] = UInt8(max(0.0, min(255.0, mask * 255.0 + 0.5)))
    }
}
guard let rendered = ctx.makeImage() else { exit(1) }
guard let destination = CGImageDestinationCreateWithURL(outputURL as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(1) }
CGImageDestinationAddImage(destination, rendered, nil)
if !CGImageDestinationFinalize(destination) { exit(1) }
