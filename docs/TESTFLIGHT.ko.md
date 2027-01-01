# Dotcha 외부 베타 테스트

## 베타 참여 방법

1. iOS 26.5 이상인 iPhone에서 [Dotcha TestFlight 공개 초대](https://testflight.apple.com/join/cP6KPUeH)를 열고 Apple 안내에 따라 TestFlight와 Dotcha를 설치하세요.
   - **로그인 없이 데모 체험 → 데모 통화 시작 → 한 장 촬영 → 예시 답변 보기**를 눌러 보세요. 빌드 56부터 안경이나 계정 없이 체험할 수 있습니다. 데모는 예시 그림과 미리 작성한 답변을 사용합니다. 마이크나 카메라를 켜지 않고 사진을 전송하지 않습니다.
2. 먼저 안경 없이 통화를 시험할 수 있습니다. **ChatGPT 로그인**을 누르고 주소가 chatgpt.com인지 확인하세요. 본인 계정으로 로그인하고 **내 Dot 불러오기**를 누르세요. 이 계정에서 개인 Dot과 음성 통화를 사용할 수 있어야 합니다.
3. 상대 이름을 확인하고 발신하세요. 마이크 권한을 허용한 뒤 대화, 음소거, 종료를 시험하세요. Dotcha는 독립 실험 앱이며 비공식 ChatGPT 웹 연동을 사용합니다.
4. 안경을 Bluetooth 통화용으로만 쓴다면 Meta 초대가 필요 없습니다. 안경 카메라를 쓰려면 [Meta 베타 비공개 신청서](https://docs.google.com/forms/d/e/1FAIpQLSfWemoO_KLKE5WG-9-0KbGAySxcpRIiV8aL3QQ4lAUMMjlI5Q/viewform)에 Meta AI에서 사용하는 이메일을 입력하세요. 초대 메일이 오면 해당 계정으로 [Meta 초대](https://wearables.meta.com/invites)를 수락하세요. Meta AI에 안경을 페어링하고 Bluetooth와 Wi-Fi를 켜세요. Meta AI의 기기 설정에서 **Release Channel**을 확인한 뒤 Dotcha에서 안경 연결을 시작하세요. Meta AI에서 승인한 뒤 Dotcha로 돌아오는지 확인하고 통화 전에 안경 카메라를 한 번 연결해 권한을 허용하세요. 개발자 모드는 꺼 둡니다.
5. 촬영은 사물이 놓인 안전한 곳에서 먼저 시험하세요. 통화 중 핸즈프리와 **안경 촬영 버튼으로 바로 전송**을 켜면 잠금 상태에서도 짧게 한 번 누를 때 사진과 설명 요청이 선택한 Dot으로 바로 전송됩니다. 다른 사람이나 개인 정보가 담긴 자료는 찍지 마세요.
6. 버튼이 일시 정지되면 초록색 안내가 돌아올 때까지 기다리세요. 돌아오지 않으면 **촬영 버튼 다시 연결**을 누르세요. 이전 입력은 다시 전송되지 않습니다. 전송이 불확실하면 재시도 전에 채팅을 확인하세요.
7. 문제가 생기면 TestFlight 피드백으로 빌드 번호, iPhone 및 안경 모델, 재현 순서와 시각을 알려 주세요. 로그인 정보, 페어링 코드, 사진, 대화 내용은 제외하세요.

## 운영자 체크리스트

- Apple 개발팀에 테스터를 팀원으로 추가할 필요가 없습니다. 외부 테스트 그룹을 만들기 전에 내부 그룹을 먼저 생성합니다. 첫 외부 배포 빌드는 TestFlight 심사를 거칩니다. [Apple 외부 테스터 안내](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/)
- 앱 등록은 [App Store Connect](https://appstoreconnect.apple.com/apps)에서 기존 번들 ID로 확인합니다. 등록 이름은 Dotcha – AI Glasses이며, 기기에 표시되는 이름은 Dotcha입니다. [앱 등록](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/)
- 안경 카메라를 사용할 때는 Apple TestFlight 참여 외에 Meta의 비공개 Beta 초대가 필요합니다. 아래 절차로 일반 계정의 안경 연결을 검증한 후 초대 범위를 늘리세요.
- 외부 배포 전에 ChatGPT 연동에 대한 서비스 이용 권한 및 심사 접근 방법을 확인하세요. 개인 계정 비밀번호나 세션을 공유하지 마세요. [Apple 심사 지침 2.1, 2.2, 5.2.2](https://developer.apple.com/app-store/review/guidelines/)
- WebRTC 등 포함 라이브러리를 고려하여 [수출 규정 질문](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/)에 답하고 개인정보 처리, 제3자 전송 고지 및 동의 절차를 확인하세요. 앱의 UserDefaults 사용 사유 선언만으로 이 절차가 완료되지는 않습니다.
- 아래 검증 단계에서 만든 `export/Upload.plist`로 업로드하세요. Xcode Organizer에서 직접 배포한다면 사용자 설정에서 심볼 업로드와 내부 전용 배포를 모두 끄세요. 업로드 후 처리 상태와 빌드 번호를 확인하세요.
- TestFlight에서 아래 소개와 테스트 항목을 입력합니다. 피드백 이메일, 심사 연락처, 필요한 심사용 접근 방법을 별도로 입력하고 외부 그룹에 빌드를 추가하세요. 심사 승인 후 외부 그룹에서 공개 링크를 만드세요. [테스트 정보 입력](https://developer.apple.com/help/app-store-connect/test-a-beta-version/provide-test-information/)

## App Store Connect 입력 초안

### Beta App Description

Dotcha is an independent experimental iPhone client for calling your personal ChatGPT Dot. Try an offline demo without signing in. Live service uses unofficial ChatGPT web interfaces and requires an account with Dot calling enabled. Compatible Ray-Ban Meta glasses are optional for voice calls. When you enable hands-free photo sending, an explicit photo request sends a still image and question to the selected Dot, even while the phone is locked.

### What to Test

Try the offline demo first. For live calls, check sign-in, Dot selection, audio routing, mute and hang-up on iPhone. If you have compatible glasses and Meta access, verify camera pairing. In a hands-free call, enable sending with the glasses button. Press once per photo, about 20 seconds apart. If interrupted, wait for the green prompt and verify that reconnecting alone sends nothing. Report the build, settings, timestamps and steps. Omit private images, chat contents, login details and pairing codes.

### Beta App Review Notes

On the home screen, tap Try demo without signing in, Start demo call, Take a photo, then Show sample answer. This simulation uses a built-in illustration and a preset answer. No login, hardware or permissions are needed for the demo.

For live calls, sign in with a ChatGPT account with personal Dot calling access, wait for chatgpt.com to load, then load the Dot and tap its call button. Microphone permission is required for calls. Voice calling on iPhone works without glasses. Camera testing requires compatible paired glasses, Meta AI and appropriate Meta access. Physical shutter sending requires an active hands-free call and a separate opt-in. The app uses unofficial ChatGPT web interfaces for calling and sending a photo with a question.

## Meta 비공개 Beta 채널

1. [Meta Wearables Developer Center](https://wearables.developer.meta.com/)에서 기존 프로젝트를 찾습니다. 이전 이름 DotGlasses도 확인하고 **Configuration**의 iOS 번들 ID와 Apple 팀 ID를 실제 서명 설정과 대조합니다. **Team → Verification**에서 조직 인증을 확인합니다. 인증이 끝나야 비공개 채널에 버전을 할당할 수 있습니다.
2. 앱이 사용할 도메인의 HTTPS 경로 `/wearables`를 정합니다. **Universal link**에는 전체 HTTPS URL을 입력합니다. `dotglasses://`는 개발자 모드에만 사용합니다. [Meta 프로젝트 설정](https://wearables.developer.meta.com/docs/develop/dat/manage-projects/) · [Meta iOS 설정](https://wearables.developer.meta.com/docs/develop/dat/build-integration-ios/)
3. 아래 명령의 `--write-aasa`로 동일한 App ID로 서명된 IPA에서 도메인 연결 파일을 준비합니다. 도메인 루트의 `/.well-known/apple-app-site-association`에서 이 파일을 HTTPS로 리디렉션 없이 JSON으로 제공해야 합니다. 기존 파일이 있다면 Dotcha의 details 항목만 병합하세요. 해당 도메인과 앱 식별자가 공개됩니다. Apple 개발자 계정에서 해당 App ID의 Associated Domains 권한과 프로비저닝 프로파일도 확인하세요. [Apple 도메인 연결 안내](https://developer.apple.com/documentation/xcode/supporting-associated-domains)
4. Meta에서 카메라 등 사용하는 기능과 앱 정보, 아이콘, 개인정보 처리방침과 이용약관을 확인합니다. **Distribute → Versions**에서 설정이 일치하는 버전을 확인하고 필요하면 **Create new version**을 선택합니다. **Ready**가 되면 **Distribute → Release channels → Beta → View → Version → Edit**에서 해당 버전을 저장합니다. 비공개 채널은 통합마다 하나가 자동 생성됩니다. 기존 테스터가 있다면 버전 변경의 영향을 먼저 확인하세요. [Meta 버전과 채널 안내](https://wearables.developer.meta.com/docs/develop/dat/set-up-release-channels/)
5. 배포할 때 **Users → Invite users**에서 테스터가 Meta AI에 쓰는 개인 Meta 계정 이메일로 초대합니다. Apple에서 쓰는 주소와 다를 수 있습니다. 첫 테스트는 개발자 권한이 없는 별도 계정으로 등록, 카메라 권한 승인, 앱 복귀, 통화와 촬영 순서로 진행합니다.

## 로컬 빌드와 검사

기본 설정은 Meta 앱 ID 0과 빈 클라이언트 토큰을 사용합니다. 이 상태에서 Apple용 서명을 검증할 수 있지만 안경은 개발자 모드가 필요합니다. Debug와 SoftAP는 테스트 채널 설정을 읽지 않습니다.

```sh
cp -n Config/TestFlight.local.xcconfig.example Config/TestFlight.local.xcconfig
git check-ignore Config/TestFlight.local.xcconfig
```

기존 Config/Local.xcconfig의 Apple 팀과 번들 ID를 유지합니다. Config/TestFlight.local.xcconfig에 Meta 프로젝트의 App ID, Client Token과 본인이 관리하는 호스트 이름을 입력하고 마지막 #include 줄의 주석을 해제합니다. 도메인은 소문자로 프로토콜이나 경로 없이 적습니다. 앱 시크릿, Apple 키나 사용자 로그인 토큰을 넣지 마세요. 두 Meta 클라이언트 값은 Release 앱에 포함됩니다.

아래 명령은 로컬 내보내기만 수행합니다. 서명 프로파일이 준비된 Mac에서 실행하세요. 이미 업로드된 빌드가 있다면 빌드 번호를 먼저 올립니다.

```sh
set -e
umask 077
python3 Scripts/verify_device_builds.py --require-meta-channel
out="$PWD/.build/testflight/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"
xcodebuild -project Dotcha.xcodeproj -scheme Dotcha -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath .build/DD \
  -archivePath "$out/Dotcha.xcarchive" archive > "$out/archive.log" 2>&1
python3 Scripts/verify_device_builds.py --archive "$out/Dotcha.xcarchive" --require-meta-channel
xcodebuild -exportArchive -archivePath "$out/Dotcha.xcarchive" -exportPath "$out/export" \
  -exportOptionsPlist Config/TestFlightExport.plist > "$out/export.log" 2>&1
python3 Scripts/verify_device_builds.py --archive "$out/Dotcha.xcarchive" \
  --ipa "$out/export/Dotcha.ipa" --require-meta-channel --write-aasa --write-upload-options
```

도메인 연결 파일은 `.build/testflight/site/.well-known/apple-app-site-association`에 생성됩니다. 도메인 설정 전 기존 서명본에서 파일만 만들 때에는 마지막 명령에 해당 아카이브와 IPA 경로를 지정하고 `--require-meta-channel`만 생략하세요. 이 검사는 서버 등록, 도메인 게시, 실기기 연동이나 심사를 보장하지 않습니다. 테스터에게는 초대만 보내세요. 아카이브, IPA, 빌드 로그와 로컬 설정은 공개 저장소에 올리지 마세요.

## TestFlight 업로드와 충돌 분석

위 검사가 통과하면 같은 셸에서 다음 명령으로 Apple에 전송할 수 있습니다. 이전 빌드의 업로드 설정은 재사용하지 마세요.

```sh
xcodebuild -exportArchive -archivePath "$out/Dotcha.xcarchive" \
  -exportOptionsPlist "$out/export/Upload.plist" -allowProvisioningUpdates
```

Meta SDK 1.2.0에 세 프레임워크의 dSYM이 빠져 있어 `Upload Symbols Failed` 경고가 발생합니다. 현재 설정은 Dotcha를 포함한 전체 심볼 업로드를 끕니다. Apple의 자동 충돌 분석이 제한되므로 `.build`를 정리하기 전에 빌드별 `.xcarchive`를 안전한 위치에 보관하세요. 검증 스크립트는 앱 실행 파일과 로컬 dSYM의 UUID가 일치하는지 확인합니다. [Apple 디버그 심볼 안내](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information)

WebRTC는 [사용 중인 버전의 릴리스](https://github.com/stasel/WebRTC/releases)에서 iOS 기기용 dSYM을 받아 `xcrun dwarfdump --uuid`로 앱에 포함된 WebRTC 실행 파일과 UUID를 대조한 뒤 아카이브의 `dSYMs/WebRTC.framework.dSYM`에 보관하세요.
