import AppKit
let icon=NSImage(size:NSSize(width:1024,height:1024))
icon.lockFocus()
let base=NSBezierPath(roundedRect:NSRect(x:90,y:90,width:844,height:844),xRadius:192,yRadius:192)
NSGradient(starting:NSColor(srgbRed:1,green:0.55,blue:0.26,alpha:1),ending:NSColor(srgbRed:0.85,green:0.22,blue:0.12,alpha:1))!.draw(in:base,angle:-90)
let b=NSBezierPath(roundedRect:NSRect(x:252,y:214,width:520,height:598),xRadius:58,yRadius:58)
NSColor.white.setFill();b.fill()
NSColor(srgbRed:0.8,green:0.25,blue:0.1,alpha:1).setFill()
for y in [390,500,610] {NSBezierPath(roundedRect:NSRect(x:384,y:y,width:y==390 ? 180:290,height:37),xRadius:18,yRadius:18).fill()}
NSColor(srgbRed:1,green:0.75,blue:0.53,alpha:1).setFill()
NSBezierPath(rect:NSRect(x:317,y:214,width:16,height:598)).fill()
icon.unlockFocus()
let src=NSBitmapImageRep(data:icon.tiffRepresentation!)!.cgImage!
for size in [16,32,128,256,512]{
 for scale in [1,2]{
  let n=size*scale
  let ctx=CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
  ctx.interpolationQuality = .high;ctx.draw(src,in:CGRect(x:0,y:0,width:n,height:n))
  let fn="Reader.iconset/icon_\(size)x\(size)"+(scale==1 ? "":"@2x")+".png"
  try NSBitmapImageRep(cgImage:ctx.makeImage()!).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:fn))
 }
}
