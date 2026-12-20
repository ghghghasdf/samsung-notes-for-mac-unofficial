import Foundation
import Security

/// A user can optionally connect a read-only token for this repository.
/// The ordinary public update path never accesses the Keychain.
enum UpdateAccount {
    private static let query:[String:Any] = [
        kSecClass as String:kSecClassGenericPassword,
        kSecAttrService as String:"local.tabnotes.reader.github-updates",
        kSecAttrAccount as String:"ghghghasdf/samsung-notes-for-mac-unofficial"
    ]
    static func load() -> String? {
        var q=query
        q[kSecReturnData as String]=true
        var result:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result)==errSecSuccess,let data=result as? Data else{return nil}
        return String(data:data,encoding:.utf8)
    }
    static func save(_ token:String) throws {
        let values:[String:Any]=[kSecValueData as String:Data(token.utf8),
                                 kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var code=SecItemUpdate(query as CFDictionary,values as CFDictionary)
        if code==errSecItemNotFound {
            code=SecItemAdd(query.merging(values){_,new in new} as CFDictionary,nil)
        }
        guard code==errSecSuccess else{throw UpdateError.storage}
    }
    static func forget() throws {
        let code=SecItemDelete(query as CFDictionary)
        guard code==errSecSuccess || code==errSecItemNotFound else{throw UpdateError.storage}
    }
}

private final class GitHubRedirects:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,
                    willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
        guard request.url?.scheme=="https",request.url?.host=="api.github.com" else {
            completionHandler(nil);return
        }
        completionHandler(request)
    }
}

enum UpdateSource {
    enum Mode:String {
        case anonymous="GitHub"
        case git="Mac의 GitHub 연결"
        case keychain="GitHub 키체인 연결"
    }
    static let repository="ghghghasdf/samsung-notes-for-mac-unofficial"
    static let site=URL(string:"https://github.com/"+repository)!
    private static let session:URLSession = {
        let config=URLSessionConfiguration.ephemeral
        config.urlCredentialStorage=nil
        config.httpCookieStorage=nil
        config.urlCache=nil
        config.timeoutIntervalForRequest=30
        config.timeoutIntervalForResource=180
        return URLSession(configuration:config,delegate:GitHubRedirects(),delegateQueue:nil)
    }()
    static func connect(_ input:String) async throws {
        let value=input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard value.hasPrefix("github_pat_"),value.count<512,
              value.allSatisfy({$0.isLetter || $0.isNumber || $0=="_"}) else{throw UpdateError.inaccessible}
        let response=try await api("update.json",token:value,limit:65536)
        _=try ReleaseInfo.verified(response)
        try UpdateAccount.save(value)
    }

    private static func api(_ file:String,token:String?,limit:Int) async throws -> Data {
        let url=URL(string:"https://api.github.com/repos/"+repository+"/contents/"+file+"?ref=downloads")!
        var request=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData)
        request.setValue("application/vnd.github.raw+json",forHTTPHeaderField:"Accept")
        request.setValue("SamsungNotesForMacUnofficial",forHTTPHeaderField:"User-Agent")
        if let token {request.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")}
        let (local,response)=try await session.download(for:request)
        defer{try? FileManager.default.removeItem(at:local)}
        guard let http=response as? HTTPURLResponse else{throw UpdateError.service}
        if [401,403,404].contains(http.statusCode){throw UpdateError.inaccessible}
        guard http.statusCode==200 else{throw UpdateError.service}
        guard let n=try local.resourceValues(forKeys:[.fileSizeKey]).fileSize,n<=limit else{throw UpdateError.damaged}
        return try Data(contentsOf:local)
    }

    // Private fallback for Macs where Git is already connected. Git handles
    // authorization. A blobless, no-checkout clone fetches only the file needed.
    private static func viaGit(_ file:String,limit:Int) throws -> Data {
        let fm=FileManager.default
        let scratch=fm.temporaryDirectory.appendingPathComponent("NotesFeed-"+UUID().uuidString)
        try fm.createDirectory(at:scratch,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer{try? fm.removeItem(at:scratch)}
        func run(_ tool:String,_ args:[String]) throws -> Data {
            let p=Process(),pipe=Pipe()
            p.executableURL=URL(fileURLWithPath:tool)
            p.arguments=args
            p.currentDirectoryURL=scratch
            p.standardOutput=pipe
            p.standardInput=FileHandle.nullDevice
            p.standardError=FileHandle.nullDevice
            p.environment=["HOME":fm.homeDirectoryForCurrentUser.path,"PATH":"/usr/bin:/bin:/usr/sbin:/sbin",
                           "GIT_TERMINAL_PROMPT":"0","GIT_ASKPASS":"/usr/bin/false","GIT_CONFIG_NOSYSTEM":"1",
                           "GIT_CONFIG_GLOBAL":"/dev/null","GIT_ALLOW_PROTOCOL":"https",
                           "GIT_HTTP_LOW_SPEED_LIMIT":"64","GIT_HTTP_LOW_SPEED_TIME":"30"]
            try p.run()
            let timeout=DispatchWorkItem{if p.isRunning {p.terminate()}}
            DispatchQueue.global().asyncAfter(deadline:.now()+120,execute:timeout)
            defer{timeout.cancel()}
            let buffer=pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            guard p.terminationStatus==0 else{throw UpdateError.inaccessible}
            guard buffer.count<=limit else{throw UpdateError.damaged}
            return buffer
        }
        // Avoid the command-line tools installation prompt on a clean Mac.
        _=try run("/usr/bin/xcode-select",["-p"])
        let flags=["-c","credential.interactive=false","-c","credential.helper=osxkeychain","-c","core.hooksPath=/dev/null"]
        _=try run("/usr/bin/git",flags+["clone","-q","--depth","1","--no-checkout","--filter=blob:none","--no-tags",
                                       "--single-branch","--branch","downloads",site.absoluteString+".git","channel"])
        return try run("/usr/bin/git",flags+["-C","channel","show","HEAD:"+file])
    }

    private static func read(_ file:String,limit:Int) async throws -> (Data,Mode) {
        do {return (try await api(file,token:nil,limit:limit),.anonymous)}
        catch UpdateError.inaccessible {
            if let token=UpdateAccount.load(),let data=try? await api(file,token:token,limit:limit) {return (data,.keychain)}
            let data=try await Task.detached(priority:.utility){try viaGit(file,limit:limit)}.value
            return (data,.git)
        }
    }
    static func latest() async throws -> (ReleaseInfo,Mode) {
        let (data,mode)=try await read("update.json",limit:65536)
        return (try ReleaseInfo.verified(data),mode)
    }
    static func download(_ info:ReleaseInfo) async throws -> Data {
        let (data,_)=try await read(info.file,limit:info.size)
        try info.verifyImage(data)
        return data
    }
}
