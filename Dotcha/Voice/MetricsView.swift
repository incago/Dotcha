import SwiftUI

struct CallTimingLabel: View {
    let item: DotCall.Attempt

    var body: some View {
        let duration = item.latency.map { String(format: tr("%.2f초"), $0) } ?? tr("미연결")
        let background = item.startedInBackground ? tr("배경 발신") : (item.background ? tr("배경 전환") : nil)
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(item.source).fixedSize()
                if let background { Text(background).foregroundStyle(.secondary).fixedSize() }
                Spacer(minLength: 8)
                Text(duration).fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                TimingHeading(title: item.source, value: duration)
                if let background { Text(background).foregroundStyle(.secondary) }
            }
        }.monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TimingHeading: View {
    let title: String
    let value: String
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if textSize < .accessibility4 {
                HStack {
                    Text(title).bold().fixedSize()
                    Spacer(minLength: 8)
                    Text(value).fixedSize()
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).bold()
                Text(value)
            }
        }
    }
}

struct MetricsView: View {
    let call: DotCall
    let remote: GlassesRemote
    @Bindable var metrics: SessionMetrics
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var reset = false
    @State private var preview: DiagnosticPreview?

    var body: some View {
        NavigationStack {
            List {
                if !metrics.diagnostics.entries.isEmpty || call.busy || !call.recent.isEmpty || !remote.lastEvent.isEmpty || !call.visual.recognitionEvents.isEmpty {
                    Section {
                        connectionDetails
                        if !call.visual.recognitionEvents.isEmpty { recognitionHistory }
                        if !metrics.diagnostics.entries.isEmpty {
                            Button {
                                // Freeze exactly what will be shared while new events keep arriving.
                                preview = DiagnosticPreview(report: metrics.diagnostics.report)
                            } label: {
                                Label(tr("진단 보고서 보기"), systemImage: "doc.text.magnifyingglass")
                            }
                            .accessibilityIdentifier("diagnosticReport")
                        }
                        if let arrival = call.visual.arrival {
                            let parts = [String(format: tr("수신 %.1f초"), arrival),
                                         call.visual.delivered.map { String(format: tr("접수 %.1f초"), $0) },
                                         call.visual.elapsed.map { String(format: tr("텍스트 %.1f초"), $0) }]
                            Text(parts.compactMap { $0 }.joined(separator: " · ")).font(.footnote)
                        }
                    }
                }
                Section {
                    PhotoSizePicker(selection: $metrics.size, segmented: true)
                    QuickCaptureOptions(metrics: metrics)
                } header: { Text(tr("핸즈프리 사진")) }
                footer: {
                    Text(tr("다음 촬영부터 적용돼요. 절약은 전송 크기와 화질을 낮춰요. 작은 글씨에는 기본을 권장해요."))
                }
                photoSummary
                callSummary
                battery
                Section {
                    Button(tr("측정 기록 초기화"), role: .destructive) { reset = true }
                        .disabled(call.busy || metrics.mode != nil)
                } footer: {
                    Text(tr("메모리에 사진 질문 50건, 통화 10건, 배터리 30구간까지 보관합니다. 통화와 리모컨 대기 종료 후 초기화할 수 있습니다."))
                }
            }
            .navigationTitle(tr("속도와 배터리"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("완료")) { dismiss() } }
            .confirmationDialog(tr("사진 질문 측정값, 최근 통화와 배터리 기록을 지울까요?"), isPresented: $reset) {
                Button(tr("기록 초기화"), role: .destructive) {
                    guard !call.busy, metrics.mode == nil else { return }
                    metrics.clear()
                    call.clearHistory()
                }
            }
            .sheet(item: $preview) { snapshot in
                DiagnosticReportView(report: snapshot.report)
            }
            .onAppear { metrics.refresh() }
        }.tint(.ink)
    }

    private var connectionDetails: some View {
        DisclosureGroup(tr("통화 연결 진단")) {
            VStack(alignment: .leading, spacing: 10) {
                if let latency = call.latency, let ready = call.audioReady {
                    Text(String(format: tr("iOS 오디오 %.2f초  ·  Dot 연결 %.2f초"), ready, latency)).font(.caption).foregroundStyle(.secondary)
                }
                if call.continuedInBackground { Label(tr("백그라운드 전환 기록"), systemImage: "lock").font(.caption) }
                if !call.route.isEmpty { Text(call.route).font(.subheadline).privacySensitive() }
                if !call.lastControl.isEmpty { Text(call.lastControl).font(.caption) }
                if !call.serverStatus.isEmpty { Text(call.serverStatus).font(.footnote).foregroundStyle(.secondary) }
                if !remote.lastEvent.isEmpty { Text(tr("최근 미디어 명령 · ") + remote.lastEvent).font(.caption) }
                if !call.returnStatus.isEmpty || !remote.returnStatus.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Label(tr("리모컨 복귀"), systemImage: "arrow.clockwise").font(.subheadline.bold())
                        if !call.returnStatus.isEmpty { Text(call.returnStatus) }
                        if !remote.returnStatus.isEmpty { Text(remote.returnStatus) }
                        if !call.busy && !remote.armed { Text(tr("현재 대기 꺼짐")).foregroundStyle(.orange) }
                    }
                    .font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14).background(Color.surface, in: RoundedRectangle(cornerRadius: 16))
                }
                if call.recoveries > 0 { Text(tr("일시 단절 복구 %@회", call.recoveries)) }
            }.font(.footnote).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
        }.font(.subheadline)
    }

    private var recognitionHistory: some View {
        DisclosureGroup(tr("음성·버튼 진단")) {
            if metrics.diagnostics.counts.shortPresses > 0 {
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("안경 촬영 버튼")).font(.subheadline.bold())
                    ForEach(metrics.diagnostics.summary, id: \.self) { Text($0).font(.footnote) }
                    Text(tr("앱에 도착한 짧은 누름만 집계합니다. 음성 요청은 제외합니다."))
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(.vertical, 4)
            }
            ForEach(call.visual.recognitionEvents) { event in
                HStack {
                    Text(tr(event.stage.rawValue))
                    Spacer()
                    Text(event.time, format: .dateTime.hour().minute().second()).monospacedDigit()
                }.font(.footnote).padding(.vertical, 3)
            }
            Text(tr("최근 6단계만 표시합니다. 음성이나 문장은 저장하지 않습니다."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func seconds(_ value: Double?) -> String {
        value.map { String(format: tr("%.2f초"), $0) } ?? tr("미확인")
    }

    @ViewBuilder private func summary(_ name: String, _ values: [Double], inlineTitle: String? = nil) -> some View {
        if let result = SessionMetrics.summary(values) {
            ViewThatFits(in: .horizontal) {
                if !textSize.isAccessibilitySize {
                    HStack {
                        Text(inlineTitle ?? name).fixedSize()
                        Spacer(minLength: 8)
                        Text(seconds(result.median) + " / " + seconds(result.longest))
                            .foregroundStyle(.secondary).fixedSize()
                    }.accessibilityElement(children: .combine)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).fontWeight(.medium)
                    durationRow(tr("중앙값"), result.median)
                    durationRow(tr("최장"), result.longest)
                }
            }.monospacedDigit()
        }
    }

    private func durationRow(_ title: String, _ duration: Double) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Text(seconds(duration)).lineLimit(1).minimumScaleFactor(0.8)
        }.font(.footnote).accessibilityElement(children: .combine)
    }

    @ViewBuilder private func photoGroup(_ mode: CaptureMode, size: SessionMetrics.Size, reused: Bool = false) -> some View {
        let group = metrics.photos(for: mode, size: size, reused: reused)
        if let first = group.first {
            let accepted = group.compactMap(\.accepted)
            VStack(alignment: .leading, spacing: 8) {
                let count = Text(tr("접수 %@ / %@", accepted.count, group.count))
                    .foregroundStyle(accepted.isEmpty ? Color.secondary : Color.ink)
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text(first.title).bold().fixedSize()
                        Spacer(minLength: 8)
                        count.fixedSize()
                    }
                    VStack(alignment: .leading) { Text(first.title).bold(); count }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier((reused ? "reusedPhotoSummary" : mode == .preview ? "quickPhotoSummary" : "photoSummary") + String(size.pixels))
                summary(tr("사진 수신"), group.compactMap(\.arrival))
                summary(tr("메시지 접수"), accepted)
                summary(tr("다음 음성 신호"), group.compactMap(\.output))
            }.font(.subheadline)
        }
    }

    @ViewBuilder private var photoSummary: some View {
        let items = metrics.photos
        Section {
            if items.isEmpty {
                Text(tr("핸즈프리에서 “안경으로 확인해 줘”라고 말해 보세요.")).foregroundStyle(.secondary)
            } else {
                ForEach(CaptureMode.allCases, id: \.self) { mode in
                    ForEach(SessionMetrics.Size.allCases, id: \.self) { size in
                        photoGroup(mode, size: size)
                        if mode == .preview { photoGroup(mode, size: size, reused: true) }
                    }
                }
                ForEach(items) { item in
                    DisclosureGroup {
                        LabeledContent(tr("상태"), value: tr(item.result.rawValue) + (item.accepted == nil ? " · " + item.step : ""))
                        if item.fromShutter {
                            Label(tr("안경 촬영 버튼 · 한 장 요청"), systemImage: "camera.fill")
                        }
                        if item.usedPrewarm {
                            Label(tr("첫 촬영 미리 준비"), systemImage: "camera.badge.clock")
                        }
                        LabeledContent(tr("촬영 요청 → 수신"), value: seconds(item.arrival))
                        if let shutter = item.shutterToPhone, let arrival = item.arrival {
                            VStack(alignment: .leading, spacing: 5) {
                                let setup = item.captureMode == .preview ? tr("요청 → 첫 화면") : tr("카메라 준비 등")
                                LabeledContent(item.reusedConnection ? tr("요청 → 셔터") : setup, value: seconds(max(0, arrival - shutter)))
                                LabeledContent(tr("셔터 → 사진 데이터 수신"), value: seconds(shutter))
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            .font(.caption).foregroundStyle(.secondary).padding(.leading, 12)
                        }
                        if let ready = item.prepared, let arrival = item.arrival {
                            LabeledContent(tr("JPEG 변환"), value: seconds(ready - arrival))
                        }
                        if let bytes = item.bytes {
                            LabeledContent(tr("전송 사진"), value: ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
                        }
                        if item.savedBytes > 0 {
                            LabeledContent(tr("JPEG 최적화로 절약"), value: ByteCountFormatter.string(
                                fromByteCount: Int64(item.savedBytes), countStyle: .file))
                        }
                        if let hold = item.hold {
                            LabeledContent(tr("사진 수신 후"), value: hold.end?.label ?? tr("카메라 연결 유지"))
                            if let elapsed = hold.seconds {
                                LabeledContent(tr("연결 유지 시간"), value: seconds(elapsed))
                            }
                            if hold.recovered {
                                Label(tr("미리보기 연결 회복"), systemImage: "arrow.clockwise")
                            }
                        } else if let start = item.uploadStarted, let ready = item.prepared {
                            LabeledContent(tr("카메라 종료 대기"), value: seconds(max(0, start - ready)))
                        }
                        if let upload = item.uploaded, let start = item.uploadStarted ?? item.prepared {
                            LabeledContent(tr("업로드"), value: seconds(upload - start))
                            if let timing = item.upload { webSteps(timing, transfer: tr("파일 전송")) }
                        }
                        if let accepted = item.accepted, let upload = item.uploaded {
                            LabeledContent(tr("메시지 전송"), value: seconds(accepted - upload))
                            if let timing = item.post { webSteps(timing, transfer: tr("메시지 등록")) }
                            LabeledContent(tr("요청 → 접수"), value: seconds(accepted))
                            LabeledContent(tr("요청 → 다음 음성 신호"), value: seconds(item.output))
                            if item.output == nil, let audio = item.estimatedOutput {
                                LabeledContent(tr("수신 음량 기준 추정"), value: seconds(audio))
                            }
                        }
                    } label: {
                        ViewThatFits(in: .horizontal) {
                            HStack {
                                Text(item.time, format: .dateTime.hour().minute().second())
                                Text(item.title)
                                if item.background { Text(tr("배경")).foregroundStyle(.secondary) }
                                Spacer()
                                Text(item.accepted == nil ? tr(item.result.rawValue) : seconds(item.accepted))
                            }.fixedSize(horizontal: true, vertical: false)
                            VStack(alignment: .leading) {
                                Text(item.time, format: .dateTime.hour().minute().second())
                                Text(item.title + (item.background ? tr(" · 배경") : ""))
                                Text(item.accepted == nil ? tr(item.result.rawValue) : seconds(item.accepted))
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.font(.subheadline).monospacedDigit().accessibilityIdentifier("photoTiming")
                }
            }
        } header: { Text(textSize.isAccessibilitySize ? tr("사진 질문") : tr("사진 질문 · 중앙값 / 최장")) }
        footer: {
            Text(tr("촬영 요청부터 잽니다. 하위 항목 중 동시에 진행한 시간은 겹칠 수 있습니다. 각 단계에 도달한 건만 시간에 포함합니다. 접수 후 30초 안에 온 첫 음성 출력 신호는 다른 대화일 수 있습니다. 배경 표시는 실제 잠금 여부를 알려주지 않습니다."))
        }
    }

    private func durationLabel(_ seconds: Double) -> String {
        if seconds >= 1 { return self.seconds(seconds) }
        return seconds < 0.001 ? tr("1밀리초 미만") : String(format: tr("%.0f밀리초"), seconds * 1000)
    }

    private func webSteps(_ timing: WebTiming, transfer: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            LabeledContent(tr("계정 확인"), value: seconds(timing.auth))
            LabeledContent(timing.parallel ? tr("대화방 확인 · 동시 진행") : tr("대화방 확인"), value: seconds(timing.profile))
            if let overlap = timing.overlap {
                LabeledContent(tr("촬영 중 대화방 확인"), value: seconds(overlap))
            }
            LabeledContent(transfer, value: seconds(timing.transfer))
            if let detail = timing.detail {
                VStack(alignment: .leading, spacing: 5) {
                    LabeledContent(tr("요청 시작 → 응답 헤더"), value: durationLabel(detail.headers))
                    if let before = detail.beforeRequest, let first = detail.firstByte {
                        Group {
                            LabeledContent(tr("전송 전 대기·연결"), value: durationLabel(before))
                            LabeledContent(tr("전송 시작 → 첫 응답"), value: durationLabel(first))
                        }.padding(.leading, 12)
                    }
                    LabeledContent(tr("응답 본문 읽기"), value: durationLabel(detail.body))
                    LabeledContent(tr("응답 해석·확인"), value: durationLabel(detail.validation))
                }.padding(.leading, 12).monospacedDigit()
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
        .font(.caption).foregroundStyle(.secondary).padding(.leading, 12)
    }

    private var callSummary: some View {
        Section {
            if call.busy {
                LabeledContent(tr("현재 통화 연결"), value: seconds(call.latency))
                LabeledContent(tr("첫 음성 신호"), value: seconds(call.firstOutput))
            }
            let connected = call.recent.compactMap(\.latency)
            LabeledContent(tr("종료한 통화 중 연결"), value: "\(connected.count) / \(call.recent.count)")
            summary(tr("통화 연결"), connected, inlineTitle: tr("연결 중앙값 / 최장"))
            ForEach(call.recent) { item in
                DisclosureGroup {
                    LabeledContent(tr("오디오 준비"), value: seconds(item.audioReady))
                    LabeledContent(tr("통화 연결"), value: seconds(item.latency))
                    LabeledContent(tr("첫 음성 신호"), value: seconds(item.firstOutput))
                    if item.firstOutput == nil, let audio = item.estimatedAudio {
                        LabeledContent(tr("수신 음량 기준 추정"), value: seconds(audio))
                    }
                    LabeledContent(tr("일시 단절 복구"), value: tr("%@회", item.recoveries))
                } label: {
                    CallTimingLabel(item: item)
                }
            }.font(.subheadline).accessibilityIdentifier("callTiming")
        } header: { Text(tr("발신 요청부터 걸린 시간")) }
        footer: { Text(tr("통화 채널이 출력 시작 신호를 보내지 않으면 미확인으로 표시합니다. 수신 음량이 커진 시점은 추정치로 따로 표시합니다. 실제 안경에서 들린 시점이나 답변 내용은 알 수 없습니다.")) }
    }

    private func batteryLabel(_ title: String, from start: SessionMetrics.Level?,
                              to end: SessionMetrics.Level?, charge: SessionMetrics.Charge) -> some View {
        LabeledContent(title) {
            if let start, let end {
                let levels = "\(start.percent)% → \(end.percent)%"
                let delta = end.percent - start.percent
                let status: String = switch charge {
                case .detected: tr("충전 감지")
                case .unknown: tr("충전 미확인")
                case .unplugged: String(format: "%+d%%p", delta)
                }
                let spoken = charge != .unplugged ? status : (delta == 0 ? tr("변화 없음") :
                    tr("%@퍼센트포인트 ", abs(delta)) + (delta < 0 ? tr("감소") : tr("증가")))
                ViewThatFits(in: .horizontal) {
                    Text(levels + " · " + status).fixedSize()
                    VStack(alignment: textSize.isAccessibilitySize ? .leading : .trailing, spacing: 3) {
                        ViewThatFits(in: .horizontal) {
                            Text(levels).fixedSize()
                            VStack(alignment: .leading) {
                                Text(tr("시작 %@%%", start.percent))
                                Text(tr("종료 %@%%", end.percent))
                            }
                        }
                        Text(status)
                    }
                }.accessibilityElement(children: .ignore)
                    .accessibilityLabel(tr("시작 %@%%, 종료 %@%%, %@", start.percent, end.percent, spoken))
            } else { Text(tr("미확인")) }
        }
    }

    private func row(_ item: SessionMetrics.Segment) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            TimingHeading(title: tr(item.mode.rawValue),
                          value: Duration.seconds(item.seconds).formatted(.time(pattern: .hourMinuteSecond)))
            batteryLabel("iPhone", from: item.phoneStart, to: item.phoneEnd, charge: item.phoneCharge)
            batteryLabel(tr("안경"), from: item.glassesStart, to: item.glassesEnd, charge: item.glassesCharge)
        }.font(.subheadline).monospacedDigit()
    }

    private var battery: some View {
        Section {
            if let item = metrics.current {
                Button(tr("현재 구간 새로고침"), systemImage: "arrow.clockwise") { metrics.refresh() }
                row(item)
            }
            if metrics.segments.isEmpty && metrics.current == nil {
                Text(tr("리모컨 대기나 통화를 시작하면 잔량을 측정합니다.")).foregroundStyle(.secondary)
            }
            ForEach(metrics.segments) { row($0) }
        } header: { Text(tr("배터리 · 구간 시작과 종료")) }
        footer: { Text(tr("모드가 바뀔 때와 이 화면을 열거나 새로고침할 때만 읽어요. 충전을 감지했거나 충전 여부를 알 수 없으면 잔량 차이를 표시하지 않아요. 다른 앱 사용량도 포함돼요.")) }
    }
}

private struct DiagnosticPreview: Identifiable {
    let id = UUID()
    let report: String
}

private struct DiagnosticReportView: View {
    let report: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Label(tr("공유 전에 확인하세요. 사진, 음성, 대화 내용과 기기 이름은 포함되지 않습니다."),
                          systemImage: "hand.raised")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text(verbatim: report)
                        .font(.footnote.monospacedDigit()).lineSpacing(5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("diagnosticPreview")
                }.padding(20)
            }
            .navigationTitle(tr("진단 보고서"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("완료")) { dismiss() } }
            .safeAreaInset(edge: .bottom) {
                ShareLink(item: report) {
                    Label(tr("진단 보고서 공유"), systemImage: "square.and.arrow.up")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                .tint(.ink).foregroundStyle(Color.paper)
                .accessibilityIdentifier("shareDiagnosticReport")
                .padding(.horizontal, 20).padding(.vertical, 10).background(.bar)
            }
        }
    }
}
