# Voice Buddy 文档中心 (Documentation Index)

**Voice Buddy** 是一款基于 **MIT 协议完全开源**、100% 本地端侧运行的 macOS 智能语音输入与文本润色工具。源代码、自动化测试、文档与官方网站均统一维护于 [`zfdang/voice-buddy`](https://github.com/zfdang/voice-buddy)。

---

## 1. 项目与社区文档 (Project & Community)

| 文档 | 说明 |
| :--- | :--- |
| [README.md](../README.md) | 项目总览、核心特性、模型矩阵、安装与从源码构建指南 |
| [CONTRIBUTING.md](../CONTRIBUTING.md) | 开发环境要求、分支与 Conventional Commits 规范、本地验证方法 |
| [SECURITY.md](../SECURITY.md) | 隐私边界、本地处理说明与安全漏洞私密披露流程 |
| [LICENSE](../LICENSE) | MIT 开源协议文本 |
| [AGENTS.md](../AGENTS.md) | 仓库目录规范与开发/发布红线约束 |
| [repository-governance.md](repository-governance.md) | 统一开源仓库治理、CI/CD 触发机制与 Sparkle 分发规范 |
| [dependencies.md](dependencies.md) | SwiftPM 依赖清单与版本升级约束快照 |

---

## 2. 技术架构与实现文档 (Architecture & Implementation)

| 文档 | 说明 |
| :--- | :--- |
| [media-playback-control.md](media-playback-control.md) | 录音时背景媒体播放暂停与恢复双层确定性验证架构（MediaRemote + Accessibility） |

---

## 3. 模型评测与实验记录 (Experiments & Evaluations)

| 文档 | 说明 |
| :--- | :--- |
| [refinement-prompt-experiments/README.md](refinement-prompt-experiments/README.md) | 通用文本润色提示词候选对比实验记录 |
| [refinement-repetition-penalty-evaluation.md](refinement-repetition-penalty-evaluation.md) | 本地润色模型 Repetition Penalty 参数评估记录 |

---

## 4. 早期调研与设计档案 (Historical Research & Design Archives)

> 以下文档保留自项目初期（2026-11-05）的原型设计与开源竞品调研阶段，供架构演进与历史对照参考；当前已实现功能与最新说明请以 [README.md](../README.md) 为准。

| 文档 | 说明 |
| :--- | :--- |
| [product-research-and-design.md](product-research-and-design.md) | 早期产品调研与 V1 设计方案草稿 |
| [references.md](references.md) | 行业标杆、底层引擎对比与产品演进路线图 |
| [research/README.md](research/README.md) | 第三方开源项目深度技术调研索引（MacWispr / VoiceInk / Voicetypr） |
| [ui/README.md](ui/README.md) | 早期 V1 静态 HTML 交互原型说明（对应 [ui/index.html](ui/index.html)） |
| [ui/model-integration.md](ui/model-integration.md) | 早期本地模型接入方案对照备忘 |
