import WebKit
import Observation

struct PersonalDot: Equatable, Codable, Identifiable {
    let workspace, id, thread, name: String

    #if DEBUG && targetEnvironment(simulator)
    static var demo: Self { Self(workspace: "demo", id: "one", thread: "DEMO01", name: tr("루나")) }
    #endif
}

struct DotAnswer: Decodable {
    let id, answer: String
}

struct VoiceStopConflict: Error {}

struct VoiceFailure: Error, Equatable {
    let message: String
    init(_ message: String) { self.message = message }

    static func response(_ kind: String, _ status: Int?) -> Self {
        switch (kind, status) {
        case ("login", _), (_, 401): Self(tr("ChatGPT에 로그인한 후 다시 시도하세요."))
        case ("changed", _): Self(tr("계정이 바뀌었습니다. 내 Dot을 다시 불러오세요."))
        case (_, 403): Self(tr("접근이 거부됐습니다. ChatGPT 앱에서 Dot 이용 권한을 확인하세요. (403)"))
        case (_, 409): Self(tr("이미 진행 중인 통화가 있는지 ChatGPT에서 확인하세요. (409)"))
        case (_, 429): Self(tr("사용 한도 또는 요청 제한에 도달했습니다. 잠시 후 다시 시도하세요. (429)"))
        case ("http", let code?): Self(tr("ChatGPT가 요청을 거절했습니다. (HTTP %@)", code))
        case ("network", _): Self(tr("ChatGPT에 연결하지 못했습니다. 인터넷과 로그인 상태를 확인하세요."))
        case ("unknownCall", _): Self(tr("통화 생성 결과를 확인할 수 없습니다. 재시도 전에 ChatGPT에서 통화 상태를 확인하세요."))
        default: Self(tr("ChatGPT 응답 형식이 변경됐거나 지원되지 않습니다."))
        }
    }
}

@MainActor protocol DotSignaling {
    func create(_ dot: PersonalDot, offer: String) async throws -> DotAnswer
    func attach(_ dot: PersonalDot, id: String) async throws
    func stop(_ dot: PersonalDot, id: String) async throws
}

// A navigation is only a cue to try the existing authenticated, read-only
// Dot lookup. Never treat a redirect as proof of identity.
struct LoginReturn {
    private var visitingSignIn = false

    mutating func committed(_ url: URL) {
        if url.host != "chatgpt.com" || url.path.hasPrefix("/auth/") { visitingSignIn = true }
    }

    mutating func finished(_ url: URL) -> Bool {
        guard visitingSignIn, url.host == "chatgpt.com", url.scheme == "https",
              url.path == "/" || url.path.isEmpty else { return false }
        visitingSignIn = false
        return true
    }
}

@MainActor @Observable
final class DotBrowser: NSObject, WKNavigationDelegate, WKUIDelegate, DotSignaling {
    @ObservationIgnored private var loginReturn = LoginReturn()
    private(set) var signInReturnCount = 0
    var origin = ""
    var loading = false
    var locked = false
    private(set) var needsLogin = false
    private(set) var lostPage = false
    #if DEBUG && targetEnvironment(simulator)
    func previewLoginExpired(_ expired: Bool, lostPage: Bool = false) {
        guard web == nil else { return }
        self.lostPage = lostPage
        needsLogin = expired
    }
    #endif
    var issue: String?
    private(set) var web: WKWebView?
    private let world = WKContentWorld.world(name: "DotGlasses.voice")
    @ObservationIgnored private lazy var store = WKWebsiteDataStore(
        forIdentifier: UUID(uuidString: "8E0B2059-A948-4FE4-9A30-781CC970945F")!
    )

    func open() {
        loginReturn = LoginReturn()
        lostPage = false
        needsLogin = false
        issue = nil
        origin = ""
        if web == nil {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = store
            config.mediaTypesRequiringUserActionForPlayback = .all
            let view = WKWebView(frame: .zero, configuration: config)
            view.navigationDelegate = self
            view.uiDelegate = self
            web = view
        }
        loading = true
        web?.load(URLRequest(url: URL(string: "https://chatgpt.com/")!))
    }

    func discardPage() {
        web?.stopLoading()
        web?.navigationDelegate = nil
        web?.uiDelegate = nil
        web = nil
        lostPage = false
        locked = false
        needsLogin = false
        origin = ""
        issue = nil
        loading = false
    }

    func clear() async {
        discardPage()
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    static func supported(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
        return ["chatgpt.com", "openai.com", "accounts.google.com", "appleid.apple.com",
                "account.apple.com", "login.live.com", "login.microsoftonline.com"].contains(host)
            || host.hasSuffix(".openai.com") || host.hasSuffix(".chatgpt.com")
    }

    func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if action.targetFrame?.isMainFrame == false { return .allow }
        guard !locked, let url = action.request.url, Self.supported(url) else {
            if !locked { issue = tr("이 로그인 경로를 열 수 없습니다. 다른 로그인 방법을 선택하세요.") }
            return .cancel
        }
        if action.targetFrame == nil {
            view.load(action.request)
            return .cancel
        }
        loading = true
        origin = ""
        issue = nil
        return .allow
    }

    func webView(_ view: WKWebView, didCommit navigation: WKNavigation!) {
        guard view === web else { return }
        origin = view.url?.host ?? ""
        if let url = view.url, Self.supported(url) { loginReturn.committed(url) }
    }

    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
        guard view === web else { return }
        loading = false
        if let url = view.url, Self.supported(url), loginReturn.finished(url) {
            signInReturnCount += 1
        }
    }

    func webView(_ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        loading = false
        origin = ""
        issue = tr("인터넷 연결을 확인하고 다시 시도하세요.")
    }

    func webView(_ view: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        webView(view, didFailProvisionalNavigation: navigation, withError: error)
    }

    func webViewWebContentProcessDidTerminate(_ view: WKWebView) {
        guard web === view else { return }
        // A discarded renderer can be recovered with the existing website data.
        // Authentication failures and explicit sign-out must never trigger this path.
        lostPage = locked && !needsLogin
        needsLogin = true
        loading = false
        origin = ""
        issue = tr("ChatGPT 페이지를 다시 열어주세요.")
    }

    func webView(_ view: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision { .deny }

    private func perform(_ action: String, dot: PersonalDot? = nil, offer: String = "", id: String = "") async throws -> Data {
        guard let web, web.url?.host == "chatgpt.com", web.url?.scheme == "https" else {
            needsLogin = true
            throw VoiceFailure.response("login", nil)
        }
        guard let file = Bundle.main.url(forResource: "Signal", withExtension: "js"),
              let source = try? String(contentsOf: file, encoding: .utf8) else {
            throw VoiceFailure(tr("통화 모듈을 불러올 수 없습니다."))
        }
        let arguments: [String: Any] = [
            "action": action, "callID": id, "offer": offer,
            "target": ["workspace": dot?.workspace ?? "", "id": dot?.id ?? "", "thread": dot?.thread ?? ""]
        ]
        guard let value = try? await web.callAsyncJavaScript(source, arguments: arguments, in: nil, contentWorld: world),
              let result = value as? [String: Any] else {
            throw VoiceFailure.response(action == "create" ? "unknownCall" : "network", nil)
        }
        if let error = result["error"] as? String {
            if error == "login" || error == "changed" || result["status"] as? Int == 401 { needsLogin = true }
            if action == "stop", error == "stopConflict", result["status"] as? Int == 409 {
                throw VoiceStopConflict()
            }
            throw VoiceFailure.response(error, result["status"] as? Int)
        }
        return try JSONSerialization.data(withJSONObject: result)
    }

    func list() async throws -> [PersonalDot] {
        struct ListResult: Decodable { let dots: [PersonalDot] }
        guard let page = web, origin == "chatgpt.com", !loading else {
            throw VoiceFailure.response("login", nil)
        }
        let data = try await perform("list")
        let dots = try JSONDecoder().decode(ListResult.self, from: data).dots
        guard !dots.isEmpty else { throw VoiceFailure(tr("이 계정에 연결할 Dot이 없습니다. ChatGPT에서 개인 워크스페이스와 Dot 설정을 확인하세요.")) }
        // A failed early lookup can set needsLogin while the user is still signing in.
        // Only clear it after the same live page returns a usable Dot list.
        guard web === page, page.url?.host == "chatgpt.com", origin == "chatgpt.com", !loading else {
            throw VoiceFailure.response("login", nil)
        }
        needsLogin = false
        return dots
    }

    func create(_ dot: PersonalDot, offer: String) async throws -> DotAnswer {
        let data = try await perform("create", dot: dot, offer: offer)
        return try JSONDecoder().decode(DotAnswer.self, from: data)
    }

    func attach(_ dot: PersonalDot, id: String) async throws { _ = try await perform("attach", dot: dot, id: id) }
    func stop(_ dot: PersonalDot, id: String) async throws { _ = try await perform("stop", dot: dot, id: id) }
}

extension DotBrowser: VisualTransport {
    private static let visualScript = Bundle.main.url(forResource: "Visual", withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    private func visual<T: Decodable>(_ action: String, _ dot: PersonalDot, _ id: UUID,
                                      _ payload: [String: String], expires: Date? = nil) async throws -> T {
        guard let web, web.url?.host == "chatgpt.com", web.url?.scheme == "https", locked else {
            needsLogin = true
            throw VoiceFailure.response("login", nil)
        }
        guard let script = Self.visualScript else { throw VoiceFailure(tr("사진 전송 모듈이 없습니다.")) }
        var payload = payload
        if let expires { payload["expires"] = String(expires.timeIntervalSince1970 * 1000) }
        let args: [String: Any] = [
            "action": action, "operation": id.uuidString.lowercased(), "payload": payload,
            "target": ["workspace": dot.workspace, "id": dot.id, "thread": dot.thread]
        ]
        try Task.checkCancellation()
        guard let value = try? await web.callAsyncJavaScript(script, arguments: args, in: nil, contentWorld: world),
              let result = value as? [String: Any] else {
            if action == "post" { throw UnknownPhotoReceipt() }
            throw VoiceFailure.response("network", nil)
        }
        if let error = result["error"] as? String {
            if error == "login" || error == "changed" || result["status"] as? Int == 401 { needsLogin = true }
            if error == "uncertain" { throw UnknownPhotoReceipt() }
            if error == "expired" { throw VoiceFailure(tr("전송 시간이 지났어요. 잠금을 풀고 다시 요청하세요.")) }
            if error == "changed" { throw VoiceFailure(tr("계정이나 Dot 대화가 달라져 중단했습니다. 다시 연결하세요.")) }
            throw VoiceFailure.response(error, result["status"] as? Int)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: result),
              let decoded = try? JSONDecoder().decode(T.self, from: data) else {
            if action == "post" { throw UnknownPhotoReceipt() }
            throw VoiceFailure.response("format", nil)
        }
        return decoded
    }

    func primePhotoLookup(_ dot: PersonalDot, id: UUID, expires: Date) {
        guard locked, let web, web.url?.host == "chatgpt.com", web.url?.scheme == "https" else { return }
        // Read-only, best effort. The actual upload still checks the current account.
        web.callAsyncJavaScript("""
            if (location.origin === "https://chatgpt.com" && window === window.top)
                globalThis.dotPhotoCall?.prime(target, operation, expires);
            """, arguments: ["operation": id.uuidString.lowercased(),
                              "target": ["workspace": dot.workspace, "id": dot.id, "thread": dot.thread],
                              "expires": expires.timeIntervalSince1970 * 1000],
            in: nil, in: world, completionHandler: nil)
    }

    func upload(_ jpeg: Data, to dot: PersonalDot, id: UUID, expires: Date?) async throws -> RoomPhoto {
        let payload = ["image": jpeg.base64EncodedString(), "measure": "1"]
        return try await visual("upload", dot, id, payload, expires: expires)
    }

    func submit(_ photo: RoomPhoto, question: String, to dot: PersonalDot, id: UUID, expires: Date?) async throws -> PhotoReceipt {
        try await visual("post", dot, id, ["room": photo.room, "file": photo.file, "question": question, "measure": "1"], expires: expires)
    }

    func reply(after receipt: PhotoReceipt, from dot: PersonalDot, id: UUID) async throws -> PhotoReply {
        try await visual("reply", dot, id, ["room": receipt.room, "message": receipt.id])
    }

    func cancelPhoto(_ id: UUID) {
        // CallKit hang-up and cancellation may arrive while a fetch is in progress.
        guard let web else { return }
        web.callAsyncJavaScript("""
            globalThis.dotPhotoCall?.cancel(operation);
            globalThis.dotVisualRequests?.get(operation)?.abort();
            const staged = globalThis.dotVisualRooms?.get(operation);
            if (staged) { clearTimeout(staged.timer); globalThis.dotVisualRooms.delete(operation); }
            """,
                                arguments: ["operation": id.uuidString.lowercased()], in: nil,
                                in: world, completionHandler: nil)
    }
}
