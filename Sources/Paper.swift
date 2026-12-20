import SwiftUI
import AppKit
import PDFKit
import Vision

final class Paper:PDFView {
 var change:((Int)->Void)?
 var keyID=""
 override init(frame:NSRect){
  super.init(frame:frame)
  displayMode = .singlePageContinuous
  displayDirection = .vertical
  backgroundColor = .windowBackgroundColor
  displaysPageBreaks=true
  pageShadowsEnabled=true
  NotificationCenter.default.addObserver(self,selector:#selector(pageChanged),name:.PDFViewPageChanged,object:self)
 }
 required init?(coder:NSCoder){fatalError()}
 @objc func pageChanged(){
  guard let d=document,let p=currentPage,!keyID.isEmpty else{return}
  let index=d.index(for:p)
  if index>=0 && index<d.pageCount {UserDefaults.standard.set(index,forKey:keyID);change?(index+1)}
 }
 func fit(){
  guard let p=currentPage ?? document?.page(at:0),bounds.width>50 else{return}
  let w=p.bounds(for:displayBox).width
  if w>0{autoScales=false;minScaleFactor=0.02;maxScaleFactor=10;scaleFactor=max(0.02,min(10,(bounds.width-32)/w))}
 }
 func jump(_ pageNumber:Int){
  if let p=document?.page(at:pageNumber-1){go(to:p)}
 }
 func present(_ new:PDFDocument?,_ k:String) {
  keyID=""
  let dest=UserDefaults.standard.integer(forKey:k)
  document=new
  guard let d=new,d.pageCount>0 else{return}
  keyID=k
  DispatchQueue.main.async{[weak self] in
   guard let self,self.document===new else{return}
   self.fit();self.jump(min(d.pageCount,max(1,dest+1)));self.pageChanged()
  }
 }
 func findNext(_ q:String){
  guard let d=document,!q.isEmpty else{return}
  guard let found=d.findString(q,fromSelection:currentSelection,withOptions:[.caseInsensitive]) ?? d.findString(q,fromSelection:nil,withOptions:[.caseInsensitive]) else{NSSound.beep();return}
  setCurrentSelection(found,animate:true);go(to:found)
 }
 func take(_ r:CGRect) -> CGImage? {
  guard let p=page(for:NSPoint(x:r.midX,y:r.midY),nearest:false),let ref=p.pageRef else{return nil}
  let rect=convert(r,to:p).intersection(p.bounds(for:displayBox))
  guard !rect.isNull,rect.width>1,rect.height>1 else{return nil}
  let k=min(4,max(2,scaleFactor*2),4096/max(rect.width,rect.height))
  let w=Int(ceil(rect.width*k)),h=Int(ceil(rect.height*k))
  guard let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return nil}
  ctx.setFillColor(CGColor(gray:1,alpha:1));ctx.fill(CGRect(x:0,y:0,width:w,height:h))
  ctx.scaleBy(x:k,y:k);ctx.translateBy(x:-rect.minX,y:-rect.minY);ctx.drawPDFPage(ref)
  return ctx.makeImage()
 }
}
struct PaperView:NSViewRepresentable {
 let paper:Paper
 func makeNSView(context:Context)->Paper {paper}
 func updateNSView(_ view:Paper,context:Context){}
}
func recognize(_ img:CGImage)throws->String{
 let req=VNRecognizeTextRequest()
 req.recognitionLevel = .accurate
 req.recognitionLanguages=["ko-KR","en-US"];req.usesLanguageCorrection=true
 try VNImageRequestHandler(cgImage:img).perform([req])
 return (req.results ?? []).compactMap{$0.topCandidates(1).first?.string}.joined(separator:"\n")
}
struct Region:View {
 let paper:Paper
 let finish:(CGImage?)->Void
 @Binding var rect:CGRect
 var body:some View {
  GeometryReader{geo in
   ZStack(alignment:.topLeading){
    Color.accentColor.opacity(0.03)
    Rectangle().fill(Color.accentColor.opacity(0.16)).overlay(Rectangle().stroke(Color.accentColor,lineWidth:1.5))
     .frame(width:rect.width,height:rect.height).offset(x:rect.minX,y:rect.minY)
   }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:1).onChanged{v in
    rect=CGRect(x:min(v.startLocation.x,v.location.x),y:min(v.startLocation.y,v.location.y),width:abs(v.translation.width),height:abs(v.translation.height))
   }.onEnded{_ in
    let r=CGRect(x:rect.minX,y:paper.isFlipped ? rect.minY : geo.size.height-rect.maxY,width:rect.width,height:rect.height)
    finish(paper.take(r))
   })
  }.onHover{inside in if inside {NSCursor.crosshair.push()}else{NSCursor.pop()}}
 }
}
