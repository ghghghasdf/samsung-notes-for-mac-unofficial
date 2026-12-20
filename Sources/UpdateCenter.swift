import AppKit
import SwiftUI
import UserNotifications

@MainActor final class UpdateCenter:NSObject,ObservableObject,UNUserNotificationCenterDelegate {
    static let shared=UpdateCenter()
    let current=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""
    private var window:NSWindow?
    private var timer:Timer?
    private var showAfterCheck=false
    private var pending=false
    private let defaults=UserDefaults.standard
    private let notices=UNUserNotificationCenter.current()
    @Published var checking=false
    @Published var installing=false
    @Published var settings=false
    @Published var status="새 버전이 있는지 확인해 보세요."
    @Published var source=""
    @Published var token=""
    @Published var automatic=UserDefaults.standard.object(forKey:"updates.auto") as? Bool ?? true {
        didSet {defaults.set(automatic,forKey:"updates.auto")}
    }
    @Published private(set) var available:ReleaseInfo?
    @Published var notificationStatus="알림 허용…"
    @Published var notificationDenied=false
    var busy:Bool {checking || installing}

    func start(){
        guard timer==nil else{return}
        notices.delegate=self
        NotificationCenter.default.addObserver(self,selector:#selector(onActive),
            name:NSApplication.didBecomeActiveNotification,object:nil)
        timer=Timer.scheduledTimer(withTimeInterval:1800,repeats:true){_ in
            Task{@MainActor in UpdateCenter.shared.due()}
        }
        Task {
            try? await Task.sleep(nanoseconds:3_000_000_000)
            if automatic && !busy { check(manual:false) }
        }
    }

    func due(){
        let last=defaults.object(forKey:"updates.attempt") as? Date ?? .distantPast
        if automatic && !busy && (Date().timeIntervalSince(last)>=86400 || last>Date()) {check(manual:false)}
    }
    @objc private func onActive(){
        if pending {pending=false;present()}
    }
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,didReceive response:UNNotificationResponse,
                                             withCompletionHandler completionHandler:@escaping ()->Void) {
        Task { @MainActor in
            if self.available != nil {self.present()} else {self.check(manual:true)}
        }
        completionHandler()
    }

    private func present(options:Bool=false) {
        settings=options
        if window==nil {
            let w=NSWindow(contentRect:NSRect(x:0,y:0,width:456,height:350),
                           styleMask:[.titled,.closable],backing:.buffered,defer:false)
            w.title="소프트웨어 업데이트"
            w.isReleasedWhenClosed=false
            w.contentView=NSHostingView(rootView:UpdatePanel(center:self))
            w.center()
            window=w
            NotificationCenter.default.addObserver(self,selector:#selector(dismissed),
                name:NSWindow.willCloseNotification,object:w)
        }
        pending=false
        notices.removeDeliveredNotifications(withIdentifiers:["notes-update"])
        window?.makeKeyAndOrderFront(nil)
    }
    @objc private func dismissed(){token="";showAfterCheck=false}
    func preferences(){
        if busy {present();return}
        if let d=defaults.object(forKey:"updates.success") as? Date {
            status="마지막 확인  "+d.formatted(date:.abbreviated,time:.shortened)
        }
        present(options:true)
        Task {await refreshPermissions()}
    }
    func close(){window?.close()}
    func skip(){
        if let next=available { defaults.set(next.version,forKey:"updates.skip") }
        available=nil
        close()
    }
    func later(){
        if let next=available {
            defaults.set(next.version,forKey:"updates.later")
            defaults.set(Date().addingTimeInterval(86400),forKey:"updates.remind")
        }
        close()
    }
    func check(manual:Bool) {
        if installing {if manual {present()};return}
        if manual {
            showAfterCheck=true; token="";present()
        }
        guard !checking else{return}
        status="GitHub에서 새 버전을 확인하고 있어요."
        checking=true;available=nil
        defaults.set(Date(),forKey:"updates.attempt")
        Task {
            defer {checking=false;showAfterCheck=false}
            do {
                let (next,via)=try await UpdateSource.latest()
                source=via.rawValue
                defaults.set(Date(),forKey:"updates.success")
                guard ReleaseInfo.newer(next.version,than:current) else {
                    status="최신 버전을 사용 중이에요.";return
                }
                let postponed=defaults.string(forKey:"updates.later")==next.version &&
                    (defaults.object(forKey:"updates.remind") as? Date ?? .distantPast)>Date()
                if !showAfterCheck && (!automatic || defaults.string(forKey:"updates.skip")==next.version || postponed) {
                    status="새 버전 알림을 보류했어요.";return
                }
                available=next
                status="업데이트하면 앱이 자동으로 다시 열립니다."
                if showAfterCheck || NSApp.isActive {present()}
                else {
                    pending=true
                    let prefs=await notices.notificationSettings()
                    if prefs.authorizationStatus == .authorized && pending {
                        let msg=UNMutableNotificationContent()
                        msg.title="새 버전 \(next.version)이 있어요"
                        msg.body="변경 사항을 확인하고 업데이트하세요."
                        try? await notices.add(UNNotificationRequest(identifier:"notes-update",content:msg,trigger:nil))
                    }
                }
            } catch {
                source=""
                status=(error as? UpdateError)?.localizedDescription ?? UpdateError.service.localizedDescription
            }
        }
    }

    func install(){
        guard !busy,let next=available else{return}
        installing=true
        status="설치 파일을 내려받아 서명과 무결성을 확인하고 있어요."
        let app=Bundle.main.bundleURL.resolvingSymlinksInPath()
        let local=current
        window?.standardWindowButton(.closeButton)?.isEnabled=false
        Task {
            defer {installing=false;window?.standardWindowButton(.closeButton)?.isEnabled=true}
            do {
                let staged=try await Task.detached(priority:.userInitiated){
                    try await ApplyUpdate.prepare(next,current:app,local:local)
                }.value
                status="앱을 교체하고 다시 여는 중이에요."
                _=try await ApplyUpdate.exchangeAndLaunch(staged,current:app)
                NSApp.terminate(nil)
            } catch {
                status=error.localizedDescription
            }
        }
    }
    func connect(){
        guard !busy else{return}
        let secret=token
        token="";checking=true;status="비공개 저장소에 연결하고 있어요."
        Task {
            do {
                try await UpdateSource.connect(secret)
                checking=false;check(manual:true)
            } catch {
                status="연결하지 못했어요. 저장소와 Contents 읽기 권한을 확인하세요."
                checking=false
            }
        }
    }
    func forget(){
        do {try UpdateAccount.forget();token="";source="";status="이 앱이 저장한 GitHub 토큰을 지웠어요."}
        catch {status=error.localizedDescription}
    }
    private func refreshPermissions() async {
        let prefs=await notices.notificationSettings()
        notificationDenied = prefs.authorizationStatus == .denied
        notificationStatus = notificationDenied ? "알림 설정 열기…" : (prefs.authorizationStatus == .authorized ? "알림 허용됨":"알림 허용…")
    }
    func permissions(){
        if notificationDenied {
            NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
            return
        }
        Task {
            _=try? await notices.requestAuthorization(options:[.alert,.sound])
            await refreshPermissions()
        }
    }
}

struct UpdatePanel:View {
    @ObservedObject var center:UpdateCenter
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:12){
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:50,height:50)
                VStack(alignment:.leading,spacing:4) {
                    Text("Samsung Notes for Mac Unofficial").font(.headline)
                    Text("현재 버전 \(center.current)" + (center.source.isEmpty ? "" : "  ·  \(center.source)"))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Divider()
            if center.settings {
                Toggle("시작할 때와 실행 중 하루 한 번 확인",isOn:$center.automatic)
                HStack {
                    Text("백그라운드에서 새 버전을 발견하면 알림")
                    Spacer()
                    Button(center.notificationStatus){center.permissions()}.disabled(center.notificationStatus=="알림 허용됨")
                }.font(.callout)
                Divider()
                Text("비공개 저장소 연결").font(.headline)
                Text("공개 배포본은 로그인 없이 받을 수 있어요. 비공개 저장소는 Mac에 연결된 Git 계정을 사용해요. 필요한 경우 이 저장소만 선택하고 Contents 읽기 권한을 준 토큰을 키체인에 저장하세요.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                SecureField("GitHub fine-grained token",text:$center.token)
                    .textFieldStyle(.roundedBorder).disabled(center.busy)
                HStack {
                    Link("토큰 만들기 ↗",destination:URL(string:"https://github.com/settings/personal-access-tokens/new?name=Samsung+Notes+for+Mac&contents=read")!)
                    Spacer()
                    Button("토큰 삭제"){center.forget()}.disabled(center.busy)
                    Button("연결"){center.connect()}.disabled(center.busy || center.token.isEmpty)
                }.controlSize(.small)
            } else if let next=center.available {
                Text("버전 \(next.version) 업데이트").font(.title3.bold())
                ScrollView {
                    Text(next.notes).frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled)
                }.frame(height:114)
            }
            HStack(alignment:.center,spacing:9) {
                if center.busy {ProgressView().controlSize(.small)}
                Text(center.status).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:0)
            HStack {
                if center.settings {
                    Button("업데이트 확인…"){center.check(manual:true)}
                    Spacer()
                    Button("완료"){center.close()}.keyboardShortcut(.defaultAction)
                } else if center.available != nil {
                    Button("이 버전 건너뛰기"){center.skip()}
                    Spacer()
                    Button("나중에"){center.later()}
                    Button("지금 업데이트"){center.install()}.buttonStyle(.borderedProminent)
                } else {
                    Button("업데이트 설정…"){center.preferences()}
                    Spacer()
                    Button("닫기"){center.close()}.keyboardShortcut(.cancelAction)
                }
            }.disabled(center.busy)
        }
        .padding(23)
        .frame(width:462,height:center.settings ? 465 : (center.available == nil ? 228:363))
    }
}

struct UpdateCommands:Commands {
    @ObservedObject var center=UpdateCenter.shared
    var body:some Commands {
        CommandGroup(after:.appInfo) {
            Button("업데이트 확인…"){ center.check(manual:true) }.disabled(center.installing)
            Button("업데이트 설정…"){ center.preferences() }.disabled(center.installing)
        }
    }
}
