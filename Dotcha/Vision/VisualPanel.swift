import SwiftUI

struct VisualPanel: View {
    enum Anchor: Hashable { case panel, question }
    let call: DotCall
    private var visual: VisualQuestion { call.visual }
    let camera: CameraModel
    let dot: PersonalDot
    private var bluetooth: Bool { call.bluetooth }
    @AppStorage("compactHints") private var compactHints = false
    @AppStorage("seenCommandExamples") private var seenExamples = false
    @State private var showExamples = false
    @State private var handsFreeConsent = false
    @State private var permission = false
    @FocusState.Binding var editing: Bool
    let previewHeight: CGFloat
    @State private var enlargedShot: UUID?
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.scenePhase) private var scenePhase

    private var actions: AnyLayout {
        textSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
    }

    var body: some View {
        VStack(spacing: 12) {
            if !visual.status.isEmpty && visual.phase != .delivered {
                Label(visual.status, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
            }
            if visual.handsFree {
                handsFreeControls
            } else {
                if visual.phase == .ready {
                    let blocker = handsFreeBlocker
                    let buttonHint = visual.metrics.sendWithShutter ? tr("안경 버튼으로 보내려면 핸즈프리를 켜세요.") : nil
                    if let hint = blocker ?? buttonHint {
                        Label(hint, systemImage: visual.metrics.sendWithShutter ? "camera" : "eyeglasses")
                            .foregroundStyle(Color.detail).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("handsFreeHint")
                    }
                    if blocker == nil {
                        Button { handsFreeConsent = true } label: {
                            Label(tr("핸즈프리 켜기"), systemImage: "eyeglasses").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered).controlSize(.large)
                    }
                }
                manualControls
            }
        }
        .onChange(of: visual.handsFree, initial: true) { _, enabled in
            showExamples = enabled && !compactHints && !seenExamples
        }
        .onChange(of: visual.phase) { _, phase in
            if phase == .capturing { showExamples = false }
        }
        .font(.subheadline).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(16)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 22))
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { permission = false; handsFreeConsent = false }
        }
        .onChange(of: call.canListen) { _, allowed in
            if !allowed { permission = false; handsFreeConsent = false }
        }
        .confirmationDialog(tr("한국어 촬영 요청 한 번"), isPresented: $permission, titleVisibility: .visible) {
            Button(tr("촬영 후 확인")) { if call.canListen { visual.listen(camera: camera, sendOnce: false) } }
            Button(tr("이번 한 장 바로 보내기")) { if call.canListen { visual.listen(camera: camera, sendOnce: true) } }
            Button(tr("취소"), role: .cancel) {}
        } message: {
            Text(tr("7초 동안 iPhone에서 요청을 인식합니다. ‘안경으로 유통기한 읽어 줘’처럼 말하세요. 바로 보내기를 선택하면 명확한 요청에 한해 사진 한 장과 인식한 문장을 %@의 ChatGPT 대화로 보냅니다. 통화 음성은 계속 Dot에 전달됩니다.", dot.name))
        }
        .confirmationDialog(tr("이번 통화에서 핸즈프리 켜기"), isPresented: $handsFreeConsent, titleVisibility: .visible) {
            Button(tr("잠금 중에도 켜기")) {
                visual.startHandsFree(camera, bluetooth: bluetooth, muted: !call.canListen)
            }
            Button(tr("취소"), role: .cancel) {}
        } message: {
            let voiceNotice = tr("잠금 중에도 iPhone이 한국어 요청을 인식합니다. ‘안경으로’ 또는 ‘안경 카메라로’ 명확히 요청하면 바로, ‘이거 뭐야?’는 확인음 뒤 ‘찍어 줘’라고 답하면 사진 한 장과 처음 질문을 %@의 ChatGPT 대화에 보냅니다. 통화 음성은 계속 Dot에 전달됩니다. 음소거나 통화 종료 시 꺼집니다.", dot.name)
            Text(visual.metrics.sendWithShutter
                 ? voiceNotice + "\n\n" + tr("잠금 중에도 안경 위 버튼을 한 번 누르면 사진이 바로 전송돼요.")
                 : voiceNotice)
        }
    }

    private var handsFreeBlocker: String? {
        if !camera.registered { return tr("안경 카메라를 쓰려면 홈에서 안경을 등록하세요.") }
        if camera.glassesWorn == false || camera.glassesLinked == false {
            return tr("안경을 착용하고 Meta AI에서 연결 상태를 확인하세요.")
        }
        if camera.glassesID == nil || camera.simulated {
            return tr("등록한 안경과 Bluetooth 통화 오디오가 필요합니다.")
        }
        if !bluetooth { return tr("핸즈프리를 사용하려면 통화 오디오를 안경으로 전환하세요.") }
        if !call.canListen { return tr("음소거를 해제하면 핸즈프리를 켤 수 있어요.") }
        if camera.active { return tr("카메라 연결 중") }
        return nil
    }

    private var transferTitle: String {
        visual.phase == .posting ? tr("질문을 보내는 중") : tr("%@에게 사진을 보내는 중", dot.name)
    }

    private var handsFreeControls: some View {
        VStack(spacing: 10) {
            Label(tr("핸즈프리 켜짐 · 잠금 중에도 사용"), systemImage: "eyeglasses")
                .font(.headline)
            if visual.metrics.sendWithShutter && visual.phase == .ready && visual.armed {
                let shutter = camera.shutter.status
                let ready = visual.shutterReady
                let waiting = shutter == .off || (shutter == .ready && !ready)
                Label(waiting ? tr("안경 촬영 버튼 연결 중") : shutter.label, systemImage: "camera.fill")
                    .foregroundStyle(ready ? Color.readyText : Color.detail)
                    .font(.subheadline.weight(.medium))
                    .accessibilityIdentifier("glassesShutterState")
                if shutter == .paused || shutter == .unavailable {
                    Button(tr("촬영 버튼 다시 연결")) { visual.reconnectShutter() }
                        .buttonStyle(.bordered).accessibilityIdentifier("reconnectGlassesShutter")
                }
            }
            if camera.checkingPreview {
                ProgressView(tr("미리보기 연결 확인 중"))
            } else if let until = camera.holdUntil {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let remaining = max(0, Int((ContinuousClock.now.duration(to: until) / .seconds(1)).rounded(.up)))
                    Label(camera.preparingFirstPhoto ? tr("첫 촬영 준비 완료 · %@초", remaining) :
                            tr("카메라 연결 유지 중 · %@초", remaining), systemImage: "video.fill")
                        .monospacedDigit().foregroundStyle(Color.readyText)
                }
            } else if camera.preparingFirstPhoto {
                ProgressView(tr("첫 촬영 준비 중"))
            }
            if camera.holdUntil != nil || camera.preparingFirstPhoto {
                Button(tr("지금 카메라 닫기")) { camera.releasePreview() }
                    .buttonStyle(.bordered).accessibilityIdentifier("closeHeldCamera")
            }
            if visual.automatic != nil {
                Text(tr("리모컨 자동 시작 · 여기서 끄면 재발신에도 적용됩니다.")).font(.footnote).foregroundStyle(.secondary)
            }
            if let pending = visual.pendingQuestion {
                Label(tr("한 장 찍어 보낼까요?"), systemImage: "camera.fill")
                    .font(.headline)
                Text(verbatim: pending).privacySensitive()
                Text(tr("10초 안에 “찍어 줘”라고 말하세요.\n“취소”하거나 대답하지 않으면 찍지 않습니다."))
                Button(tr("이번 질문 취소")) { visual.dismissConfirmation() }.buttonStyle(.bordered)
            } else if visual.phase == .ready {
                if !visual.armed || !visual.metrics.sendWithShutter {
                    Label(visual.armed ? tr("한국어 요청 대기 중") : tr("다음 요청 준비 중"), systemImage: "waveform")
                        .foregroundStyle(Color.detail)
                }
                if visual.delivered != nil {
                    Label(visual.attachmentConfirmed ? tr("사진이 첨부됐어요.") : tr("메시지 접수 · 사진 첨부 미확인"),
                          systemImage: visual.attachmentConfirmed ? "checkmark.circle" : "exclamationmark.circle")
                        .font(.subheadline.weight(.medium))
                }
                DisclosureGroup(isExpanded: $showExamples) {
                    VStack(alignment: .leading, spacing: 10) {
                        command(tr("바로 전송"), example: "“\(CommandLanguage.current.primary)”")
                        command(tr("목소리로 확인"), example: tr("“이거 뭐야?” → 확인음 → “찍어 줘”"))
                        Text(tr("사진 한 장과 처음 질문을 %@에게 보냅니다.", dot.name)).privacySensitive()
                        Text(tr("대기 중 “핸즈프리 꺼 줘”로 종료"))
                    }.font(.footnote).foregroundStyle(Color.detail).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                        .onAppear { seenExamples = true }
                } label: {
                    Label(tr("음성 명령 예시"), systemImage: "waveform").frame(minHeight: 44)
                }
            } else if visual.phase == .capturing {
                ProgressView(camera.message)
                if camera.progress > 0 { ProgressView(value: camera.progress) }
            } else {
                ProgressView(transferTitle).privacySensitive()
            }
            Button(tr("핸즈프리 끄기")) { visual.stopHandsFree() }.buttonStyle(.bordered).controlSize(.large)
        }
    }

    private func command(_ title: String, example: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.footnote).foregroundStyle(.secondary)
            Text(example).font(.body.weight(.medium))
        }.multilineTextAlignment(.leading)
    }

    @ViewBuilder private var manualControls: some View {
        switch visual.phase {
        case .ready:
            if camera.registered || camera.simulated {
                actions {
                    Button { visual.capture(camera) } label: {
                        Label(tr("한 장 촬영"), systemImage: "camera.fill").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).tint(.ink).foregroundStyle(Color.paper)
                    if call.canListen {
                        Button { permission = true } label: {
                            Label(tr("말로 요청"), systemImage: "waveform").frame(maxWidth: .infinity)
                        }.buttonStyle(.bordered)
                    }
                }.controlSize(.large)
                Text(tr("촬영 후 사진과 질문을 확인하고 보내세요.")).foregroundStyle(.secondary)
            }
        case .listening:
            ProgressView(tr("한국어 요청 듣는 중"))
            Text(tr("“안경으로 유통기한 읽어 줘”"))
            Button(tr("취소")) { visual.cancel() }
        case .clarify:
            Text(visual.question).privacySensitive()
            Text(tr("안경으로 한 장 촬영할까요? 10초 후 취소됩니다."))
            actions {
                Button(tr("취소")) { visual.cancel() }.frame(minHeight: 44)
                Button(tr("촬영 후 확인")) { visual.capture(camera, prompt: visual.question) }.buttonStyle(.bordered)
            }.controlSize(.large)
        case .capturing:
            ProgressView(camera.message)
            if camera.progress > 0 { ProgressView(value: camera.progress) }
            Button(tr("촬영 취소")) { visual.cancel() }
        case .review:
            if let shot = visual.photo {
                let enlarged = enlargedShot == shot.id
                Button {
                    editing = false
                    enlargedShot = enlarged ? nil : shot.id
                } label: {
                    Image(uiImage: shot.image).resizable().scaledToFit()
                        .frame(maxHeight: enlarged ? nil : previewHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 14)).privacySensitive()
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: enlarged ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                                .font(.footnote.bold()).foregroundStyle(.white)
                                .frame(width: 32, height: 32).background(.black.opacity(0.65), in: Circle())
                                .padding(6)
                        }
                }.buttonStyle(.plain).accessibilityIdentifier("photoPreview")
                    .accessibilityLabel(enlarged ? tr("사진 축소") : tr("사진 확대"))
                Text(shot.simulated ? tr("모의 사진 · 테스트용") : tr("안경 사진 한 장 · JPEG"))
                    .foregroundStyle(.secondary)
                reviewControls(for: shot.id)
            }
        case .uploading, .posting:
            ProgressView(transferTitle).privacySensitive()
            Button(tr("전송 중단")) { visual.interruptRequest() }
        case .waiting, .delivered:
            Label(visual.receiptLabel, systemImage: "checkmark.circle").font(.headline)
            if visual.phase == .waiting {
                ProgressView(tr("새 텍스트 확인 중"))
                Button(tr("답변 확인 중단")) { visual.finishWaiting() }
            } else {
                if !visual.status.isEmpty { Text(visual.status).foregroundStyle(.secondary) }
                if let reply = visual.reply, let text = reply.text {
                    Text(reply.linked == true ? tr("사진 질문에 대한 답변") : tr("전송 후 받은 Dot 메시지 · 질문과의 관련성 미확인"))
                        .font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: text).frame(maxWidth: .infinity, alignment: .leading).privacySensitive()
                }
                Button(tr("새 사진 질문")) { visual.cancel() }.buttonStyle(.bordered)
            }
        case .failed:
            Button(tr("닫기")) { visual.cancel() }
        }
    }

    @ViewBuilder private func reviewControls(for shotID: UUID) -> some View {
        let visual = call.visual
        let question = Binding(
            get: { visual.photo?.id == shotID ? visual.question : "" },
            set: { visual.updateQuestion($0, for: shotID) }
        )
        TextField(tr("사진에 대해 질문하기"), text: question, axis: .vertical)
            .lineLimit(1...(editing && textSize.isAccessibilitySize ? 2 : 4))
            .multilineTextAlignment(.leading).focused($editing).padding(12)
            .background(Color.paper, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHint(visual.questionIssue ?? "")
            .accessibilityIdentifier("photoQuestion").privacySensitive().id(Anchor.question)
        if let issue = visual.questionIssue {
            Label(issue, systemImage: "exclamationmark.circle")
                .fixedSize(horizontal: false, vertical: true)
        }
        Text(tr("이 사진과 질문을 %@의 ChatGPT 대화에 보냅니다.", dot.name))
            .fixedSize(horizontal: false, vertical: true).privacySensitive()
        actions {
            Button { visual.discardReview(shotID) } label: {
                Text(tr("버리기")).frame(maxWidth: .infinity)
            }.buttonStyle(.bordered)
            Button { visual.sendReview(shotID) } label: {
                Text(tr("한 장 보내기")).frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent).tint(.ink).foregroundStyle(Color.paper).disabled(!visual.canSend)
        }.controlSize(.large).disabled(scenePhase != .active)
    }
}
