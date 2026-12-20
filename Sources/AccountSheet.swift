import SwiftUI

struct AccountSheet: View {
    @ObservedObject var accounts: Accounts
    @Environment(\.dismiss) private var dismiss
    final class Dialog: ObservableObject { @Published var confirming = false }
    @StateObject private var dialog = Dialog()
    private let accent = Color(red: 0.83, green: 0.34, blue: 0.16)

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(systemName: "person.crop.circle.fill").font(.system(size: 42))
                    .symbolRenderingMode(.hierarchical).foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text("삼성 계정").font(.title2.bold())
                    if let profile = accounts.profile, !profile.name.isEmpty {
                        Text(profile.name).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    } else {
                        Text("Samsung Notes for Mac Unofficial").foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if accounts.connected {
                    Label("연결됨", systemImage: "checkmark.circle.fill")
                        .font(.callout.weight(.medium)).foregroundStyle(.green)
                }
            }
            if let profile = accounts.profile {
                VStack(spacing: 13) {
                    HStack {
                        Label("삼성 클라우드", systemImage: "icloud").font(.headline)
                        Spacer()
                        Text("읽기 전용").foregroundStyle(.secondary)
                    }
                    Divider()
                    if let snapshot = profile.shelf?.snapshot {
                        let visible = snapshot.index.notes.filter { !$0.locked && !$0.encrypted && !$0.trashed }.count
                        HStack { Text("내 필기").foregroundStyle(.secondary); Spacer(); Text("폴더 \(snapshot.index.folders.count)개 · 필기 \(visible)개") }
                        HStack { Text("마지막 동기화").foregroundStyle(.secondary); Spacer(); Text(snapshot.updated.formatted(date: .abbreviated, time: .shortened)) }
                    } else {
                        Text("첫 동기화가 끝나면 이 Mac에 필기 목록이 표시돼요.").foregroundStyle(.secondary)
                    }
                }
                .padding(16).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
            } else if accounts.checked {
                VStack(alignment: .leading, spacing: 10) {
                    Label("갤럭시에서 쓴 필기를 이 Mac에서 읽으세요.", systemImage: "icloud").font(.headline)
                    Text("갤럭시의 삼성노트에서 클라우드 동기화를 켜고 같은 삼성 계정으로 로그인하세요. 인증이 끝나면 필기를 자동으로 불러와요.")
                        .foregroundStyle(.secondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
            }
            if accounts.working || (!accounts.checked && accounts.problem.isEmpty) {
                HStack(spacing: 9) {
                    ProgressView().controlSize(.small)
                    Text(accounts.working ? accounts.progress : "계정을 확인하고 있어요.").foregroundStyle(.secondary)
                }
            } else if !accounts.problem.isEmpty {
                Label(accounts.problem, systemImage: "exclamationmark.circle").foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if accounts.connected {
                Text("앱을 열어 두면 약 15분마다 새 필기를 확인해요.").font(.callout).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                if accounts.connected || (!accounts.checked && !accounts.problem.isEmpty) {
                    Button(accounts.disconnectLegacy ? "연결 해제…" : "로그아웃…") { dialog.confirming = true }
                        .disabled(accounts.working || accounts.downloading)
                }
                Spacer()
                Button("닫기") { dismiss() }.keyboardShortcut(.cancelAction)
                if !accounts.checked {
                    Button("다시 확인") { Task { await accounts.refresh() } }
                } else if accounts.connected {
                    Button("지금 동기화") { Task { await accounts.sync() } }
                        .buttonStyle(.borderedProminent).disabled(accounts.working)
                } else {
                    Button("삼성 계정으로 로그인") { Task { await accounts.login() } }
                        .buttonStyle(.borderedProminent).disabled(accounts.working)
                }
            }
        }
        .padding(24).frame(width: 444).tint(accent)
        .alert(accounts.disconnectLegacy ? "이 앱에서 연결을 해제할까요?" : "삼성 계정에서 로그아웃할까요?", isPresented: $dialog.confirming) {
            Button("취소", role: .cancel) {}
            Button(accounts.disconnectLegacy ? "연결 해제" : "로그아웃", role: .destructive) { accounts.disconnect() }
        } message: {
            Text(accounts.disconnectLegacy
                 ? "이 앱에서 필기 목록을 숨기고 동기화를 중단해요. 이전 버전이 저장한 로그인과 캐시, 갤럭시의 원본은 유지돼요. 다시 연결할 때는 새로 로그인하세요."
                 : "이 앱의 로그인 정보를 지우고 동기화를 중단해요. Mac에 저장된 캐시와 갤럭시의 원본은 유지돼요.")
        }
    }
}
