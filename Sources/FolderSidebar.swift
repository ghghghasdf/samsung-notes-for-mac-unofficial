import SwiftUI

private final class RowHover:ObservableObject {
    @Published var id:String?
}

struct FolderSidebar:View {
    @ObservedObject var m:Reader
    @StateObject private var hover=RowHover()
    @FocusState private var typing:Bool

    private func inset(_ level:Int)->CGFloat {
        CGFloat(min(5,max(0,level))) * 15
    }

    private func rowBackground(_ id:String,_ selected:Bool=false) -> some View {
        RoundedRectangle(cornerRadius:7, style:.continuous)
            .fill(selected ? Color.accentColor.opacity(0.22) :
                    hover.id == id ? Color.primary.opacity(0.065) : Color.clear)
    }

    private func folderRow(_ f:FolderTree.Branch,count:Int,open:Bool,enabled:Bool,active:Bool) -> some View {
        let top = f.trail.count==1
        return Button {
            m.toggle(f.id)
        } label: {
            HStack(spacing:7) {
                Image(systemName:"chevron.right")
                    .font(.system(size:10,weight:.bold))
                    .rotationEffect(.degrees(open ? 90:0))
                    .animation(.easeOut(duration:0.13),value:open)
                    .foregroundStyle(.secondary).frame(width:11)
                    .opacity(enabled ? 1:0)
                Image(systemName:open ? "folder.fill" : "folder")
                    .font(.system(size:15,weight:.medium)).frame(width:19)
                    .foregroundStyle(Color.orange)
                Text(f.name).font(.system(size:13,weight:top ? .semibold:.medium))
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength:2)
                if active && !open {Circle().fill(Color.accentColor).frame(width:6,height:6)}
                Text(String(count)).font(.system(size:11,weight:.medium)).monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.leading,7 + inset(f.trail.count-1)).padding(.trailing,9)
            .frame(maxWidth:.infinity,minHeight:top ? 34:31,alignment:.leading)
            .background(rowBackground(f.id)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(f.name)
        .accessibilityValue("필기 \(count)개, " + (enabled ? (open ? "펼쳐짐":"접힘") : "빈 폴더"))
        .help(f.label + "   ·   필기 \(count)개")
        .onHover{hover.id = $0 ? f.id : nil}
    }

    private func noteRow(_ n:Note,depth:Int,path:String) -> some View {
        let selected = m.selection == n.id
        let dateLabel = n.date.formatted(.dateTime.month(.twoDigits).day(.twoDigits))
        let fullDate = n.date.formatted(date:.abbreviated,time:.omitted)
        let left:CGFloat = m.recent ? 9 : 26 + inset(depth)
        let weight:Font.Weight = selected ? .semibold:.regular
        let label = HStack(alignment:.firstTextBaseline,spacing:7) {
                Image(systemName:"doc.text")
                    .font(.system(size:13)).frame(width:17)
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                VStack(alignment:.leading,spacing:4) {
                    Text(n.label).font(.system(size:13,weight:weight))
                        .lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                    if m.recent {
                        Text(path).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            .truncationMode(.head)
                    }
                }
                Spacer(minLength:1)
                Text(dateLabel)
                    .font(.caption2).foregroundStyle(.secondary)
                    .monospacedDigit().fixedSize()
            }
            .padding(.vertical,m.recent ? 8:6)
            .padding(.leading,left).padding(.trailing,9)
            .frame(maxWidth:.infinity,minHeight:31,alignment:.leading)
            .background(rowBackground(n.id,selected)).contentShape(Rectangle())
        return Button {m.choose(n)} label:{label}
        .buttonStyle(.plain)
        .onHover{hover.id = $0 ? n.id:nil}
        .help(n.label + "\n" + path + "   ·   " + fullDate)
        .accessibilityLabel(n.label)
        .accessibilityAddTraits(selected ? .isSelected:[])
    }

    private func showSelection(_ proxy:ScrollViewProxy) {
        guard !m.searching, let selected=m.selection else{return}
        DispatchQueue.main.async {
            guard !m.searching, m.selection==selected else{return}
            proxy.scrollTo("note."+selected)
        }
    }

    var body:some View {
        let list=m.listing
        let current=Set(m.selectedTrail)
        VStack(spacing:10) {
            HStack(spacing:6) {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField("폴더, 제목 또는 본문 검색",text:$m.filter)
                    .textFieldStyle(.plain).focused($typing)
                    .onExitCommand{m.filter="";typing=false}
                if !m.filter.isEmpty {
                    Button{m.filter="";typing=true}label:{Image(systemName:"xmark.circle.fill")}
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("검색 지우기")
                }
            }
            .padding(.horizontal,8).frame(height:28)
            .background(RoundedRectangle(cornerRadius:7).fill(.primary.opacity(0.055)))
            .overlay(RoundedRectangle(cornerRadius:7).stroke(typing ? Color.accentColor:Color.secondary.opacity(0.24),lineWidth:1))
            HStack(spacing:8) {
              Picker("목록 보기",selection:$m.recent) {
                Text("폴더별").tag(false)
                Text("최근순").tag(true)
            }
              .labelsHidden().pickerStyle(.segmented).fixedSize()
                Spacer(minLength:0)
                if !m.recent && !list.expandable.isEmpty {
                    Button(list.anyOpen ? "모두 접기" : "모두 펼치기") {m.toggleAll(list)}
                        .buttonStyle(.borderless).fixedSize()
                }
            }
            .font(.callout).padding(.trailing,3)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:2) {
                        ForEach(list.items) {item in
                            Group {
                                switch item {
                                case .folder(let f,let count,let open,let enabled):
                                    folderRow(f,count:count,open:open,enabled:enabled,active:current.contains(f.id))
                                case .note(let n,let depth,let path):
                                    noteRow(n,depth:depth,path:path)
                                }
                            }.id(item.id)
                        }
                        if list.items.isEmpty && m.searching {
                            Text("일치하는 필기가 없어요.").foregroundStyle(.secondary)
                                .frame(maxWidth:.infinity).padding(.top,18)
                        }
                    }
                }
                .onAppear{showSelection(proxy)}
                .onChange(of:m.selection){_,_ in showSelection(proxy)}
                .onChange(of:m.filter){_,_ in
                    m.searchClosed=[]
                    if m.searching {
                        if let first=list.items.first {proxy.scrollTo(first.id,anchor:.top)}
                    } else {showSelection(proxy)}
                }
                .onChange(of:m.recent){_,recent in
                    if !recent,let n=m.notes.first(where:{$0.id==m.selection}) {m.reveal(n)}
                    showSelection(proxy)
                }
            }
        }
    }
}
