# Capability Map: FluxPace V2+ Long-Term Roadmap

> Status: Proposed (Phase 0 — awaiting human review & build-order approval)
> Parent PRD: [SPEC.md](../SPEC.md)

## Overview

本能力地图将 FluxPace 的 V2 / V3 远期规划拆解为 **11 个高内聚、可独立测试与交付的模块**。依赖方向严格为无环单向图（DAG）：所有跨端与客户端能力首先建立在零 `AppKit` 耦合的 `core-crossplatform` 基础库之上。

待你审核确认本模块边界与构建顺序后，我们将按需对优先推进的模块在 `spec/` 目录下逐一生成独立规格文件（例如 `spec/SPEC-core-crossplatform.md`、`spec/SPEC-ios-companion.md`）。

## Module Capability Table

| Module id | Phase | Responsibility | Depends on | Target Spec |
|---|---|---|---|---|
| `core-crossplatform` | V2.0 (Core 已完成) | 剥离 `FluxPaceCore` 中的仅 macOS 依赖（`AppKit` 链接、条件编译 `CloudDocs`），支持 macOS + iOS 平台声明编译与单测 | — | `spec/SPEC-core-crossplatform.md` |
| `intel-mac-compat` | V2.0 (已完成) | 新增 `x86_64` / `lipo` Universal Binary (`arm64 + x86_64`) 构建打包流程与 `.github/workflows/ci.yml` 交叉编译检查 | — | `spec/SPEC-intel-mac-compat.md` |
| `sync-engine` | V2.0 (短期版已完成) | `NSFileCoordinator` 协调读写 + `SyncMerger` LWW 冲突合并（已交付）；CloudKit 私有库增量实时同步（待开发者账号） | `core-crossplatform` | `spec/SPEC-sync-engine.md` |
| `ios-companion` | V2.0 | iOS / iPadOS 原生客户端（Liquid Glass）：今日时间轴、周课表、移动端文字/拍照速记、Live Activities 灵动岛计时与锁屏小组件 | `core-crossplatform`, `sync-engine` | `spec/SPEC-ios-companion.md` |
| `voice-capture` | V2.1 | 全局快捷键按住说话 / 语音速记（端侧 `Speech` 或本地 Whisper / AI 音频转写），零摩擦转待办并排期 | `core-crossplatform` | `spec/SPEC-voice-capture.md` |
| `clipboard-file-hub` | V2.1 | 剪贴板全文历史检索 + 截图/PDF/发票拖拽与监听语义重命名、标签提取及自动文件夹归档（含撤销栈） | `core-crossplatform` | `spec/SPEC-clipboard-file-hub.md` |
| `lms-connectors` | V2.2 | 学业与教务平台插件化协议（扩展 Canvas / Google Classroom / Moodle / Blackboard），支持单双周自动轮换、假期调休覆盖与状态回写 | `core-crossplatform` | `spec/SPEC-lms-connectors.md` |
| `adaptive-scheduler-v2` | V2.2 (提前前移已完成) | 提前完成顺势前移重排（已交付）；时间轴画布直接拖拽调整/锁定块、任务前后置依赖链、按星期×科目细化精力曲线、macOS Focus Mode 联动与番茄钟节律 | `core-crossplatform` | `spec/SPEC-adaptive-scheduler-v2.md` |
| `on-device-ai` | V3.0 | 接入 Apple `_FoundationModels`（Apple Intelligence）免 Key 端侧推理；以及用户显式触发/低频隐私可控的本地屏幕上下文回溯检索 | `core-crossplatform` | `spec/SPEC-on-device-ai.md` |
| `knowledge-integrations` | V3.0 (已交付) | Apple Reminders 双向同步、Obsidian `FluxPaceTasks.md` `- [x]` 双向待办勾连，以及每日学业 DDL 与高效时段简报汇总 | `core-crossplatform`, `sync-engine` | `spec/SPEC-knowledge-integrations.md` |
| `distribution-pipeline` | V3.0 | Developer ID 签名公证（`notarytool`）、定制 DMG 安装包、Sparkle 应用内自动更新与 GitHub Actions CI/CD 自动化双版本构建 | `intel-mac-compat` | `spec/SPEC-distribution-pipeline.md` |

## Dependency Graph & Build Order

```text
                        ┌──────────────────────┐                        ┌──────────────────┐
                        │  core-crossplatform  │                        │ intel-mac-compat │
                        └──────────┬───────────┘                        └────────┬─────────┘
         ┌────────────┬────────────┼────────────┬────────────┬────────────┐      │
         ▼            ▼            ▼            ▼            ▼            ▼      │
  ┌─────────────┐ ┌─────────┐ ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌──────────────┐
  │ sync-engine │ │  voice  │ │clipboard │ │   lms    │ │adaptive  │ │ on-device-ai │
  └──────┬──────┘ │ capture │ │ file-hub │ │connectors│ │sched v2  │ └──────────────┘
         │        └─────────┘ └──────────┘ └──────────┘ └──────────┘             │
         ├─────────────────────────┐                                             │
         ▼                         ▼                                             ▼
  ┌───────────────┐      ┌──────────────────────┐                       ┌───────────────────────┐
  │ ios-companion │      │knowledge-integrations│                       │ distribution-pipeline │
  └───────────────┘      └──────────────────────┘                       └───────────────────────┘
```

- **Recommended Build Order**：
  1. **Wave 1 (V2.0 跨端与架构兼容基座)**: `core-crossplatform` → `sync-engine` → `ios-companion`；`intel-mac-compat`（可与跨端并行推进，先让校内/外部 Intel Mac 用户用上）
  2. **Wave 2 (V2.1 并行无互相依赖)**: `voice-capture` / `clipboard-file-hub`（可独立开发、独立上线）
  3. **Wave 3 (V2.2 学业与排期深化，并行)**: `lms-connectors` / `adaptive-scheduler-v2`
  4. **Wave 4 (V3.0 生态与工程化，并行)**: `on-device-ai` / `knowledge-integrations` / `distribution-pipeline`
