import Foundation
import AppKit
import PDFKit
import CryptoKit
enum NotesError: LocalizedError {
 case message(String)
 var errorDescription:String? {if case .message(let m) = self{return m};return nil}
}
let fm=FileManager.default
let downloadLock=NSLock()
let helpers=Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers")
let connector=helpers.appendingPathComponent("Samsung Cloud Notes.app")
let connection=connector.appendingPathComponent("Contents/MacOS/SamsungCloudNotes")
let support=fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/SamsungCloudNotes/Cache")
func key(_ s:String)->String {SHA256.hash(data:Data(s.utf8)).map{String(format:"%02x",$0)}.joined()}
func read(_ u:URL)throws->Data {try Data(contentsOf:u,options:.mappedIfSafe)}
func process(_ exe:URL,_ args:[String]) throws -> Data {
 let p=Process(), output=Pipe()
 p.executableURL=exe;p.arguments=args;p.standardOutput=output;p.standardError=FileHandle.nullDevice;p.standardInput=FileHandle.nullDevice
 try p.run()
 let data=output.fileHandleForReading.readDataToEndOfFile()
 p.waitUntilExit()
 guard p.terminationStatus==0 else{throw NotesError.message("작업을 완료하지 못했어요. 연결 상태와 파일 형식을 확인해 주세요.")}
 return data
}
struct Topic:Decodable {let id:String;let name:String;let parent:String}
struct Note:Decodable,Identifiable {
 let id:String,commit:String,title:String,folder:String,snippet:String
 let modified:Double,trashed:Bool,locked:Bool,encrypted:Bool
 var label:String {title.isEmpty || title=="Untitled" ? "제목 없는 필기" : title}
 var date:Date {Date(timeIntervalSince1970:modified/1000)}
}
struct Catalog:Decodable {var notes:[Note];let folders:[Topic]}
struct Snapshot:Decodable {let index:Catalog,updated:Date}
struct Entry:Decodable {let xml:Data,revision:String}
struct Connection:Decodable {let connection:String?,cachedNotes:Int?,lastSync:String?}
struct Shelf {
 let dir:URL
 let snapshot:Snapshot
 static func load() throws -> Shelf {
  let s=try JSONDecoder().decode(Connection.self,from: process(connection,["--cli","status","--json"]))
  guard s.connection != nil else {throw NotesError.message("삼성 계정에 로그인해 주세요.")}
  let dirs=(try? fm.contentsOfDirectory(at:support,includingPropertiesForKeys:nil))?.filter{$0.lastPathComponent.count==64} ?? []
  guard let sync=s.lastSync.flatMap({ISO8601DateFormatter().date(from:$0)}) else {throw NotesError.message("첫 동기화 중입니다. 목록이 준비되면 자동으로 표시됩니다.")}
  let matches=dirs.compactMap { u -> Shelf? in
   guard let data=try? read(u.appendingPathComponent("index.json")),let snap=try? JSONDecoder().decode(Snapshot.self,from:data),abs(snap.updated.timeIntervalSince(sync))<1.1,snap.index.notes.filter({!$0.trashed}).count==s.cachedNotes else{return nil}
   return Shelf(dir:u,snapshot:snap)
  }
  guard matches.count==1 else{throw NotesError.message("목록을 확인하는 중입니다. 잠시 후 새로고침해 주세요.")}
  return matches[0]
 }
 func xml(_ n:Note)throws->Data{
  guard !n.trashed && !n.locked && !n.encrypted else{throw NotesError.message("잠긴 필기는 열 수 없습니다.")}
  let e=try JSONDecoder().decode(Entry.self,from:read(dir.appendingPathComponent("note-"+key(n.id))))
  guard e.revision==n.commit else{throw NotesError.message("필기가 변경됐어요. 새로고침해 주세요.")}
  return e.xml
 }
 func asset(_ id:String,_ commit:String)->URL{
  let original=dir.appendingPathComponent("asset-"+key(id+":"+commit))
  if fm.fileExists(atPath:original.path) {return original}
  guard id.range(of:"^[A-Fa-f0-9]{64}$",options:.regularExpression) != nil else{return original}
  let duplicate=fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/TabNotesReader").appendingPathComponent(dir.lastPathComponent).appendingPathComponent(id.lowercased())
  return fm.fileExists(atPath:duplicate.path) ? duplicate:original
 }
 func fetch(_ n:Note)throws {
  let tmp=fm.temporaryDirectory.appendingPathComponent("NotesForMac-"+UUID().uuidString)
  try fm.createDirectory(at:tmp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
  defer{try? fm.removeItem(at:tmp)}
  _=try process(connection,["--cli","export",n.id,tmp.path])
 }
}
struct Preview {
 let pdf:Data?
 let body:String
 let count:Int
 let ink:Int
 let skipped:Int
 let missing:Int
 let partial:Bool
 let hasPDF:Bool
}
func xmlRoot(_ data:Data)throws->XMLElement {
 let doc=try XMLDocument(data:data,options:[.nodeLoadExternalEntitiesNever])
 guard let root=doc.rootElement()?.first("noteResource") else {throw NotesError.message("이 필기의 형식을 읽을 수 없어요.")}
 root.detach(); return root
}
func references(_ root:XMLElement)->Set<String>{
 var ids=Set<String>()
 for p in root.first("pageList")?.elements(forName:"page") ?? []{
  for e in p.first("pdfDataList")?.elements(forName:"pdfData") ?? [] {ids.insert(e.attr("hash"))}
 }
 for e in (try? root.nodes(forXPath:".//fillEffect[@imageId]")) as? [XMLElement] ?? []{ids.insert(e.attr("imageId"))}
 ids.remove("");return ids
}
/// PDFKit can leave smaller sources unscaled and centered. Map the actual
/// rotated crop box onto Samsung's placement rectangle, including its origin.
func placePDF(_ page:CGPDFPage, target:CGRect, in ctx:CGContext) -> Bool {
 let box=page.getBoxRect(.cropBox).intersection(page.getBoxRect(.mediaBox))
 guard !box.isEmpty, !target.isEmpty, target.minX.isFinite, target.minY.isFinite else{return false}
 let turn=page.getDrawingTransform(.cropBox,rect:target,rotate:0,preserveAspectRatio:false)
 let used=box.applying(turn).standardized
 guard used.width>0,used.height>0,used.width.isFinite,used.height.isFinite else{return false}
 ctx.saveGState()
 defer{ctx.restoreGState()}
 ctx.clip(to:target)
 ctx.translateBy(x:target.minX, y:target.minY)
 ctx.scaleBy(x:target.width/used.width,y:target.height/used.height)
 ctx.translateBy(x:-used.minX,y:-used.minY)
 ctx.concatenate(turn)
 ctx.drawPDFPage(page)
 return true
}
func compose(_ root:XMLElement,asset:(String)->URL?)throws -> Preview {
 let pens=InkStroke.penTable(root)
 let pages=root.first("pageList")?.elements(forName:"page") ?? []
 // As in the scrolling viewer, give pages a consistent paper width, without
 // changing the aspect ratio. PDFKit sees all page layers at the same zoom.
 let outputWidth = pages.compactMap {Double($0.attr("width"))}.filter{$0>0 && $0<=100000}.max() ?? 0
 let body=(try? StyledText.decode(root.first("bodyText")?.first("object")?.value("text") ?? "")) ?? ""
 var docs=[String:CGPDFDocument](), ink=0, skipped=0, missing=0, total=0
 let data=NSMutableData()
 guard let consumer=CGDataConsumer(data:data as CFMutableData),let ctx=CGContext(consumer:consumer,mediaBox:nil,nil) else{throw NotesError.message("PDF 생성 오류")}
 for (i,p) in pages.enumerated(){
  try Task.checkCancellation()
  let w=Double(p.attr("width")) ?? 0,h=Double(p.attr("height")) ?? 0
  guard w>0,h>0,w<=100000,h<=100000 else{skipped+=1;continue}
  let magnification = outputWidth/w
  let rect=CGRect(x:0,y:0,width:outputWidth,height:h*magnification)
  ctx.beginPDFPage([kCGPDFContextMediaBox as String:withUnsafeBytes(of:rect){Data($0)}] as CFDictionary)
  ctx.setFillColor(CGColor(gray:1,alpha:1));ctx.fill(rect)
  total+=1
  ctx.scaleBy(x:magnification,y:magnification)
  let pageRect=CGRect(x:0,y:0,width:w,height:h)
  let bg=p.first("pdfDataList")?.elements(forName:"pdfData") ?? []
  for item in bg {
   let id=item.attr("hash")
   if docs[id]==nil,let url=asset(id){docs[id]=CGPDFDocument(url as CFURL)}
   guard let pdf=docs[id],let ix=Int(item.attr("pageIndex")),ix>=0,ix<pdf.numberOfPages,let page=pdf.page(at:ix+1) else{missing+=1;continue}
   let box=item.first("pdfRect") ?? item.first("rect")
   let l=Double(box?.attr("l") ?? "") ?? 0, t=Double(box?.attr("t") ?? "") ?? 0
   let r=Double(box?.attr("r") ?? "") ?? w, b=Double(box?.attr("b") ?? "") ?? h
   let target=(r>l && b>t && r-l<=100000 && b-t<=100000) ? CGRect(x:l,y:h-b,width:r-l,height:b-t):pageRect
   if !placePDF(page,target:target,in:ctx){missing+=1}
  }
  ctx.saveGState();ctx.translateBy(x:0,y:h);ctx.scaleBy(x:1,y:-1)
  if let drawing=DrawingPage(p,index:i,pens:pens) {
   ink+=drawing.strokes.count;skipped+=drawing.unsupported
   drawing.draw(in:ctx,paper:bg.isEmpty)
  }
  ctx.restoreGState();ctx.endPDFPage()
 }
 let images=(try? root.nodes(forXPath:".//fillEffect[@imageId]")) as? [XMLElement] ?? []
 var shown=Set<String>()
 for item in images {
  let id=item.attr("imageId")
  guard !id.isEmpty,shown.insert(id).inserted else{continue}
  guard let u=asset(id),let source=CGImageSourceCreateWithURL(u as CFURL,nil),let image=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:4096] as CFDictionary) else{missing+=1;continue}
  let box=CGRect(x:0,y:0,width:image.width,height:image.height)
  ctx.beginPDFPage([kCGPDFContextMediaBox as String:withUnsafeBytes(of:box){Data($0)}] as CFDictionary)
  ctx.draw(image,in:box);ctx.endPDFPage();total+=1
 }
 ctx.closePDF()
 return Preview(pdf:total>0 ? data as Data:nil,body:body,count:total,ink:ink,skipped:skipped,missing:missing,partial:!shown.isEmpty,hasPDF:!docs.isEmpty)
}
func loadNote(_ shelf:Shelf,_ n:Note,download:Bool=true)throws->Preview {
 let root=try xmlRoot(shelf.xml(n))
 let commit=n.commit
 if download && references(root).contains(where:{!fm.fileExists(atPath:shelf.asset($0,commit).path)}) {
  try Task.checkCancellation()
  downloadLock.lock();defer{downloadLock.unlock()}
  try Task.checkCancellation()
  if references(root).contains(where:{!fm.fileExists(atPath:shelf.asset($0,commit).path)}){try? shelf.fetch(n)}
 }
 try Task.checkCancellation()
 return try compose(root,asset:{shelf.asset($0,commit)})
}

actor TextIndex {
 static let shared=TextIndex()
 private var stored=[String:String]()
 func entries(_ shelf:Shelf,_ notes:[Note])->[String:String]{
  var result=[String:String]()
  for n in notes{
   if Task.isCancelled {break}
   let k=shelf.dir.lastPathComponent+n.id+":"+n.commit
   if let prior=stored[k] {result[n.id]=prior;continue}
   let content:String=autoreleasepool{
    guard let xml=try? shelf.xml(n),
     let start=xml.range(of:Data("<bodyText".utf8),options:.backwards),
     let end=xml.range(of:Data("</bodyText>".utf8),options:.backwards),start.lowerBound<end.upperBound,
     let doc=try? XMLDocument(data:Data(xml[start.lowerBound..<end.upperBound]),options:[.nodeLoadExternalEntitiesNever]),
     let encoded=doc.rootElement()?.first("object")?.value("text"),
     let s=try? StyledText.decode(encoded) else{return n.snippet}
    return s
   }
   stored[k]=content;result[n.id]=content
  }
  return result
 }
}
