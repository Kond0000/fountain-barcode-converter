import AppKit

// Match public/favicon.svg, with an opaque square canvas for iPadOS masking.
let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 4096,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.scaleBy(x: 16, y: 16)
context.setFillColor(CGColor(red: 8/255, green: 15/255, blue: 23/255, alpha: 1))
context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
context.setFillColor(CGColor(gray: 1, alpha: 1))
context.addPath(CGPath(roundedRect: CGRect(x: 9, y: 11, width: 46, height: 42), cornerWidth: 6, cornerHeight: 6, transform: nil))
context.fillPath()
context.setFillColor(CGColor(red: 32/255, green: 40/255, blue: 51/255, alpha: 1))
for (x, width) in [(16, 3), (21, 6), (29, 2), (34, 4), (40, 2), (45, 4)] {
    context.addPath(CGPath(roundedRect: CGRect(x: x, y: 22, width: width, height: 24), cornerWidth: 0.75, cornerHeight: 0.75, transform: nil))
    context.fillPath()
}
context.addPath(CGPath(roundedRect: CGRect(x: 20, y: 15, width: 24, height: 3), cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
context.fillPath()
let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
