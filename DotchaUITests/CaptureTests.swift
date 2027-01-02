import XCTest

@MainActor
final class CaptureTests: XCTestCase {
    // The original regression fixtures assert Korean copy regardless of host locale.
    private func launch(_ app: XCUIApplication, language: String = "ko", locale: String = "ko_KR") {
        app.launchArguments += ["-AppleLanguages", "(" + language + ")", "-AppleLocale", locale]
        app.launch()
    }

    private func sendToBackground(_ app: XCUIApplication) {
        XCUIDevice.shared.press(.home)
        #if targetEnvironment(simulator)
        // On the open Duo simulator, pressing Home can leave the editor in
        // the foreground. Exercise the same lifecycle by switching apps.
        if app.state == .runningForeground && !app.wait(for: .runningBackground, timeout: 2)
            && app.state == .runningForeground {
            XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()
        }
        #endif
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5) || app.state == .runningBackgroundSuspended)
    }

    func testOfflineDemoRequiresNoAccountOrGlasses() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["DOTCHA_RELAUNCH_TEST"] = UUID().uuidString
        launch(app, language: "en", locale: "en_US")
        func tap(_ id: String) {
            let button = app.buttons[id]
            XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 15), id)
            button.tap()
        }
        for id in ["offlineDemo", "demoStart", "demoMute", "demoPhoto", "demoAsk"] { tap(id) }
        XCTAssertTrue(app.staticTexts["demoAnswer"].waitForExistence(timeout: 5))
        for id in ["demoAgain", "demoEnd", "offlineDemo", "demoClose"] { tap(id) }
        XCTAssertTrue(app.buttons["dotVoice"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["callOptions"].exists)
    }

    func testOptionalCameraSetupDoesNotBlockSignIn() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["DOTCHA_RELAUNCH_TEST"] = UUID().uuidString
        app.launchArguments = ["-demo", "-previewMetaSetup", "-lightUI"]
        launch(app)
        let signIn = app.buttons["dotVoice"]
        XCTAssertTrue(signIn.wait(for: \.isHittable, toEqual: true, timeout: 25))
        XCTAssertTrue(app.staticTexts["안경 없이도 iPhone으로 통화할 수 있어요."].exists)
        snapshot(app, "OptionalCamera")
        app.buttons["glassesSetup"].firstMatch.tap()
        let link = app.descendants(matching: .any)["metaBeta"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        XCTAssertTrue(signIn.isHittable)
        snapshot(app, "MetaInvitation")
        signIn.tap()
        XCTAssertTrue(app.buttons["내 Dot 불러오기"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["통화 종료"].exists)
    }

    func testHomeScreenIconFollowsSetup() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["DOTCHA_RELAUNCH_TEST"] = UUID().uuidString
        app.launchArguments = ["-demo", "-darkUI"]
        launch(app)
        let preferences = app.buttons["preferences"]
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = system.alerts.firstMatch
        func acknowledge(_ name: String) {
            XCTAssertTrue(alert.waitForExistence(timeout: 8))
            XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Dotcha'")).firstMatch.exists)
            snapshot(app, name)
            XCTAssertEqual(alert.buttons.count, 1)
            alert.buttons.firstMatch.tap()
            XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        }
        XCTAssertTrue(preferences.waitForExistence(timeout: 15))
        // An interrupted previous run may have left the alternate icon selected.
        if alert.waitForExistence(timeout: 2) { acknowledge("RestoredIcon") }
        preferences.tap()
        let toggle = app.switches["syncCallIcon"].firstMatch
        try XCTSkipUnless(toggle.waitForExistence(timeout: 4), "Alternate icons unavailable on this device")
        if toggle.value as? String == "0" { toggle.switches.firstMatch.tap() }
        app.buttons["완료"].tap()
        app.buttons["dotVoice"].tap()
        app.buttons["내 Dot 불러오기"].tap()
        acknowledge("WinkIcon")
        XCTAssertTrue(app.buttons["callOptions"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        snapshot(app, "WinkInside")
        preferences.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.switches.firstMatch.tap()
        acknowledge("OriginalIcon")
    }

    func testInAppLanguageAndCommands() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["DOTCHA_RELAUNCH_TEST"] = UUID().uuidString
        app.launchArguments = ["-demo", "-lightUI"]
        launch(app)
        func tap(_ id: String) {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 10), id)
            button.tap()
        }
        tap("preferences")
        snapshot(app, "NewSettings")
        tap("appLanguage")
        XCTAssertTrue(app.buttons["language-system"].isSelected)
        for (id, command) in [("ja", "メガネで確認して"), ("zh-Hans", "用眼镜看一下"),
                              ("es", "Mira con mis gafas"), ("ko", "안경으로 확인해 줘"),
                              ("en", "Check with my glasses")] {
            tap("language-" + id)
            XCTAssertTrue(app.buttons["language-" + id].isSelected)
            XCTAssertEqual(app.staticTexts["commandExample"].label, command)
        }
        snapshot(app, "LanguageEnglish")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        tap("Done")
        XCTAssertEqual(app.buttons["preferences"].label, "Settings")
        app.terminate()
        app.launch()
        tap("preferences")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        tap("appLanguage")
        XCTAssertTrue(app.buttons["language-en"].isSelected)
        tap("language-system")
        XCTAssertEqual(app.staticTexts["commandExample"].label, "안경으로 확인해 줘")
        snapshot(app, "LanguageSystem")
        app.navigationBars.buttons.firstMatch.tap()
        tap("완료")
        XCTAssertEqual(app.buttons["preferences"].label, "사용 설정")
    }

    func testLocalizedDotchaHome() {
        continueAfterFailure = false
        for (language, locale, fetch, name) in [
            ("ko", "ko_KR", "내 Dot 불러오기", "루나"),
            ("en", "en_US", "Load my Dot", "Luna"),
            ("es", "es_ES", "Cargar mi Dot", "Luna"),
            ("ja", "ja_JP", "Dotを読み込む", "ルナ"),
            ("zh-Hans", "zh_CN", "加载我的 Dot", "露娜")
        ] {
            let app = XCUIApplication()
            app.launchArguments = ["-demo", "-lightUI"]
            launch(app, language: language, locale: locale)
            let button = app.buttons["dotVoice"]
            XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 25))
            XCTAssertTrue(app.staticTexts["Dotcha"].exists)
            XCTAssertTrue(app.staticTexts["Your Dot just got eyes."].isHittable)
            snapshot(app, language + "-sign-in")
            button.tap()
            XCTAssertTrue(app.buttons[fetch].waitForExistence(timeout: 10))
            app.buttons[fetch].tap()
            XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 10))
            XCTAssertTrue(button.label.contains(name))
            snapshot(app, language + "-home")
            app.buttons["callOptions"].tap()
            XCTAssertTrue(app.switches["glassesRemote"].firstMatch.waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["callFromOptions"].exists)
            XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 10))
            snapshot(app, language + "-ready")
            app.terminate()
        }
    }

    func testRemoteSwitchShowsStandbyAndOffInBothAppearances() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchEnvironment["DOTCHA_RELAUNCH_TEST"] = UUID().uuidString
            app.launchArguments = ["-demo", "-\(appearance)UI", "-standbyMinutes", "-1"]
            launch(app)
            let phone = app.buttons["dotVoice"]
            XCTAssertTrue(phone.wait(for: \.isHittable, toEqual: true, timeout: 25))
            phone.tap()
            app.buttons["내 Dot 불러오기"].tap()
            let remote = app.switches["homeRemote"].firstMatch
            XCTAssertTrue(remote.wait(for: \.isHittable, toEqual: true, timeout: 10))
            XCTAssertEqual(remote.value as? String, "1")
            XCTAssertTrue(remote.label.contains("상시 대기"))
            snapshot(app, appearance + "-on")
            remote.tap()
            XCTAssertEqual(remote.value as? String, "0")
            XCTAssertTrue(remote.label.contains("사용 안 함"))
            XCTAssertFalse(remote.label.contains("상시 대기"))
            snapshot(app, appearance + "-off")
            remote.tap()
            XCTAssertEqual(remote.value as? String, "1")
            XCTAssertTrue(remote.label.contains("상시 대기"))
            app.buttons["callOptions"].tap()
            let options = app.switches["glassesRemote"].firstMatch
            XCTAssertTrue(options.waitForExistence(timeout: 10))
            XCTAssertEqual(options.value as? String, "1")
            snapshot(app, appearance + "-options")
            app.terminate()
        }
    }

    func testRelaunchRestoresOnlySavedDotAndUnlimitedStandby() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["DOTCHA_RELAUNCH_TEST"] = UUID().uuidString
        app.launchArguments = ["-demo", "-darkUI", "-standbyMinutes", "-1"]
        launch(app)
        let phone = app.buttons["dotVoice"]
        XCTAssertTrue(phone.wait(for: \.isHittable, toEqual: true, timeout: 25))
        XCTAssertEqual(phone.label, "ChatGPT 로그인 열기")
        phone.tap()
        app.buttons["내 Dot 불러오기"].tap()
        XCTAssertTrue(app.buttons["callOptions"].waitForExistence(timeout: 10))
        app.terminate()

        app.launch()
        let remote = app.switches["homeRemote"].firstMatch
        XCTAssertTrue(remote.waitForExistence(timeout: 25))
        XCTAssertEqual(remote.value as? String, "1")
        XCTAssertTrue(remote.label.contains("상시 대기"))
        XCTAssertEqual(phone.label, "루나에게 전화하기")
        XCTAssertFalse(app.buttons["통화 종료"].exists)
        XCTAssertFalse(app.buttons["내 Dot 불러오기"].exists)
        snapshot(app, "RestoredDot")
        // The accessibility frame also includes the title. Hit the switch itself and
        // verify that the tap finished before sending the app to the background.
        remote.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let turnedOff = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '0'"), object: remote)
        wait(for: [turnedOff], timeout: 6)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(remote.waitForExistence(timeout: 10))
        XCTAssertEqual(remote.value as? String, "0")
        app.terminate()

        app.launch()
        XCTAssertTrue(remote.waitForExistence(timeout: 25))
        XCTAssertEqual(remote.value as? String, "0")
        XCTAssertEqual(phone.label, "루나에게 전화하기")
        remote.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(remote.value as? String, "1")
        app.terminate()

        app.launchArguments.append("-mockDifferentDot")
        app.launch()
        XCTAssertTrue(app.staticTexts["이전에 연결한 Dot이 없습니다. 계정을 확인하세요."].waitForExistence(timeout: 25))
        XCTAssertFalse(remote.exists)
        XCTAssertFalse(app.buttons["통화 종료"].exists)
        XCTAssertEqual(phone.label, "내 Dot 불러오기")
    }

    func testLicensesWithoutAccount() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-darkUI"]
        launch(app)
        let settings = app.buttons["preferences"]
        XCTAssertTrue(settings.wait(for: \.isHittable, toEqual: true, timeout: 20))
        settings.tap()
        XCTAssertTrue(app.navigationBars["사용 설정"].waitForExistence(timeout: 10))

        func openRow(_ id: String) {
            let button = app.buttons[id]
            for _ in 0..<7 where !button.isHittable { app.swipeUp() }
            XCTAssertTrue(button.isHittable, id)
            button.tap()
        }
        openRow("licenses")
        let licenses = app.navigationBars["라이선스"]
        XCTAssertTrue(licenses.waitForExistence(timeout: 10))
        snapshot(app, "Licenses")
        for (file, phrase) in [
            ("LICENSE", "Dotcha Personal Use License"),
            ("DotWatch-LICENSE.txt", "MIT License"),
            ("WebRTC-LICENSE.txt", "The WebRTC project authors")
        ] {
            openRow("license." + file)
            let text = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", phrase)).firstMatch
            XCTAssertTrue(text.waitForExistence(timeout: 5), file)
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(licenses.waitForExistence(timeout: 5))
        }
    }

    func testAutomationSetupShowsStepsAndShortcutsLink() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-darkUI"]
        launch(app)
        let settings = app.buttons["preferences"]
        XCTAssertTrue(settings.wait(for: \.isHittable, toEqual: true, timeout: 25))
        settings.tap()
        let setup = app.buttons["automationSetup"]
        XCTAssertTrue(setup.wait(for: \.isHittable, toEqual: true, timeout: 12))
        XCTAssertTrue(app.buttons["standbyHistory"].exists)
        snapshot(app, "AutomationSettings")
        setup.tap()
        XCTAssertTrue(app.navigationBars["단축어 자동화 설정"].waitForExistence(timeout: 10))
        let link = app.descendants(matching: .any)["openShortcuts"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        if !link.isHittable { app.swipeUp() }
        XCTAssertTrue(link.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Dotcha의 ‘안경 자동 연결’")).firstMatch.exists)
        snapshot(app, "AutomationGuide")
        XCTAssertFalse(app.buttons["통화 종료"].exists)
    }

    func testStandbyHistoryGuidesBluetoothAutomation() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-darkUI"]
        launch(app)
        let settings = app.buttons["preferences"]
        XCTAssertTrue(settings.wait(for: \.isHittable, toEqual: true, timeout: 25))
        settings.tap()
        let history = app.buttons["standbyHistory"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "‘안경 자동 연결’을 즉시 실행")).firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["통화 종료"].exists)
    }

    func testDotCallEntryWithoutLogin() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["DOTCHA_RELAUNCH_TEST"] = UUID().uuidString
        app.launchArguments = ["-demo"]
        launch(app)
        let phone = app.buttons["dotVoice"]
        XCTAssertTrue(phone.wait(for: \.isHittable, toEqual: true, timeout: 25))
        XCTAssertEqual(phone.label, "ChatGPT 로그인 열기")
        phone.tap()
        let fetch = app.buttons["내 Dot 불러오기"]
        XCTAssertTrue(fetch.wait(for: \.isHittable, toEqual: true, timeout: 20))
        XCTAssertTrue(app.staticTexts["Dotcha"].exists)
        XCTAssertFalse(app.buttons["통화 시작"].exists)
        snapshot(app, "Welcome")
        app.buttons["닫기"].tap()
        XCTAssertTrue(phone.wait(for: \.isHittable, toEqual: true, timeout: 20))
        phone.tap()
        fetch.tap()
        XCTAssertTrue(phone.waitForExistence(timeout: 10))
        XCTAssertEqual(phone.label, "루나에게 전화하기")
        XCTAssertTrue(app.staticTexts["루나"].exists)
        XCTAssertTrue(app.staticTexts["안경으로 보고, 루나에게 물어보세요."].exists)
        let remote = app.switches["homeRemote"].firstMatch
        XCTAssertTrue(remote.waitForExistence(timeout: 5))
        XCTAssertEqual(remote.value as? String, "1")
        XCTAssertFalse(app.buttons["통화 종료"].exists)
        phone.tap()
        let hangup = app.buttons["통화 종료"]
        XCTAssertTrue(hangup.wait(for: \.isHittable, toEqual: true, timeout: 10))
        hangup.tap()
        XCTAssertTrue(app.buttons["닫기"].wait(for: \.isHittable, toEqual: true, timeout: 10))
        app.buttons["닫기"].tap()
        XCTAssertTrue(phone.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertEqual(remote.value as? String, "1")
        remote.tap()
        XCTAssertEqual(remote.value as? String, "0")
        app.buttons["callOptions"].tap()
        XCTAssertTrue(app.staticTexts["루나 통화"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.switches["glassesRemote"].firstMatch.value as? String, "0")
        XCTAssertFalse(hangup.exists)
        let manual = app.buttons["callFromOptions"]
        XCTAssertEqual(manual.label, "루나에게 전화하기")
        XCTAssertFalse(manual.isEnabled)
    }

    func testReceiveAndClose() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-darkUI"]
        launch(app)
        XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Dotcha"].exists)
        snapshot(app, "DarkHome")
        app.buttons["start"].tap()
        XCTAssertTrue(app.buttons["confirmPairing"].waitForExistence(timeout: 6))
        snapshot(app, "CameraPairing")
        app.buttons["confirmPairing"].tap()
        XCTAssertTrue(app.buttons["confirmPairing"].waitForNonExistence(timeout: 6))
        XCTAssertTrue(app.buttons["shutter"].wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertEqual(app.staticTexts["cameraConnection"].label, "모의 페어링 완료")
        snapshot(app, "CameraReady")
        app.buttons["shutter"].tap()
        XCTAssertTrue(app.buttons["closeReview"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["900 × 1200"].exists)
        XCTAssertGreaterThanOrEqual(app.buttons["closeReview"].frame.height, 44 - 0.01)
        snapshot(app, "CameraReview")
        app.buttons["closeReview"].tap()
        XCTAssertTrue(app.buttons["stop"].wait(for: \.isHittable, toEqual: true, timeout: 8))
        app.buttons["stop"].tap()
        XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 5))
        app.buttons["연결 진단"].tap()
        XCTAssertTrue(app.navigationBars["연결 진단"].waitForExistence(timeout: 8))
        snapshot(app, "CameraDiagnostics")
        let row = app.staticTexts["Wi-Fi Aware 선택 · 페어링 완료"]
        // On Duo the sheet may occupy only the trailing side of the window.
        let diagnostics = app.collectionViews.firstMatch
        for _ in 0..<4 where !row.isHittable { diagnostics.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.isHittable)
        snapshot(app, "CameraHistory")
    }

    func testLargeCameraPairingAndPhotoReviewOffline() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-lightUI", "-UIPreferredContentSizeCategoryName",
                               "UICTContentSizeCategoryAccessibilityXXXL"]
        launch(app)
        let start = app.buttons["start"]
        XCTAssertTrue(start.waitForExistence(timeout: 25))
        for _ in 0..<4 where !start.isHittable { app.scrollViews.firstMatch.swipeUp(velocity: .slow) }
        XCTAssertTrue(start.isHittable)
        start.tap()
        let confirm = app.buttons["confirmPairing"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        snapshot(app, "LargeCameraPairing")
        let code = app.staticTexts["pairingCode"]
        let hint = app.staticTexts["pairingHint"]
        let cancel = app.buttons["cancelPairing"]
        let hotspot = app.buttons["안경 핫스팟 사용"]
        XCTAssertTrue(code.isHittable && cancel.isHittable && hotspot.isHittable)
        // The sheet's fractional origin can make a 44 pt control report 43.999999999999986.
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 44 - 0.01)
        XCTAssertGreaterThanOrEqual(hotspot.frame.height, 44 - 0.01)
        XCTAssertLessThanOrEqual(code.frame.maxY, hint.frame.minY)
        XCTAssertLessThanOrEqual(confirm.frame.maxY, hotspot.frame.minY)
        XCTAssertLessThanOrEqual(app.scrollViews.firstMatch.frame.maxY, confirm.frame.minY + 1)
        XCTAssertTrue(confirm.isHittable)
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 8))
        let shutter = app.buttons["shutter"]
        let stop = app.buttons["stop"]
        XCTAssertTrue(shutter.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertTrue(stop.isHittable)
        snapshot(app, "LargeCameraReady")
        let status = app.staticTexts["cameraStatus"]
        XCTAssertEqual(status.label, "촬영 가능")
        let connection = app.staticTexts["cameraConnection"]
        XCTAssertEqual(connection.label, "모의 페어링 완료")
        XCTAssertLessThanOrEqual(status.frame.maxY, connection.frame.minY)
        XCTAssertLessThanOrEqual(connection.frame.maxY, shutter.frame.minY)
        XCTAssertTrue(app.staticTexts["모의 안경"].exists)
        shutter.tap()
        let close = app.buttons["closeReview"]
        XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 10))
        let save = app.buttons["사진 보관함에 저장"]
        let size = app.staticTexts["900 × 1200"]
        snapshot(app, "LargeCameraReview")
        XCTAssertTrue(size.exists)
        XCTAssertTrue(save.isHittable)
        let bytes = app.staticTexts["photoBytes"]
        let time = app.staticTexts["photoElapsed"]
        XCTAssertLessThanOrEqual(size.frame.maxY, bytes.frame.minY + 1)
        XCTAssertLessThanOrEqual(bytes.frame.maxX, time.frame.minX)
        XCTAssertLessThanOrEqual(time.frame.maxY, save.frame.minY)
        XCTAssertEqual(size.frame.height, bytes.frame.height, accuracy: 2)
        XCTAssertLessThanOrEqual(save.frame.height, 100)
        XCTAssertGreaterThanOrEqual(close.frame.height, 44 - 0.01)
        close.tap()
        XCTAssertTrue(stop.wait(for: \.isHittable, toEqual: true, timeout: 8))
        stop.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 8))
    }

    func testCancelThenUseFullResolutionDemoOffline() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-darkUI", "-UIPreferredContentSizeCategoryName",
                               "UICTContentSizeCategoryAccessibilityL"]
        launch(app)
        let start = app.buttons["start"]
        XCTAssertTrue(start.waitForExistence(timeout: 25))
        func reveal(_ button: XCUIElement) {
            for _ in 0..<4 where !button.isHittable { app.scrollViews.firstMatch.swipeUp(velocity: .slow) }
            XCTAssertTrue(button.isHittable)
        }
        reveal(start)
        start.tap()
        let cancel = app.buttons["cancelPairing"]
        XCTAssertTrue(cancel.wait(for: \.isHittable, toEqual: true, timeout: 10))
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 8))
        XCTAssertFalse(app.buttons["shutter"].exists)
        XCTAssertFalse(app.buttons["최근 사진"].exists)
        let menu = app.buttons["captureMode"]
        reveal(menu)
        menu.tap()
        let full = app.buttons["고해상도"]
        XCTAssertTrue(full.wait(for: \.isHittable, toEqual: true, timeout: 8))
        full.tap()
        reveal(start)
        start.tap()
        let hotspot = app.buttons["안경 핫스팟 사용"]
        XCTAssertTrue(hotspot.wait(for: \.isHittable, toEqual: true, timeout: 10))
        hotspot.tap()
        XCTAssertTrue(hotspot.waitForNonExistence(timeout: 8))
        let shutter = app.buttons["shutter"]
        XCTAssertTrue(shutter.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertTrue(shutter.isEnabled)
        XCTAssertEqual(app.staticTexts["cameraConnection"].label, "모의 핫스팟 선택")
        XCTAssertFalse(app.staticTexts["Wi-Fi Aware 우선"].exists)
        let hint = app.staticTexts["미리보기 없이 모의 사진 한 장을 받습니다."]
        XCTAssertTrue(hint.isHittable)
        XCTAssertFalse(app.images["안경 미리보기"].exists)
        XCTAssertFalse(app.buttons["최근 사진"].isEnabled)
        XCTAssertLessThanOrEqual(hint.frame.maxY, app.staticTexts["cameraStatus"].frame.minY)
        snapshot(app, "CameraFull")
        app.buttons["연결 진단"].tap()
        XCTAssertTrue(app.navigationBars["연결 진단"].waitForExistence(timeout: 10))
        snapshot(app, "LargeDiagnostics")
        app.swipeUp(velocity: .slow)
        let explanation = app.staticTexts["hotspotPairingHint"]
        XCTAssertTrue(explanation.wait(for: \.isHittable, toEqual: true, timeout: 6))
        XCTAssertTrue(explanation.label.contains("페어링 취소"))
        snapshot(app, "HotspotDiagnostics")
        app.buttons["완료"].firstMatch.tap()
        XCTAssertTrue(app.buttons["stop"].wait(for: \.isHittable, toEqual: true, timeout: 8))
        app.buttons["stop"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 8))
    }
}

extension CaptureTests {
    func testQuickCaptureSharedAcrossSettingsAndCall() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-mockDialer", "-mockMetrics"]
        launch(app)
        let preferences = app.buttons["preferences"]
        XCTAssertTrue(preferences.wait(for: \.isHittable, toEqual: true, timeout: 25))
        preferences.tap()
        XCTAssertTrue(app.navigationBars["사용 설정"].waitForExistence(timeout: 12))
        let toggle = app.switches["handsFreeQuickCapture"].firstMatch
        for _ in 0..<4 where !toggle.isHittable { app.swipeUp() }
        XCTAssertTrue(toggle.isHittable)
        let initial = try XCTUnwrap(toggle.value as? String)
        // The identified form row includes the explanatory text. Tap the switch itself.
        if initial == "0" { toggle.switches.firstMatch.tap() }
        XCTAssertEqual(toggle.value as? String, "1")
        let hold = app.switches["handsFreeKeepCameraOpen"].firstMatch
        XCTAssertTrue(hold.waitForExistence(timeout: 5))
        for _ in 0..<3 where !hold.switches.firstMatch.isHittable { app.swipeUp(velocity: .slow) }
        let originalHold = try XCTUnwrap(hold.value as? String)
        if originalHold == "0" { hold.switches.firstMatch.tap() }
        XCTAssertEqual(hold.value as? String, "1")
        let prepare = app.switches["handsFreePrepareCameraOnStart"].firstMatch
        for _ in 0..<3 where !prepare.switches.firstMatch.isHittable { app.swipeUp(velocity: .slow) }
        let originalPrepare = try XCTUnwrap(prepare.value as? String)
        if originalPrepare == "0" { prepare.switches.firstMatch.tap() }
        XCTAssertEqual(prepare.value as? String, "1")
        snapshot(app, "QuickCaptureSettings")
        let shutter = app.switches["handsFreeSendWithShutter"].firstMatch
        for _ in 0..<3 where !shutter.switches.firstMatch.isHittable { app.swipeUp(velocity: .slow) }
        let initialShutter = try XCTUnwrap(shutter.value as? String)
        if initialShutter == "0" { shutter.switches.firstMatch.tap() }
        XCTAssertEqual(shutter.value as? String, "1")
        snapshot(app, "GlassesShutter")
        app.buttons["완료"].firstMatch.tap()
        let voice = app.buttons["dotVoice"]
        XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 12))
        voice.tap()
        let metrics = app.buttons["voiceMetrics"]
        XCTAssertTrue(metrics.waitForExistence(timeout: 15))
        if !metrics.isHittable { app.swipeUp() }
        metrics.tap()
        XCTAssertTrue(app.navigationBars["속도와 배터리"].waitForExistence(timeout: 12))
        XCTAssertTrue(toggle.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertEqual(hold.value as? String, "1")
        XCTAssertEqual(prepare.value as? String, "1")
        snapshot(app, "QuickCaptureMetrics")
        toggle.switches.firstMatch.tap()
        XCTAssertTrue(hold.waitForNonExistence(timeout: 5))
        XCTAssertFalse(prepare.exists)
        XCTAssertEqual(shutter.value as? String, "1")
        if initialShutter == "0" { shutter.switches.firstMatch.tap() }
        XCTAssertEqual(shutter.value as? String, initialShutter)
        toggle.switches.firstMatch.tap()
        XCTAssertTrue(hold.waitForExistence(timeout: 5))
        XCTAssertEqual(hold.value as? String, "0")
        hold.switches.firstMatch.tap()
        XCTAssertTrue(prepare.waitForExistence(timeout: 5))
        XCTAssertEqual(prepare.value as? String, "0")
        if initial == "0" { toggle.switches.firstMatch.tap() }
        else if originalHold == "0" { hold.switches.firstMatch.tap() }
        else if originalPrepare == "1" { prepare.switches.firstMatch.tap() }
    }

    func testDiagnosticReportPreview() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-mockDialer", "-mockCallHistory", "-mockDiagnostics", "-darkUI"]
        app.launchEnvironment["DOTCHA_RELAUNCH_TEST"] = UUID().uuidString
        launch(app)
        for id in ["dotVoice", "voiceMetrics", "diagnosticReport"] {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 15), id)
            if !button.isHittable { app.swipeUp() }
            button.tap()
        }
        let preview = app.staticTexts["diagnosticPreview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        XCTAssertTrue(preview.label.contains("짧은 누름 수신 2회 · 촬영 요청 1건"))
        XCTAssertTrue(preview.label.contains("사진 수신 1건 · 메시지 접수 1건"))
        XCTAssertTrue(app.buttons["shareDiagnosticReport"].isHittable)
        snapshot(app, "DiagnosticPreview")
    }

    func testDashboardSettingsAndMetricsWithoutAccount() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-mockDialer", "-mockMetrics", "-lightUI"]
        launch(app)
        let settings = app.buttons["preferences"]
        XCTAssertTrue(settings.wait(for: \.isHittable, toEqual: true, timeout: 30))
        XCTAssertTrue(app.staticTexts["Dotcha"].exists)
        snapshot(app, "Home")
        XCTAssertTrue(app.buttons["captureMode"].exists)
        settings.tap()
        XCTAssertTrue(app.navigationBars["사용 설정"].waitForExistence(timeout: 15))
        snapshot(app, "Preferences")
        app.buttons["완료"].firstMatch.tap()
        let voice = app.buttons["dotVoice"]
        XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 12))
        voice.tap()
        let metrics = app.buttons["voiceMetrics"]
        XCTAssertTrue(metrics.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["통화 시작"].isEnabled)
        snapshot(app, "Call")
        if !metrics.isHittable { app.swipeUp() }
        metrics.tap()
        XCTAssertTrue(app.navigationBars["속도와 배터리"].waitForExistence(timeout: 15))
        snapshot(app, "Metrics")
        // UIKit exposes each segment as a separate tap target.
        let sizes = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "px"))
        XCTAssertEqual(sizes.count, 2)
        XCTAssertTrue(sizes.element(boundBy: 0).isHittable && sizes.element(boundBy: 1).isHittable)
        let summary = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "12.60초 / 16.90초")
        ).firstMatch
        XCTAssertTrue(summary.exists)
        app.buttons["완료"].firstMatch.tap()
        XCTAssertTrue(app.buttons["닫기"].wait(for: \.isHittable, toEqual: true, timeout: 12))
        app.buttons["닫기"].tap()
        XCTAssertTrue(voice.waitForExistence(timeout: 10))
    }

    private func snapshot(_ app: XCUIApplication, _ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}

extension CaptureTests {
    func testAccessibleStandbySelectionAcrossSettingsAndDialer() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-mockDialer", "-darkUI",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        launch(app)
        let settings = app.buttons["preferences"]
        XCTAssertTrue(settings.wait(for: \.isHittable, toEqual: true, timeout: 25))
        settings.tap()
        let options = [10, 30, 60, -1].map { app.buttons["standbyMinutes\($0)"] }
        XCTAssertTrue(options.last!.wait(for: \.isHittable, toEqual: true, timeout: 12))
        let original = try XCTUnwrap(options.firstIndex(where: { $0.isSelected }))
        let next = (original + 1) % options.count
        options[next].tap()
        XCTAssertTrue(options[next].wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertEqual(options.filter(\.isSelected).count, 1)
        snapshot(app, "LargeStandbySettings")
        app.buttons["완료"].firstMatch.tap()
        let voice = app.buttons["dotVoice"]
        XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 10))
        voice.tap()
        let start = app.buttons["통화 시작"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertTrue(options[next].wait(for: \.isSelected, toEqual: true, timeout: 6))
        for _ in 0..<3 where !options.last!.isHittable { app.scrollViews.firstMatch.swipeUp(velocity: .slow) }
        for (index, option) in options.enumerated() {
            XCTAssertGreaterThanOrEqual(option.frame.height, 44)
            XCTAssertGreaterThan(option.frame.width, app.frame.width * 0.6)
            if index > 0 { XCTAssertGreaterThanOrEqual(option.frame.minY, options[index - 1].frame.maxY) }
        }
        XCTAssertTrue(options.last!.isHittable)
        XCTAssertLessThanOrEqual(options.last!.frame.maxY, start.frame.minY)
        snapshot(app, "LargeStandby")
        for _ in 0..<3 where !options[original].isHittable { app.scrollViews.firstMatch.swipeDown(velocity: .slow) }
        options[original].tap()
        XCTAssertTrue(options[original].wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertEqual(options.filter(\.isSelected).count, 1)
        XCTAssertFalse(start.isEnabled)
    }

    func testLargeTextHomeAndTimingDetails() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-mockDialer", "-mockMetrics", "-darkUI",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        launch(app)
        let voice = app.buttons["dotVoice"]
        XCTAssertTrue(voice.waitForExistence(timeout: 25))
        snapshot(app, "LargeHome")
        XCTAssertTrue(voice.isHittable)
        XCTAssertLessThanOrEqual(voice.frame.maxY, app.frame.maxY - 12)
        XCTAssertTrue(app.scrollViews.firstMatch.frame.maxY <= voice.frame.minY + 1)
        voice.tap()
        let metrics = app.buttons["voiceMetrics"]
        XCTAssertTrue(metrics.waitForExistence(timeout: 20))
        for _ in 0..<4 where !metrics.isHittable { app.swipeUp() }
        XCTAssertTrue(metrics.isHittable)
        metrics.tap()
        XCTAssertTrue(app.navigationBars["속도와 배터리"].waitForExistence(timeout: 15))
        let disclosure = app.buttons["photoTiming"].firstMatch
        for _ in 0..<4 where !disclosure.isHittable { app.swipeUp() }
        XCTAssertTrue(disclosure.isHittable)
        disclosure.tap()
        let camera = app.staticTexts["셔터 → 사진 데이터 수신"].firstMatch
        for _ in 0..<3 where !camera.exists { app.swipeUp() }
        XCTAssertTrue(camera.exists)
        snapshot(app, "LargeTiming")
        let top = app.navigationBars["속도와 배터리"].frame.maxY
        let bottom = app.frame.maxY - 34
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.47))
        for label in ["JPEG 최적화로 절약", "파일 전송", "전송 시작 → 첫 응답", "응답 해석·확인", "메시지 등록"] {
            let detail = app.staticTexts[label].firstMatch
            for _ in 0..<8 {
                if detail.exists && detail.frame.maxY <= bottom { break }
                from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.25)
            }
            XCTAssertTrue(detail.exists, label)
            XCTAssertGreaterThanOrEqual(detail.frame.minY, top, label)
            XCTAssertLessThanOrEqual(detail.frame.maxY, bottom, label)
            XCTAssertLessThanOrEqual(detail.frame.maxX, app.frame.maxX)
        }
        snapshot(app, "LargeTransferTiming")
    }

    func testLargeCallAndBatteryHistoryOffline() {
        checkCallHistory(large: true)
    }

    func testCallAndBatteryHistoryOffline() {
        checkCallHistory(large: false)
    }

    func testRemoteCallRevealsControlsOverMetricsOffline() {
        checkRemoteCall(from: "속도와 배터리", large: false)
    }

    func testRemoteCallRevealsControlsOverHistoryOffline() {
        checkRemoteCall(from: "최근 통화", large: true)
    }

    func testRemoteCallRevealsControlsOverSettingsOffline() {
        checkRemoteCall(from: "사용 설정", large: false)
    }

    func testRecoveryRevealsCallOverMetricsOffline() {
        checkInterruption(routeChanged: false)
    }

    func testRouteChangeRevealsReasonOverMetricsOffline() {
        checkInterruption(routeChanged: true)
    }

    func testRecoveryDuringPhotoReviewOverMetricsOffline() {
        checkInterruption(routeChanged: false, reviewing: true)
    }

    private func checkInterruption(routeChanged: Bool, reviewing: Bool = false) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-mockDialer", "-mockCallLoss"]
        if routeChanged { app.launchArguments.append("-mockRouteChange") }
        if reviewing { app.launchArguments.append("-previewPhotoQuestion") }
        if routeChanged || reviewing {
            app.launchArguments += ["-darkUI", "-UIPreferredContentSizeCategoryName",
                                    "UICTContentSizeCategoryAccessibilityXXXL"]
        } else { app.launchArguments += ["-lightUI"] }
        launch(app)
        let voice = app.buttons["dotVoice"]
        XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 25))
        voice.tap()
        let end = app.buttons["통화 종료"]
        XCTAssertTrue(end.wait(for: \.isHittable, toEqual: true, timeout: 12))
        if reviewing { XCTAssertTrue(app.buttons["한 장 보내기"].waitForExistence(timeout: 12)) }
        let metrics = app.buttons["voiceMetrics"]
        for _ in 0..<10 {
            if metrics.exists && metrics.isHittable { break }
            app.scrollViews.firstMatch.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(metrics.isHittable)
        metrics.tap()
        let sheet = app.navigationBars["속도와 배터리"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 8))
        app.buttons["mockCallLoss"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "측정 화면이 연결 상태를 가립니다.")
        let avatar = app.descendants(matching: .any).matching(identifier: "callAvatar").firstMatch
        if routeChanged {
            let dial = app.buttons["통화 시작"]
            XCTAssertTrue(dial.wait(for: \.isHittable, toEqual: true, timeout: 8))
            XCTAssertFalse(dial.isEnabled)
            XCTAssertFalse(avatar.exists)
            let reason = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Bluetooth 연결이 바뀌어")).firstMatch
            snapshot(app, "LargeRouteChange")
            XCTAssertTrue(reason.isHittable)
            XCTAssertGreaterThanOrEqual(reason.frame.minY, app.scrollViews.firstMatch.frame.minY - 1)
            XCTAssertLessThanOrEqual(reason.frame.maxY, dial.frame.minY)
        } else {
            XCTAssertTrue(avatar.wait(for: \.isHittable, toEqual: true, timeout: 8))
            XCTAssertTrue(avatar.label.contains("다시 연결 중"))
            XCTAssertTrue(end.isHittable)
            XCTAssertFalse(app.buttons["한 장 촬영"].exists)
            snapshot(app, reviewing ? "ReviewRecovering" : "CallRecovering")
            let pause = app.staticTexts["마이크와 촬영을 잠시 멈췄어요."]
            XCTAssertTrue(pause.isHittable)
            XCTAssertLessThanOrEqual(pause.frame.maxY, end.frame.minY)
            if reviewing {
                let notice = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "사진과 질문은 보내지 않았어요")).firstMatch
                XCTAssertTrue(notice.isHittable)
                XCTAssertGreaterThanOrEqual(notice.frame.minY, app.scrollViews.firstMatch.frame.minY - 1)
                XCTAssertLessThanOrEqual(notice.frame.maxY, end.frame.minY)
                XCTAssertFalse(app.buttons["한 장 보내기"].exists)
            } else {
                XCTAssertTrue(app.staticTexts["연결 후에도 음소거가 유지돼요."].isHittable)
            }
            end.tap()
            XCTAssertTrue(app.buttons["통화 시작"].waitForExistence(timeout: 8))
        }
    }

    private func checkRemoteCall(from title: String, large: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-mockDialer", "-mockRemoteStart", "-mockCallHistory",
                               large ? "-darkUI" : "-lightUI"]
        if large {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        launch(app)
        let voice = app.buttons["dotVoice"]
        XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 25))
        voice.tap()
        let dial = app.buttons["통화 시작"]
        XCTAssertTrue(dial.waitForExistence(timeout: 15))
        XCTAssertFalse(dial.isEnabled)
        func reveal(_ button: XCUIElement) {
            for _ in 0..<8 {
                if button.exists && button.isHittable { break }
                app.swipeUp(velocity: .slow)
            }
            XCTAssertTrue(button.isHittable)
            button.tap()
        }
        if title == "사용 설정" {
            app.buttons["계정 설정"].tap()
            app.buttons["사용 설정"].firstMatch.tap()
        } else {
            reveal(app.buttons[title == "최근 통화" ? "callHistory" : "voiceMetrics"].firstMatch)
        }
        let sheet = app.navigationBars[title]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        app.buttons["mockRemoteStart"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "발신 후 \(title) 화면이 통화를 가립니다.")
        let avatar = app.descendants(matching: .any).matching(identifier: "callAvatar").firstMatch
        XCTAssertTrue(avatar.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertTrue(avatar.label.contains("마이크 꺼짐"))
        XCTAssertFalse(app.buttons["계정 설정"].exists)
        let end = app.buttons["통화 종료"]
        XCTAssertTrue(end.isHittable)
        XCTAssertTrue(app.buttons["음소거 해제"].isHittable)
        XCTAssertLessThanOrEqual(avatar.frame.maxY, end.frame.minY)
        snapshot(app, large ? "LargeRemoteCall" : "RemoteCall")
        XCTAssertTrue(app.staticTexts["모의 안경"].firstMatch.isHittable)
        if title == "속도와 배터리" {
            // A sheet opened intentionally during this call must remain usable.
            reveal(app.buttons["voiceMetrics"])
            XCTAssertTrue(sheet.waitForExistence(timeout: 8))
            app.buttons["완료"].firstMatch.tap()
            XCTAssertTrue(end.wait(for: \.isHittable, toEqual: true, timeout: 8))
        }
        end.tap()
        XCTAssertTrue(dial.waitForExistence(timeout: 8))
        XCTAssertFalse(avatar.exists)
        XCTAssertTrue(app.buttons["계정 설정"].isHittable)
    }

    private func checkCallHistory(large: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-mockDialer", "-mockCallHistory", large ? "-darkUI" : "-lightUI"]
        if large {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        let prefix = large ? "Large" : "Regular"
        launch(app)
        func textContaining(_ text: String) -> XCUIElement {
            app.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text)
            ).firstMatch
        }
        func reveal(_ element: XCUIElement) {
            for _ in 0..<10 {
                if element.exists && element.isHittable { break }
                app.swipeUp(velocity: .slow)
            }
            XCTAssertTrue(element.isHittable)
        }
        let voice = app.buttons["dotVoice"]
        XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 25))
        voice.tap()
        let history = app.descendants(matching: .any).matching(identifier: "callHistory").firstMatch
        XCTAssertTrue(app.buttons["통화 시작"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["통화 시작"].isEnabled)
        reveal(history)
        history.tap()
        XCTAssertTrue(app.navigationBars["최근 통화"].waitForExistence(timeout: 8))
        XCTAssertTrue(textContaining("배경 발신").wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(textContaining("배경 전환").exists)
        snapshot(app, prefix + "CallHistory")
        if !large {
            let clear = app.buttons.matching(NSPredicate(format: "label == %@", "최근 통화 지우기")).firstMatch
            reveal(clear)
            clear.tap()
            let cancel = app.buttons["취소"].firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 5))
            cancel.tap()
            XCTAssertTrue(textContaining("배경 발신").exists)
        }
        app.buttons["완료"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["최근 통화"].waitForNonExistence(timeout: 8))
        let metrics = app.buttons["voiceMetrics"]
        for _ in 0..<6 where !metrics.isHittable { app.scrollViews.firstMatch.swipeDown(velocity: .slow) }
        XCTAssertTrue(metrics.isHittable)
        metrics.tap()
        XCTAssertTrue(app.navigationBars["속도와 배터리"].waitForExistence(timeout: 12))
        let timing = app.descendants(matching: .any).matching(identifier: "callTiming").firstMatch
        reveal(timing)
        XCTAssertTrue(timing.label.contains("12.48초"))
        XCTAssertTrue(timing.label.contains("배경 발신"))
        snapshot(app, prefix + "CallTimings")
        reveal(app.staticTexts["핸즈프리 통화"].firstMatch)
        snapshot(app, prefix + "Battery")
        reveal(textContaining("13퍼센트포인트 감소"))
        reveal(textContaining("충전 감지"))
        reveal(textContaining("충전 미확인"))
        snapshot(app, prefix + "Charging")
        if !large {
            app.buttons["완료"].firstMatch.tap()
            XCTAssertTrue(history.wait(for: \.isHittable, toEqual: true, timeout: 8))
            history.tap()
            let clear = app.buttons["최근 통화 지우기"]
            XCTAssertTrue(clear.wait(for: \.isHittable, toEqual: true, timeout: 8))
            clear.tap()
            app.alerts.buttons["통화 기록 지우기"].tap()
            XCTAssertTrue(app.navigationBars["최근 통화"].waitForNonExistence(timeout: 8))
            XCTAssertTrue(history.waitForNonExistence(timeout: 5))
            metrics.tap()
            XCTAssertTrue(app.navigationBars["속도와 배터리"].waitForExistence(timeout: 8))
            reveal(app.staticTexts["핸즈프리 통화"].firstMatch)
            XCTAssertFalse(timing.exists)
        }
    }

    func testLargePhotoSizeAndSummaryOffline() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-mockDialer", "-mockMetrics", "-lightUI",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        launch(app)
        let settings = app.buttons["preferences"]
        XCTAssertTrue(settings.wait(for: \.isHittable, toEqual: true, timeout: 25))
        settings.tap()
        let options = [1600, 1280].map { app.buttons["photoSize\($0)"] }
        func reveal(_ element: XCUIElement) {
            for _ in 0..<7 where !element.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(element.isHittable)
        }
        XCTAssertTrue(app.navigationBars["사용 설정"].waitForExistence(timeout: 12))
        reveal(options[1])
        let original = try XCTUnwrap(options.firstIndex(where: { $0.isSelected }))
        let other = 1 - original
        options[other].tap()
        XCTAssertTrue(options[other].wait(for: \.isSelected, toEqual: true, timeout: 6))
        snapshot(app, "LargePhotoSettings")
        app.buttons["완료"].firstMatch.tap()
        let voice = app.buttons["dotVoice"]
        XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 25))
        voice.tap()
        let metrics = app.buttons["voiceMetrics"]
        XCTAssertTrue(metrics.waitForExistence(timeout: 15))
        for _ in 0..<5 where !metrics.isHittable { app.swipeUp() }
        XCTAssertTrue(metrics.isHittable)
        metrics.tap()
        XCTAssertTrue(app.navigationBars["속도와 배터리"].waitForExistence(timeout: 12))
        XCTAssertTrue(options[other].wait(for: \.isSelected, toEqual: true, timeout: 8))
        XCTAssertEqual(options.filter(\.isSelected).count, 1)
        XCTAssertTrue(options.allSatisfy { $0.isHittable && $0.frame.height >= 44 && $0.frame.width > app.frame.width * 0.6 })
        XCTAssertEqual(options[0].frame.height, options[1].frame.height, accuracy: 1)
        XCTAssertLessThanOrEqual(options[0].frame.maxY, options[1].frame.minY)
        snapshot(app, "LargePhotoSize")
        options[original].tap()
        XCTAssertTrue(options[original].wait(for: \.isSelected, toEqual: true, timeout: 6))
        XCTAssertFalse(options[other].isSelected)
        let standard = app.descendants(matching: .any).matching(identifier: "photoSummary1600").firstMatch
        let compact = app.descendants(matching: .any).matching(identifier: "photoSummary1280").firstMatch
        reveal(standard)
        XCTAssertTrue(standard.label.contains("기본"))
        XCTAssertTrue(standard.label.contains("2 / 2"))
        let longest = app.staticTexts["16.90초"].firstMatch
        reveal(longest)
        let median = app.staticTexts["12.60초"].firstMatch
        XCTAssertTrue(median.exists)
        XCTAssertLessThanOrEqual(median.frame.maxY, longest.frame.minY)
        snapshot(app, "LargeSummary")
        reveal(compact)
        XCTAssertTrue(compact.label.contains("절약"))
        XCTAssertTrue(compact.label.contains("1 / 2"))
        let times = app.staticTexts.matching(identifier: "14.80초")
        reveal(times.firstMatch)
        XCTAssertGreaterThanOrEqual(times.count, 2)
        snapshot(app, "CompactSummary")
    }
}

extension CaptureTests {
    func testMicrophoneSettingsAtLargeTextOffline() {
        checkAccessRecovery(expired: false, large: true)
    }

    func testExpiredLoginAtLargeTextOffline() {
        checkAccessRecovery(expired: true, large: true)
    }

    func testMicrophoneSettingsOffline() {
        checkAccessRecovery(expired: false, large: false)
    }

    func testExpiredLoginOffline() {
        checkAccessRecovery(expired: true, large: false)
    }

    private func checkAccessRecovery(expired: Bool, large: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-previewLogin", expired ? "-mockExpired" : "-mockDenied",
                               expired == large ? "-darkUI" : "-lightUI"]
        if large {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        launch(app)
        let voice = app.buttons["dotVoice"]
        XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 25))
        voice.tap()
        let action = app.buttons[expired ? "ChatGPT 다시 로그인" : "마이크 설정 열기"].firstMatch
        XCTAssertTrue(action.waitForExistence(timeout: 15))
        snapshot(app, (large ? "Large" : "") + (expired ? "ExpiredLogin" : "MicrophoneDenied"))
        XCTAssertTrue(action.isHittable)
        XCTAssertFalse(app.buttons["통화 시작"].exists)
        XCTAssertGreaterThanOrEqual(action.frame.height, 44)
        XCTAssertGreaterThan(action.frame.midY, app.frame.height * 0.75)
        let explanation = app.staticTexts[expired ? "ChatGPT에 로그인한 뒤 내 Dot을 불러오세요." :
                                            "설정에서 Dotcha의 마이크를 켜 주세요."]
        XCTAssertTrue(explanation.isHittable)
        XCTAssertLessThanOrEqual(explanation.frame.maxY, action.frame.minY)
        if expired && !large {
            app.buttons["닫기"].tap()
            XCTAssertTrue(app.staticTexts["ChatGPT 연결 확인"].waitForExistence(timeout: 8))
            XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 8))
            voice.tap()
            XCTAssertTrue(action.wait(for: \.isHittable, toEqual: true, timeout: 8))
        }
        if !expired && !large {
            app.buttons["계정 설정"].tap()
            app.buttons["속도와 배터리"].firstMatch.tap()
            XCTAssertTrue(app.navigationBars["속도와 배터리"].waitForExistence(timeout: 8))
            app.buttons["완료"].firstMatch.tap()
            XCTAssertTrue(action.wait(for: \.isHittable, toEqual: true, timeout: 8))
        }
        action.tap()
        if expired {
            let fetch = app.buttons["내 Dot 불러오기"]
            XCTAssertTrue(fetch.wait(for: \.isHittable, toEqual: true, timeout: 10))
            XCTAssertTrue(app.staticTexts["chatgpt.com"].exists)
            fetch.tap()
            XCTAssertTrue(app.staticTexts["루나"].waitForExistence(timeout: 8))
        }
        let dial = app.buttons["통화 시작"]
        XCTAssertTrue(dial.waitForExistence(timeout: 8))
        XCTAssertFalse(dial.isEnabled)
        XCTAssertFalse(app.buttons["통화 종료"].exists)
        XCTAssertFalse(action.exists)
    }

    func testPostExpiryAtLargeTextOffline() {
        checkPostExpiry(large: true)
    }

    func testPostExpiryOffline() {
        checkPostExpiry(large: false)
    }

    private func checkPostExpiry(large: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-previewLogin", "-mockPostExpiry", large ? "-darkUI" : "-lightUI"]
        if large {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        launch(app)
        let voice = app.buttons["dotVoice"]
        XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 25))
        voice.tap()
        let send = app.buttons["한 장 보내기"]
        XCTAssertTrue(send.waitForExistence(timeout: 15))
        for _ in 0..<10 where !send.isHittable { app.scrollViews.firstMatch.swipeUp(velocity: .slow) }
        XCTAssertTrue(send.isHittable)
        send.tap()
        let login = app.buttons["ChatGPT 다시 로그인"]
        XCTAssertTrue(login.wait(for: \.isHittable, toEqual: true, timeout: 10))
        let warning = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "다시 보내기 전에")).firstMatch
        let prefix = large ? "Large" : ""
        snapshot(app, prefix + "PostExpiry")
        XCTAssertFalse(send.exists)
        XCTAssertFalse(app.buttons["통화 시작"].exists)
        XCTAssertTrue(warning.isHittable)
        XCTAssertLessThanOrEqual(warning.frame.maxY, app.scrollViews.firstMatch.frame.maxY + 1)
        login.tap()
        let fetch = app.buttons["내 Dot 불러오기"]
        XCTAssertTrue(fetch.wait(for: \.isHittable, toEqual: true, timeout: 8))
        fetch.tap()
        XCTAssertTrue(app.buttons["통화 시작"].waitForExistence(timeout: 8))
        snapshot(app, prefix + "PostReturn")
        XCTAssertTrue(warning.wait(for: \.isHittable, toEqual: true, timeout: 3))
        XCTAssertLessThanOrEqual(warning.frame.maxY, app.scrollViews.firstMatch.frame.maxY + 1)
        XCTAssertFalse(send.exists)
        XCTAssertFalse(app.buttons["통화 종료"].exists)
    }

    func testLoginKeyboardKeepsOriginAndRestoresActionAtLargeText() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-previewLogin", "-previewLoginInput", "-darkUI",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        launch(app)
        let voice = app.buttons["dotVoice"]
        XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 25))
        voice.tap()
        let open = app.buttons["ChatGPT 로그인 열기"]
        XCTAssertTrue(open.wait(for: \.isHittable, toEqual: true, timeout: 12))
        open.tap()
        let retry = app.buttons["다시 열기"]
        XCTAssertTrue(retry.wait(for: \.isHittable, toEqual: true, timeout: 10))
        retry.tap()
        let input = app.webViews.textFields.firstMatch
        let fetch = app.buttons["내 Dot 불러오기"]
        XCTAssertTrue(input.wait(for: \.isHittable, toEqual: true, timeout: 12))
        XCTAssertTrue(fetch.isHittable)
        input.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 12))
        let close = app.buttons["키보드 닫기"]
        XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertTrue(app.staticTexts["chatgpt.com"].exists)
        XCTAssertFalse(retry.exists)
        XCTAssertFalse(fetch.exists)
        XCTAssertLessThanOrEqual(input.frame.maxY, keyboard.frame.minY)
        snapshot(app, "LoginKeyboard")
        close.tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 8))
        XCTAssertTrue(fetch.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertTrue(retry.exists)

        // Leave to look up a sign-in code and return to the same page.
        input.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10))
        XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 8))
        input.typeText("42")
        XCTAssertEqual(input.value as? String, "42")
        sendToBackground(app)
        app.activate()
        XCTAssertTrue(input.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertEqual(input.value as? String, "42")
        XCTAssertTrue(app.staticTexts["chatgpt.com"].isHittable)
        if keyboard.exists {
            XCTAssertTrue(close.isHittable)
            XCTAssertFalse(fetch.exists || retry.exists)
            XCTAssertLessThanOrEqual(input.frame.maxY, keyboard.frame.minY)
            snapshot(app, "LoginResumeInput")
            close.tap()
        }
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        XCTAssertTrue(fetch.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertTrue(app.staticTexts["chatgpt.com"].isHittable)
        XCTAssertFalse(close.exists)
        XCTAssertTrue(retry.isHittable)
        XCTAssertTrue(fetch.isEnabled)
        XCTAssertLessThanOrEqual(input.frame.maxY, fetch.frame.minY)
        snapshot(app, "LoginReturn")
        // Switching without editing must not reopen the keyboard or reload the page.
        sendToBackground(app)
        app.activate()
        XCTAssertTrue(fetch.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertFalse(keyboard.exists || close.exists)
        XCTAssertEqual(input.value as? String, "42")
        fetch.tap()
        let name = "주말 여행을 함께 계획하는 나의 긴 이름의 Dot"
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["통화 시작"].isHittable)
        XCTAssertFalse(app.buttons["통화 시작"].isEnabled)
        snapshot(app, "LargeChosenDot")
    }

    func testLoginRetryAndChoiceOffline() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-previewLogin", "-lightUI"]
        launch(app)
        let phone = app.buttons["dotVoice"]
        XCTAssertTrue(phone.wait(for: \.isHittable, toEqual: true, timeout: 30))
        phone.tap()
        let open = app.buttons["ChatGPT 로그인 열기"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        snapshot(app, "LoginStart")
        open.tap()
        let retry = app.buttons["다시 열기"]
        XCTAssertTrue(retry.waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["내 Dot 불러오기"].exists)
        snapshot(app, "LoginRetry")
        retry.tap()
        let fetch = app.buttons["내 Dot 불러오기"]
        XCTAssertTrue(fetch.wait(for: \.isHittable, toEqual: true, timeout: 12))
        XCTAssertTrue(app.staticTexts["chatgpt.com"].exists)
        fetch.tap()
        XCTAssertTrue(app.staticTexts["루나"].waitForExistence(timeout: 12))
        snapshot(app, "ChosenDot")
        XCTAssertFalse(app.buttons["통화 시작"].isEnabled)
    }
}

extension CaptureTests {
    func testPhoneRemainsPortraitWhenTurnedSideways() async throws {
        let device = XCUIDevice.shared
        let original = device.orientation == .unknown ? UIDeviceOrientation.portrait : device.orientation
        defer { device.orientation = original }
        device.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-mockDialer"]
        launch(app)
        let window = app.windows.firstMatch
        XCTAssertTrue(app.buttons["dotVoice"].waitForExistence(timeout: 15))
        try XCTSkipIf(min(window.frame.width, window.frame.height) >= 500, "Requires a phone-sized display")
        for orientation in [UIDeviceOrientation.landscapeLeft, .landscapeRight] {
            device.orientation = orientation
            // A rotation can start after the device reports its new orientation.
            for _ in 0..<5 {
                try await Task.sleep(for: .milliseconds(250))
                let frame = window.frame
                XCTAssertLessThan(frame.width, frame.height)
            }
        }
    }

    func testWidePhotoQuestionOffline() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-mockDialer", "-previewPhotoQuestion", "-lightUI"]
        launch(app)
        // Open Duo in its wide pose before running. XCUIDevice orientation
        // requests alone cannot change the simulator's physical fold pose.
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 15))
        let voice = app.buttons["dotVoice"]
        XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 20))
        try XCTSkipIf(window.frame.width < 760 || window.frame.width <= window.frame.height, "Requires a wide window")
        snapshot(app, "WideHome")
        voice.tap()
        let preview = app.buttons["photoPreview"]
        let end = app.buttons["통화 종료"]
        let question = app.descendants(matching: .any).matching(identifier: "photoQuestion").firstMatch
        XCTAssertTrue(preview.wait(for: \.isHittable, toEqual: true, timeout: 12))
        XCTAssertTrue(end.isHittable)
        XCTAssertLessThan(end.frame.maxX, window.frame.midX)
        XCTAssertGreaterThan(preview.frame.midX, window.frame.midX)
        snapshot(app, "WideReview")
        preview.tap()
        XCTAssertEqual(preview.label, "사진 축소")
        XCTAssertTrue(end.isHittable)
        preview.tap()
        if !question.isHittable { app.scrollViews["callActivity"].swipeUp(velocity: .slow) }
        question.tap()
        question.typeText("42")
        app.buttons["질문 편집 완료"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 8))
        XCTAssertTrue((question.value as? String)?.contains("42") == true)
        XCTAssertTrue(end.isHittable)
        XCTAssertLessThan(end.frame.maxX, app.scrollViews["callActivity"].frame.minX)
        XCTAssertEqual(app.buttons.matching(identifier: "한 장 보내기").count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: "통화 종료").count, 1)
        end.tap()
    }

    func testDiscardPhotoQuestionOffline() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-mockDialer", "-previewPhotoQuestion", "-lightUI"]
        launch(app)
        let voice = app.buttons["dotVoice"]
        XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 25))
        voice.tap()
        let discard = app.buttons["버리기"]
        let send = app.buttons["한 장 보내기"]
        XCTAssertTrue(discard.waitForExistence(timeout: 12))
        if !discard.isHittable { app.scrollViews["callActivity"].swipeUp(velocity: .slow) }
        XCTAssertTrue(send.isHittable)
        XCTAssertLessThanOrEqual(discard.frame.maxX, send.frame.minX)
        snapshot(app, "ReviewLight")
        discard.tap()
        XCTAssertTrue(app.buttons["한 장 촬영"].waitForExistence(timeout: 10))
        XCTAssertFalse(send.exists)
        XCTAssertFalse(app.staticTexts["메시지 접수 · 사진 첨부 확인"].exists)
        XCTAssertFalse(app.buttons["통화 연결 진단"].exists)
        let details = app.buttons["voiceMetrics"]
        XCTAssertTrue(details.isHittable)
        XCTAssertLessThanOrEqual(details.frame.maxY, app.scrollViews["callActivity"].frame.minY)
        snapshot(app, "CallControls")
        XCTAssertTrue(app.buttons["통화 종료"].isHittable)
        app.buttons["통화 종료"].tap()
    }

    func testBackgroundWhileEditingPhotoQuestionOffline() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-mockDialer", "-previewPhotoQuestion", "-darkUI",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        launch(app)
        let voice = app.buttons["dotVoice"]
        XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 25))
        voice.tap()
        let scroll = app.scrollViews["callActivity"]
        let question = app.descendants(matching: .any).matching(identifier: "photoQuestion").firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 15))
        for _ in 0..<6 where !question.isHittable { scroll.swipeUp(velocity: .slow) }
        question.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10))
        sendToBackground(app)
        app.activate()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 8))
        XCTAssertFalse(question.exists)
        XCTAssertFalse(app.buttons["질문 편집 완료"].exists)
        XCTAssertFalse(app.buttons["한 장 보내기"].exists)
        let notice = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "사진과 질문은 보내지 않았어요")).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 8))
        let end = app.buttons["통화 종료"]
        XCTAssertTrue(end.isHittable)
        XCTAssertGreaterThanOrEqual(notice.frame.minY, scroll.frame.minY - 1)
        if notice.frame.minX >= end.frame.maxX {
            XCTAssertLessThanOrEqual(notice.frame.maxY, scroll.frame.maxY + 1)
        } else {
            XCTAssertLessThanOrEqual(notice.frame.maxY, end.frame.minY)
        }
        snapshot(app, "ReviewCancelled")
        let capture = app.buttons["한 장 촬영"]
        for _ in 0..<5 where !capture.isHittable { scroll.swipeUp(velocity: .slow) }
        capture.tap()
        XCTAssertTrue(question.waitForExistence(timeout: 10))
        XCTAssertFalse(notice.exists)
        XCTAssertFalse(keyboard.exists)
        end.tap()
    }

    func testLargePhotoQuestionReviewAndReceiptOffline() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-mockDialer", "-previewPhotoQuestion", "-darkUI",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        launch(app)
        let voice = app.buttons["dotVoice"]
        XCTAssertTrue(voice.wait(for: \.isHittable, toEqual: true, timeout: 25))
        voice.tap()
        let scroll = app.scrollViews["callActivity"]
        let question = app.descendants(matching: .any).matching(identifier: "photoQuestion").firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 15))
        let end = app.buttons["통화 종료"]
        let mic = app.buttons["음소거 해제"]
        let send = app.buttons["한 장 보내기"]
        let discard = app.buttons["버리기"]
        func reveal(_ element: XCUIElement) {
            for _ in 0..<6 where !element.isHittable {
                scroll.swipeUp(velocity: .slow)
            }
            XCTAssertTrue(element.isHittable)
        }
        func checkVisible(_ element: XCUIElement) {
            XCTAssertTrue(element.isHittable)
            let bottom = element.frame.minX >= end.frame.maxX ? scroll.frame.maxY : end.frame.minY
            XCTAssertLessThanOrEqual(element.frame.maxY, bottom + 1)
        }
        snapshot(app, "ReviewStart")
        reveal(question)
        question.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10))
        let done = app.buttons["질문 편집 완료"]
        XCTAssertTrue(done.wait(for: \.isHittable, toEqual: true, timeout: 6))
        snapshot(app, "ReviewKeyboard")
        XCTAssertTrue(end.isHittable && mic.isHittable)
        XCTAssertLessThanOrEqual(end.frame.maxY, keyboard.frame.minY + 1)
        checkVisible(question)
        XCTAssertGreaterThanOrEqual(question.frame.minY, scroll.frame.minY - 1)
        done.tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 10))
        reveal(send)
        snapshot(app, "ReviewActions")
        XCTAssertGreaterThanOrEqual(send.frame.height, 44)
        XCTAssertGreaterThanOrEqual(send.frame.minY, discard.frame.maxY)
        checkVisible(send)
        XCTAssertTrue(end.isHittable)
        send.tap()
        let receipt = app.staticTexts["메시지 접수 · 사진 첨부 확인"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["모의 전송을 확인했어요."].waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(receipt.frame.minY, scroll.frame.minY - 1)
        checkVisible(receipt)
        XCTAssertFalse(send.exists)
        snapshot(app, "ReviewReceipt")
        end.tap()
        XCTAssertTrue(app.buttons["통화 시작"].waitForExistence(timeout: 8))
    }
}

extension CaptureTests {
    func testEnglishScreens() {
        checkLanguage("en", "en_US", "Sign in to ChatGPT", "Reopen", "Load my Dot", "Luna",
                      "Start call", "Discard", "Send photo", "End call")
    }

    func testJapaneseScreens() {
        checkLanguage("ja", "ja_JP", "ChatGPTにログイン", "開き直す", "Dotを読み込む", "ルナ",
                      "通話開始", "破棄", "1枚送信", "通話終了")
    }

    func testChineseScreens() {
        checkLanguage("zh-Hans", "zh_CN", "登录 ChatGPT", "重新打开", "加载我的 Dot", "露娜",
                      "开始通话", "丢弃", "发送照片", "结束通话")
    }

    func testSpanishScreens() {
        checkLanguage("es", "es_ES", "Iniciar sesión en ChatGPT", "Reabrir", "Cargar mi Dot", "Luna",
                      "Iniciar llamada", "Descartar", "Enviar foto", "Colgar")
    }

    private func checkLanguage(_ language: String, _ locale: String, _ login: String, _ retry: String,
                               _ fetch: String, _ name: String, _ dial: String, _ discard: String,
                               _ send: String, _ end: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        func open(_ options: [String]) {
            app.launchArguments = ["-demo", "-lightUI"] + options
            launch(app, language: language, locale: locale)
            let calls = app.buttons["dotVoice"]
            XCTAssertTrue(calls.wait(for: \.isHittable, toEqual: true, timeout: 35))
            if options.contains("-previewLogin") { snapshot(app, language + "-home") }
            calls.tap()
        }
        open(["-previewLogin"])
        XCTAssertTrue(app.buttons[login].wait(for: \.isHittable, toEqual: true, timeout: 12))
        snapshot(app, language + "-sign-in")
        app.buttons[login].tap()
        app.buttons[retry].tap()
        app.buttons[fetch].tap()
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons[dial].waitForExistence(timeout: 8))
        snapshot(app, language + "-ready")
        XCTAssertFalse(app.buttons[dial].isEnabled)

        open(["-mockDialer", "-previewPhotoQuestion"])
        XCTAssertTrue(app.buttons[discard].waitForExistence(timeout: 15))
        if !app.buttons[discard].isHittable { app.scrollViews["callActivity"].swipeUp(velocity: .slow) }
        XCTAssertTrue(app.buttons[send].isHittable)
        XCTAssertTrue(app.buttons[end].isHittable)
        snapshot(app, language + "-review")
        app.buttons[discard].tap()
        XCTAssertTrue(app.buttons[send].waitForNonExistence(timeout: 6))
        snapshot(app, language + "-call")
        app.buttons[end].tap()
    }
}
