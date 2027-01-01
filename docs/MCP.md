# J&P 的本地 MCP

应用包内的 `jp-mcp` 通过标准输入输出与客户端通信，通过当前用户的本地消息端口连接 J&P。无需本地 HTTP 服务。应用退出后无法读写。只应连接自己信任的客户端，授权读出的内容可能被该客户端发送到它自己的模型供应商。

## 能力与授权

| 任务 | 工具与约束 |
| --- | --- |
| 自检 | `capabilities_list` 无需授权，返回版本、工具名和 `appRunning` |
| 系统来源 | `system_status` 和 `system_refresh` 返回已选择来源与 Mac 最近读取时间。刷新可能仍在进行 |
| 提醒事项 | `task_list`、`task_create`、`task_update`、`reminder_set`。勾选用 `done: true`，撤销用 `done: false` |
| 日历 | `event_list`、`event_create`、`event_update`。读取选中周和前后各一周，以及今天 |
| 灵感 | `capture_create` 写入本地收集箱 |
| 外观 | `appearance_get`、`appearance_preview`、`appearance_apply`、`revision_restore` |
| 背景 | `background_targets`、`background_get`、`asset_import`、`background_preview`、`background_apply`。导入由用户在系统面板选择本地照片 |
| 卡片 | `card_get`、`card_preview`、`card_apply` 调整已有卡片标题、顺序和桌面显示 |
| 外部来源 | `source_list`、`source_preview`、`source_apply` 修改已连接来源的字段和展示方式。接口地址、令牌及响应内容不通过这些工具返回 |

读取按会话和功能范围请求确认，写入逐次确认。在设置里可撤销读取授权。不要批准无法确认来源的请求。客户端重启后是新会话。需要写入时传唯一 `requestID`，仅在同一会话内重试相同内容时复用。超时后先核对实际结果。

更新待办、日程时使用最近一次读取的 `id` 和 `revision`。时间使用含时区的 ISO 8601，例如 `2030-05-17T10:30:00+08:00`。单条完成状态单独提交。删除、重复记录的修改和带参与者的日程不开放给 Agent。

## 调整外观

先读 `appearance_get` 和 `background_targets`，然后用 `appearance_preview` 检查配置。预览只返回拟应用的配置。提交时把同一组字段和返回的 `revision`、新的 `requestID` 一起传给 `appearance_apply`。卡片和来源更新采用相同流程。

```json
{
  "displayName": "J&P",
  "primary": "#2463EF",
  "accent": "#9674FA",
  "backgrounds": [{"target": "global", "mode": "light", "color": "#F3F7FF"}]
}
```

单张卡片的 `target` 用查询返回的卡片 ID。图片使用 `asset_import` 返回的资源 ID，支持 `fit` 和 0 到 1 的 `shade`。`inherit: true` 移除指定区域对应模式的覆盖。`revision_restore` 可恢复上一版外观。

## 外部 API 示例

先在应用界面连接可信的 HTTPS GET JSON 来源。当前只支持不含查询串、账户和密码的地址，可选 Bearer 令牌。拒绝重定向，响应最多 2 MB。不要在路径或名称中填写密钥。

假设来源返回 `{"data":{"items":[{"read":3,"total":8}]}}`。用 `source_list` 找到来源 ID 后，可以用下列参数预览进度卡片。保存后会重新抓取数据。

```json
{
  "id": "<source ID>",
  "path": "data.items",
  "label": "read",
  "secondary": "total",
  "format": "进度",
  "limit": 1
}
```

样式可用列表、数字、文本或进度，数量可选 1 到 10。Agent 只需知道字段结构，无需获得令牌或完整数据样本。
