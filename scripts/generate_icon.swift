#!/usr/bin/env swift
import Foundation
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Generates a clean macOS squircle AppIcon.icns directly using native CoreGraphics/ImageIO (MIT).
let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.icns"

let icnsEntries: [(String, Int)] = [
    ("icp4", 16),   // 16x16
    ("icp5", 32),   // 32x32
    ("icp6", 64),   // 64x64
    ("ic07", 128),  // 128x128
    ("ic08", 256),  // 256x256
    ("ic09", 512),  // 512x512
    ("ic10", 1024), // 1024x1024 (512x512@2x)
    ("ic11", 32),   // 16x16@2x
    ("ic12", 64),   // 32x32@2x
    ("ic13", 256),  // 128x128@2x
    ("ic14", 512)   // 256x256@2x
]

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

    // macOS-style inset squircle background
    let margin = s * 0.08
    let rect = CGRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
    let cornerRadius = rect.width * 0.225
    let bgPath = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)

    ctx.saveGState()
    bgPath.addClip()

    let colors = [
        NSColor(calibratedRed: 0.16, green: 0.45, blue: 0.96, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.09, green: 0.26, blue: 0.72, alpha: 1.0).cgColor
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: s * 0.5, y: rect.maxY),
            end: CGPoint(x: s * 0.5, y: rect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    // Subtle inner border
    NSColor.white.withAlphaComponent(0.22).setStroke()
    bgPath.lineWidth = max(1, s * 0.012)
    bgPath.stroke()

    // White PDF sheet silhouette
    let docW = rect.width * 0.52
    let docH = rect.height * 0.64
    let docRect = CGRect(
        x: (s - docW) / 2,
        y: (s - docH) / 2,
        width: docW,
        height: docH
    )
    let docPath = NSBezierPath(roundedRect: docRect, xRadius: s * 0.045, yRadius: s * 0.045)
    NSColor.white.withAlphaComponent(0.96).setFill()
    docPath.fill()

    // Image mountain motif inside the document
    let imgRect = CGRect(
        x: docRect.minX + docW * 0.14,
        y: docRect.minY + docH * 0.34,
        width: docW * 0.72,
        height: docH * 0.46
    )
    let imgPath = NSBezierPath(roundedRect: imgRect, xRadius: s * 0.02, yRadius: s * 0.02)
    NSColor(calibratedRed: 0.85, green: 0.92, blue: 1.0, alpha: 1.0).setFill()
    imgPath.fill()

    // Mountain silhouette
    let mountain = NSBezierPath()
    mountain.move(to: CGPoint(x: imgRect.minX, y: imgRect.minY))
    mountain.line(to: CGPoint(x: imgRect.minX + imgRect.width * 0.36, y: imgRect.minY + imgRect.height * 0.62))
    mountain.line(to: CGPoint(x: imgRect.minX + imgRect.width * 0.62, y: imgRect.minY + imgRect.height * 0.28))
    mountain.line(to: CGPoint(x: imgRect.minX + imgRect.width * 0.80, y: imgRect.minY + imgRect.height * 0.50))
    mountain.line(to: CGPoint(x: imgRect.maxX, y: imgRect.minY))
    mountain.close()
    ctx.saveGState()
    imgPath.addClip()
    NSColor(calibratedRed: 0.16, green: 0.45, blue: 0.96, alpha: 0.88).setFill()
    mountain.fill()
    ctx.restoreGState()

    // Text lines motif at bottom of document
    let lineY1 = docRect.minY + docH * 0.21
    let lineY2 = docRect.minY + docH * 0.12
    let lineColor = NSColor(calibratedRed: 0.16, green: 0.45, blue: 0.96, alpha: 0.35)
    lineColor.setFill()
    NSBezierPath(
        roundedRect: CGRect(x: imgRect.minX, y: lineY1, width: imgRect.width * 0.75, height: max(1.5, s * 0.024)),
        xRadius: s * 0.012,
        yRadius: s * 0.012
    ).fill()
    NSBezierPath(
        roundedRect: CGRect(x: imgRect.minX, y: lineY2, width: imgRect.width * 0.50, height: max(1.5, s * 0.024)),
        xRadius: s * 0.012,
        yRadius: s * 0.012
    ).fill()

    NSGraphicsContext.restoreGraphicsState()

    guard let cgImg = ctx.makeImage() else { return nil }
    let mutableData = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(mutableData, UTType.png.identifier as CFString, 1, nil) else {
        return nil
    }
    CGImageDestinationAddImage(dest, cgImg, nil)
    guard CGImageDestinationFinalize(dest) else { return nil }
    return mutableData as Data
}

func bigEndianUInt32(_ value: UInt32) -> [UInt8] {
    [
        UInt8((value >> 24) & 0xFF),
        UInt8((value >> 16) & 0xFF),
        UInt8((value >> 8) & 0xFF),
        UInt8(value & 0xFF)
    ]
}

var cache: [Int: Data] = [:]
var body = Data()

for (tag, sz) in icnsEntries {
    let pngData: Data
    if let cached = cache[sz] {
        pngData = cached
    } else if let rendered = renderIcon(size: sz) {
        cache[sz] = rendered
        pngData = rendered
    } else {
        continue
    }
    body.append(contentsOf: tag.utf8)
    body.append(contentsOf: bigEndianUInt32(UInt32(8 + pngData.count)))
    body.append(pngData)
}

var icns = Data()
icns.append(contentsOf: "icns".utf8)
icns.append(contentsOf: bigEndianUInt32(UInt32(8 + body.count)))
icns.append(body)

try icns.write(to: URL(fileURLWithPath: outPath))
print("Generated \(outPath) (\(icns.count) bytes)")
