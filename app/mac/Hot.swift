// The keys that call the assistant from anywhere. The person chooses them in the settings: a click, then the keys themselves.
import AppKit
import Carbon.HIToolbox

struct Hot: Hashable {
    /// Both as Carbon counts them.
    let code: Int, mods: Int
    static let usual = Hot(code: kVK_Space, mods: controlKey | shiftKey)
    static var now: Hot {
        get { guard let a = UserDefaults.standard.array(forKey: "hot") as? [Int], a.count == 2, case let h = Hot(code: a[0], mods: a[1]), h.unfit == nil else { return usual }; return h }
        set { if newValue == usual { UserDefaults.standard.removeObject(forKey: "hot") } else { UserDefaults.standard.set([newValue.code, newValue.mods], forKey: "hot") } }
    }
    /// ⌘, ⌥, ⌃ and fn by themselves, left and right told apart: the key and no others with it. macOS registers no such call, Press.swift listens for them.
    static let alone: [Int: (name: String, flag: NSEvent.ModifierFlags, bit: UInt)] = [kVK_Command: ("左 ⌘", .command, 0x8), kVK_RightCommand: ("右 ⌘", .command, 0x10), kVK_Option: ("左 ⌥", .option, 0x20), kVK_RightOption: ("右 ⌥", .option, 0x40), kVK_Control: ("左 ⌃", .control, 0x1), kVK_RightControl: ("右 ⌃", .control, 0x2000), kVK_Function: ("fn", .function, 0)]
    var bare: Bool { mods == 0 && Self.alone[code] != nil }
    /// Has this key just gone down? The common flag alone does not tell when its twin on the other side is held.
    static func down(_ e: NSEvent) -> Bool {
        let f = e.modifierFlags, sides: UInt = 0x207F; guard let a = alone[Int(e.keyCode)] else { return f.contains(.shift) && [kVK_Shift, kVK_RightShift].contains(Int(e.keyCode)) }
        return f.contains(a.flag) && (a.bit == 0 || f.rawValue & sides == 0 || f.rawValue & a.bit != 0)
    }
    /// How many of ⌃⌥⇧⌘ fn are held, both sides counted.
    static func many(_ e: NSEvent) -> Int { let r = e.modifierFlags.rawValue & 0x207F; return max(r.nonzeroBitCount, signs(bits(e.modifierFlags)).count) + (e.modifierFlags.contains(.function) ? 1 : 0) }
    static func bits(_ f: NSEvent.ModifierFlags) -> Int { (f.contains(.control) ? controlKey : 0) | (f.contains(.option) ? optionKey : 0) | (f.contains(.shift) ? shiftKey : 0) | (f.contains(.command) ? cmdKey : 0) }
    static func signs(_ m: Int) -> [String] { [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")].filter { m & $0.0 != 0 }.map(\.1) }

    static let f = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
    /// These belong to whoever is typing, whatever is held with them.
    static let edits: Set<Int> = [kVK_Return, kVK_ANSI_KeypadEnter, kVK_Tab, kVK_Delete, kVK_ForwardDelete, kVK_Escape, kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown]
    /// With ⌘⇧ nearly every program has something on these: undo backwards, save as, paste plainly, the last tab, a new window, print.
    static let common: Set<Int> = [kVK_ANSI_Z, kVK_ANSI_S, kVK_ANSI_V, kVK_ANSI_T, kVK_ANSI_N, kVK_ANSI_P]
    var caps: [String] { Self.signs(mods) + [key] }
    var text: String { caps.joined() }
    /// What is printed on the key, whatever Chinese input method is on.
    var key: String {
        if let a = Self.alone[code] { return a.name }; if code == kVK_Space { return "空格" }; if let i = Self.f.firstIndex(of: code) { return "F\(i + 1)" }
        guard let s = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(), let p = TISGetInputSourceProperty(s, kTISPropertyUnicodeKeyLayoutData) else { return "键\(code)" }
        let d = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data; var dead: UInt32 = 0, n = 0, c = [UniChar](repeating: 0, count: 4)
        let e = d.withUnsafeBytes { UCKeyTranslate($0.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &n, &c) }
        let t = String(utf16CodeUnits: c, count: n).trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).uppercased(); return e == noErr && !t.isEmpty ? t : "键\(code)"
    }
    /// Why these would get in the way of typing or of other programs. What we take is gone for everybody else, also for the box when it presses it in some program.
    var unfit: String? {
        if bare { return nil }; if [kVK_Shift, kVK_RightShift].contains(code) { return "⇧ 用于切换输入法，不可单独使用" }; if code == kVK_CapsLock { return "⇪ 不可用" }
        if !(0..<128).contains(code) || Self.edits.contains(code) { return "该按键不可用" }; if Self.f.contains(code) { return nil }
        if mods & (controlKey | optionKey | cmdKey) == 0 { return "需包含 ⌃、⌥ 或 ⌘" }; if code == kVK_Space { return nil }
        return mods == cmdKey || mods == controlKey || mods == cmdKey | shiftKey && Self.common.contains(code) ? "\(text) 与其他应用冲突" : nil
    }
    /// What macOS itself listens for, as far as it is switched on in the system settings (those with the fn key, bit 17, are others than ours). The keys of other programs nobody can list: when they have taken them, nothing arrives here.
    static func system() -> Set<Hot> {
        var a: Unmanaged<CFArray>?; guard CopySymbolicHotKeys(&a) == noErr, let l = a?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return Set(l.compactMap { d in guard d[kHISymbolicHotKeyEnabled as String] as? Bool == true, let c = d[kHISymbolicHotKeyCode as String] as? Int, let m = d[kHISymbolicHotKeyModifiers as String] as? Int, m & 1 << 17 == 0 || f.contains(c) else { return nil }; return Hot(code: c, mods: m & (controlKey | optionKey | shiftKey | cmdKey)) })
    }
    var no: String? { unfit ?? (Self.system().contains(self) ? "\(text) 已被系统占用" : nil) }
}

extension Talk {
    /// The old keys are let go of while new ones are waited for, or they would be taken for a call.
    func choose() { keys = ""; solo = nil; taking = true; bar.wants = true; bar.makeKey() }
    func take(_ h: Hot) {
        if let n = h.no { keys = n; amiss = true; return }; let old = Hot.now; Hot.now = h; taking = false
        if !kept { Hot.now = old; hold(); keys = h.bare ? "需开启「\(permit)」权限" : "\(h.text) 不可用"; amiss = true } else { keys = h.code == kVK_Function ? "已更新。请在系统设置「键盘」中将 fn 设为无操作" : "已更新"; amiss = false }
    }
    /// Nil: it was for us.
    func take(_ e: NSEvent) -> NSEvent? {
        if Source.box(e) == true { return e }; solo = nil; let h = Hot(code: Int(e.keyCode), mods: Hot.bits(e.modifierFlags))
        if h.code == kVK_Escape, h.mods == 0 { taking = false; keys = "" } else if !e.isARepeat { take(h) }; return nil
    }
    /// One of ⌘ ⌥ ⌃ fn by itself: it counts when it is let go of and nothing else was pressed with it.
    func lone(_ e: NSEvent) {
        if Source.box(e) == true { return }; held = Hot.signs(Hot.bits(e.modifierFlags)).joined(); let c = Int(e.keyCode); if Hot.down(e) { solo = Hot.many(e) < 2 ? c : nil } else if solo == c { solo = nil; take(Hot(code: c, mods: 0)) }
    }
}
