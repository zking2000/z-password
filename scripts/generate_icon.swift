#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: generate_icon.swift <output_png_path> <output_icns_path>\n", stderr)
    exit(1)
}

let outputPNGPath = CommandLine.arguments[1]
let outputICNSPath = CommandLine.arguments[2]

func renderIconImage(pixelSize: Int) -> CGImage? {
    let size = CGFloat(pixelSize)
    let scale = size / 1024.0
    let colorSpace = CGColorSpaceCreateDeviceRGB()

    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        return nil
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: scale, y: scale)

    let inset: CGFloat = 96
    let iconRect = CGRect(x: inset, y: inset, width: 1024 - inset * 2, height: 1024 - inset * 2)
    let cornerRadius: CGFloat = iconRect.width * 0.225

    func roundedRectPath(_ rect: CGRect, radius: CGFloat) -> CGPath {
        CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    // Soft drop shadow behind tile
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: CGColor(red: 0.02, green: 0.06, blue: 0.16, alpha: 0.40))
    ctx.addPath(roundedRectPath(iconRect, radius: cornerRadius))
    ctx.setFillColor(CGColor(red: 0.10, green: 0.22, blue: 0.56, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to squircle tile
    ctx.saveGState()
    ctx.addPath(roundedRectPath(iconRect, radius: cornerRadius))
    ctx.clip()

    // Main deep sapphire -> cobalt -> cyan gradient
    let bgColors = [
        CGColor(red: 0.07, green: 0.15, blue: 0.42, alpha: 1.0),
        CGColor(red: 0.14, green: 0.38, blue: 0.90, alpha: 1.0),
        CGColor(red: 0.04, green: 0.68, blue: 0.86, alpha: 1.0)
    ] as CFArray
    if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            bgGradient,
            start: CGPoint(x: iconRect.minX, y: iconRect.minY),
            end: CGPoint(x: iconRect.maxX, y: iconRect.maxY),
            options: []
        )
    }

    // Smooth top-left ambient highlight (startRadius = 0 so no hard dot!)
    let glowColors = [
        CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.24),
        CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.0)
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: iconRect.midX - 160, y: iconRect.maxY - 60),
            startRadius: 0,
            endCenter: CGPoint(x: iconRect.midX - 120, y: iconRect.maxY - 100),
            endRadius: 560,
            options: [.drawsBeforeStartLocation]
        )
    }

    // Subtle glass rim highlight
    ctx.addPath(roundedRectPath(iconRect.insetBy(dx: 3, dy: 3), radius: cornerRadius - 3))
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.24))
    ctx.setLineWidth(6)
    ctx.strokePath()

    // Shield silhouette in center
    let cx = iconRect.midX
    let cy = iconRect.midY

    let shieldPath = CGMutablePath()
    shieldPath.move(to: CGPoint(x: cx, y: cy + 258))
    shieldPath.addCurve(
        to: CGPoint(x: cx + 216, y: cy + 170),
        control1: CGPoint(x: cx + 82, y: cy + 248),
        control2: CGPoint(x: cx + 162, y: cy + 202)
    )
    shieldPath.addLine(to: CGPoint(x: cx + 216, y: cy + 24))
    shieldPath.addCurve(
        to: CGPoint(x: cx, y: cy - 268),
        control1: CGPoint(x: cx + 216, y: cy - 124),
        control2: CGPoint(x: cx + 116, y: cy - 222)
    )
    shieldPath.addCurve(
        to: CGPoint(x: cx - 216, y: cy + 24),
        control1: CGPoint(x: cx - 116, y: cy - 222),
        control2: CGPoint(x: cx - 216, y: cy - 124)
    )
    shieldPath.addLine(to: CGPoint(x: cx - 216, y: cy + 170))
    shieldPath.addCurve(
        to: CGPoint(x: cx, y: cy + 258),
        control1: CGPoint(x: cx - 162, y: cy + 202),
        control2: CGPoint(x: cx - 82, y: cy + 248)
    )
    shieldPath.closeSubpath()

    // Shield drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: CGColor(red: 0.02, green: 0.08, blue: 0.24, alpha: 0.34))
    ctx.addPath(shieldPath)
    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.98))
    ctx.fillPath()
    ctx.restoreGState()

    // Shield pearl gradient
    ctx.saveGState()
    ctx.addPath(shieldPath)
    ctx.clip()
    let shieldColors = [
        CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0),
        CGColor(red: 0.91, green: 0.95, blue: 1.0, alpha: 1.0)
    ] as CFArray
    if let shieldGrad = CGGradient(colorsSpace: colorSpace, colors: shieldColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            shieldGrad,
            start: CGPoint(x: cx, y: cy + 260),
            end: CGPoint(x: cx, y: cy - 260),
            options: []
        )
    }
    ctx.restoreGState()

    // Padlock shackle + body + crisp "Z" mark
    let lockColor = CGColor(red: 0.11, green: 0.31, blue: 0.80, alpha: 1.0)
    let lockAccent = CGColor(red: 0.05, green: 0.56, blue: 0.88, alpha: 1.0)

    ctx.saveGState()
    ctx.setStrokeColor(lockColor)
    ctx.setLineWidth(34)
    ctx.setLineCap(.round)
    let shacklePath = CGMutablePath()
    shacklePath.move(to: CGPoint(x: cx - 64, y: cy + 16))
    shacklePath.addLine(to: CGPoint(x: cx - 64, y: cy + 68))
    shacklePath.addArc(
        center: CGPoint(x: cx, y: cy + 68),
        radius: 64,
        startAngle: .pi,
        endAngle: 0,
        clockwise: true
    )
    shacklePath.addLine(to: CGPoint(x: cx + 64, y: cy + 16))
    ctx.addPath(shacklePath)
    ctx.strokePath()
    ctx.restoreGState()

    let bodyRect = CGRect(x: cx - 104, y: cy - 134, width: 208, height: 162)
    let bodyPath = roundedRectPath(bodyRect, radius: 34)
    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()
    let lockGradColors = [lockColor, lockAccent] as CFArray
    if let lockGrad = CGGradient(colorsSpace: colorSpace, colors: lockGradColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            lockGrad,
            start: CGPoint(x: bodyRect.minX, y: bodyRect.minY),
            end: CGPoint(x: bodyRect.maxX, y: bodyRect.maxY),
            options: []
        )
    }
    ctx.restoreGState()

    // Crisp white "Z" emblem
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.99))
    ctx.setLineWidth(24)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    let zPath = CGMutablePath()
    zPath.move(to: CGPoint(x: cx - 44, y: cy - 14))
    zPath.addLine(to: CGPoint(x: cx + 44, y: cy - 14))
    zPath.addLine(to: CGPoint(x: cx - 44, y: cy - 94))
    zPath.addLine(to: CGPoint(x: cx + 44, y: cy - 94))
    ctx.addPath(zPath)
    ctx.strokePath()
    ctx.restoreGState()

    ctx.restoreGState()
    return ctx.makeImage()
}

func pngBytes(pixelSize: Int) -> Data {
    guard let img = renderIconImage(pixelSize: pixelSize) else {
        fputs("Failed to render \(pixelSize)px image\n", stderr)
        exit(1)
    }
    let rep = NSBitmapImageRep(cgImage: img)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        fputs("Failed to encode \(pixelSize)px PNG\n", stderr)
        exit(1)
    }
    return data
}

// Write 1024x1024 master PNG
let master1024 = pngBytes(pixelSize: 1024)
try master1024.write(to: URL(fileURLWithPath: outputPNGPath))

// Build standard Apple ICNS container directly from crisp native-rendered PNG icons
let icnsEntries: [(fourCC: String, size: Int)] = [
    ("icp4", 16),   // 16x16
    ("icp5", 32),   // 32x32
    ("icp6", 64),   // 64x64
    ("ic07", 128),  // 128x128
    ("ic08", 256),  // 256x256
    ("ic09", 512),  // 512x512
    ("ic10", 1024), // 512x512@2x (1024x1024)
    ("ic11", 32),   // 16x16@2x
    ("ic12", 64),   // 32x32@2x
    ("ic13", 256),  // 128x128@2x
    ("ic14", 512)   // 256x256@2x
]

var renderedCache: [Int: Data] = [1024: master1024]
var bodyData = Data()

for entry in icnsEntries {
    let png: Data
    if let cached = renderedCache[entry.size] {
        png = cached
    } else {
        let fresh = pngBytes(pixelSize: entry.size)
        renderedCache[entry.size] = fresh
        png = fresh
    }

    var chunkLen = UInt32(8 + png.count).bigEndian
    bodyData.append(contentsOf: entry.fourCC.utf8)
    withUnsafeBytes(of: &chunkLen) { bodyData.append(contentsOf: $0) }
    bodyData.append(png)
}

var icnsData = Data()
icnsData.append(contentsOf: "icns".utf8)
var totalLen = UInt32(8 + bodyData.count).bigEndian
withUnsafeBytes(of: &totalLen) { icnsData.append(contentsOf: $0) }
icnsData.append(bodyData)

try icnsData.write(to: URL(fileURLWithPath: outputICNSPath))
print("Generated PNG (\(outputPNGPath)) and ICNS (\(outputICNSPath), \(icnsData.count) bytes)")
