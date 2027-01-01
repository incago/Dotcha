import SwiftUI

struct LicenseView: View {
    var body: some View {
        List {
            Section {
                Text(tr("비상업적 개인 용도로 코드를 공부하고 수정하거나 직접 빌드해 사용할 수 있어요. 복사본에는 라이선스와 저작권, 출처 표시를 유지해 주세요."))
                Text(tr("상업적 이용, 무료 또는 유료 재배포, 앱 스토어 제출, 직접 만든 빌드의 TestFlight 배포에는 사전 서면 허가가 필요해요. 수정한 버전도 마찬가지예요."))
                Text(tr("다른 제품이나 서비스의 브랜드로 Dotcha 이름, 로고, 앱 아이콘, 구름 캐릭터를 쓰려면 사전 서면 허가를 받아야 해요."))
            } header: {
                Text(tr("Dotcha 개인 사용 라이선스 v1.0"))
            } footer: {
                Text(tr("공식 TestFlight 초대 링크는 공유해도 돼요. 공식 베타에는 기존 TestFlight 이용 조건이 적용돼요."))
            }
            Section {
                LicenseDocumentLink(title: tr("Dotcha 라이선스 원문"), file: "LICENSE")
                Link(destination: URL(string: "https://incago.github.io/license/?lang=\(CommandLanguage.current.rawValue)")!) {
                    Label(tr("웹에서 라이선스 안내 보기"), systemImage: "safari")
                }
                Link(destination: URL(string: "https://github.com/incago/Dotcha/issues")!) {
                    Label(tr("GitHub에서 허가 요청하기"), systemImage: "arrow.up.right.square")
                }
            } footer: {
                Text(tr("요약과 영문 원문이 다르면 원문이 우선해요. GitHub 요청은 공개되므로 개인정보는 적지 마세요."))
            }
            Section(tr("오픈 소스 라이선스")) {
                LicenseDocumentLink(title: "Dot Watch", file: "DotWatch-LICENSE.txt")
                LicenseDocumentLink(title: "WebRTC", file: "WebRTC-LICENSE.txt")
            }
        }
        .navigationTitle(tr("라이선스"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LicenseDocumentLink: View {
    let title: String
    let file: String

    var body: some View {
        NavigationLink {
            ScrollView {
                if let url = Bundle.main.url(forResource: file, withExtension: nil),
                   let text = try? String(contentsOf: url, encoding: .utf8) {
                    // Reflow hard-wrapped English prose without joining paragraphs or list items.
                    Text(verbatim: text.replacingOccurrences(of: #"(?<!\n)\n(?!\n|- )"#,
                                                             with: " ", options: .regularExpression))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                } else {
                    ContentUnavailableView(tr("라이선스 원문을 열 수 없어요"), systemImage: "doc.text")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        } label: {
            Label(title, systemImage: "doc.plaintext")
        }
        .accessibilityIdentifier("license.\(file)")
    }
}
