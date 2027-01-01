# Voice Buddy

> **100% 本地运行的开源 macOS 语音输入搭子 · MIT License · 零数据上云 · 隐私安全**
>
> 🌐 **官方网站**：[https://myvoicebuddy.com](https://myvoicebuddy.com)  
> 📦 **最新版本**：[GitHub Releases (Latest)](https://github.com/zfdang/voice-buddy/releases/latest) · 适用于 Apple Silicon (M1 及后续芯片) · macOS 15.0+  
> 📄 **开源协议**：[MIT License](LICENSE) · 全部源码、测试与站点统一开源在 [`zfdang/voice-buddy`](https://github.com/zfdang/voice-buddy)

Voice Buddy 是一款基于 **MIT 协议开源**、从底层遵循「本地优先（Local-First）」哲学打造的 macOS 极速语音输入工具。无论是在微信、飞书、文档、浏览器还是终端中，长按快捷键说话，松手即可直接在当前光标位置自动完成端侧转写、大模型智能润色并键入文字。

全部语音识别与文本润色均在 Apple Silicon 芯片本地完成，音频和文字绝不离开你的 Mac，全部 Swift 源码均在 GitHub 公开可审计。

<img src="docs/images/00_recording_overlay.png" width="512" alt="Voice Buddy 听写浮窗" />

听写浮窗显示录音状态、音量和实时转写。文字超过两行时，浮窗向上展开。超过三行后，文字向上滚动，始终显示最新三行。打开「设置 → 通用 → 听写浮窗」，可以调整外观、字号、位置和底部间距。点击「预览浮窗」即可查看效果，无需录音。

---

## 🌟 核心特色

### 1. 100% 本地模型端侧推理 · 开源透明可审计（核心主打）
- **MIT 完全开源可审计**：从麦克风音频采集、端侧模型推理到文本注入与剪贴板标记，全部源码公开在 GitHub，每一处隐私与网络边界皆可验证。
- **零数据上云**：麦克风音频流仅在 Apple Silicon 统一内存中流转，全程离线计算。在飞行模式、无网络环境下依旧 100% 顺畅工作。
- **零录音留存**：本地模型（Qwen3-ASR / Cohere Transcribe 2 / Whisper / SenseVoice）全程在内存中处理音频；仅在使用系统原生 Apple Speech 时会短暂写入临时 WAV 文件并在识别结束后立即删除，绝不保留历史录音。
- **零 API 费用与额度焦虑**：无需配置 OpenAI、DeepSeek、百度等云端 Key，无需按字按次扣费，下载或自行编译即可免费使用。
- **密码框拦截与剪贴板防护**：焦点移入密码输入控件时自动拦截，防止敏感信息误注入；剪贴板写入自带 `org.nspasteboard.ConcealedType` 与 `org.nspasteboard.TransientType` 瞬态隐私标记，不污染 Raycast、Paste、Maccy 等剪贴板历史工具。

### 2. 语音识别 + 本地智能整理润色（双重效果对比）
- **声学识别与端侧智能协同**：说话时不可避免的口癖、倒装与停顿，毫秒级消除“嗯、啊、那个、就是说”等语气词，自动规范标点、修整语法。
- **全新「结果」中心与双列对比**：
  - 直观对比「原始语音识别结果」与「AI 整理润色结果」。
  - 支持多档位重选测试（Test）、一键复制，或直接再次插入到当前应用光标处。
- **五档文字整理力度自由切换**：
  - **原文直出（Original）**：纯声学识别结果直出，不加载文本模型，零额外开销。
  - **轻度规整（Light，默认推荐）**：纯本地确定性规则清洗，规范多余空格与逗号孤立口癖词，保护原始语意与改口历史，零模型内存开销与毫秒级即时响应。
  - **适度优化（Moderate）**：由轻量端侧大模型补全标点、修剪语病，严密保留原句原意。
  - **深度润色（Deep）**：由端侧大模型深度梳理语句结构与倒装，使书面表达更加流畅得体。
  - **结构总结 / 专业重构（Professional Rewrite）**：自动提炼口语核心要点，分条列项排版，适合会议纪要与长篇构思。

### 3. 本地语音识别（5 类引擎，7 个选项）

以下按主分支列出。v1.10.0 尚未包含两款 Cohere 模型和「光标上下文采集」。

- **Qwen 3 ASR 0.6B** (MLX 8-bit · 960 MB)：轻量高速日常首选，中英混说准确，默认内置 120+ 开发者 / Git / AI 术语上下文增强。
- **Qwen 3 ASR 1.7B** (MLX 8-bit · 1.7 GB)：高精旗舰，适合长句、专业学术与复杂代码术语听写，同样内置开发者术语上下文增强。
- **Cohere Transcribe 2 Nano**（MLX 8-bit · 约 510 MB）：适合日常多语听写和中英混说，预计占用约 1.2 GB 统一内存。
- **Cohere Transcribe 2 (2B)**（MLX 8-bit · 约 2.2 GB）：适合环境嘈杂或距离麦克风较远的场景，预计占用约 2.6 GB 统一内存。
- **Whisper Large v3 Turbo** (CoreML · 980 MB)：全球 90+ 语言全覆盖，专业多语言与纯英文首选，支持 Apple Neural Engine (ANE) 硬件加速。
- **SenseVoice Small** (CoreML · 230 MB)：30~80ms 极速瞬间响应，中英粤日韩五语首选，超低显存开销。
- **Apple Speech** (系统原生 · 0 MB)：依赖 macOS 系统「听写」开启，0 磁盘占用，免下载即刻可用。

两款 Cohere 模型都支持自动识别 14 种语言，包括中文、英语、日语、韩语和多种欧洲语言。Voice Buddy 在识别时使用 Clean 模式，即使选择「原文直出」，转写结果也可能已经去掉了口癖。

「光标上下文采集」默认关闭，仅适用于 Qwen3-ASR 和 Apple Speech。开启后，应用会在本机读取光标附近的文字，帮助识别人名等专有名词。在部分不可编辑的界面中，也可能读取当前窗口的可见标签。密码框会被跳过。

### 4. 4 款分级本地文本模型矩阵
- **Qwen 3.5 0.8B (INT5)**（494 MB）：极速轻量，显存占用极低，日常快速听写与标点整理首选。
- **Qwen 3.5 0.8B (INT8)**（763 MB）：高精量化，表达更加严谨细腻，适合正式长文与重写润色。
- **Qwen 3 1.7B (4-bit)**（923 MB）：逻辑进阶，Dense 架构，倒装句理顺与口语重构更自然，理解力强。
- **Qwen 3 4B (4-bit)**（2.26 GB）：深度重写与旗舰级指令遵循，深度段落逻辑重构与书面文风润色。

### 5. 为 macOS 深度定制的输入体验
- **跨应用光标直入与粘贴保护**：全局系统级唤醒，无需切换应用窗口；若遇无法直接输入的特殊控件，自动保留在剪贴板并提示一键 `Cmd+V` 粘贴。
- **全局快捷键**：在任意应用中按下 `⌃⇧V`（`Ctrl+Shift+V`）开始听写。可在「设置 → 通用」中更换组合键。
- **智能自动检测麦克风（Auto Detect Microphone）**：实时检测活跃硬件麦克风信号并自动路由，切换外接麦、耳机或笔记本内置麦无需频繁手动改设置。
- **120+ 开发者术语增强（Qwen3-ASR）**：覆盖 Git/GitHub 工作流、Swift/macOS、前后端语言、基础设施协议与 AI 工具链高频术语，显著降低技术名词同音误识。
- **智能背景音乐暂停**：录音时通过 MediaRemote 与无障碍控制双层确定性验证管线，自动检测并暂停 Apple Music、IINA、Movist Pro、QuickTime 等背景播放器，松手后无缝恢复。
- **随按随消**：说话中途轻按 `Esc` 键即可即时放弃本次输入，不打扰当前节奏。

---

## 🚀 开始使用

> **升级后，单独按 Fn / 🌐 不再启动听写。** Voice Buddy 会使用你之前保存的全局快捷键。如果没有设置组合键，默认使用 `⌃⇧V`（`Control + Shift + V`）。可在「设置 → 通用 → 全局快捷键」中查看或更改。原有的按住说话或按键切换录音模式保持不变。

1. **定位光标**：将光标放在任意需要输入文字的位置（如聊天框、文档、浏览器或终端）。
2. **长按说话（默认模式）**：
   - 按住全局快捷键（默认 `⌃⇧V` / `Ctrl+Shift+V`，可在设置中自由修改）开始说话，屏幕底部浮现流式听写指示器。
   - 说话结束时**松开按键**，系统自动完成端侧识别与本地大模型整理，并将文字直接插入到光标所在处。
3. **随时取消**：
   - 录音过程中轻按 `Esc` 键，即可立即丢弃本次录音。
4. **按键启停模式**：
   - 如果习惯按一下开始、再按一下结束，可在通用设置中切换为「全局快捷键模式 → 按键切换录音」。

---

## 💻 下载与安装

运行 Voice Buddy 需要 **macOS 15.0 或更高版本**以及 **Apple Silicon（M1 / M2 / M3 / M4 系列芯片）**。

| 交付形式 | 下载渠道 | 说明 |
| :--- | :--- | :--- |
| **官网镜像直链 (推荐)** | [myvoicebuddy.com](https://myvoicebuddy.com) | 提供最新版本的 DMG 安装镜像与 ZIP 包直链下载 |
| **GitHub Releases** | [Latest Release](https://github.com/zfdang/voice-buddy/releases/latest) | 包含最新 `Voice-Buddy-v*-macOS.dmg`、`Voice-Buddy-v*-macOS.zip` 与 `SHA256SUMS.txt` |

### 首次配置步骤
1. 打开应用，按引导授予「麦克风」权限（用于录音）与「辅助功能」权限（用于自动向光标处键入文字）。
2. 在「语音识别」设置中，选择并下载一款本地模型。若已开启 macOS「听写」，也可以直接选择 Apple Speech。
3. 模型下载完成后，所有后续录音、识别与润色即可**100% 离线脱网运行**。

---

## 📸 软件界面预览

原生 macOS 分组侧边栏界面，模块清晰，操作跟手：

| 通用设置与五档润色 | 识别结果与多级测试 |
| :---: | :---: |
| ![通用设置](docs/images/01_settings_general.png) | ![识别结果对比](docs/images/06_settings_results.png) |

| 多引擎语音识别模型 | 4 款分级端侧文本大模型 |
| :---: | :---: |
| ![语音识别模型](docs/images/02_settings_speech_model.png) | ![文本大模型](docs/images/03_settings_text_model.png) |

---

## 🛠️ 从源码构建与开发 (Building from Source)

### 系统与环境要求
- macOS 15.0 (Sequoia) 或更高版本
- Apple Silicon（arm64，M1 及后续芯片）
- Xcode 26+（Swift 6.2+，支持 Metal 工具链）

### 运行单元测试

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

### 本地编译与打包

提供开箱即用的一键构建脚本 `./build.sh`（或 `scripts/build.sh`），会自动检查 Xcode 依赖环境；签名时优先匹配 `"Voice Buddy Local Development"` 开发证书，未匹配时默认回退为 ad-hoc（`-`）签名（如需指定 `Developer ID Application` 等证书，请通过 `-s "<身份>"` 或环境变量 `VOICE_BUDDY_SIGN_IDENTITY` 显式传入），并将打包产物输出至 `dist/` 目录：

```bash
# 一键编译 Release 版本并完成本地签名（产物输出至 dist/Voice Buddy.app）
./build.sh

# 编译完成后直接在 macOS 中启动运行
./build.sh --open

# 调试版本快速构建
./build.sh --debug

# 编译 Release 版本并打包 .dmg、.zip 及 SHA256 校验文件
./build.sh --package

# 指定自定义版本号并打包
./build.sh -v 1.8.1 --package
```

构建产物输出至 `dist/` 目录：
- `dist/Voice Buddy.app`（默认应用 Bundle）
- 带 `--package` 时额外生成 `.dmg`、`.zip` 与 `SHA256SUMS.txt` 用于分发。

---

## 🔄 版本提醒与手动更新

Voice Buddy 默认在启动时及运行期间每隔 24 小时检查一次新版本。菜单栏图标旁的小圆点表示有新版本，后台不会下载或安装更新包。

- 打开「设置 → 关于」查看当前版本到可用版本之间的每次正式发布，按时间倒序阅读功能变化和修复说明。点击版本号可打开对应的 GitHub 发布页。
- 点击「更新至…」并在 Sparkle 窗口中确认后才会下载安装包。校验签名后，选择「安装并重新启动」完成更新。
- 关闭「有新版本时提醒我」即可停止定期检查，仍可随时点击「检查更新」。
- [更新源](https://myvoicebuddy.com/appcast.xml) 提供版本和安装包签名。[版本记录](https://myvoicebuddy.com/updates.json) 仅用于展示，加载失败时仍可查看 GitHub 改动并手动更新。

---

## 🔒 隐私与安全承诺

Voice Buddy 是一款从架构底层遵循本地优先（Local-First）原则的开源生产力工具：
- **音频零留存**：本地模型音频流仅在内存中推理处理；使用 Apple Speech 时短暂写入系统临时 WAV 并在识别完成后即刻删除，绝不留存录音或上传云端。
- **文字绝不上云**：语音转写与 AI 整理的文字完全由本地芯片运行的大模型生成，不与任何外部服务器通信。
- **系统安全防范**：输入焦点进入密码框时自动拦截，剪贴板写入自带瞬态标记保护历史隐私。

---

## 📚 项目文档 (Documentation)

完整文档导航请参阅 [docs/README.md](docs/README.md)：
- [CONTRIBUTING.md](CONTRIBUTING.md) — 贡献指南、分支与 Conventional Commits 规范
- [SECURITY.md](SECURITY.md) — 安全策略、隐私设计边界与漏洞报告方式
- [docs/repository-governance.md](docs/repository-governance.md) — 仓库治理、CI/CD 与发布流程规范
- [docs/media-playback-control.md](docs/media-playback-control.md) — 媒体播放暂停与恢复双层验证架构
- [docs/dependencies.md](docs/dependencies.md) — SwiftPM 依赖清单与版本约束

---

## 📄 开源协议 (License)

本项目基于 [MIT License](LICENSE) 开源；参与贡献请参考 [CONTRIBUTING.md](CONTRIBUTING.md)，安全漏洞报告请参见 [SECURITY.md](SECURITY.md)。

---

## 💬 反馈与交流

- **官方网站**：[https://myvoicebuddy.com](https://myvoicebuddy.com)
- **开源仓库**：[github.com/zfdang/voice-buddy](https://github.com/zfdang/voice-buddy)
- **问题反馈**：[GitHub Issues](https://github.com/zfdang/voice-buddy/issues)
- **安全报告**：[GitHub Security Advisories](https://github.com/zfdang/voice-buddy/security/advisories/new)
- **遥控搭子**：[remote.zfdang.com](https://remote.zfdang.com)
