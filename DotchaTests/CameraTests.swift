import XCTest
@testable import DotGlasses

@MainActor
final class CameraTests: XCTestCase {
    func testPhoneStaysPortraitWithoutRestrictingDuoInnerDisplay() {
        let info = Bundle.main.infoDictionary
        XCTAssertEqual(info?["UISupportedInterfaceOrientations"] as? [String],
                       ["UIInterfaceOrientationPortrait"])
        // Full-screen compatibility mode would scale the app on the inner display.
        XCTAssertNotEqual(info?["UIRequiresFullScreen"] as? Bool, true)
    }

    func testWorkspaceUsesBothSidesOnlyForWideLayouts() {
        let open = CGSize(width: 880, height: 560)
        let fold = CGRect(x: 398, y: 0, width: 24, height: 560)
        XCTAssertEqual(WorkspaceLayout.resolve(size: open, division: fold), .columns)
        XCTAssertEqual(WorkspaceLayout.resolve(size: open, division: nil), .columns)
        XCTAssertEqual(WorkspaceLayout.resolve(size: CGSize(width: 400, height: 610), division: nil), .single)
        XCTAssertEqual(WorkspaceLayout.resolve(size: CGSize(width: 570, height: 300), division: nil), .single)
        XCTAssertEqual(WorkspaceLayout.resolve(size: open, division: fold.offsetBy(dx: 270, dy: 0)), .single)
        XCTAssertEqual(WorkspaceLayout.resolve(size: open, division: fold.offsetBy(dx: -270, dy: 0)), .single)
    }

    func testTallInnerScreenStaysSingleEvenWithKeyboard() {
        let fold = CGRect(x: 0, y: 404, width: 660, height: 20)
        XCTAssertEqual(WorkspaceLayout.resolve(size: CGSize(width: 660, height: 870), division: nil), .single)
        XCTAssertEqual(WorkspaceLayout.resolve(size: CGSize(width: 660, height: 360), division: fold), .single)
    }

    func testShutterDiagnosticsSeparateBatteryAndHeatAndStopAtDisable() {
        let log = CallDiagnostics()
        log.begin()
        let shutter = GlassesShutter()
        shutter.enable(onPress: { XCTFail("No photo expected") }, resume: {},
                       observe: { log.record($0) }, onStatus: { _ in })
        shutter.sessionFailed(.batteryCritical)
        shutter.sessionFailed(.thermalEmergency)
        shutter.disable(session: nil)
        shutter.sessionFailed(.dwaUnavailable)
        XCTAssertEqual(log.entries.suffix(2).map { $0.event.label },
                       [tr("Meta SDK · 배터리 부족 신호"), tr("Meta SDK · 온도 경고")])
        XCTAssertEqual(log.counts.shortPresses, 0)
    }

    func testMetaChannelAcceptsOnlyConfiguredUniversalLink() throws {
        let endpoint = "https://beta.example.org/wearables"
        let url = try XCTUnwrap(URL(string: endpoint + "?code=abc&state=123"))
        XCTAssertTrue(MetaCallback.accepts(url, configured: endpoint))
        XCTAssertFalse(MetaCallback.accepts(url, configured: nil))
        XCTAssertFalse(MetaCallback.accepts(url, configured: "dotglasses://"))
        for other in ["http://beta.example.org/wearables", endpoint + "/extra",
                      "https://beta.example.org.evil.com/wearables", "https://other@beta.example.org/wearables",
                      "https://beta.example.org:444/wearables", "dotglasses://registration"] {
            XCTAssertFalse(MetaCallback.accepts(try XCTUnwrap(URL(string: other)), configured: endpoint))
        }
    }

    func testDeveloperBuildKeepsMetaCustomScheme() throws {
        XCTAssertTrue(MetaCallback.accepts(try XCTUnwrap(URL(string: "dotglasses://registration?state=123")),
                                           configured: "dotglasses://"))
    }

    private func heldCamera(duration: Duration = .seconds(60), owner: UUID = UUID()) throws -> CameraModel {
        let model = CameraModel()
        model.useDemo(true)
        model.mode = .full
        model.glassesID = "a"
        model.backgrounded = true
        let data = try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8))
        model.holdDuration = duration
        model.takeDotPhoto(allowBackground: true, glasses: "a", captureMode: .preview, keepFor: owner) {
            if case .failure(let error) = $0 { XCTFail(error.message) }
        }
        model.receive(data, model.generation)
        XCTAssertEqual(model.phase, .holding)
        XCTAssertTrue(model.mayUseCamera)
        XCTAssertFalse(model.canShoot)
        XCTAssertNil(model.preview)
        XCTAssertNil(model.latest)
        return model
    }

    func testCameraReleaseRequiresStoppedAndBoundsExtraDrainTime() throws {
        XCTAssertEqual(try CameraModel.releasePollDelay(.stopping, elapsed: .zero), .milliseconds(20))
        XCTAssertThrowsError(try CameraModel.releasePollDelay(.started, elapsed: .seconds(4)))
        XCTAssertNotNil(try CameraModel.releasePollDelay(.stopping, elapsed: .seconds(5)))
        XCTAssertThrowsError(try CameraModel.releasePollDelay(.stopping, elapsed: .seconds(8)))
        XCTAssertNil(try CameraModel.releasePollDelay(.stopped, elapsed: .seconds(8)))
    }

    func testTransientStreamResumesWithoutRenewingDeadlineOrTakingPhoto() async throws {
        let model = try heldCamera()
        let trace = try XCTUnwrap(model.currentHold)
        let until = model.holdUntil
        let token = model.generation
        model.recoveryGrace = .milliseconds(40)
        model.checkHeldStream(.waitingForDevice)
        model.checkHeldStream(.starting)
        XCTAssertTrue(model.checkingPreview)
        model.checkHeldStream(.streaming)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertTrue(trace.recovered)
        XCTAssertFalse(model.checkingPreview)
        XCTAssertEqual(model.phase, .holding)
        XCTAssertEqual(model.generation, token)
        XCTAssertEqual(model.holdUntil, until)
        XCTAssertEqual(model.measurements.count, 1)
        model.releasePreview()
        XCTAssertEqual(trace.end, .closed)
    }

    func testRequestDuringRecoveryFiresOnceOnlyAfterStreaming() throws {
        let owner = UUID()
        let model = try heldCamera(owner: owner)
        let trace = try XCTUnwrap(model.currentHold)
        let data = try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8))
        let token = model.generation
        model.checkHeldStream(.starting)
        var shots = [Shot]()
        model.takeDotPhoto(allowBackground: true, glasses: "a", captureMode: .preview, keepFor: owner) {
            if case .success(let shot) = $0 { shots.append(shot) }
        }
        XCTAssertEqual(model.phase, .holding)
        model.checkHeldStream(.streaming)
        model.checkHeldStream(.streaming)
        XCTAssertEqual(model.phase, .shooting)
        model.receive(data, token)
        model.receive(data, token)
        XCTAssertEqual(shots.count, 1)
        XCTAssertTrue(try XCTUnwrap(shots.first).reusedConnection)
        XCTAssertEqual(trace.end, .reused)
        XCTAssertTrue(trace.recovered)
        XCTAssertFalse(trace === model.currentHold)
        model.releasePreview()
    }

    func testTransientFailureTimesOutAndPauseStopsImmediately() async throws {
        let model = try heldCamera()
        let trace = try XCTUnwrap(model.currentHold)
        model.recoveryGrace = .milliseconds(40)
        model.checkHeldStream(.waitingForDevice)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertFalse(model.active)
        XCTAssertEqual(trace.end, .interrupted)
        let other = try heldCamera()
        other.checkHeldStream(.starting)
        other.checkHeldStream(.paused)
        XCTAssertFalse(other.active)
        XCTAssertFalse(other.checkingPreview)
    }

    func testRecoveryCannotFireAfterRemoval() throws {
        let owner = UUID()
        let model = try heldCamera(owner: owner)
        model.checkHeldStream(.starting)
        var failed = 0
        model.takeDotPhoto(allowBackground: true, glasses: "a", captureMode: .preview, keepFor: owner) {
            if case .failure = $0 { failed += 1 }
        }
        model.updateGlasses(battery: 70, linked: true, wear: .doffed, hinge: .unknown)
        model.checkHeldStream(.streaming)
        XCTAssertEqual(failed, 1)
        XCTAssertFalse(model.active)
        XCTAssertEqual(model.measurements.count, 1)
    }

    func testIdlePreviewClosesWithoutAnotherPhoto() async throws {
        let model = try heldCamera(duration: .milliseconds(80))
        let trace = try XCTUnwrap(model.currentHold)
        model.capture()
        XCTAssertEqual(model.phase, .holding)
        try await Task.sleep(for: .milliseconds(220))
        XCTAssertNil(model.holdUntil)
        XCTAssertEqual(trace.end, .expired)
        XCTAssertFalse(model.active)
        XCTAssertFalse(model.mayUseCamera)
        XCTAssertEqual(model.mode, .full)
        XCTAssertEqual(model.measurements.count, 1)
    }

    func testCloseDuringReusedShotFinishesOnlyThatPhoto() throws {
        let owner = UUID()
        let model = try heldCamera(owner: owner)
        let data = try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8))
        let token = model.generation
        var shots = [Shot]()
        model.takeDotPhoto(allowBackground: true, glasses: "a", captureMode: .preview, keepFor: owner) {
            if case .success(let shot) = $0 { shots.append(shot) }
        }
        XCTAssertNil(model.holdUntil)
        XCTAssertEqual(model.phase, .shooting)
        model.releasePreview()
        model.receive(data, token)
        model.receive(data, token)
        XCTAssertEqual(shots.count, 1)
        XCTAssertTrue(try XCTUnwrap(shots.first).reusedConnection)
        XCTAssertFalse(model.active)
        XCTAssertNil(model.holdUntil)
        XCTAssertEqual(model.mode, .full)
    }

    func testHeldCameraRejectsAnotherOwnerAndReleasesOnRemoval() throws {
        let model = try heldCamera()
        var rejected = false
        model.takeDotPhoto(allowBackground: true, glasses: "a", captureMode: .preview, keepFor: UUID()) {
            if case .failure = $0 { rejected = true }
        }
        XCTAssertTrue(rejected)
        XCTAssertFalse(model.active)
        XCTAssertEqual(model.measurements.count, 1)
        let other = try heldCamera()
        other.updateGlasses(battery: 75, linked: true, wear: .doffed, hinge: .unknown)
        XCTAssertFalse(other.active)
        XCTAssertNil(other.holdUntil)
    }

    func testTurningOffRetentionClosesPreviewAndPreventsReopening() throws {
        let defaults = UserDefaults.standard
        let keys = ["handsFreeQuickCapture", "handsFreeKeepCameraOpen", "handsFreePrepareCameraOnStart"]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        for key in keys { defaults.removeObject(forKey: key) }
        let metrics = SessionMetrics()
        XCTAssertFalse(metrics.keepCameraOpen)
        metrics.quickCapture = true
        metrics.keepCameraOpen = true
        XCTAssertFalse(metrics.prepareCameraOnStart)
        metrics.prepareCameraOnStart = true
        XCTAssertTrue(SessionMetrics().prepareCameraOnStart)
        XCTAssertTrue(SessionMetrics().keepCameraOpen)
        let model = try heldCamera()
        metrics.camera = model
        metrics.quickCapture = false
        XCTAssertFalse(metrics.keepCameraOpen)
        XCTAssertFalse(model.active)
        XCTAssertFalse(SessionMetrics().keepCameraOpen)
        XCTAssertFalse(SessionMetrics().prepareCameraOnStart)
    }

    func testIdleFirstPreviewExpiresWithoutPhotoOrManualShutter() async throws {
        let model = CameraModel()
        model.useDemo(true)
        model.mode = .full
        model.glassesID = "a"
        model.backgrounded = true
        model.holdDuration = .milliseconds(80)
        let owner = UUID()
        model.prepareFirstPhoto(glasses: "a", owner: owner)
        XCTAssertFalse(model.active, "An unconfirmed link cannot start a preview")
        model.glassesLinked = true
        model.prepareFirstPhoto(glasses: "a", owner: owner)
        XCTAssertTrue(model.preparingFirstPhoto)
        XCTAssertEqual(model.phase, .holding)
        XCTAssertTrue(model.mayUseCamera)
        XCTAssertFalse(model.takingDotPhoto)
        model.capture()
        XCTAssertFalse(model.canShoot)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertFalse(model.active)
        XCTAssertFalse(model.preparingFirstPhoto)
        XCTAssertFalse(model.mayUseCamera)
        XCTAssertNil(model.holdUntil)
        XCTAssertNil(model.latest)
        XCTAssertNil(model.preview)
        XCTAssertEqual(model.mode, .full)
        XCTAssertTrue(model.measurements.isEmpty)
    }

    private func connected() -> CameraModel {
        let model = CameraModel()
        model.useDemo(true)
        model.start()
        model.respondToPairing(confirm: true)
        return model
    }

    func testNoPhotoBeforeConfirmationAndCancel() {
        let model = CameraModel()
        model.useDemo(true)
        model.start()
        XCTAssertNotNil(model.code)
        model.capture()
        XCTAssertFalse(model.canShoot)
        model.stop()
        model.respondToPairing(confirm: true)
        XCTAssertNil(model.code)
        XCTAssertFalse(model.active)
        XCTAssertNil(model.latest)
        XCTAssertEqual(model.pairing.stage, .stopped)
        XCTAssertEqual(model.pairing.choice, .none)
    }

    func testHotspotFallbackDoesNotShoot() {
        let model = CameraModel()
        model.useDemo(true)
        model.start()
        model.respondToPairing(confirm: false)
        XCTAssertTrue(model.canShoot)
        XCTAssertEqual(model.connectionSummary, "모의 핫스팟 선택")
        XCTAssertEqual(model.pairing.choice, .hotspot)
        XCTAssertEqual(model.pairing.stage, .cancelled)
        XCTAssertNil(model.latest)
        XCTAssertTrue(model.measurements.isEmpty)
    }

    func testChoiceAndPairingArePreservedPerPhotoAndResetOnReconnect() throws {
        let model = connected()
        XCTAssertEqual(model.connectionSummary, "모의 페어링 완료")
        model.capture()
        model.receive(try XCTUnwrap(model.preview?.jpegData(compressionQuality: 0.8)), model.generation)
        model.reviewing = false
        model.stop()
        model.start()
        XCTAssertEqual(model.pairing.choice, .none)
        model.respondToPairing(confirm: false)
        model.capture()
        model.receive(try XCTUnwrap(model.preview?.jpegData(compressionQuality: 0.8)), model.generation)
        model.stop()
        XCTAssertEqual(model.measurements.map(\.pairing.choice), [.hotspot, .aware])
        XCTAssertEqual(model.measurements.map(\.pairing.stage), [.cancelled, .paired])
        model.useDemo(true)
        XCTAssertEqual(model.pairing, CameraPairing())
        XCTAssertTrue(model.measurements.isEmpty)
    }

    func testCancelledAwareAttemptDoesNotImplyHotspotSelection() {
        let model = CameraModel()
        model.phase = .starting
        model.glassesID = "local"
        model.code = "demo"
        model.pairing = CameraPairing(stage: .prompt)
        model.pairing.choose(aware: true)
        model.finishPairing(.cancelled("local"))
        XCTAssertEqual(model.pairing.choice, .aware)
        XCTAssertEqual(model.connectionSummary, "Aware 페어링 취소")
        XCTAssertNil(model.code)
        model.markReady()
        XCTAssertEqual(model.pairing.stage, .cancelled)
        model.stop()
        model.finishPairing(.succeeded("local"))
        XCTAssertEqual(model.pairing.stage, .cancelled)
        model.phase = .starting
        model.pairing = CameraPairing(stage: .waiting)
        model.finishPairing(.cancelled("local"))
        XCTAssertEqual(model.pairing.stage, .waiting)
        model.stop()
    }

    func testReadyFrameAndOtherDeviceResultCannotDismissPendingCode() throws {
        let model = CameraModel()
        model.phase = .starting
        model.glassesID = "local"
        model.code = "demo"
        model.pairing = CameraPairing(stage: .prompt)
        model.armTimeout(90, "timeout")
        let deadline = try XCTUnwrap(model.timeout)
        defer { model.stop() }
        model.markReady()
        model.finishPairing(.succeeded("other"))
        XCTAssertFalse(deadline.isCancelled)
        XCTAssertNotNil(model.code)
        XCTAssertFalse(model.canShoot)
        model.pairing.choose(aware: true)
        model.finishPairing(.succeeded("local"))
        XCTAssertTrue(deadline.isCancelled)
        XCTAssertNil(model.code)
        XCTAssertTrue(model.canShoot)
        XCTAssertEqual(model.connectionSummary, "Aware 페어링 완료")
    }

    func testReadyWithoutPromptDoesNotInferAPairedConnection() {
        let model = CameraModel()
        model.phase = .starting
        model.pairing = CameraPairing(stage: .waiting)
        model.markReady()
        XCTAssertEqual(model.pairing.stage, .noRequest)
        XCTAssertEqual(model.pairing.choice, .none)
        XCTAssertEqual(model.connectionSummary, "새 페어링 요청 없음")
    }

    func testFullDemoDoesNotShowAPreviewBeforeCapture() throws {
        let model = CameraModel()
        model.useDemo(true)
        model.mode = .full
        model.start()
        model.respondToPairing(confirm: true)
        XCTAssertTrue(model.canShoot)
        XCTAssertNil(model.preview)
        XCTAssertNil(model.latest)
        model.capture()
        model.receive(try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.9)), model.generation)
        XCTAssertTrue(model.reviewing)
        XCTAssertEqual(model.latest?.simulated, true)
        XCTAssertNil(model.preview)
        model.stop()
    }

    func testDuplicateAndStaleCallbacks() throws {
        let model = connected()
        let old = model.generation
        let data = try XCTUnwrap(model.preview?.jpegData(compressionQuality: 0.9))
        model.capture()
        model.stop()
        model.start()
        model.respondToPairing(confirm: true)
        model.capture()
        model.capture()
        model.receive(data, old)
        XCTAssertNil(model.latest)
        model.receive(data, model.generation)
        model.receive(data, model.generation)
        XCTAssertEqual(model.measurements.count, 1)
        XCTAssertEqual(model.latest?.data, data)
        XCTAssertTrue(model.reviewing)
        XCTAssertFalse(model.canShoot)
        model.stop()
    }

    func testMalformedDataAndRetry() {
        let model = connected()
        model.capture()
        model.receive(Data([0,1]), model.generation)
        XCTAssertFalse(model.active)
        XCTAssertNotNil(model.issue)
        XCTAssertNil(model.latest)
        XCTAssertEqual(model.measurements.count, 1)
        XCTAssertNil(model.measurements.first?.time)
        model.start()
        XCTAssertNil(model.issue)
        XCTAssertNotNil(model.code)
        model.stop()
    }

    func testTimeoutClosesSession() async throws {
        let model = connected()
        model.capture()
        model.armTimeout(0, "timeout")
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(model.issue, "timeout")
        XCTAssertFalse(model.active)
        XCTAssertNil(model.latest)
    }

    func testPermissionFailureAndDisconnect() {
        let model = CameraModel()
        model.useDemo(true)
        model.start()
        model.fail("권한 거부")
        XCTAssertNil(model.code)
        model.start()
        model.respondToPairing(confirm: true)
        XCTAssertTrue(model.canShoot)
        model.fail("연결 끊김")
        XCTAssertNil(model.preview)
        XCTAssertFalse(model.canShoot)
    }
}

#if targetEnvironment(simulator)
import MWDATCore
import MWDATMockDevice

extension CameraTests {
    func testDATPhotoFromMockGlasses() async throws {
        let model = CameraModel()
        model.configure()
        XCTAssertTrue(model.configured)
        let kit = MockDeviceKit.shared
        kit.enable()
        let glasses = try kit.pairGlasses(model: .rayBanMeta)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("fixture.jpg")
        let jpeg = try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.94))
        try jpeg.write(to: file)
        defer {
            model.stop()
            model.observers.forEach { $0.cancel() }
            try? FileManager.default.removeItem(at: file)
        }
        glasses.services.cameraCapture.setCapturedPhoto(fileURL: file)
        let bars = try XCTUnwrap(Bundle(for: CameraTests.self).url(forResource: "ColorBars", withExtension: "mp4"))
        glasses.services.camera.setCameraFeed(fileURL: bars)
        glasses.services.camera.setCapturedImage(fileURL: file)
        glasses.powerOn()
        glasses.unfold()
        glasses.don()
        for _ in 0..<100 {
            if model.registered, let id = model.glassesID,
               Wearables.shared.deviceForIdentifier(id)?.linkState == .connected { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(model.registered)
        XCTAssertNotNil(model.selector?.activeDevice)
        XCTAssertEqual(model.glassesID, model.selector?.activeDevice)
        // Mimic a missed reconnect while the SDK still selects the same glasses.
        let generation = model.deviceGeneration
        model.glassesLinked = false
        model.refreshStandbyDevice(renewListener: true)
        XCTAssertTrue(model.glassesLinked == true)
        XCTAssertNotEqual(model.deviceGeneration, generation)
        let renewed = model.deviceGeneration
        model.glassesLinked = false
        model.refreshStandbyDevice(renewListener: false)
        XCTAssertTrue(model.glassesLinked == true)
        XCTAssertEqual(model.deviceGeneration, renewed)
        for mode in [CaptureMode.preview, .full] {
            model.mode = mode
            model.start()
            for _ in 0..<150 {
                if model.canShoot || model.issue != nil { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTAssertTrue(model.canShoot, model.issue ?? model.message)
            if mode == .preview { XCTAssertNotNil(model.preview) }
            model.capture()
            for _ in 0..<100 {
                if model.latest != nil || model.issue != nil { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTAssertNotNil(model.latest, model.issue ?? model.message)
            XCTAssertTrue(model.reviewing)
            XCTAssertEqual(model.measurements.first?.mode, mode)
            let session = model.session
            model.stop()
            model.reviewing = false
            model.latest = nil
            for _ in 0..<50 {
                if session?.state == .stopped { break }
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        XCTAssertEqual(model.measurements.count, 2)
        // M6 must use the selected glasses, even when a new camera session starts in the background.
        model.backgrounded = true
        if let id = model.glassesID {
            for mode in [CaptureMode.full, .preview, .preview, .full] {
                let original = model.mode
                let count = model.measurements.count
                var outcome: Result<Shot, VoiceFailure>?
                model.takeDotPhoto(allowBackground: true, glasses: id, captureMode: mode) {
                    XCTAssertNil(outcome)
                    outcome = $0
                }
                XCTAssertEqual(model.mode, mode)
                XCTAssertFalse(model.matchesRequestedGlasses("different-identifier"))
                XCTAssertFalse(model.matchesRequestedGlasses(nil))
                for _ in 0..<200 {
                    if outcome != nil { break }
                    try await Task.sleep(for: .milliseconds(100))
                }
                switch outcome {
                case .success(let shot): XCTAssertFalse(shot.data.isEmpty)
                case .failure(let error): XCTFail(error.message)
                case nil: XCTFail("Timed out waiting for the selected glasses")
                }
                XCTAssertEqual(model.measurements.count, count + 1)
                XCTAssertEqual(model.measurements.first?.mode, mode)
                XCTAssertEqual(model.mode, original)
                XCTAssertNil(model.latest)
                XCTAssertNil(model.preview)
                XCTAssertNil(model.requestedGlassesID)
                XCTAssertFalse(model.mayUseCamera)
                try await model.waitForCameraRelease()
                XCTAssertFalse(model.active)
            }
            try await checkHeldHandsFree(model)
            try await checkPhysicalShutter(model, input: glasses.services.input)
        } else { XCTFail("Missing selected glasses") }
        await kit.disable()
    }

    private func checkPhysicalShutter(_ model: CameraModel, input: any MockInputKit) async throws {
        let defaults = UserDefaults.standard
        let keys = ["handsFreeQuickCapture", "handsFreeKeepCameraOpen", "handsFreePrepareCameraOnStart", "handsFreeSendWithShutter"]
        let saved = keys.map { defaults.object(forKey: $0) }
        let listener = FakeListener()
        let room = FakeRoom()
        let visual = VisualQuestion(continuous: listener)
        defer {
            visual.end()
            for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) }
        }
        model.backgrounded = false
        visual.metrics.quickCapture = true
        visual.metrics.keepCameraOpen = true
        visual.metrics.prepareCameraOnStart = false
        visual.metrics.sendWithShutter = true
        visual.begin(PersonalDot(workspace: "workspace", id: "dot", thread: "thread", name: "Dot"), on: room)
        XCTAssertFalse(visual.shutterReady)
        visual.startHandsFree(model, bluetooth: true, muted: false)
        model.backgrounded = true
        for _ in 0..<120 {
            if model.shutter.status != .connecting { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(model.phase, .buttonStandby)
        XCTAssertNil(model.camera)
        XCTAssertEqual(model.shutter.status, .ready)
        XCTAssertTrue(visual.shutterReady)
        guard model.shutter.status == .ready else { return }
        input.capture(pressType: .hold)
        input.capture(pressType: .doublePress)
        input.select(source: .captouch)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(room.uploads.isEmpty)
        XCTAssertTrue(visual.metrics.photos.isEmpty)
        let log = visual.metrics.diagnostics
        XCTAssertEqual(log.counts.shortPresses, 0)
        // Pause the speech listener's restart to exercise the real button gate.
        listener.delayStart = true
        listener.callback?(.success(""))
        XCTAssertFalse(visual.armed)
        input.capture(pressType: .shortPress)
        for _ in 0..<40 {
            if log.counts.shortPresses > 0 && listener.ready != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(log.counts.skipped[.preparing], 1)
        XCTAssertTrue(visual.metrics.photos.isEmpty)
        XCTAssertTrue(room.uploads.isEmpty)
        listener.delayStart = false
        try XCTUnwrap(listener.ready)()
        XCTAssertTrue(visual.armed)
        let session = model.generation
        for count in 1...2 {
            let late = try XCTUnwrap(listener.callback)
            input.capture(pressType: .shortPress)
            input.capture(pressType: .shortPress)
            for _ in 0..<200 {
                if !visual.handsFree || (visual.sentCount == count && visual.armed) { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTAssertEqual(visual.sentCount, count, visual.status)
            guard visual.sentCount == count else { return }
            late(.success("안경으로 확인해줘"))
            XCTAssertEqual(room.uploads.count, count)
            XCTAssertEqual(room.submissions, room.uploads)
            XCTAssertEqual(room.questions.last, tr("사진에서 보이는 내용을 한국어로 짧게 설명해 줘."))
            XCTAssertEqual(model.generation, session)
            XCTAssertEqual(model.phase, .holding)
            XCTAssertEqual(visual.metrics.photos.first?.reusedConnection, count == 2)
            XCTAssertEqual(visual.metrics.photos.first?.fromShutter, true)
            XCTAssertEqual(room.primed, room.uploads)
            XCTAssertTrue(visual.recognitionEvents.contains { $0.stage == .shutter })
        }
        XCTAssertEqual(log.counts.requests, 2)
        XCTAssertEqual(log.counts.received, 2)
        XCTAssertEqual(log.counts.accepted, 2)
        XCTAssertFalse(log.report.contains("workspace"))
        XCTAssertFalse(log.report.contains(tr("사진에서 보이는 내용을 한국어로 짧게 설명해 줘.")))
        // A pause after two photos must only restore the button. Discard any press
        // during the interruption, even when the phone remains in the background.
        model.checkHeldStream(.paused)
        XCTAssertEqual(model.shutter.status, .paused)
        XCTAssertFalse(visual.shutterReady)
        XCTAssertTrue(visual.recognitionEvents.contains { $0.stage == .shutterPaused })
        input.capture(pressType: .shortPress)
        for _ in 0..<150 {
            if model.shutter.status == .ready { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(model.shutter.status, .ready)
        XCTAssertTrue(visual.shutterReady)
        XCTAssertNotEqual(model.generation, session)
        XCTAssertTrue(log.entries.contains { if case .retry = $0.event { true } else { false } })
        XCTAssertEqual(log.counts.requests, 2)
        XCTAssertEqual(model.phase, .buttonStandby)
        XCTAssertNil(model.camera)
        XCTAssertEqual(visual.metrics.photos.count, 2)
        XCTAssertEqual(room.uploads.count, 2)
        XCTAssertEqual(room.submissions.count, 2)
        input.capture(pressType: .shortPress)
        for _ in 0..<230 {
            if !visual.handsFree || (visual.sentCount == 3 && visual.armed) { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(visual.sentCount, 3, visual.status)
        XCTAssertEqual(visual.metrics.photos.first?.fromShutter, true)
        XCTAssertEqual(room.uploads.count, 3)
        XCTAssertEqual(room.uploads, room.submissions)
        XCTAssertEqual(model.phase, .holding)
        visual.metrics.sendWithShutter = false
        XCTAssertEqual(model.shutter.status, .off)
        XCTAssertFalse(visual.shutterReady)
        input.capture(pressType: .shortPress)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(visual.metrics.photos.count, 3)
        XCTAssertTrue(visual.armed)
        // Back to input-only standby, with quick capture disabled. This
        // request must close the camera and rearm buttons without a preview.
        visual.metrics.quickCapture = false
        visual.metrics.sendWithShutter = true
        for _ in 0..<120 {
            if model.shutter.status != .connecting { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(model.shutter.status, .ready)
        XCTAssertTrue(visual.shutterReady)
        input.capture(pressType: .shortPress)
        for _ in 0..<230 {
            if !visual.handsFree || (visual.sentCount == 4 && visual.armed && model.shutter.status == .ready) { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(visual.sentCount, 4, visual.status)
        XCTAssertEqual(visual.metrics.photos.first?.captureMode, .full)
        XCTAssertEqual(model.phase, .buttonStandby)
        XCTAssertNil(model.camera)
        XCTAssertEqual(model.shutter.status, .ready)
        XCTAssertTrue(visual.shutterReady)
        visual.muted()
        XCTAssertEqual(model.shutter.status, .off)
        XCTAssertFalse(visual.shutterReady)
        XCTAssertFalse(model.active)
        input.capture(pressType: .shortPress)
        visual.end()
        input.capture(pressType: .shortPress)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(room.uploads.count, 4)
        XCTAssertEqual(room.uploads, room.submissions)
        XCTAssertFalse(model.active)
        try await model.waitForCameraRelease()
    }

    private func checkHeldHandsFree(_ model: CameraModel) async throws {
        let defaults = UserDefaults.standard
        let keys = ["handsFreeQuickCapture", "handsFreeKeepCameraOpen", "handsFreePrepareCameraOnStart"]
        let saved = keys.map { defaults.object(forKey: $0) }
        let listener = FakeListener()
        let room = FakeRoom()
        let visual = VisualQuestion(continuous: listener)
        defer {
            visual.end()
            for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) }
        }
        visual.metrics.quickCapture = true
        visual.metrics.keepCameraOpen = true
        visual.metrics.prepareCameraOnStart = false
        model.backgrounded = false
        visual.begin(PersonalDot(workspace: "workspace", id: "dot", thread: "thread", name: "Dot"), on: room)
        visual.startHandsFree(model, bluetooth: true, muted: false)
        model.backgrounded = true
        XCTAssertFalse(model.active)
        var firstSession: UUID?
        var previousDeadline: ContinuousClock.Instant?
        for count in 1...2 {
            let command = try XCTUnwrap(listener.callback)
            command(.success("안경으로 확인해줘"))
            command(.success("안경으로 확인해줘"))
            for _ in 0..<240 {
                if !visual.handsFree || (visual.sentCount == count && visual.armed) { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTAssertEqual(visual.sentCount, count, visual.status)
            XCTAssertEqual(room.uploads.count, count)
            XCTAssertEqual(room.uploads, room.submissions)
            XCTAssertEqual(model.phase, .holding)
            XCTAssertNil(model.previewShotListener)
            XCTAssertNil(model.preview)
            XCTAssertNil(model.latest)
            let deadline = try XCTUnwrap(model.holdUntil)
            if let previousDeadline { XCTAssertGreaterThan(deadline, previousDeadline) }
            if let firstSession { XCTAssertEqual(model.generation, firstSession) }
            firstSession = model.generation
            previousDeadline = deadline
            let row = try XCTUnwrap(visual.metrics.photos.first)
            XCTAssertEqual(row.reusedConnection, count == 2)
            XCTAssertFalse(row.usedPrewarm)
            XCTAssertNotNil(row.hold)
            XCTAssertNil(row.hold?.end)
            XCTAssertEqual(room.primed, room.uploads)
            if count == 2 { XCTAssertEqual(visual.metrics.photos[1].hold?.end, .reused) }
        }
        let size = visual.metrics.size
        XCTAssertEqual(visual.metrics.photos(for: .preview, size: size).count, 1)
        XCTAssertEqual(visual.metrics.photos(for: .preview, size: size, reused: true).count, 1)
        visual.muted()
        XCTAssertFalse(visual.handsFree)
        XCTAssertFalse(model.active)
        XCTAssertNil(model.holdUntil)
        try await model.waitForCameraRelease()

        // Use the real SDK mock to exercise both races with the first frame.
        visual.metrics.prepareCameraOnStart = true
        let dot = PersonalDot(workspace: "workspace", id: "dot", thread: "thread", name: "Dot")
        for waitForFirstFrame in [true, false] {
            model.backgrounded = false
            let grant = try XCTUnwrap(RemoteHandsFree(dot: dot, camera: model, mediaUID: "port", device: "Glasses"))
            visual.begin(dot, on: room, remoteGrant: grant)
            model.backgrounded = true
            let shots = model.measurements.count
            let sent = room.uploads.count
            visual.startHandsFree(model, bluetooth: true, muted: false, automatic: grant)
            XCTAssertTrue(model.preparingFirstPhoto)
            let session = model.generation
            if waitForFirstFrame {
                for _ in 0..<210 {
                    if !model.active || model.phase == .holding { break }
                    try await Task.sleep(for: .milliseconds(100))
                }
                XCTAssertEqual(model.phase, .holding)
                XCTAssertNotNil(model.holdUntil)
            } else {
                XCTAssertEqual(model.phase, .permission)
            }
            XCTAssertFalse(model.takingDotPhoto)
            XCTAssertNil(model.previewShotListener)
            XCTAssertNil(model.preview)
            XCTAssertEqual(model.measurements.count, shots)
            XCTAssertEqual(room.uploads.count, sent)
            let command = try XCTUnwrap(listener.callback)
            command(.success("안경으로 확인해줘"))
            command(.success("안경으로 확인해줘"))
            for _ in 0..<240 {
                if !visual.handsFree || (visual.sentCount == 1 && visual.armed) { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTAssertEqual(visual.sentCount, 1, visual.status)
            XCTAssertEqual(model.generation, session)
            XCTAssertEqual(model.measurements.count, shots + 1)
            XCTAssertEqual(room.uploads.count, sent + 1)
            XCTAssertEqual(room.uploads, room.submissions)
            XCTAssertEqual(visual.metrics.photos.first?.reusedConnection, waitForFirstFrame)
            XCTAssertEqual(visual.metrics.photos.first?.usedPrewarm, waitForFirstFrame)
            XCTAssertEqual(model.phase, .holding)
            XCTAssertFalse(model.preparingFirstPhoto)
            visual.end()
            XCTAssertFalse(model.active)
            try await model.waitForCameraRelease()
        }
    }
}
#endif

extension CameraTests {
    @MainActor func testDashboardBatteryNeverCarriesOverWhenDeviceIsLost() {
        let camera = CameraModel()
        camera.updateBattery(43, linked: true)
        XCTAssertEqual(camera.glassesBattery, 43)
        camera.updateBattery(55, linked: false)
        XCTAssertNil(camera.glassesBattery)
        camera.updateBattery(101, linked: true)
        XCTAssertNil(camera.glassesBattery)
        camera.updateBattery(0, linked: true)
        XCTAssertEqual(camera.glassesBattery, 0)
        camera.clearDeviceListener()
        XCTAssertNil(camera.glassesLinked)
        XCTAssertNil(camera.glassesBattery)
    }
}
