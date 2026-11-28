import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 3 else {
    fputs("Usage: generate_app_icon_master.swift <source> <output.png>\n", stderr)
    exit(2)
}

let sourceURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])

guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    fputs("Unable to read source image: \(sourceURL.path)\n", stderr)
    exit(1)
}

let canvasSize = 1024
let contentInset = 100.0
let contentRect = CGRect(
    x: contentInset,
    y: contentInset,
    width: Double(canvasSize) - contentInset * 2,
    height: Double(canvasSize) - contentInset * 2
)
let cornerRadius = 185.0

guard let context = CGContext(
    data: nil,
    width: canvasSize,
    height: canvasSize,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fputs("Unable to create icon bitmap context\n", stderr)
    exit(1)
}

context.clear(CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize))
context.interpolationQuality = .high
let roundedPath = CGPath(
    roundedRect: contentRect,
    cornerWidth: cornerRadius,
    cornerHeight: cornerRadius,
    transform: nil
)

context.saveGState()
context.addPath(roundedPath)
context.clip()
context.draw(image, in: contentRect)
context.restoreGState()

context.saveGState()
context.addPath(roundedPath)
context.setStrokeColor(CGColor(gray: 1, alpha: 0.14))
context.setLineWidth(3)
context.strokePath()
context.restoreGState()

guard let renderedImage = context.makeImage(),
      let destination = CGImageDestinationCreateWithURL(
          outputURL as CFURL,
          UTType.png.identifier as CFString,
          1,
          nil
      ) else {
    fputs("Unable to prepare icon output\n", stderr)
    exit(1)
}

CGImageDestinationAddImage(destination, renderedImage, nil)
guard CGImageDestinationFinalize(destination) else {
    fputs("Unable to write icon PNG: \(outputURL.path)\n", stderr)
    exit(1)
}
