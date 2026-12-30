<p align="center">
  <img src="brand/cra-segments-icon.svg" alt="Cra logo" width="128" height="128">
</p>

<h1 align="center">Cra for macOS 12</h1>

<p align="center">
  把 <a href="https://github.com/crabrowser/cra">Cra</a>（一个仿 Arc 的开源浏览器）移植到 macOS 12.6 Monterey，<br>
  并加上一组本地化、不经第三方的网络隐私功能：每个 profile 独立代理、WebRTC 防泄漏、出口 IP 显示、时区匹配。
</p>

<p align="center">
  <img alt="macOS 12.6+, Apple silicon" src="https://img.shields.io/badge/macOS-12.6%2B%20·%20Apple%20silicon-lightgrey">
  <img alt="Chromium 150" src="https://img.shields.io/badge/engine-CEF%20150%20(Chromium%20150)-blue">
  <a href="LICENSE"><img alt="MIT licence" src="https://img.shields.io/badge/license-MIT-green"></a>
</p>

上游 Cra 需要 macOS 14 和它自己编译的 Chromium。这个分支（`macos12`）让它在 macOS 12.6 的 Apple silicon Mac 上运行：
侧边栏、Space、固定标签、收藏、命令栏、分屏、Peek、Little Window、开发者模式、Library、Arc 导入都可用。
在此之上新增的网络隐私功能全部在本机完成，配置和密码不离开这台 Mac。

## 安装

本分支没有签名的 DMG，也没有自动更新。每次推送到 `macos12`，GitHub Actions 的
[`build-macos12.yml`](.github/workflows/build-macos12.yml) 会构建一次（约 10 分钟）：

1. 打开仓库的 **Actions → Build Cra for macOS 12.6 (CEF 150)**，进入最新一次成功的运行，
   下载 `Cra-macOS12-arm64` 压缩包；或者用命令行：
   `gh run download <run id> -n Cra-macOS12-arm64`。
   GitHub 的 Apple silicon 机器排不上队时，同一次运行里的 `Cra-macOS12-arm64-from-intel` 是在 Intel 机器上交叉编译的同一个 App。
2. 解压得到 `Cra.app`，放到任意位置。
3. 构建只做了 ad-hoc 签名，第一次打开要在 Finder 里右键 → 打开，或执行
   `xattr -dr com.apple.quarantine Cra.app`。

只提供 Apple silicon（arm64）版本。

**换版本之前不用自己备份**：新版第一次打开你的数据时，会先把侧边栏、设置、窗口等文件复制到
`~/Library/Application Support/Cra/Backups/`，保留最近五份。要退回旧版，把那一份里的文件放回去即可。

## 引擎：CEF 150

Chromium 151 起最低要求 macOS 13，所以 150 是能在 macOS 12 上运行的最后一个版本。本分支用的是
[OBS Studio 33](https://github.com/obsproject/obs-studio) 发布的 CEF 150.0.19 二进制（最低系统 12.0），
它编进了专有解码器：**H.264、AAC、HEVC 视频可以播放**。普通的 CEF 150 构建没有这些解码器，
X、Instagram、Reddit 上的 MP4 都放不了。

上游在 2026 年 12 月弃用 CEF，换成自己打了补丁的 Chromium 159。那个引擎在 macOS 12 上跑不了，所以本分支把 CEF 桥接层
留了下来（`Sources/CraEngine/CraCEF.mm`），用的是**未打补丁**的 CEF。缺了哪些补丁、这里怎么处理，见
[docs/macos12.md](docs/macos12.md) 最后一节。

## macOS 12 上专门修过的地方

上游的代码假定系统是 macOS 14 以后。下面这些在 12 上能编译、运行起来却不对，都已逐个修正：

- **点击位置与画面不符**：Peek、Little Window 和开发者工具里的网页，画面比点击位置高 18 pt；窗口顶部 28 pt 内的按钮，
  按下去会连窗口一起拖动。
- **网页右键菜单**：未打补丁的引擎在嵌入式页面里不弹菜单。现在弹的是 Chrome 自己的完整菜单，扩展项、查询、拼写、
  朗读、服务都在，并多一项系统自带的“翻译”。
- **点开链接时的闪退**：两指还在滑动就点开一个 Peek，卡片出发时网页还没有画面，滚动事件在卡片和它的内容之间来回转发，
  直到 Cra 闪退。现在只往下转发一次。
- **“另存为…”后取消**：在保存窗口里点取消，下载会一直显示“进行中”，每次退出都问“有下载正在进行”，还在“下载”文件夹里
  留下一个隐藏文件。现在一取消就结束，什么都不留。
- **切换焦点时的退出**：浮层里的输入框交出焦点时，AppKit 会抛出一个无关紧要的异常，Chromium 却把它当成致命错误。
  桥接层现在像上游一样拦下它；其他异常会写进崩溃报告，macOS 12 上原先什么都不写。
- **红绿灯**：macOS 12 会裁掉伸出标题栏的部分。标题栏现在和标题行一样高，按钮完整、居中，悬停符号也不会半途消失。
- **四角和阴影**：macOS 12 按方形裁掉视图的阴影，并把图层自带的阴影清零。浮动侧边栏、网页卡片、菜单、预览卡片的
  圆角和阴影都恢复了；对话框的白边和缺失的文字也一并修好。
- **Peek 和 Little Window**：网页直接画在卡片里，跟着卡片一起移动、缩放、淡入。
- **开发者模式**：开发者工具不再错位或突然弹出成单独的窗口；窗口很窄时，工具栏按先后顺序让出位置，不再伸出边界。
- **图标**：macOS 12 没有的 22 个系统图标换成了等价图形；View Library 的图标是逐帧绘制的矢量图，跟随屏幕刷新率。
- **下拉菜单**：macOS 12 会把菜单标签拆成“图标在左、文字在右”，丢掉背景，还撑满整行。Boost 编辑器的标题、快捷键页的“•••”、
  “Add Site”现在按原样显示，整块都能点。
- **分屏**：重启或导入后，分屏停在你上次用的那一侧，不会跳到左边。
- **新接口**：macOS 13、14 才有的系统接口，用同名的替代实现补齐（`Sources/Cra/Support/Monterey`、
  `Packages/CraCore/Sources/CraCore/Monterey`），上游的调用处不用改，以后跟进上游也就容易。

原理、测试方法和跟进上游新版的步骤都在 [docs/macos12.md](docs/macos12.md)。

### macOS 12 上用不了的功能

- **Arc Max 的本机 AI 功能**（Ask on Page、Tidy Tabs 等）：它们依赖 Apple Intelligence，需要 macOS 15.1 及以上。
- **Library ▸ Media** 已关闭，入口改为打开 Downloads。

## 新增功能：网络隐私

目标是一个**固定、一致、不泄漏真实 IP** 的上网环境，而不必把账号和 cookie 交给第三方指纹浏览器。
新功能都不是 Arc 原有的，默认关闭或保持原样，需要手动开启。

### 每个 profile 独立代理

**设置 → Profiles →（选中一个 profile）→ Network → Proxy**

- 三种选择：**macOS Settings**（跟随系统代理，默认）、**No Proxy**、**Proxy Server…**（指定服务器）。
- 支持 HTTP、HTTPS、SOCKS4、SOCKS5，并识别代理商常给的几种写法：
  `socks5://host:port`、`http://user:pass@host:port`、`user:pass@host:port`、`host:port`、`host:port:user:pass`。
- 设置写入这个 profile 自己的 Chromium 偏好，下次启动时在第一个页面加载前就已生效。
- **新建的 profile 可以先设代理、再打开第一个网页**：在设置里选中它就行，不需要先开一个页面。
- **代理断了就断网**：页面直接失败（`ERR_PROXY_CONNECTION_FAILED`），不会退回直连而暴露真实 IP。
  只有本机回环地址不经过代理，这是 Chromium 的固定行为。
- **代理密码存在 macOS 钥匙串**（服务名 `Cra Proxy`），不写进任何配置文件或日志。
  Cra 会先用自己的一次请求登录代理；因为 Chromium 的代理登录缓存是整个 profile 共用的，之后网页直接通过，
  不会弹 Chrome 的登录框。启动时恢复的标签页和无痕窗口的第一个页面会等这次登录，最多 10 秒。
  代理比 Cra 晚启动时，Cra 每 10 秒再试一次，连上后自动登录。
- **只填了地址、没填密码也没关系**：代理需要密码时，Cra 自己问一次，等代理确认接受后存进钥匙串，
  以后启动和无痕窗口都不再询问。填错了会说明原因并再问；代理商换了密码，Cra 会发现旧密码失效并请你输入新的。
  选了 **Not Now** 就不再打扰，直到下次启动。设置里的 **Password** 一行随时能看到有没有存密码、是否还有效。
- **更新 Cra 之后密码还在**：没有开发者签名的构建，在 macOS 眼里每次更新都是另一个程序，读旧密码前系统会问一次。
  不同意也没关系，Cra 会再问你一次并重新保存。
- **不只是普通标签页**：这个 profile 的容器标签页、用 Safari 引擎打开的页面、搜索建议和站点图标都走同一个代理。
  Safari 引擎接不了的代理（HTTPS、SOCKS4、PAC 脚本），页面就留在 Chromium 里打开。由扩展设置的代理也算这个 profile 的代理。
- 同一个 profile 下的所有 Space 共用一个代理和一个环境。要不同身份，就把 Space 放到不同的 profile 上。

### WebRTC 防泄漏

修掉了上游的一个泄漏：原来的 WebRTC 策略只隐藏内网地址，但 STUN 请求走 UDP、绕过 HTTP/SOCKS 代理，
网页能从 STUN 的回应里读到真实公网 IP。

- 现在每个 profile 按**自己实际生效的代理**判断：在代理后面（包括 Clash、Surge 一类工具设置的 macOS 系统代理），
  WebRTC 只走代理（`disable_non_proxied_udp`）；没有代理时保持原来的行为。
- 代理一变就重新判断，在页面能用到之前完成。
- **设置 → Privacy → Exit IP → Keep WebRTC behind the proxy**：无论有没有检测到代理都强制只走代理，
  适合代理设在路由器上、Cra 看不到的情况。代价是需要 UDP 的视频通话可能连不上。

### 出口 IP 显示

**设置 → Privacy → Exit IP → Show the exit IP in the menu bar**

- 菜单栏显示当前 Space 所属 profile 的出口：国旗 + IP。点开可以看到位置、网络（ASN）、时区、当前代理、
  WebRTC 状态，并能复制 IP、立即重新检测。
- 查询**通过这个 profile 自己的代理**发出，看到的就是网站看到的地址。菜单栏显示时每 5 分钟查一次，
  只用于匹配时区时每 15 分钟一次；代理或网络一变立即再查。走同一条线路的几个 profile 只查一次、共用结果。
- 查不到时间隔逐步拉长，最长一小时；查询服务说“问得太多”（HTTP 429）时，一开始就等 15 分钟。
  连续两次完全没有回应，图标才变红；查询服务有回应但不给结果，说明线路是通的，图标保持不变，菜单里会写明原因和下次查询的时间。
- 查询服务可选 ipinfo.io（默认）、ipapi.co、ipwho.is、ifconfig.co、ipify。查询服务只能看到出口 IP，
  这个地址每个网站本来就看得到。
- 日志里只记录"出口变了 / 查询失败"，不写 IP 本身。

### 时区匹配

**设置 → Privacy → Exit IP → Match the time zone to the exit IP**

- 网页看到的时区（`Date`、`Intl`）换成出口 IP 所在地的时区，嵌入的其他网站、各种 Worker 和无痕窗口也一样，
  避免"美国 IP、上海时区"这种一眼就能看出的矛盾。
- 每个 profile 用自己出口的时区；已打开的页面立即生效。
- 记住每个 profile 上一次的出口，启动时恢复的标签页一开始就是对的时区。

### 隐私检查

**设置 → Privacy → Exit IP → Privacy check**

- 按一下 **Check**，列出网站能从当前 Space 看出什么：出口 IP 和位置、代理是否真的在用、时区、首选语言、WebRTC、DNS。
- 每一项都有结论。对不上的那一项旁边有按钮，按一下就去改；首选语言不是当地的常用语只算提示，不算错误。
- 只在按下按钮时查一次，用的就是上面的出口 IP 查询服务。30 秒没有回应就如实写“没有回应”。

### 网站扣下的文件自动补齐

有些网站用 Cloudflare 防护：新访客的页面放行，样式表和脚本却先扣下，等页面里的校验通过才给。
页面因此没有排版或缺按钮，而它自己不会再去要。无痕窗口每次都是新访客，最容易遇到。

- Cra 看到这种回应（`cf-mitigated: challenge`），会等网站自己的校验通过，再把页面重新加载一次。
- 已经在页面里点过或输入过、页面是提交表单得到的、正在放声音或录制时，不会重新加载。
- 同一个网站 10 分钟内最多两次。一直不放行的网站就保持原样。Cra 不替你回答任何校验。

### 已知限制

- **带密码的 SOCKS5 代理用不了**：Chromium 不支持 SOCKS 认证。多数代理商同时提供同地址、同账号的 HTTP 入口，那个可以用。
- **HTTP 代理协议本身是明文**：发给代理的请求会带上目标域名和账号（网页的 HTTPS 内容仍是加密的）。
  代理商提供 `https://` 入口时，优先用它。
- **Chromium 的后台请求**（组件更新、安全浏览名单等）走全局的系统网络通道，跟随 macOS 系统代理，
  不走 profile 设的代理；Cra 自己的更新检查和拦截列表下载也一样。这些请求网站看不到。
- **几个 profile 同时打开、时区又不同时**，页面本身的时区是对的，嵌入的其他网站和 Service Worker 读到的仍是这台 Mac 的时区。
- **用 Safari 引擎打开的页面**不做时区匹配。
- 没有做硬件指纹（canvas、WebGL、字体）伪装。在一台真实的 Mac 上保持真实、固定的指纹，比伪装更不容易露馅；
  而且未打补丁的 CEF 也做不到原生级伪装。

## 从源码构建

本地需要 Xcode 16.4 或更新。macOS 12 上的 Xcode 13 编不了这个项目，
所以本分支的构建都在 GitHub Actions 上完成：推送到 `macos12` 分支即可触发，产物和测试结果都在 Actions 页面。

在较新的 Mac 上也可以本地构建：

    CRA_ENGINE=cef CRA_ALLOW_STOCK_CEF=1 scripts/build.sh release

（CEF 的下载地址和校验值见 workflow 文件。）

## 测试

- **CraCore 单元测试**：CI 在构建之后运行，包括新增的 `ProxySettingTests`（代理解析、WebRTC 策略判断）和
  `ExitIPTests`（各查询服务的返回解析、离线判断、时区选择、查询的频率和退避）、`ProxySignInTests`（什么时候登录、
  什么时候询问密码）和 `HeldBackFilesTests`（被扣下文件的页面什么时候重新加载）。
- **钥匙串**：`scripts/test-proxy-keychain.sh` 用两个签名不同的程序模拟更新前后的 Cra，在临时钥匙串里检查密码的保存、读取和删除。
- **场景测试**：用已构建的 App 在本机跑，不需要屏幕录制权限：

      CRA_APP=/path/to/Cra.app scripts/scenario.sh proxy-exit-ip

  `proxy-exit-ip` 把测试用的本地服务器当成 HTTP 代理，从头到尾验证一遍：WebRTC 策略切换、页面经过代理、
  通过代理查出口 IP、时区覆盖、代理密码登录，以及代理断开时页面失败而不是直连。
  同类的还有 `proxy-password`（询问、填错、无痕、重新启动）、`proxy-new-profile`、`proxy-launch`、`proxy-every-request`、
  `exit-ip-one-lookup`、`privacy-check`、`held-back-files` 和 `held-back-files-limits`。
- **macOS 12 专项检查**：GitHub 没有 macOS 12 的机器，只有在这个系统上才看得出来的问题用一条命令在本机检查，约一分钟：

      scripts/macos12/check.sh /path/to/Cra.app

  它启动一个一次性的副本（独立的数据目录，不抢键盘和前台），量真实像素和真实菜单：红绿灯、标题栏按钮、右键菜单、
  窗口和对话框的四角、View Library 的动画帧数等。

## 致谢与许可

基于 Victor Kildahl 的 [Cra](https://github.com/crabrowser/cra)，按 [MIT 许可](LICENSE)使用和修改。
本分支与上游作者无关，问题请在本仓库提出，不要报到上游。
