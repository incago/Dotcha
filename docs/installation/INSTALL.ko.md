# 내 iPhone에 Dotcha 설치하기

[English](INSTALL.md) · **한국어** · [日本語](INSTALL.ja.md) · [简体中文](INSTALL.zh-Hans.md) · [Español](INSTALL.es.md)

[← Dotcha](../../README.ko.md) · [AI 에이전트용 설치 프롬프트](#ai) · [문제 해결](#fix) · [업데이트](#update)

- **[TestFlight로 Dotcha 설치](https://testflight.apple.com/join/cP6KPUeH)** — iOS 26.5 이상인 iPhone에서 공개 초대를 여세요. 오프라인 데모와 음성 통화에는 Meta 초대가 필요 없습니다. 안경으로 Bluetooth 통화를 할 때도 마찬가지입니다.
- **[Meta 베타 신청](https://docs.google.com/forms/d/e/1FAIpQLSfWemoO_KLKE5WG-9-0KbGAySxcpRIiV8aL3QQ4lAUMMjlI5Q/viewform)** — 안경 카메라를 사용할 때만 필요합니다. 비공개 신청서에 Meta AI에서 사용하는 이메일을 입력하고, 초대 메일이 오면 수락하세요.

## Xcode로 직접 설치하는 방법

Mac의 **Xcode**로 GitHub에서 내려받은 파일을 아이폰 앱으로 만들어 설치합니다. 코딩 경험은 필요하지 않습니다. GitHub 저장소, Xcode 프로젝트, 아이폰 앱의 이름은 모두 **Dotcha**입니다.

## 1. 어디까지 해보고 싶으세요?

| 목표 | 준비물 | 여기까지 따라 하세요 |
| --- | --- | --- |
| 무료로 화면과 모의 촬영 체험 | Mac, 인터넷, Xcode와 iPhone 시뮬레이터 | 2단계 |
| 내 폰에 설치 | 위 준비물, 데이터 전송용 USB 케이블, iOS 26.5 이상 iPhone, 필요한 권한을 가진 Apple 개발팀 | 4단계 |
| 내 Dot과 통화 | 설치한 앱, 이미 ChatGPT에서 개인 Dot과 통화할 수 있는 계정 | 5단계 |
| 안경으로 사진 촬영 | 설치한 앱, 지원되는 Ray-Ban Meta 안경, Meta AI 앱. 촬영만 할 때는 ChatGPT 로그인 불필요 | 6단계 |

**시간과 비용** · 처음이라면 준비 시간으로 약 1시간을 잡아 두세요. 예상치이며 다운로드, 가입 심사, 업데이트에 따라 더 걸릴 수 있습니다. 결제 전에는 시뮬레이터부터 체험해 보세요.

- [무료 Personal Team][accounts]의 기기 설치용 서명 프로파일은 7일 후 만료됩니다. 특히 Dotcha의 두 빌드 모두 **Hotspot**과 **Access WiFi Information** 권한을 요청하는데, [Apple 지원표][caps]에서 무료 계정은 이 권한을 지원하지 않습니다. 실기기에는 해당 권한이 있는 유료 팀을 사용하세요. [Apple Developer Program][price]은 미국 기준 연 99달러입니다. 가입 전에 이미 이용 가능한 팀이 있는지, 지역별 실제 결제액이 얼마인지 확인하세요.
- Dotcha는 비공식 웹 연동으로 기존 ChatGPT 계정을 사용합니다. 별도 API 키는 필요 없고 계정의 사용 한도가 적용됩니다. 앱을 설치해도 계정에 없던 Dot 통화 권한이 새로 생기지는 않습니다. 서비스 변경으로 연결이 안 될 수도 있습니다.

## 2. 파일 받기와 무료 체험

1. iPhone에서 **설정 → 일반 → 정보 → iOS 버전**을 확인하세요. Mac의 ** → 이 Mac에 관하여**에서 macOS 버전을 보고 [Xcode 호환 표][compat]와 비교합니다. Mac App Store에서 [Xcode][xcode]를 설치합니다. 이 프로젝트는 Xcode 27.1에서도 빌드했습니다. 처음 실행하면 약관을 확인하고 iOS 지원 항목을 설치하세요. 체험하려면 **Xcode → Settings → Components**에서 iOS 26.5 이상 시뮬레이터도 설치합니다.
2. [GitHub 저장소][repo]에서 초록색 **Code → Download ZIP**을 누릅니다. 다운로드 폴더의 ZIP을 두 번 클릭하고 압축이 풀린 `Dotcha-main` 폴더를 찾기 쉬운 곳으로 옮기세요. 그 안에 `Config`와 `Dotcha.xcodeproj`가 나란히 보이면 맞습니다.
3. `Dotcha.xcodeproj`를 두 번 클릭합니다. 신뢰하는 프로젝트만 열어 주세요. Xcode가 Meta Wearables DAT 1.2.0과 WebRTC 159.0.0을 자동으로 받을 때까지 기다립니다. 직접 패키지를 추가할 필요는 없습니다.
4. 체험하려면 Xcode 상단의 실행 구성(스킴)을 **Dotcha**로, 실행 대상을 가상 iPhone으로 선택하세요. ▶ 또는 **⌘R**을 누릅니다. **카메라 연결**을 누르고 모의 페어링을 승인한 뒤 셔터를 누르세요. 색상 막대 사진이 보이면 성공입니다. Xcode의 ■로 종료합니다.

<details>
<summary>업데이트를 쉽게 하려면 Git으로 받기 (선택)</summary>

ZIP 대신 이 방법을 사용할 수 있습니다. **⌘Space**로 ‘터미널’을 검색해 여세요. 홈 폴더에 기존 Dotcha 폴더가 없을 때 아래 명령을 한 번 실행합니다.

```sh
cd ~ && git clone https://github.com/incago/Dotcha.git
```

Finder에서 **⇧⌘H**를 누른 뒤 `Dotcha` 폴더를 열고 위의 프로젝트 파일을 실행하세요.

</details>

**AI에게 설치를 맡기려면** 파일을 받은 뒤 [복사용 프롬프트](#ai)로 이동하세요. 직접 설치하려면 3단계부터 진행합니다.

## 3. 내 이름으로 앱에 서명하기

서명은 Apple이 누가 앱을 만들었고 어떤 기능을 쓸 수 있는지 확인하는 절차입니다.

1. **Xcode → Settings → Apple Accounts** 또는 **Accounts**에서 Apple 계정을 추가합니다. 가입이 필요하다면 [Apple 가입 안내][price]를 직접 확인하세요. [Apple 개발자 계정][apple]에 로그인해 **Membership details**에서 사용할 권한이 있는 팀의 [10자리 Team ID][team]를 복사합니다.
2. Finder에서 **Config** 폴더를 여세요. `Local.xcconfig`가 있으면 그대로 사용합니다. 없다면 `Local.xcconfig.example`을 선택해 **⌘D**로 복제한 뒤 복사본에서 Return을 누르고 `Local.xcconfig`로 이름을 바꾸세요. 확장자 변경을 승인하세요. **Finder → 설정 → 고급 → 모든 파일 확장자 보기**에서 끝에 `.txt`나 `.example`이 남지 않았는지 확인합니다.
3. Xcode의 **File → Open**으로 복사본을 엽니다. 아래 두 줄에서 **두 예시 값 모두** 자신의 값으로 바꾸고 **⌘S**로 저장하세요.

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
APP_BUNDLE_ID = com.youralias.dotcha7k42
```

첫 줄에는 팀 ID를 붙여 넣으세요. 둘째 줄은 앱을 구별하는 고유 주소입니다. `youralias`와 `7k42`를 자신만의 영문 별칭과 숫자 조합으로 바꾸고 공백은 넣지 마세요. 기존 설치를 업데이트할 때는 원래 두 값을 유지하세요. `dotglasses://`도 그대로 둡니다. 이 파일은 Git에서 제외되지만 작업 폴더를 통째로 압축하면 포함될 수 있으니 공유하지 마세요.

4. Xcode 왼쪽의 파란 **Dotcha** 프로젝트 아이콘을 클릭하세요. **TARGETS → Dotcha → Signing & Capabilities**에서 **Automatically manage signing**이 켜져 있고 팀과 번들 ID가 맞는지 확인합니다. 예시 값이 그대로면 파일 이름을 확인하고 프로젝트를 다시 여세요. 개인 서명 정보는 공용 프로젝트 설정에 직접 저장하지 마세요.

## 4. 아이폰에 설치하기

1. 데이터 케이블로 아이폰을 연결하고 잠금을 풉니다. 신뢰하는 Mac에서만 **신뢰**를 누르세요. Xcode 상단 실행 대상으로 실제 아이폰을 선택해 페어링을 시작합니다. 필요하면 [**Xcode → Open Developer Tool → Device Hub**][hub] 또는 **Window → Devices and Simulators**를 엽니다.
2. 아이폰의 **설정 → 개인정보 보호 및 보안 → 개발자 모드**로 이동하세요. Mac과 페어링을 시작해야 메뉴가 보일 수 있습니다. [Apple의 보안 안내][pair]를 읽고 개발자 모드를 켜세요. 재시동한 뒤 **켜기**를 확인하고 암호는 아이폰에 직접 입력하세요.
3. Xcode에서 **Dotcha**와 본인의 실제 아이폰이 선택됐는지 확인하고 **⌘R**을 누릅니다. [자동 서명][run]이 기기를 등록하고 이 앱을 실행할 수 있는 허가 파일인 프로비저닝 프로파일을 준비합니다.
4. 아이폰에 **Dotcha**와 *Your Dot just got eyes.*가 보이면 설치 성공입니다. Xcode에서 ■를 누르고 케이블을 뺀 뒤 아이폰 홈 화면에서 다시 열어 보세요. 설치 확인만 한다면 로그인이나 발신 없이 여기서 끝내도 됩니다.

| 로그인 전 | 내 Dot 연결 후 | 통화 대기 |
| :---: | :---: | :---: |
| <img src="../screenshots/sign-in.png" width="205" alt="로그인 전"> | <img src="../screenshots/home.png" width="205" alt="내 Dot 연결 후"> | <img src="../screenshots/ready.png" width="205" alt="통화 대기"> |

*시뮬레이터 예시입니다. ‘루나’ 자리에 본인의 Dot 이름이 표시됩니다.*

빌드 59부터는 홈의 톱니바퀴를 눌러 **사용 설정 → 언어**에서 앱 언어를 바꿀 수 있습니다. 선택한 언어에 맞춰 촬영 명령 예시도 바뀝니다.

## 5. 내 Dot 연결하기

**ChatGPT 로그인 열기**를 누르고 사이트 주소를 확인한 뒤 로그인합니다. `chatgpt.com`으로 돌아와 로딩이 끝나면 **내 Dot 불러오기**를 누릅니다. 키보드에 가리면 주소 옆 **완료**를 먼저 누르세요. 홈에 이름이 표시되면 **안경 리모컨**이 기본으로 켜지며 마이크 권한을 요청할 수 있습니다. **[이름]에게 전화하기**를 누르면 바로 발신합니다. 발신 없이 통화 옵션만 보려면 오른쪽 슬라이더 아이콘을 누르세요. 안경으로 들으려면 발신 전에 제어 센터에서 오디오 출력을 안경으로 바꾸세요. 빨간 버튼으로 종료합니다.

## 6. 안경 연결하기 (선택)

1. **Meta AI** 앱에서 안경을 페어링하고 Bluetooth와 Wi-Fi를 켭니다. 연결됨 표시를 확인하고 안경을 착용하세요. 처음에는 아이폰 잠금을 풀어 두세요.
2. Meta AI에 연결된 계정으로 [Wearables Developer Center][meta]에 로그인합니다. [시작 안내][dat]에 따라 개발자 가입, 약관 확인, 필요한 조직 생성이나 계정 연결을 진행하세요. 프로젝트 생성을 요청받으면 본인 조직에서 iOS를 선택하고, 해당 항목이 나오면 위의 번들 ID와 `dotglasses://`를 입력하세요. 이 앱의 [개발 모드 구성][registration]에서는 `MetaAppID`를 `0`으로, `ClientToken`을 빈 값으로 유지합니다. 배포용 인증 정보나 출시 채널은 필요 없습니다.
3. **Meta AI → 설정 → 연결한 안경 → Developer Mode**를 켭니다. 안경이 재시작되면 기다리세요. 아이폰 개발자 모드와 별개인 [안경 설정][mode]입니다. 앱 버전에 따라 메뉴 위치가 다를 수 있습니다.
4. Dotcha 홈에서 **안경 카메라 설정 · 선택**을 펼치고 **Meta AI에서 안경 등록**을 누르고 Meta AI에서 승인한 뒤 돌아옵니다. 이미 **카메라 연결**이 보이면 등록을 건너뛰세요. **미리보기 → 카메라 연결**을 선택하고 Bluetooth, 로컬 네트워크, 안경 카메라 접근을 허용합니다. Wi-Fi Aware 코드가 나오면 아이폰에만 입력하세요. **촬영 가능**이 보이면 연결 성공입니다. 개인 정보가 없는 물건으로 시험하고 통화 전에 카메라를 정지하세요.
5. 카메라만 사용할 때는 사진이 ChatGPT로 전송되지 않습니다. 통화 중 핸즈프리 명령은 사진을 바로 전송할 수 있으니 [통화·리모컨 사용법](../../README.ko.md)을 먼저 확인하세요. 리모컨을 쓰려면 앱을 백그라운드에 유지하세요. 제어 센터의 **다음 곡** 버튼으로도 발신할 수 있습니다.

<a name="fix"></a>

## 문제 해결

| 증상 | 먼저 해볼 일 |
| --- | --- |
| 아이폰이나 개발자 모드가 안 보임 | 잠금을 풀고 데이터 케이블을 확인한 뒤 Xcode에서 페어링을 시작하세요. Components에서 iOS 지원도 확인하세요. |
| `Failed to register bundle identifier` | 처음 설치할 때는 더 고유한 ID로 바꾸세요. 업데이트라면 기존 팀과 ID부터 확인하세요. |
| `No profiles` 또는 `Signing requires a development team` | 로컬 파일, 팀 가입 상태, 미승인 약관, 자동 서명을 확인하고 실제 기기를 다시 선택하세요. |
| Wi-Fi Aware 권한 오류 | 스킴을 **Dotcha-SoftAP**로 바꾸고 재실행하세요. 안경 핫스팟을 사용하며 유료 팀 권한이 필요합니다. 같은 앱을 교체하므로 원래대로 돌아가려면 **Dotcha**로 다시 설치하세요. |
| 패키지 다운로드 실패 | 인터넷 연결을 확인하고 **File → Packages**에서 패키지 버전을 다시 확인하세요. 고정 버전은 올리지 마세요. |
| 안경 개발자 모드가 없거나 등록 실패 | 계정 연결과 Meta AI·안경 업데이트를 확인하세요. 안경을 다시 연결해 설정을 확인하고 [Meta 안내][dat]를 참고하세요. |
| Dot을 못 찾거나 마이크가 안 됨 | ChatGPT 계정과 개인 워크스페이스를 확인하고 페이지 로딩 후 다시 시도하세요. 마이크는 **설정 → 앱 → Dotcha**에서 확인합니다. |

다른 오류는 Xcode에서 **⌘5**를 눌러 첫 번째 관련 오류를 확인하세요. 도움을 요청할 때는 개인 경로와 식별자, 인증 정보를 가리고 해당 오류 한 줄만 공유하세요.

<a name="update"></a>

## 업데이트

기존 폴더를 보관하세요. **ZIP**으로 받았다면 새 버전을 다른 폴더에 풀고 기존 `Config/Local.xcconfig` 파일만 새 폴더의 `Config`에 복사합니다. **Git**으로 받았다면 터미널에 `cd`와 공백 한 칸을 입력하고 프로젝트 폴더를 끌어다 놓은 뒤 Return을 누르세요. 아래 첫 명령부터 실행하세요. `## main...origin/main` 한 줄만 표시될 때만 두 번째를 실행합니다. 수정 내용이 있다면 지우지 말고 도움을 요청하세요.

```sh
git status --short --branch
```

```sh
git pull --ff-only
```

새 프로젝트를 열고 같은 팀과 번들 ID로 4단계를 반복합니다. 서명 기간이 끝난 경우에도 다시 빌드해 설치하세요. 기존 앱은 먼저 삭제하지 마세요. 버전은 **설정 → 일반 → iPhone 저장 공간 → Dotcha**에 표시되면 확인할 수 있습니다.

<a name="ai"></a>

## AI 에이전트용 설치 프롬프트

Mac에서 Codex나 Claude Code처럼 로컬 파일과 Xcode를 사용할 수 있는 신뢰하는 도구에 내려받은 폴더를 열고 아래 내용을 붙여 넣으세요. Mac 접근 권한이 없는 채팅에서는 안내만 가능합니다. 권한 요청을 읽고 비밀번호, 인증 코드, 기기 신뢰, 결제는 본인이 직접 처리하세요.

```text
내 Mac에 연결된 내 아이폰에 Dotcha를 설치해 줘. 개발 경험이 없으니 직접 해야 할 일은 한국어로 한 단계씩 설명해 줘.
docs/installation/INSTALL.ko.md 및 README.ko.md를 읽고 Xcode, iOS 지원, 서명과 실제 연결 기기를 확인해 줘. 대상 기기나 팀이 모호하면 먼저 물어봐.
기존 작업과 설치를 보존해 줘. 저장소에서는 Config/Local.xcconfig만 만들거나 수정하고, 없으면 예제에서 복사해. 기존 ID를 유지하고 처음이면 고유한 ID를 정하도록 도와줘. Git으로 받았다면 추적 제외 여부를 확인해. ZIP이라면 Git을 초기화하지 말고 .gitignore만 확인해. 개인 설정값, 인증 정보, 기기 ID, 원본 로그는 출력하거나 업로드하지 마.
로그인, 기기 신뢰, 개발자 모드 활성화는 내가 직접 할게. 결제, 가입, 인증서 폐기, 앱 삭제, 권한 구성 변경, 패키지 업데이트, 커밋, 푸시는 하지 마.
Dotcha.xcodeproj의 Dotcha 스킴을 Debug와 자동 서명으로 빌드해. Wi-Fi Aware만 문제라면 SoftAP 차이를 설명하고 전환 전에 물어봐. 막히면 첫 오류와 안전한 다음 조치를 알려줘.
서명과 번들 ID를 검증하고 지정한 아이폰에 설치한 뒤 기기에서 Dotcha 이름과 버전을 확인해 줘. 시뮬레이터 빌드와 실제 설치 결과를 구분해 줘. ChatGPT 로그인, 통화, 촬영, 전송은 내가 할게.
```

[repo]: https://github.com/incago/Dotcha
[xcode]: https://apps.apple.com/app/xcode/id497799835
[compat]: https://developer.apple.com/xcode/system-requirements/
[accounts]: https://developer.apple.com/help/account/basics/about-your-developer-account/
[caps]: https://developer.apple.com/help/account/reference/supported-capabilities-ios/
[price]: https://developer.apple.com/help/account/membership/program-enrollment/
[apple]: https://developer.apple.com/account/
[team]: https://developer.apple.com/help/glossary/team-id/
[pair]: https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device
[hub]: https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub
[run]: https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices
[meta]: https://wearables.developer.meta.com/
[dat]: https://wearables.developer.meta.com/docs/develop/
[mode]: https://github.com/meta/meta-wearables-dat-ios/blob/0b53e63aa8f2d45127d1887e8a425dd5236e3bf5/.cursor/rules/debugging.mdc#L30-L36
[registration]: https://github.com/meta/meta-wearables-dat-ios/blob/0b53e63aa8f2d45127d1887e8a425dd5236e3bf5/.cursor/rules/permissions-registration.mdc#L130-L136
