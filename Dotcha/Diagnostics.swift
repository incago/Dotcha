import Network
import SwiftUI

@MainActor @Observable
final class NetworkStatus {
    private var kind: Kind = .checking
    private enum Kind: String {
        case checking = "확인 중", offline = "경로 없음", wifi = "Wi-Fi", cellular = "셀룰러", other = "기타"
    }
    var label: String { kind == .wifi ? "Wi-Fi" : tr(kind.rawValue) }
    private let monitor = NWPathMonitor()
    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let kind: Kind = path.status != .satisfied ? .offline :
                path.usesInterfaceType(.wifi) ? .wifi : path.usesInterfaceType(.cellular) ? .cellular : .other
            Task { @MainActor in self?.kind = kind }
        }
        monitor.start(queue: DispatchQueue(label: "DotGlasses.path"))
    }
    deinit { monitor.cancel() }
}

struct Diagnostics: View {
    let model: CameraModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent(tr("안경"), value: model.simulated ? tr("모의 안경") : model.deviceName ?? tr("검색 중"))
                    LabeledContent(tr("등록"), value: model.registered ? tr("완료") : tr("필요"))
                    LabeledContent(tr("카메라 권한"), value: tr(model.cameraPermission.rawValue))
                }
                Section {
                    LabeledContent(tr("사용자 선택"), value: tr(model.pairing.choice.rawValue))
                    LabeledContent(tr("Aware 페어링"), value: tr(model.pairing.stage.rawValue))
                    LabeledContent(tr("사진 전송 경로"), value: model.simulated ? tr("모의 기기") : tr("미확인"))
                } header: {
                    if model.simulated {
                        Text(model.active ? tr("이번 모의 연결") : tr("최근 모의 연결"))
                    } else {
                        Text(model.active ? tr("이번 연결") : tr("최근 연결"))
                    }
                } footer: {
                    if model.pairing.choice == .hotspot {
                        Text(tr("핫스팟을 선택하면 Aware 페어링 취소를 요청합니다. 앱에서는 사진별 전송 경로를 확인할 수 없습니다."))
                            .accessibilityIdentifier("hotspotPairingHint")
                    } else {
                        Text(tr("페어링이 완료돼도 앱에서는 사진별 전송 경로를 확인할 수 없습니다."))
                    }
                }
                Section {
                    if let stage = model.lastPhotoStage {
                        LabeledContent(tr("최근 통화 촬영 단계"), value: tr(stage.rawValue))
                    }
                    LabeledContent(tr("앱 기본 설정"), value: model.policy)
                    LabeledContent(tr("Aware 지원"), value: model.supportsAware ? tr("지원") : tr("미지원"))
                    LabeledContent(tr("기본 네트워크"), value: model.network.label)
                } header: {
                    Text("iPhone")
                } footer: {
                    Text(tr("기본 네트워크는 인터넷 접속을 보장하지 않습니다."))
                }
                #if DEBUG
                Section {
                    Toggle(tr("모의 기기 사용"), isOn: Binding(get: { model.simulated }, set: { model.useDemo($0) }))
                        .tint(.green).disabled(model.active || model.registering)
                } footer: { Text(tr("연결을 중단하고 전환하세요. 최근 사진과 측정 기록이 초기화됩니다.")) }
                #endif
                Section {
                    if model.measurements.isEmpty { Text(tr("아직 촬영 기록이 없습니다.")).foregroundStyle(.secondary) }
                    else {
                        let results = model.measurements.compactMap(\.time).sorted()
                        LabeledContent(tr("성공 / 전체"), value: "\(results.count) / \(model.measurements.count)")
                        if let maximum = results.last {
                            let mid = (results[results.count / 2] + results[(results.count - 1) / 2]) / 2
                            LabeledContent(tr("중앙값 / 최장"),value: String(format: tr("%.2f초 / %.2f초"),mid,maximum))
                        }
                        ForEach(model.measurements) { item in
                            VStack(alignment:.leading,spacing:5) {
                                LabeledContent(tr(item.mode.rawValue), value:item.time.map { String(format:tr("%.2f초"),$0) } ?? tr("실패"))
                                Group {
                                    Text(item.pairing.measurementLabel)
                                    Text(tr("기본망 %@ · %@ B", item.network, item.bytes))
                                }.font(.caption).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Button(tr("측정 기록 초기화"),role:.destructive) { model.measurements.removeAll() }
                    }
                } header: { Text(model.simulated ? tr("모의 촬영 기록") : tr("촬영 요청부터 iPhone 수신까지")) }
                footer: { Text(tr("사진은 직접 저장할 때만 보관함에 추가됩니다. 앱은 최근 사진 한 장과 최대 100회 측정 결과를 메모리에만 보관합니다.")) }
            }
            .navigationTitle(tr("연결 진단"))
            .toolbar { Button(tr("완료")) { dismiss() } }
        }.tint(.ink)
    }
}
