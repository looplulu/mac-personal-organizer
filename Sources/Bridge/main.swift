import CoreFoundation
import Foundation

let session = UUID().uuidString
let spec: [(String, String, String, String)] = [
  ("capabilities_list", "获取版本、工具和协议，不访问个人资料", "", ""),
  ("system_status", "查看 Mac 当前系统授权与所选来源", "", ""),
  ("system_refresh", "立即重读 Mac 系统记录，不保证手机收到", "", ""),
  ("task_list", "查询已选清单，返回待办标识和版本。可按文字筛选", "query offset limit", ""),
  ("event_list", "查询当前已加载的周和今天的日程", "query offset limit", ""),
  (
    "task_create", "创建待办，start 为截止时间。source 可取自 system_status",
    "title source start alarm allDay requestID", "title requestID"
  ),
  (
    "event_create", "创建日程，使用带时区的 ISO 8601 时间", "title source start end alarm allDay requestID",
    "title start end requestID"
  ),
  (
    "task_update", "按 id、revision 编辑单条非重复待办，done 设置目标状态",
    "id revision title start alarm done requestID", "id revision requestID"
  ),
  ("reminder_set", "给单条非重复待办设置绝对提醒", "id revision alarm requestID", "id revision alarm requestID"),
  (
    "event_update", "更新非重复日程，提供最新 revision", "id revision title start end alarm requestID",
    "id revision requestID"
  ),
  ("capture_create", "把文字存进 Mac 收集箱", "text requestID", "text requestID"),
  ("appearance_get", "获取主题、可用背景区域与已导入图片 ID", "", ""),
  ("background_targets", "列出可配置区域与图片 ID", "", ""),
  ("background_get", "读取背景规则", "", ""),
  ("asset_import", "让用户在 J&P 中选择要导入的本地图片", "requestID", "requestID"),
  ("appearance_preview", "预览名称、主色、点缀色与背景配置变动", "displayName primary dark accent backgrounds", ""),
  ("background_preview", "预览背景修改", "backgrounds", "backgrounds"),
  (
    "appearance_apply", "按预览的修订号提交外观调整",
    "displayName primary dark accent backgrounds revision requestID", "revision requestID"
  ),
  (
    "background_apply", "批量提交指定区域的背景图片或颜色", "backgrounds revision requestID",
    "backgrounds revision requestID"
  ),
  ("revision_restore", "恢复上一版外观", "revision requestID", "revision requestID"),
  ("source_list", "只列出已连接 API 的显示字段和版本，隐藏地址、凭据与数据", "", ""),
  (
    "source_preview",
    "预览字段映射，不联网。path 为根路径，label 与 secondary 为行字段。format 取列表、数字、文本、进度，limit 为 1 到 10",
    "id path label secondary format limit", "id"
  ),
  (
    "source_apply", "应用外部卡片的字段和样式，刷新该来源", "id path label secondary format limit revision requestID",
    "id revision requestID"
  ),
  ("card_get", "读取看板卡片及版本", "", ""),
  ("card_preview", "预览已有卡片标题、桌面显示和位置", "id title pinned index", "id"),
  (
    "card_apply", "调整已有卡片的标题、桌面显示和位置", "id title pinned index revision requestID",
    "id revision requestID"
  ),
]
func schema(_ keys: String, _ required: String) -> JSON {
  var props = JSON()
  for k in keys.split(separator: " ").map(String.init) {
    if k == "backgrounds" {
      let p: JSON = [
        "target": ["type": "string"],
        "mode": ["type": "string", "enum": ["both", "dark", "light"]],
        "inherit": ["type": "boolean"], "color": ["type": "string"], "asset": ["type": "string"],
        "fit": ["type": "boolean"], "shade": ["type": "number", "minimum": 0, "maximum": 1],
      ]
      props[k] =
        [
          "type": "array",
          "items": [
            "type": "object", "properties": p, "required": ["target"],
            "additionalProperties": false,
          ] as JSON,
        ] as JSON
    } else {
      var field: JSON = [
        "type": ["allDay", "done", "pinned"].contains(k)
          ? "boolean" : (["index", "offset", "limit"].contains(k) ? "integer" : "string")
      ]
      if ["start", "end", "alarm"].contains(k) {
        field["description"] = "ISO 8601 + timezone, e.g. 2030-05-17T10:30:00+08:00"
      }
      if k == "requestID" { field["description"] = "Unique ID per write, reuse only on retry" }
      props[k] = field
    }
  }
  return [
    "type": "object", "properties": props,
    "required": required.split(separator: " ").map(String.init), "additionalProperties": false,
  ]
}
func relay(_ name: String, _ args: JSON) throws -> JSON {
  guard let port = CFMessagePortCreateRemote(nil, bridgeID as CFString) else {
    throw Problem("请在 Mac 打开 J&P 后重试，未写入任何记录。")
  }
  let request = try JSONSerialization.data(
    withJSONObject: ["session": session, "name": name, "args": args] as JSON)
  var output: Unmanaged<CFData>?
  let code = CFMessagePortSendRequest(
    port, 0, request as CFData, 3, 90, CFRunLoopMode.defaultMode.rawValue, &output)
  guard code == kCFMessagePortSuccess, let data = output?.takeRetainedValue(),
    let result = try JSONSerialization.jsonObject(with: data as Data) as? JSON
  else { throw Problem("连接中断。写入结果未知，请在 Mac 核对，避免重复操作。") }
  return result
}
func handle(_ req: JSON) -> JSON? {
  guard let id = req["id"] else { return nil }
  let method = req["method"] as? String ?? ""
  let params = req["params"] as? JSON ?? [:]
  var result = JSON()
  func error(_ code: Int, _ msg: String) -> JSON {
    ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": msg] as JSON]
  }
  switch method {
  case "initialize":
    let v = params["protocolVersion"] as? String ?? ""
    result = [
      "protocolVersion": ["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"].contains(v)
        ? v : "2025-11-25", "capabilities": ["tools": JSON()],
      "serverInfo": ["name": "jp", "version": version],
    ]
  case "ping": break
  case "tools/list":
    result = [
      "tools": spec.map {
        ["name": $0.0, "description": $0.1, "inputSchema": schema($0.2, $0.3)] as JSON
      }
    ]
  case "tools/call":
    guard let name = params["name"] as? String, let tool = spec.first(where: { $0.0 == name })
    else { return error(-32602, "Unknown tool") }
    let args = params["arguments"] as? JSON ?? [:]
    guard tool.3.split(separator: " ").allSatisfy({ args[String($0)] != nil }) else {
      return error(-32602, "Missing required argument")
    }
    var value: JSON
    do {
      if name == "capabilities_list" {
        value = [
          "version": version, "tools": spec.map { $0.0 }, "transport": "stdio",
          "appRunning": CFMessagePortCreateRemote(nil, bridgeID as CFString) != nil,
        ]
      } else {
        value = try relay(name, args)
      }
    } catch { value = ["error": error.localizedDescription] }
    guard let data = try? JSONSerialization.data(withJSONObject: value, options: .sortedKeys) else {
      return error(-32603, "Encoding failed")
    }
    result = [
      "content": [["type": "text", "text": String(decoding: data, as: UTF8.self)]],
      "isError": value["error"] != nil,
    ]
  default: return error(-32601, "Method not found")
  }
  return ["jsonrpc": "2.0", "id": id, "result": result]
}
if CommandLine.arguments.contains("--version") {
  print(version)
  exit(0)
}
while let line = readLine() {
  let out: JSON
  if line.utf8.count < 200_000,
    let req = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? JSON
  {
    guard let result = handle(req) else { continue }
    out = result
  } else {
    out = [
      "jsonrpc": "2.0", "id": NSNull(),
      "error": ["code": -32700, "message": "Invalid input"] as JSON,
    ]
  }
  if var data = try? JSONSerialization.data(withJSONObject: out) {
    data.append(10)
    FileHandle.standardOutput.write(data)
  }
}
