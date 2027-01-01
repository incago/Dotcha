import XCTest
@testable import DotGlasses

@MainActor final class MetricsTests: XCTestCase {
    func testQuickCaptureIsOptInAndGroupedSeparatelyForSameUploadSize() {
        let defaults = UserDefaults.standard
        let key = "handsFreeQuickCapture"
        let previous = defaults.object(forKey: key)
        defer { defaults.set(previous, forKey: key) }
        defaults.removeObject(forKey: key)
        let metrics = SessionMetrics()
        XCTAssertEqual(metrics.startPhoto(at: .now, background: true), .full)
        metrics.quickCapture = true
        XCTAssertTrue(SessionMetrics().quickCapture)
        metrics.accepted(17, confirmed: true)
        XCTAssertEqual(metrics.startPhoto(at: .now, background: true), .preview)
        metrics.quickCapture = false
        metrics.accepted(9, confirmed: true)
        XCTAssertEqual(metrics.photos(for: .full, size: metrics.size).compactMap(\.accepted), [17])
        XCTAssertEqual(metrics.photos(for: .preview, size: metrics.size).compactMap(\.accepted), [9])
    }

    func testChangingSizePreservesRunningRequestAndGroupsLaterMeasurements() {
        let previous = UserDefaults.standard.object(forKey: "photoSize")
        defer { UserDefaults.standard.set(previous, forKey: "photoSize") }
        let metrics = SessionMetrics()
        metrics.size = .standard
        metrics.startPhoto(at: .now, background: true)
        metrics.size = .compact
        metrics.received(5)
        metrics.accepted(12, confirmed: true)
        XCTAssertEqual(metrics.photos.first?.size, .standard)
        XCTAssertEqual(SessionMetrics().size, .compact)
        metrics.startPhoto(at: .now, background: true)
        metrics.finishPhoto(failed: true)
        metrics.startPhoto(at: .now, background: false)
        metrics.accepted(14, confirmed: true)
        let compact = metrics.photos.filter { $0.size == .compact }
        XCTAssertEqual(compact.count, 2)
        XCTAssertEqual(compact.compactMap(\.accepted), [14])
        XCTAssertEqual(metrics.photos.filter { $0.size == .standard }.compactMap(\.accepted), [12])
    }

    func testMedianAndLongestAreBasedOnAvailableMeasurementsOnly() {
        XCTAssertNil(SessionMetrics.summary([]))
        XCTAssertEqual(SessionMetrics.summary([5, 2, 3])?.median, 3)
        XCTAssertEqual(SessionMetrics.summary([5, 2, 1, 3])?.median, 2.5)
        XCTAssertEqual(SessionMetrics.summary([5, 2, 1, 3])?.longest, 5)
    }

    func testOnlyTheFirstOutputAfterReceiptWithinWindowIsShown() throws {
        let metrics = SessionMetrics()
        let start = ContinuousClock.now
        metrics.startPhoto(at: start, background: true)
        metrics.received(2)
        metrics.prepared(2.5, bytes: 150)
        metrics.uploaded(3)
        metrics.outputStarted(at: start + .seconds(3))
        metrics.accepted(4, confirmed: false)
        metrics.outputStarted(at: start + .seconds(2))
        XCTAssertNil(metrics.photos.first?.output)
        metrics.outputStarted(at: start + .seconds(6))
        metrics.outputStarted(at: start + .seconds(8))
        let row = try XCTUnwrap(metrics.photos.first)
        XCTAssertEqual(row.output, 6)
        XCTAssertEqual(row.bytes, 150)
        XCTAssertEqual(row.result, .accepted)
        XCTAssertTrue(row.background)
        metrics.startPhoto(at: start + .seconds(10), background: false)
        metrics.accepted(1, confirmed: true)
        metrics.outputStarted(at: start + .seconds(42))
        XCTAssertNil(metrics.photos.first?.output)
        XCTAssertEqual(metrics.photos.first?.result, .attached)
        metrics.startPhoto(at: start, background: false)
        metrics.accepted(1, confirmed: true)
        metrics.endCall()
        metrics.outputStarted(at: start + .seconds(5))
        XCTAssertNil(metrics.photos.first?.output)
    }

    func testInterruptedAndFailedPhotosStayInDenominatorAndHistoryIsBounded() {
        let metrics = SessionMetrics()
        for _ in 0..<51 {
            metrics.startPhoto(at: .now, background: false)
            metrics.received(0.2)
            metrics.finishPhoto(failed: true)
            metrics.accepted(1, confirmed: true)
        }
        XCTAssertEqual(metrics.photos.count, 50)
        XCTAssertTrue(metrics.photos.allSatisfy { $0.result == .failed && $0.accepted == nil })
        metrics.startPhoto(at: .now, background: false)
        metrics.endCall()
        XCTAssertEqual(metrics.photos.first?.result, .stopped)
        metrics.clear()
        XCTAssertTrue(metrics.photos.isEmpty)
    }

    func testDeviceSwapAndUnknownLevelsDoNotInventBatteryChanges() throws {
        let m = SessionMetrics()
        let start = ContinuousClock.now
        let a = SessionMetrics.Reading(phone: .init(90, charging: false), glasses: .init(72, charging: false), device: "A")
        let b = SessionMetrics.Reading(phone: .init(88, charging: false), glasses: .init(69, charging: false), device: "A")
        let c = SessionMetrics.Reading(phone: .init(-1, charging: nil), glasses: .init(97, charging: true), device: "B")
        m.change(to: .standby, at: start, reading: a)
        m.change(to: .standby, at: start + .seconds(60), reading: b)
        m.change(to: .voice, at: start + .seconds(3600), reading: b)
        m.change(to: .handsFree, at: start + .seconds(3660), reading: c)
        m.clear()
        XCTAssertEqual(m.segments.count, 2)
        XCTAssertEqual(m.segments.last?.seconds, 3600)
        XCTAssertEqual(m.segments.last?.glassesStart?.percent, 72)
        XCTAssertEqual(m.segments.last?.glassesEnd?.percent, 69)
        XCTAssertNil(m.segments.first?.glassesEnd)
        XCTAssertNil(m.segments.first?.phoneEnd)
        XCTAssertNil(SessionMetrics.Level(101, charging: true))
        m.change(to: nil, at: start + .seconds(4000), reading: c)
        XCTAssertEqual(m.segments.map(\.mode), [.handsFree, .voice, .standby])
        XCTAssertEqual(m.segments.first?.glassesEnd?.charging, true)
        XCTAssertNil(m.current)
        m.clear()
        XCTAssertTrue(m.segments.isEmpty)
    }

    func testRefreshRemembersChargingAndUnknownStateOnlyWithinSegment() {
        let m = SessionMetrics()
        let unplugged = SessionMetrics.Reading(phone: .init(90, charging: false), glasses: .init(70, charging: false), device: "A")
        m.change(to: .standby, reading: unplugged)
        m.refresh(reading: .init(phone: .init(91, charging: true), glasses: .init(69, charging: nil), device: "A"))
        m.refresh(reading: unplugged)
        XCTAssertEqual(m.current?.phoneCharge, .detected)
        XCTAssertEqual(m.current?.glassesCharge, .unknown)
        m.change(to: .voice, reading: unplugged)
        XCTAssertEqual(m.segments.first?.phoneCharge, .detected)
        XCTAssertEqual(m.segments.first?.glassesCharge, .unknown)
        XCTAssertEqual(m.current?.phoneCharge, .unplugged)
        XCTAssertEqual(m.current?.glassesCharge, .unplugged)
        m.refresh(reading: .init(phone: nil, glasses: nil, device: nil))
        m.change(to: nil, reading: .init(phone: .init(92, charging: true), glasses: .init(68, charging: false), device: "A"))
        XCTAssertEqual(m.segments.first?.phoneCharge, .detected)
        XCTAssertEqual(m.segments.first?.glassesCharge, .unknown)
    }

    func testReturningToOriginalGlassesAfterRefreshDoesNotMixDevices() {
        let m = SessionMetrics()
        let a = SessionMetrics.Reading(phone: .init(90, charging: false), glasses: .init(70, charging: false), device: "A")
        m.change(to: .voice, reading: a)
        m.refresh(reading: .init(phone: a.phone, glasses: .init(50, charging: true), device: "B"))
        m.refresh(reading: a)
        XCTAssertNil(m.current?.glassesEnd)
        m.change(to: .handsFree, reading: a)
        XCTAssertNil(m.segments.first?.glassesEnd)
        XCTAssertEqual(m.segments.first?.phoneCharge, .unplugged)
        XCTAssertEqual(m.current?.glassesEnd, a.glasses)
        XCTAssertEqual(m.current?.glassesCharge, .unplugged)
        m.change(to: nil, reading: a)
    }

    func testOutputMarkerIgnoresOtherEvents() {
        XCTAssertTrue(VoicePeer.startsOutput(Data(#"{"type":"output_audio_buffer.started"}"#.utf8)))
        XCTAssertFalse(VoicePeer.startsOutput(Data(#"{"type":"output_audio_buffer.stopped"}"#.utf8)))
        XCTAssertFalse(VoicePeer.startsOutput(Data(#"{"type":"other","text":"output_audio_buffer.started"}"#.utf8)))
        XCTAssertFalse(VoicePeer.startsOutput(Data()))
    }
}

extension MetricsTests {
    func testCallReportCountsButtonRequestsOnlyAndKeepsInterleavedEventsSeparate() {
        let metrics = SessionMetrics()
        let log = metrics.diagnostics
        log.begin()
        metrics.startPhoto(at: .now, background: true, fromShutter: true)
        metrics.received(1)
        log.record(.ignored(.busy))
        metrics.beginUpload(after: 1.1)
        metrics.uploaded(2)
        metrics.accepted(3, confirmed: true)
        metrics.startPhoto(at: .now, background: false)
        metrics.received(1)
        metrics.accepted(2, confirmed: false)
        log.record(.ignored(.preparing))
        log.record(.doublePress)
        metrics.startPhoto(at: .now, background: false, fromShutter: true)
        metrics.uploaded(2)
        metrics.finishPhoto()
        XCTAssertEqual(log.counts.shortPresses, 4)
        XCTAssertEqual(log.counts.requests, 2)
        XCTAssertEqual(log.counts.received, 1)
        XCTAssertEqual(log.counts.accepted, 1)
        XCTAssertEqual(log.entries.compactMap(\.request), [1,1,1,1,1,2,2,2,3,3,3])
        XCTAssertTrue(log.report.contains("#3  " + tr("접수 미확인")))
        XCTAssertTrue(log.report.contains("#1  " + tr("첨부 확인")))
        log.end()
        let snapshot = log.report
        log.record(.ignored(.duplicate))
        XCTAssertEqual(log.report, snapshot)
        log.begin()
        XCTAssertEqual(log.counts.shortPresses, 0)
        XCTAssertEqual(log.entries.count, 1)
        metrics.clear()
        XCTAssertTrue(log.entries.isEmpty)
    }

    func testDiagnosticCapacityDoesNotResetCountsAndReportTracksLanguage() {
        let log = CallDiagnostics()
        log.begin()
        log.record(.ignored(.connection))
        for _ in 0...CallDiagnostics.capacity { log.record(.routeChanged) }
        XCTAssertEqual(log.entries.count, CallDiagnostics.capacity)
        XCTAssertEqual(log.counts.shortPresses, 1)
        XCTAssertEqual(log.entries.first?.id, 4)
        let original = AppLanguage.shared.selection
        defer { AppLanguage.shared.select(original) }
        var translations = Set<String>()
        for language in CommandLanguage.allCases {
            AppLanguage.shared.select(language)
            translations.insert(log.summary[0])
            XCTAssertTrue(log.report.contains(tr("최근 %@단계만 표시합니다.", CallDiagnostics.capacity)))
            for reason in CallDiagnostics.Rejection.allCases {
                if language != .korean { XCTAssertNotEqual(tr(reason.rawValue), reason.rawValue) }
            }
        }
        XCTAssertEqual(translations.count, 5)
    }
}
