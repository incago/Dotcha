# Dotcha

**Your Dot just got eyes.**

**English** · [한국어](README.ko.md) · [日本語](README.ja.md) · [简体中文](README.zh-Hans.md) · [Español](README.es.md)

Call your personal ChatGPT Dot from Ray-Ban Meta glasses. During a call, you can take one photo, ask about it in the same chat, and listen for the answer through your glasses. You can also use the camera on its own or make a voice call with just an iPhone.

- **[Get Dotcha on TestFlight](https://testflight.apple.com/join/cP6KPUeH)** — Open the public invitation on an iPhone running iOS 26.5 or later. You can try the offline demo or make voice calls, including over Bluetooth, without a Meta invite.
- **[Request a Meta beta invite](https://docs.google.com/forms/d/e/1FAIpQLSfWemoO_KLKE5WG-9-0KbGAySxcpRIiV8aL3QQ4lAUMMjlI5Q/viewform)** — Only for the glasses camera. Use the private form to submit the email address linked to your Meta AI account. If you receive an invitation from Meta, accept it by email.

**[Build from source with Xcode](docs/installation/INSTALL.md)** · [AI installation prompt](docs/installation/INSTALL.md#ai) · [Troubleshooting](docs/installation/INSTALL.md#fix) · [Personal use license](LICENSE)

[Settings and call report](#language-icon-and-call-report) · [Install](#install) · [Connect the glasses](#connect-the-glasses) · [Make a call](#make-a-call) · [Ask about a photo](#ask-about-a-photo) · [Go hands-free](#go-hands-free) · [Troubleshooting](#troubleshooting)

| Home | Voice call | Photo review |
| :---: | :---: | :---: |
| [<img src="docs/screenshots/en/home.png" width="260" alt="Home with the call-ready wink and call options">](docs/screenshots/en/home.png) | [<img src="docs/screenshots/en/call.png" width="260" alt="In-call photo, mute and end-call controls">](docs/screenshots/en/call.png) | [<img src="docs/screenshots/en/review.png" width="260" alt="Review a sample photo and edit the question">](docs/screenshots/en/review.png) |

*Build 60 on the iOS Simulator with simulated glasses and sample data. TestFlight builds may differ.* [Explore the screens](https://incago.github.io/?lang=en#tour)

Tap **Call [name]** on the home screen to dial. The sliders beside it open **Call options** without dialing. **Take a photo** lets you edit the question before sending. With hands-free and **Send with glasses button** enabled, a single short press sends a photo immediately, even while locked.

<a name="language"></a>

## Language, icon and call report

| Settings | Language and voice command | Diagnostic report · Build 60 |
| :---: | :---: | :---: |
| [<img src="docs/screenshots/en/settings.png" width="260" alt="Settings with optional Home Screen icon sync">](docs/screenshots/en/settings.png) | [<img src="docs/screenshots/en/language.png" width="260" alt="Language picker with the example Check with my glasses">](docs/screenshots/en/language.png) | [<img src="docs/screenshots/en/report.png" width="260" alt="Two button presses, one photo request and one accepted message">](docs/screenshots/en/report.png) |

**Why did two presses send only one photo?** Open **Speed and battery → View diagnostic report** before your next call. In this example, Dotcha received both presses. The second arrived during upload, so the app logged **Capturing or sending** and skipped it. Follow **#1** from the request to the attachment confirmation. The button totals exclude voice commands.

In build 59 and later, open **Settings → Language** in Dotcha. Choose English, Korean, Japanese, Simplified Chinese or Spanish, or select **Follow iPhone** to use the iOS preference for Dotcha. The screen shows a sample camera command in your chosen language.

When your Dot is set up for calls, the cloud winks in the app. Turn on **Settings → Sync Home Screen icon** to see the same wink on your iPhone Home Screen. iOS shows an alert when the icon changes. Turn sync off to restore the original icon.

The app language also selects the camera commands. ChatGPT and Meta AI have their own language settings. On-device speech recognition depends on your iPhone and installed language resources. You can always use the shutter and type a question during a call.

> **Experimental integration.** Dotcha is an independent project. Dot calls and photo questions use unofficial ChatGPT web interfaces that may change or be unavailable for your account. You need access to a personal Dot with calling enabled. Dotcha uses your existing ChatGPT session and requires no separate OpenAI API key.

## Install

If you installed Dotcha through TestFlight, skip the Xcode steps below.

Build from source with Xcode. The Xcode project, default scheme and installed app are all named **Dotcha**.

| What you want to try | What you need |
| --- | --- |
| Explore the interface and mock camera | A Mac with Xcode and an iPhone simulator running iOS 26.5 or later |
| Install on a phone | An iPhone running iOS 26.5 or later and an Apple team that can sign the app’s capabilities |
| Call a Dot | The iPhone build, internet access and a ChatGPT account with Dot calling enabled |
| Take photos | The iPhone build, compatible Ray-Ban Meta glasses paired in Meta AI, Bluetooth and Wi-Fi. Standalone camera use does not require ChatGPT sign-in. |

The project uses Swift 6 and was built with Xcode 27.3. Swift Package Manager resolves [Meta Wearables DAT 1.2.0](https://github.com/meta/meta-wearables-dat-ios) and [WebRTC 159.0.0](https://github.com/stasel/WebRTC/tree/159.0.0). Allow time for both packages to download on first launch.

### 1. Get the project

```sh
git clone https://github.com/incago/Dotcha.git
cd Dotcha
open Dotcha.xcodeproj
```

**For a quick demo**, select the **Dotcha** scheme and an iPhone simulator in Xcode, then press **⌘R**. The Debug build starts with simulated glasses. Tap **Connect camera**, confirm the simulated pairing and press the shutter to see a test image. You can stop here without signing in. For mock login and call screens, use the [offline UI tests](#tests).

### 2. Set up signing for your iPhone

1. In **Xcode → Settings → Apple Accounts**, sign in with your Apple developer account. The device build was tested with a paid Apple Developer Program team.
2. From the repository root, run the following command once. It preserves an existing local configuration.

   ```sh
   cp -n Config/Local.xcconfig.example Config/Local.xcconfig
   ```

3. Open `Config/Local.xcconfig` in a text editor. Replace both example values with your Apple team ID and a unique reverse-DNS bundle identifier.

   ```xcconfig
   DEVELOPMENT_TEAM = YOUR_TEAM_ID
   APP_BUNDLE_ID = com.example.Dotcha
   ```

4. In **Dotcha → Signing & Capabilities**, check that automatic signing is enabled and the correct team and bundle ID appear. Keep the `dotglasses://` callback scheme unchanged. Keep the same team and bundle ID when updating your own build.
5. Connect and unlock your iPhone, trust the Mac if prompted, and select the phone as the run destination. Follow [Apple’s Developer Mode instructions](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) if Xcode asks. Press **⌘R** to build, install and launch.

`Config/Local.xcconfig` is ignored by Git. Keep personal signing settings there. Never commit certificates, provisioning profiles, login cookies or tokens.

### 3. Choose a connection mode

Start with **Dotcha**. It prefers [Wi-Fi Aware](https://developer.apple.com/documentation/wifiaware) for the glasses camera. If the signing profile lacks Wi-Fi Aware support, try **Dotcha-SoftAP** to test the glasses hotspot path. Both schemes use the same bundle ID, so installing one replaces the other. Re-run **Dotcha** to switch back.

## Connect the glasses

To use the glasses camera with **TestFlight**, accept your Meta beta invitation and leave glasses developer mode off. You can skip step 2.

1. Pair the glasses with the Meta AI app on your iPhone. Wear them, turn on Wi-Fi and Bluetooth, and verify that the glasses appear connected in Meta AI.
2. **Xcode builds only.** Follow the [Meta Wearables Developer Center setup](https://wearables.developer.meta.com/docs/develop/) for your account. Complete developer registration, app setup and Meta AI account linking if prompted. Enable developer mode for the glasses in Meta AI.
3. In Dotcha, expand **Set up glasses camera · Optional** and tap **Register glasses in Meta AI**. Approve the connection in Meta AI and return to Dotcha. If **Connect camera** is already visible, registration is complete.
4. Choose **Preview** next to **Connect camera**, then tap the camera button. Allow Bluetooth, local network and glasses camera access when prompted. Keep the phone unlocked for initial pairing.
5. If a Wi-Fi Aware code appears, tap **Continue** and enter the code when iOS asks. A previously paired device may skip this step.
6. When **Ready to shoot** appears, press the round shutter. Tap **Save to Photos** to keep the original. Close the preview with **×**, then tap the stop button at the lower right before starting a call.

The standalone camera keeps the latest shot in memory and does not send it to ChatGPT. For a single shot without a live preview, stop the camera and select **High resolution**. If your glasses or firmware cannot capture in this mode, return to Preview.

## Make a call

You can try this step without glasses. To hear the call through the glasses, select them as the iPhone’s Bluetooth audio output first.

1. On the home screen, tap **Sign in to ChatGPT**.
2. Check the website address and sign in with the account that owns your Dot. If your Dot does not load automatically after you return to `chatgpt.com`, tap **Load my Dot**. Tap **Done** beside the address if the keyboard covers the button.
3. Check the name on the home screen. **Glasses remote** turns on by default. Allow microphone access if asked. To view settings and history without dialing, tap the sliders beside the call button.
4. Tap **Call [name]** on the home screen to dial immediately. Wait for **In call**. Confirm the audio route before speaking. Sound can come from the iPhone until Bluetooth is ready.
5. Tap the microphone to mute or unmute. Tap the red phone button to end. Returning to the app with a remembered Dot does not place a call by itself.

<details>
<summary>See the sign-in and call screens</summary>

| Open sign-in | Ready to call |
| :---: | :---: |
| <img src="docs/screenshots/en/sign-in.png" width="240" alt="Dotcha home before signing in"> | <img src="docs/screenshots/en/ready.png" width="240" alt="Your Dot, glasses remote switch and call button"> |

</details>

## Ask about a photo

For a first test, write a random number on a piece of paper. Look at it through the glasses without saying the number aloud.

1. During a connected call, leave the call screen open and tap **Take a photo**.
2. Review the photo and type “What number is on the paper?” The checkmark finishes editing. Tap **Discard** to cancel or **Send photo** to send the JPEG and question to this Dot’s chat.
3. Listen for the answer and check the chat. **Message accepted** means the service accepted the message. **Photo verified** means the receipt also identified the uploaded file. Neither confirms that the voice session has answered.

Leaving the app before you approve a manual photo clears the review. If you see **Receipt unknown**, check the Dot chat before sending again. Interrupting a transfer cannot recall a file that already reached the service.

For a single spoken request, choose **Ask by voice**, then **Review first** or **Send this shot immediately**. Say “Check with my glasses” in English or use the equivalent command in your app language within seven seconds. This choice applies to one request.

## Go hands-free

**Quick capture** is off by default. Turn it on in **Settings → Hands-free photos** or **Speed and battery → Hands-free photos**. On a hands-free photo request, Dotcha opens the preview, requests one JPEG when the first frame arrives and normally closes the camera on receipt. Only the still photo and question go to your Dot. There is no automatic retry. Leave Quick capture off for high resolution, especially for small text. Manual photos and upload size are independent.

**Keep camera connected** appears when Quick capture is on. By default the camera opens on the first photo request. Each received photo keeps the preview streaming to your iPhone for another 60 seconds, even while locked. The next request can skip startup. Dotcha never stores the video or sends it to Dot. Streaming uses more battery. **Close camera now** ends the current preview without changing your preference. Muting, ending the call or turning off hands-free also closes it. Compare the first and reused connections separately in **Speed and battery** at the same upload size.

**Prepare for the first photo** is off by default. Enable it under **Keep camera connected** before calling. With **Auto-start hands-free** enabled, a call from the glasses opens a preview as soon as hands-free listening starts, even while locked. For calls placed in the app, enable hands-free during the call. The three tones signal microphone readiness. Look for **Camera ready** on the call screen to check the preview. An early request waits for the first frame. Without a request, the preview closes after 60 seconds of readiness. No photo is taken or sent during preparation.

**Send with glasses button** is experimental and off by default. In **Settings → Hands-free photos** or **Speed and battery → Hands-free photos**, turn it on. Start a hands-free call and wait for the top-button hint. Press the physical capture button on top of the glasses briefly once. Dotcha requests one new photo and immediately sends it to the current Dot with a request for a brief description, even while locked. There is no review step. Dotcha does not import photos from the glasses gallery.

For the first test, leave **Prepare for the first photo** off. The app can listen for the button without streaming a preview. Try enabling preparation later for faster capture. Some firmware may pause an active stream instead of forwarding the press. A pause never triggers a photo. If a ready button session pauses, Dotcha tries once to restore button listening on the same glasses. Recovery takes no photo. Wait for the green button prompt and press once again. If the prompt stays unavailable, tap **Reconnect capture button** on the call screen or use a voice command. The command log shows pauses, button readiness and presses ignored during preparation or transfer. Long presses, double presses and input during a transfer do not request photos from Dotcha.

Start with the phone unlocked. During a call, check that your registered glasses are connected for Bluetooth call audio, unmute, then tap **Enable hands-free** → **Allow while locked**. Grant speech recognition access. Wait for three short tones before locking the iPhone.

Use the exact phrases in the row for your app language. **The first command sends one photo immediately.** For a two-step request, ask the short question, wait for the confirmation tone, then say the confirmation within ten seconds. To cancel, let the request expire.

| App language | Capture and send now | Ask first | Confirm after the tone | Stop listening |
| --- | --- | --- | --- | --- |
| English | Check with my glasses | What is this? | Take a photo | Turn off hands-free |
| 한국어 | 안경으로 확인해 줘 | 이거 뭐야? | 찍어 줘 | 핸즈프리 꺼 줘 |
| 日本語 | メガネで確認して | これは何？ | 写真を撮って | ハンズフリーをオフにして |
| 简体中文 | 用眼镜看一下 | 这是什么？ | 拍照 | 关闭免提 |
| Español | Mira con mis gafas | ¿Qué es esto? | Haz una foto | Desactiva el manos libres |

The phone recognizes camera commands on-device while the call continues to transmit audio to Dot. It cannot distinguish your voice from nearby voices. Turn hands-free off or mute the call around private conversations. Unmuting does not turn hands-free back on.

### Call and redial from the glasses

1. Load your Dot, stop other media and select your connected glasses as the iPhone audio output. Allow microphone access. Listen for the standby tone. You can turn **Glasses remote** off on the home screen. Closing call options keeps standby active.
2. To change the duration, turn the remote off, tap the sliders and choose **10, 30 or 60 minutes** or **No limit**. Turn the remote back on and verify the device name. For automatic hands-free, first enable hands-free in a regular call to grant speech recognition access.
3. If you want photo commands to work as soon as a remote call connects, enable **Auto-start hands-free** → **Always allow for these glasses and Dot**. If you previously granted temporary access, confirm once after updating. Dotcha remembers this choice across wear sessions and app launches for remote calls with the same glasses, Bluetooth output and Dot conversation. Turning off auto-start or the remote, muting a remote call, turning off hands-free during that call, disconnecting Dot or revoking microphone or speech recognition access clears the setting. While disconnected, choose **Forget auto-start setting** to clear it.
4. Lock the phone. **Double-tap** the glasses to call. Double-tap again to hang up. Wait for the long–short standby tone before redialing.
5. **Triple-tap during standby** to switch between **Continuous standby** and **One call**. Continuous standby also resumes after an app-initiated call if the remote was already on.

On relaunch, Dotcha checks your saved Dot against the current ChatGPT session. A match restores your Dot without placing a call. If you turned the remote off, it stays off across restarts. **No limit** is the default. If you set a timer, Dotcha remembers it. Keep Dotcha in the background. If you allow notifications and iOS notifies the app before termination, Dotcha can remind you to reopen it. Force-quitting a suspended app can prevent that reminder.

In **Continuous standby**, taking off or folding the glasses pauses the remote when the glasses report that change. With **No limit**, it can resume hours later when the same glasses and audio output return. Timed standby keeps its original expiration. Listen for the ready tone. Reconnecting alone never places a call or takes a photo. With auto-start enabled, voice commands become available after your next remote call connects. If the app was suspended or another app was playing audio, pause playback, select the glasses and reopen Dotcha. When wear data is unavailable, Dotcha uses connection and audio changes.

The remote uses iOS media commands. **Next Track in Control Center can also place a call.** Turn the remote off before playing music or video. The camera and microphone stay off during standby. Starting a call alone does not take a photo.

| Sound | Meaning |
| --- | --- |
| [One long, one short](Dotcha/Voice/RemoteReady.wav) | Ready for a remote call |
| [Three short tones](Dotcha/Vision/HandsFreeReady.wav) | Listening for camera commands |
| [Rising and falling tone](Dotcha/Vision/ConfirmPhoto.wav) | Waiting for your confirmation |
| [One short tone](Dotcha/Vision/Capture.wav) | Capture requested |
| [Two short tones](Dotcha/Vision/Sent.wav) | Message accepted |
| [Low, long tone](Dotcha/Vision/Stopped.wav) | Hands-free stopped or an error occurred |

Dotcha provides two actions in Apple Shortcuts. **Call Dot** opens the app and calls your last selected Dot. **Auto-connect glasses** resumes unlimited standby on the same glasses in the background without placing a call.

### Restore standby without opening the app

Open **Settings → Auto-connect glasses → Set up Shortcuts automation**. Follow the illustrated steps, use the button to open Shortcuts and switch to the Automation tab.

**Remote recovery history** shows the latest shortcut run, including its time and any reason for deferral. Manual runs count too, so success doesn’t confirm that an automation was saved. The latest shortcut result stays visible even after 20 other events. Clearing history also clears this result.

1. After updating, open Dotcha once, choose **No limit** and listen for the ready tone on your glasses. Allow notifications for recovery failures.
2. In iPhone **Shortcuts → Automation → + → Bluetooth**, select your glasses and **Is Connected**. Choose **Run Immediately** or turn off **Ask Before Running**.
3. Add Dotcha’s **Auto-connect glasses** action and save.

**Upgrading an existing automation?** “Restore glasses remote” is now called “Auto-connect glasses”. If you used the removed “Prepare glasses remote” action, keep the Bluetooth trigger and replace that action with **Auto-connect glasses**. Renaming the automation alone won’t change what it runs.

Set this up once. A Bluetooth automation runs on a new connection. If the glasses stay connected while off your head, Dotcha relies on wear events from Meta. iOS may suspend delivery. Leave Dotcha in the background. If the saved Dot is locked or audio is unavailable, unlock the phone and open Dotcha. Recovery alerts are limited to one per 15 minutes. Manual off, competing audio and unworn glasses stay quiet.

**Settings → Auto-connect glasses → Remote recovery history** shows the last 20 event times, sources and outcomes. You can clear the history. It contains no account or device names. A separate fingerprint matches the previous glasses and audio output and is cleared when you turn off the remote or disconnect your Dot.

## Settings and diagnostics

- **Settings** is available from the home screen gear. **Photo upload** sets the maximum long edge for hands-free JPEGs. **Standard** uses 1,600 px for finer detail. **Economy** uses 1,280 px and lower JPEG quality. Manual questions use Standard. The original camera capture is unchanged.
- During a call, tap **···** at the top right to open **Speed and battery** for connection and voice and button diagnostics, capture, upload and message timings. A subsequent audio signal may belong to another part of the conversation. Check the answer yourself when measuring response time.
  - In build 60, open **View diagnostic report** before the next call. The button summary counts short presses received by Dotcha. Compare them with photo requests, photos received and messages accepted. A press that never reaches the app cannot be counted. The timeline keeps up to 400 events in memory and numbers each hands-free photo request. Review the snapshot before sharing. It excludes photos, audio, conversations and device names.
  - Expand a hands-free photo to see how long the app waited for the glasses camera to close after JPEG conversion. If the preview stays connected, the app skips the wait for camera shutdown and shows the remaining time on the call screen.
  - If the preview briefly returns to a starting or waiting state, Dotcha gives the same stream up to 1.2 seconds to recover within the original 60-second window. Expand the previous shot to see how long the preview stayed open and whether the next shot reused it.
  - For up to 60 seconds after connecting a call or receiving a photo message receipt, Quick capture can start checking the conversation when the glasses accept a shutter request. The app can use that lookup once for the same photo within one second. **Room check during capture** shows how much of the lookup overlapped photo preparation. Both upload and message submission check the current account and destination before writing.
  - Expand a hands-free photo to compare **File transfer** and message submission. Each shows time to response headers, body reading and validation. When available, the two indented network timings are part of the wait for headers. Time to first byte includes sending the request and waiting for the server. **JPEG savings** shows bytes saved by choosing a smaller encoding at the same resolution and quality setting.
- **Connection details** opens from the glasses icon on the home screen. Successful Wi-Fi Aware pairing does not establish which route carried a particular photo. **Unknown** means the route is unknown.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Xcode cannot sign the app | Verify the team ID, unique bundle ID and automatic signing. For a Wi-Fi Aware profile error, try the SoftAP scheme. |
| Glasses do not appear | Check pairing in Meta AI, Bluetooth access and battery. Verify your Meta invitation for TestFlight or glasses developer mode for a local build. Wear the glasses with both arms open. |
| The camera fails to connect | Allow Local Network in iPhone Settings → Apps → Dotcha. Stop the camera, select Preview and retry. |
| Login expires or no Dot appears | Use **Sign in to ChatGPT again**. Wait for the page to return to chatgpt.com, then load your Dot. Verify the account and calling access in ChatGPT. |
| **Open microphone settings** appears | Open microphone settings, allow access and return. Tap Start call when ready. The app does not redial automatically. |
| Hands-free is unavailable | Check that you have registered real glasses, connected Bluetooth call audio, enabled on-device speech recognition for the app language and unmuted the microphone. |
| The next double-tap plays other media | Stop the other app, select the glasses as audio output, check **Remote recovery** and enable the remote again if needed. |
| The connection drops during a photo question | Check the Dot chat before retrying. A file may have uploaded even if message delivery is unknown. The app does not automatically resend it. |
| Calling returns 403, 409 or 429 | Check account access for 403, an existing call for 409 and usage limits for 429. |

## Privacy and account data

Dotcha keeps sign-in state in its own WebKit store. It saves identifiers for the last selected conversation and any call that still needs server cleanup. It does not record calls to audio files. During calls, audio goes to ChatGPT. A photo question sends the JPEG and question to the selected chat.

To remove the local sign-in, selected Dot and pending call identifiers, end the call and choose **… → Disconnect**. This does not delete messages or photos already sent to ChatGPT. Keep pairing codes, private photos, conversation IDs and account information out of bug reports.

## Tests

From the repository root, run the offline JavaScript checks with a recent Node.js installation. For XCTest, substitute an available iPhone simulator name if needed.

```sh
python3 Scripts/verify_localizations.py
node --test DotchaTests/*.test.mjs
xcrun simctl list devices available
xcodebuild test -project Dotcha.xcodeproj -scheme Dotcha \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -parallel-testing-enabled NO
```

The UI tests exercise mock login, camera and call states. Use a real iPhone and glasses to verify Bluetooth audio, Wi-Fi Aware pairing and locked-screen gestures. For device signing checks without installing anything, build both configurations after resolving the packages and configuring your team.

```sh
(
  set -e
  for configuration in Debug SoftAP
  do
    xcodebuild -project Dotcha.xcodeproj -scheme Dotcha \
      -configuration "$configuration" -derivedDataPath .build/DD \
      -disableAutomaticPackageResolution -destination 'generic/platform=iOS' build
  done
  python3 Scripts/verify_device_builds.py
)
```

## Acknowledgments

The call integration draws on [Dot Watch](https://github.com/jyh1/dot-watch/tree/82e86fb45c2bcbb8acf47471c49b9cae49a8d193). The photo attachment flow was informed by [BotArk](https://github.com/qybaihe/botark/blob/bb0d6f532abedaf8362d4b4e9c1eaf165643b58c/src/main/dot/dotClient.ts#L939-L1008). The app includes the [Dot Watch](Dotcha/Voice/DotWatch-LICENSE.txt) and [WebRTC](Dotcha/Voice/WebRTC-LICENSE.txt) license notices.

## License

The [Dotcha Personal Use License](LICENSE) lets you study, modify, build and run Dotcha for your own noncommercial use. You can keep the original branding in personal builds and share the official project and beta links.

You need [prior written permission](https://github.com/incago/Dotcha/issues) to use Dotcha commercially, redistribute source or builds (even for free), submit the app to a store or TestFlight, or use the Dotcha name, logo, icon or cloud character to brand another product. These limits also cover modified versions.

GitHub viewing and forking rights, the official TestFlight beta terms and third-party licenses remain unchanged. The full English license governs.
