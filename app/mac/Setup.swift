// What the person sees after a double click on KVMBox on the box's disk: one window, one button, and no other window after it. And the start of everything else.
import AppKit
import SwiftUI

/// The agents on this Mac get the box as an MCP server called "kvm". Only those that are here; what else stands in their files stays as it is.
func register(home h: String, program: String) -> [String] {
    let fm = FileManager.default; var done: [String] = []; let there = { (p: String) in fm.fileExists(atPath: h + "/" + p) }, support = "Library/Application Support/"
    func put(_ file: String) -> Bool {  // {"mcpServers": {"kvm": ...}}
        let p = h + "/" + file; var o: J = [:]
        if let d = fm.contents(atPath: p), !d.isEmpty { guard let x = object(d) else { return false }; o = x; let b = p + ".before-kvm"; if !fm.fileExists(atPath: b) { try? d.write(to: URL(fileURLWithPath: b)); try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: b) } }
        var s = o["mcpServers"] as? J ?? [:]; s["kvm"] = ["command": program, "args": ["mcp"]] as J; o["mcpServers"] = s
        guard let d = try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .withoutEscapingSlashes]) else { return false }; let mode = (try? fm.attributesOfItem(atPath: p))?[.posixPermissions] ?? 0o600
        guard (try? d.write(to: URL(fileURLWithPath: p), options: .atomic)) != nil else { return false }; try? fm.setAttributes([.posixPermissions: mode], ofItemAtPath: p); return true
    }
    func shell(_ line: String) -> Bool {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/zsh"); p.arguments = ["-lic", line, "kvm", program]; var e = ProcessInfo.processInfo.environment; e["HOME"] = h; p.environment = e; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }; let t = uptime(); while p.isRunning { if uptime() - t > 25 { p.terminate(); return false }; usleep(50_000) }; return p.terminationStatus == 0
    }
    if there(".claude.json") || there(".claude") {  // its own command is safer than its file, which it writes all the time
        if shell("export PATH=\"$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH\"; claude mcp remove --scope user kvm; claude mcp add --scope user kvm -- \"$1\" mcp") || put(".claude.json") { done.append("Claude Code") }
    }
    if there(support + "Claude"), put(support + "Claude/claude_desktop_config.json") { done.append("Claude") }
    if there(".codex") {
        let p = h + "/.codex/config.toml"; var t = (try? String(contentsOfFile: p, encoding: .utf8)) ?? ""; let b = p + ".before-kvm"; if !t.isEmpty, !fm.fileExists(atPath: b) { try? t.write(toFile: b, atomically: true, encoding: .utf8); try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: b) }
        let new = "[mcp_servers.kvm]\ncommand = \"\(program)\"\nargs = [\"mcp\"]\n"
        if let r = t.range(of: "(?m)^\\[mcp_servers\\.kvm\\]\\n(?:(?!\\[).*\\n?)*", options: .regularExpression) { t.replaceSubrange(r, with: new + "\n") } else { t += (t.isEmpty || t.hasSuffix("\n") ? "" : "\n") + "\n" + new }
        if (try? t.write(toFile: p, atomically: true, encoding: .utf8)) != nil { try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: p); done.append("Codex") }
    }
    if there(".cursor"), put(".cursor/mcp.json") { done.append("Cursor") }
    if there(".gemini"), put(".gemini/settings.json") { done.append("Gemini CLI") }
    if there(".codeium/windsurf"), put(".codeium/windsurf/mcp_config.json") { done.append("Windsurf") }
    return done
}

@discardableResult func tool(_ path: String, _ a: String...) -> Int32 { let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = a; p.standardError = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; guard (try? p.run()) != nil else { return -1 }; p.waitUntilExit(); return p.terminationStatus }
let trial = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"]  // a made-up home folder, to try the installation without touching the real one
let label = trial == nil ? "local.kvm.box" : "local.kvm.box.trial"
let agent = NSHomeDirectory() + "/Library/LaunchAgents/\(label).plist", note = data + "/welcome.json", met = data + "/agents.json"  // for the next start only: was this the first time; and which agents were found, for the settings

func begin() { if tool("/bin/launchctl", "bootstrap", "gui/\(getuid())", agent) != 0 { tool("/usr/bin/open", "-g", home) } }

func install() throws -> [String] {
    let fm = FileManager.default, me = "gui/\(getuid())"; tool("/bin/launchctl", "bootout", "\(me)/\(label)")
    for d in [NSHomeDirectory() + "/Applications", NSHomeDirectory() + "/Library/LaunchAgents", data] { try fm.createDirectory(atPath: d, withIntermediateDirectories: true) }
    let first = !fm.fileExists(atPath: home); if !first { try fm.removeItem(atPath: home) }; try fm.copyItem(atPath: Bundle.main.bundlePath, toPath: home)
    var p: J = ["Label": label, "ProgramArguments": [home + "/Contents/MacOS/KVMBox"], "RunAtLoad": true, "KeepAlive": ["SuccessfulExit": false], "ProcessType": "Interactive", "AssociatedBundleIdentifiers": "local.kvm.box"]
    if let t = trial { p["EnvironmentVariables"] = ["CFFIXED_USER_HOME": t] }
    try PropertyListSerialization.data(fromPropertyList: p, format: .xml, options: 0).write(to: URL(fileURLWithPath: agent))
    let who = register(home: NSHomeDirectory(), program: home + "/Contents/MacOS/KVMBox"); try json(["first": first]).write(to: URL(fileURLWithPath: note)); try? json(["agents": who]).write(to: URL(fileURLWithPath: met)); return who
}

final class State: ObservableObject { @Published var busy = false; @Published var error = "" }

/// The only window of the whole installation, and only on a computer that does not have the program yet. After the click it is gone; what is left to say stands in the chip (Main.greet).
struct Welcome: View {
    @ObservedObject var s: State; let yes: () -> Void, close: () -> Void
    func dot(_ t: String) -> some View { HStack(alignment: .firstTextBaseline, spacing: 8) { Text("•"); Text(verbatim: t).fixedSize(horizontal: false, vertical: true) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) { Pointer(size: 32); Text(verbatim: "安装 KVMBox").font(.title2.bold()) }
            Text(verbatim: "AI 可查看屏幕并操作键盘鼠标，用于执行你的指令。").foregroundStyle(.secondary)
            dot("安装 KVMBox，登录时自动启动")
            dot("连接本机的 AI：Claude Code、Claude、Codex、Cursor、Gemini CLI、Windsurf")
            dot("需手动开启「\(permit)」权限")
            Text(verbatim: "操作鼠标或键盘可随时中断。发送、删除、付款前需确认。").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !s.error.isEmpty { Text(verbatim: s.error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack { Spacer(); Button("取消", action: close); Button(s.busy ? "正在安装…" : "同意并安装", action: yes).keyboardShortcut(.defaultAction).disabled(s.busy) }
        }.textSelection(.enabled).padding(22).frame(width: 460).modifier(Hans())
    }
}
/// What the switch is called in the system's settings. It got another name with macOS 27, and the person reads it in their own language: taken from there, so that it can be found.
let permit: String = {
    guard let d = NSDictionary(contentsOfFile: "/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex/Contents/Resources/Localizable.loctable") as? J, let l = Bundle.preferredLocalizations(from: Array(d.keys), forPreferences: Locale.preferredLanguages).first else { return "辅助功能" }
    return (d[l] as? J)?["ACCESSIBILITY"] as? String ?? "辅助功能"
}()
func askTrust() { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary); NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!) }

final class Main: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let line = Line(), state = State(); var window: NSWindow?, timer: Timer?, talk: Talk?
    func applicationDidFinishLaunching(_ n: Notification) {
        if line.installed && !alone() { exit(0) }; if line.installed { line.door(); if trial == nil { talk = Talk(line) } }; line.start()
        if line.installed { greet() } else { show() }
    }
    /// Installed, and no window for it: a new version says nothing at all. The first time the chip says how to call it. Whenever macOS's switch is off the chip says
    /// so and a click leads there; without it neither the names of the buttons nor a single key to call with can be had.
    @MainActor func greet() {
        let d = FileManager.default.contents(atPath: note), first = d.flatMap(object)?["first"] as? Bool ?? false; if d != nil { try? FileManager.default.removeItem(atPath: note); eject() }
        guard let t = talk else { return }; let ready = { t.tell("已就绪，按 \(Hot.now.text) 唤起") }
        if AXIsProcessTrusted() { if first { ready() }; return }
        if first { askTrust() }; t.tell("需开启「\(permit)」权限", askTrust)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [self] _ in MainActor.assumeIsolated { if AXIsProcessTrusted() { timer?.invalidate(); timer = nil; ready() } } }
    }
    func show() {
        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false); w.title = "KVMBox"; w.isReleasedWhenClosed = false; w.delegate = self; w.level = .floating
        w.contentView = NSHostingView(rootView: Welcome(s: state, yes: { [self] in yes() }, close: { w.close() })); w.setContentSize(w.contentView!.fittingSize); w.center(); window = w; w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }
    func yes() {
        state.busy = true; state.error = ""
        DispatchQueue.global().async { [self] in
            do { _ = try install() } catch { DispatchQueue.main.async { self.state.busy = false; self.state.error = "安装失败：\(error.localizedDescription)" }; return }
            line.leave()
            begin(); DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
    /// The box's disk has done its work.
    func eject() { DispatchQueue.global().asyncAfter(deadline: .now() + 2) { let v = URL(fileURLWithPath: "/Volumes/KVM"); if FileManager.default.fileExists(atPath: v.path + "/KVMBox.app") { try? NSWorkspace.shared.unmountAndEjectDevice(at: v) }; self.line.send(["ejected": true]) } }
    func windowWillClose(_ n: Notification) { window = nil; if state.busy { return }; line.send(["later": true]); usleep(200_000); NSApp.terminate(nil) }
}
