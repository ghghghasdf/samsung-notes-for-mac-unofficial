import Foundation

/// Only expose the account label, session-scoped cache and read operations.
public struct NotesAccount: Sendable {
    public let label: String
    public let directory: URL
}

public enum NotesCloudError: Error {
    case cancelled, changed, keychain, incomplete(Int)
}

public enum NotesService {
    private static func cache(_ session: AccountSession) throws -> NoteCache {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/SamsungNotesForMacUnofficial/Cache")
        return try NoteCache(session: session, base: base)
    }

    public static func current() throws -> NotesAccount? {
        do {
            let session = try SessionStore.load()
            return try NotesAccount(label: session.account, directory: cache(session).root)
        } catch CredentialError.status(errSecItemNotFound) {
            return nil
        } catch is CredentialError { throw NotesCloudError.keychain }
    }

    @MainActor public static func signIn(progress: (String) -> Void) async throws {
        guard try current() == nil else { throw NotesCloudError.changed }
        do {
            let credentials = try await SamsungSignIn.shared.signIn { status in
                if status.hasPrefix("Complete") { progress("삼성 계정 인증 창에서 로그인을 마쳐 주세요.") }
                else if status.hasPrefix("Authorizing") { progress("이 Mac을 연결하고 있어요.") }
                else { progress("삼성 계정 인증을 준비하고 있어요.") }
            }
            progress("삼성노트 접근 권한을 확인하고 있어요.")
            let session = try await SamsungSignIn.shared.cloudSession(credentials)
            let client = CloudClient(account: session)
            _ = try await client.loadIndex()
            try Task.checkCancellation()
            try SessionStore.save(client.account)
        } catch {
            try? SamsungSignIn.shared.signOut()
            if error is CredentialError { throw NotesCloudError.keychain }
            if error.localizedDescription.contains("was cancelled") { throw NotesCloudError.cancelled }
            throw error
        }
    }

    @MainActor public static func signOut() throws {
        do { try SamsungSignIn.shared.signOut() }
        catch { throw NotesCloudError.keychain }
    }

    private static func open(_ directory: URL) throws -> (CloudClient, NoteCache) {
        let session = try SessionStore.load()
        let store = try cache(session)
        guard store.root == directory else { throw NotesCloudError.changed }
        return (CloudClient(account: session), store)
    }

    public static func sync(_ directory: URL, progress: @Sendable (Int, Int) async -> Void) async throws {
        let (client, store) = try open(directory)
        var index = try await client.loadIndex()
        var failures = 0
        let total = index.notes.count
        for i in index.notes.indices {
            try Task.checkCancellation()
            let record = index.notes[i]
            if i % 5 == 0 { await progress(i, total) }
            guard !record.locked, !record.encrypted, !record.trashed else { continue }
            do {
                let document: CloudDocument
                if let cached = store.document(record) {
                    document = cached
                } else {
                    document = try await client.download(record.id)
                    guard document.commit == record.commit else { throw NotesCloudError.changed }
                    try store.save(document, revision: record.commit)
                }
                let title = document.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let body = document.body.trimmingCharacters(in: .whitespacesAndNewlines)
                index.notes[i].title = title.isEmpty ? String((body.split(whereSeparator: \.isNewline).first ?? "").prefix(120)) : title
                index.notes[i].snippet = String(body.prefix(160))
                index.notes[i].resourceID = document.resource.attr("id")
            } catch { failures += 1 }
        }
        try Task.checkCancellation()
        try store.saveIndex(index)
        try store.prune(index.notes)
        await progress(total, total)
        if failures > 0 { throw NotesCloudError.incomplete(failures) }
    }

    public static func fetch(_ directory: URL, id: String, revision: String, missing: Set<String>) async throws {
        guard !missing.isEmpty else { return }
        let (client, store) = try open(directory)
        // Cache files intentionally exclude temporary signed download URLs.
        let document = try await client.download(id)
        guard document.commit == revision else { throw NotesCloudError.changed }
        var unresolved = missing
        for asset in document.assets where unresolved.contains(asset.id) {
            try Task.checkCancellation()
            do {
                let data = try await client.downloadAsset(asset)
                try Task.checkCancellation()
                try store.saveAsset(data, id: asset.id, revision: revision)
                unresolved.remove(asset.id)
            } catch { try Task.checkCancellation() }
        }
        if !unresolved.isEmpty { throw NotesCloudError.incomplete(unresolved.count) }
    }
}
