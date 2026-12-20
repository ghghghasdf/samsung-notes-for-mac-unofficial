import SwiftUI
import PDFKit
import UniformTypeIdentifiers
import AppKit

@MainActor final class Reader:ObservableObject {
 @Published var box=CGRect.zero
 @Published var shelf:Shelf?
 @Published var notes=[Note]()
 @Published var bodies=[String:String]()
 @Published var showAccount=false
 let accounts=Accounts.shared
 static var lastAuto=Date.distantPast
 @Published var filter=""
 @Published var notice="삼성 클라우드 목록을 확인하고 있어요."
 @Published var info=""
 @Published var title="내 필기"
 @Published var message=""
 @Published var busy=false
 @Published var syncing=false
 @Published var selection:String?
 @Published var text=""
 @Published var textTab=false
 @Published var page=1
 @Published var total=0
 @Published var query=""
 @Published var crop=0
 @Published var side=true
 @Published var showFind=false
 let paper=Paper(frame:.zero)
 var sequence=0
 var opened:Task<Preview,Error>?
 var prior:Date?
 var lastAttempt=Date.distantPast
 var toastTask:Task<Void,Never>?
 @Published var tree = FolderTree()
 @Published var expanded = Set<String>()
 @Published var searchClosed = Set<String>()
 @Published var recent = false
 var searching:Bool { !filter.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
 var selectedTrail:[String] {
  guard let selected = notes.first(where:{$0.id==selection}) else{return []}
  return tree.branch(for:selected)?.trail ?? []
 }
 var listing:FolderTree.Listing {
  tree.listing(notes:notes,bodies:bodies,query:filter,recent:recent,expanded:expanded,searchClosed:searchClosed)
 }
 private var openKey:String { "sidebar.expanded." + (shelf?.dir.lastPathComponent ?? "") }
 func saveExpanded(){
  guard shelf != nil else{return}
  UserDefaults.standard.set(expanded.sorted(),forKey:openKey)
 }
 func reveal(_ n:Note){
  let trail=tree.branch(for:n)?.trail ?? []
  if !expanded.isSuperset(of:trail) {expanded.formUnion(trail); saveExpanded()}
 }
 func toggle(_ id:String){
  if searching {
   if !searchClosed.insert(id).inserted {searchClosed.remove(id)}
  }else{
   if !expanded.insert(id).inserted {expanded.remove(id)}
   saveExpanded()
  }
 }
 func toggleAll(_ list:FolderTree.Listing) {
  if searching {searchClosed = list.anyOpen ? list.expandable : []}
  else {expanded = list.anyOpen ? [] : list.expandable;saveExpanded()}
 }
 func toast(_ s:String){
  toastTask?.cancel();message=s
  toastTask=Task{try? await Task.sleep(nanoseconds:3_500_000_000);if !Task.isCancelled{message=""}}
 }
 func reload() async{
  await accounts.refresh()
  applyAccount()
 }
 func applyAccount(){
   guard let next=accounts.profile?.shelf else{
    if shelf != nil {
     clear();notes=[];bodies=[:];tree=FolderTree();expanded=[];searchClosed=[];shelf=nil;prior=nil;filter=""
    }
    if !accounts.problem.isEmpty {notice=accounts.problem}
    else {notice=accounts.connected ? "첫 동기화를 기다리고 있어요." : "삼성 계정에 로그인해 주세요."}
    return
   }
   if next.snapshot.updated==prior && shelf?.dir==next.dir {return}
   let switched = shelf?.dir != next.dir
   let current = switched ? nil : notes.first{$0.id==selection}
   if switched {clear();filter="";bodies=[:];searchClosed=[]}
   let oldTrail=selectedTrail
   shelf=next;prior=next.snapshot.updated
   notes=next.snapshot.index.notes.filter{!$0.trashed && !$0.locked && !$0.encrypted}.sorted{$0.modified > $1.modified}
   tree=FolderTree(topics:next.snapshot.index.folders,notes:notes)
   if switched {
    let saved = UserDefaults.standard.stringArray(forKey:openKey)
    expanded=Set(saved ?? [])
    if saved == nil, UserDefaults.standard.string(forKey:"lastOpened") == nil, let first=notes.first, let root=tree.branch(for:first)?.trail.first,
       tree.branches.values.contains(where:{$0.trail.first==root && $0.trail.count>1}) {
     expanded=[root]
    }
   }
   expanded.formIntersection(tree.branches.keys)
   if let chosen=notes.first(where:{$0.id==selection}), oldTrail != selectedTrail {reveal(chosen)}
   notice="동기화  "+next.snapshot.updated.formatted(date:.abbreviated,time:.shortened)
   let list=notes
   Task(priority:.utility){let index=await TextIndex.shared.entries(next,list);if prior==next.snapshot.updated && shelf?.dir==next.dir {bodies=index}}
   if let current {
    if let item=notes.first(where:{$0.id==current.id}){if current.commit != item.commit{choose(item)}}
    else if selection != nil{clear()}
   }
 }
 func sync() async{
  guard !accounts.working && !busy else{return}
  guard accounts.connected else{showAccount=true;return}
  syncing=true;defer{syncing=false};lastAttempt=Date();Self.lastAuto=lastAttempt
  await accounts.sync()
  applyAccount()
  if !accounts.problem.isEmpty{toast(accounts.problem)}
 }
 func startup()async{
  paper.change={[weak self] n in self?.page=n}
  await reload()
  if let id=UserDefaults.standard.string(forKey:"lastOpened"),let first=notes.first(where:{key($0.id)==id}) {choose(first)}
  while !Task.isCancelled{
   try? await Task.sleep(nanoseconds:20_000_000_000)
   if Task.isCancelled{return}
   await reload()
   if let prior,Date().timeIntervalSince(prior)>900,Date().timeIntervalSince(Self.lastAuto)>900,!busy,!accounts.working,(accounts.profile?.legacy != true || NSRunningApplication.runningApplications(withBundleIdentifier:"local.samsung-cloud-notes").isEmpty){await sync()}
  }
 }
 func clear(){
  sequence+=1;opened?.cancel();opened=nil;busy=false;selection=nil;title="내 필기";crop=0;total=0;page=1
  textTab=false;text="";info="";paper.present(nil,"");query="";showFind=false
 }
 func choose(_ n:Note){
  guard let shelf else{return}
  clear();reveal(n);selection=n.id;UserDefaults.standard.set(key(n.id),forKey:"lastOpened");title=n.label;busy=true;info="페이지를 준비하고 있어요. 새 PDF는 삼성 클라우드에서 처음 받을 때 몇 분 걸릴 수 있어요."
  let token=sequence
  let work=accounts.preview(shelf,n)
  opened=work
  Task{
   do{
    let p=try await work.value;guard token==sequence else{return}
    text=p.body;let doc=p.pdf.flatMap{PDFDocument(data:$0)}
    total=doc?.pageCount ?? 0;busy=false
    textTab = !text.isEmpty && (total==0 || (p.ink==0 && p.missing==0 && !p.hasPDF && !p.partial))
    paper.present(doc,"last."+key(n.id))
    var details=[String]()
    if p.missing>0 {details.append("일부 배경 또는 첨부 누락 · 다시 열어 다운로드")}
    if p.skipped>0 {details.append("일부 펜 효과·개체 미지원")}
    if p.partial {details.append("삽입 이미지는 마지막에 표시")}
    if total==0 && text.isEmpty {details.append("이 형식의 필기는 아직 표시할 수 없어요.")}
    info=details.joined(separator:"   ·   ")
   } catch {if token==sequence{busy=false;info="열 수 없는 필기입니다. 동기화 후 다시 시도해 주세요."}}
  }
 }
 func importFile(){
  let panel=NSOpenPanel();panel.allowedContentTypes=[.pdf, UTType(filenameExtension:"sdocx") ?? .data]
  guard panel.runModal() == .OK,let url=panel.url else{return}
  clear();let t=sequence;busy=true;title=url.deletingPathExtension().lastPathComponent
  Task{
   defer{if t==sequence{busy=false}}
   do{
    let data=try await Task.detached(priority:.userInitiated){()throws->Data in
     if url.pathExtension.lowercased()=="pdf"{return try read(url)}
     let tmp=fm.temporaryDirectory.appendingPathComponent("NotesForMacLocal-"+UUID().uuidString)
     try fm.createDirectory(at:tmp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
     defer{try? fm.removeItem(at:tmp)}
     let file=tmp.appendingPathComponent("view.pdf")
     _=try process(helpers.appendingPathComponent("sdocx-cli"),[url.path,"-o",file.path]);return try read(file)
    }.value
    guard t==sequence,let doc=PDFDocument(data:data),doc.pageCount>0 else{throw NotesError.message("파일을 열 수 없어요.")}
    total=doc.pageCount;paper.present(doc,"file."+key(url.path));info="로컬 파일"
   } catch {if t==sequence{info="이 파일을 열 수 없어요."}}
  }
 }
 func copy(_ image:CGImage?){
  let mode=crop;crop=0;NSCursor.arrow.set()
  guard let image else{toast("한 페이지 안에서 복사할 부분을 드래그하세요.");return}
  if mode==1{
   let pb=NSPasteboard.general;pb.clearContents()
   let item=NSImage(cgImage:image,size:.zero)
   pb.writeObjects([item]);toast("선택한 부분을 이미지로 복사했어요.")
  }else{
   Task{
    let t=(try? await Task.detached{try recognize(image)}.value) ?? ""
    if t.isEmpty{toast("문자를 찾지 못했어요. 영역을 더 크게 선택해 보세요.");return}
    let pb=NSPasteboard.general;pb.clearContents();pb.setString(t,forType:.string);toast("인식한 글자를 복사했어요.")
   }
  }
 }
}
struct ShelfView:View{
 @ObservedObject var accounts=Accounts.shared
 @ObservedObject var m:Reader
 var body:some View{
  VStack(alignment:.leading,spacing:12){
   HStack{
    Image(systemName:"book.closed.fill").font(.title2).foregroundStyle(Color.accentColor)
    VStack(alignment:.leading,spacing:1) {
     Text("Samsung Notes").font(.system(size:16,weight:.bold))
     Text("for Mac Unofficial").font(.system(size:11,weight:.medium)).foregroundStyle(.secondary)
    }.fixedSize().accessibilityElement(children:.combine).accessibilityLabel("Samsung Notes for Mac Unofficial")
    if m.shelf != nil {
     Text(m.searching ? "검색 결과 \(m.listing.matches)개" : "필기 \(m.notes.count)개")
      .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
      .help("폴더 \(m.tree.branches.count)개")
    }
    Spacer()
    Button{Task{await m.sync()}}label:{Image(systemName:"arrow.clockwise")}.buttonStyle(.borderless).help("지금 동기화  ⌘R").disabled(accounts.working || m.busy)
   }
   FolderSidebar(m:m)
   Divider()
   HStack{
    if accounts.working{ProgressView().controlSize(.small)}
    else{Image(systemName:"icloud").foregroundStyle(.secondary)}
    Text(accounts.working ? accounts.progress : (accounts.problem.isEmpty ? m.notice : accounts.problem)).font(.caption).foregroundStyle(.secondary).lineLimit(3)
   }
   HStack{
    Button{m.showAccount=true}label:{Label("삼성 계정",systemImage:"person.crop.circle")}
    Spacer()
    Button("파일 열기…"){m.importFile()}
   }.controlSize(.small)
  }.padding(14).frame(minWidth:260,idealWidth:282,maxWidth:390).background(.regularMaterial)
 }
}
struct Study:View{
 @ObservedObject var m:Reader
 @FocusState var finding:Bool
 var body:some View{
  VStack(spacing:0){
   HStack(spacing:12){
    Button{m.side.toggle()}label:{Image(systemName:"sidebar.left")}.help("목록 접기")
    Text(m.title).font(.headline).lineLimit(1).truncationMode(.middle)
    Spacer()
    if !m.text.isEmpty && m.total>0 {
     Picker("",selection:$m.textTab){Text("페이지").tag(false);Text("본문").tag(true)}.pickerStyle(.segmented).labelsHidden().frame(width:120)
    }
    if !m.textTab && m.total>0{
     Button{m.showFind.toggle();finding=m.showFind}label:{Image(systemName:"magnifyingglass")}.help("페이지 찾기  ⌘F")
     Button{m.paper.zoomOut(nil)}label:{Image(systemName:"minus.magnifyingglass")}.help("축소")
     Button{m.paper.fit()}label:{Image(systemName:"arrow.left.and.right.square")}.help("폭에 맞추기  ⌘0")
     Button{m.paper.zoomIn(nil)}label:{Image(systemName:"plus.magnifyingglass")}.help("확대")
     Divider().frame(height:16)
     Button{m.crop=m.crop==1 ? 0:1}label:{Label("영역 복사",systemImage:"viewfinder")}.help("드래그한 부분을 이미지로 복사  ⇧⌘C")
     Button{m.crop=m.crop==2 ? 0:2}label:{Label("글자 인식",systemImage:"text.viewfinder")}.help("이미지에서 글자 인식  ⇧⌘T")
    }
   }.buttonStyle(.borderless).padding(.horizontal,16).frame(height:52)
   if m.showFind{
    HStack{
     TextField("PDF에서 찾기",text:$m.query).focused($finding).textFieldStyle(.roundedBorder).onSubmit{m.paper.findNext(m.query)}
     Button("다음"){m.paper.findNext(m.query)};Button("닫기"){m.showFind=false}
    }.padding(.horizontal).padding(.bottom,10).onAppear{finding=true}
   }
   Divider()
   ZStack{
    PaperView(paper:m.paper).opacity(m.total>0 && !m.textTab ? 1:0)
    if m.textTab {
     ScrollView{Text(m.text).textSelection(.enabled).font(.body).lineSpacing(6).frame(maxWidth:.infinity,alignment:.leading).padding(30)}
      .background(Color(nsColor:.textBackgroundColor))
    } else if m.busy{
     VStack(spacing:14){ProgressView();Text("필기를 여는 중…").font(.headline);Text(m.info).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth:340)}
    }else if m.total==0 {
     VStack(spacing:14){
      Image(systemName:"book.pages").font(.system(size:44)).foregroundStyle(Color.accentColor)
      Text(m.info.isEmpty ? "공부할 필기를 선택하세요":m.info).font(.title3.bold())
      Text("문장은 드래그 후 ⌘C로, 그림은 ⇧⌘C로 복사할 수 있어요.").foregroundStyle(.secondary)
      if m.shelf==nil{Button(m.accounts.connected ? "동기화 상태 보기" : "삼성 계정 연결"){m.showAccount=true}.buttonStyle(.borderedProminent)}
     }
    }
    if m.crop != 0 {
     Region(paper:m.paper,finish:{m.copy($0)},rect:$m.box).onAppear{m.box = .zero}
    }
    if !m.message.isEmpty || m.crop != 0 {
     VStack{Spacer();Text(m.crop != 0 ? (m.crop==1 ? "이미지로 복사할 영역을 드래그하세요   ·   Esc 취소":"글자를 인식할 영역을 드래그하세요   ·   Esc 취소"):m.message)
      .foregroundStyle(.white).padding(.horizontal,18).padding(.vertical,10).background(.black.opacity(0.8),in:Capsule()).padding(.bottom,15)}.allowsHitTesting(false)
    }
   }.frame(maxWidth:.infinity,maxHeight:.infinity)
   Divider()
   HStack{
    Text("읽기 전용").foregroundStyle(.secondary)
    if !m.info.isEmpty && !m.busy{Text(m.info).foregroundStyle(.orange).lineLimit(1)}
    Spacer()
    if m.total>0 && !m.textTab{
     Button{m.paper.jump(m.page-1)}label:{Image(systemName:"chevron.left")}.disabled(m.page<=1)
     Text("\(m.page) / \(m.total)").monospacedDigit()
     Button{m.paper.jump(m.page+1)}label:{Image(systemName:"chevron.right")}.disabled(m.page>=m.total)
    }
   }.buttonStyle(.borderless).font(.callout).padding(.horizontal,16).frame(height:32)
  }.frame(minWidth:545,minHeight:480).onExitCommand{m.crop=0;m.showFind=false;NSCursor.arrow.set()}
 }
}
struct ReadingWindow:View {
 @StateObject var model=Reader()
 @ObservedObject var accounts=Accounts.shared
 var body:some View{
  HSplitView{if model.side {ShelfView(m:model)};Study(m:model)}
   .frame(minWidth:850,minHeight:530).tint(Color(red:0.83,green:0.34,blue:0.16))
   .focusedSceneObject(model)
   .navigationTitle(model.selection==nil ? "Samsung Notes for Mac Unofficial":model.title)
   .sheet(isPresented:$model.showAccount){AccountSheet(accounts:accounts)}
   .onChange(of:accounts.revision){_,_ in model.applyAccount()}
   .task{UpdateCenter.shared.start();await model.startup()}
 }
}
struct ReadingCommands:Commands{
 @FocusedObject var model:Reader?
 var body:some Commands{
  CommandGroup(after:.newItem){
   Button("파일 열기…"){model?.importFile()}.keyboardShortcut("o")
   Button("삼성 계정…"){model?.showAccount=true}.disabled(model==nil)
   Button("동기화"){Task{await model?.sync()}}.keyboardShortcut("r").disabled(model?.syncing != false || model?.busy != false)
  }
  CommandMenu("필기"){
   Button("PDF에서 찾기"){model?.showFind=true}.keyboardShortcut("f")
   Button("폭에 맞추기"){model?.paper.fit()}.keyboardShortcut("0")
   Button("그림 영역 복사"){model?.crop=1}.keyboardShortcut("c",modifiers:[.command,.shift]).disabled((model?.total ?? 0)==0 || model?.textTab==true)
   Button("글자 인식"){model?.crop=2}.keyboardShortcut("t",modifiers:[.command,.shift]).disabled((model?.total ?? 0)==0 || model?.textTab==true)
   Button("선택 취소"){model?.crop=0;model?.showFind=false;NSCursor.arrow.set()}.keyboardShortcut(.escape,modifiers:[])
  }
 }
}
@main struct SamsungNotesForMacApp:App{
 var body:some Scene{
  WindowGroup("Samsung Notes for Mac Unofficial"){ReadingWindow()}.defaultSize(width:1250,height:820)
   .commands{ReadingCommands();UpdateCommands()}
 }
}
