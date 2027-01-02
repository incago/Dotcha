import Foundation
import MWDATCore
import MWDATCamera
import UIKit

enum MetaCallback {
    static let address = (Bundle.main.object(forInfoDictionaryKey: "MWDAT") as? [String: Any])?["AppLinkURLScheme"] as? String
    static var usesChannel: Bool { address?.hasPrefix("https://") == true }

    static func accepts(_ url: URL, configured: String?) -> Bool {
        if configured == "dotglasses://" { return url.scheme == "dotglasses" }
        guard let configured, let expected = URLComponents(string: configured),
              expected.scheme == "https", let host = expected.host, !host.isEmpty,
              let incoming = URLComponents(url: url, resolvingAgainstBaseURL: false),
              incoming.scheme == "https", incoming.host?.lowercased() == host.lowercased(),
              incoming.user == nil, incoming.password == nil, incoming.port == nil else { return false }
        return incoming.percentEncodedPath == expected.percentEncodedPath
    }
}

extension CameraModel {
    func configure() {
        guard !simulated else { return }
        if !configured {
            do { try Wearables.configure() }
            catch { issue = tr("Meta SDK 설정을 확인하세요. %@", error.localizedDescription); return }
            configured = true
            observe()
        }
        registered = Wearables.shared.registrationState == .registered
        updateDevice()
    }

    func clearDeviceListener() {
        stopListeningForShutter()
        releasePreview()
        detachDeviceListener()
        glassesBattery = nil
        glassesLinked = nil
        wearState = .unknown
        hingesClosed = false
    }

    private func detachDeviceListener() {
        deviceGeneration = UUID()
        if let old = deviceListener { Task { await old.cancel() } }
        deviceListener = nil
    }

    func refreshStandbyDevice(renewListener: Bool) {
        guard !simulated, configured, !active, !registering, !reviewing else { return }
        registered = Wearables.shared.registrationState == .registered
        updateDevice(renewListener: renewListener)
    }

    private func updateDevice(renewListener: Bool = false) {
        guard !simulated, configured else { return }
        let identifier = registered ? selector?.activeDevice : nil
        let device = identifier.flatMap { Wearables.shared.deviceForIdentifier($0) }
        let changed = identifier != glassesID
        if changed || (device == nil && deviceListener != nil) {
            clearDeviceListener()
        }
        glassesID = identifier
        let hadDevice = deviceName != nil
        deviceName = device?.name
        guard let device else {
            if changed || hadDevice { glassesChanged?() }
            return
        }
        // The same identifier can survive a power cycle or a missed SDK event.
        // Renew only the subscription, without resetting wear or camera state.
        if renewListener && deviceListener != nil { detachDeviceListener() }
        if deviceListener == nil {
            let generation = deviceGeneration
            deviceListener = device.addDeviceStateListener { [weak self] state in
                Task { @MainActor in
                    guard let self, generation == self.deviceGeneration else { return }
                    self.updateGlasses(battery: state.batteryLevel, linked: state.linkState == .connected,
                                       wear: state.donState, hinge: state.hingeState)
                }
            }
        }
        updateGlasses(battery: device.batteryLevel, linked: device.linkState == .connected,
                      wear: device.donState, hinge: device.hingeState)
    }

    func updateGlasses(battery: Int?, linked: Bool, wear: DonState, hinge: HingeState) {
        let previous = (glassesLinked, glassesWorn)
        updateBattery(battery, linked: linked)
        // Some glasses report only the link. Never infer removal from an unknown sensor.
        if wear != .unknown { wearState = wear }
        if hinge != .unknown { hingesClosed = hinge == .closed }
        if !linked || glassesWorn == false {
            stopListeningForShutter()
            releasePreview()
        }
        if previous != (glassesLinked, glassesWorn) { glassesChanged?() }
    }

    func updateBattery(_ value: Int?, linked: Bool) {
        glassesLinked = linked
        glassesBattery = linked ? value.flatMap { (0...100).contains($0) ? $0 : nil } : nil
    }

    private func observe() {
        let api = Wearables.shared
        let auto = AutoDeviceSelector(wearables: api)
        selector = auto
        observers = [
            Task { [weak self] in
                for await state in api.registrationStateStream() {
                    guard let self else { return }
                    if simulated { continue }
                    registering = state == .registering
                    registered = state == .registered
                    updateDevice()
                    if registered { issue = nil }
                    if !registered && active { fail(tr("등록이 해제됐어요. Meta AI에서 다시 등록하세요.")) }
                }
            },
            Task { [weak self] in
                for await _ in auto.activeDeviceStream() { self?.updateDevice() }
            },
            Task { [weak self] in
                for await update in api.wiFiAwarePairingUpdates {
                    guard let self else { return }
                    if simulated || !active { continue }
                    switch update {
                    case .awaitingConfirmation(let handle):
                        guard matchesPairingDevice(handle.deviceIdentifier) else { continue }
                        pairing = CameraPairing(stage: .prompt)
                        if dotCameraActive {
                            pairingHandle = handle
                            fail(tr("먼저 통화를 마치고 카메라 화면에서 Wi-Fi Aware 페어링을 완료하세요."))
                            continue
                        }
                        pairingHandle = handle
                        code = handle.pairingCode
                        armTimeout(105, tr("연결 시간이 지났어요. 카메라를 다시 연결하세요."))
                    case .finished(let result):
                        finishPairing(result)
                    @unknown default: break
                    }
                }
            }
        ]
    }

    // The SDK publishes updates for all devices. A result for other glasses
    // must not close this session's prompt or change its diagnostic record.
    private func matchesPairingDevice(_ device: String) -> Bool {
        let expected = pairingHandle?.deviceIdentifier ?? requestedGlassesID ?? selector?.activeDevice ?? glassesID
        return expected == nil || expected == device
    }

    func finishPairing(_ result: WiFiAwarePairingResult) {
        // A delayed completion can arrive after stop/start on the same glasses.
        guard active, !simulated, code != nil else { return }
        switch result {
        case .succeeded(let device):
            guard matchesPairingDevice(device) else { return }
            pairing.stage = .paired
        case .failed(let device):
            guard matchesPairingDevice(device) else { return }
            pairing.stage = .failed
        case .cancelled(let device):
            guard matchesPairingDevice(device) else { return }
            pairing.stage = .cancelled
        @unknown default:
            pairing.stage = .unknown
        }
        pairingHandle = nil
        code = nil
        if phase == .ready { timeout?.cancel() }
    }

    func register() async {
        guard !simulated, !registered, !registering else { return }
        if !configured { configure() }
        guard configured else { return }
        issue = nil
        registering = true
        do { try await Wearables.shared.startRegistration() }
        catch {
            registering = false
            switch error {
            case .metaAINotInstalled: issue = tr("먼저 Meta AI 앱을 설치하고 안경을 연결하세요.")
            case .alreadyRegistered: registered = true
            default:
                issue = MetaCallback.usesChannel
                    ? tr("등록 실패 · Meta 초대를 수락한 계정과 테스트 채널을 확인하세요. %@", error.localizedDescription)
                    : tr("등록 실패 · Meta AI 개발자 모드를 확인하세요. %@", error.localizedDescription)
            }
        }
    }

    func open(_ url: URL) async {
        guard !simulated, MetaCallback.accepts(url, configured: MetaCallback.address) else { return }
        if !configured { configure() }
        guard configured else { return }
        do { _ = try await Wearables.shared.handleUrl(url) }
        catch { registering = false; issue = tr("Meta AI 요청을 완료하지 못했어요. 다시 시도하세요.") }
    }

    func requestCamera(_ token: UUID) {
        armTimeout(120, tr("카메라 권한 요청 시간이 지났어요. 다시 시도하세요."))
        sessionTasks.append(Task {
            let api = Wearables.shared
            do {
                try await waitForCameraRelease()
                guard generation == token else { return }
                var status = try await api.checkPermissionStatus(.camera)
                guard generation == token else { return }
                if dotCameraActive && status != .granted {
                    fail(tr("통화 전에 카메라 화면에서 안경 카메라 권한을 허용하세요."))
                    return
                }
                if status != .granted { status = try await api.requestPermission(.camera) }
                guard generation == token else { return }
                cameraPermission = status == .granted ? .allowed : .denied
                guard status == .granted else { fail(tr("Meta AI에서 안경 카메라 사용을 허용하세요.")); return }
                // Permission approval may temporarily switch to Meta AI.
                while !mayUseCamera {
                    try await Task.sleep(for: .milliseconds(100))
                }
                guard generation == token, let selector else { return }
                phase = .starting
                startTime = Date()
                armTimeout(90, tr("안경을 착용하고 Bluetooth와 Wi-Fi 연결을 확인하세요."))
                // Use the same long-lived selector as manual capture. Verify
                // the actual session's device before starting, attaching and firing.
                guard matchesRequestedGlasses(selector.activeDevice) else {
                    fail(tr("리모컨에 연결한 안경이 바뀌었습니다."))
                    return
                }
                if takingDotPhoto { recordDotStage(.connecting) }
                let next = try api.createSession(deviceSelector: selector)
                session = next
                guard matchesRequestedGlasses(next.deviceId) else {
                    fail(tr("리모컨에 연결한 안경이 바뀌었습니다."))
                    return
                }
                let states = next.stateStream()
                let errors = next.errorStream()
                sessionTasks.append(Task {
                    for await error in errors {
                        guard generation == token else { return }
                        shutter.sessionFailed(error)
                        fail(Self.sessionMessage(error))
                    }
                })
                try next.start()
                for await state in states {
                    guard generation == token else { return }
                    switch state {
                    case .started:
                        guard matchesRequestedGlasses(next.deviceId) else {
                            fail(tr("리모컨에 연결한 안경이 바뀌었습니다."))
                            return
                        }
                        if dotCameraActive { shutter.attach(to: next) }
                        if buttonOnly {
                            timeout?.cancel()
                            phase = .buttonStandby
                        } else if camera == nil { try attachCamera(next, token) }
                    case .paused:
                        shutter.interrupted(paused: true)
                        fail(tr("연결이 일시 중단됐어요. 안경을 착용한 뒤 다시 연결하세요."))
                    case .stopped: fail(tr("안경과 연결이 종료됐어요. 다시 연결하세요."))
                    default: break
                    }
                }
            } catch {
                guard generation == token else { return }
                if let e = error as? VoiceFailure { fail(e.message) }
                else if let e = error as? DeviceSessionError {
                    shutter.sessionFailed(e)
                    fail(Self.sessionMessage(e))
                }
                else { fail(tr("안경 연결과 Meta AI 카메라 권한을 확인하세요. %@", error.localizedDescription)) }
            }
        })
    }

    private static func sessionMessage(_ error: DeviceSessionError) -> String {
        switch error {
        case .dwaUnavailable: tr("안경의 DAT 앱에 연결할 수 없습니다. 안경을 다시 켜고 Meta AI에서 연결을 확인하세요.")
        case .noEligibleDevice, .deviceNotWorn: tr("안경을 착용하고 Meta AI에서 연결 상태를 확인하세요.")
        case .datAppOnTheGlassesUpdateRequired, .dwaOutOfStuRange, .insufficientSDKVersion:
            tr("안경 펌웨어와 Meta AI 앱을 업데이트한 뒤 다시 연결하세요.")
        case .batteryCritical: tr("안경을 충전한 뒤 다시 연결하세요.")
        case .thermalCritical, .thermalEmergency: tr("안경이 식은 뒤 다시 시도하세요.")
        default: tr("세션 오류 · %@", error.localizedDescription)
        }
    }

    func attachCamera(_ session: DeviceSession, _ token: UUID) throws {
        guard matchesRequestedGlasses(session.deviceId) else {
            fail(tr("리모컨에 연결한 안경이 바뀌었습니다."))
            return
        }
        if takingDotPhoto { recordDotStage(.camera) }
        let config = StreamConfiguration(videoCodec: .raw, audioCodec: nil, resolution: .medium, frameRate: 15)
        guard let next = try session.addCamera(config: config) else {
            fail(tr("안경 카메라를 사용할 수 없어요. 다른 촬영을 종료하세요.")); return
        }
        camera = next
        if mode == .full { startPhoto(next.photo, token) }
        else { startStream(next.stream, token) }
    }

    // SDK callbacks can arrive on arbitrary queues. Discard all callbacks from a closed session.
    private func listen<T: Sendable>(_ source: any Announcer<T>, _ token: UUID,
                                     _ apply: @escaping @MainActor (CameraModel, T) -> Void) {
        listeners.append(source.listen { [weak self] value in
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                apply(self, value)
            }
        })
    }

    private func startStream(_ stream: MWDATCamera.Stream, _ token: UUID) {
        listen(stream.errorPublisher, token) { model, error in
            switch error {
            case .localNetworkPermissionDenied: model.fail(tr("설정에서 %@의 로컬 네트워크 접근을 허용하세요.", AppIdentity.name))
            case .deviceNotConnected, .timeout:
                model.fail(tr("안경 Wi-Fi에 연결하지 못했어요. 로컬 네트워크 권한과 연결 요청을 확인하세요."))
            case .hingesClosed: model.fail(tr("안경 다리를 펼치고 착용하세요."))
            case .permissionDenied: model.fail(tr("Meta AI에서 안경 카메라 사용을 허용하세요."))
            default: model.fail(tr("미리보기 오류 · %@", error.localizedDescription))
            }
        }
        listen(stream.statePublisher, token) { model, state in
            if model.phase == .holding {
                model.checkHeldStream(model.camera?.stream.state ?? .stopped)
                return
            }
            if state == .paused { model.shutter.interrupted(paused: true) }
            if state == .paused || (state == .stopped && model.phase != .starting) {
                model.fail(tr("미리보기가 중단됐어요. 다시 연결하세요."))
            }
        }
        if dotCameraActive {
            // The first frame signals readiness only. Never display, cache or
            // upload video frames. Only an explicit request can fire the shutter.
            if takingDotPhoto { recordDotStage(.firstFrame) }
            let (ready, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
            listeners.append(stream.videoFramePublisher.listen { _ in
                signal.yield(())
                signal.finish()
            })
            sessionTasks.append(Task { [weak self] in
                for await _ in ready {
                    guard !Task.isCancelled, let self, generation == token, dotCameraActive else { return }
                    markReady()
                }
            })
            stream.start()
            return
        }
        listen(stream.photoDataPublisher, token) { model, photo in model.receiveFromGlasses(photo.data, token) }
        // Keep only the newest frame when the display or decoder falls behind.
        let (frames, sink) = AsyncStream<VideoFrame>.makeStream(bufferingPolicy: .bufferingNewest(1))
        listeners.append(stream.videoFramePublisher.listen { frame in sink.yield(frame) })
        sessionTasks.append(Task.detached(priority: .userInitiated) { [weak self] in
            for await frame in frames {
                guard !Task.isCancelled else { break }
                if let image = frame.makeUIImage() { await self?.show(image, token) }
            }
        })
        stream.start()
    }

    // A reused stream outlives a request. Invalidate queued callbacks from
    // earlier shutters independently of the device session's generation.
    func listenForPreviewShot(_ stream: MWDATCamera.Stream, _ token: UUID) {
        clearPreviewShotListener()
        let id = previewShotID
        previewShotListener = stream.photoDataPublisher.listen { [weak self] photo in
            Task { @MainActor in
                guard let self, self.generation == token, self.previewShotID == id, self.takingDotPhoto else { return }
                self.receiveFromGlasses(photo.data, token)
            }
        }
    }

    func clearPreviewShotListener() {
        previewShotID = UUID()
        if let old = previewShotListener { Task { await old.cancel() } }
        previewShotListener = nil
    }

    private func show(_ image: UIImage, _ token: UUID) {
        guard generation == token else { return }
        preview = image
        markReady()
    }

    private func startPhoto(_ photo: MWDATCamera.Photo, _ token: UUID) {
        listen(photo.statePublisher, token) { model, state in
            if state == .started { model.markReady() }
            if state == .stopped && model.phase != .starting { model.fail(tr("사진 세션이 종료됐어요.")) }
        }
        listen(photo.errorPublisher, token) { model, error in model.fail(tr("촬영 오류 · %@", error.localizedDescription)) }
        listen(photo.transferProgressPublisher, token) { model, progress in
            if model.takingDotPhoto && model.progress == 0 && progress.fraction > 0 {
                model.recordDotStage(.receiving)
            }
            model.progress = progress.fraction
        }
        listen(photo.photoDataPublisher, token) { model, photo in model.receiveFromGlasses(photo.imageData, token) }
        photo.start()
    }

    private func receiveFromGlasses(_ data: Data, _ token: UUID) {
        guard matchesRequestedGlasses(session?.deviceId) else {
            fail(tr("리모컨에 연결한 안경이 바뀌었습니다."))
            return
        }
        receive(data, token)
    }
}
