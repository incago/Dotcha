import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import XCTest
@preconcurrency import WebRTC
@testable import DotGlasses

@MainActor private final class TestMedia: VoiceMedia {
    var onOutputStart: ((ContinuousClock.Instant) -> Void)?
    var connected = false
    var levels = VoiceLevels()
    var samples = [Bool]()
    func sampleLevels(includeMicrophone: Bool, _ result: @escaping @MainActor @Sendable (VoiceLevels) -> Void) {
        samples.append(includeMicrophone)
        result(levels)
    }
    var failed = false
    var active = false
    var muted = false
    var closes = 0
    func offer() async throws -> String { "test" }
    func accept(_ sdp: String) async throws {
        guard sdp == "answer" else { throw VoiceFailure("Invalid") }
        connected = true
    }
    func startAudio(muted: Bool) { self.muted = muted; active = true }
    func mute(_ muted: Bool) { self.muted = muted }
    func close() { active = false; closes += 1 }
}

@MainActor private final class TestPhone: PhoneSession {
    var releasingAudio = false
    var audioInterrupted = false
    var onEnd: ((String?) -> Void)?
    var onMute: ((Bool) -> Void)?
    var startFailure = false
    var duringActivation: (() -> Void)?
    var events = [String]()
    var confirmMute = true
    func activate() async throws {
        events.append("activate")
        duringActivation?()
        if startFailure { throw VoiceFailure("CallKit") }
    }
    func connected() { events.append("connected") }
    func requestMute(_ value: Bool) {
        events.append(value ? "mute" : "unmute")
        if confirmMute { onMute?(value) }
    }
    func finish(failed: Bool) { events.append(failed ? "failed" : "end") }
}

@MainActor private final class TestSignal: DotSignaling, VisualTransport {
    func upload(_ jpeg: Data, to dot: PersonalDot, id: UUID, expires: Date?) async throws -> RoomPhoto {
        XCTFail("Remote activation must not upload a photo")
        throw CancellationError()
    }
    func submit(_ photo: RoomPhoto, question: String, to dot: PersonalDot, id: UUID, expires: Date?) async throws -> PhotoReceipt {
        throw CancellationError()
    }
    func reply(after receipt: PhotoReceipt, from dot: PersonalDot, id: UUID) async throws -> PhotoReply {
        throw CancellationError()
    }
    func cancelPhoto(_ id: UUID) {}
    var events: [String] = []
    var reply = "answer"
    var duringCreate: (() -> Void)?
    var duringAttach: (() -> Void)?
    var failStop = false
    var stopConflict = false
    var createConflict = false
    var nextID = "rtc_test"
    var duringStop: (@MainActor () async -> Void)?
    var failAttach = false
    func create(_ dot: PersonalDot, offer: String) async throws -> DotAnswer {
        events.append("create")
        duringCreate?()
        if createConflict { throw VoiceFailure.response("http", 409) }
        return DotAnswer(id: nextID, answer: reply)
    }
    func attach(_ dot: PersonalDot, id: String) async throws {
        events.append("attach")
        duringAttach?()
        if failAttach { throw VoiceFailure.response("http", 403) }
    }
    func stop(_ dot: PersonalDot, id: String) async throws {
        events.append("stop " + id)
        await duringStop?()
        if stopConflict { throw VoiceStopConflict() }
        if failStop { throw VoiceFailure.response("network", nil) }
    }
}

@MainActor final class VoiceTests: XCTestCase {
    private let dot = PersonalDot(workspace: "A", id: "dot", thread: "thread", name: "Test")
    private let journal = VoiceJournal(file: URL.temporaryDirectory.appending(path: UUID().uuidString))
    private let signal = TestSignal()
    private let peer = TestMedia()
    private let phone = TestPhone()
    private let listener = FakeListener()
    private let camera = CameraModel()
    private var route = CallAudioRoute(input: "Glasses", output: "Glasses", bluetooth: true, ports: ["hfp"])

    private func reservation() throws -> RemoteHandsFree {
        camera.registered = true
        camera.glassesID = "camera"
        return try XCTUnwrap(RemoteHandsFree(dot: dot, camera: camera, mediaUID: "media", device: "Glasses"))
    }

    private func remoteModel() -> DotCall {
        let peer = self.peer, phone = self.phone
        return DotCall(journal: journal, visual: VisualQuestion(continuous: listener),
                       currentRoute: { [unowned self] in route },
                       selectInput: { XCTAssertEqual($0, "Glasses") }, permission: { .granted },
                       makePhone: { phone }, makeMedia: { peer })
    }
    private func model(allowed: Bool = true, stopBudget: Duration = .milliseconds(1250)) -> DotCall {
        let peer = self.peer
        let phone = self.phone
        return DotCall(journal: journal, stopBudget: stopBudget, permission: { allowed ? .granted : .denied }, makePhone: { phone }, makeMedia: { peer })
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while !condition() {
            if ContinuousClock.now > deadline { throw VoiceFailure("timeout") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    func testNoMicrophoneNoCall() async throws {
        let call = model(allowed: false)
        call.start(dot, on: signal)
        try await waitUntil { !call.busy }
        XCTAssertTrue(call.denied)
        XCTAssertEqual(call.recent.first?.cleanEnd, false)
        call.refreshMicrophoneAccess(.granted)
        XCTAssertFalse(call.denied)
        XCTAssertNil(call.issue)
        XCTAssertEqual(call.phase, .idle)
        XCTAssertEqual(call.recent.count, 1)
        XCTAssertTrue(signal.events.isEmpty)
        XCTAssertTrue(phone.events.isEmpty)
        XCTAssertFalse(peer.active)
    }

    func testUndeterminedAccessDoesNotSendUserToSettings() async throws {
        let call = DotCall(journal: journal, permission: { .undetermined }, makePhone: { [phone] in phone },
                           makeMedia: { [peer] in peer })
        call.start(dot, on: signal, fromBackground: true)
        try await waitUntil { !call.busy }
        XCTAssertFalse(call.denied)
        XCTAssertTrue(call.issue?.contains("잠금을 풀고") == true)
        XCTAssertTrue(signal.events.isEmpty)
        XCTAssertTrue(phone.events.isEmpty)
        XCTAssertFalse(peer.active)
    }

    func testAccessRefreshCannotReplaceLiveCallOrTriggerAnotherCall() async throws {
        let call = model()
        call.start(dot, on: signal)
        try await waitUntil { call.phase == .live }
        call.refreshMicrophoneAccess(.denied)
        XCTAssertFalse(call.denied)
        XCTAssertTrue(peer.active)
        call.end()
        try await waitUntil { !call.busy }
        call.refreshMicrophoneAccess(.denied)
        XCTAssertTrue(call.denied)
        call.refreshMicrophoneAccess(.undetermined)
        XCTAssertFalse(call.denied)
        XCTAssertEqual(signal.events.filter { $0 == "create" }.count, 1)
        XCTAssertFalse(peer.active)
    }

    #if DEBUG && targetEnvironment(simulator)
    func testHomeStandbyCanStartAndEndRemoteCallWithoutOpeningOptions() {
        let camera = CameraModel()
        camera.useDemo(true)
        let account = VoiceAccount()
        account.wireRemote(camera)
        account.selected = PersonalDot(workspace: "demo", id: "one", thread: "demo", name: "Luna")
        account.remote.armIfReady(camera)
        XCTAssertTrue(account.remote.armed)
        XCTAssertFalse(account.call.busy)
        account.remote.start?(account.remote.device)
        XCTAssertEqual(account.call.phase, .live)
        account.remote.end?()
        XCTAssertFalse(account.call.busy)
        account.remote.disarm()
        account.remote.armIfReady(camera)
        XCTAssertFalse(account.remote.enabled)
    }

    func testExpiredAccountRejectsStaleSelectionAndDial() {
        let account = VoiceAccount()
        let previous = model()
        account.call = previous
        account.browser.previewLoginExpired(true)
        account.select(dot)
        XCTAssertNil(account.selected)
        XCTAssertTrue(account.call === previous)
        account.placeCall(dot)
        XCTAssertFalse(account.call.busy)
        XCTAssertFalse(account.remote.armed)
        XCTAssertNil(account.browser.web)
    }
    #endif

    func testSystemActivationFailurePreventsAllocation() async throws {
        phone.startFailure = true
        let call = model()
        call.start(dot, on: signal)
        try await waitUntil { !call.busy }
        XCTAssertEqual(phone.events, ["activate", "failed"])
        XCTAssertNotNil(call.issue)
        XCTAssertFalse(peer.active)
        XCTAssertTrue(signal.events.isEmpty)
    }

    func testSystemHangupBeforeActivationReturns() async throws {
        let call = model()
        phone.duringActivation = { [weak phone] in phone?.onEnd?(nil) }
        call.start(dot, on: signal)
        try await waitUntil { !call.busy }
        XCTAssertTrue(signal.events.isEmpty)
        XCTAssertEqual(phone.events, ["activate", "end"])
    }

    func testBackgroundKeepsMediaUntilSystemHangup() async throws {
        let call = model()
        call.start(dot, on: signal)
        try await waitUntil { call.phase == .live }
        call.background()
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertTrue(peer.active)
        XCTAssertTrue(call.continuedInBackground)
        XCTAssertNotNil(call.audioReady)
        phone.onMute?(true)
        XCTAssertTrue(call.muted && peer.muted)
        phone.onMute?(false)
        XCTAssertFalse(peer.muted)
        phone.onEnd?(nil)
        XCTAssertFalse(peer.active)
        try await waitUntil { !call.busy }
        XCTAssertEqual(phone.events, ["activate", "connected", "end"])
        XCTAssertEqual(signal.events, ["create", "attach", "stop rtc_test"])
        XCTAssertTrue(try journal.read().isEmpty)
        XCTAssertTrue(try XCTUnwrap(call.recent.first).background)
        XCTAssertTrue(try XCTUnwrap(call.recent.first).cleanEnd)
        call.clearHistory()
        XCTAssertTrue(call.recent.isEmpty)
    }

    func testMutedBeforeWebRTCAndUnmuteRequiresAcknowledgement() async throws {
        let call = model()
        signal.duringCreate = { [weak phone] in phone?.onMute?(true) }
        call.start(dot, on: signal)
        try await waitUntil { call.phase == .live }
        XCTAssertTrue(peer.muted)
        phone.confirmMute = false
        call.toggleMute()
        XCTAssertTrue(peer.muted)
        phone.onMute?(false)
        XCTAssertFalse(peer.muted)
        call.toggleMute()
        XCTAssertTrue(peer.muted)
        call.end()
        try await waitUntil { !call.busy }
    }

    func testLateCallKitEventsCannotEndNextCall() async throws {
        let call = model()
        call.start(dot, on: signal)
        try await waitUntil { call.phase == .live }
        let staleEnd = phone.onEnd
        let staleMute = phone.onMute
        call.end()
        try await waitUntil { !call.busy }
        call.start(dot, on: signal)
        try await waitUntil { call.phase == .live }
        staleEnd?(nil)
        staleMute?(true)
        XCTAssertTrue(peer.active)
        XCTAssertFalse(peer.muted)
        call.end()
        try await waitUntil { !call.busy }
    }

    func testRemoteActionsRespectMusicAndRoute() {
        func action(_ input: RemoteInput, live: Bool = false, waiting: Bool = true,
                    sameDevice: Bool = true, playing: Bool = false) -> RemoteInput.Effect {
            input.effect(live: live, waiting: waiting, sameDevice: sameDevice, otherAudio: playing)
        }
        XCTAssertEqual(action(.next), .start)
        XCTAssertEqual(action(.previous), .repeatToggle)
        XCTAssertEqual(action(.next, waiting: false), .ignore)
        XCTAssertEqual(action(.next, sameDevice: false), .disarm)
        XCTAssertEqual(action(.next, playing: true), .disarm)
        XCTAssertEqual(RemoteInput.next.effect(live: false, waiting: true, sameDevice: true,
                                               otherAudio: true, unlimited: true), .start)
        XCTAssertEqual(RemoteInput.next.effect(live: false, waiting: true, sameDevice: false,
                                               otherAudio: true, unlimited: true), .disarm)
        XCTAssertEqual(action(.next, live: true), .ignore)
        XCTAssertEqual(action(.toggle, live: true), .end)
        XCTAssertEqual(action(.pause, live: true), .end)
        XCTAssertEqual(action(.play), .disarm)
        XCTAssertNotNil(Bundle.main.url(forResource: "RemoteReady", withExtension: "wav"))
    }

    func testContinuousStandbyIsDefaultAcrossCalls() {
        XCTAssertEqual(StandbyMode.initial, .continuous)
        XCTAssertEqual(StandbyMode.initial.afterCall(fromRemote: true), .continuous)
        XCTAssertEqual(StandbyMode.initial.afterCall(fromRemote: false), .continuous)
        XCTAssertNil(StandbyMode.once.afterCall(fromRemote: true))
        XCTAssertEqual(StandbyMode.once.afterCall(fromRemote: false), .once)
    }

    func testDisabledRemoteStaysOff() {
        let remote = GlassesRemote()
        XCTAssertNil(remote.prepareForCall(fromRemote: false))
        XCTAssertFalse(remote.armed)
    }

    func testDotConnectionEnablesStandbyWithoutCalling() {
        let account = VoiceAccount()
        XCTAssertFalse(account.remote.enabled)
        account.selected = dot
        XCTAssertTrue(account.remote.waitingForOutput)
        XCTAssertFalse(account.remote.armed)
        XCTAssertFalse(account.remote.autoEnabled)
        XCTAssertFalse(account.call.busy)
        account.remote.disarm()
        account.wireRemote(CameraModel())
        XCTAssertFalse(account.remote.enabled)
        XCTAssertFalse(account.call.busy)
    }

    func testStandbyMatchesOnlyTheGlassesOutput() {
        XCTAssertTrue(GlassesRemote.matchesGlasses("My glasses", output: "My Glasses"))
        XCTAssertTrue(GlassesRemote.matchesGlasses("01AB", output: "RB Meta 01AB"))
        XCTAssertFalse(GlassesRemote.matchesGlasses("01AB", output: "RB Meta 02AB"))
        XCTAssertFalse(GlassesRemote.matchesGlasses("01AB", output: "Other01AB"))
        XCTAssertFalse(GlassesRemote.matchesGlasses("01AB", output: "AirPods"))
        XCTAssertFalse(GlassesRemote.matchesGlasses("", output: ""))
    }

    func testHomeCallDoesNotRestoreOrCallAnotherDot() async {
        let account = VoiceAccount()
        let request = VoiceRequest(action: .homeCall(dot))
        account.request = request
        await account.launch(request)
        XCTAssertNil(account.request)
        XCTAssertNil(account.browser.web)
        XCTAssertFalse(account.call.busy)
        account.selected = PersonalDot(workspace: "B", id: dot.id, thread: dot.thread, name: dot.name)
        account.request = request
        await account.launch(request)
        XCTAssertNil(account.request)
        XCTAssertFalse(account.call.busy)
        XCTAssertTrue(account.remote.waitingForOutput)
    }

    func testStandbyWaitsForStableMediaRouteWithoutTakingOtherAudio() {
        let media = StandbyRecovery.Port(uid: "media", name: "Glasses")
        let call = StandbyRecovery.Port(uid: "hfp", name: "Glasses")
        var recovery = StandbyRecovery(expected: media)
        XCTAssertEqual(recovery.observe(otherAudio: true, activated: false, output: call), .busy)
        XCTAssertEqual(recovery.observe(otherAudio: false, activated: false, output: call), .activate)
        XCTAssertEqual(recovery.observe(otherAudio: false, activated: true, output: call), .waitForRoute)
        XCTAssertEqual(recovery.observe(otherAudio: false, activated: true, output: media), .settling)
        XCTAssertEqual(recovery.observe(otherAudio: false, activated: true, output: nil), .waitForRoute)
        XCTAssertEqual(recovery.observe(otherAudio: false, activated: true, output: media), .settling)
        XCTAssertEqual(recovery.observe(otherAudio: true, activated: true, output: media), .busy)
        XCTAssertEqual(recovery.observe(otherAudio: false, activated: true, output: media), .settling)
        XCTAssertEqual(recovery.observe(otherAudio: false, activated: true, output: media), .ready)
    }

    func testDelayedCallKitReleasePrecedesStandby() async throws {
        let call = model()
        phone.releasingAudio = true
        var restored = false
        call.start(dot, on: signal, afterCall: { [self] in
            XCTAssertFalse(phone.releasingAudio)
            restored = true
        })
        try await waitUntil { call.phase == .live }
        call.background()
        phone.onEnd?(nil)
        try await waitUntil { self.signal.events.last == "stop rtc_test" }
        XCTAssertFalse(restored)
        XCTAssertFalse(peer.active)
        phone.releasingAudio = false
        try await waitUntil { !call.busy }
        XCTAssertTrue(restored)
        XCTAssertTrue(try journal.read().isEmpty)
    }

    func testSuspendedStopDoesNotBlockStandbyOrChangeNextCall() async throws {
        let call = model(stopBudget: .milliseconds(70))
        var pending: CheckedContinuation<Void, Never>?
        signal.duringStop = { await withCheckedContinuation { pending = $0 } }
        defer { pending?.resume(); try? journal.save([]) }
        var restorations = 0
        call.start(dot, on: signal, afterCall: { restorations += 1 })
        try await waitUntil { call.phase == .live }
        call.background()
        phone.onEnd?(nil)
        try await waitUntil { !call.busy }
        XCTAssertEqual(restorations, 1)
        XCTAssertFalse(peer.active)
        XCTAssertNotNil(pending)
        XCTAssertEqual(try journal.read(), [PendingVoice(dot, "rtc_test")])
        signal.duringStop = nil
        signal.events = []
        call.start(dot, on: signal)
        try await waitUntil { call.phase == .live }
        XCTAssertEqual(signal.events, ["stop rtc_test", "create", "attach"])
        pending?.resume()
        pending = nil
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(try journal.read(), [PendingVoice(dot, "rtc_test")])
        XCTAssertTrue(peer.active)
        call.end()
        try await waitUntil { !call.busy }
        XCTAssertTrue(try journal.read().isEmpty)
    }

    func testLateSuccessfulStopBeforeNextTapClearsOnlyOwnedEntry() async throws {
        let call = model(stopBudget: .milliseconds(70))
        let other = PendingVoice(PersonalDot(workspace: "B", id: dot.id, thread: dot.thread, name: "Other"), "rtc_other")
        try journal.save([other])
        var pending: CheckedContinuation<Void, Never>?
        defer { pending?.resume(); try? journal.save([]) }
        signal.duringStop = { await withCheckedContinuation { pending = $0 } }
        call.start(dot, on: signal, afterCall: {})
        try await waitUntil { call.phase == .live }
        phone.onEnd?(nil)
        try await waitUntil { !call.busy }
        XCTAssertEqual(try journal.read().count, 2)
        signal.duringStop = nil
        pending?.resume()
        pending = nil
        try await waitUntil { (try? self.journal.read()) == [other] }
        signal.events = []
        call.start(dot, on: signal)
        try await waitUntil { call.phase == .live }
        XCTAssertEqual(signal.events, ["create", "attach"])
        call.end()
        try await waitUntil { !call.busy }
    }

    func testStopConflictOnHangupAndPreflightAllowsOneRemoteRedial() async throws {
        let call = remoteModel()
        let grant = try reservation()
        camera.backgrounded = true
        signal.stopConflict = true
        call.start(dot, on: signal, bluetoothName: "Glasses", fromBackground: true, remoteGrant: grant, afterCall: {})
        try await waitUntil { call.autoStarted }
        phone.onEnd?(nil)
        try await waitUntil { !call.busy }
        XCTAssertTrue(grant.valid)
        XCTAssertEqual(try journal.read(), [PendingVoice(dot, "rtc_test")])
        XCTAssertTrue(call.serverStatus.contains("409"))
        signal.nextID = "rtc_second"
        signal.events = []
        call.start(dot, on: signal, bluetoothName: "Glasses", fromBackground: true, remoteGrant: grant, afterCall: {})
        try await waitUntil { call.autoStarted }
        XCTAssertEqual(signal.events, ["stop rtc_test", "create", "attach"])
        XCTAssertEqual(try journal.read(), [PendingVoice(dot, "rtc_second")])
        XCTAssertTrue(call.visual.armed)
        signal.stopConflict = false
        phone.onEnd?(nil)
        try await waitUntil { !call.busy }
        XCTAssertTrue(try journal.read().isEmpty)
    }

    func testCreateConflictAfterOldStopConflictDoesNotRetryOrOpenMic() async throws {
        let call = model()
        let old = PendingVoice(dot, "rtc_old")
        try journal.save([old])
        defer { try? journal.save([]) }
        signal.stopConflict = true
        signal.createConflict = true
        call.start(dot, on: signal)
        try await waitUntil { !call.busy }
        XCTAssertEqual(signal.events, ["stop rtc_old", "create"])
        XCTAssertTrue(call.issue?.contains("409") == true)
        XCTAssertFalse(peer.active)
        XCTAssertEqual(try journal.read(), [old])
    }

    func testFailedOldStopNetworkStillBlocksNewCall() async throws {
        let call = model()
        let old = PendingVoice(dot, "rtc_old")
        try journal.save([old])
        defer { try? journal.save([]) }
        signal.failStop = true
        call.start(dot, on: signal)
        try await waitUntil { !call.busy }
        XCTAssertEqual(signal.events, ["stop rtc_old"])
        XCTAssertTrue(call.issue?.contains("이전 통화 정리 중") == true)
        XCTAssertTrue(phone.events.isEmpty)
        XCTAssertEqual(try journal.read(), [old])
    }

    func testStandbyRestoredOnceBeforeIdleAfterBackgroundHangup() async throws {
        let call = model()
        var restorations = 0
        call.start(dot, on: signal, afterCall: { [self] in
            XCTAssertEqual(call.phase, .ending)
            XCTAssertFalse(peer.active)
            XCTAssertEqual(signal.events.last, "stop rtc_test")
            restorations += 1
        })
        try await waitUntil { call.phase == .live }
        call.background()
        phone.onEnd?(nil)
        call.end()
        try await waitUntil { !call.busy }
        XCTAssertEqual(restorations, 1)
    }

    func testStandbyRestoredForShortcutAndCancelledStart() async throws {
        let call = model()
        var restorations = 0
        signal.duringCreate = { call.end() }
        call.start(dot, on: signal, shortcut: true, afterCall: { restorations += 1 })
        try await waitUntil { !call.busy }
        XCTAssertEqual(restorations, 1)
        XCTAssertEqual(call.source, "단축어")
        XCTAssertFalse(peer.active)
    }

    func testShortcutSelectionBoundToDotWorkspaceAndThread() {
        XCTAssertEqual(SavedDot(dot), SavedDot(PersonalDot(workspace: "A", id: "dot", thread: "thread", name: "Renamed")))
        for other in [PersonalDot(workspace: "B", id: "dot", thread: "thread", name: "Test"),
                      PersonalDot(workspace: "A", id: "dot2", thread: "thread", name: "Test"),
                      PersonalDot(workspace: "A", id: "dot", thread: "other", name: "Test")] {
            XCTAssertNotEqual(SavedDot(dot), SavedDot(other))
        }
    }

    func testHistoryCountsAttemptsWithoutClaimingConnections() async throws {
        let call = model(allowed: false)
        for _ in 0..<11 {
            call.start(dot, on: signal, shortcut: true)
            try await waitUntil { !call.busy }
        }
        XCTAssertEqual(call.recent.count, 10)
        XCTAssertTrue(call.recent.allSatisfy { $0.source == "단축어" && $0.latency == nil && !$0.cleanEnd })
    }

    func testMuteDuplicateAndImmediateHangup() async throws {
        let call = model()
        call.start(dot, on: signal)
        call.start(dot, on: signal)
        try await waitUntil { call.phase == .live }
        XCTAssertTrue(peer.active)
        XCTAssertNotNil(call.latency)
        call.toggleMute()
        XCTAssertTrue(peer.muted)
        call.toggleMute()
        XCTAssertFalse(peer.muted)
        call.end()
        call.end()
        XCTAssertFalse(peer.active)
        try await waitUntil { !call.busy }
        XCTAssertEqual(peer.closes, 1)
        XCTAssertEqual(signal.events, ["create", "attach", "stop rtc_test"])
        XCTAssertTrue(try journal.read().isEmpty)
    }

    func testCancelDuringCreateStillStopsServer() async throws {
        let call = model()
        signal.duringCreate = { call.end() }
        call.start(dot, on: signal)
        try await waitUntil { !call.busy }
        XCTAssertEqual(signal.events, ["create", "stop rtc_test"])
        XCTAssertFalse(peer.active)
        XCTAssertNil(call.latency)
    }

    func testCancelWhileAttaching() async throws {
        let call = model()
        signal.duringAttach = { call.end() }
        call.start(dot, on: signal)
        try await waitUntil { !call.busy }
        XCTAssertEqual(signal.events, ["create", "attach", "stop rtc_test"])
        XCTAssertFalse(peer.active)
        XCTAssertNil(call.latency)
    }

    func testInvalidSDPTriggersCleanup() async throws {
        let call = model()
        signal.reply = ""
        call.start(dot, on: signal)
        try await waitUntil { !call.busy }
        XCTAssertEqual(signal.events, ["create", "stop rtc_test"])
        XCTAssertNotNil(call.issue)
        XCTAssertFalse(peer.active)
    }

    func testFailedAttachAndStopRecoveryBoundToWorkspace() async throws {
        let other = PersonalDot(workspace: "B", id: dot.id, thread: dot.thread, name: "Other")
        let unrelated = PendingVoice(other, "rtc_other")
        try journal.save([unrelated])
        defer { try? journal.save([]) }
        signal.failAttach = true
        signal.failStop = true
        let call = model()
        call.start(dot, on: signal)
        try await waitUntil { !call.busy }
        XCTAssertEqual(try journal.read(), [unrelated, PendingVoice(dot, "rtc_test")])
        XCTAssertNotNil(call.issue)
        signal.failStop = false
        signal.events = []
        call.start(dot, on: signal)
        try await waitUntil { !call.busy }
        XCTAssertEqual(signal.events, ["stop rtc_test", "create", "attach", "stop rtc_test"])
        XCTAssertEqual(try journal.read(), [unrelated])
        XCTAssertTrue(call.issue?.contains("403") == true)
    }

    func testSignInReturnOnlyTriggersOneLookupAfterSignInNavigation() {
        var flow = LoginReturn()
        let home = URL(string: "https://chatgpt.com/")!
        let signIn = URL(string: "https://auth.openai.com/login")!
        flow.committed(home)
        XCTAssertFalse(flow.finished(home))
        flow.committed(signIn)
        XCTAssertFalse(flow.finished(signIn))
        XCTAssertFalse(flow.finished(URL(string: "https://chatgpt.com/auth/login")!))
        XCTAssertFalse(flow.finished(URL(string: "https://chatgpt.com.example.org/")!))
        flow.committed(home)
        XCTAssertTrue(flow.finished(home))
        XCTAssertFalse(flow.finished(home))
    }

    func testRestrictsLoginOrigins() {
        XCTAssertTrue(DotBrowser.supported(URL(string: "https://chatgpt.com/")!))
        XCTAssertTrue(DotBrowser.supported(URL(string: "https://auth.openai.com/")!))
        for input in ["http://chatgpt.com", "https://chatgpt.com.example.org", "https://example.org@chatgpt.com", "https://chatgpt.com:123/"] {
            XCTAssertFalse(DotBrowser.supported(URL(string: input)!))
        }
        XCTAssertNotNil(Bundle.main.url(forResource: "Signal", withExtension: "js"))
    }

    func testSilentNativeWebRTCHandshake() async throws {
        // Two local peers. No ChatGPT, account or microphone, including during SDP negotiation.
        let caller = try VoicePeer()
        defer { caller.close() }
        let receiver = try VoicePeer()
        defer { receiver.close() }
        let offer = try await caller.offer()
        XCTAssertTrue(offer.contains("m=audio"))
        XCTAssertTrue(offer.contains("opus/48000"))
        XCTAssertTrue(offer.contains("m=application"))
        XCTAssertFalse(offer.contains("m=video"))
        let remote = receiver.pc
        try await remote.setRemoteDescription(RTCSessionDescription(type: .offer, sdp: offer))
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        let answer = try await remote.answer(for: constraints)
        try await remote.setLocalDescription(answer)
        try await waitUntil { remote.iceGatheringState == .complete }
        let local = try XCTUnwrap(remote.localDescription)
        try await caller.accept(local.sdp)
        try await waitUntil { caller.connected && receiver.connected }
        XCTAssertFalse(RTCAudioSession.sharedInstance().isAudioEnabled)
    }
}

extension VoiceTests {
    func testAutoStartRewearAndRelaunchRestoreOnlyPreviouslyApprovedScope() async throws {
        let name = "DotchaTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let original = GlassesRemote(defaults: defaults)
        camera.registered = true
        camera.glassesID = "previous"
        camera.updateGlasses(battery: 87, linked: true, wear: .donned, hinge: .open)
        let pref = original.handsFreePreference
        XCTAssertNil(pref.grant(dot: dot, camera: camera, mediaUID: "port", device: "Glasses"))
        camera.backgrounded = true
        XCTAssertNil(pref.grant(dot: dot, camera: camera, mediaUID: "port", device: "Glasses", userConfirmed: true))
        camera.backgrounded = false
        let first = try XCTUnwrap(pref.grant(dot: dot, camera: camera, mediaUID: "port",
                                             device: "Glasses", userConfirmed: true))
        XCTAssertEqual(pref.saved?.count, 32)
        camera.updateGlasses(battery: nil, linked: false, wear: .doffed, hinge: .closed)
        first.revoke()
        original.disarm()
        XCTAssertNil(pref.grant(dot: dot, camera: camera, mediaUID: "port", device: "Glasses"))
        camera.backgrounded = true
        camera.updateGlasses(battery: 82, linked: true, wear: .donned, hinge: .open)
        let rewear = try XCTUnwrap(pref.grant(dot: dot, camera: camera, mediaUID: "port", device: "Glasses"))
        XCTAssertFalse(first.valid)
        XCTAssertTrue(rewear.valid)
        rewear.revoke()

        let restarted = GlassesRemote(defaults: defaults)
        let saved = restarted.handsFreePreference
        for other in [PersonalDot(workspace: "B", id: dot.id, thread: dot.thread, name: dot.name),
                      PersonalDot(workspace: dot.workspace, id: "other", thread: dot.thread, name: dot.name),
                      PersonalDot(workspace: dot.workspace, id: dot.id, thread: "other", name: dot.name)] {
            XCTAssertNil(saved.grant(dot: other, camera: camera, mediaUID: "port", device: "Glasses"))
        }
        XCTAssertNil(saved.grant(dot: dot, camera: camera, mediaUID: "other", device: "Glasses"))
        camera.glassesID = "different"
        XCTAssertNil(saved.grant(dot: dot, camera: camera, mediaUID: "port", device: "Glasses"))
        camera.glassesID = "previous"
        let restored = try XCTUnwrap(saved.grant(dot: dot, camera: camera, mediaUID: "port", device: "Glasses"))
        XCTAssertNil(listener.callback)
        XCTAssertFalse(camera.active)
        let call = remoteModel()
        call.start(dot, on: signal, bluetoothName: "Glasses", fromBackground: true, remoteGrant: restored)
        try await waitUntil { call.autoStarted }
        XCTAssertTrue(call.visual.armed)
        XCTAssertFalse(camera.active)
        listener.callback?(.success("핸즈프리 꺼 줘"))
        XCTAssertFalse(restored.valid)
        XCTAssertNil(GlassesRemote(defaults: defaults).handsFreePreference.saved)
        call.end()
        try await waitUntil { !call.busy }
    }

    func testManualOptOutAndMuteForgetHandsFreePreference() async throws {
        let name = "DotchaTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        camera.registered = true
        camera.glassesLinked = true
        camera.glassesID = "original"
        let remote = GlassesRemote(defaults: defaults)
        let pref = remote.handsFreePreference
        func allow() throws -> RemoteHandsFree {
            try XCTUnwrap(pref.grant(dot: dot, camera: camera, mediaUID: "port", device: "Glasses", userConfirmed: true))
        }
        _ = try allow()
        remote.disableAutomatic()
        XCTAssertNil(HandsFreePreference(defaults: defaults).saved)
        let grant = try allow()
        let call = remoteModel()
        call.start(dot, on: signal, bluetoothName: "Glasses", remoteGrant: grant)
        try await waitUntil { call.phase == .live }
        phone.onMute?(true)
        XCTAssertNil(HandsFreePreference(defaults: defaults).saved)
        call.end()
        try await waitUntil { !call.busy }
        _ = try allow()
        remote.setEnabledByUser(false)
        XCTAssertNil(HandsFreePreference(defaults: defaults).saved)
    }

    func testRemoteOptInScopedToDotAndGlasses() throws {
        XCTAssertNil(RemoteHandsFree(dot: dot, camera: camera, mediaUID: "media", device: "Glasses"))
        let grant = try reservation()
        XCTAssertTrue(grant.matches(dot, device: "Glasses"))
        XCTAssertFalse(grant.matches(dot, device: nil))
        XCTAssertFalse(grant.matches(dot, device: "Other"))
        let changed = PersonalDot(workspace: dot.workspace, id: dot.id, thread: "other", name: dot.name)
        XCTAssertFalse(grant.matches(changed, device: "Glasses"))
        camera.backgrounded = true
        XCTAssertNil(RemoteHandsFree(dot: dot, camera: camera, mediaUID: "media", device: "Glasses"))
        XCTAssertTrue(grant.valid)
        camera.glassesID = "new"
        XCTAssertFalse(grant.valid)
        XCTAssertNotNil(Bundle.main.url(forResource: "HandsFreeReady", withExtension: "wav"))
        XCTAssertEqual(StandbyLength.allCases.map(\.duration), [.seconds(600), .seconds(1800), .seconds(3600), nil])
    }

    func testSingleDotDestination() {
        let other = PersonalDot(workspace: dot.workspace, id: dot.id, thread: dot.thread + "2", name: dot.name)
        XCTAssertNil(VoiceAccount.destination([], saved: nil))
        XCTAssertEqual(VoiceAccount.destination([dot], saved: nil), dot)
        XCTAssertEqual(VoiceAccount.destination([dot, dot], saved: nil), dot)
        XCTAssertNil(VoiceAccount.destination([other, dot], saved: nil))
        XCTAssertEqual(VoiceAccount.destination([other, dot], saved: SavedDot(dot)), dot)
    }

    func testStaleAccountActionsDoNotReplaceRemoteCall() async throws {
        let account = VoiceAccount()
        let call = remoteModel()
        account.call = call
        account.selected = dot
        call.start(dot, on: signal, bluetoothName: "Glasses")
        defer { call.end() }
        account.select(nil)
        XCTAssertTrue(account.call === call)
        XCTAssertEqual(account.selected, dot)
        try await waitUntil { call.phase == .live }
        account.reset(clear: false)
        XCTAssertTrue(account.call === call)
        XCTAssertEqual(account.selected, dot)
        XCTAssertNil(account.browser.web)
        XCTAssertTrue(peer.active)
        account.call.end()
        try await waitUntil { !call.busy }
        XCTAssertEqual(peer.closes, 1)
        XCTAssertEqual(call.recent.first?.source, "리모컨")
    }

    func testRemoteBackgroundDialAndRedialWithSameGrant() async throws {
        let grant = try reservation()
        let call = remoteModel()
        camera.backgrounded = true
        var restored = 0
        for _ in 0..<2 {
            call.start(dot, on: signal, bluetoothName: "Glasses", fromBackground: true,
                       remoteGrant: grant, afterCall: {
                XCTAssertTrue(grant.valid)
                XCTAssertFalse(call.visual.handsFree)
                restored += 1
            })
            XCTAssertNil(listener.callback)
            try await waitUntil { call.autoStarted }
            XCTAssertTrue(peer.active && call.visual.armed)
            XCTAssertNotNil(listener.callback)
            XCTAssertFalse(camera.active)
            phone.onEnd?(nil)
            XCTAssertNil(listener.callback)
            try await waitUntil { !call.busy }
        }
        XCTAssertEqual(restored, 2)
        XCTAssertEqual(call.recent.count, 2)
        XCTAssertTrue(call.recent.allSatisfy { $0.startedInBackground && $0.autoStarted && $0.hfp && $0.cleanEnd })
    }

    func testRemoteWithoutConsentAndNonRemoteCallsStayManual() async throws {
        let call = remoteModel()
        let grant = try reservation()
        for i in 0..<3 {
            call.start(dot, on: signal, bluetoothName: i == 0 ? "Glasses" : nil,
                       shortcut: i == 2, remoteGrant: i == 0 ? nil : grant)
            try await waitUntil { call.phase == .live }
            try await Task.sleep(for: .milliseconds(760))
            XCTAssertFalse(call.visual.handsFree)
            XCTAssertNil(listener.callback)
            call.end()
            try await waitUntil { !call.busy }
        }
        XCTAssertTrue(grant.valid)
        XCTAssertTrue(call.recent.allSatisfy { !$0.autoRequested && !$0.autoStarted })
    }

    func testVoiceOffRevokesAutomaticRedialWithoutEndingCall() async throws {
        let grant = try reservation()
        let call = remoteModel()
        call.start(dot, on: signal, bluetoothName: "Glasses", remoteGrant: grant)
        try await waitUntil { call.autoStarted }
        listener.callback?(.success("핸즈프리 꺼 줘"))
        XCTAssertTrue(peer.active)
        XCTAssertFalse(grant.valid)
        XCTAssertNil(listener.callback)
        call.end()
        try await waitUntil { !call.busy }
        call.start(dot, on: signal, bluetoothName: "Glasses", remoteGrant: grant)
        try await waitUntil { call.phase == .live }
        try await Task.sleep(for: .milliseconds(760))
        XCTAssertFalse(call.visual.handsFree)
        call.end()
        try await waitUntil { !call.busy }
    }

    func testEarlyMuteAndHangupCannotEnableLateRecognition() async throws {
        let call = remoteModel()
        let grant = try reservation()
        call.start(dot, on: signal, bluetoothName: "Glasses", remoteGrant: grant)
        try await waitUntil { call.phase == .live }
        phone.onMute?(true)
        phone.onMute?(false)
        try await Task.sleep(for: .milliseconds(770))
        XCTAssertTrue(grant.revoked)
        XCTAssertNil(listener.callback)
        call.end()
        try await waitUntil { !call.busy }
        let next = try reservation()
        call.start(dot, on: signal, bluetoothName: "Glasses", remoteGrant: next)
        try await waitUntil { call.phase == .live }
        call.end()
        try await waitUntil { !call.busy }
        XCTAssertFalse(call.autoStarted)
        XCTAssertNil(listener.callback)
    }

    func testGlassesChangeStopsAutomaticButPreservesCall() async throws {
        let call = remoteModel()
        let grant = try reservation()
        call.start(dot, on: signal, bluetoothName: "Glasses", remoteGrant: grant)
        try await waitUntil { call.autoStarted }
        let callback = try XCTUnwrap(listener.callback)
        camera.glassesID = "changed"
        call.validateGlasses()
        callback(.success("안경으로 찍어 줘"))
        XCTAssertTrue(grant.revoked)
        XCTAssertNil(listener.callback)
        XCTAssertFalse(camera.active)
        XCTAssertTrue(peer.active)
        call.end()
        try await waitUntil { !call.busy }
    }

    func testInterruptedAudioDoesNotExportRawErrorOrRetainPreviousCall() async throws {
        let call = remoteModel()
        call.start(dot, on: signal)
        try await waitUntil { call.phase == .live }
        phone.audioInterrupted = true
        phone.onEnd?("Private error with account example@example.com")
        try await waitUntil { !call.busy }
        let log = call.visual.metrics.diagnostics
        XCTAssertTrue(log.report.contains(tr("통화 오디오 중단")))
        XCTAssertFalse(log.report.contains("example@example.com"))
        call.clearHistory()
        XCTAssertTrue(log.entries.isEmpty)
    }

    func testRemoteRouteLossRevokesGrantAndClosesMic() async throws {
        let call = remoteModel()
        let grant = try reservation()
        call.start(dot, on: signal, bluetoothName: "Glasses", remoteGrant: grant)
        try await waitUntil { call.autoStarted }
        route = CallAudioRoute(input: "Other", output: "Other", bluetooth: true, ports: ["hfp2"])
        call.updateRoute(notified: true)
        let log = call.visual.metrics.diagnostics
        XCTAssertEqual(log.entries.filter { if case .routeChanged = $0.event { true } else { false } }.count, 1)
        XCTAssertFalse(log.report.contains("hfp2"))
        XCTAssertFalse(log.report.contains("Other"))
        XCTAssertTrue(grant.revoked)
        XCTAssertNil(listener.callback)
        XCTAssertFalse(peer.active)
        try await waitUntil { !call.busy }
        XCTAssertNotNil(call.issue)
    }
}

extension VoiceTests {
    func testOutputTimingAndBatterySegmentsAreScopedToLiveCall() async throws {
        let call = remoteModel()
        camera.useDemo(true)
        camera.glassesID = "camera"
        call.start(dot, on: signal)
        try await waitUntil { call.phase == .live }
        let first = try XCTUnwrap(peer.onOutputStart)
        XCTAssertEqual(call.visual.metrics.mode, .voice)
        XCTAssertNil(call.firstOutput)
        first(.now)
        let seconds = try XCTUnwrap(call.firstOutput)
        first(.now)
        XCTAssertEqual(call.firstOutput, seconds)
        call.visual.startHandsFree(camera, bluetooth: true, muted: false)
        XCTAssertEqual(call.visual.metrics.mode, .handsFree)
        call.end()
        XCTAssertNil(call.visual.metrics.mode)
        try await waitUntil { !call.busy }
        XCTAssertEqual(call.recent.first?.firstOutput, seconds)
        XCTAssertNotNil(call.recent.first?.audioReady)
        XCTAssertEqual(call.visual.metrics.segments.map(\.mode), [.handsFree, .voice])
        call.start(dot, on: signal)
        try await waitUntil { call.phase == .live }
        first(.now)
        XCTAssertNil(call.firstOutput)
        call.end()
        try await waitUntil { !call.busy }
    }
}

extension VoiceTests {
    func testLostStandbyOnlyRestoresSameDeviceInsideExistingDeadline() {
        let now = ContinuousClock.now
        let device = StandbyRecovery.Port(uid: "A", name: "RB")
        let unlimited = StandbyReturn(port: device, originalDeadline: nil)
        let later = now + .seconds(8 * 3600)
        XCTAssertEqual(unlimited.decide(current: nil, otherAudio: false, now: later), .wait)
        XCTAssertEqual(unlimited.decide(current: device, otherAudio: true, now: later), .wait)
        XCTAssertEqual(unlimited.decide(current: .init(uid: "B", name: "RB"), otherAudio: false, now: later), .wait)
        XCTAssertEqual(unlimited.decide(current: device, otherAudio: false, now: later), .restore)
        let timed = StandbyReturn(port: device, originalDeadline: now + .seconds(300))
        XCTAssertEqual(timed.decide(current: device, otherAudio: false, now: now + .seconds(299)), .restore)
        XCTAssertEqual(timed.decide(current: device, otherAudio: false, now: now + .seconds(300)), .cancel)
        XCTAssertEqual(timed.decide(current: nil, otherAudio: false, now: later), .cancel)
    }

    #if DEBUG && targetEnvironment(simulator)
    func testRewearOnlyRestoresDiscardedPageForPreviouslySelectedDot() {
        let account = VoiceAccount()
        account.selected = .demo
        let saved = SavedDot(.demo)
        account.browser.previewLoginExpired(true)
        XCTAssertFalse(account.preparePageRestore(saved: saved))
        account.browser.previewLoginExpired(true, lostPage: true)
        XCTAssertFalse(account.preparePageRestore(saved: SavedDot(dot)))
        XCTAssertTrue(account.preparePageRestore(saved: saved))
        XCTAssertNil(account.selected)
        XCTAssertFalse(account.browser.lostPage)
        XCTAssertFalse(account.call.busy)
        XCTAssertFalse(account.remote.armed)
    }

    func testWearEventsRestoreOnlyOriginalGlassesWithoutDialing() {
        let camera = CameraModel()
        camera.useDemo(true)
        camera.glassesID = "original"
        let account = VoiceAccount()
        account.wireRemote(camera)
        account.selected = .demo
        let remote = account.remote
        camera.updateGlasses(battery: 80, linked: true, wear: .donned, hinge: .open)
        XCTAssertTrue(remote.armed)
        camera.updateGlasses(battery: 79, linked: true, wear: .doffed, hinge: .open)
        XCTAssertFalse(remote.armed)
        XCTAssertNotNil(remote.pendingReturn)
        XCTAssertTrue(remote.enabled)
        camera.updateGlasses(battery: nil, linked: false, wear: .unknown, hinge: .closed)
        camera.glassesID = "other"
        camera.updateGlasses(battery: 78, linked: true, wear: .donned, hinge: .open)
        XCTAssertFalse(remote.armed)
        camera.glassesID = "original"
        camera.updateGlasses(battery: 77, linked: true, wear: .donned, hinge: .closed)
        XCTAssertFalse(remote.armed)
        camera.updateGlasses(battery: 77, linked: true, wear: .donned, hinge: .open)
        XCTAssertTrue(remote.armed)
        XCTAssertNil(remote.pendingReturn)
        XCTAssertFalse(remote.autoEnabled)
        XCTAssertFalse(account.call.busy)
        XCTAssertEqual(account.selected, .demo)
        camera.updateGlasses(battery: 76, linked: true, wear: .doffed, hinge: .open)
        account.browser.previewLoginExpired(true)
        camera.updateGlasses(battery: 76, linked: true, wear: .donned, hinge: .open)
        XCTAssertFalse(remote.armed)
        remote.disarm()
    }

    func testRemoteResamplesMissedLinkAndWearEventsOnBluetoothReturn() async throws {
        let name = "DotchaTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let camera = CameraModel()
        camera.useDemo(true)
        camera.glassesID = "original"
        let account = VoiceAccount(defaults: defaults)
        var reads: [Bool] = []
        let controller = StandbyRecoveryController(camera: camera, account: account) { camera, renew in
            reads.append(renew)
            if reads.count == 2 {
                camera.updateGlasses(battery: 75, linked: true, wear: .donned, hinge: .open)
            }
        }
        account.selected = .demo
        let remote = account.remote
        camera.updateGlasses(battery: 80, linked: true, wear: .donned, hinge: .open)
        XCTAssertTrue(remote.armed)
        camera.updateGlasses(battery: 79, linked: true, wear: .doffed, hinge: .closed)
        XCTAssertEqual(remote.recoveryObstacle(cold: false), .notWorn)
        XCTAssertEqual(remote.standbyWaitLabel, tr("안경 착용 대기"))
        camera.updateGlasses(battery: nil, linked: false, wear: .unknown, hinge: .unknown)
        XCTAssertEqual(remote.recoveryObstacle(cold: false), .waiting)
        XCTAssertFalse(remote.armed)
        await controller.audioDeviceAvailable(previousOutput: "speaker")
        XCTAssertEqual(reads, [true, false])
        XCTAssertTrue(remote.unlimitedStandby)
        XCTAssertNil(remote.pendingReturn)
        XCTAssertEqual(remote.recoveryLog.entries.first?.result, .ready)
        XCTAssertFalse(account.call.busy)
        XCTAssertFalse(camera.active)
        remote.setEnabledByUser(false)
    }

    func testMissedDisconnectRefreshesArmedRemoteOnlyWhenOutputReturns() async throws {
        let name = "DotchaTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let camera = CameraModel()
        camera.useDemo(true)
        camera.glassesID = "original"
        let account = VoiceAccount(defaults: defaults)
        let controller = StandbyRecoveryController(camera: camera, account: account)
        account.selected = .demo
        let remote = account.remote
        camera.updateGlasses(battery: 80, linked: true, wear: .donned, hinge: .open)
        await controller.audioDeviceAvailable(previousOutput: "demo")
        XCTAssertTrue(remote.returnStatus.isEmpty)
        await controller.audioDeviceAvailable(previousOutput: "speaker")
        XCTAssertEqual(remote.returnStatus, tr("안경 다시 연결됨"))
        XCTAssertTrue(remote.unlimitedStandby)
        XCTAssertNil(remote.recoveryObstacle(cold: true))
        XCTAssertFalse(account.call.busy)
        remote.setEnabledByUser(false)
    }

    func testShortcutRefreshesStaleArmedRemoteAndHonorsOffDuringRetry() async throws {
        let name = "DotchaTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let camera = CameraModel()
        camera.useDemo(true)
        camera.glassesID = "original"
        let account = VoiceAccount(defaults: defaults)
        var reads: [Bool] = []
        let controller = StandbyRecoveryController(camera: camera, account: account) { _, renew in
            reads.append(renew)
        }
        account.selected = .demo
        let remote = account.remote
        camera.updateGlasses(battery: 80, linked: true, wear: .donned, hinge: .open)
        XCTAssertTrue(remote.armed)
        XCTAssertTrue(remote.returnStatus.isEmpty)
        await controller.restoreFromShortcut()
        XCTAssertEqual(remote.returnStatus, tr("안경 다시 연결됨"))
        XCTAssertNil(remote.recoveryObstacle(cold: true))
        XCTAssertEqual(reads, [true])
        camera.updateGlasses(battery: nil, linked: false, wear: .unknown, hinge: .unknown)
        let job = Task { await controller.restoreFromShortcut() }
        for _ in 0..<25 where reads.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        remote.setEnabledByUser(false)
        await job.value
        XCTAssertEqual(reads, [true, true])
        XCTAssertEqual(remote.recoveryLog.lastShortcut?.result, .disabled)
        XCTAssertFalse(remote.enabled)
        XCTAssertFalse(remote.hasRecoveryRoute)
        XCTAssertFalse(account.call.busy)
    }

    func testBackgroundShortcutKeepsManualOffAndHonorsExistingStandby() async throws {
        let name = "DotchaTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let camera = CameraModel()
        camera.useDemo(true)
        camera.glassesID = "original"
        let account = VoiceAccount(defaults: defaults)
        let controller = StandbyRecoveryController(camera: camera, account: account)
        account.selected = .demo
        let remote = account.remote
        camera.updateGlasses(battery: 70, linked: true, wear: .donned, hinge: .open)
        XCTAssertTrue(remote.unlimitedStandby)
        XCTAssertTrue(remote.hasRecoveryRoute)
        remote.suspendStandby()
        await controller.restoreFromShortcut()
        XCTAssertTrue(remote.unlimitedStandby)
        XCTAssertEqual(remote.recoveryLog.entries.first?.source, .shortcut)
        XCTAssertEqual(remote.recoveryLog.entries.first?.result, .ready)
        XCTAssertFalse(remote.autoEnabled)
        XCTAssertFalse(account.call.busy)
        XCTAssertNil(VoiceLaunch.shared.pending)
        XCTAssertNil(account.request)
        XCTAssertFalse(camera.active)

        remote.suspendStandby()
        camera.glassesID = "another"
        XCTAssertEqual(remote.recoveryObstacle(cold: true), .different)
        XCTAssertEqual(remote.recoveryObstacle(cold: false), .different)
        camera.glassesID = "original"
        XCTAssertNil(remote.recoveryObstacle(cold: true))
        remote.setEnabledByUser(false)
        await controller.restoreFromShortcut()
        XCTAssertFalse(remote.enabled)
        XCTAssertFalse(remote.hasRecoveryRoute)
        XCTAssertEqual(remote.recoveryLog.entries.first?.result, .disabled)
        XCTAssertTrue(GlassesRemote(defaults: defaults).manuallyDisabled)
        XCTAssertNil(VoiceLaunch.shared.pending)
    }

    func testBackgroundShortcutRejectsExpiredLoginAndPreservesTimers() async throws {
        let name = "DotchaTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let camera = CameraModel()
        camera.useDemo(true)
        camera.glassesID = "one"
        let account = VoiceAccount(defaults: defaults)
        let controller = StandbyRecoveryController(camera: camera, account: account)
        let remote = account.remote
        await controller.restoreFromShortcut()
        XCTAssertEqual(remote.recoveryLog.entries.first?.result, .skipped)
        XCTAssertNil(account.selected)
        remote.standbyLength = .ten
        account.selected = .demo
        camera.updateGlasses(battery: 70, linked: true, wear: .donned, hinge: .open)
        remote.suspendStandby()
        let limit = try XCTUnwrap(remote.pendingReturn?.originalDeadline)
        remote.standbyLength = .unlimited
        await controller.restoreFromShortcut()
        XCTAssertEqual(remote.pendingReturn?.originalDeadline, limit)
        XCTAssertFalse(remote.armed)
        remote.setEnabledByUser(false)
        remote.setEnabledByUser(true)
        remote.suspendStandby()
        account.browser.previewLoginExpired(true)
        await controller.restoreFromShortcut()
        XCTAssertFalse(remote.armed)
        XCTAssertEqual(remote.recoveryLog.entries.first?.result, .login)
        XCTAssertNil(account.browser.web)
        XCTAssertFalse(account.call.busy)
        remote.disarm()
    }

    func testShortcutStatusTracksOnlyShortcutResultsAcrossRelaunchAndClear() throws {
        let name = "DotchaTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let log = StandbyLog(defaults: defaults)
        log.record(.glasses, .ready, background: true)
        XCTAssertEqual(log.shortcutStatus, .unknown)
        log.record(.shortcut, .ready, background: true)
        XCTAssertEqual(log.shortcutStatus, .ready)
        defaults.removeObject(forKey: "lastStandbyShortcut.v1")
        let migrated = StandbyLog(defaults: defaults)
        XCTAssertEqual(migrated.shortcutStatus, .ready)
        for index in 0..<21 {
            migrated.record(.audio, .audio, background: true, at: .now.addingTimeInterval(Double(3 * index)))
        }
        XCTAssertFalse(migrated.entries.contains { $0.source == .shortcut })
        let next = StandbyLog(defaults: defaults)
        XCTAssertEqual(next.shortcutStatus, .ready)
        next.record(.shortcut, .unlock, background: true)
        next.record(.glasses, .ready, background: false)
        XCTAssertEqual(next.shortcutStatus, .failed)
        XCTAssertEqual(next.lastShortcut?.result, .unlock)
        for result: StandbyLog.Result in [.disabled, .skipped, .waiting, .music, .different] {
            next.record(.shortcut, result, background: true)
            XCTAssertEqual(next.shortcutStatus, .deferred)
            XCTAssertEqual(next.lastShortcut?.result, result)
        }
        next.clear()
        XCTAssertEqual(next.shortcutStatus, .unknown)
        XCTAssertNil(StandbyLog(defaults: defaults).lastShortcut)
    }

    func testRecoveryHistoryAndAlertPolicy() throws {
        let name = "DotchaTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let log = StandbyLog(defaults: defaults)
        let now = Date.now
        for n in 0...25 {
            let time = now.addingTimeInterval(Double(n) * 3)
            log.record(.glasses, .waiting, background: true, at: time)
            log.record(.glasses, .waiting, background: true, at: time)
        }
        let next = StandbyLog(defaults: defaults)
        XCTAssertEqual(next.entries.count, 20)
        XCTAssertEqual(next.entries.first?.date, now.addingTimeInterval(75))
        XCTAssertEqual(next.entries.last?.date, now.addingTimeInterval(18))
        for result: StandbyLog.Result in [.music, .waiting, .ready, .disabled, .different, .skipped] {
            XCTAssertFalse(next.shouldAlert(result, background: true))
        }
        XCTAssertFalse(next.shouldAlert(.audio, background: false))
        XCTAssertTrue(next.shouldAlert(.unlock, background: true))
        defaults.set(now, forKey: "standbyRecovery")
        let cooldown = StandbyLog(defaults: defaults)
        XCTAssertFalse(cooldown.shouldAlert(.login, background: true, at: now.addingTimeInterval(899)))
        XCTAssertTrue(cooldown.shouldAlert(.login, background: true, at: now.addingTimeInterval(900)))
        next.clear()
        XCTAssertTrue(StandbyLog(defaults: defaults).entries.isEmpty)
    }

    func testManualStopSurvivesRewearAndRestart() throws {
        let name = "DotchaTests." + UUID().uuidString
        let storage = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { storage.removePersistentDomain(forName: name) }
        let remote = GlassesRemote(defaults: storage)
        let camera = CameraModel()
        camera.useDemo(true)
        remote.camera = camera
        remote.requestStandby()
        remote.armIfReady(camera)
        remote.suspendStandby()
        XCTAssertNotNil(remote.pendingReturn)
        remote.setEnabledByUser(false)
        XCTAssertNil(remote.pendingReturn)
        remote.validateRoute()
        XCTAssertFalse(remote.enabled)
        let next = GlassesRemote(defaults: storage)
        next.camera = camera
        next.requestStandby()
        next.armIfReady(camera)
        XCTAssertFalse(next.enabled)
        next.setEnabledByUser(true)
        XCTAssertTrue(next.unlimitedStandby)
        next.disarm()
        XCTAssertFalse(GlassesRemote(defaults: storage).manuallyDisabled)
    }
    #endif

    func testNetworkHandoffResumesExistingCallWithoutReusingPhotoConfirmation() async throws {
        let grant = try reservation()
        let call = remoteModel()
        call.start(dot, on: signal, bluetoothName: "Glasses", remoteGrant: grant)
        try await waitUntil { call.visual.armed }
        listener.callback?(.success("이거 뭐야"))
        try await waitUntil { call.visual.pendingQuestion != nil && call.visual.armed }
        let old = try XCTUnwrap(listener.callback)
        peer.connected = false
        try await waitUntil { call.reconnecting }
        XCTAssertTrue(peer.muted)
        peer.onOutputStart?(.now)
        XCTAssertNil(call.firstOutput)
        XCTAssertNil(listener.callback)
        XCTAssertNil(call.visual.pendingQuestion)
        peer.connected = true
        try await waitUntil { !call.reconnecting && call.visual.armed }
        old(.success("찍어줘"))
        XCTAssertFalse(camera.active)
        XCTAssertFalse(peer.muted)
        XCTAssertEqual(call.recoveries, 1)
        XCTAssertEqual(signal.events.filter { $0 == "create" }.count, 1)
        call.end()
        try await waitUntil { !call.busy }
        XCTAssertEqual(call.recent.first?.recoveries, 1)
    }

    func testMutedCallKeepsCancellationNoticeAfterNetworkRecoveryDuringReview() async throws {
        let call = model()
        call.start(dot, on: signal)
        try await waitUntil { call.phase == .live }
        phone.onMute?(true)
        camera.useDemo(true)
        call.visual.capture(camera)
        camera.receive(try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8)), camera.generation)
        let old = try XCTUnwrap(call.visual.photo?.id)
        call.visual.updateQuestion("전송 전 질문", for: old)
        peer.connected = false
        try await waitUntil { call.reconnecting }
        let notice = try XCTUnwrap(call.visual.recoveryDetail)
        XCTAssertTrue(notice.contains("사진과 질문은 보내지 않았어요"))
        XCTAssertNil(call.visual.photo)
        XCTAssertTrue(call.visual.question.isEmpty)
        peer.connected = true
        try await waitUntil { call.recoveries == 1 }
        XCTAssertTrue(peer.muted)
        XCTAssertEqual(call.visual.phase, .ready)
        XCTAssertEqual(call.visual.status, notice)
        XCTAssertEqual(call.visual.destination, dot)
        XCTAssertEqual(signal.events.filter { $0 == "create" }.count, 1)
        call.end()
        try await waitUntil { !call.busy }
    }

    func testMuteDuringNetworkLossCannotRearmOrOpenMicrophone() async throws {
        let grant = try reservation()
        let call = remoteModel()
        call.start(dot, on: signal, bluetoothName: "Glasses", remoteGrant: grant)
        try await waitUntil { call.visual.armed }
        peer.connected = false
        try await waitUntil { call.reconnecting }
        phone.onMute?(true)
        peer.connected = true
        try await waitUntil { call.recoveries == 1 }
        XCTAssertTrue(peer.muted)
        XCTAssertTrue(grant.revoked)
        XCTAssertNil(listener.callback)
        call.end()
        try await waitUntil { !call.busy }
    }

    func testNetworkBudgetExpiresWithoutRedial() async throws {
        let peer = self.peer, phone = self.phone
        let call = DotCall(journal: journal, recoveryLimit: .milliseconds(300),
                           permission: { .granted }, makePhone: { phone }, makeMedia: { peer })
        call.start(dot, on: signal)
        try await waitUntil { call.phase == .live }
        peer.connected = false
        try await waitUntil { !call.busy }
        XCTAssertTrue(call.issue?.contains("복구 시간") == true)
        XCTAssertEqual(peer.closes, 1)
        XCTAssertEqual(signal.events.filter { $0 == "create" }.count, 1)
    }

    private func sendDemoPhoto(_ call: DotCall, to room: FakeRoom) async throws {
        call.start(dot, on: signal)
        try await waitUntil { call.phase == .live }
        call.visual.begin(dot, on: room)
        camera.useDemo(true)
        call.visual.capture(camera)
        camera.receive(try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8)), camera.generation)
        call.visual.send()
    }

    func testHangupWhilePostingKeepsWarningWithoutMarkingVoiceStopFailed() async throws {
        let call = model()
        let room = FakeRoom()
        room.onSubmit = { [weak call] in call?.end() }
        try await sendDemoPhoto(call, to: room)
        try await waitUntil { !call.busy }
        XCTAssertEqual(call.issue, VisualQuestion.checkReceipt)
        XCTAssertEqual(call.recent.first?.cleanEnd, true)
        XCTAssertNil(call.visual.photo)
        XCTAssertNil(call.visual.delivered)
        XCTAssertTrue(call.visual.question.isEmpty)
        XCTAssertEqual(room.cancelled, room.submissions)
        XCTAssertEqual(room.submissions.count, 1)
        call.start(dot, on: signal)
        XCTAssertNil(call.issue)
        call.end()
        try await waitUntil { !call.busy }
        XCTAssertEqual(room.submissions.count, 1)
    }

    func testHangupAfterReceiptDoesNotSuggestCheckingAnUnknownPost() async throws {
        let call = model()
        let room = FakeRoom()
        try await sendDemoPhoto(call, to: room)
        try await waitUntil { call.visual.phase == .waiting }
        XCTAssertNotNil(call.visual.delivered)
        phone.onEnd?(nil)
        try await waitUntil { !call.busy }
        XCTAssertNil(call.issue)
        XCTAssertEqual(call.recent.first?.cleanEnd, true)
        XCTAssertEqual(room.submissions.count, 1)
    }

    func testFailedStopAfterSystemHangupPreservesBothWarnings() async throws {
        let call = model()
        let room = FakeRoom()
        signal.failStop = true
        room.onSubmit = { [phone] in phone.onEnd?(nil) }
        try await sendDemoPhoto(call, to: room)
        try await waitUntil { !call.busy }
        let issue = try XCTUnwrap(call.issue)
        XCTAssertTrue(issue.hasPrefix(VisualQuestion.checkReceipt))
        XCTAssertTrue(issue.contains("통화 종료 응답"))
        XCTAssertEqual(call.recent.first?.cleanEnd, false)
        XCTAssertEqual(room.submissions.count, 1)
    }

    func testNetworkTimeoutKeepsInterruptedPostWarningAfterCallCloses() async throws {
        let peer = self.peer, phone = self.phone
        let call = DotCall(journal: journal, recoveryLimit: .milliseconds(300),
                           permission: { .granted }, makePhone: { phone }, makeMedia: { peer })
        let room = FakeRoom()
        room.onSubmit = {
            peer.connected = false
            // Return a stale receipt when the pending submission is cancelled.
            try? await Task.sleep(for: .seconds(4))
        }
        try await sendDemoPhoto(call, to: room)
        try await waitUntil { call.reconnecting }
        XCTAssertEqual(call.visual.recoveryDetail, VisualQuestion.checkReceipt)
        try await waitUntil { !call.busy }
        XCTAssertTrue(call.issue?.contains("복구 시간") == true)
        XCTAssertTrue(call.issue?.contains(VisualQuestion.checkReceipt) == true)
        XCTAssertNil(call.visual.delivered)
        XCTAssertTrue(call.visual.question.isEmpty)
        XCTAssertEqual(room.cancelled, room.submissions)
        XCTAssertEqual(room.submissions.count, 1)
    }

    func testAudioEstimateRequiresQuietThenTwoRemoteSamples() {
        var gate = IncomingAudioDetector()
        for sample: Double? in [nil, 0.1, 0.1, 0.001, 0.12, nil, 0.06] { XCTAssertFalse(gate.observe(sample)) }
        XCTAssertTrue(gate.observe(0.1))
        XCTAssertFalse(gate.observe(0.2))
        XCTAssertFalse(gate.observe(0.3))
    }
}

extension VoiceTests {
    func testRemoteRestoresOnlySettingsAndRejectsUnknownDurations() throws {
        let name = "DotchaTests." + UUID().uuidString
        let storage = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { storage.removePersistentDomain(forName: name) }
        let original = GlassesRemote(defaults: storage)
        XCTAssertEqual(original.standbyLength, .unlimited)
        XCTAssertNil(original.standbyLength.duration)
        original.standbyLength = .sixty
        let restored = GlassesRemote(defaults: storage)
        XCTAssertEqual(restored.standbyLength, .sixty)
        XCTAssertFalse(restored.armed)
        XCTAssertFalse(restored.autoEnabled)
        XCTAssertNil(restored.pendingReturn)
        XCTAssertNil(restored.expiresAt)
        original.standbyLength = .unlimited
        let unlimited = GlassesRemote(defaults: storage)
        XCTAssertEqual(unlimited.standbyLength, .unlimited)
        XCTAssertFalse(unlimited.armed)
        XCTAssertFalse(unlimited.autoEnabled)
        storage.set(-2, forKey: "standbyMinutes")
        XCTAssertEqual(GlassesRemote(defaults: storage).standbyLength, .unlimited)
    }
}

extension VoiceTests {
    func testPendingMutePreventsDuplicateRequestsAndLateUnmute() async throws {
        let grant = try reservation()
        let call = remoteModel()
        phone.confirmMute = false
        call.start(dot, on: signal, bluetoothName: "Glasses", remoteGrant: grant)
        try await waitUntil { call.visual.armed }
        let staleRecognition = try XCTUnwrap(listener.callback)
        call.toggleMute()
        XCTAssertTrue(call.muted && peer.muted && grant.revoked)
        XCTAssertFalse(call.canListen)
        XCTAssertNil(listener.callback)
        call.toggleMute()
        phone.onMute?(false)
        XCTAssertTrue(peer.muted)
        XCTAssertEqual(call.pendingMute, true)
        XCTAssertEqual(phone.events.filter { $0 == "mute" }.count, 1)
        XCTAssertFalse(phone.events.contains("unmute"))
        staleRecognition(.success("안경으로 확인해 줘"))
        XCTAssertFalse(camera.active)
        phone.onMute?(true)
        XCTAssertNil(call.pendingMute)
        call.toggleMute()
        call.toggleMute()
        XCTAssertEqual(phone.events.filter { $0 == "unmute" }.count, 1)
        XCTAssertFalse(call.canListen)
        XCTAssertTrue(peer.muted)
        phone.onMute?(false)
        XCTAssertTrue(call.canListen)
        XCTAssertFalse(peer.muted)
        XCTAssertFalse(call.visual.handsFree)
        call.end()
        try await waitUntil { !call.busy }
        XCTAssertFalse(call.canListen)
    }

    func testPendingMuteSurvivesHandoffAndIsClearedOnHangup() async throws {
        let call = remoteModel()
        phone.confirmMute = false
        call.start(dot, on: signal)
        try await waitUntil { call.phase == .live }
        peer.connected = false
        try await waitUntil { call.reconnecting }
        XCTAssertFalse(call.canListen)
        call.toggleMute()
        peer.connected = true
        try await waitUntil { call.recoveries == 1 }
        XCTAssertTrue(peer.muted && call.muted)
        XCTAssertFalse(call.canListen)
        let lateMute = phone.onMute
        call.end()
        XCTAssertNil(call.pendingMute)
        try await waitUntil { !call.busy }
        call.start(dot, on: signal)
        try await waitUntil { call.phase == .live }
        lateMute?(true)
        XCTAssertTrue(call.canListen)
        XCTAssertFalse(peer.muted)
        call.end()
        try await waitUntil { !call.busy }
    }
}

extension VoiceTests {
    func testAvatarUsesCumulativeLevelsOnlyWithinSameStream() {
        let now = ContinuousClock.now
        var activity = ConversationActivity()
        let first = VoiceLevels.Energy(stream: "a", total: 2, duration: 20)
        let next = VoiceLevels.Energy(stream: "a", total: 2.02, duration: 20.3)
        let other = VoiceLevels.Energy(stream: "b", total: 2.04, duration: 20.6)
        activity.observe(.init(incomingEnergy: first, micEnergy: first), at: now)
        XCTAssertEqual(activity.expression(at: now, muted: false), .listening(0))
        activity.observe(.init(incomingEnergy: next, micEnergy: next), at: now + .milliseconds(300))
        XCTAssertEqual(activity.expression(at: now + .milliseconds(300), muted: false), .speaking(1))
        activity.observe(.init(incomingEnergy: other, micEnergy: first), at: now + .seconds(1))
        XCTAssertEqual(activity.expression(at: now + .seconds(1), muted: false), .listening(0))
        XCTAssertNil(first.rms(since: first))
        XCTAssertNil(first.rms(since: next))
        XCTAssertNil(next.rms(since: .init(stream: "a", total: 1.5, duration: 10)))
    }

    func testSpeechBridgesShortGapsAndSeparatesMicFromDot() {
        let now = ContinuousClock.now
        var activity = ConversationActivity()
        activity.observe(.init(incoming: .nan, microphone: 0.2), at: now)
        XCTAssertEqual(activity.expression(at: now, muted: false), .listening(1))
        XCTAssertEqual(activity.expression(at: now, muted: true), .muted)
        activity.observe(.init(incoming: 0.2, microphone: 0.2), at: now)
        activity.observe(.init(incoming: 0.001), at: now + .milliseconds(300))
        XCTAssertEqual(activity.expression(at: now + .milliseconds(450), muted: true), .speaking(1))
        XCTAssertEqual(activity.expression(at: now + .milliseconds(600), muted: false), .listening(0))
        activity.started(at: now + .seconds(1))
        XCTAssertEqual(activity.expression(at: now + .seconds(1), muted: false), .speaking(0.55))
        XCTAssertEqual(activity.expression(at: now + .seconds(2), muted: true), .muted)
    }

    func testLiveAvatarUsesOnlyVisibleCallAndResetsAfterInterruption() async throws {
        let call = remoteModel()
        peer.levels = .init(incoming: 0, microphone: 0.2)
        call.start(dot, on: signal)
        try await waitUntil { call.phase == .live && !self.peer.samples.isEmpty }
        XCTAssertEqual(peer.samples.first, false)
        call.showAvatar(true, animateMic: false)
        try await waitUntil { self.peer.samples.count >= 2 }
        XCTAssertEqual(peer.samples.last, false)
        XCTAssertEqual(call.expression, .listening(0))
        call.showAvatar(true)
        try await waitUntil { call.expression == .listening(1) }
        XCTAssertNil(call.estimatedAudio)
        XCTAssertNil(call.firstOutput)
        peer.onOutputStart?(.now)
        XCTAssertEqual(call.expression, .speaking(0.55))
        peer.levels = .init(incoming: 0.2, microphone: 0)
        try await waitUntil { call.expression == .speaking(1) }
        call.toggleMute()
        XCTAssertEqual(call.expression, .speaking(1))
        peer.levels = .init(incoming: 0, microphone: 0.2)
        try await waitUntil { call.expression == .muted }
        XCTAssertEqual(peer.samples.last, false)
        call.toggleMute()
        try await waitUntil { call.expression == .listening(1) }
        call.background()
        let count = peer.samples.count
        peer.onOutputStart?(.now)
        try await Task.sleep(for: .milliseconds(410))
        XCTAssertEqual(peer.samples.count, count)
        XCTAssertEqual(call.expression, .listening(0))
        call.foreground()
        call.showAvatar(true)
        peer.levels = .init(incoming: 0.2)
        try await waitUntil { call.expression == .speaking(1) }
        peer.connected = false
        try await waitUntil { call.expression == .recovering }
        peer.levels = .init()
        peer.connected = true
        try await waitUntil { call.expression == .listening(0) }
        call.end()
        try await waitUntil { !call.busy }
        peer.onOutputStart?(.now)
        XCTAssertEqual(call.expression, .listening(0))
    }

    func testLiveHeaderAtNarrowWidths() throws {
        for large in [false, true] {
            let state: CallExpression = large ? .speaking(0.6) : .listening(0)
            let header = CallPortrait(name: "루나", state: state, animate: false)
                .frame(width: 280).padding(12)
                .background(Color.paper)
                .environment(\.colorScheme, large ? .dark : .light)
                .environment(\.dynamicTypeSize, large ? .accessibility3 : .large)
            let image = try XCTUnwrap(ImageRenderer(content: header).uiImage)
            XCTAssertEqual(image.size.width, 304)
            XCTAssertLessThanOrEqual(image.size.height, 180)
            let snapshot = XCTAttachment(image: image)
            snapshot.name = large ? "DotLargeSpeaking" : "DotListening"
            snapshot.lifetime = .keepAlways
            add(snapshot)
        }
    }

    func testCallArtworkAndReducedMotion() throws {
        func render(_ state: CallExpression, _ time: Double, moving: Bool) throws -> Data {
            let image = ImageRenderer(content: DotVoiceArtwork(size: 106, expression: state,
                                                              seconds: time, moving: moving))
            return try XCTUnwrap(image.uiImage?.pngData())
        }
        for state in [CallExpression.listening(0.8), .speaking(1)] {
            XCTAssertNotEqual(try render(state, 0, moving: true), try render(state, 1, moving: true))
            XCTAssertEqual(try render(state, 0, moving: false), try render(state, 1, moving: false))
        }
        XCTAssertEqual(try render(.speaking(1), 0, moving: false), try render(.speaking(0.2), 1, moving: false))
        XCTAssertNotEqual(try render(.listening(1), 0, moving: false), try render(.speaking(1), 0, moving: false))
    }

    func testPreviewCallExpressions() throws {
        let data = NSMutableData()
        let gif = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, 48, nil))
        CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for i in 0..<48 {
            try autoreleasepool {
                let t = Double(i) / 14
                let level = 0.58 + 0.35 * sin(t * 3.68)
                let preview = HStack(spacing: 10) {
                    ForEach([false, true], id: \.self) { talking in
                        let state: CallExpression = talking ? .speaking(level) : .listening(level)
                        VStack(spacing: 12) {
                            DotVoiceArtwork(size: 120, expression: state, seconds: t, moving: true)
                            Label(state.title, systemImage: state.symbol).font(.subheadline.weight(.medium))
                        }
                    }
                }.padding(20).foregroundStyle(.black).background(.white).environment(\.colorScheme, .light)
                let renderer = ImageRenderer(content: preview)
                let image = try XCTUnwrap(renderer.cgImage)
                CGImageDestinationAddImage(gif, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.07]] as CFDictionary)
            }
        }
        XCTAssertTrue(CGImageDestinationFinalize(gif))
        let preview = XCTAttachment(data: data as Data, uniformTypeIdentifier: UTType.gif.identifier)
        preview.name = "DotExpressions.gif"
        preview.lifetime = .keepAlways
        add(preview)
    }
}
