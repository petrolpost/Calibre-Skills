---
name: "calibre-library"
description: "Manages the Calibre library with calibredb. Invoke when user asks to list, search, add, remove, export, or inspect books in the Calibre library database."
---

# Calibre Library

面向 Calibre 数据库（record）级别的操作：检索、列举、导入导出、以及需要“写前快照 + 写后验证”的安全更新。

## 入口与依赖
- 配置：从工作区根目录读取 `calibre-config.json`（必要时允许 `calibre-config.local.json` 作为本机覆盖），解析 `calibreRoot / cliPathRel / libraryPathRel`。
- 环境隔离：执行任何 Calibre CLI 前设置 `$env:CALIBRE_CONFIG_DIRECTORY = Join-Path $calibreRoot 'Calibre Settings'`。
- 编码：Windows 下统一 UTF-8 输出，验证以 `list --for-machine` + `ConvertFrom-Json` 为准。

## 操作原则（最小集）
- 先读后写：先用结构化读请求定位候选集，最终写入必须绑定明确 `id`。
- 七阶段事务：`environment gate` → `conflict gate` → `resolve ids` → `snapshot` → `normalize intent` → `mutate` → `verify`。
- 不强杀进程：发现 Calibre 正在占用库时，优先报告或走 Content Server HTTP fallback（可用时）。
- 外接盘预热：库在移动磁盘上时，先对 `metadata.db` 做轻量访问并允许一次短重试。

## 详细约束（权威）
请以工作区根目录的 [CLAUDE.md](file:///e:/Calibre/Calibre/Calibre%20Portable/CLAUDE.md) 为准（包含完整事务模板、失败处理、字段语义、以及脚本注册规范）。
