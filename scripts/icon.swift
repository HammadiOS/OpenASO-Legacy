import AppKit
import Foundation

let destination = CommandLine.arguments[1]
let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iconset")
try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: temp) }
func render(_ size: Int) -> Data {
    let canvas = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
        let scale = CGFloat(size) / 1024
        let transform = NSAffineTransform(); transform.scale(by: scale); transform.concat()
        let bg = NSBezierPath(roundedRect: NSRect(x: 60,y: 60,width: 904,height: 904), xRadius: 208,yRadius: 208)
        NSGradient(starting: NSColor(srgbRed: 0.08, green: 0.57, blue: 0.62, alpha: 1), ending: NSColor(srgbRed: 0.03, green: 0.21, blue: 0.32, alpha: 1))!.draw(in: bg, angle: 125)
        NSColor.white.withAlphaComponent(0.18).setStroke()
        let grid = NSBezierPath()
        for y in [340,470,600] { grid.move(to: NSPoint(x: 220,y: y)); grid.line(to: NSPoint(x: 800,y: y)) }
        grid.lineWidth = 12; grid.stroke()
        NSColor.white.setFill()
        for (x,h) in [(240,205),(440,345),(640,475)] {
            NSBezierPath(roundedRect: NSRect(x: x,y: 230,width: 120,height: h), xRadius: 32,yRadius: 32).fill()
        }
        NSColor(srgbRed: 0.46,green: 1,blue: 0.86,alpha: 1).setStroke()
        let path = NSBezierPath(); path.move(to: NSPoint(x: 250,y: 560)); path.line(to: NSPoint(x: 435,y: 665)); path.line(to: NSPoint(x: 565,y: 630)); path.line(to: NSPoint(x: 760,y: 805))
        path.lineWidth = 42; path.lineCapStyle = .round; path.lineJoinStyle = .round; path.stroke()
        return true
    }
    let rep = NSBitmapImageRep(data: canvas.tiffRepresentation!)!
    return rep.representation(using: .png, properties: [:])!
}
for size in [16,32,128,256,512] {
    try render(size).write(to: temp.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size*2).write(to: temp.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let proc = Process(); proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c","icns",temp.path,"-o",destination]
try proc.run(); proc.waitUntilExit()
if proc.terminationStatus != 0 { exit(proc.terminationStatus) }
