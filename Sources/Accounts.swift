import Foundation
import SwiftUI
import NotesCloud

enum AccountRoute {
    case legacy, integrated, disconnected

    static let preference = "samsung.account.route"
    static func select(saved: String?, hasLegacyCache: Bool) -> Self {
        if saved == "disconnected" { return .disconnected }
        if saved == "integrated" || !hasLegacyCache { return .integrated }
        return .legacy
    }

    static func mask(_ label: String?) -> String {
        guard let parts = label?.split(separator: "@"), parts.count == 2 else { return "" }
        return String(parts[0].prefix(parts[0].count > 3 ? 2 : 1)) + "•••@" + parts[1]
    }
}

struct AccountProfile {
    let name: String
    let directory: URL?
    let shelf: Shelf?
    var legacy: Bool { directory == nil }

    static var route: AccountRoute {
        AccountRoute.select(saved: UserDefaults.standard.string(forKey: AccountRoute.preference),
                                        hasLegacyCache: fm.fileExists(atPath: support.path))
    }

    static func inspect() throws -> AccountProfile? {
        switch route {
        case .disconnected: return nil
        case .integrated:
            guard let account = try NotesService.current() else { return nil }
            let index = account.directory.appendingPathComponent("index.json")
            let snapshot = try? JSONDecoder().decode(Snapshot.self, from: read(index))
            return AccountProfile(name: AccountRoute.mask(account.label), directory: account.directory,
                                  shelf: snapshot.map { Shelf(dir: account.directory, snapshot: $0) })
        case .legacy:
            // This signed CLI only serves connections made by earlier versions.
            let data = try process(connection, ["--cli","status","--json"])
            let status = try JSONDecoder().decode(Connection.self, from: data)
            guard status.connection != nil else { return nil }
            let shelf = status.lastSync == nil ? nil : try Shelf.legacy(status)
            return AccountProfile(name: AccountRoute.mask(status.account), directory: nil, shelf: shelf)
        }
    }
}

@MainActor final class Accounts: ObservableObject {
    static let shared = Accounts()
    private init() {}
    @Published private(set) var profile: AccountProfile?
    @Published private(set) var checked = false
    @Published private(set) var working = false
    @Published private(set) var progress = ""
    @Published private(set) var problem = ""
    @Published private(set) var revision = 0
    private var generation = 0
    private var downloads = 0
    @Published private(set) var downloading = false
    var connected: Bool { profile != nil }
    var disconnectLegacy: Bool { profile?.legacy ?? (AccountProfile.route == .legacy) }

    func refresh() async {
        guard !working else { return }
        generation += 1
        let ticket = generation
        do {
            let result = try await Task.detached(priority: .utility) { try AccountProfile.inspect() }.value
            guard ticket == generation else { return }
            let old = profile
            profile = result
            if !checked || old?.shelf?.dir != result?.shelf?.dir ||
                old?.shelf?.snapshot.updated != result?.shelf?.snapshot.updated ||
                (old == nil) != (result == nil) { revision += 1 }
            if !checked { problem = "" }
            checked = true
        } catch {
            guard ticket == generation else { return }
            checked = false
            problem = "계정 정보를 불러오지 못했어요. 키체인 접근 권한을 확인한 뒤 다시 시도해 주세요."
        }
    }

    private func begin(_ text: String) {
        generation += 1
        working = true
        problem = ""
        progress = text
    }

    private func finish() {
        working = false
        progress = ""
    }

    func login() async {
        guard !working, checked, !connected else { return }
        begin("삼성 계정에 연결하고 있어요.")
        do {
            try await NotesService.signIn { self.progress = $0 }
            UserDefaults.standard.set("integrated", forKey: AccountRoute.preference)
            finish()
            await refresh()
            if connected { await sync() }
        } catch {
            finish()
            switch error {
            case NotesCloudError.cancelled: problem = "로그인을 취소했어요."
            case NotesCloudError.keychain: problem = "키체인에 연결을 저장할 수 없어요. 접근 권한을 확인해 주세요."
            default: problem = "로그인을 마치지 못했어요. 인터넷 연결과 삼성 계정을 확인하고 다시 시도해 주세요."
            }
        }
    }

    func disconnect() {
        guard (connected || (!checked && !problem.isEmpty)), !working, !downloading else { return }
        begin("연결을 해제하고 있어요.")
        defer { finish() }
        do {
            // Do not destroy a connection shared with an older standalone app.
            if !disconnectLegacy { try NotesService.signOut() }
            UserDefaults.standard.set("disconnected", forKey: AccountRoute.preference)
            UserDefaults.standard.removeObject(forKey: "lastOpened")
            self.profile = nil
            checked = true
            revision += 1
        } catch {
            problem = "로그아웃할 수 없어요. 키체인 접근 권한을 확인해 주세요."
        }
    }

    func sync() async {
        guard let profile, !working else { return }
        begin("삼성 클라우드 동기화 중…")
        do {
            if let directory = profile.directory {
                try await NotesService.sync(directory) { done, total in
                    await MainActor.run { self.progress = "필기 동기화 중 · \(done) / \(total)" }
                }
            } else {
                _ = try await Task.detached(priority: .utility) { try process(connection, ["--cli","sync"]) }.value
            }
        } catch NotesCloudError.incomplete(let count) {
            problem = "필기 \(count)개를 받지 못했어요. 잠시 후 다시 동기화해 주세요."
        } catch {
            problem = "동기화하지 못했어요. 인터넷 연결과 로그인 상태를 확인해 주세요."
        }
        finish()
        await refresh()
    }

    func preview(_ shelf: Shelf, _ note: Note) -> Task<Preview,Error> {
        let directory = profile?.directory
        downloads += 1
        downloading = true
        let job = Task.detached(priority: .userInitiated) { () throws -> Preview in
            guard let directory else { return try loadNote(shelf, note) }
            guard shelf.dir == directory else { throw NotesCloudError.changed }
            let root = try xmlRoot(shelf.xml(note))
            let ids = references(root).filter { !fm.fileExists(atPath: shelf.asset($0, note.commit).path) }
            try Task.checkCancellation()
            if !ids.isEmpty {
                try? await NotesService.fetch(directory, id: note.id, revision: note.commit, missing: ids)
            }
            try Task.checkCancellation()
            return try compose(root, asset: { shelf.asset($0, note.commit) })
        }
        Task {
            _ = await job.result
            downloads -= 1
            downloading = downloads > 0
        }
        return job
    }
}
