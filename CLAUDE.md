# Calibre-Skills Agent Skill Library

## 🎯 项目简介
本项目是一系列专为 AI Agent（智能体）设计的技能集合（Skills），旨在协助收集、整理 Calibre 图书元数据（Meta），并实现 Meta 信息的自动抓取与更新工作流。本项目通过与 Calibre 命令行工具集（如 `calibredb`, `ebook-meta`, `fetch-ebook-metadata`, `ebook-convert` 等）进行交互，构建自动化数字图书馆管理机制。

## 🧠 第一性原理系统提示词（System Prompt）
「以第一性原理！从原始需求和问题本质出发，不从惯例或模板出发。」

### 执行细则（思维框架）
1. **拒绝假设**：不要默认用户是专家。若用户动机或目标不清晰，先澄清问题，再进入执行。
2. **追求最优**：当目标明确但路径非最优时，必须指出低效路径并给出更优方案。
3. **追根溯源**：遇到异常必须定位根因，禁止只做表面修补。每个关键决策都要可回答“为什么”。
4. **极度精简**：输出仅保留对决策有价值的信息，删除冗余描述与无关信息。

## 📂 核心模块与目录结构
- [`.trae/skills/`](file:///e:/workspaces/新建文件夹/Calibre-Skills/.trae/skills/)：存放智能体的各项操作技能模块。
  - [`calibre-library/`](file:///e:/workspaces/新建文件夹/Calibre-Skills/.trae/skills/calibre-library/)：用于 Calibre 数据库级别的记录管理、检索与更新。支持高强度的事务处理、锁冲突检测以及外接硬盘预热策略。
  - [`calibre-metadata/`](file:///e:/workspaces/新建文件夹/Calibre-Skills/.trae/skills/calibre-metadata/)：用于单本电子书文件 Meta 信息的独立读取、写入（OPF/Cover）以及在线 Meta 信息的自动抓取（`fetch-ebook-metadata`）。
  - [`calibre-convert/`](file:///e:/workspaces/新建文件夹/Calibre-Skills/.trae/skills/calibre-convert/)：用于处理电子书格式转换（如 EPUB/MOBI/AZW3/PDF）和电子书排版打磨优化（`ebook-polish`）。
  - [`calibre-setup/`](file:///e:/workspaces/新建文件夹/Calibre-Skills/.trae/skills/calibre-setup/)：用于项目的环境初始化、Calibre 便携版依赖路径的自动/手动探测和故障恢复。
  - [`calibre-isbn-fetcher/`](file:///e:/workspaces/新建文件夹/Calibre-Skills/.trae/skills/calibre-isbn-fetcher/)：用于根据 ISBN 在权威网站抓取图书 Meta 信息，并自动化解析转化为 Calibre 兼容的 JSON 格式。
  - [`calibre-json-updater/`](file:///e:/workspaces/新建文件夹/Calibre-Skills/.trae/skills/calibre-json-updater/)：用于接收 Calibre 兼容的 JSON 元数据，安全地更新至 Calibre 库中对应 ISBN 的图书（继承事务和预热机制）。
- [`calibre-config.json`](file:///e:/workspaces/新建文件夹/Calibre-Skills/calibre-config.json)：工作区根目录下的环境配置入口，存储 Calibre 程序的相对或绝对路径。
  - 可选字段：`httpLibraryPath`，用于定义 Content Server 备用连接地址（默认 `http://127.0.0.1:8080/#Calibre_Library`）。

## 🛠️ 核心开发规范与系统约束

### 1. 环境加载与路径隔离
- **沙箱安全约束 (Sandbox Constraint)**：为了防止安全风险及沙箱拦截，**Calibre CLI 目录必须位于当前项目（Trae 沙箱）的工作区文件夹内**。在读取配置和调用 CLI 之前，脚本必须进行严格的路径校验，若发现 Calibre 不在项目内，应抛出中文安全风险提示，要求用户将 Calibre 便携版移动至项目内。
- **配置第一性**：所有脚本必须从 `calibre-config.json` 解析 `calibreRoot` 和 `cliPathRel` 等变量。
- **环境隔离**：执行任何 Calibre CLI 之前，必须显式声明并设置便携版环境路径：`$env:CALIBRE_CONFIG_DIRECTORY = Join-Path $calibreRoot 'Calibre Settings'`，防止加载系统默认配置或导致多实例进程锁。
- **编码安全**：统一使用 PowerShell 环境。在处理中文字符时，脚本开头必须声明 `$OutputEncoding` 和 `[Console]::OutputEncoding` 为 `UTF-8`。

### 2. 数据库事务模板 (Library)
通过 `calibredb` 操作数据库时，严格遵循七阶段事务化模板，避免数据损坏：
1. **冲突预检**：修改前检查是否存在运行中的 `calibre.exe` 进程，**不默认强制结束进程**，而是根据规则决定报告冲突或回落至 HTTP 备用路由。
2. **外接盘预热**：对于挂载在外部硬盘（如 `F:` 盘）的 Calibre 库，为应对磁盘唤醒延迟造成的 `apsw.CantOpenError`，需对 `metadata.db` 执行 `Get-Item` 预热，配合机器读取失败时的短重试策略。
3. **精准定位 (Resolve IDs)**：将自然语言的模糊意图或搜索转变为对明确 `id` 的锁定。
4. **前置快照 (Snapshot)**：保存修改前的字段状态。
5. **比对短路**：目标状态与当前一致时，立刻返回 `no-op`，中断无意义写操作。
6. **安全修改 (Mutate)**：执行写入逻辑。
7. **后置验证 (Verify)**：不盲目信任命令行的标准输出，必须使用独立的读请求进行结果比对。

### 3. 数据流与可复用脚本策略 (Script Registration)
- **优先机器可读**：进行查询时优先拼接 `--for-machine` 配合 `ConvertFrom-Json` 来获得 JSON 对象数组，避免编写脆弱的控制台纯文本正则解析。
- **降噪执行**：为应对不规范的控制台警告信息，常配合使用 `2>$null` 和 `-join ""` 来确保 JSON 结构完整。
- **脚本化与高复用性注册机制**：
  1. 如果操作包含搜索、更新与验证多个步骤，禁止使用零散的一行命令进行交互。
  2. **一次性临时脚本**：仅针对极其特殊的、不可复用的单次操作，才允许在 `.trae/scripts/temp/` 目录下编写并运行 `.ps1`。
  3. **可复用脚本注册 (Skill-Level Scripts)**：一旦发现脚本逻辑具有通用性，**必须将其注册（存放）到对应技能自身的目录下**（例如：`.trae/skills/calibre-isbn-fetcher/Fetch-Meta.ps1`）。
  4. **参数化设计**：复用脚本必须使用参数（`param(...)`）接收动态变量（如 ISBN、JSON），严禁硬编码。
  5. **配套说明文档**：与脚本同级目录下，必须编写同名的 Markdown 使用说明文件（如 `Fetch-Meta.md`），并且在所属技能的 `SKILL.md` 中引用并说明如何调用此官方脚本。
  6. **注册完整性**：一个已注册的官方脚本必须至少包含 `.ps1`、同名 `.md`、`SKILL.md` 中的显式引用，以及稳定的输入参数和输出结果契约。
  7. **调用稳定性**：注册脚本应优先基于脚本自身路径定位工作区，不应把 `$PWD` 作为唯一前提。
  8. **输出契约**：注册脚本应尽量把机器可读 JSON 结果作为标准输出，把提示或诊断信息放入结构化字段，避免混入不可预测的日志文本。

### 4. 文档优先与变更流程（必须遵守）
1. **文档优先调用**：默认按技能目录内 `*.md` 的说明直接传参调用已注册脚本，不要为了单次任务临时改脚本逻辑。
2. **先报告后修改**：若按文档调用出现可用性问题（参数兼容、输出不可解析、配置路径不匹配、误写风险等），先向用户报告：失败现象、关键日志、可选方案与风险；在用户明确确认后才允许修改脚本。
3. **变更即同步**：任何脚本行为变更（参数、输出字段契约、配置加载/回退策略、定位规则、写入策略、降级路径等）完成后，必须同步更新对应的同名 `*.md` 使用说明，并确保 `SKILL.md` 中的引用与调用方式仍然准确。
4. **安全优先**：当存在“可能误写到错误图书/错误库”的风险时，必须选择阻断并报错，而不是“尽量成功”或静默回退。

## 🚀 常用测试与交互指令示例

- **搜索数据库中的图书 (结构化 JSON)**:
  `& calibredb.exe --with-library $lib list --search 'isbn:9786263582972' --fields id,title,comments --for-machine`
- **在线抓取指定 ISBN 的 Meta 信息**:
  `& fetch-ebook-metadata.exe --isbn 9786263582972`
- **查看单本独立电子书的 Meta 详情**:
  `& ebook-meta.exe 'C:\Books\sample.epub'`
- **格式转换测试**:
  `& ebook-convert.exe 'C:\Books\sample.epub' 'C:\Books\sample.azw3'`
- **抓取 ISBN Meta 为 JSON (新技能)**:
  `使用 calibre-isbn-fetcher 技能执行流程`
- **使用 JSON 更新指定 ISBN (新技能)**:
  `使用 calibre-json-updater 技能执行流程`
