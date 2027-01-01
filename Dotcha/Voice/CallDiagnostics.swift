import Foundation
import Observation

// One call, in memory. Keep the report boundary closed to arbitrary text,
// device identifiers, wall-clock times, error descriptions and media.
@MainActor @Observable final class CallDiagnostics {
    enum Rejection: String, CaseIterable {
        case inactive = "버튼 대기 중지"
        case duplicate = "중복 신호"
        case preparing = "듣기 준비 중"
        case busy = "촬영 또는 전송 중"
        case connection = "안경 연결 확인 필요"
    }

    enum Event {
        case dialing, connected, ended, interrupted, systemEnd
        case routeChanged, disconnected, audio(bluetooth: Bool)
        case media(RemoteInput), muted(Bool), handsFree(Bool)
        case recognition(VisualQuestion.RecognitionEvent.Stage)
        case connecting, disabled, retry, manualRetry, hold, doublePress, ignored(Rejection)
        case lowBattery, temperature, deviceUnavailable, sessionError
        case request(button: Bool), received, uploading, uploaded, result(SessionMetrics.Photo.Result)

        var label: String {
            switch self {
            case .dialing: tr("발신 요청")
            case .connected: tr("통화 연결됨")
            case .ended: tr("통화 종료")
            case .interrupted: tr("통화 오디오 중단")
            case .systemEnd: tr("시스템 통화 종료")
            case .routeChanged: tr("오디오 경로 변경")
            case .disconnected: tr("오디오 기기 연결 해제")
            case .audio(let bluetooth): bluetooth ? tr("Bluetooth 통화 오디오") : tr("Bluetooth 통화 경로 미확인")
            case .media(let input): tr("미디어 명령 · %@", tr(input.rawValue))
            case .muted(let value): value ? tr("음소거") : tr("음소거 해제")
            case .handsFree(let value): value ? tr("핸즈프리 시작") : tr("핸즈프리 종료")
            case .recognition(let stage): tr(stage.rawValue)
            case .connecting: tr("안경 촬영 버튼 연결 중")
            case .disabled: tr("촬영 버튼 꺼짐")
            case .lowBattery: tr("Meta SDK · 배터리 부족 신호")
            case .temperature: tr("Meta SDK · 온도 경고")
            case .deviceUnavailable: tr("Meta SDK · 안경에 연결할 수 없음")
            case .sessionError: tr("Meta SDK · 세션 오류")
            case .retry: tr("버튼 자동 복구 시도")
            case .manualRetry: tr("버튼 수동 재연결")
            case .hold: tr("길게 누름 · 촬영 안 함")
            case .doublePress: tr("두 번 누름 · 촬영 안 함")
            case .ignored(let reason): tr("짧게 누름 · 촬영 안 함 · %@", tr(reason.rawValue))
            case .request(let button): button ? tr("짧게 누름 · 촬영 요청") : tr("촬영 명령 인식 · 한 장 요청")
            case .received: tr("안경 사진 수신")
            case .uploading: tr("업로드")
            case .uploaded: tr("사진 업로드 완료 · 메시지 전송")
            case .result(let outcome): tr(outcome.rawValue)
            }
        }
    }

    struct Entry: Identifiable {
        let id: Int
        let elapsed: Double
        let request: Int?
        let event: Event
        var line: String {
            let offset = String(format: "+%.2fs", locale: Locale(identifier: "en_US_POSIX"), elapsed)
            return offset + "  " + (request.map { "#\($0)  " } ?? "") + event.label
        }
    }

    struct Counts {
        var requests = 0
        var received = 0
        var accepted = 0
        var skipped: [Rejection: Int] = [:]
        var shortPresses: Int { requests + skipped.values.reduce(0, +) }
    }

    static let capacity = 400
    private(set) var entries: [Entry] = []
    private(set) var counts = Counts()
    private var origin: ContinuousClock.Instant?
    private var sequence = 0
    private var request = 0
    private var button: Bool?

    func clear() {
        origin = nil
        sequence = 0
        request = 0
        button = nil
        counts = Counts()
        entries.removeAll(keepingCapacity: true)
    }

    func begin() {
        clear()
        origin = .now
        record(.dialing)
    }

    func end() {
        record(.ended)
        origin = nil
    }

    // The same request number follows every stage, even when unrelated inputs
    // arrive during upload. Counters outlive eviction of individual entries.
    func record(_ event: Event) {
        guard let origin else { return }
        var number: Int?
        switch event {
        case .ignored(let reason):
            counts.skipped[reason, default: 0] += 1
        case .request(let fromButton):
            request += 1
            number = request
            button = fromButton
            if fromButton { counts.requests += 1 }
        case .received, .uploading, .uploaded, .result:
            guard let button else { return }
            number = request
            if case .received = event, button { counts.received += 1 }
            if case .result(let result) = event {
                if button && (result == .accepted || result == .attached) { counts.accepted += 1 }
                self.button = nil
            }
        default: break
        }
        sequence += 1
        entries.append(Entry(id: sequence, elapsed: origin.duration(to: .now) / .seconds(1),
                             request: number, event: event))
        if entries.count > Self.capacity { entries.removeFirst() }
    }

    var summary: [String] {
        var rows = [tr("짧은 누름 수신 %@회 · 촬영 요청 %@건", counts.shortPresses, counts.requests),
                    tr("사진 수신 %@건 · 메시지 접수 %@건", counts.received, counts.accepted)]
        for reason in Rejection.allCases {
            if let count = counts.skipped[reason] { rows.append(tr("%@ · %@회", tr(reason.rawValue), count)) }
        }
        return rows
    }

    var report: String {
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let version = ProcessInfo.processInfo.operatingSystemVersion
        var rows = ["Dotcha · \(build) · iOS \(version.majorVersion).\(version.minorVersion)",
                    tr("안경 촬영 버튼"), tr("앱에 도착한 짧은 누름만 집계합니다. 음성 요청은 제외합니다.")]
        rows += summary
        rows += ["", tr("최근 통화 · 시간순 기록")]
        if sequence > entries.count { rows.append(tr("최근 %@단계만 표시합니다.", Self.capacity)) }
        rows += entries.map(\.line)
        return rows.joined(separator: "\n")
    }
}
