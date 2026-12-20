import AppKit
import PDFKit

// Self-contained fixture. Round-trip the rendered ink through a PDF as the reader does.
extension InkStroke {
    init(tip:PenTip, points:[CGPoint], color:UInt32, pressure:[Double]) {
        self.tip=tip;self.points=points;self.ownerSize=nil;self.color=color
        self.profile=tip.isMarker ? [] : tip.profile(points:points,pressure:pressure,tilt:Array(repeating:0.5,count:points.count),times:Array(points.indices))
    }
}
@main struct ReaderChecks {
    static func pixels(_ strokes:[InkStroke]) -> [[Int]] {
        let data = NSMutableData()
        var rect = CGRect(x:0,y:0,width:240,height:120)
        let pdf = CGContext(consumer:CGDataConsumer(data:data as CFMutableData)!,mediaBox:&rect,nil)!
        pdf.beginPDFPage(nil)
        pdf.setFillColor(CGColor(gray:1,alpha:1));pdf.fill(rect)
        pdf.setFillColor(CGColor(gray:0,alpha:1));pdf.fill(CGRect(x:20,y:30,width:20,height:60))
        let page=DrawingPage(id:0,width:240,height:120,background:0xffffffff,strokes:strokes)
        page.draw(in:pdf,paper:false)
        pdf.endPDFPage();pdf.closePDF()
        let doc=PDFDocument(data:data as Data)!
        let out=CGContext(data:nil,width:240,height:120,bitsPerComponent:8,bytesPerRow:240*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        doc.page(at:0)!.draw(with:.mediaBox,to:out)
        let bytes=out.data!.assumingMemoryBound(to:UInt8.self)
        return [(30,60),(90,60),(165,60),(165,37),(165,73)].map{ (x,y) in (0...2).map{Int(bytes[(y*240+x)*4+$0])} }
    }
    static func main() throws {
        let nib=PenTip(name:"FountainPen",upper:false,diameter:18,fixed:nil,tool:2,threshold:1.1)
        let marker=PenTip(name:"StraightHighlighter",upper:true,diameter:32,fixed:nil,tool:2,threshold:1)
        let dots=(0..<11).map{CGPoint(x:90,y:10+$0*10)}
        let stroke=InkStroke(tip:nib,points:dots,color:0xff193bbc,pressure:(0..<11).map{Double($0)*0.1})
        let markPoints=[CGPoint(x:15,y:60),CGPoint(x:200,y:60)]
        let a=InkStroke(tip:marker,points:markPoints,color:0x70fff000,pressure:[0,0])
        let b=InkStroke(tip:marker,points:markPoints,color:0x70fff000,pressure:[0.5,1.0])
        let base=pixels([stroke]), over=pixels([stroke,a]), under=pixels([b,stroke])
        let widths=stroke.profile.map{$0.width}
        precondition(base[2] != over[2])
        precondition(widths.max()! > 2*widths.min()!)
        precondition(base[0]==over[0] && base[1]==over[1] && over[1][2]>140)
        precondition(over[2][2]<210 && over[3][2]>240 && over[4][2]<210 && over==under)
        let folders = [
            Topic(id:"root",name:"Course",parent:""),
            Topic(id:"child",name:"Notes",parent:"root"),
            Topic(id:"other",name:"Notes",parent:"missing-parent")
        ]
        let notes = ["child","other","unfiled"].map{ folder in
            Note(id:"id-"+folder,commit:"test",title:"Title",folder:folder,snippet:"",
                 modified:0,trashed:false,locked:false,encrypted:false)
        }
        let tree=FolderTree(topics:folders,notes:notes)
        let open=tree.listing(notes:notes,bodies:[:],query:"",recent:false,
                              expanded:Set(tree.branches.keys),searchClosed:[])
        precondition(open.matches==3 && Set(open.items.map(\.id)).count==7)
        let byName=tree.listing(notes:notes,bodies:[:],query:"Notes",recent:false,
                                expanded:[],searchClosed:[])
        precondition(byName.matches==2 && byName.items.count==5)
        let results=tree.listing(notes:notes,bodies:["id-child":"test body"],query:"body",
                                 recent:false,expanded:[],searchClosed:[])
        precondition(results.matches==1 && results.items.count==3)
        let empty=tree.listing(notes:notes,bodies:[:],query:"",recent:false,expanded:[],searchClosed:[])
        precondition(empty.items.count==3)
        let page=DrawingPage(id:1,width:240,height:120,background:0xffffffff,strokes:[])
        let blank=try DrawingPage.pdf([page])
        precondition(PDFDocument(data:blank)?.pageCount==1)
        print("PASS pressure, marker compositing, folder tree, search and blank paper")
    }
}
