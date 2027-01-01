# Voice Buddy 仓库治理与分发规范 (Repository Governance & Release Policy)

> **版本**：2.1.0  
> **生效日期**：2026-12-01  
> **适用范围**：Voice Buddy 项目所有开发者、自动化流水线（CI/CD）及 AI 编程助理。

---

## 1. 架构定位与设计哲学

**Voice Buddy** 是一个基于 **MIT License** 完全开源的统一仓库（[`zfdang/voice-buddy`](https://github.com/zfdang/voice-buddy)），集成核心源码、自动化测试、项目文档、官方网站与安装包分发：

```mermaid
flowchart TD
    subgraph Repo["zfdang/voice-buddy (MIT Open Source)"]
        Code["核心源码 Sources/"]
        Tests["自动化测试 Tests/"]
        BuildConf["构建配置 Package.swift"]
        Scripts["打包/签名脚本 scripts/"]
        Docs["项目文档与规范 docs/"]
        Pages["官方网站 pages/ -> myvoicebuddy.com"]
        Appcast["Sparkle 升级描述源 appcast.xml"]
        Releases["GitHub Releases 挂载二进制产物 (.dmg, .zip)"]
    end

    Code --> BuildConf
    BuildConf --> Scripts
    Scripts -->|本地/CI 签名打包| Releases
    Scripts -->|维护更新源| Appcast
    Pages -->|GitHub Actions| WebSite["myvoicebuddy.com"]
```

### 1.1 核心组件与分工
- **代码与测试套件**：包含 100% 完整的 Swift 源码（`Sources/`）与单元/系统弹性测试套件（`Tests/`）。
- **开源治理与文档**：根目录包含 `LICENSE`、`CONTRIBUTING.md`、`SECURITY.md` 与 `README.md`，`docs/` 索引见 [`docs/README.md`](README.md)。
- **官方展示网站**：位于 `pages/` 目录，通过 `.github/workflows/deploy-pages.yml` 自动部署至 GitHub Pages 并绑定独立域名 `https://myvoicebuddy.com`。
- **Sparkle 自动更新与镜像分发**：
  - 根目录维护权威 `appcast.xml`，`pages/appcast.xml` 与 `pages/downloads/latest.json` 作为仓库内静态回退快照。
  - Sparkle 升级订阅源统一设置为 `https://myvoicebuddy.com/appcast.xml`。
  - 更新源内部 enclosure 下载直链优先指向 `https://myvoicebuddy.com/downloads/Voice-Buddy-*.zip`，确保各地区用户均可通过官网镜像高速稳定自动更新。
- **发布与部署自动化**：
  - 手动触发 `release.yml`（通过 Actions 页面输入 tag 或推送 `v*` tag），运行编译打包、Apple 代码签名、公证及 Sparkle 密钥验签，并将最新 `appcast.xml` 提交回 `main`。
  - 发布完成后自动触发 `deploy-pages.yml`（通过 `scripts/prepare-pages-update-feeds.sh` 与 `scripts/verify-pages-update-feeds.py`），将最新产物、`appcast.xml` 与 `latest.json` 同步到 GitHub Pages 产物并部署到 `myvoicebuddy.com`。
  - 部署时，`scripts/generate-update-history.py` 从 GitHub 全部正式发布生成 `updates.json`，供「关于」页显示跨版本记录。此文件不参与版本选择或验签，生成失败时仍可发布安装包。
  - 在 `scripts/update-highlights.json` 中以 PR 编号（如 `"#80"`）配置一对英文、中文说明，或以版本号（如 `"v1.11.0"`）配置多对说明覆盖整个版本。未配置时显示发布说明中的原文条目。

---

## 2. 核心红线与行为准则

1. **按需控制 CI 触发范围**：
   - `.github/workflows/ci.yml` 在合入/推送 `main` 分支，以及向 `main` 发起或更新**非 Draft PR**（`opened`、`synchronize`、`reopened`、`ready_for_review` 且 `draft == false`）时自动触发测试与构建验证（忽略仅涉及 `pages/**`、`docs/**`、`**/*.md` 的变更），同一 PR 新提交自动取消旧队列，并支持 `workflow_dispatch` 手动触发；Draft PR 期间跳过自动跑 CI，避免频繁草稿提交消耗 macOS runner 资源。
   - 发布工作流 `.github/workflows/release.yml` **仅允许**在打版本标签（`v*`）或手动 `workflow_dispatch` 时运行，严禁随每次 `push` 到 `main` 自动发版。
2. **绝对禁止直接 Push 到 `main` 分支 (严格遵守 PR 流程)**：
   - **严禁任何开发者或 AI 助理向 `main` 分支执行 `git push origin main`**。
   - 所有的新增功能、Bug 修复、工作流调整或文档更改，**必须**首先在独立的特性分支（如 `feat/...`、`fix/...`、`docs/...`、`chore/...`）上进行。
   - 必须通过 GitHub Pull Request 提交变更，由仓库所有者（用户）审查确认后再行合入主分支。
3. **保护 Sparkle 升级描述源 (`appcast.xml`) 完整性**：
   - `appcast.xml` 是用户客户端检查版本并手动升级的唯一凭证，任何版本更新必须确保 `sparkle:version`、`length` 和 EdDSA 签名的准确性。
