# Install Dotcha on your iPhone

**English** · [한국어](INSTALL.ko.md) · [日本語](INSTALL.ja.md) · [简体中文](INSTALL.zh-Hans.md) · [Español](INSTALL.es.md)

[← Dotcha](../../README.md) · [AI installation prompt](#ai) · [Troubleshooting](#fix) · [Updates](#update)

- **[Get Dotcha on TestFlight](https://testflight.apple.com/join/cP6KPUeH)** — Open the public invitation on an iPhone running iOS 26.5 or later. You can try the offline demo or make voice calls, including over Bluetooth, without a Meta invite.
- **[Request a Meta beta invite](https://docs.google.com/forms/d/e/1FAIpQLSfWemoO_KLKE5WG-9-0KbGAySxcpRIiV8aL3QQ4lAUMMjlI5Q/viewform)** — Only for the glasses camera. Use the private form to submit the email address linked to your Meta AI account. If you receive an invitation from Meta, accept it by email.

## Build from source with Xcode

You’ll use **Xcode** on a Mac to turn the files on GitHub into an app for your own iPhone. No coding experience needed. The repository, Xcode project and iPhone app all use the name **Dotcha**.

## 1. Decide what you want to try

| Goal | What you need | Where to stop |
| --- | --- | --- |
| Try the interface for free | Mac, internet, Xcode with an iPhone simulator | Step 2 |
| Install on your phone | The above, a USB data cable, iPhone with iOS 26.5 or later, Apple team with the required capabilities | Step 4 |
| Call your Dot | Installed app and an account that can already call a personal Dot in ChatGPT | Step 5 |
| Use the glasses camera | Installed app, compatible Ray-Ban Meta glasses and Meta AI. No ChatGPT login needed for camera-only use | Step 6 |

**Time and cost.** Set aside about an hour for a first attempt. This is a planning estimate. Downloads, enrollment and updates can take longer. Try the simulator before spending money.

- A free [Personal Team][accounts] has seven-day signing profiles. Both Dotcha builds also request **Hotspot** and **Access WiFi Information**, which [Apple’s table][caps] excludes from the free tier. For a real phone, use an eligible paid team. The [Apple Developer Program][price] costs US$99 per year in the US. Check your local price and existing memberships first.
- Dotcha uses your existing ChatGPT session through an unofficial web interface. Account limits apply and compatibility can change. No separate API key is needed. Installing the app won’t enable Dot calls on an ineligible account.

## 2. Get the files and try the simulator

1. Check **Settings → General → About → iOS Version** on your phone. Compare your Mac’s ** → About This Mac** with [Xcode compatibility][compat]. Install [Xcode][xcode] from the Mac App Store. This project has been built with Xcode 27.1. Open it once, review the terms and install iOS support. For a demo, install an iOS 26.5 or newer simulator runtime under **Xcode → Settings → Components**.
2. On the [project page][repo], click **Code → Download ZIP**. Double-click the ZIP in Downloads. Move the extracted `Dotcha-main` folder somewhere you can find later. Open it. You should see `Config` and `Dotcha.xcodeproj` together.
3. Double-click `Dotcha.xcodeproj`. Only approve projects you trust. Let Xcode download Meta Wearables DAT 1.2.0 and WebRTC 159.0.0. You don’t need to add packages yourself.
4. For a demo, choose **Dotcha** in the toolbar’s scheme menu (the build to run), then a simulated iPhone. Click ▶ or press **⌘R**. Tap **Connect camera**, confirm mock pairing and try the shutter. A color pattern means the demo works. Click ■ in Xcode to stop.

<details>
<summary>Optional Git download for easier updates</summary>

Instead of the ZIP, open Terminal with **⌘Space**, type Terminal and press Return. Run this once if you don’t already have a Dotcha folder in your home directory.

```sh
cd ~ && git clone https://github.com/incago/Dotcha.git
```

Press **⇧⌘H** in Finder and open `Dotcha`. Continue with the project file above.

</details>

**Want help from a local AI agent?** After downloading, use the [copyable prompt](#ai) or follow steps 3–4 yourself.

## 3. Set up your own signature

Apple uses a signature to check which developer built the app and which features it can use.

1. In **Xcode → Settings → Apple Accounts** (or **Accounts**), add your Apple Account. If you need to enroll, review [Apple’s instructions][price] yourself. Sign in to your [developer account][apple] and open **Membership details**. Copy your [10-character Team ID][team]. Use a team you’re authorized to use.
2. In Finder open **Config**. If `Local.xcconfig` already exists, keep it. Otherwise select `Local.xcconfig.example`, press **⌘D**, press Return on the copy and rename it `Local.xcconfig`. Confirm the extension change. Use **Finder → Settings → Advanced → Show all filename extensions** to check for a stray `.txt` or `.example`.
3. Open the copy in Xcode via **File → Open**. Set the two lines below and save with **⌘S**. Replace **both** example values.

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
APP_BUNDLE_ID = com.youralias.dotcha7k42
```

Use your Team ID on the first line. The second is your app’s unique identifier. Replace `youralias` and `7k42` with your own letters and digits. Use no spaces. For an update, reuse both previous values. Keep `dotglasses://` unchanged. Keep this file local. It’s excluded from Git, but a ZIP of your working folder could still include it.

4. Click the blue **Dotcha** project icon in the left sidebar. Under **TARGETS**, choose **Dotcha → Signing & Capabilities**. Verify **Automatically manage signing**, the team and the bundle ID. If the example value still appears, check the file name and reopen the project. Avoid editing the shared project to store personal details.

## 4. Put Dotcha on the phone

1. Connect your unlocked iPhone by USB. Only tap **Trust** for your own trusted Mac. Choose the physical phone in Xcode’s destination menu to start pairing. If needed, open [**Xcode → Open Developer Tool → Device Hub**][hub] or **Window → Devices and Simulators**.
2. On iPhone open **Settings → Privacy & Security → Developer Mode**. This option can appear only after pairing starts. Read [Apple’s security notice][pair], enable the switch, restart and confirm **Enable** with your passcode on the phone.
3. In Xcode check **Dotcha** and your physical iPhone again. Press **⌘R**. [Automatic signing][run] can register the phone and create its provisioning profile, the permission to run this build.
4. **Success** means you see **Dotcha** and *Your Dot just got eyes.* on the phone. Stop in Xcode, unplug and reopen Dotcha from the Home Screen. You can stop here without signing in or making a call.

| Sign in | Your Dot | Ready to call |
| :---: | :---: | :---: |
| <img src="../screenshots/en/sign-in.png" width="205" alt="Sign in"> | <img src="../screenshots/en/home.png" width="205" alt="Your Dot"> | <img src="../screenshots/en/ready.png" width="205" alt="Ready to call"> |

*Simulator examples. Luna stands in for your Dot.*

In build 59 or later, use the gear on the home screen to open **Settings → Language**. The example phrase changes with the language.

## 5. Connect your Dot when you’re ready

Tap **Sign in to ChatGPT**. Check the site address before signing in. After returning to `chatgpt.com`, wait for loading to finish and tap **Load my Dot**. Tap **Done** if the keyboard covers it. Check the name on the home screen. **Glasses remote** turns on by default and may request microphone access. **Call [name]** dials immediately. Tap the sliders beside it for call options without dialing. If you’re using glasses, first select them as the audio output in Control Center. End with the red button.

## 6. Optional glasses setup

1. Pair your glasses in **Meta AI**, turn on Bluetooth and Wi-Fi, and confirm that the glasses show as connected. Wear them and keep your phone unlocked.
2. Sign in to the [Wearables Developer Center][meta] with the account linked to Meta AI. Follow the [setup prompts][dat] for developer access, terms and any requested organization or account linking. If asked to create a project, use your own organization, select iOS and use your bundle ID and `dotglasses://` wherever requested. For this [developer-mode build][registration], leave `MetaAppID` at `0` and `ClientToken` empty. No production credentials or release channel are needed for this flow.
3. In **Meta AI → Settings → your connected glasses → Developer Mode**, turn it on and wait for any restart. This [glasses setting][mode] is separate from iPhone Developer Mode. Menus vary by app version.
4. On the Dotcha home screen, expand **Set up glasses camera · Optional** and tap **Register glasses in Meta AI**, approve and return. If **Connect camera** is visible, skip registration. Choose **Preview → Connect camera**. Allow Bluetooth, local network and glasses camera access. Enter any Wi-Fi Aware code only on the phone. **Ready to shoot** confirms the connection. Try a nonprivate object and stop the camera before calling.
5. Camera-only shots stay local unless you choose to share them. A hands-free command during a call can send a photo directly. Read the [call and remote instructions](../../README.md) first. Keep the app in the background for the remote. **Next Track** in Control Center can also dial.

<a name="fix"></a>

## Troubleshooting

| What you see | Try this first |
| --- | --- |
| No phone or no Developer Mode | Unlock, try a data cable and start pairing in Xcode. Check iOS support in Components. |
| `Failed to register bundle identifier` | For a first install, pick a more distinctive ID. For an update, verify the original team and ID before changing anything. |
| `No profiles` or `Signing requires a development team` | Check the local file, team membership, pending agreements and automatic signing. Select the phone and retry. |
| Missing Wi-Fi Aware entitlement | Choose **Dotcha-SoftAP** in the scheme menu and run again. It uses the glasses hotspot, still needs paid capabilities and replaces the default build. Choose **Dotcha** to switch back. |
| Package download failed | Check internet access. In **File → Packages**, resolve package versions again. Don’t upgrade the pinned dependencies. |
| Glasses mode missing or registration fails | Check the linked account, firmware and Meta AI updates. Reconnect the glasses and check the switch again. See [Meta setup][dat]. |
| Dot not found or microphone denied | Verify the account and personal workspace in ChatGPT. Retry after the page loads. For microphone access, open **Settings → Apps → Dotcha**. |

For other errors, open **⌘5** in Xcode. Share only the first relevant error, with personal paths, IDs and credentials removed.

<a name="update"></a>

## Updates

Keep your original folder. **ZIP** users should extract a fresh copy to a different folder and copy only their own `Config/Local.xcconfig` into its `Config` folder. **Git** users can open Terminal, type `cd` followed by one space, drag the project folder in and press Return. Run the first command below. Run the second only if the first prints just `## main...origin/main`. If you have changes, keep them and ask for help.

```sh
git status --short --branch
```

```sh
git pull --ff-only
```

Reopen the updated project and repeat step 4 with the same team and ID. You can also rebuild to renew expired signing. Don’t delete the installed app first. Verify the build under **Settings → General → iPhone Storage → Dotcha** if shown.

<a name="ai"></a>

## AI installation prompt

Open the downloaded folder in a trusted coding agent on your Mac, such as Codex or Claude Code. Give it the following block. A chat without Mac access can only guide you. Review permission requests. Handle passwords, two-factor codes, trust prompts and payments yourself.

```text
Help me install Dotcha on my own connected iPhone. Explain each manual step in plain English.
Read docs/installation/INSTALL.md and README.md. Check Xcode, iOS support, signing and the physical phone. Ask if the device or team is ambiguous.
Preserve my changes and existing installation. Only create or edit Config/Local.xcconfig, using the example if missing. Keep existing IDs. For a new install help me choose a unique ID. For Git clones, check that Git ignores it. For a ZIP, check .gitignore without initializing Git. Never display or upload private values, credentials, device IDs or logs.
Let me sign in, approve pairing and enable Developer Mode myself. Do not pay, enroll, revoke certificates, remove the app, change capabilities, update dependencies, commit or push.
Build Dotcha.xcodeproj, scheme Dotcha, Debug, automatic signing. If Wi-Fi Aware alone blocks signing, explain SoftAP and ask before switching. If blocked, explain the first error and the next safe step.
Verify signing and the bundle ID, install on the intended phone and confirm Dotcha and its version from the device. Distinguish a simulator build from a real installation. Leave ChatGPT login, calls, camera and sending to me.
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
