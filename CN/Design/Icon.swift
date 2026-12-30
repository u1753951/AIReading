// From the project root: xcrun swift -module-cache-path .local/modulecache Design/Icon.swift
import CoreGraphics
import ImageIO
import Foundation

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: Int) -> CGColor {
    let parts = [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255.0 } + [1]
    return CGColor(colorSpace: space, components: parts)!
}
func draw(_ size: Int, file: String) {
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let scale = CGFloat(size) / 1024
    c.translateBy(x: 0, y: CGFloat(size))
    c.scaleBy(x: scale, y: -scale)
    let gradient = CGGradient(colorsSpace: space, colors: [color(0xFF9951),color(0xD33F31),color(0x90213E)] as CFArray, locations: [0,0.64,1])!
    c.drawLinearGradient(gradient,start:.zero,end:CGPoint(x:950,y:1100),options:.drawsAfterEndLocation)
    func p(_ x: Int,_ y: Int) -> CGPoint { CGPoint(x:x,y:y) }
    func page(_ right: Bool, offset: Int, fill: Int) {
        c.saveGState()
        if right { c.translateBy(x: 1024, y:0); c.scaleBy(x:-1,y:1) }
        c.translateBy(x:0,y:CGFloat(offset))
        c.move(to:p(172,298))
        c.addQuadCurve(to:p(219,253),control:p(172,247))
        c.addCurve(to:p(487,373),control1:p(333,263),control2:p(418,307))
        c.addLine(to:p(487,743))
        c.addCurve(to:p(214,650),control1:p(411,684),control2:p(301,653))
        c.addQuadCurve(to:p(172,604),control:p(172,648))
        c.closePath()
        c.setFillColor(color(fill)); c.fillPath()
        c.restoreGState()
    }
    page(false,offset:95,fill:0xFFB969); page(true,offset:95,fill:0xFFB969)
    page(false,offset:0,fill:0xFFFFF9); page(true,offset:0,fill:0xFFFFF9)
    func star(_ x: Int,_ y: Int,_ radius: Int,_ fill: Int) {
        c.saveGState(); c.translateBy(x:CGFloat(x),y:CGFloat(y))
        let r = CGFloat(radius)
        c.move(to:CGPoint(x:0,y:-r))
        for _ in 0..<4 {
            c.addCurve(to:CGPoint(x:r,y:0),control1:CGPoint(x:r*0.17,y:-r*0.29),control2:CGPoint(x:r*0.26,y:-r*0.15))
            c.rotate(by:.pi/2)
        }
        c.setFillColor(color(fill));c.fillPath();c.restoreGState()
    }
    star(735,280,224,0xCD4536)
    star(735,280,151,0xFFE28C)
    let url = URL(fileURLWithPath:"AIReading/Assets.xcassets/"+file)
    let dst = CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(dst,c.makeImage()!,nil)
    precondition(CGImageDestinationFinalize(dst))
}
draw(1024,file:"AppIcon.appiconset/Icon.png")
draw(180,file:"Mark.imageset/Mark.png")
