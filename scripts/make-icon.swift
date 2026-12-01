import AppKit

let size = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
NSColor(calibratedWhite: 0.045, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 66, y: 66, width: 892, height: 892), xRadius: 196, yRadius: 196).fill()

let pattern = [
    "....................",
    "..MMMMMM....MMMMMM..",
    "..M....MM..MM....M..",
    "..M.....MMMM.....M..",
    "..M.BBB..MM..BBB.M..",
    "..M......MM......M..",
    "..M.BBB..MM..BBB.M..",
    "..M......MM......M..",
    "..M.BB...MM...BB.M..",
    "..M......MM......M..",
    "..M......MM......M..",
    "..MMMMMM.MM.MMMMMM..",
    ".......MMMMMM.......",
    ".........MM........."
]
let cell = 37
for (row, line) in pattern.enumerated() {
    for (column, pixel) in line.enumerated() where pixel != "." {
        let color = NSColor(calibratedWhite: pixel == "M" ? 0.95 : 0.58, alpha: 1)
        color.setFill()
        NSBezierPath(rect: NSRect(x: 142 + column * cell, y: 253 + (pattern.count - 1 - row) * cell,
                                  width: cell, height: cell)).fill()
    }
}
image.unlockFocus()

guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Could not render the Inkdeck icon")
}
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
