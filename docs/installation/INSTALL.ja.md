# 自分のiPhoneにDotchaをインストールする

[English](INSTALL.md) · [한국어](INSTALL.ko.md) · **日本語** · [简体中文](INSTALL.zh-Hans.md) · [Español](INSTALL.es.md)

[← Dotcha](../../README.ja.md) · [AIエージェント用の依頼文](#ai) · [困ったとき](#fix) · [アップデート](#update)

- **[TestFlightでDotchaをインストール](https://testflight.apple.com/join/cP6KPUeH)** — iOS 26.5以降のiPhoneで公開リンクを開きます。オフラインデモや音声通話には、グラスをBluetoothヘッドセットとして使う場合もMetaの招待は不要です。
- **[Metaベータの招待を申請](https://docs.google.com/forms/d/e/1FAIpQLSfWemoO_KLKE5WG-9-0KbGAySxcpRIiV8aL3QQ4lAUMMjlI5Q/viewform)** — グラスのカメラを使う場合のみ、非公開フォームにMeta AIで使っているメールアドレスを入力してください。招待メールが届いたら承諾します。

## Xcodeでビルドしてインストールする方法

Macの **Xcode** でGitHubから取得したファイルを自分のiPhone用のアプリにします。プログラミングの経験は不要です。GitHubのリポジトリ、Xcodeのプロジェクト、iPhoneのアプリの名前はすべて **Dotcha** です。

## 1. 試したいことを選ぶ

| 目的 | 必要なもの | 進む範囲 |
| --- | --- | --- |
| 画面と模擬撮影を無料で試す | Mac、インターネット、Xcode、iPhoneシミュレータ | 手順2まで |
| 実機に入れる | 上記に加えて通信用USBケーブル、iOS 26.5以降のiPhone、必要な権限を持つApple開発チーム | 手順4まで |
| 自分のDotと通話する | インストールしたアプリと、ChatGPTで個人のDotと通話できるアカウント | 手順5まで |
| グラスで撮影する | インストールしたアプリ、対応するRay-Ban Meta、Meta AI。撮影だけならChatGPTへのログインは不要 | 手順6まで |

**時間と費用**　初回は1時間ほど見込んでください。目安なので、ダウンロードや登録審査、更新でさらに時間がかかる場合があります。支払う前にシミュレータで試せます。

- 無料の [Personal Team][accounts] では署名用プロファイルの有効期間が7日間です。さらにDotchaの両方の構成が必要とする **Hotspot** と **Access WiFi Information** は[Appleの対応表][caps]で無料枠の対象外です。実機には対応する有料チームを使います。[Apple Developer Program][price] は米国で年額99米ドルです。既存の所属チームと地域の料金を確認してください。
- 非公式のWeb連携で既存のChatGPTアカウントを使います。別途APIキーは不要です。アカウントの利用上限が適用され、サービスの変更で動作しなくなることがあります。アプリを入れてもDotの通話権限は追加されません。

## 2. ダウンロードと無料体験

1. iPhoneの **設定 → 一般 → 情報 → iOSバージョン** を確認します。Macの ** → このMacについて** でmacOSのバージョンを調べ、[Xcodeの対応表][compat]と照合します。Mac App Storeから [Xcode][xcode] を入れます。このプロジェクトはXcode 27.1でビルド実績があります。初回起動時に規約を確認し、iOS用の追加ファイルを入れます。体験する場合は **Xcode → Settings → Components** でiOS 26.5以降のシミュレータも入れてください。
2. [GitHubのページ][repo]で **Code → Download ZIP** を選びます。ダウンロードしたZIPをダブルクリックし、展開した `Dotcha-main` を見つけやすい場所に移します。中に `Config` と `Dotcha.xcodeproj` があれば正しいフォルダです。
3. `Dotcha.xcodeproj` をダブルクリックします。信頼できるプロジェクトだけ開いてください。Meta Wearables DAT 1.2.0とWebRTC 159.0.0の自動ダウンロードを待ちます。手動で追加する必要はありません。
4. 体験するには、Xcode上部の実行構成（スキーム）で **Dotcha**、実行先で仮想iPhoneを選び、▶ または **⌘R** で起動します。**カメラに接続** をタップして模擬ペアリングを承認し、シャッターを押します。カラーバーの写真が出たら成功です。Xcodeの ■ で停止します。

<details>
<summary>更新しやすいGitでの取得方法（任意）</summary>

ZIPの代わりに使えます。ホームに既存のDotchaフォルダがない場合に限り、**⌘Space** で「ターミナル」を開いて一度だけ実行してください。

```sh
cd ~ && git clone https://github.com/incago/Dotcha.git
```

Finderで **⇧⌘H** を押して `Dotcha` を開き、上記のプロジェクトファイルを開きます。

</details>

**AIに依頼する場合** はダウンロード後に[依頼文](#ai)へ進みます。自分で進める場合は手順3に進んでください。

## 3. 自分の署名を設定する

署名はアプリを作った人と利用できる機能をAppleが確認するための仕組みです。

1. **Xcode → Settings → Apple Accounts**（または **Accounts**）にApple Accountを追加します。登録が必要なら[加入案内][price]を確認します。[Apple開発者アカウント][apple]にサインインし、**Membership details** で使用許可のあるチームの [10文字のTeam ID][team] をコピーします。
2. Finderで **Config** を開きます。既存の `Local.xcconfig` があればそのまま使います。なければ `Local.xcconfig.example` を選び **⌘D** で複製します。コピーを選んでReturnを押し、`Local.xcconfig` に変更して拡張子の変更を承認します。**Finder → 設定 → 詳細 → すべてのファイル名拡張子を表示** で末尾に `.txt` や `.example` が残っていないか確認します。
3. Xcodeの **File → Open** でコピーを開き、下の例の **両方の値** を置き換えて **⌘S** で保存します。

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
APP_BUNDLE_ID = com.youralias.dotcha7k42
```

1行目はTeam IDです。2行目はアプリ固有の識別子です。`youralias` と `7k42` は自分だけの半角英数字に変え、空白を入れません。更新時は以前の2つの値を維持します。`dotglasses://` は変更しません。このファイルはGitの対象外ですが、フォルダごと圧縮すると含まれるので共有しないでください。

4. Xcode左側の青い **Dotcha** プロジェクトをクリックします。**TARGETS → Dotcha → Signing & Capabilities** で **Automatically manage signing** がオンで、チームとBundle IDが正しいことを確認します。例の値のままならファイル名を確認し、プロジェクトを開き直します。個人設定を共有プロジェクトに書き込まないでください。

## 4. iPhoneに入れる

1. iPhoneのロックを解除してUSBで接続します。信頼できるMacだけ **信頼** を選びます。Xcodeの実行先で自分の実機を選んでペアリングを開始します。必要なら [**Xcode → Open Developer Tool → Device Hub**][hub] または **Window → Devices and Simulators** を開きます。
2. iPhoneで **設定 → プライバシーとセキュリティ → デベロッパモード** を開きます。ペアリング開始後に初めて項目が出る場合があります。[Appleの注意事項][pair]を読み、オンにして再起動します。有効化を確認し、パスコードはiPhone上で入力します。
3. **Dotcha** と実機が選ばれていることを確認して **⌘R** を押します。[自動署名][run]で端末の登録と、このアプリの実行を許可するプロビジョニングプロファイルの作成ができます。
4. iPhoneに **Dotcha** と *Your Dot just got eyes.* が出れば成功です。Xcodeで ■ を押し、ケーブルを抜いてホーム画面からもう一度開きます。インストールの確認だけならログインや通話は不要です。

| ログイン前 | 接続後 | 通話待機 |
| :---: | :---: | :---: |
| <img src="../screenshots/ja/sign-in.png" width="205" alt="ログイン前"> | <img src="../screenshots/ja/home.png" width="205" alt="接続後"> | <img src="../screenshots/ja/ready.png" width="205" alt="通話待機"> |

*シミュレータでの表示例です。「ルナ」の部分には自分のDotの名前が入ります。*

ビルド59以降では、ホームの歯車から **設定 → 言語** を開きます。言語を選ぶと、その言語での撮影コマンドの例が表示されます。

## 5. 自分のDotを接続する

**ChatGPTにログイン** をタップしてアドレスを確認し、ログインします。`chatgpt.com` に戻り、読み込みが終わったら **Dotを読み込む** をタップします。キーボードが重なったらアドレス横の完了ボタンを押します。ホームで名前を確認します。**グラスリモコン** がオンになり、マイク使用を求められる場合があります。**[名前]に電話する** をタップするとすぐに発信します。発信せずに通話オプションを開くには隣のスライダーをタップします。グラスで聞く場合は先にコントロールセンターで出力先をグラスにします。終了は赤いボタンです。

## 6. グラスの設定（任意）

1. **Meta AI** でグラスをペアリングします。BluetoothとWi-Fiをオンにし、接続済みと表示されることを確認します。グラスを着け、iPhoneのロックを解除したままにします。
2. Meta AIと連携したアカウントで [Wearables Developer Center][meta] にログインします。[開始手順][dat]に沿って開発者登録、規約確認、求められた組織の作成やアカウント連携を進めます。プロジェクト作成を求められたら自分の組織でiOSを選び、該当欄には先ほどのBundle IDと `dotglasses://` を使います。この[開発モード構成][registration]では `MetaAppID` は `0`、`ClientToken` は空のままにします。配布用の認証情報やリリースチャンネルは不要です。
3. **Meta AI → 設定 → 接続中のグラス → Developer Mode** をオンにし、再起動したら完了を待ちます。これはiPhoneとは別の[グラス側の設定][mode]です。アプリのバージョンで位置が変わることがあります。
4. Dotchaのホームで **メガネのカメラ設定（任意）** を開き、**Meta AIでグラスを登録** をタップし、Meta AIで許可して戻ります。**カメラに接続** が表示済みなら登録は完了です。**プレビュー → カメラに接続** を選び、Bluetooth、ローカルネットワーク、グラスのカメラを許可します。Wi-Fi AwareコードはiPhoneにだけ入力します。**撮影できます** が出たら個人情報のない物で試し、通話前にカメラを停止します。
5. カメラ単体の写真はChatGPTに送信されません。通話中は音声指示だけで写真が送信されることがあるので[通話とリモコンの説明](../../README.ja.md)を先にお読みください。リモコンを使うときはアプリをバックグラウンドに残します。コントロールセンターの **次の曲** でも発信できます。

<a name="fix"></a>

## 困ったとき

| 症状 | 最初に確認すること |
| --- | --- |
| iPhoneやデベロッパモードが見えない | ロックを解除し通信用ケーブルでペアリングを開始します。ComponentsのiOS対応も確認します。 |
| `Failed to register bundle identifier` | 初回はもっと固有のIDを使います。更新時は変更前に元のチームとIDを確認します。 |
| `No profiles`、`Signing requires a development team` | ローカル設定、所属、未承認の規約、自動署名を確認し、実機を選び直します。 |
| Wi-Fi Awareの権限エラー | **Dotcha-SoftAP** に切り替えて再実行します。グラスのホットスポットを使い、有料チームの権限が必要です。同じアプリを置き換えるため、戻すには **Dotcha** で再実行します。 |
| パッケージ取得失敗 | 通信を確認し **File → Packages** でバージョンを再解決します。固定版は更新しません。 |
| グラス側の項目がない、登録できない | アカウント連携、Meta AIとファームウェアの更新を確認し、再接続後に設定と[Metaの案内][dat]を確認します。 |
| Dotが見つからない、マイクが使えない | ChatGPTのアカウントと個人ワークスペースを確認し、読み込み後に再試行します。マイクは **設定 → アプリ → Dotcha** で確認します。 |

その他のエラーはXcodeで **⌘5** を押して確認します。相談時は個人のパス、ID、認証情報を隠し、最初の関連エラーだけを共有してください。

<a name="update"></a>

## アップデート

元のフォルダは残します。**ZIP** なら新版を別フォルダに展開し、自分の `Config/Local.xcconfig` だけを新版の `Config` にコピーします。**Git** ならターミナルに `cd` と半角スペースを入力し、プロジェクトフォルダをドラッグしてReturnを押します。まず1行目だけを実行します。`## main...origin/main` の1行だけが表示された場合のみ2行目に進みます。変更があれば消さずに相談してください。

```sh
git status --short --branch
```

```sh
git pull --ff-only
```

更新したプロジェクトを開き、元のチームとIDで手順4を繰り返します。署名期限が切れたときも再ビルドできます。既存アプリを先に削除しないでください。**設定 → 一般 → iPhoneストレージ → Dotcha** にバージョンが表示される場合は確認します。

<a name="ai"></a>

## AIエージェント用の依頼文

Mac上でローカルファイルとXcodeを扱える信頼済みのエージェント（CodexやClaude Codeなど）で取得したフォルダを開き、以下を貼り付けます。Macにアクセスできないチャットは案内のみ可能です。権限の要求を読み、パスワード、認証コード、信頼の確認、支払いは本人が行ってください。

```text
Macに接続した自分のiPhoneにDotchaを入れてください。初心者向けに手動操作を日本語で一つずつ説明してください。
docs/installation/INSTALL.ja.md と README.ja.md を読み、Xcode、iOS対応、署名、接続した実機を確認してください。対象端末やチームが曖昧なら質問してください。
既存の作業とインストールを保護し、リポジトリ内で作成・編集するのは Config/Local.xcconfig だけにしてください。なければ例をコピーし、既存IDは保持し、初回のみ固有IDを決めるのを手伝ってください。Gitの場合は追跡対象外であることを確認し、ZIPの場合はGitを初期化せず .gitignore を確認してください。個人設定値、認証情報、端末ID、生ログを表示・送信しないでください。
ログイン、信頼の確認、開発モードの有効化は自分で行います。支払い、加入、証明書の失効、アプリ削除、権限構成変更、依存関係の更新、コミット、プッシュはしないでください。
Dotcha.xcodeproj の Dotcha スキームをDebugと自動署名でビルドしてください。Wi-Fi Awareだけが障害ならSoftAPを説明して切り替え前に確認してください。進めない場合は最初のエラーと安全な次の手順を教えてください。
署名とBundle IDを検証し、指定した実機に入れてDotchaの名前とバージョンを端末上で確認してください。シミュレータと実機の結果を区別し、ChatGPTログイン、通話、撮影、送信は私に任せてください。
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
