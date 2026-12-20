import Foundation
import Darwin

/// The caller verifies the signed manifest and the DMG digest before staging.
/// Keep the staged URL until launch succeeds. After the exchange it holds the old app.
enum UpdateInstall {
    private static let appName = "Samsung Notes for Mac Unofficial.app"
    private static let executable = "SamsungNotesForMacUnofficial"
    private static let prefix = ".samsung-notes-update-"
    private static let files = FileManager.default

    private struct Failure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    private static func run(_ tool: String, _ arguments: [String], _ errorMessage: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw Failure(errorMessage) }
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            throw Failure(errorMessage)
        }
    }

    private static func isType(_ url: URL, _ type: FileAttributeType) -> Bool {
        guard url.isFileURL, let attributes = try? files.attributesOfItem(atPath: url.path) else { return false }
        return attributes[.type] as? FileAttributeType == type
    }

    // These releases are self-contained. Never follow symlinks or special files
    // from a disk image, even when a link appears to stay inside its bundle.
    private static func checkTree(_ app: URL) throws {
        let rejected = Failure("업데이트 파일에 지원하지 않는 경로나 링크가 있어요.")
        var complete = true
        guard isType(app, .typeDirectory),
              let items = files.enumerator(at: app, includingPropertiesForKeys: [.fileResourceTypeKey],
                   options: [], errorHandler: { _,_ in complete = false; return false }) else { throw rejected }
        for case let file as URL in items {
            let type = try? file.resourceValues(forKeys: [.fileResourceTypeKey]).fileResourceType
            guard type == .regular || type == .directory else { throw rejected }
        }
        guard complete else { throw rejected }
    }

    private static func validate(_ app: URL, version: String? = nil) throws {
        try checkTree(app)
        let info = app.appendingPathComponent("Contents/Info.plist")
        let bin = app.appendingPathComponent("Contents/MacOS/" + executable)
        // Bundle(url:) can return cached metadata for the pre-swap app.
        guard let bytes = try? Data(contentsOf: info),
              let plist = (try? PropertyListSerialization.propertyList(from: bytes, format: nil)) as? [String:Any],
              plist["CFBundleIdentifier"] as? String == "local.tabnotes.reader",
              plist["CFBundleExecutable"] as? String == executable,
              plist["CFBundlePackageType"] as? String == "APPL",
              let actual = plist["CFBundleShortVersionString"] as? String, !actual.isEmpty,
              version == nil || version == actual,
              isType(bin, .typeRegular), files.isExecutableFile(atPath: bin.path) else {
            throw Failure("앱 종류나 버전이 예상과 달라서 업데이트를 중단했어요.")
        }
        if let minimum = plist["LSMinimumSystemVersion"] as? String {
            let os = ProcessInfo.processInfo.operatingSystemVersion
            let installed = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
            if installed.compare(minimum, options: .numeric) == .orderedAscending {
                throw Failure("이 버전은 macOS \(minimum) 이상에서 사용할 수 있어요.")
            }
        }
        try run("/usr/bin/codesign", ["--verify", "--strict", "--deep", app.path],
                "앱의 코드 서명을 확인하지 못했어요.")
    }

    static func stage(dmg: URL, version: String, current: URL) throws -> URL {
        guard isType(dmg, .typeRegular) else { throw Failure("설치용 디스크 이미지를 찾을 수 없어요.") }
        try validate(current)
        let parent = current.deletingLastPathComponent().resolvingSymlinksInPath()
        let staging = parent.appendingPathComponent(prefix + UUID().uuidString, isDirectory: true)
        do {
            try files.createDirectory(at: staging, withIntermediateDirectories: false,
                                      attributes: [.posixPermissions: 0o700])
        } catch {
            throw Failure("앱 폴더에 쓸 수 없어요. 디스크 이미지에서 실행 중이라면 먼저 응용 프로그램 폴더에 복사해 주세요.")
        }
        var ready = false
        defer { if !ready { try? files.removeItem(at: staging) } }
        let destination = staging.appendingPathComponent(appName, isDirectory: true)
        let mount = files.temporaryDirectory.appendingPathComponent(prefix + UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: mount, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        // Never recursively delete the mount point, even if detach fails.
        defer { _ = rmdir(mount.path) }
        try run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-noautoopen",
                  "-quiet", "-mountpoint", mount.path, dmg.path], "업데이트 디스크 이미지를 열 수 없어요.")
        defer {
            try? run("/usr/bin/hdiutil", ["detach", "-quiet", mount.path], "디스크 이미지를 꺼내지 못했어요.")
        }
        let source = mount.appendingPathComponent(appName, isDirectory: true)
        try validate(source, version: version)
        try run("/usr/bin/ditto", [source.path, destination.path], "업데이트를 복사하지 못했어요. 남은 디스크 공간을 확인해 주세요.")
        try validate(destination, version: version)
        ready = true
        return destination
    }

    private static func exchange(staged: URL, current: URL) throws {
        let directory = staged.deletingLastPathComponent()
        let name = directory.lastPathComponent
        guard name.hasPrefix(prefix), UUID(uuidString: String(name.dropFirst(prefix.count))) != nil,
              staged.lastPathComponent == appName, isType(directory, .typeDirectory),
              isType(current, .typeDirectory), isType(staged, .typeDirectory),
              directory.deletingLastPathComponent().resolvingSymlinksInPath().path ==
                current.deletingLastPathComponent().resolvingSymlinksInPath().path else {
            throw Failure("업데이트를 준비한 폴더가 올바르지 않아요.")
        }
        // One same-volume atomic exchange. On failure both paths remain intact.
        guard renamex_np(staged.path, current.path, UInt32(RENAME_SWAP)) == 0 else {
            throw Failure("앱을 교체할 수 없어요. 설치 위치와 쓰기 권한을 확인해 주세요.")
        }
    }

    static func replace(staged: URL, current: URL) throws {
        try validate(staged)
        try exchange(staged: staged, current: current)
    }

    static func rollback(staged: URL, current: URL) throws {
        try validate(staged)
        try exchange(staged: staged, current: current)
    }
}
