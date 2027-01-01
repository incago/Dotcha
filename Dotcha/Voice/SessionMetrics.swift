import UIKit
import Observation
import MWDATCore

// Measurements belong to one selected Dot. No image, transcript, account or call identifiers.
@MainActor @Observable final class SessionMetrics {
    let diagnostics = CallDiagnostics()

    enum Size: String, CaseIterable {
        case standard = "기본", compact = "절약"
        var pixels: Int { self == .standard ? 1600 : 1280 }
        var quality: Double { self == .standard ? 0.86 : 0.78 }
    }

    struct Photo: Identifiable {
        enum Result: String {
            case running = "진행 중", stopped = "중단", failed = "실패", unconfirmed = "접수 미확인"
            case accepted = "접수", attached = "첨부 확인"
        }
        let id = UUID()
        let time: Date
        let captureMode: CaptureMode
        let size: Size
        var reusedConnection = false
        var usedPrewarm = false
        var hold: PreviewHold?
        var title: String {
            let source = reusedConnection ? tr("빠른 촬영 · 연결 재사용") : captureMode.handsFreeTitle
            return source + " · " + tr(size.rawValue)
        }
        let background: Bool
        let start: ContinuousClock.Instant
        var fromShutter = false
        var result = Result.running
        var arrival, prepared, uploaded, accepted, output: Double?
        var estimatedOutput: Double?
        var bytes: Int?
        var savedBytes = 0
        var shutterToPhone: Double?
        var uploadStarted: Double?
        var upload, post: WebTiming?
        var step: String {
            if accepted != nil { return tr("메시지 접수") }
            if uploaded != nil { return tr("메시지 전송") }
            if prepared != nil { return tr("업로드") }
            if arrival != nil { return tr("사진 변환") }
            return tr("사진 수신")
        }
    }

    @ObservationIgnored var shutterSettingChanged: (() -> Void)?
    var sendWithShutter = UserDefaults.standard.bool(forKey: "handsFreeSendWithShutter") {
        didSet {
            UserDefaults.standard.set(sendWithShutter, forKey: "handsFreeSendWithShutter")
            shutterSettingChanged?()
        }
    }

    var quickCapture = UserDefaults.standard.bool(forKey: "handsFreeQuickCapture") {
        didSet {
            UserDefaults.standard.set(quickCapture, forKey: "handsFreeQuickCapture")
            if !quickCapture { keepCameraOpen = false }
        }
    }
    var keepCameraOpen = UserDefaults.standard.bool(forKey: "handsFreeQuickCapture") &&
        UserDefaults.standard.bool(forKey: "handsFreeKeepCameraOpen") {
        didSet {
            UserDefaults.standard.set(keepCameraOpen, forKey: "handsFreeKeepCameraOpen")
            if !keepCameraOpen {
                prepareCameraOnStart = false
                camera?.releasePreview()
            }
        }
    }
    var prepareCameraOnStart = UserDefaults.standard.bool(forKey: "handsFreeQuickCapture") &&
        UserDefaults.standard.bool(forKey: "handsFreeKeepCameraOpen") &&
        UserDefaults.standard.bool(forKey: "handsFreePrepareCameraOnStart") {
        didSet {
            UserDefaults.standard.set(prepareCameraOnStart, forKey: "handsFreePrepareCameraOnStart")
            if !prepareCameraOnStart, camera?.preparingFirstPhoto == true { camera?.releasePreview() }
        }
    }
    var size = Size(rawValue: UserDefaults.standard.string(forKey: "photoSize") ?? "") ?? .standard {
        didSet { UserDefaults.standard.set(size.rawValue, forKey: "photoSize") }
    }
    private(set) var photos: [Photo] = []
    @ObservationIgnored private var awaitingOutput = false

    @discardableResult
    func startPhoto(at start: ContinuousClock.Instant, background: Bool, fromShutter: Bool = false) -> CaptureMode {
        finishPhoto()
        awaitingOutput = false
        let mode: CaptureMode = quickCapture ? .preview : .full
        diagnostics.record(.request(button: fromShutter))
        photos.insert(Photo(time: .now, captureMode: mode, size: size, background: background,
                            start: start, fromShutter: fromShutter), at: 0)
        if photos.count > 50 { photos.removeLast() }
        return mode
    }

    func photos(for mode: CaptureMode, size: Size, reused: Bool = false) -> [Photo] {
        photos.filter { $0.captureMode == mode && $0.size == size && $0.reusedConnection == reused }
    }

    #if DEBUG && targetEnvironment(simulator)
    // Local comparison data. Never switch or persist the user's selected photo size.
    func previewPhotoHistory() {
        guard photos.isEmpty else { return }
        let detail = WebTiming.Detail(headers: 0.68, body: 0.018, validation: 0.002, beforeRequest: 0.02, firstByte: 0.65)
        let sample = WebTiming(auth: 0.25, profile: 0.4, transfer: 0.7, parallel: true, detail: detail)
        let now = Date()
        photos = [
            Photo(time: now, captureMode: .full, size: .standard, background: true, start: .now,
                  result: .attached, arrival: 5.4, prepared: 5.5, uploaded: 7, accepted: 8.3,
                  bytes: 325000, savedBytes: 14000, shutterToPhone: 1.5, uploadStarted: 5.6,
                  upload: .init(auth: 0.25, profile: 0.4, transfer: 0.7, parallel: false, detail: detail), post: sample),
            Photo(time: now.addingTimeInterval(-60), captureMode: .full, size: .compact, background: true, start: .now,
                  result: .stopped),
            Photo(time: now.addingTimeInterval(-120), captureMode: .full, size: .compact, background: true, start: .now,
                  result: .attached, arrival: 6.8, prepared: 6.9, uploaded: 9, accepted: 14.8,
                  bytes: 204000, shutterToPhone: 1.6),
            Photo(time: now.addingTimeInterval(-180), captureMode: .full, size: .standard, background: false, start: .now,
                  result: .attached, arrival: 8.2, prepared: 8.3, uploaded: 12, accepted: 16.9,
                  bytes: 370000, shutterToPhone: 1.9)
        ]
    }
    #endif

    // VisualQuestion validates the request token before recording each milestone.
    func received(_ seconds: Double, shutterToPhone: Double? = nil,
                  reusedConnection: Bool = false, usedPrewarm: Bool = false, hold: PreviewHold? = nil) {
        guard photos.first?.result == .running else { return }
        if photos[0].arrival == nil { diagnostics.record(.received) }
        photos[0].reusedConnection = reusedConnection
        photos[0].usedPrewarm = usedPrewarm
        photos[0].hold = hold
        photos[0].arrival = seconds
        if let shutterToPhone, (0...seconds).contains(shutterToPhone) { photos[0].shutterToPhone = shutterToPhone }
    }
    func prepared(_ seconds: Double, bytes: Int, savedBytes: Int = 0) {
        guard photos.first?.result == .running else { return }
        photos[0].prepared = seconds
        photos[0].bytes = bytes
        photos[0].savedBytes = savedBytes
    }
    func beginUpload(after seconds: Double) {
        guard photos.first?.result == .running else { return }
        diagnostics.record(.uploading)
        photos[0].uploadStarted = seconds
    }
    func uploaded(_ seconds: Double, timing: WebTiming? = nil) {
        guard photos.first?.result == .running else { return }
        diagnostics.record(.uploaded)
        photos[0].uploaded = seconds
        photos[0].upload = timing
    }
    func accepted(_ seconds: Double, confirmed: Bool, timing: WebTiming? = nil) {
        guard photos.first?.result == .running else { return }
        photos[0].accepted = seconds
        photos[0].post = timing
        photos[0].result = confirmed ? .attached : .accepted
        diagnostics.record(.result(photos[0].result))
        awaitingOutput = true
    }
    func finishPhoto(failed: Bool = false) {
        guard photos.first?.result == .running else { return }
        // Once upload returns the message may already be in flight. Cancellation
        // alone cannot say whether the server accepted it.
        if failed { photos[0].result = .failed }
        else { photos[0].result = photos[0].uploaded == nil ? .stopped : .unconfirmed }
        diagnostics.record(.result(photos[0].result))
    }
    var pendingAudio: UUID? {
        guard awaitingOutput, let row = photos.first, let accepted = row.accepted,
              row.estimatedOutput == nil, row.start.duration(to: .now) < .seconds(accepted + 30) else { return nil }
        return row.id
    }

    func estimatedAudio(at time: ContinuousClock.Instant, photo: UUID) {
        guard pendingAudio == photo, let item = photos.first, let accepted = item.accepted else { return }
        let elapsed = item.start.duration(to: time) / .seconds(1)
        if elapsed >= accepted && elapsed - accepted <= 30 { photos[0].estimatedOutput = elapsed }
    }

    func outputStarted(at time: ContinuousClock.Instant) {
        guard awaitingOutput, let photo = photos.first, let accepted = photo.accepted else { return }
        let elapsed = photo.start.duration(to: time) / .seconds(1)
        guard elapsed >= accepted else { return }
        awaitingOutput = false
        // A timing correlation only. The speaker may be answering something else.
        if elapsed - accepted <= 30 { photos[0].output = elapsed }
    }

    static func summary(_ values: [Double]) -> (median: Double, longest: Double)? {
        let sorted = values.sorted()
        guard let last = sorted.last else { return nil }
        return ((sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2, last)
    }

    enum Mode: String { case standby = "리모컨 대기", voice = "일반 통화", handsFree = "핸즈프리 통화" }
    struct Level: Equatable {
        let percent: Int
        let charging: Bool?
        init?(_ percent: Int?, charging: Bool?) {
            guard let percent, (0...100).contains(percent) else { return nil }
            self.percent = percent
            self.charging = charging
        }
    }
    struct Reading {
        let phone, glasses: Level?
        // Compared only within the active segment, never included in the history.
        let device: String?
    }
    enum Charge {
        case unplugged, unknown, detected

        func including(_ level: Level?) -> Charge {
            if self == .detected || level?.charging == true { return .detected }
            if self == .unknown || level?.charging == nil { return .unknown }
            return .unplugged
        }
    }
    struct Segment: Identifiable {
        let id = UUID()
        let mode: Mode
        let seconds: Double
        let phoneStart, phoneEnd, glassesStart, glassesEnd: Level?
        let phoneCharge, glassesCharge: Charge
        let changedGlasses: Bool
    }
    private(set) var segments: [Segment] = []
    private(set) var mode: Mode?
    private(set) var current: Segment?
    @ObservationIgnored weak var camera: CameraModel?
    @ObservationIgnored private var initial: Reading?
    @ObservationIgnored private var began = ContinuousClock.now

    private func read() -> Reading {
        let phone = UIDevice.current
        let wasEnabled = phone.isBatteryMonitoringEnabled
        if !wasEnabled { phone.isBatteryMonitoringEnabled = true }
        defer { if !wasEnabled { phone.isBatteryMonitoringEnabled = false } }
        let state = phone.batteryState
        let level = Level(Int((phone.batteryLevel * 100).rounded()),
                          charging: state == .unknown ? nil : state != .unplugged)
        guard let camera, camera.configured, camera.registered, !camera.simulated,
              let id = camera.glassesID, let glasses = Wearables.shared.deviceForIdentifier(id),
              glasses.linkState == .connected else {
            return Reading(phone: level, glasses: nil, device: nil)
        }
        let charge = glasses.chargingState
        return Reading(phone: level, glasses: Level(glasses.batteryLevel,
                       charging: charge == .unknown ? nil : charge == .charging), device: id)
    }

    private func segment(_ mode: Mode, _ end: Reading, at now: ContinuousClock.Instant,
                         previous: Segment? = nil) -> Segment {
        // Keep evidence from manual refreshes even after unplugging or switching back.
        let changed = previous?.changedGlasses == true ||
            (end.device != nil && initial?.device != nil && initial?.device != end.device)
        let same = !changed && initial?.device != nil && initial?.device == end.device
        return Segment(mode: mode, seconds: began.duration(to: now) / .seconds(1),
                       phoneStart: initial?.phone, phoneEnd: end.phone,
                       glassesStart: initial?.glasses, glassesEnd: same ? end.glasses : nil,
                       phoneCharge: (previous?.phoneCharge ?? .unplugged).including(end.phone),
                       glassesCharge: (previous?.glassesCharge ?? .unplugged).including(end.glasses),
                       changedGlasses: changed)
    }

    // No timer, no camera connection and no background task for battery readings.
    func change(to next: Mode?, at now: ContinuousClock.Instant = .now, reading: Reading? = nil) {
        guard mode != next else { return }
        let sample = reading ?? read()
        if let mode {
            segments.insert(segment(mode, sample, at: now, previous: current), at: 0)
            if segments.count > 30 { segments.removeLast() }
        }
        mode = next
        began = now
        initial = next == nil ? nil : sample
        current = next.map { segment($0, sample, at: now) }
    }

    func refresh(reading: Reading? = nil) {
        if let mode { current = segment(mode, reading ?? read(), at: .now, previous: current) }
    }

    func endCall() {
        awaitingOutput = false
        finishPhoto()
        if mode == .voice || mode == .handsFree { change(to: nil) }
    }

    func clear() {
        guard mode == nil else { return }
        diagnostics.clear()
        photos.removeAll()
        segments.removeAll()
        awaitingOutput = false
    }
}
