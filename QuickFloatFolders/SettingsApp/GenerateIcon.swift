import AppKit
let root = CommandLine.arguments[1]
for (size, name) in [(120,"AppIcon60@2x.png"),(180,"AppIcon60@3x.png"),(1024,"AppIcon1024.png")] {
 let canvas=NSImage(size:NSSize(width:size,height:size))
 canvas.lockFocus()
 let n=CGFloat(size)
 let bg=NSBezierPath(rect:NSRect(x:0,y:0,width:n,height:n))
 NSGradient(colors:[NSColor(calibratedRed:0.12,green:0.40,blue:0.95,alpha:1),NSColor(calibratedRed:0.48,green:0.19,blue:0.92,alpha:1),NSColor(calibratedRed:0.96,green:0.34,blue:0.65,alpha:1)])!.draw(in:bg,angle:-52)
 let back=NSBezierPath(roundedRect:NSRect(x:n*0.17,y:n*0.27,width:n*0.60,height:n*0.51),xRadius:n*0.10,yRadius:n*0.10)
 NSColor(calibratedWhite:1,alpha:0.22).setFill();back.fill()
 let folder=NSBezierPath(roundedRect:NSRect(x:n*0.24,y:n*0.20,width:n*0.60,height:n*0.53),xRadius:n*0.11,yRadius:n*0.11)
 NSGradient(starting:NSColor(calibratedRed:0.35,green:0.68,blue:1,alpha:1),ending:NSColor(calibratedRed:0.52,green:0.22,blue:0.91,alpha:1))!.draw(in:folder,angle:-65)
 NSColor(calibratedWhite:1,alpha:0.70).setStroke();folder.lineWidth=n*0.012;folder.stroke()
 for i in 0..<4 { let tile=NSBezierPath(roundedRect:NSRect(x:n*(0.39+Double(i%2)*0.15),y:n*(0.31+Double(i/2)*0.15),width:n*0.115,height:n*0.115),xRadius:n*0.025,yRadius:n*0.025);NSColor.white.setFill();tile.fill() }
 canvas.unlockFocus()
 let bitmap=NSBitmapImageRep(data:canvas.tiffRepresentation!)!
 try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:root+"/"+name))
}
