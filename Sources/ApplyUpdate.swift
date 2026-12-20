import AppKit
import Darwin

enum ApplyUpdate {
    static func prepare(_ release:ReleaseInfo, current:URL, local:String) async throws -> URL {
        guard ReleaseInfo.newer(release.version,than:local) else{throw UpdateError.invalid}
        let fm=FileManager.default
        guard fm.isWritableFile(atPath:current.deletingLastPathComponent().path),
              !current.path.contains("/AppTranslocation/") else{throw UpdateError.denied}
        let data=try await UpdateSource.download(release)
        let dir=fm.temporaryDirectory.appendingPathComponent("NotesInstall-"+UUID().uuidString)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer{try? fm.removeItem(at:dir)}
        let image=dir.appendingPathComponent(release.file)
        try data.write(to:image,options:.withoutOverwriting)
        return try UpdateInstall.stage(dmg:image,version:release.version,current:current)
    }

    // Keep the old application live and on disk until Launch Services confirms
    // the new process has actually started. Exchange both directories on failure.
    @MainActor static func exchangeAndLaunch(_ staged:URL,current:URL,activate:Bool=true) async throws -> NSRunningApplication {
        let folder=staged.deletingLastPathComponent()
        let prefix=".samsung-notes-update-"
        guard folder.lastPathComponent.hasPrefix(prefix),
              UUID(uuidString:String(folder.lastPathComponent.dropFirst(prefix.count))) != nil,
              folder.deletingLastPathComponent().resolvingSymlinksInPath().path == current.deletingLastPathComponent().resolvingSymlinksInPath().path,
              staged.lastPathComponent=="Samsung Notes for Mac Unofficial.app" else{throw UpdateError.invalid}
        let lock=current.appendingPathComponent("Contents/Info.plist")
        let fd=open(lock.path,O_RDONLY|O_CLOEXEC)
        guard fd>=0 else{throw UpdateError.denied}
        defer{close(fd)}
        guard flock(fd,LOCK_EX|LOCK_NB)==0 else{throw UpdateError.busy}
        var exchanged=false
        defer{ if !exchanged {try? FileManager.default.removeItem(at:staged.deletingLastPathComponent())} }
        try UpdateInstall.replace(staged:staged,current:current)
        exchanged=true
        var candidate:NSRunningApplication?
        do {
            let cfg=NSWorkspace.OpenConfiguration()
            cfg.createsNewApplicationInstance=true
            cfg.activates=activate
            let app=try await NSWorkspace.shared.openApplication(at:current,configuration:cfg)
            guard app.processIdentifier != getpid(),app.bundleIdentifier=="local.tabnotes.reader",
                  app.bundleURL?.resolvingSymlinksInPath().path==current.path else{throw UpdateError.restart}
            candidate=app
            for _ in 0..<100 {
                if app.isFinishedLaunching || app.isTerminated {break}
                try await Task.sleep(nanoseconds:150_000_000)
            }
            try await Task.sleep(nanoseconds:700_000_000)
            guard app.isFinishedLaunching && !app.isTerminated else{throw UpdateError.restart}
            try? FileManager.default.removeItem(at:staged.deletingLastPathComponent())
            return app
        } catch {
            if let app=candidate,!app.isTerminated {_=app.terminate()}
            try UpdateInstall.rollback(staged:staged,current:current)
            exchanged=false
            throw UpdateError.restart
        }
    }
}
