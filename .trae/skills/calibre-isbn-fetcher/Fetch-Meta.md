# Fetch-Meta.ps1

## 📌 功能简介
`Fetch-Meta.ps1` 是一套高度可复用的参数化脚本，专为 `calibre-isbn-fetcher` 技能而设计。它利用 Calibre 的内置抓取工具联网获取指定 ISBN 的图书元数据。

## 🎯 解决痛点
取代了每次遇到不同 ISBN 都要重新生成、硬编码大量执行脚本的做法。AI Agent 或用户可以通过传递简单的参数（`-ISBN`）即可反复执行。

## ⚙️ 核心机制
- 自动解析运行环境：优先读取 `calibre-config.json`；若该配置不可用（例如路径不在本机/盘符不同），回退读取 `calibre-config.local.json`。
- 调用 `fetch-ebook-metadata.exe` 拉取 OPF：使用 `--isbn <ISBN> --opf` 输出到标准输出，再从输出中提取 OPF XML 并写入临时 `.opf` 文件（位于 `.trae/scripts/temp/meta_<ISBN>.opf`），以提高参数兼容性与稳定性。
- 安全提取标题、作者、出版社及原始 `comments` (简介) 和 `tags` (标签)。
- **降级机制**：即使遇到网络超时未能下载到 OPF，脚本也不会崩溃，而是输出一个空字段的 JSON 对象。后续 AI 可直接接管进行生成填补。

## 🚀 使用方法

**基本调用**
```powershell
.\.trae\skills\calibre-isbn-fetcher\Fetch-Meta.ps1 -ISBN "9787516827208"
```

**可选参数**
- `-DiagnosticsMaxLines <int>`：限制 `diagnostics` 输出行数（默认 80）；设为 `0` 表示不限制。

## 📋 预期输出格式
执行后，脚本将标准输出一段结构化 JSON：

```json
{
  "status": "success",
  "fetch_status": "fetched",
  "requires_confirmation": [],
  "diagnostics": [],
  "data": {
    "isbn": "9787516827208",
    "title": "书籍标题",
    "authors": ["作者名"],
    "publisher": "出版社名",
    "pubdate": "2023-01-01",
    "raw_comments": "这是抓取到的原始长篇大论简介...",
    "raw_tags": ["原标签1", "原标签2"]
  }
}
```

> **注意 1：** 该输出并非最终形态。收到此 JSON 后，Agent 应暂停脚本执行，将 `data.raw_comments` 与 `data.raw_tags` 提取出，按照 Prompt 模板要求使用 LLM 能力进行深度总结重写。
>
> **注意 2：** 当 `status = "fallback"` 时，`data.title`、`data.authors`、`data.publisher`、`data.pubdate` 等结构化字段可能为空；这些字段应视为待确认信息，不应被静默当作权威元数据写回数据库。

## ✅ 协作约定（避免脚本频繁变更）
- 优先按本文档的参数方式直接调用脚本，而不是临时改脚本逻辑来“适配一次性需求”。
- 若按文档调用失败（参数兼容、配置路径、输出不可解析等），先向用户报告失败现象与日志要点，并在用户确认后再修改脚本。
- 一旦修改了脚本行为（参数、输出字段、配置加载/回退策略等），需同步更新本文档对应段落。
