// Composes a Mac App Store screenshot: 2880x1800, opaque, a caption above a window snapshot.
// swift Tools/make_appstore_shot.swift <in.png> <out.png> "<caption>" [x y w h crop in pixels] [light]
import AppKit

let a = CommandLine.arguments
guard a.count >= 4, let source = NSImage(contentsOfFile: a[1]),
      let srcRep = source.representations.first as? NSBitmapImageRep ?? NSBitmapImageRep(data: source.tiffRepresentation!) else {
    print("usage: in out caption [x y w h] [light]"); exit(1)
}
let light = a.last == "light"
var crop = CGRect(x: 0, y: 0, width: srcRep.pixelsWide, height: srcRep.pixelsHigh)
if a.count >= 8, let x = Double(a[4]), let y = Double(a[5]), let w = Double(a[6]), let h = Double(a[7]) {
    crop = CGRect(x: x, y: y, width: w, height: h)
}
let W = 2880, H = 1800
// Drawn into an opaque CGContext (noneSkipLast), so the PNG has no alpha channel, which
// App Store Connect rejects as "dimensions are wrong".
let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
let bounds = NSRect(x: 0, y: 0, width: W, height: H)
let top = light ? NSColor(srgbRed: 0.93, green: 0.95, blue: 0.98, alpha: 1) : NSColor(srgbRed: 0.10, green: 0.12, blue: 0.20, alpha: 1)
let bottom = light ? NSColor(srgbRed: 0.80, green: 0.86, blue: 0.95, alpha: 1) : NSColor(srgbRed: 0.03, green: 0.04, blue: 0.08, alpha: 1)
NSGradient(starting: bottom, ending: top)!.draw(in: bounds, angle: 90)

let style = NSMutableParagraphStyle(); style.alignment = .center
let caption = NSAttributedString(string: a[3], attributes: [
    .font: NSFont.systemFont(ofSize: 92, weight: .bold),
    .foregroundColor: light ? NSColor(white: 0.1, alpha: 1) : NSColor.white,
    .paragraphStyle: style])
caption.draw(in: NSRect(x: 100, y: H - 230, width: W - 200, height: 140))

// The snapshot, cropped (crop is in top-left pixel coordinates), fitted below the caption.
guard let cg = srcRep.cgImage?.cropping(to: crop) else { exit(1) }
let area = NSRect(x: 140, y: 90, width: W - 280, height: H - 360)
let scale = min(area.width / crop.width, area.height / crop.height)
let size = NSSize(width: crop.width * scale, height: crop.height * scale)
let frame = NSRect(x: (CGFloat(W) - size.width) / 2, y: area.minY + (area.height - size.height) / 2, width: size.width, height: size.height)
let shadow = NSShadow(); shadow.shadowBlurRadius = 60; shadow.shadowOffset = NSSize(width: 0, height: -20)
shadow.shadowColor = NSColor.black.withAlphaComponent(light ? 0.25 : 0.6)
NSGraphicsContext.saveGraphicsState()
shadow.set()
let path = NSBezierPath(roundedRect: frame, xRadius: 28, yRadius: 28)
(light ? NSColor.white : NSColor.black).setFill(); path.fill()
NSGraphicsContext.restoreGraphicsState()
NSGraphicsContext.saveGraphicsState()
path.addClip()
NSImage(cgImage: cg, size: crop.size).draw(in: frame)
NSGraphicsContext.restoreGraphicsState()
NSGraphicsContext.restoreGraphicsState()
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[2]) as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
CGImageDestinationFinalize(dest)
print("\(a[2]) scale \(String(format: "%.2f", scale))")
