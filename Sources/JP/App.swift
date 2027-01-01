import AppKit
import Carbon
import SwiftUI
import UserNotifications

@MainActor func bringHome() {
  NSApp.activate(ignoringOtherApps: true)
  NSApp.windows.first { $0.identifier?.rawValue == "main" || $0.title == "J&P" }?
    .makeKeyAndOrderFront(nil)
}
class Delegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
  var openCapture: (() -> Void)?
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }
  var hotkey: EventHotKeyRef?
  func applicationDidFinishLaunching(_ notification: Notification) {
    UNUserNotificationCenter.current().delegate = self
    var type = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, _, context in
        guard let context else { return noErr }
        let delegate = Unmanaged<Delegate>.fromOpaque(context).takeUnretainedValue()
        DispatchQueue.main.async { delegate.openCapture?() }
        return noErr
      }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), nil)
    RegisterEventHotKey(
      UInt32(kVK_ANSI_J), UInt32(cmdKey | shiftKey), EventHotKeyID(signature: 0x4A50_504C, id: 1),
      GetApplicationEventTarget(), 0, &hotkey)
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
#if !JP_TEST
  @main struct JPApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @StateObject private var p = Planner()
    @Environment(\.openWindow) var openWindow
    var body: some Scene {
      Window("J&P", id: "main") {
        Home().environmentObject(p)
          .onAppear {
            p.start()
            delegate.openCapture = { [openWindow, p] in
              openWindow(id: "main")
              bringHome()
              p.fast = true
            }
          }
          .onOpenURL { url in
            guard url.scheme == "jandp", url.host == "today" else { return }
            p.day = Date().day
            p.page = .today
            bringHome()
          }
      }.defaultSize(width: 1130, height: 750).windowToolbarStyle(.unifiedCompact)
        .commands {
          CommandMenu("计划") {
            Button("新建待办") { p.make(true) }.keyboardShortcut("n")
            Button("新建日程") { p.make(false) }.keyboardShortcut("e", modifiers: [.command, .shift])
            Button("立即刷新") { p.reload(remote: true) }.keyboardShortcut("r")
          }
        }
      MenuBarExtra {
        Button("打开 " + p.prefs.theme.name) {
          openWindow(id: "main")
          bringHome()
        }
        Button("灵感速记    ⇧⌘J") {
          openWindow(id: "main")
          bringHome()
          p.fast = true
        }
        Button("立即刷新") { p.reload(remote: true) }
        Divider()
        ForEach(p.on(Date()).filter { !$0.done }.prefix(8)) { e in
          Button((e.start?.fmt("HH:mm ") ?? "") + e.title) {
            openWindow(id: "main")
            bringHome()
            p.edit = Edit(e)
          }
          if e.task && !e.readOnly {
            Button("✓ 完成 · " + String(e.title.prefix(16))) { p.show { try p.setDone(e, true) } }
          }
        }
        Divider()
        Button("退出 J&P") { NSApp.terminate(nil) }
      } label: {
        Image(systemName: "checkmark.circle")
        if !p.overdue.isEmpty { Text(String(p.overdue.count)) }
      }
    }
  }
#endif
