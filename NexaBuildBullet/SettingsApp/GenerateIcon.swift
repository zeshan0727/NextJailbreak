import AppKit
import Foundation
let root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
for scale in [2,3] {
    let size=60*scale
    let img=NSImage(size:NSSize(width:size,height:size),flipped:false){ rect in
        NSColor(calibratedRed:0.16,green:0.12,blue:0.32,alpha:1).setFill()
        rect.fill()
        let pill=NSRect(x:CGFloat(size)*0.15,y:CGFloat(size)*0.42,width:CGFloat(size)*0.70,height:CGFloat(size)*0.16)
        let path=NSBezierPath(roundedRect:pill,xRadius:pill.height/2,yRadius:pill.height/2)
        NSColor(calibratedRed:0.28,green:0.62,blue:1,alpha:1).setFill();path.fill()
        return true
    }
    let bitmap=NSBitmapImageRep(data:img.tiffRepresentation!)!
    try bitmap.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent("AppIcon60@\(scale)x.png"))
}
