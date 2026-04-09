# Refresh-Meta.ps1

## 📌 功能简介
`Refresh-Meta.ps1` 是 `calibre-meta-refresh` 的可复用脚本，用于把“按 ISBN 检索图书是否存在 → 抓取元数据 → 更新 Calibre 库并验证”串成一次调用。

## 🎯 适用场景
- 你只有 ISBN，希望一条命令完成元数据刷新
- 你不希望手动串联 `calibre-isbn-fetcher` 与 `calibre-json-updater`

## ⚙️ 参数说明
- `-ISBN <string>`：必填，目标 ISBN。
- `-OutputProfile full|lite`：输出模式，默认 `full`。
  - `lite`：压缩输出并减少长文本细节。
- `-ReadProfile all|intent-only`：更新脚本读回策略，默认 `intent-only`。
- `-DiagnosticsMaxLines <int>`：抓取阶段 diagnostics 最大行数，默认 `40`。

## 🚀 使用方法

**基本调用**
```powershell
.\.trae\skills\calibre-meta-refresh\Refresh-Meta.ps1 -ISBN "9787115627094"
```

**推荐调用（更轻量）**
```powershell
.\.trae\skills\calibre-meta-refresh\Refresh-Meta.ps1 -ISBN "9787115627094" -OutputProfile lite -ReadProfile intent-only
```

## 📋 输出结构
脚本返回单个结构化 JSON，核心字段如下：
- `status`：`ok | not_found | error`
- `isbn`：输入 ISBN
- `record_ids`：命中的记录 ID 列表
- `fetch`：抓取结果（来自 `Fetch-Meta.ps1`）
- `update_json`：送入更新脚本的字段摘要
- `update`：更新与校验结果（来自 `Update-Meta.ps1`）

## ✅ 协作约定（避免脚本频繁变更）
- 优先按本文档参数直接调用脚本，不为一次性需求临时改逻辑。
- 若按文档调用失败，先向用户报告失败现象与日志要点，再在用户确认后修改脚本。
- 一旦修改了脚本行为（参数、输出、字段映射、调用链），需同步更新本文档。
