import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import DotGlasses

@MainActor final class FakeListener: CommandListener {
    var callback: ((Result<String, VoiceFailure>) -> Void)?
    var ready: (@MainActor () -> Void)?
    var delayStart = false
    func listen(onReady: @escaping @MainActor () -> Void,
                _ callback: @escaping (Result<String, VoiceFailure>) -> Void) {
        self.callback = callback
        ready = onReady
        if !delayStart { onReady() }
    }
    func stop() { callback = nil; ready = nil }
}

@MainActor private final class TestCues: HandsFreeCuePlaying {
    var played: [HandsFreeSounds.Cue] = []
    func play(_ cue: HandsFreeSounds.Cue) { played.append(cue) }
    func stop() {}
}

@MainActor final class FakeRoom: VisualTransport {
    var primed = [UUID]()
    func primePhotoLookup(_ dot: PersonalDot, id: UUID, expires: Date) {
        XCTAssertEqual(dot.id, "dot")
        XCTAssertGreaterThan(expires, .now)
        XCTAssertFalse(uploads.contains(id))
        primed.append(id)
    }
    var validations = [UUID]()
    var validationFailure = false
    var validationDelay: Duration?
    var uploads = [UUID]()
    var submissions = [UUID]()
    var questions = [String]()
    var cancelled = [UUID]()
    var fail = false
    var unknownReceipt = false
    var attachmentConfirmed = true
    var onUpload: (() -> Void)?
    var onSubmit: (() async -> Void)?
    var onReply: (() -> Void)?
    func upload(_ jpeg: Data, to dot: PersonalDot, id: UUID, expires: Date?) async throws -> RoomPhoto {
        XCTAssertEqual(dot.id, "dot")
        XCTAssertEqual(Array(jpeg.prefix(3)), [255, 216, 255])
        validations.append(id)
        if let validationDelay { try await Task.sleep(for: validationDelay) }
        if validationFailure { throw VoiceFailure("대화방 확인 실패") }
        uploads.append(id)
        onUpload?()
        return RoomPhoto(room: "room", file: "file")
    }
    func submit(_ photo: RoomPhoto, question: String, to dot: PersonalDot, id: UUID, expires: Date?) async throws -> PhotoReceipt {
        submissions.append(id)
        questions.append(question)
        await onSubmit?()
        if unknownReceipt { throw UnknownPhotoReceipt() }
        if fail { throw VoiceFailure("미확인") }
        return PhotoReceipt(room: "room", id: "m1", confirmed: attachmentConfirmed)
    }
    func reply(after receipt: PhotoReceipt, from dot: PersonalDot, id: UUID) async throws -> PhotoReply {
        onReply?()
        return PhotoReply(text: "답변", linked: true)
    }
    func cancelPhoto(_ id: UUID) { cancelled.append(id) }
}

@MainActor final class VisualTests: XCTestCase {
    let dot = PersonalDot(workspace: "workspace", id: "dot", thread: "thread", name: "Dot")
    private let room = FakeRoom()
    private let listener = FakeListener()
    private let camera = CameraModel()

    private func makeVisual() -> VisualQuestion {
        camera.useDemo(true)
        let visual = VisualQuestion(pollDelay: .milliseconds(5), confirmationLimit: .milliseconds(40), speech: listener)
        visual.begin(dot, on: room)
        return visual
    }

    private func waitFor(_ condition: () -> Bool) async throws {
        let limit = ContinuousClock.now + .seconds(6)
        while !condition() {
            guard ContinuousClock.now < limit else { throw VoiceFailure("test timed out") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func enterReview(_ visual: VisualQuestion, simulated: Bool = true) throws {
        visual.capture(camera)
        let data = try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8))
        camera.simulated = simulated
        camera.receive(data, camera.generation)
        XCTAssertEqual(visual.phase, .review)
    }

    func testKoreanRequestsAndNegation() {
        XCTAssertEqual(KoreanCommand.classify("안경으로 유통기한 읽어 줘."), .capture)
        XCTAssertEqual(KoreanCommand.classify("지금 내가 보고 있는 거 설명해줘"), .capture)
        XCTAssertEqual(KoreanCommand.classify("지금 보이는 게 마음에 들어"), .ignore)
        XCTAssertEqual(KoreanCommand.classify("안경으로 찍지 말고 설명해 줘"), .ignore)
        XCTAssertEqual(KoreanCommand.classify("이거 읽어 줘"), .confirm)
        XCTAssertEqual(KoreanCommand.classify("안경으로 뭐가 보여?"), .confirm)
    }

    func testUnclearCommandExpiresWithoutCapture() async throws {
        let v = makeVisual()
        v.listen(camera: camera, sendOnce: true)
        listener.callback?(.success("이거 읽어줘"))
        XCTAssertEqual(v.phase, .clarify)
        try await waitFor { v.phase == .ready }
        XCTAssertFalse(camera.active)
        XCTAssertTrue(room.uploads.isEmpty)
    }

    func testMutedOrStaleCommandDoesNotStartCamera() {
        let v = makeVisual()
        v.listen(camera: camera, sendOnce: true)
        let callback = listener.callback
        v.muted()
        callback?(.success("안경으로 유통기한 읽어줘"))
        XCTAssertFalse(camera.active)
        XCTAssertEqual(v.phase, .ready)
        XCTAssertTrue(room.uploads.isEmpty)
    }

    func testVoiceOneShotConsentDoesNotCarryOver() async throws {
        let v = makeVisual()
        v.listen(camera: camera, sendOnce: true)
        let callback = listener.callback
        callback?(.success("안경으로 유통기한 읽어줘"))
        callback?(.success("안경으로 다시 읽어줘"))
        let bytes = try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8))
        camera.simulated = false // Exercise physical-photo policy with a local fixture.
        camera.receive(bytes, camera.generation)
        try await waitFor { v.phase == .delivered }
        XCTAssertEqual(room.questions, ["안경으로 유통기한 읽어줘"])
        camera.useDemo(true)
        v.cancel()
        try enterReview(v, simulated: false)
        XCTAssertEqual(room.uploads.count, 1)
        v.cancel()
    }

    func testReviewExplainsBlankAndOversizedQuestionsWithoutSending() throws {
        let v = makeVisual()
        XCTAssertNil(v.questionIssue)
        try enterReview(v)
        let shotID = try XCTUnwrap(v.photo?.id)
        v.updateQuestion("  \n ", for: shotID)
        XCTAssertNotNil(v.questionIssue)
        XCTAssertFalse(v.canSend)
        v.send()
        v.updateQuestion(" " + String(repeating: "👓", count: 1000) + " ", for: shotID)
        XCTAssertTrue(v.canSend)
        XCTAssertNil(v.questionIssue)
        v.updateQuestion(v.question + "?", for: shotID)
        XCTAssertTrue(v.questionIssue?.contains("길어요") == true)
        XCTAssertFalse(v.canSend)
        v.send()
        XCTAssertEqual(v.phase, .review)
        XCTAssertTrue(room.uploads.isEmpty)
        v.cancel()
        XCTAssertNil(v.questionIssue)
    }

    func testReviewPreservesCameraAndPostsOnce() async throws {
        let v = makeVisual()
        let old = Shot(image: CameraModel.example(), data: Data(), elapsed: 0, simulated: true)
        camera.latest = old
        try enterReview(v)
        XCTAssertEqual(camera.latest?.id, old.id)
        XCTAssertFalse(camera.reviewing)
        XCTAssertFalse(camera.active)
        XCTAssertEqual(camera.mode, .preview)
        XCTAssertTrue(room.uploads.isEmpty)
        let shotID = try XCTUnwrap(v.photo?.id)
        v.updateQuestion("   ", for: shotID)
        v.sendReview(shotID)
        XCTAssertEqual(v.phase, .review)
        v.updateQuestion("유통기한?", for: shotID)
        v.sendReview(shotID)
        v.sendReview(shotID)
        try await waitFor { v.phase == .delivered }
        XCTAssertEqual(room.uploads.count, 1)
        XCTAssertEqual(room.uploads, room.submissions)
        XCTAssertEqual(room.questions, ["유통기한?"])
        XCTAssertEqual(v.reply?.text, "답변")
        XCTAssertNotNil(v.arrival)
        XCTAssertNotNil(v.delivered)
        XCTAssertTrue(v.attachmentConfirmed)
        XCTAssertNil(v.photo)
    }

    func testInterruptedReviewIgnoresStaleKeyboardAndButtonsAcrossPhotos() throws {
        let v = makeVisual()
        for background in [true, false] {
            try enterReview(v)
            let old = try XCTUnwrap(v.photo?.id)
            v.updateQuestion("첫 번째 질문", for: old)
            if background {
                v.background()
            } else {
                v.pauseForRecovery()
                XCTAssertEqual(v.recoveryDetail, v.status)
                v.resumeAfterRecovery()
            }
            v.updateQuestion("나중에 확정된 글자", for: old)
            XCTAssertEqual(v.phase, .ready)
            XCTAssertNil(v.photo)
            XCTAssertTrue(v.question.isEmpty)
            XCTAssertFalse(v.canSend)
            XCTAssertTrue(v.status.contains("사진과 질문은 보내지 않았어요"))
            try enterReview(v)
            let next = try XCTUnwrap(v.photo?.id)
            XCTAssertTrue(v.status.isEmpty)
            v.updateQuestion("새 질문", for: next)
            v.updateQuestion("이전 질문", for: old)
            v.sendReview(old)
            v.discardReview(old)
            XCTAssertEqual(v.photo?.id, next)
            XCTAssertEqual(v.question, "새 질문")
            XCTAssertTrue(v.canSend)
            XCTAssertTrue(room.uploads.isEmpty && room.submissions.isEmpty)
            v.discardReview(next)
            XCTAssertEqual(v.phase, .ready)
        }
    }

    func testCancelAndLatePhoto() throws {
        let v = makeVisual()
        v.capture(camera)
        let old = camera.generation
        v.capture(camera)
        XCTAssertEqual(old, camera.generation)
        v.background()
        camera.receive(try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.7)), old)
        XCTAssertFalse(camera.active)
        XCTAssertEqual(v.phase, .ready)
        XCTAssertNil(v.photo)
        XCTAssertTrue(room.uploads.isEmpty)
    }

    func testEndDuringUploadPreventsPost() async throws {
        let v = makeVisual()
        try enterReview(v)
        room.onUpload = { [weak v] in v?.end() }
        v.send()
        try await waitFor { !self.room.uploads.isEmpty }
        XCTAssertNil(v.destination)
        XCTAssertTrue(room.submissions.isEmpty)
        XCTAssertEqual(room.cancelled, room.uploads)
    }

    func testLateReplyAfterHangupDiscarded() async throws {
        let v = makeVisual()
        try enterReview(v)
        room.onReply = { [weak v] in v?.end() }
        v.send()
        try await waitFor { v.destination == nil }
        XCTAssertNil(v.reply)
        XCTAssertNil(v.photo)
    }

    func testPostFailureNeverRetries() async throws {
        let v = makeVisual()
        try enterReview(v)
        room.fail = true
        v.send()
        try await waitFor { v.phase == .failed }
        let error = v.status
        v.pauseForRecovery()
        v.resumeAfterRecovery()
        XCTAssertEqual(v.phase, .failed)
        XCTAssertEqual(v.status, error)
        v.send()
        XCTAssertNil(v.delivered)
        XCTAssertEqual(room.submissions.count, 1)
        XCTAssertEqual(room.uploads.count, 1)
        XCTAssertNotNil(Bundle.main.url(forResource: "Visual", withExtension: "js"))
    }
}

extension VisualTests {
    func testHandsFreeVoiceOffDoesNotEndCall() throws {
        let v = makeHandsFree()
        let callback = try XCTUnwrap(listener.callback)
        callback(.success("핸즈프리 꺼 줘."))
        callback(.success("안경으로 메뉴 읽어 줘"))
        XCTAssertFalse(v.handsFree)
        XCTAssertEqual(v.destination, dot)
        XCTAssertFalse(camera.active)
        XCTAssertNil(listener.callback)
    }

    func testTransferDetailDecodingWithAndWithoutResourceTiming() throws {
        let data = Data(#"{"room":"r","file":"f","timing":{"auth":0.2,"profile":0.4,"parallel":true,"transfer":6.48,"detail":{"headers":6.4,"beforeRequest":0.1,"firstByte":6.27,"body":0.079,"validation":0.001}}}"#.utf8)
        let file = try JSONDecoder().decode(RoomPhoto.self, from: data)
        XCTAssertEqual(file.timing?.detail?.firstByte, 6.27)
        XCTAssertEqual(file.timing?.detail?.beforeRequest, 0.1)
        let post = Data(#"{"room":"r","id":"m","confirmed":true,"timing":{"auth":0.2,"profile":0.4,"parallel":true,"transfer":4.07,"detail":{"headers":4,"body":0.06,"validation":0.01}}}"#.utf8)
        let message = try JSONDecoder().decode(PhotoReceipt.self, from: post)
        XCTAssertTrue(message.confirmed)
        XCTAssertNil(message.timing?.detail?.firstByte)
        XCTAssertEqual(message.timing?.detail?.body, 0.06)
        XCTAssertEqual(message.timing?.detail?.validation, 0.01)
    }

    func testOptimizedJPEGKeepsSizeAndNeverIncreasesPayload() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let pixels = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 900), format: format).image { ctx in
            for i in 0..<15000 {
                UIColor(hue: CGFloat(i % 13) / 13, saturation: 0.8, brightness: 0.9, alpha: 1).setFill()
                ctx.fill(CGRect(x: i % 150 * 8, y: i / 150 * 9, width: 7, height: 8))
            }
        }
        let source = try XCTUnwrap(pixels.jpegData(compressionQuality: 0.95))
        let original = await VisualQuestion.jpeg(source)
        let optimized = await VisualQuestion.jpeg(source, optimize: true)
        let baseline = try XCTUnwrap(original)
        let sent = try XCTUnwrap(optimized)
        XCTAssertGreaterThan(baseline.data.count, 96 * 1024)
        XCTAssertLessThanOrEqual(sent.data.count, baseline.data.count)
        XCTAssertEqual(sent.savedBytes, baseline.data.count - sent.data.count)
        let decoded = try XCTUnwrap(UIImage(data: sent.data)?.cgImage)
        XCTAssertEqual(decoded.width, 1200)
        XCTAssertEqual(decoded.height, 900)
    }

    func testUploadImageUprightDownsampledAndNoOriginalMetadata() async throws {
        let source = NSMutableData()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let pixels = UIGraphicsImageRenderer(size: CGSize(width: 2000, height: 1000), format: format)
            .image { $0.fill(CGRect(x: 0, y: 0, width: 2000, height: 1000)) }
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(source, UTType.jpeg.identifier as CFString, 1, nil))
        let properties: [CFString: Any] = [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 1.0, kCGImagePropertyGPSLatitudeRef: "N"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "private"]
        ]
        CGImageDestinationAddImage(destination, try XCTUnwrap(pixels.cgImage), properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let smaller = await VisualQuestion.jpeg(source as Data, size: .compact)
        let compact = try XCTUnwrap(CGImageSourceCreateWithData(try XCTUnwrap(smaller).data as CFData, nil))
        let reduced = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(compact, 0, nil) as? [CFString: Any])
        XCTAssertEqual(reduced[kCGImagePropertyPixelWidth] as? Int, 640)
        XCTAssertEqual(reduced[kCGImagePropertyPixelHeight] as? Int, 1280)
        XCTAssertNil(reduced[kCGImagePropertyGPSDictionary])
        XCTAssertNil((reduced[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifUserComment])
        let converted = await VisualQuestion.jpeg(source as Data)
        let image = try XCTUnwrap(CGImageSourceCreateWithData(try XCTUnwrap(converted).data as CFData, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any])
        XCTAssertEqual(props[kCGImagePropertyPixelWidth] as? Int, 800)
        XCTAssertEqual(props[kCGImagePropertyPixelHeight] as? Int, 1600)
        XCTAssertNil(props[kCGImagePropertyGPSDictionary])
        XCTAssertNil((props[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifUserComment])
    }

    private func makeHandsFree(limit: Duration = .seconds(30)) -> VisualQuestion {
        camera.useDemo(true)
        camera.glassesID = "test-glasses"
        let v = VisualQuestion(continuous: listener, requestLimit: limit)
        v.begin(dot, on: room)
        v.startHandsFree(camera, bluetooth: true, muted: false)
        return v
    }

    func testRecoveryAndHangupReleaseIdleCameraWithoutTakingPhotos() throws {
        let v = makeHandsFree()
        let data = try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8))
        func holdPreview() {
            camera.takeDotPhoto(allowBackground: true, glasses: "test-glasses", captureMode: .preview, keepFor: UUID()) { _ in }
            camera.receive(data, camera.generation)
            XCTAssertEqual(camera.phase, .holding)
        }
        holdPreview()
        v.pauseForRecovery()
        XCTAssertFalse(camera.active)
        v.resumeAfterRecovery()
        XCTAssertTrue(v.armed)
        XCTAssertFalse(camera.active)
        holdPreview()
        let late = listener.callback
        v.end()
        late?(.success("안경으로 확인해줘"))
        XCTAssertFalse(camera.active)
        XCTAssertNil(camera.holdUntil)
        XCTAssertEqual(camera.measurements.count, 2)
        XCTAssertTrue(room.uploads.isEmpty)
    }

    func testPrepareOnceOnlyAfterConsentAndNeverOnListenerRestart() async throws {
        let defaults = UserDefaults.standard
        let keys = ["handsFreeQuickCapture", "handsFreeKeepCameraOpen", "handsFreePrepareCameraOnStart"]
        let saved = keys.map { defaults.object(forKey: $0) }
        camera.useDemo(true)
        camera.glassesID = "glasses"
        camera.glassesLinked = true
        let v = VisualQuestion(continuous: listener)
        defer {
            v.end()
            for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) }
        }
        v.metrics.quickCapture = true
        v.metrics.keepCameraOpen = true
        v.metrics.prepareCameraOnStart = true
        v.begin(dot, on: room)
        listener.delayStart = true
        v.startHandsFree(camera, bluetooth: true, muted: true)
        XCTAssertFalse(v.handsFree)
        v.startHandsFree(camera, bluetooth: true, muted: false)
        XCTAssertFalse(camera.active)
        let ready = try XCTUnwrap(listener.ready)
        ready()
        XCTAssertTrue(camera.preparingFirstPhoto)
        XCTAssertEqual(camera.phase, .holding)
        camera.releasePreview()
        ready()
        listener.delayStart = false
        listener.callback?(.success(""))
        try await waitFor { v.armed }
        XCTAssertFalse(camera.active)
        v.pauseForRecovery()
        v.resumeAfterRecovery()
        XCTAssertTrue(v.armed)
        XCTAssertFalse(camera.active)
        v.stopHandsFree()
        v.startHandsFree(camera, bluetooth: true, muted: false)
        XCTAssertTrue(camera.preparingFirstPhoto)
        v.metrics.prepareCameraOnStart = false
        XCTAssertFalse(camera.active)
        XCTAssertTrue(v.armed)
        XCTAssertTrue(v.metrics.keepCameraOpen)
        XCTAssertTrue(v.metrics.photos.isEmpty)
        XCTAssertTrue(room.uploads.isEmpty)
    }

    func testQuickCaptureUsesOnePreviewShotOnlyWhileHandsFree() async throws {
        let previous = UserDefaults.standard.object(forKey: "handsFreeQuickCapture")
        defer { UserDefaults.standard.set(previous, forKey: "handsFreeQuickCapture") }
        let data = try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8))
        let v = makeHandsFree()
        v.metrics.quickCapture = true
        camera.mode = .full
        camera.backgrounded = true
        XCTAssertFalse(camera.active)
        listener.callback?(.success("안경으로 확인해줘"))
        XCTAssertEqual(camera.mode, .preview)
        XCTAssertEqual(camera.phase, .shooting)
        let token = camera.generation
        v.metrics.quickCapture = false
        camera.simulated = false
        camera.receive(data, token)
        camera.receive(data, token)
        XCTAssertEqual(camera.mode, .full)
        XCTAssertFalse(camera.active)
        XCTAssertNil(camera.preview)
        try await waitFor { v.armed && v.sentCount == 1 }
        XCTAssertEqual(room.uploads.count, 1)
        XCTAssertEqual(room.submissions, room.uploads)
        XCTAssertEqual(v.metrics.photos.first?.captureMode, .preview)
        camera.simulated = true
        listener.callback?(.success("안경으로 확인해줘"))
        XCTAssertEqual(camera.mode, .full)
        v.end()
        XCTAssertFalse(camera.active)
    }

    func testQuickCaptureNeverRetriesOnFailureOrChangesManualCapture() {
        let previous = UserDefaults.standard.object(forKey: "handsFreeQuickCapture")
        defer { UserDefaults.standard.set(previous, forKey: "handsFreeQuickCapture") }
        let v = makeHandsFree()
        v.metrics.quickCapture = true
        camera.mode = .full
        listener.callback?(.success("안경으로 확인해줘"))
        XCTAssertEqual(camera.mode, .preview)
        let old = camera.generation
        camera.fail("preview unavailable")
        camera.receive(Data(), old)
        XCTAssertFalse(v.handsFree)
        XCTAssertFalse(camera.active)
        XCTAssertEqual(camera.mode, .full)
        XCTAssertEqual(v.metrics.photos.count, 1)
        XCTAssertTrue(room.uploads.isEmpty)
        camera.mode = .preview
        v.capture(camera)
        XCTAssertEqual(camera.mode, .full)
        v.end()
        XCTAssertEqual(camera.mode, .preview)
    }

    func testHandsFreeExplicitSingleRequestOnly() {
        for text in ["안경으로 유통 기한 읽어 줘.", "안경으로 이거 설명해 줘요", "안경으로 이게 뭐야?", "안경으로 메뉴 번역해줘"] {
            XCTAssertEqual(KoreanCommand.classify(text, handsFree: true), .capture, text)
        }
        for text in ["이거 읽어줘", "지금 보이는 글자 읽어줘", "안경으로 뭐가 보여?", "지금 보이는 게 마음에 들어",
                     "안경으로 찍지 말고 설명해 줘", "안경으로 찍어줘 아니 취소", "안경으로 찍어 줘 라고 말하면 알려줘",
                     "안경으로 찍어줘 그리고 읽어줘", "안경으로 찍어줘. 이름 알려줘", "안경으로 읽어주지 마",
                     "안경으로 두 장 찍어줘", "안경으로 찍어줘 안경으로 찍어줘", "사적인 이야기 안경으로 읽어줘"] {
            XCTAssertNotEqual(KoreanCommand.classify(text, handsFree: true), .capture, text)
        }
    }

    func testManualReadyCueWaitsForMicAndSkipsRoutineRearms() async throws {
        camera.registered = true
        camera.glassesID = "glasses"
        let cues = TestCues()
        listener.delayStart = true
        let v = VisualQuestion(continuous: listener, sounds: cues)
        v.begin(dot, on: room)
        defer { v.end() }
        v.startHandsFree(camera, bluetooth: true, muted: false)
        XCTAssertFalse(v.armed)
        XCTAssertTrue(cues.played.isEmpty)
        let ready = try XCTUnwrap(listener.ready)
        ready()
        ready()
        XCTAssertTrue(v.armed)
        XCTAssertEqual(cues.played, [.ready])
        listener.delayStart = false
        listener.callback?(.success(""))
        try await waitFor { v.armed }
        XCTAssertEqual(cues.played, [.ready])
        v.pauseForRecovery()
        v.resumeAfterRecovery()
        XCTAssertEqual(cues.played, [.ready, .ready])
    }

    func testNoReadyCueAfterFailedOrCancelledStart() throws {
        camera.registered = true
        camera.glassesID = "glasses"
        let cues = TestCues()
        listener.delayStart = true
        let v = VisualQuestion(continuous: listener, sounds: cues)
        v.begin(dot, on: room)
        v.startHandsFree(camera, bluetooth: true, muted: false)
        let stale = try XCTUnwrap(listener.ready)
        listener.callback?(.failure(VoiceFailure("Permission denied")))
        XCTAssertFalse(v.handsFree)
        v.startHandsFree(camera, bluetooth: true, muted: false)
        let late = try XCTUnwrap(listener.ready)
        stale()
        XCTAssertFalse(v.armed)
        v.end()
        late()
        XCTAssertEqual(cues.played, [.stopped])
    }

    func testRemoteStartPlaysReadyOnce() throws {
        camera.registered = true
        camera.glassesID = "glasses"
        let cues = TestCues()
        let v = VisualQuestion(continuous: listener, sounds: cues)
        let grant = try XCTUnwrap(RemoteHandsFree(dot: dot, camera: camera, mediaUID: "port", device: "Glasses"))
        v.begin(dot, on: room, remoteGrant: grant)
        defer { v.end() }
        camera.backgrounded = true
        v.startHandsFree(camera, bluetooth: true, muted: false, automatic: grant)
        XCTAssertTrue(v.armed)
        XCTAssertEqual(cues.played, [.ready])
    }

    func testHandsFreeRequiresLiveConsentAndBluetooth() {
        camera.useDemo(true)
        let v = VisualQuestion(continuous: listener)
        v.startHandsFree(camera, bluetooth: true, muted: false)
        XCTAssertFalse(v.handsFree)
        v.begin(dot, on: room)
        v.startHandsFree(camera, bluetooth: true, muted: false)
        XCTAssertFalse(v.handsFree)
        camera.glassesID = "test-glasses"
        v.startHandsFree(camera, bluetooth: false, muted: false)
        v.startHandsFree(camera, bluetooth: true, muted: true)
        camera.backgrounded = true
        v.startHandsFree(camera, bluetooth: true, muted: false)
        XCTAssertFalse(v.handsFree)
        XCTAssertNil(listener.callback)
        for name in ["HandsFreeReady", "Capture", "Sent", "Stopped"] {
            XCTAssertNotNil(Bundle.main.url(forResource: name, withExtension: "wav"))
        }
    }

    func testHandsFreeIgnoresConversationAndRearmsAfterLockedSend() async throws {
        let v = makeHandsFree()
        let first = try XCTUnwrap(listener.callback)
        first(.success("지금 보이는 게 마음에 들어"))
        try await waitFor { v.armed }
        first(.success("안경으로 찍어 줘"))
        XCTAssertFalse(camera.active)
        camera.backgrounded = true
        v.background()
        let bytes = try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8))
        let commands = ["안경으로 유통기한 읽어줘", "안경으로 글자 번역해줘"]
        room.onReply = { XCTFail("Voice mode should not poll for text") }
        for (index, command) in commands.enumerated() {
            camera.simulated = true
            let listen = try XCTUnwrap(listener.callback)
            listen(.success(command))
            let generation = camera.generation
            listen(.success(command))
            v.background()
            XCTAssertTrue(camera.mayUseCamera)
            XCTAssertEqual(v.phase, .capturing)
            XCTAssertNil(listener.callback)
            camera.simulated = false
            camera.receive(bytes, generation)
            XCTAssertFalse(camera.mayUseCamera)
            v.background()
            try await waitFor { v.armed }
            XCTAssertEqual(v.sentCount, index + 1)
            XCTAssertNil(v.photo)
            XCTAssertTrue(v.question.isEmpty)
        }
        XCTAssertEqual(room.questions, commands)
        XCTAssertEqual(v.metrics.photos.count, 2)
        for row in v.metrics.photos {
            XCTAssertEqual(row.result, .attached)
            XCTAssertTrue(row.background)
            XCTAssertNotNil(row.bytes)
            let times = [row.arrival, row.prepared, row.uploaded, row.accepted].compactMap { $0 }
            XCTAssertEqual(times.count, 4)
            XCTAssertEqual(times, times.sorted())
            XCTAssertNil(row.output)
        }
        XCTAssertEqual(room.uploads, room.submissions)
        XCTAssertEqual(Set(room.uploads).count, 2)
        v.end()
        XCTAssertFalse(v.handsFree)
        XCTAssertNil(listener.callback)
    }

    func testHandsFreeMuteDisarmsAndRejectsDelayedUtterance() throws {
        let v = makeHandsFree()
        let late = try XCTUnwrap(listener.callback)
        v.muted()
        late(.success("안경으로 찍어줘"))
        XCTAssertFalse(camera.active)
        XCTAssertFalse(v.handsFree)
        XCTAssertNil(listener.callback)
        v.startHandsFree(camera, bluetooth: true, muted: false)
        listener.callback?(.success("안경으로 찍어줘"))
        XCTAssertTrue(camera.active)
        v.muted()
        XCTAssertFalse(camera.active)
        XCTAssertFalse(v.handsFree)
        XCTAssertTrue(room.uploads.isEmpty)
    }

    func testHandsFreeHangupBlocksUploadCompletionAndNextCall() async throws {
        let v = makeHandsFree()
        let bytes = try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8))
        room.onUpload = { [weak v] in v?.end() }
        listener.callback?(.success("안경으로 찍어줘"))
        camera.simulated = false
        camera.receive(bytes, camera.generation)
        try await waitFor { v.destination == nil }
        XCTAssertEqual(room.cancelled, room.uploads)
        XCTAssertTrue(room.submissions.isEmpty)
        v.begin(dot, on: room)
        XCTAssertFalse(v.handsFree)
        XCTAssertNil(listener.callback)
    }

    func testHandsFreeTimeoutDoesNotQueuePhotoForUnlock() async throws {
        let v = makeHandsFree(limit: .milliseconds(40))
        camera.backgrounded = true
        listener.callback?(.success("안경으로 메뉴 읽어줘"))
        let id = camera.generation
        try await waitFor { !v.handsFree }
        camera.backgrounded = false
        camera.receive(try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8)), id)
        XCTAssertFalse(camera.active)
        XCTAssertTrue(room.uploads.isEmpty)
        XCTAssertTrue(v.status.contains("잠금"))
        XCTAssertNotNil(v.destination)
    }

    func testHandsFreeUncertainReceiptDisarmsWithoutRetry() async throws {
        let v = makeHandsFree()
        let bytes = try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8))
        room.fail = true
        listener.callback?(.success("안경으로 찍어줘"))
        camera.simulated = false
        camera.receive(bytes, camera.generation)
        try await waitFor { !v.handsFree }
        XCTAssertEqual(room.submissions.count, 1)
        XCTAssertNil(listener.callback)
        XCTAssertTrue(v.status.contains("미확인"))
    }

    func testHandsFreeNeverSendsDemoPhoto() async throws {
        let v = makeHandsFree()
        listener.callback?(.success("안경으로 사진 찍어줘"))
        try await waitFor { !v.handsFree }
        XCTAssertTrue(room.uploads.isEmpty)
        XCTAssertNil(v.photo)
    }
}

extension VisualTests {
    func testConversationalKoreanCameraCommands() {
        for phrase in [
            "루나야, 안경으로 메뉴판 좀 읽어 줄래?", "안경 카메라로 표지판 번역해 주세요.",
            "안경으로 이게 뭔지 알려 줄 수 있어?", "안경으로, 이거 한국어로 번역 좀 해줘",
            "안경으로 유통기한이 언제까지야?", "안경으로 이거 무슨 색이야?",
            "루나야안경으로 이 글 설명해 주시겠어요?", "안경으로 여기 뭐라고 쓰여 있어?",
            "안경으로 이게 뭐예요?", "안경으로 이거 얼마야?", "안경으로 지금 앞에 뭐가 있어?"
        ] {
            XCTAssertEqual(KoreanCommand.classify(phrase, name: "루나", handsFree: true), .capture, phrase)
        }
        for phrase in [
            "이거 뭐야?", "여기 뭐라고 쓰여 있어?", "루나야, 저게 뭔지 알려 줄 수 있을까?",
            "이거 한국어로 번역해 줄래?", "저기 뭐라고 적혀 있나요?", "지금 보이는 거 좀 설명해 줘",
            "지금 내가 보고 있는 게 뭐지?", "이 꽃 이름 알려 주세요", "내가 들고 있는 이거 뭐야?",
            "나 지금 뭐 보고 있어?", "이거 어디에 쓰는 거야?", "메뉴판 읽어 줄래?"
        ] {
            XCTAssertEqual(KoreanCommand.classify(phrase, name: "루나", handsFree: true), .confirm, phrase)
        }
        XCTAssertNotNil(Bundle.main.url(forResource: "ConfirmPhoto", withExtension: "wav"))
    }

    func testNoPhotoForQuotedNegativeOrOrdinarySpeech() {
        for phrase in [
            "루나야, 안경으로 메뉴 읽어 주지 마", "안경으로 이거 찍지 말고 알려 줘",
            "지금 보이는 게 마음에 들어", "오늘 날씨 알려 줄래?", "이거 찍어 줘 라고 말하면 돼?",
            "다른 이야기 안경으로 읽어 줘", "안경으로 두 장 찍어 주세요", "안경으로 2장 찍어 줘",
            "루나야, 안경으로 사진 찍어 줘. 아니, 취소!", "안경으로 읽어 줘 그리고 번역해 줘",
            "안경으로 메뉴판 읽어 줄래? 이름도 알려 줘", "안경으로 사진 보내지 말아 주세요",
            "안경으로 사진 찍어 달라고 설명해 줘", "안경으로 나중에 찍어 줘", "찍어 줘", "응"
        ] {
            XCTAssertEqual(KoreanCommand.classify(phrase, name: "루나", handsFree: true), .ignore, phrase)
        }
        XCTAssertTrue(KoreanCommand.confirmsPhoto("응, 한 장 찍어 줘."))
        XCTAssertTrue(KoreanCommand.confirmsPhoto("루나야, 찍어 주세요", name: "루나"))
        for text in ["응", "그래", "좋아", "싫어", "취소", "안 찍어 줘", "사진 찍어 줘 말고", "찍어 줘, 취소"] {
            XCTAssertFalse(KoreanCommand.confirmsPhoto(text), text)
        }
    }

    func testLockedQuestionNeedsFreshExplicitConfirmationAndSendsOriginalOnce() async throws {
        let v = makeHandsFree()
        camera.backgrounded = true
        v.background()
        let ask = try XCTUnwrap(listener.callback)
        let original = "여기 뭐라고 쓰여 있어?"
        ask(.success(original))
        XCTAssertEqual(v.pendingQuestion, original)
        XCTAssertFalse(camera.active)
        XCTAssertTrue(room.uploads.isEmpty)
        try await waitFor { v.armed }
        ask(.success("찍어 줘"))
        XCTAssertFalse(camera.active)
        let confirm = try XCTUnwrap(listener.callback)
        let bytes = try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8))
        confirm(.success("응, 찍어 줘"))
        let id = camera.generation
        confirm(.success("찍어 줘"))
        XCTAssertEqual(camera.generation, id)
        XCTAssertEqual(v.phase, .capturing)
        XCTAssertNil(v.pendingQuestion)
        camera.simulated = false
        camera.receive(bytes, id)
        try await waitFor { v.sentCount == 1 }
        XCTAssertEqual(room.questions, [original])
        XCTAssertEqual(room.uploads.count, 1)
        v.end()
    }

    func testAmbiguousAnswerAndCancellationReturnToHandsFree() async throws {
        let v = makeHandsFree()
        for answer in ["응", "취소", "아니 찍지 마", "다른 얘기 하자"] {
            listener.callback?(.success("이거 뭐야?"))
            try await waitFor { v.armed && v.pendingQuestion != nil }
            let confirm = try XCTUnwrap(listener.callback)
            confirm(.success(answer))
            try await waitFor { v.armed && v.pendingQuestion == nil }
            confirm(.success("찍어 줘"))
            XCTAssertFalse(camera.active)
            XCTAssertTrue(v.handsFree)
        }
        listener.callback?(.success("이거 뭐야?"))
        v.dismissConfirmation()
        try await waitFor { v.armed }
        listener.callback?(.success("찍어줘"))
        XCTAssertFalse(camera.active)
        XCTAssertTrue(room.uploads.isEmpty)
        v.end()
    }

    func testExpiredConfirmationCannotCaptureAfterRearm() async throws {
        camera.useDemo(true)
        camera.glassesID = "test-glasses"
        let v = VisualQuestion(confirmationLimit: .milliseconds(600), continuous: listener)
        v.begin(dot, on: room)
        v.startHandsFree(camera, bluetooth: true, muted: false)
        listener.callback?(.success("이거 뭐야?"))
        try await waitFor { v.armed && v.pendingQuestion != nil }
        let late = try XCTUnwrap(listener.callback)
        try await waitFor { v.armed && v.pendingQuestion == nil }
        late(.success("찍어줘"))
        listener.callback?(.success("찍어 줘"))
        XCTAssertFalse(camera.active)
        XCTAssertTrue(room.uploads.isEmpty)
        v.end()
    }

    func testConfirmationClearsOnMuteOffOrCallEnd() async throws {
        for action in 0..<3 {
            let v = makeHandsFree()
            listener.callback?(.success("이거 뭐야?"))
            try await waitFor { v.armed && v.pendingQuestion != nil }
            let callback = try XCTUnwrap(listener.callback)
            if action == 0 { v.muted() }
            else if action == 1 { callback(.success("핸즈프리 꺼 주세요")) }
            else { v.end() }
            callback(.success("찍어줘"))
            XCTAssertNil(v.pendingQuestion)
            XCTAssertFalse(v.handsFree)
            XCTAssertFalse(camera.active)
            XCTAssertNil(listener.callback)
            XCTAssertTrue(room.uploads.isEmpty)
        }
    }
}

extension VisualTests {
    func testPrimaryCommandOnlyActsOnCompleteRequest() {
        for text in [KoreanCommand.primary, "안경으로 확인해줘", "안경으로, 확인 해 줘.", "안경으로 설명해줘"] {
            XCTAssertEqual(KoreanCommand.classify(text, handsFree: true), .capture, text)
            XCTAssertFalse(KoreanCommand.unfinishedPrimary(text))
        }
        for text in ["안경으로", "안경으로 확인", "안경으로 확인해"] {
            XCTAssertTrue(KoreanCommand.unfinishedPrimary(text))
            XCTAssertEqual(KoreanCommand.classify(text, handsFree: true), .ignore)
        }
        for text in ["확인해 줘", "안경으로 확인해 주지 마", "안경으로 안 확인해줘", "안경으로 확인해줘 취소",
                     "안경으로 확인해줘 라고 말하면 돼?", "안경으로 확인해 줘. 안경으로 확인해 줘."] {
            XCTAssertEqual(KoreanCommand.classify(text, handsFree: true), .ignore, text)
        }
    }

    func testFreshFinalOnlyAfterSilenceAndStaleCallbacks() {
        let start = ContinuousClock.now
        let received = start + .seconds(21)
        XCTAssertTrue(KoreanListener.isFresh(opened: start, lastPartial: nil, received: received, now: received))
        XCTAssertTrue(KoreanListener.isFresh(opened: start, lastPartial: received - .seconds(1), received: received, now: received))
        XCTAssertFalse(KoreanListener.isFresh(opened: start, lastPartial: nil, received: received, now: received + .seconds(4)))
        XCTAssertFalse(KoreanListener.isFresh(opened: start, lastPartial: start, received: received, now: received))
        XCTAssertFalse(KoreanListener.isFresh(opened: start, lastPartial: nil, received: start + .seconds(50), now: start + .seconds(50)))
    }

    func testPrimaryAfterSilenceAndIncompleteRequestSendsOnceInBackground() async throws {
        let v = makeHandsFree()
        camera.backgrounded = true
        v.background()
        for text in ["", "안경으로 확인", "확인해줘", "안경으로 확인해 줘 취소"] {
            listener.callback?(.success(text))
            try await waitFor { v.armed }
            XCTAssertFalse(camera.active)
            XCTAssertNil(v.pendingQuestion)
        }
        XCTAssertTrue(v.recognitionEvents.contains { $0.stage == .incomplete })
        let bytes = try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8))
        let callback = try XCTUnwrap(listener.callback)
        callback(.success("안경으로 확인해줘"))
        XCTAssertEqual(v.phase, .capturing)
        XCTAssertNil(v.pendingQuestion)
        camera.simulated = false
        camera.receive(bytes, camera.generation)
        try await waitFor { v.armed }
        callback(.success("안경으로 확인해줘"))
        XCTAssertEqual(room.uploads.count, 1)
        XCTAssertEqual(room.questions, ["안경으로 확인해줘"])
        v.end()
        XCTAssertEqual(v.recognitionEvents.count, 6)
        XCTAssertEqual(v.recognitionEvents.prefix(3).map(\.stage), [.sent, .received, .capture])
        v.begin(dot, on: room)
        XCTAssertTrue(v.recognitionEvents.isEmpty)
    }
}

extension VisualTests {
    func testValidationOnlyAfterConsentAndCameraRelease() async throws {
        let v = makeHandsFree()
        listener.callback?(.success("이거 뭐야"))
        try await waitFor { v.armed }
        XCTAssertTrue(room.validations.isEmpty)
        listener.callback?(.success("찍어줘"))
        XCTAssertTrue(camera.active)
        await Task.yield()
        XCTAssertTrue(room.validations.isEmpty)
        XCTAssertTrue(room.uploads.isEmpty)
        let bytes = try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8))
        camera.simulated = false
        camera.receive(bytes, camera.generation)
        try await waitFor { v.sentCount == 1 }
        XCTAssertFalse(camera.active)
        XCTAssertEqual(room.validations.count, 1)
        XCTAssertEqual(room.validations, room.uploads)
        XCTAssertEqual(room.uploads, room.submissions)
        let photo = try XCTUnwrap(v.metrics.photos.first)
        let started = try XCTUnwrap(photo.uploadStarted)
        XCTAssertGreaterThanOrEqual(started, try XCTUnwrap(photo.prepared))
        XCTAssertLessThanOrEqual(started, try XCTUnwrap(photo.uploaded))
        v.end()
    }

    func testRejectedValidationBlocksUpload() async throws {
        let v = makeHandsFree()
        room.validationFailure = true
        listener.callback?(.success("안경으로 확인해 줘"))
        let bytes = try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8))
        camera.simulated = false
        camera.receive(bytes, camera.generation)
        try await waitFor { !v.handsFree }
        XCTAssertTrue(room.uploads.isEmpty)
        XCTAssertTrue(room.submissions.isEmpty)
        XCTAssertTrue(v.status.contains("대화방 확인 실패"))
        v.end()
    }

    func testNetworkLossBeforePhotoDoesNotStartValidation() async throws {
        let v = makeHandsFree()
        listener.callback?(.success("안경으로 확인해 줘"))
        let old = camera.generation
        XCTAssertTrue(camera.active)
        v.pauseForRecovery()
        v.resumeAfterRecovery()
        camera.receive(Data(), old)
        await Task.yield()
        XCTAssertFalse(camera.active)
        XCTAssertFalse(v.handsFree)
        XCTAssertTrue(room.validations.isEmpty)
        XCTAssertTrue(room.uploads.isEmpty)
        v.end()
    }

    func testNetworkLossCancelsPendingValidationAfterReceipt() async throws {
        let v = makeHandsFree()
        room.validationDelay = .seconds(5)
        listener.callback?(.success("안경으로 확인해 줘"))
        let data = try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8))
        camera.simulated = false
        camera.receive(data, camera.generation)
        try await waitFor { !self.room.validations.isEmpty }
        let old = camera.generation
        v.pauseForRecovery()
        v.resumeAfterRecovery()
        XCTAssertEqual(room.cancelled, room.validations)
        XCTAssertEqual(v.metrics.photos.first?.result, .stopped)
        XCTAssertFalse(v.needsReceiptCheck)
        XCTAssertFalse(v.handsFree)
        XCTAssertFalse(camera.active)
        camera.receive(Data(), old)
        XCTAssertTrue(room.uploads.isEmpty)
        v.end()
    }
}

extension VisualTests {
    func testManualHandsFreeDoesNotFollowReplacementGlasses() throws {
        let v = makeHandsFree()
        let old = try XCTUnwrap(listener.callback)
        v.pauseForRecovery()
        camera.glassesID = "replacement"
        v.resumeAfterRecovery()
        old(.success("안경으로 확인해 줘"))
        XCTAssertFalse(v.handsFree)
        XCTAssertFalse(camera.active)
        XCTAssertNil(listener.callback)
        XCTAssertTrue(room.validations.isEmpty)
        v.end()
    }

    func testReplacementDuringHandsFreeCaptureCancelsOriginalRequest() {
        let v = makeHandsFree()
        listener.callback?(.success("안경으로 확인해 줘"))
        XCTAssertEqual(camera.requestedGlassesID, "test-glasses")
        let old = camera.generation
        camera.glassesID = "replacement"
        v.validateGlasses()
        camera.receive(Data(), old)
        XCTAssertFalse(camera.active)
        XCTAssertFalse(v.handsFree)
        XCTAssertTrue(room.uploads.isEmpty)
        v.end()
    }
}

extension VisualTests {
    func testRecoveryKeepsReceiptAndIgnoresLateTextReply() async throws {
        for confirmed in [false, true] {
            let v = makeVisual()
            room.attachmentConfirmed = confirmed
            room.onReply = { [weak v] in v?.pauseForRecovery() }
            try enterReview(v)
            v.send()
            try await waitFor { v.phase == .delivered }
            let duration = try XCTUnwrap(v.delivered)
            XCTAssertEqual(v.attachmentConfirmed, confirmed)
            XCTAssertEqual(v.recoveryDetail, confirmed ? "메시지 접수 · 사진 첨부 확인" : "메시지 접수 · 사진 첨부 미확인")
            XCTAssertNil(v.reply)
            XCTAssertFalse(v.needsReceiptCheck)
            v.resumeAfterRecovery()
            v.pauseForRecovery()
            v.send()
            XCTAssertEqual(v.delivered, duration)
            XCTAssertEqual(v.phase, .delivered)
            v.end()
        }
        XCTAssertEqual(room.submissions.count, 2)
        XCTAssertEqual(room.cancelled, room.submissions)
    }

    func testNetworkLossDuringUploadCannotPostOrClaimDelivery() async throws {
        let v = makeVisual()
        room.onUpload = { [weak v] in v?.pauseForRecovery() }
        try enterReview(v)
        v.send()
        try await waitFor { v.phase == .ready }
        v.resumeAfterRecovery()
        XCTAssertTrue(v.status.contains("질문은 보내지 않았어요"))
        XCTAssertFalse(v.needsReceiptCheck)
        XCTAssertTrue(room.submissions.isEmpty)
        XCTAssertNil(v.delivered)
        XCTAssertNil(v.photo)
        XCTAssertEqual(room.cancelled, room.uploads)
    }

    func testInterruptedPostShowsUncertaintyUntilNextRequest() async throws {
        let v = makeVisual()
        room.onSubmit = { [weak v] in v?.pauseForRecovery() }
        try enterReview(v)
        v.send()
        try await waitFor { v.phase == .ready }
        v.resumeAfterRecovery()
        v.send()
        XCTAssertTrue(v.needsReceiptCheck)
        XCTAssertEqual(v.recoveryDetail, VisualQuestion.checkReceipt)
        XCTAssertNil(v.delivered)
        XCTAssertFalse(v.attachmentConfirmed)
        XCTAssertEqual(room.submissions.count, 1)
        XCTAssertEqual(room.cancelled, room.submissions)
        try enterReview(v)
        XCTAssertFalse(v.needsReceiptCheck)
        XCTAssertNil(v.recoveryDetail)
        v.end()
    }

    func testUncertainHandsFreePostIsNeverCountedAsAcceptedOrRetried() async throws {
        let v = makeHandsFree()
        room.unknownReceipt = true
        listener.callback?(.success("안경으로 확인해 줘"))
        let bytes = try XCTUnwrap(CameraModel.example().jpegData(compressionQuality: 0.8))
        camera.simulated = false
        camera.receive(bytes, camera.generation)
        try await waitFor { !v.handsFree }
        v.pauseForRecovery()
        v.resumeAfterRecovery()
        let row = try XCTUnwrap(v.metrics.photos.first)
        XCTAssertEqual(row.result, .unconfirmed)
        XCTAssertNil(row.accepted)
        XCTAssertNotNil(row.uploaded)
        XCTAssertNil(v.metrics.pendingAudio)
        XCTAssertTrue(v.status.contains(VisualQuestion.checkReceipt))
        XCTAssertNil(listener.callback)
        XCTAssertEqual(room.submissions.count, 1)
        v.end()
        XCTAssertFalse(v.needsReceiptCheck)
    }
}

final class CallIconTests: XCTestCase {
    func testStableSetupAndOptOut() {
        XCTAssertEqual(CallIcon.target(sync: true, ready: true, restoring: false, available: true)?.name, "DotReady")
        XCTAssertEqual(CallIcon.target(sync: true, ready: false, restoring: false, available: true), .original)
        XCTAssertEqual(CallIcon.target(sync: false, ready: true, restoring: false, available: true), .original)
        XCTAssertNil(CallIcon.original.name)
        XCTAssertNil(CallIcon.target(sync: true, ready: false, restoring: true, available: true))
        XCTAssertNil(CallIcon.target(sync: true, ready: true, restoring: false, available: false))
        XCTAssertNil(CallIcon.target(sync: false, ready: true, restoring: false, available: false))
    }
}

final class LocalizedCommandTests: XCTestCase {
    func testExplicitCaptureAndSeparateConfirmation() {
        let samples: [(CommandLanguage, String, String, String, String, String)] = [
            (.english, "Check with my glasses.", "What’s this?", "Take a photo!", "Turn off hands free", "Don't check with my glasses"),
            (.korean, "안경으로 확인해줘", "이거 뭐야?", "찍어 줘", "핸즈프리 꺼 줘", "안경으로 찍지 마"),
            (.japanese, "眼鏡で確認して。", "これは何？", "写真を撮って", "ハンズフリーをオフにして", "メガネで確認しないで"),
            (.chinese, "用眼镜看一下。", "这是什么？", "拍照", "关闭免提", "不要用眼镜看一下"),
            (.spanish, "Mira con mis gafas.", "¿Qué es esto?", "Haz una foto", "Desactiva el manos libres", "No mires con mis gafas")
        ]
        for (language, direct, ask, confirm, stop, negative) in samples {
            XCTAssertEqual(language.classify(direct, handsFree: true), .capture)
            XCTAssertEqual(language.classify(language.primary), .capture)
            XCTAssertEqual(language.classify(ask, handsFree: true), .confirm)
            XCTAssertEqual(language.classify(confirm, handsFree: true), .ignore)
            XCTAssertTrue(language.confirmsPhoto(confirm))
            XCTAssertTrue(language.turnsOffHandsFree(stop))
            XCTAssertTrue(language.unfinishedPrimary(String(language.primary.dropLast())))
            for text in [negative, "", "“\(direct)”", direct + " " + direct, "Cancel", "Yes"] {
                XCTAssertEqual(language.classify(text, handsFree: true), .ignore)
                XCTAssertFalse(language.confirmsPhoto(text))
            }
            for other in CommandLanguage.allCases where other != language {
                XCTAssertEqual(language.classify(other.primary, handsFree: true), .ignore)
            }
        }
    }
}
