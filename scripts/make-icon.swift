// Draws Voce's app icon: a waveform made of dots, like the one in the window,
// on a dark rounded square. Run by scripts/make-icon.sh, which turns the
// picture this writes into assets/AppIcon.icns.
//
//   swift scripts/make-icon.swift OUT.png

import AppKit

let side = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"

let space = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}

// macOS icons are a rounded square that leaves a margin inside the canvas.
let margin: CGFloat = 100
let plate = CGRect(x: margin, y: margin, width: CGFloat(side) - margin * 2, height: CGFloat(side) - margin * 2)
let shape = CGPath(roundedRect: plate, cornerWidth: 185, cornerHeight: 185, transform: nil)

// The plate: the Iris theme's canvas, a little lighter at the top.
ctx.saveGState()
ctx.addPath(shape)
ctx.clip()
let fade = CGGradient(colorsSpace: space, colors: [color(0x221f3a), color(0x0d0c17)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(fade, start: CGPoint(x: 0, y: plate.maxY), end: CGPoint(x: 0, y: plate.minY), options: [])
ctx.restoreGState()

// A thin light edge, as the window's panels have.
ctx.addPath(shape)
ctx.setStrokeColor(color(0xffffff, 0.10))
ctx.setLineWidth(4)
ctx.strokePath()

// The dots: 11 columns by 9 rows. `reach` is how many dots above and below
// the middle row each column lights, which is the shape of the wave.
let reach = [0, 1, 2, 4, 2, 1, 3, 4, 2, 1, 0]
let rows = 9
let dot: CGFloat = 44
let gap: CGFloat = 22
let width = CGFloat(reach.count) * dot + CGFloat(reach.count - 1) * gap
let height = CGFloat(rows) * dot + CGFloat(rows - 1) * gap
let left = (CGFloat(side) - width) / 2
let bottom = (CGFloat(side) - height) / 2
for column in 0..<reach.count {
    for row in 0..<rows {
        let away = abs(row - rows / 2)
        let lit = away <= reach[column]
        // Lit dots fade a little towards the tips of each column.
        let alpha: CGFloat = lit ? 1.0 - CGFloat(away) * 0.09 : 0.09
        ctx.setFillColor(lit ? color(0xa594ff, alpha) : color(0xdddaf0, alpha))
        let x = left + CGFloat(column) * (dot + gap)
        let y = bottom + CGFloat(row) * (dot + gap)
        ctx.fillEllipse(in: CGRect(x: x, y: y, width: dot, height: dot))
    }
}

let image = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
