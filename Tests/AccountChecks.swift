import Foundation
import NotesCloud

@main struct AccountChecks {
    @MainActor static func main() async throws {
        precondition(AccountRoute.select(saved: nil, hasLegacyCache: true) == .legacy)
        precondition(AccountRoute.select(saved: nil, hasLegacyCache: false) == .integrated)
        precondition(AccountRoute.select(saved: "integrated", hasLegacyCache: true) == .integrated)
        precondition(AccountRoute.select(saved: "disconnected", hasLegacyCache: true) == .disconnected)
        precondition(AccountRoute.mask("example@example.com") == "ex•••@example.com")
        precondition(AccountRoute.mask("1234567890").isEmpty)
        precondition(AccountRoute.mask(nil).isEmpty)
        // Route this process away from any real login on the test Mac.
        UserDefaults.standard.setVolatileDomain([AccountRoute.preference: "disconnected"],
                                               forName: UserDefaults.argumentDomain)
        let accounts = Accounts.shared
        await accounts.refresh()
        precondition(accounts.checked && !accounts.connected && accounts.problem.isEmpty)
        await accounts.sync()
        precondition(!accounts.working && !accounts.connected)
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let json = Data(#"{"version":1,"updated":1,"index":{"folders":[],"notes":[]}}"#.utf8)
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: json)
        let shelf = Shelf(dir: dir, snapshot: snapshot)
        let integrated = AccountProfile(name: "", directory: dir, shelf: shelf)
        precondition(!integrated.legacy && integrated.shelf?.dir == dir)
        let old = AccountProfile(name: "", directory: nil, shelf: shelf)
        precondition(old.legacy)
        let status = try JSONDecoder().decode(Connection.self, from: Data(#"{"account":null,"version":"1.2.0"}"#.utf8))
        precondition(status.connection == nil)
        try await NotesService.fetch(dir, id: "test", revision: "test", missing: [])
        print("Account routing, disconnection, privacy and cache checks passed")
    }
}
