import AppKit
let dir="Assets.xcassets/AppIcon.appiconset"
try FileManager.default.createDirectory(atPath:dir,withIntermediateDirectories:true)
let image=NSImage(size:NSSize(width:1024,height:1024))
image.lockFocus()
NSColor(calibratedRed:0.035,green:0.10,blue:0.09,alpha:1).setFill()
NSBezierPath(rect:NSRect(x:0,y:0,width:1024,height:1024)).fill()
NSColor(calibratedRed:0.22,green:0.86,blue:0.59,alpha:1).setStroke()
let p=NSBezierPath();p.lineWidth=84;p.lineCapStyle = .round;p.lineJoinStyle = .round
p.move(to:NSPoint(x:205,y:240));p.line(to:NSPoint(x:205,y:780));p.line(to:NSPoint(x:640,y:240));p.line(to:NSPoint(x:640,y:780));p.stroke()
let a=NSBezierPath();a.lineWidth=56;a.lineCapStyle = .round;a.lineJoinStyle = .round
a.move(to:NSPoint(x:730,y:530));a.line(to:NSPoint(x:880,y:795));a.move(to:NSPoint(x:745,y:795));a.line(to:NSPoint(x:880,y:795));a.line(to:NSPoint(x:880,y:660));a.stroke()
image.unlockFocus()
let rep=NSBitmapImageRep(data:image.tiffRepresentation!)!
try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:dir+"/Icon.png"))
try """
{"images":[{"filename":"Icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}
""".write(toFile:dir+"/Contents.json",atomically:true,encoding:.utf8)
try """
{"info":{"author":"xcode","version":1}}
""".write(toFile:"Assets.xcassets/Contents.json",atomically:true,encoding:.utf8)
