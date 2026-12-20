#!/usr/bin/env swift
// Generates the app icon in the same periodic-table style as M3 Tracker: atomic number
// "27", tipped 45° to the left, the "Hl" symbol, and the name along the bottom, on
// a warm amber heat-map orange.
// Run with:
//   swift Tools/generate_icon.swift
//
// Produces two variants, because the name is an unreadable smudge at the 16
// and 32 point sizes macOS uses in Finder lists and dialogs:
//   Resources/AppIcon.png       — full tile, used from 128pt up
//   Resources/AppIcon-small.png — no name, larger symbol, used at 16-64pt

import AppKit

let textColor = NSColor.black

/// Faint chart lines behind the symbol (1 = week strip, the one in use; 0 = none). `ICON_CHART=n` picks one for previews.
let chartVariant = Int(ProcessInfo.processInfo.environment["ICON_CHART"] ?? "") ?? 1

func drawChartBackground(variant: Int, in t: CGRect, ctx: CGContext) {
    guard variant > 0 else { return }
    let s = t.width
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: t.minX + x * s, y: t.minY + y * s) }
    let ink = NSColor.white.withAlphaComponent(0.22).cgColor
    let soft = NSColor.white.withAlphaComponent(0.13).cgColor
    ctx.saveGState()
    ctx.setLineCap(.round); ctx.setLineJoin(.round)
    switch variant {
    case 1: // week strip
        // Inset from every edge, so the bars float inside the tile.
        let tops: [CGFloat] = [0.30, 0.42, 0.36, 0.55, 0.68, 0.62, 0.84]
        let inset = s * 0.09, step = (s - inset * 2) / 7, w = step * 0.68
        ctx.setFillColor(NSColor.white.withAlphaComponent(0.18).cgColor)
        for (i, top) in tops.enumerated() {
            let x = t.minX + inset + CGFloat(i) * step + (step - w) / 2
            let h = (top - 0.09) * s
            ctx.addPath(CGPath(roundedRect: CGRect(x: x, y: t.minY + inset, width: w, height: h), cornerWidth: w / 2, cornerHeight: w / 2, transform: nil))
        }
        ctx.fillPath()
    case 2: // sparkline
        let ys: [CGFloat] = [0.30, 0.42, 0.36, 0.58, 0.50, 0.70, 0.62, 0.84]
        ctx.move(to: p(-0.02, ys[0]))
        for (i, y) in ys.enumerated() { ctx.addLine(to: p(CGFloat(i) / CGFloat(ys.count - 1) * 1.04 - 0.02, y)) }
        ctx.setStrokeColor(ink); ctx.setLineWidth(s * 0.03); ctx.strokePath()
    case 3: // heat grid
        let levels: [CGFloat] = [0.3, 1, 0.5, 0.2, 0.8, 0.6, 0.2, 1, 0.4, 0.7, 0.3, 0.9, 0.6, 0.2, 0.8, 0.5]
        let n = 4, gap = s * 0.035, cell = (s - gap * CGFloat(n + 1)) / CGFloat(n)
        for r in 0..<n { for c in 0..<n {
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.05 + 0.13 * levels[r * n + c]).cgColor)
            let rect = CGRect(x: t.minX + gap + CGFloat(c) * (cell + gap), y: t.minY + gap + CGFloat(r) * (cell + gap), width: cell, height: cell)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: cell * 0.18, cornerHeight: cell * 0.18, transform: nil)); ctx.fillPath()
        } }
    case 4: // area chart
        let ys: [CGFloat] = [0.25, 0.34, 0.30, 0.48, 0.42, 0.60, 0.55, 0.72]
        ctx.move(to: p(0, 0)); for (i, y) in ys.enumerated() { ctx.addLine(to: p(CGFloat(i) / CGFloat(ys.count - 1), y)) }
        ctx.addLine(to: p(1, 0)); ctx.closePath(); ctx.setFillColor(soft); ctx.fillPath()
        ctx.move(to: p(0, ys[0])); for (i, y) in ys.enumerated() { ctx.addLine(to: p(CGFloat(i) / CGFloat(ys.count - 1), y)) }
        ctx.setStrokeColor(ink); ctx.setLineWidth(s * 0.018); ctx.strokePath()
    case 5: // grid lines + step line
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.10).cgColor); ctx.setLineWidth(s * 0.008)
        for i in 1...4 { let y = CGFloat(i) * 0.2; ctx.move(to: p(0, y)); ctx.addLine(to: p(1, y)) }
        ctx.strokePath()
        let ys: [CGFloat] = [0.28, 0.40, 0.34, 0.52, 0.64, 0.58, 0.80]
        ctx.move(to: p(0, ys[0]))
        for (i, y) in ys.enumerated() { let x0 = CGFloat(i) / CGFloat(ys.count); ctx.addLine(to: p(x0, y)); ctx.addLine(to: p(x0 + 1 / CGFloat(ys.count), y)) }
        ctx.setStrokeColor(ink); ctx.setLineWidth(s * 0.022); ctx.strokePath()
    default: // scatter + trend
        let dots: [(CGFloat, CGFloat)] = [(0.1,0.22),(0.18,0.34),(0.26,0.26),(0.34,0.44),(0.42,0.38),(0.5,0.52),(0.58,0.46),(0.66,0.62),(0.74,0.58),(0.82,0.74),(0.9,0.70),(0.3,0.18),(0.7,0.80)]
        ctx.setFillColor(soft)
        for (x, y) in dots { ctx.fillEllipse(in: CGRect(x: t.minX + x * s - s * 0.025, y: t.minY + y * s - s * 0.025, width: s * 0.05, height: s * 0.05)) }
        ctx.move(to: p(0.05, 0.2)); ctx.addLine(to: p(0.95, 0.78))
        ctx.setStrokeColor(ink); ctx.setLineWidth(s * 0.014); ctx.strokePath()
    }
    ctx.restoreGState()
}

func renderIcon(includeName: Bool, fullBleed: Bool = false) -> NSImage {
let canvas: CGFloat = 1024
let image = NSImage(size: NSSize(width: canvas, height: canvas))

image.lockFocus()
guard let ctx = NSGraphicsContext.current?.cgContext else {
    fatalError("no graphics context")
}

// A small margin keeps the tile from looking oversized beside other Dock icons.
// iOS masks the corners itself, so its icon fills the whole square.
let margin = fullBleed ? 0 : canvas * 0.045
let tile = CGRect(x: margin, y: margin, width: canvas - margin * 2, height: canvas - margin * 2)
let side = tile.width
let cornerRadius = fullBleed ? 0 : side * 0.215

let tilePath = CGPath(roundedRect: tile, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

// MARK: - Green body

ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()

let colorSpace = CGColorSpaceCreateDeviceRGB()
let bodyColors = [
    NSColor(srgbRed: 1.00, green: 0.84, blue: 0.56, alpha: 1.0).cgColor,
    NSColor(srgbRed: 0.98, green: 0.60, blue: 0.24, alpha: 1.0).cgColor,
] as CFArray
let bodyGradient = CGGradient(colorsSpace: colorSpace, colors: bodyColors, locations: [0.0, 1.0])!
ctx.drawLinearGradient(
    bodyGradient,
    start: CGPoint(x: tile.minX, y: tile.maxY),
    end: CGPoint(x: tile.maxX, y: tile.minY),
    options: []
)

// Glossy sheen sweeping across the upper-left, as in the reference art.
let gloss = CGMutablePath()
gloss.move(to: CGPoint(x: tile.minX, y: tile.minY + side * 0.52))
gloss.addCurve(
    to: CGPoint(x: tile.minX + side * 0.68, y: tile.maxY),
    control1: CGPoint(x: tile.minX + side * 0.30, y: tile.minY + side * 0.78),
    control2: CGPoint(x: tile.minX + side * 0.34, y: tile.maxY)
)
gloss.addLine(to: CGPoint(x: tile.minX, y: tile.maxY))
gloss.closeSubpath()
ctx.addPath(gloss)
ctx.setFillColor(NSColor.white.withAlphaComponent(0.10).cgColor)
ctx.fillPath()

drawChartBackground(variant: chartVariant, in: tile, ctx: ctx)

ctx.restoreGState()

// MARK: - Text

func draw(_ string: String, size: CGFloat, at point: CGPoint) {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: .bold),
        .foregroundColor: textColor,
    ]
    NSAttributedString(string: string, attributes: attributes).draw(at: point)
}

func size(of string: String, size: CGFloat) -> NSSize {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: .bold)
    ]
    return NSAttributedString(string: string, attributes: attributes).size()
}

// Atomic number, top-left, tipped 45° to the left (counterclockwise) about
// its own center. Nudged up in the small variant so it still reads once the
// name is gone.
let number = "27"
let numberSize = side * (includeName ? 0.115 : 0.135)
let numberInset = side * 0.075
let numberBox = size(of: number, size: numberSize)
let numberCenter = CGPoint(
    x: tile.minX + numberInset + numberBox.width / 2,
    y: tile.maxY - numberInset - numberBox.height / 2
)
ctx.saveGState()
ctx.translateBy(x: numberCenter.x, y: numberCenter.y)
ctx.rotate(by: .pi / 4)
draw(number, size: numberSize, at: CGPoint(x: -numberBox.width / 2, y: -numberBox.height / 2))
ctx.restoreGState()

// The element symbol, centered. Without the name below it, it grows and recenters to
// fill the tile.
let symbol = "Hl"
// A two-letter symbol is wider than M3's "M³", so the nameless variant can't grow as far without
// running into the 27; it sits a little below center to clear it.
drawSymbol("Hl", in: tile, includeName: includeName, ctx: ctx)

// Name along the bottom.
if includeName {
    let nameSize = side * 0.088
    let name = "HabitLens"
    let nameWidth = size(of: name, size: nameSize).width
    draw(name, size: nameSize, at: CGPoint(
        x: tile.midX - nameWidth / 2,
        y: tile.minY + side * 0.105
    ))
}

image.unlockFocus()
return image
}

// MARK: - Element symbol (shared rule across every app's icon)

/// Draws the element symbol at the same visual size in every app's icon, matched to
/// Migraine Tracker's "Mt": capitals 43.5% of the tile tall, baseline 29% of the way up.
/// A wide symbol shrinks only as far as needed to stay within 66% of the tile's width.
/// Without the name (the 16-64pt variant) it grows a little and sits just below center,
/// clear of the 27.
func drawSymbol(_ symbol: String, in tile: CGRect, includeName: Bool, ctx: CGContext,
                superscript: String? = nil) {
    let side = tile.width
    let capTarget = side * (includeName ? 0.435 : 0.46)
    let maxWidth = side * (includeName ? 0.66 : 0.70)
    func font(_ size: CGFloat) -> NSFont { NSFont.systemFont(ofSize: size, weight: .bold) }
    func line(_ text: String, _ size: CGFloat) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .font: font(size), .foregroundColor: NSColor.black,
        ]))
    }
    func ink(_ text: String, _ size: CGFloat) -> CGRect {
        ctx.textPosition = .zero
        return CTLineGetImageBounds(line(text, size), ctx)
    }
    // A superscript (M3 Tracker's "³") rides at 40% of the symbol's size, top-aligned with it.
    func totalWidth(_ size: CGFloat) -> CGFloat {
        let main = ink(symbol, size)
        guard let superscript else { return main.width }
        return main.maxX - main.minX + ink(superscript, size * 0.40).width + size * 0.02
    }
    let reference: CGFloat = 100
    let size = min(capTarget / font(reference).capHeight * reference,
                   maxWidth / totalWidth(reference) * reference)
    let capHeight = font(size).capHeight
    let main = ink(symbol, size)
    let x = tile.midX - totalWidth(size) / 2 - main.minX
    let baseline = includeName ? tile.minY + side * 0.29 : tile.midY - capHeight / 2 - side * 0.07

    ctx.saveGState()
    ctx.textMatrix = .identity
    ctx.textPosition = CGPoint(x: x, y: baseline)
    CTLineDraw(line(symbol, size), ctx)
    if let superscript {
        let small = size * 0.40
        let supInk = ink(superscript, small)
        ctx.textPosition = CGPoint(x: x + main.maxX + size * 0.02 - supInk.minX,
                                   y: baseline + capHeight - supInk.maxY)
        CTLineDraw(line(superscript, small), ctx)
    }
    ctx.restoreGState()
}


// MARK: - Write PNGs

func write(_ image: NSImage, to path: String) throws {
    guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        fatalError("failed to render PNG")
    }
    try png.write(to: URL(fileURLWithPath: path))
    print("Wrote \(path)")
}

try write(renderIcon(includeName: true), to: "Resources/AppIcon.png")
try write(renderIcon(includeName: false), to: "Resources/AppIcon-small.png")
// The iPhone icon: the full tile, square and edge to edge (iOS rounds the corners).
try write(renderIcon(includeName: true, fullBleed: true), to: "Resources/AppIcon-iOS.png")
