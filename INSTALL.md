# 用 Agent 安装 Mac Personal Organizer · J&P

官方仓库为 [looplulu/mac-personal-organizer](https://github.com/looplulu/mac-personal-organizer)。当前只有 [v0.1.0-preview.1 开发预览版](https://github.com/looplulu/mac-personal-organizer/releases/tag/v0.1.0-preview.1)。此版本从公开源码在 Mac 本地编译，使用本地临时签名，未经过 Apple Developer ID 签名和公证。若用户只接受正式版，请说明暂无正式安装包。

## 1. 确认范围和环境

安装需要用户授权操作这台 Mac。仅在用户要求接入 Agent 时登记当前客户端的 MCP。安装无需管理员权限。请保留 Gatekeeper 和系统权限提示，不修改隔离属性、签名策略、其他 MCP 服务或用户数据。

```bash
sw_vers -productVersion
uname -m
xcode-select -p
xcrun --find swiftc
xcrun swiftc --version
xcrun --sdk macosx --show-sdk-version
```

目标为 macOS 14+，使用近期的 Apple Command Line Tools 或 Xcode。若缺少编译工具，请说明需要的组件并由用户确认 Apple 的安装流程。若 `~/Applications/J&P.app` 或 `/Applications/J&P.app` 已存在，先核实来源和版本，不覆盖已有应用。对于已确认可信的同版本安装，可直接跳到连接步骤。

## 2. 核对并构建

### 推荐路径 · 从公开标签获取

在同一个 Bash 会话中执行。此路径只需 GitHub 仓库可访问，无需登录或单独下载附件。请核对固定提交，检验失败时停止。成功后直接进入下方「运行构建」一步。

```bash
set -euo pipefail
work="$(mktemp -d)"
GIT_TERMINAL_PROMPT=0 git -c credential.helper= clone --depth 1 --branch v0.1.0-preview.1 https://github.com/looplulu/mac-personal-organizer.git "$work/src"
cd "$work/src"
test "$(git rev-parse HEAD)" = '179b190b98c516b631103601b31e9f80b2005742'
```

### 备用路径 · 下载发布附件

如果 Git 克隆不可用，可使用同一预发布记录里的 [jp-release.json](https://github.com/looplulu/mac-personal-organizer/releases/download/v0.1.0-preview.1/jp-release.json) 和 [源码包](https://github.com/looplulu/mac-personal-organizer/releases/download/v0.1.0-preview.1/jp-0.1.0-preview.1-source.zip)。校验摘要可发现下载损坏，无法单独证明发布者身份。以下命令在同一 Bash 会话中执行。不要将下载内容直接管道给 shell。

```bash
set -euo pipefail
work="$(mktemp -d)"
cd "$work"
base='https://github.com/looplulu/mac-personal-organizer/releases/download/v0.1.0-preview.1'
archive='jp-0.1.0-preview.1-source.zip'
curl --connect-timeout 15 --max-time 180 --proto '=https' --proto-redir '=https' -fLsS "$base/jp-release.json" -o jp-release.json
curl --connect-timeout 15 --max-time 180 --proto '=https' --proto-redir '=https' -fLsS "$base/$archive" -o "$archive"
test "$(plutil -extract version raw jp-release.json)" = '0.1.0-preview.1'
test "$(plutil -extract asset raw jp-release.json)" = "$archive"
test "$(plutil -extract bundleIdentifier raw jp-release.json)" = 'com.looplulu.jp'
test "$(plutil -extract bytes raw jp-release.json)" -eq "$(wc -c < "$archive")"
test "$(plutil -extract sha256 raw jp-release.json)" = "$(shasum -a 256 "$archive" | awk '{print $1}')"
ditto -x -k "$archive" "$work/src"
cd "$work/src"
```

### 运行构建

核对 `Scripts/install.sh`、`Scripts/build.sh` 和 `Scripts/verify.sh`，确认是本地 Swift 构建、校验及复制流程。用户仅要求检查时，执行 `bash Scripts/install.sh --check` 后停止。用户要求安装时继续执行下列命令。

```bash
bash Scripts/install.sh --install
app="$HOME/Applications/J&P.app"
bash Scripts/verify.sh "$app"
open "$app"
```

脚本只在目标不存在时放置应用。遇校验失败、系统拦截或同名冲突，请报告原因并保留原文件。不要替用户批准日历、提醒事项、通知、登录启动或第三方服务。

## 3. 按需接入 MCP

J&P 可独立使用。接入前确认客户端支持本地 stdio，使用应用内可执行文件的**完整绝对路径**。不要把 `&` 当成 shell 控制字符。无需另装运行时或开放网络端口。

```bash
bridge="$HOME/Applications/J&P.app/Contents/Helpers/jp-mcp"
"$bridge" --version
```

对于 Codex，先用 `codex mcp get jp` 检查同名配置。若已指向正确路径则复用，若指向其他位置则停止并告知用户。仅确认没有同名服务时执行下列命令。

```bash
codex mcp add jp -- "$bridge"
codex mcp get jp
```

其他客户端按自身的 MCP 设置登记名为 `jp` 的 stdio 服务，`command` 为实际路径，`args` 为空数组。除非客户端明确支持，配置中不要使用 `~` 或 `$HOME`。只配置当前客户端。

## 4. 无私人数据的验收

请在应用启动后用当前客户端发现工具，调用 `capabilities_list`，确认版本为 `0.1.0-preview.1`、工具数量为 26 且 `appRunning` 为 `true`。不读取用户数据，不创建测试日程或任务。若当前会话尚未加载服务，可在终端先核对进程。

```bash
printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"setup","version":"1"}}}' \
  '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"capabilities_list","arguments":{}}}' \
  | "$bridge"
```

分别报告安装路径、应用启动、MCP 进程和客户端实际调用结果。若客户端需要重载，明确标记尚未完成客户端验收。用户可在「设置 → 系统连接」中分别授权日历和提醒事项并选择来源。iPhone 无需安装应用。

## 断开和卸载

用户明确要求断开时，仅移除已核实属于 J&P 的 MCP 配置。卸载时先在 J&P 中恢复希望还原的 Finder 图标、断开第三方来源、关闭登录启动，再退出并移除应用。个人资料默认保留，勿删除系统日历或提醒事项。
