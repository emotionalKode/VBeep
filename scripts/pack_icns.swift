import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 3 else {
    fputs("Usage: pack_icns.swift <master.png> <output.icns>\n", stderr)
    exit(2)
}

let sourceURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])

guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
      let master = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    fputs("Unable to read master icon PNG\n", stderr)
    exit(1)
}

let entries: [(type: String, pixels: Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024),
    ("ic11", 32),
    ("ic12", 64),
    ("ic13", 256),
    ("ic14", 512)
]

func pngData(for image: CGImage) -> Data? {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
        data,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        return nil
    }

    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        return nil
    }
    return data as Data
}

func scaledImage(_ image: CGImage, pixels: Int) -> CGImage? {
    guard let context = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        return nil
    }

    context.interpolationQuality = .high
    context.draw(
        image,
        in: CGRect(x: 0, y: 0, width: pixels, height: pixels)
    )
    return context.makeImage()
}

var records = Data()
for entry in entries {
    guard let image = scaledImage(master, pixels: entry.pixels),
          let png = pngData(for: image) else {
        fputs("Unable to create \(entry.pixels)x\(entry.pixels) icon\n", stderr)
        exit(1)
    }

    records.append(contentsOf: entry.type.utf8)
    var recordLength = UInt32(8 + png.count).bigEndian
    withUnsafeBytes(of: &recordLength) {
        records.append(contentsOf: $0)
    }
    records.append(png)
}

var output = Data("icns".utf8)
var totalLength = UInt32(8 + records.count).bigEndian
withUnsafeBytes(of: &totalLength) {
    output.append(contentsOf: $0)
}
output.append(records)

do {
    try output.write(to: outputURL, options: .atomic)
} catch {
    fputs("Unable to write ICNS: \(error.localizedDescription)\n", stderr)
    exit(1)
}
