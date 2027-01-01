# Mac Personal Organizer · J&P

在 Mac 上管理日程、待办、目标和灵感。iPhone 沿用系统日历和提醒事项。J&P 无需注册，不内置大模型，也不需要自建服务器。

**[Agent 安装指南](INSTALL.md) · [开发预览版](https://github.com/looplulu/mac-personal-organizer/releases/tag/v0.1.0-preview.1) · [MCP 与隐私](docs/MCP.md)**

把下面这句话交给能操作本机的 Agent 即可。

> 请按照 https://github.com/looplulu/mac-personal-organizer 的 INSTALL.md 在这台 Mac 上安装 J&P 开发预览版，接入你当前客户端的 jp MCP 并检查连通性。日历和提醒事项由我自己授权。

目前提供 **v0.1.0-preview.1 源码预览版**，面向 macOS 14 及以上。由 Agent 用 Apple Command Line Tools 在本机构建。暂无 Developer ID 签名及 Apple 公证的即用安装包。普通使用无需接入 Agent。

![J&P 今天页面，使用示例数据渲染](docs/Today.png)

## 第一次打开

1. 在「设置 → 系统连接」里分别允许提醒事项和日历访问，勾选要显示的清单和日历，指定可写的默认来源。要与 iPhone 联动，请选两台设备都启用的同一 iCloud 来源。
2. 在「今天」里勾选待办，或在「计划」里拖动记录调整日期。操作会直接改动 Apple 系统原记录。只想安排工作顺序时，右键待办选「仅在 J&P 排到选中日期」。
3. 按 **⇧⌘J** 速记一条想法。收集箱里可将灵感转为待办，也能找到没有截止日期的系统待办。创建目标后关联待办，勾选时同步更新进度。
4. 在左侧卡片库添加时间、倒计时、今日待办、目标、快记或 API 数据卡片。打开「显示到桌面」后可拖动定位。应用内名称、配色、全局和每张卡片的图片背景都可调整。

## 数据和边界

- **系统同步**　J&P 在保存时立即提交到 Mac 的 EventKit。运行中收到系统变更就重新读取，唤醒、恢复网络和重新激活时复查。跨设备到达时间由系统和账户服务决定。「已保存到 Mac」只确认本机写入。涉及参与者的日程和只读来源在 J&P 中受保护。
- **定时提醒**　日程和待办的提醒交给系统。倒计时可单独开启 Mac 本地通知。关机期间无法弹出提醒，重新运行时可在「今天」检查未完成的逾期事项。适合跨设备提醒的内容请存入 iCloud 提醒事项。
- **桌面**　交互卡片随 J&P 运行，关闭主窗口后可从菜单栏重新打开。另附 WidgetKit 日期入口，展示能力需在实际安装后确认。Finder 图标只处理手动选择的普通目录，已有自定义图标会跳过。
- **本地资料**　目标、笔记、布局、背景、来源配置和第三方卡片缓存位于 `~/Library/Application Support/JandP/`。这些文件未另行加密，备份时请注意隐私。Bearer 令牌保存在钥匙串。仅配置外部来源后，应用才会访问对应的 HTTPS 接口。
- **预览范围**　原生页面、两种架构构建、隔离存储及本地 MCP 已做开发检查。真实 Apple 账户、iPhone 跨端同步、系统授权和通知、登录启动、Finder 图标、第三方服务及干净 Mac 上的完整安装仍待实机验证。

## 从源码检查

在 macOS 上使用近期的 Apple Command Line Tools 和 macOS SDK。无第三方包依赖。执行下列命令不会安装或打开 J&P。

```bash
bash Scripts/test.sh
bash Scripts/test.sh --render
bash Scripts/install.sh --check
app="$(bash Scripts/build.sh --universal)"
bash Scripts/verify.sh "$app"
```

`--render` 需要图形登录会话，使用示例数据和独立本机通信端口。构建结果和测试截图写入 `.build/`。源码按 `Sources/JP`、`Sources/Shared`、`Sources/Bridge` 和 `Sources/Widgets` 分为应用、共享模型、MCP 进程和日期扩展。
