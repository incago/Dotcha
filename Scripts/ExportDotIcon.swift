// From the project root, run swift Scripts/ExportDotIcon.swift after replacing either mascot.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let assets = URL(fileURLWithPath: "Dotcha/Assets.xcassets", isDirectory: true)
func export(avatarName: String, iconSet: String, file: String) throws {
    let input = assets.appendingPathComponent("\(avatarName).imageset/\(avatarName).png")
    let output = assets.appendingPathComponent("\(iconSet).appiconset/\(file).png")
    guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
          let avatar = CGImageSourceCreateImageAtIndex(source, 0, nil),
          avatar.width == avatar.height, avatar.width >= 1024 else {
        fatalError("Expected a square DotAvatar PNG of at least 1024 pixels.")
    }

    // The iOS icon uses the exact same artwork on the existing near-black background.
    let canvas = CGRect(x: 0, y: 0, width: 1024, height: 1024)
    let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(red: 12/255, green: 13/255, blue: 18/255, alpha: 1)
    context.fill(canvas)
    context.interpolationQuality = .high
    context.draw(avatar, in: canvas)
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Could not encode the icon.") }
    try (data as Data).write(to: output, options: .atomic)
}

try export(avatarName: "DotAvatar", iconSet: "AppIcon", file: "DotSpecs")
try export(avatarName: "DotWink", iconSet: "DotReady", file: "DotReady")
