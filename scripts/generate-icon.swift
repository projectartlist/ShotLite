#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: generate-icon.swift <output-icns-path>\n", stderr)
    exit(1)
}

let outputICNS = URL(fileURLWithPath: CommandLine.arguments[1])
let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ShotLiteIcon-\(UUID().uuidString)")
let iconsetDir = tempDir.appendingPathComponent("AppIcon.iconset")

try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tempDir) }

func renderIcon(pixelSize: Int) -> Data {
    let s = CGFloat(pixelSize)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: pixelSize * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let cx = s * 0.5
    let cy = s * 0.5

    // 1. macOS Squircle Base with Rich Aurora Mesh Backdrop
    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let corner = rect.width * 0.225
    let bgPath = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)

    // Soft ambient elevation shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.02), blur: s * 0.04, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.40))
    ctx.addPath(bgPath)
    ctx.setFillColor(CGColor(srgbRed: 0.05, green: 0.08, blue: 0.18, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    // Base deep Tahoe gradient
    let baseColors = [
        CGColor(srgbRed: 0.05, green: 0.09, blue: 0.24, alpha: 1.0),
        CGColor(srgbRed: 0.09, green: 0.28, blue: 0.66, alpha: 1.0),
        CGColor(srgbRed: 0.12, green: 0.54, blue: 0.96, alpha: 1.0),
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: baseColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.minX, y: rect.minY),
            end: CGPoint(x: rect.maxX, y: rect.maxY),
            options: []
        )
    }

    // Overlapping Aurora radial orbs
    let orbs: [(CGPoint, CGFloat, [CGColor])] = [
        (
            CGPoint(x: rect.minX + rect.width * 0.22, y: rect.maxY - rect.height * 0.18),
            rect.width * 0.68,
            [
                CGColor(srgbRed: 0.22, green: 0.90, blue: 1.0, alpha: 0.62),
                CGColor(srgbRed: 0.14, green: 0.68, blue: 1.0, alpha: 0.20),
                CGColor(srgbRed: 0.10, green: 0.50, blue: 1.0, alpha: 0.0),
            ]
        ),
        (
            CGPoint(x: rect.maxX - rect.width * 0.16, y: rect.minY + rect.height * 0.22),
            rect.width * 0.62,
            [
                CGColor(srgbRed: 0.54, green: 0.26, blue: 0.98, alpha: 0.55),
                CGColor(srgbRed: 0.36, green: 0.18, blue: 0.86, alpha: 0.18),
                CGColor(srgbRed: 0.20, green: 0.10, blue: 0.60, alpha: 0.0),
            ]
        ),
    ]
    for (center, radius, cols) in orbs {
        if let rg = CGGradient(colorsSpace: colorSpace, colors: cols as CFArray, locations: [0.0, 0.45, 1.0]) {
            ctx.drawRadialGradient(rg, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
        }
    }

    // Top specular glass sheen across squircle crown
    let crownColors = [
        CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.32),
        CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.06),
        CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.0),
    ] as CFArray
    if let crownGrad = CGGradient(colorsSpace: colorSpace, colors: crownColors, locations: [0.0, 0.42, 1.0]) {
        ctx.drawLinearGradient(
            crownGrad,
            start: CGPoint(x: cx, y: rect.maxY),
            end: CGPoint(x: cx, y: rect.midY),
            options: []
        )
    }
    ctx.restoreGState()

    // Crisp Liquid Glass outer squircle rim
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.36))
    ctx.setLineWidth(max(1.0, s * 0.016))
    ctx.strokePath()
    ctx.restoreGState()

    // 2. Precision Cinema Viewfinder L-Brackets
    let vfInset = s * 0.21
    let vf = CGRect(x: vfInset, y: vfInset, width: s - vfInset * 2, height: s - vfInset * 2)
    let arm = vf.width * 0.22
    let lw = max(1.4, s * 0.036)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.008), blur: s * 0.02, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.36))
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.90))
    ctx.setLineWidth(lw)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    // Bottom-left
    ctx.move(to: CGPoint(x: vf.minX, y: vf.minY + arm))
    ctx.addLine(to: CGPoint(x: vf.minX, y: vf.minY))
    ctx.addLine(to: CGPoint(x: vf.minX + arm, y: vf.minY))
    // Bottom-right
    ctx.move(to: CGPoint(x: vf.maxX - arm, y: vf.minY))
    ctx.addLine(to: CGPoint(x: vf.maxX, y: vf.minY))
    ctx.addLine(to: CGPoint(x: vf.maxX, y: vf.minY + arm))
    // Top-right
    ctx.move(to: CGPoint(x: vf.maxX, y: vf.maxY - arm))
    ctx.addLine(to: CGPoint(x: vf.maxX, y: vf.maxY))
    ctx.addLine(to: CGPoint(x: vf.maxX - arm, y: vf.maxY))
    // Top-left
    ctx.move(to: CGPoint(x: vf.minX + arm, y: vf.maxY))
    ctx.addLine(to: CGPoint(x: vf.minX, y: vf.maxY))
    ctx.addLine(to: CGPoint(x: vf.minX, y: vf.maxY - arm))
    ctx.strokePath()
    ctx.restoreGState()

    // 3. Multi-Layer 3D Optical Camera Lens Assembly
    let outerR = s * 0.255
    let outerRect = CGRect(x: cx - outerR, y: cy - outerR, width: outerR * 2, height: outerR * 2)

    // Drop shadow under lens housing
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.025), blur: s * 0.055, color: CGColor(srgbRed: 0, green: 0.02, blue: 0.08, alpha: 0.65))
    ctx.setFillColor(CGColor(srgbRed: 0.06, green: 0.08, blue: 0.14, alpha: 1.0))
    ctx.fillEllipse(in: outerRect)
    ctx.restoreGState()

    // Metallic liquid-glass outer bezel ring
    ctx.saveGState()
    ctx.addEllipse(in: outerRect)
    ctx.clip()
    let bezelColors = [
        CGColor(srgbRed: 0.94, green: 0.97, blue: 1.0, alpha: 0.95),
        CGColor(srgbRed: 0.44, green: 0.56, blue: 0.74, alpha: 0.92),
        CGColor(srgbRed: 0.16, green: 0.22, blue: 0.34, alpha: 0.98),
        CGColor(srgbRed: 0.56, green: 0.78, blue: 0.98, alpha: 0.90),
    ] as CFArray
    if let bezelGrad = CGGradient(colorsSpace: colorSpace, colors: bezelColors, locations: [0.0, 0.38, 0.72, 1.0]) {
        ctx.drawLinearGradient(
            bezelGrad,
            start: CGPoint(x: cx - outerR * 0.4, y: cy + outerR),
            end: CGPoint(x: cx + outerR * 0.4, y: cy - outerR),
            options: []
        )
    }
    ctx.restoreGState()

    // Recessed dark optical barrel
    let barrelR = s * 0.215
    let barrelRect = CGRect(x: cx - barrelR, y: cy - barrelR, width: barrelR * 2, height: barrelR * 2)
    ctx.saveGState()
    ctx.addEllipse(in: barrelRect)
    ctx.clip()
    let barrelColors = [
        CGColor(srgbRed: 0.03, green: 0.04, blue: 0.09, alpha: 1.0),
        CGColor(srgbRed: 0.08, green: 0.11, blue: 0.22, alpha: 1.0),
    ] as CFArray
    if let barrelGrad = CGGradient(colorsSpace: colorSpace, colors: barrelColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            barrelGrad,
            start: CGPoint(x: cx, y: cy + barrelR),
            end: CGPoint(x: cx, y: cy - barrelR),
            options: []
        )
    }
    ctx.restoreGState()

    // Inner multi-coated sapphire glass element
    let glassR = s * 0.165
    let glassRect = CGRect(x: cx - glassR, y: cy - glassR, width: glassR * 2, height: glassR * 2)
    ctx.saveGState()
    ctx.addEllipse(in: glassRect)
    ctx.clip()
    let lensColors = [
        CGColor(srgbRed: 0.26, green: 0.90, blue: 1.0, alpha: 0.95),
        CGColor(srgbRed: 0.10, green: 0.48, blue: 0.98, alpha: 0.96),
        CGColor(srgbRed: 0.18, green: 0.12, blue: 0.48, alpha: 1.0),
        CGColor(srgbRed: 0.04, green: 0.06, blue: 0.14, alpha: 1.0),
    ] as CFArray
    if let lensGrad = CGGradient(colorsSpace: colorSpace, colors: lensColors, locations: [0.0, 0.34, 0.72, 1.0]) {
        ctx.drawRadialGradient(
            lensGrad,
            startCenter: CGPoint(x: cx - glassR * 0.28, y: cy + glassR * 0.30),
            startRadius: glassR * 0.05,
            endCenter: CGPoint(x: cx, y: cy),
            endRadius: glassR * 1.05,
            options: [.drawsAfterEndLocation]
        )
    }

    // Secondary anti-reflective magenta-cyan optical flare in lower right
    let flareColors = [
        CGColor(srgbRed: 0.68, green: 0.36, blue: 1.0, alpha: 0.55),
        CGColor(srgbRed: 0.22, green: 0.88, blue: 1.0, alpha: 0.0),
    ] as CFArray
    if let flareGrad = CGGradient(colorsSpace: colorSpace, colors: flareColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            flareGrad,
            startCenter: CGPoint(x: cx + glassR * 0.42, y: cy - glassR * 0.42),
            startRadius: 0,
            endCenter: CGPoint(x: cx + glassR * 0.42, y: cy - glassR * 0.42),
            endRadius: glassR * 0.72,
            options: []
        )
    }
    ctx.restoreGState()

    // Deep optical aperture pupil
    let pupilR = s * 0.072
    let pupilRect = CGRect(x: cx - pupilR, y: cy - pupilR, width: pupilR * 2, height: pupilR * 2)
    ctx.saveGState()
    ctx.setFillColor(CGColor(srgbRed: 0.02, green: 0.04, blue: 0.10, alpha: 0.92))
    ctx.fillEllipse(in: pupilRect)
    ctx.setStrokeColor(CGColor(srgbRed: 0.38, green: 0.88, blue: 1.0, alpha: 0.58))
    ctx.setLineWidth(max(0.75, s * 0.009))
    ctx.strokeEllipse(in: pupilRect)
    ctx.restoreGState()

    // Specular glass highlight ring + twin optical catchlights
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.52))
    ctx.setLineWidth(max(0.8, s * 0.011))
    ctx.strokeEllipse(in: glassRect.insetBy(dx: s * 0.005, dy: s * 0.005))

    let mainDotR = s * 0.036
    let mainDot = CGRect(
        x: cx - glassR * 0.44 - mainDotR,
        y: cy + glassR * 0.42 - mainDotR,
        width: mainDotR * 2,
        height: mainDotR * 2
    )
    ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.92))
    ctx.fillEllipse(in: mainDot)

    let subDotR = s * 0.016
    let subDot = CGRect(
        x: cx + glassR * 0.34 - subDotR,
        y: cy - glassR * 0.36 - subDotR,
        width: subDotR * 2,
        height: subDotR * 2
    )
    ctx.setFillColor(CGColor(srgbRed: 0.72, green: 0.94, blue: 1.0, alpha: 0.78))
    ctx.fillEllipse(in: subDot)
    ctx.restoreGState()

    let cgImage = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: cgImage)
    return rep.representation(using: .png, properties: [:])!
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (filename, size) in specs {
    let data = renderIcon(pixelSize: size)
    try data.write(to: iconsetDir.appendingPathComponent(filename))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetDir.path, "-o", outputICNS.path]
try proc.run()
proc.waitUntilExit()
guard proc.terminationStatus == 0 else {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(proc.terminationStatus)
}
