import AVFoundation
import CallKit
@preconcurrency import WebRTC

@MainActor protocol PhoneSession: AnyObject {
    var onEnd: ((String?) -> Void)? { get set }
    var onMute: ((Bool) -> Void)? { get set }
    func activate() async throws
    func connected()
    func requestMute(_ value: Bool)
    func finish(failed: Bool)
    var releasingAudio: Bool { get }
    var audioInterrupted: Bool { get }
}

// Each outgoing call owns one provider and UUID. Late callbacks never cross attempts.
@MainActor final class SystemPhone: NSObject, PhoneSession, @preconcurrency CXProviderDelegate {
    private let provider: CXProvider
    private let controller = CXCallController(queue: .main)
    private let id = UUID()
    private var providerReady = false
    private var registered = false
    private var activated: AVAudioSession?
    private var ended = false
    private var systemEnded = false
    private(set) var audioInterrupted = false
    private var invalidated = false
    var releasingAudio: Bool { ended && !invalidated && (activated != nil || !systemEnded) }
    private var startError: VoiceFailure?
    var onEnd: ((String?) -> Void)?
    var onMute: ((Bool) -> Void)?

    override init() {
        let config = CXProviderConfiguration()
        config.supportedHandleTypes = [.generic]
        config.maximumCallGroups = 1
        config.maximumCallsPerCallGroup = 1
        config.supportsVideo = false
        config.includesCallsInRecents = false
        provider = CXProvider(configuration: config)
        super.init()
        provider.setDelegate(self, queue: .main)
    }

    func activate() async throws {
        let deadline = ContinuousClock.now + .seconds(15)
        var submitted = false
        while activated == nil || !registered {
            if ended { throw CancellationError() }
            if let startError { throw startError }
            if ContinuousClock.now >= deadline {
                throw VoiceFailure(tr("iOS가 통화 오디오를 시작하지 못했습니다. 잠금을 풀고 다시 시도하세요."))
            }
            if providerReady && !submitted {
                submitted = true
                submit()
            }
            try await Task.sleep(for: .milliseconds(40))
        }
    }

    // Keep the activation deadline running while iOS processes the request.
    private func submit() {
        let action = CXStartCallAction(call: id, handle: CXHandle(type: .generic, value: "Dot"))
        controller.request(CXTransaction(action: action)) { [weak self] error in
            if let code = (error as NSError?)?.code {
                Task { @MainActor in self?.startError = VoiceFailure(tr("iOS에서 발신 요청을 거절했습니다. (CallKit %@)", code)) }
            }
        }
    }

    func connected() {
        guard !ended else { return }
        provider.reportOutgoingCall(with: id, connectedAt: Date())
    }

    func requestMute(_ value: Bool) {
        guard !ended else { return }
        let action = CXSetMutedCallAction(call: id, muted: value)
        controller.request(CXTransaction(action: action)) { [weak self] error in
            if error != nil {
                Task { @MainActor in
                    guard let self, !self.ended else { return }
                    self.onEnd?(tr("음소거 상태를 확인할 수 없어 통화를 종료했습니다."))
                }
            }
        }
    }

    func finish(failed: Bool) {
        guard !ended else { return }
        ended = true
        onEnd = nil
        onMute = nil
        if !registered || failed {
            if registered && !systemEnded { provider.reportCall(with: id, endedAt: Date(), reason: .failed) }
            invalidate()
            return
        }
        if !systemEnded {
            controller.request(CXTransaction(action: CXEndCallAction(call: id))) { [weak self] error in
                if error != nil { Task { @MainActor in self?.invalidate() } }
            }
        } else if activated == nil {
            invalidate()
            return
        }
        // Keep the delegate alive for didDeactivate. Bound the wait if iOS omits the callback.
        Task {
            try? await Task.sleep(for: .seconds(2))
            invalidate()
        }
    }

    private func invalidate() {
        guard !invalidated else { return }
        invalidated = true
        if let session = activated {
            RTCAudioSession.sharedInstance().audioSessionDidDeactivate(session)
            activated = nil
        }
        provider.invalidate()
    }

    func providerDidBegin(_ provider: CXProvider) { providerReady = true }

    func providerDidReset(_ provider: CXProvider) {
        systemEnded = true
        if !ended { onEnd?(tr("iOS 통화 서비스가 초기화됐습니다.")) }
        invalidate()
    }

    func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        guard action.callUUID == id, !ended else { action.fail(); return }
        do {
            // Only CallKit activates the session. WebRTC remains manually disabled until connected.
            let rtc = RTCAudioSession.sharedInstance()
            rtc.useManualAudio = true
            rtc.isAudioEnabled = false
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .voiceChat,
                                                            options: [.allowBluetoothHFP, .defaultToSpeaker])
            let update = CXCallUpdate()
            update.localizedCallerName = "Dot"
            update.supportsHolding = false
            update.supportsGrouping = false
            update.supportsUngrouping = false
            update.supportsDTMF = false
            provider.reportCall(with: id, updated: update)
            registered = true
            action.fulfill()
            provider.reportOutgoingCall(with: id, startedConnectingAt: Date())
        } catch {
            startError = VoiceFailure(tr("통화 오디오 설정에 실패했습니다."))
            action.fail()
        }
    }

    func provider(_ provider: CXProvider, didActivate session: AVAudioSession) {
        guard !ended, activated == nil else { return }
        activated = session
        RTCAudioSession.sharedInstance().audioSessionDidActivate(session)
    }

    func provider(_ provider: CXProvider, didDeactivate session: AVAudioSession) {
        if let active = activated {
            activated = nil
            RTCAudioSession.sharedInstance().audioSessionDidDeactivate(active)
        }
        if !ended {
            audioInterrupted = true
            onEnd?(tr("시스템에서 통화 오디오를 중단했습니다."))
        }
        else if systemEnded { invalidate() }
    }

    func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        guard action.callUUID == id else { action.fail(); return }
        systemEnded = true
        action.fulfill()
        if !ended { onEnd?(nil) }
        if activated == nil { invalidate() }
    }

    func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        guard action.callUUID == id, !ended, let onMute else { action.fail(); return }
        onMute(action.isMuted)
        action.fulfill()
    }

    func provider(_ provider: CXProvider, timedOutPerforming action: CXAction) {
        if !ended { onEnd?(tr("iOS 통화 제어 시간이 초과됐습니다.")) }
    }
}
