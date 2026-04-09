# Update-Meta.ps1

## 📌 功能简介
`Update-Meta.ps1` 是一套高度可复用的参数化脚本，专为 `calibre-json-updater` 技能而设计。它负责接收标准的 Calibre 兼容 JSON 数据，并在本地 Calibre 数据库中精准寻找对应的图书进行字段更新。

## 🎯 解决痛点
此前每次更新不同的图书，都需要重新编写硬编码了 JSON 内容的长篇执行脚本。现在只需传入 `-JsonData` 参数，即可完成“预热、防锁、更新、校验”的全自动七阶段安全写入流程。

## ⚙️ 核心机制
- **冲突锁检测与 HTTP 降级**：当 CLI 明确提示应通过内容服务器访问时，脚本会先探测 `http://127.0.0.1:8080/#Calibre_Library` 是否真实可连；只有探测成功才切换到 HTTP fallback，否则会先重试一次 CLI 直连。
- **自动外接盘预热**：对于文件系统级别的读取，继续执行 `Get-Item` 唤醒外部磁盘的策略，防止假死。
- **动态按需构建参数**：解析传入的 JSON，仅更新 JSON 中存在的字段，保证操作的最小影响面。
- **读后验证**：修改完成后，再次读取数据库返回验证前后的 `snapshot` 和 `final_state`。
- **配置文件回退**：优先读取 `calibre-config.json`；若该配置不可用（例如路径不在本机/盘符不同），回退读取 `calibre-config.local.json`。
- **ISBN 精准定位**：优先使用 `list --for-machine` 读取 `id,identifiers` 并严格匹配 `identifiers.isbn == <ISBN>` 来确定唯一记录；若匹配到多条会直接报错，避免误写到错误图书。

## 🚀 使用方法

**基本调用**
```powershell
$json = @"
{
  "isbn": "9787516827208",
  "title": "测试更新标题",
  "tags": ["标签1", "标签2"]
}
"@
.\.trae\skills\calibre-json-updater\Update-Meta.ps1 -JsonData $json
```

**可选参数（提升端到端效率/减少输出体积）**
- `-ReadProfile all|intent-only`：默认 `all`；设为 `intent-only` 时仅读取/验证本次更新涉及的字段（例如只改 tags 就不读取 comments）。
- `-OutputProfile full|lite`：默认 `full`；设为 `lite` 时会对长文本字段（例如 comments）做截断预览输出。
- `-MaxStringPreviewChars <int>`：`OutputProfile=lite` 时的截断长度（默认 240）；设为 `0` 表示不截断。

## 📋 预期输出格式
执行后，将以结构化的 JSON 输出操作状态：

```json
{
  "status": "success",
  "library_mode": "direct",
  "record_id": "123",
  "snapshot": {
    "id": 123,
    "title": "旧标题",
    "comments": "旧简介"
  },
  "intended_state": {
    "isbn": "9787516827208",
    "title": "测试更新标题"
  },
  "final_state": {
    "id": 123,
    "title": "测试更新标题",
    "tags": ["标签1", "标签2"]
  },
  "verified_fields": ["title", "tags"],
  "failed_fields": []
}
```

> **注意 1：** 当 `status = "no-op"` 时，说明目标字段已经与输入一致，脚本不会执行写入。
>
> **注意 2：** 当 `status = "verification_failed"` 时，必须检查 `failed_fields`，此时不能把本次操作描述为“更新成功”。
>
> **注意 3：** 当脚本遇到配置错误、搜索失败或库不可访问时，会返回 `status = "error"` 和 `message` 字段，而不是直接输出不可解析的异常文本。
>
> **注意 4：** 当 CLI 提示应改用 Web/Content Server 访问时，脚本不会盲目切换到 HTTP；它会先测试 Web 连通性，若未连通则回退并重试 CLI。

## ✅ 协作约定（避免脚本频繁变更）
- 优先按本文档的 `-JsonData` 传参方式直接调用脚本，而不是临时改脚本逻辑来“适配一次性需求”。
- 若按文档调用失败（ISBN 无法唯一定位、库锁/连接问题、输出不可解析等），先向用户报告失败现象与日志要点，并在用户确认后再修改脚本。
- 一旦修改了脚本行为（字段更新策略、ISBN 定位规则、配置加载/回退策略、输出结构等），需同步更新本文档对应段落。
