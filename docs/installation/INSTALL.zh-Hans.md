# 在自己的 iPhone 上安装 Dotcha

[English](INSTALL.md) · [한국어](INSTALL.ko.md) · [日本語](INSTALL.ja.md) · **简体中文** · [Español](INSTALL.es.md)

[← Dotcha](../../README.zh-Hans.md) · [AI 助手安装提示词](#ai) · [常见问题](#fix) · [更新](#update)

- **[通过 TestFlight 安装 Dotcha](https://testflight.apple.com/join/cP6KPUeH)** — 在运行 iOS 26.5 或更高版本的 iPhone 上打开公开邀请链接。离线演示和语音通话都无需 Meta 邀请，包括通过眼镜进行蓝牙通话。
- **[申请 Meta 测试邀请](https://docs.google.com/forms/d/e/1FAIpQLSfWemoO_KLKE5WG-9-0KbGAySxcpRIiV8aL3QQ4lAUMMjlI5Q/viewform)** — 只有使用眼镜相机时才需要申请。请在私密申请表中填写你在 Meta AI 中使用的邮箱，收到邀请邮件后点击接受。

## 使用 Xcode 从源码安装

你可以用 Mac 上的 **Xcode** 把从 GitHub 下载的文件制作成 iPhone App，无需编程经验。GitHub 仓库、Xcode 项目和 iPhone 上的 App 都叫 **Dotcha**。

## 1. 先决定想试什么

| 目标 | 需要准备 | 做到哪一步 |
| --- | --- | --- |
| 免费体验界面和模拟拍照 | Mac、网络、Xcode 和 iPhone 模拟器 | 第 2 步 |
| 安装到自己的手机 | 以上准备、支持数据传输的 USB 线、iOS 26.5 或更新版本的 iPhone、具备相关权限的 Apple 开发团队 | 第 4 步 |
| 与自己的 Dot 通话 | 已安装的 App 和能在 ChatGPT 中与个人 Dot 通话的账号 | 第 5 步 |
| 用眼镜拍照 | 已安装的 App、兼容的 Ray-Ban Meta 眼镜和 Meta AI。仅拍照无需登录 ChatGPT | 第 6 步 |

**时间和费用**　首次操作建议预留约一小时。这只是估计，下载、注册审核和更新可能需要更长时间。付费前可以先试模拟器。

- 免费 [Personal Team][accounts] 的设备安装描述文件只有 7 天有效期。此外，Dotcha 的两种配置都需要 **Hotspot** 和 **Access WiFi Information**。[Apple 功能表][caps]显示免费账号不支持这两项功能。真机安装请使用具备相应权限的付费团队。[Apple Developer Program][price] 在美国的年费为 99 美元。先确认自己是否已有可用的团队，并查看当地价格。
- Dotcha 通过非官方网页接口使用现有的 ChatGPT 登录状态。无需额外的 API 密钥，账号用量限制仍然适用。服务变更可能影响连接，安装 App 不会为账号开通 Dot 通话功能。

## 2. 下载并免费体验

1. 打开 iPhone 的 **设置 → 通用 → 关于本机 → iOS 版本**。在 Mac 上点 ** → 关于本机**，对照 [Xcode 兼容性表][compat]检查 macOS 版本。从 Mac App Store 安装 [Xcode][xcode]。本项目已用 Xcode 27.1 构建成功。首次打开时阅读条款并安装 iOS 支持组件。要试用模拟器，请在 **Xcode → Settings → Components** 中安装 iOS 26.5 或更新版本的模拟器运行环境。
2. 前往 [GitHub 项目页][repo]，点绿色的 **Code → Download ZIP**。双击下载的 ZIP 文件，把解压得到的 `Dotcha-main` 文件夹移到容易找到的位置。打开后，应当同时看到 `Config` 和 `Dotcha.xcodeproj`。
3. 双击 `Dotcha.xcodeproj`。只允许打开你信任的项目。等待 Xcode 自动下载 Meta Wearables DAT 1.2.0 和 WebRTC 159.0.0，无需手动添加。
4. 体验时，在 Xcode 顶部的运行方案（Scheme）中选 **Dotcha**，运行目标选一台模拟 iPhone。点 ▶ 或按 **⌘R**。点 **连接相机**，确认模拟配对后按快门。看到彩条照片即表示成功。点 Xcode 的 ■ 停止。

<details>
<summary>可选方式：用 Git 下载，方便日后更新</summary>

可以用这个方法代替 ZIP。按 **⌘Space**，搜索并打开“终端”。如果个人主文件夹里还没有 Dotcha 文件夹，执行下面的命令一次。

```sh
cd ~ && git clone https://github.com/incago/Dotcha.git
```

在访达中按 **⇧⌘H**，打开 `Dotcha` 文件夹，再打开上面提到的项目文件。

</details>

**想让 AI 帮你安装？** 下载后可以直接使用[可复制的提示词](#ai)。手动安装请继续第 3 步。

## 3. 设置自己的签名

Apple 通过签名确认是谁构建了 App，以及 App 可以使用哪些功能。

1. 在 **Xcode → Settings → Apple Accounts** 或 **Accounts** 中添加 Apple 账户。如果尚未加入开发者计划，请自行查看[注册说明][price]。登录 [Apple 开发者账户][apple]，打开 **Membership details**，复制你有权使用的团队的 [10 位 Team ID][team]。
2. 在访达里打开 **Config**。已有 `Local.xcconfig` 就保留。如果没有，选中 `Local.xcconfig.example`，按 **⌘D** 复制。选中副本并按 Return，把文件名改为 `Local.xcconfig`，确认更改扩展名。在 **访达 → 设置 → 高级 → 显示所有文件扩展名** 中检查文件末尾是否多了 `.txt` 或 `.example`。
3. 在 Xcode 中选 **File → Open** 打开副本，把下面的 **两个示例值都改成自己的值**，再按 **⌘S** 保存。

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
APP_BUNDLE_ID = com.youralias.dotcha7k42
```

第一行填团队 ID。第二行是 App 的唯一标识符。把 `youralias` 和 `7k42` 换成自己选的英文字母和数字组合，不加空格。更新时保留原来的两个值。不要改动 `dotglasses://`。Git 会忽略该文件，但如果将整个工作文件夹打包，它仍可能被包含在内，请勿分享。

4. 在 Xcode 左侧点蓝色的 **Dotcha** 项目图标，选 **TARGETS → Dotcha → Signing & Capabilities**。确认 **Automatically manage signing** 已勾选，团队和 Bundle ID 都正确。若还是示例值，请检查文件名并重新打开项目。不要把个人设置直接写进共享项目。

## 4. 安装到 iPhone

1. 解锁 iPhone 并用 USB 数据线连接 Mac。仅在自己的可信 Mac 上点 **信任**。在 Xcode 顶部的运行目标里选中真机，开始配对。必要时打开 [**Xcode → Open Developer Tool → Device Hub**][hub] 或 **Window → Devices and Simulators**。
2. 在 iPhone 上打开 **设置 → 隐私与安全性 → 开发者模式**。开始配对后才可能出现这个选项。阅读 [Apple 的安全提示][pair]，打开开关并重启。重启后确认启用，在手机上亲自输入锁屏密码。
3. 在 Xcode 再次确认选择了 **Dotcha** 和自己的真机，按 **⌘R**。[自动签名][run]可以注册设备并创建允许该版本在设备上运行的描述文件。
4. 当 iPhone 显示 **Dotcha** 和 *Your Dot just got eyes.*，说明安装成功。点 Xcode 的 ■，拔掉线，再从手机主屏幕打开一次。只想验证安装的话，无需登录或拨号。

| 登录前 | 已连接 Dot | 准备通话 |
| :---: | :---: | :---: |
| <img src="../screenshots/zh-Hans/sign-in.png" width="205" alt="登录前"> | <img src="../screenshots/zh-Hans/home.png" width="205" alt="已连接 Dot"> | <img src="../screenshots/zh-Hans/ready.png" width="205" alt="准备通话"> |

*模拟器示例。“露娜”所在的位置会显示你自己的 Dot 名字。*

从构建版本 59 起，轻点首页的齿轮，打开**设置 → 语言**即可切换应用语言。拍照口令示例会随所选语言更新。

## 5. 连接自己的 Dot

点 **登录 ChatGPT**，核对网址再登录。回到 `chatgpt.com` 后等待页面加载完成，点 **加载我的 Dot**。键盘挡住按钮时先点地址旁的 **完成**。在主屏幕确认名字。**眼镜遥控器** 默认开启，可能会请求麦克风权限。点 **呼叫 [名字]** 会立即拨号。点旁边的滑块图标可查看通话选项，不会拨号。要用眼镜听声音，请在拨号前从控制中心把音频输出切换到眼镜。点红色按钮挂断。

## 6. 连接眼镜（可选）

1. 在 **Meta AI** 中配对眼镜，开启蓝牙和 Wi-Fi，确认显示已连接。戴好眼镜，保持手机解锁。
2. 使用与 Meta AI 关联的账号登录 [Wearables Developer Center][meta]。按照[入门指引][dat]完成开发者注册、阅读条款，按提示创建组织或关联账号。如果要求创建项目，请使用自己的组织，选择 iOS，在相应栏位填写前面的 Bundle ID 和 `dotglasses://`。本项目的[开发模式配置][registration]中，`MetaAppID` 保持为 `0`，`ClientToken` 留空。此流程无需正式发布凭据或发布渠道。
3. 在 **Meta AI → 设置 → 已连接的眼镜 → Developer Mode** 中打开开关。如有重启，请等待完成。这是独立于 iPhone 开发者模式的[眼镜设置][mode]，菜单位置可能随版本变化。
4. 在 Dotcha 首页展开**设置眼镜相机（可选）**，轻点**在 Meta AI 注册眼镜**，在 Meta AI 中批准后返回。若已看到 **连接相机**，可跳过注册。选 **预览 → 连接相机**，允许蓝牙、本地网络和眼镜相机权限。Wi-Fi Aware 配对码只在手机上输入。出现 **可以拍照** 即连接成功。用不含隐私的物品试拍，通话前停止相机。
5. 单独使用相机不会把照片发送到 ChatGPT。通话中的免提指令可能直接发送照片，请先阅读[通话与遥控器说明](../../README.zh-Hans.md)。使用遥控器时让 App 留在后台。控制中心的 **下一首** 也可能拨号。

<a name="fix"></a>

## 常见问题

| 现象 | 优先检查 |
| --- | --- |
| 看不到 iPhone 或开发者模式 | 解锁，确认是数据线，用 Xcode 开始配对。查看 Components 中的 iOS 支持。 |
| `Failed to register bundle identifier` | 首次安装可换一个更独特的 ID。更新时先核对原团队和 ID。 |
| `No profiles` 或 `Signing requires a development team` | 检查本地文件、团队资格、待确认的协议和自动签名，再选一次真机。 |
| 缺少 Wi-Fi Aware 权限 | 改选 **Dotcha-SoftAP** 后重新运行。它使用眼镜热点，仍需要付费团队权限，并会覆盖原版本。改回 **Dotcha** 重新运行即可恢复。 |
| 下载依赖包失败 | 检查网络，在 **File → Packages** 里重新解析依赖版本。不要升级锁定的版本。 |
| 眼镜没有开发者模式或注册失败 | 核对关联账号、Meta AI 和眼镜固件更新，重新连接检查开关，参考 [Meta 指引][dat]。 |
| 找不到 Dot 或无法使用麦克风 | 核对 ChatGPT 账号和个人工作区，等页面加载完再试。麦克风权限在 **设置 → App → Dotcha**。 |

其他错误可在 Xcode 按 **⌘5** 查看。求助时仅分享第一条相关报错，先遮盖个人路径、标识符和凭据。

<a name="update"></a>

## 更新

保留原文件夹。使用 **ZIP** 时，将新版解压到另一个文件夹，只把原来的 `Config/Local.xcconfig` 复制到新版的 `Config` 里。使用 **Git** 时，在终端输入 `cd` 和一个空格，拖入项目文件夹，按 Return。先执行第一行。仅当只显示 `## main...origin/main` 这一行时，再执行第二行。如有改动，请保留并先寻求帮助。

```sh
git status --short --branch
```

```sh
git pull --ff-only
```

打开更新后的项目，使用相同团队和 ID 重复第 4 步。签名过期也可以重新构建安装。不要先删除原 App。可在 **设置 → 通用 → iPhone 储存空间 → Dotcha** 查看是否显示版本号。

<a name="ai"></a>

## AI 助手安装提示词

用 Mac 上可信、能访问本地文件和 Xcode 的编程助手（如 Codex 或 Claude Code）打开下载的文件夹，粘贴下面整段文字。无法访问 Mac 的聊天工具只能提供指导。请阅读授权请求，密码、验证码、信任设备和付款都由本人操作。

```text
请帮我把 Dotcha 安装到连接这台 Mac 的个人 iPhone 上。我没有开发经验，请用简体中文逐步说明需要我操作的部分。
阅读 docs/installation/INSTALL.zh-Hans.md 和 README.zh-Hans.md，检查 Xcode、iOS 支持、签名和连接的真机。如果设备或团队不明确，先询问我。
保留我的修改和现有安装。仓库内只可创建或修改 Config/Local.xcconfig，缺失时从示例复制。保留已有 ID，首次安装请协助选择唯一 ID。用 Git 克隆时确认 Git 忽略该文件。若用 ZIP 下载，只检查 .gitignore，不要初始化 Git。不要显示或上传个人配置值、凭据、设备 ID 或原始日志。
登录、信任设备和启用开发者模式由我完成。不要付费、注册会员、撤销证书、删除 App、更改权限配置、升级依赖、提交或推送。
用 Dotcha.xcodeproj 的 Dotcha 方案、Debug 和自动签名构建。若唯一障碍是 Wi-Fi Aware，请解释 SoftAP 并在切换前征得同意。遇到阻碍时说明首个错误和下一步安全操作。
验证签名和 Bundle ID 后安装到指定真机，从设备确认 Dotcha 的名称和版本。区分模拟器和真机结果。ChatGPT 登录、通话、拍摄和发送由我自己操作。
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
