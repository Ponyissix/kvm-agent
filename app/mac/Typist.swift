// Speaking with an input method of one's own: WeChat's, for one, is quick, right and free. Our line comes up with the cursor in it, they press the key of their input method and speak,
// as often as they like, one piece after the other. Nothing goes off by itself: the first version sent what was there half a second after a piece, the line was gone and the next piece went nowhere
// (the owner, the same day: 文字框输入一下就没了……不能连续输入). Return sends it, or our own keys once more. Our microphone stays off and nothing goes to Alibaba Cloud.
import AppKit
import Carbon.HIToolbox
import CoreAudio

@MainActor final class Typist {
    enum Then { case wait, send, close }
    private(set) var on = false, changed = 0.0; private var text = "", moved = 0.0, last = 0.0, wish = 0.0, due = false, voice = false, was = false, turn = 0, before: TISInputSource?
    /// For tests: does an input method listen just now?
    var listens: () -> Bool = { Typist.recording() }
    var chosen: () -> TISInputSource? = { Typist.change() }

    func begin() { turn += 1; on = true; text = ""; changed = uptime(); moved = changed; last = 0; wish = 0; due = false; voice = false; was = false; if before == nil { before = chosen() } }
    func end() { guard on else { return }; turn += 1; on = false; if let b = before { TISSelectInputSource(b); before = nil } }
    /// They want it sent: at once, or when the words that were spoken last have come in. WeChat's takes most of a second for them after its key is let go of.
    func ask() { if on, wish == 0 { wish = uptime() } }
    /// Return while spoken words still come in: the input method may keep that key for itself. With letters that are typed it only means these letters.
    func struck(_ e: NSEvent) { if on, voice, [36, 76].contains(e.keyCode) { ask() } }
    /// Ten times a second. `all`: what stands there, with the words that may still change.
    func look(_ t: String, all: String, composing: Bool) -> Then {
        guard on else { return .wait }; let now = uptime(), l = listens()
        if l { last = now; due = true; changed = now } else if was && !composing || all != text && !composing || now - last > 1.2 { due = false }
        if all != text { text = all; changed = now; moved = now }; was = composing; voice = l || due || composing && voice
        guard wish > 0, !composing, !l && !due || now - max(moved, wish) > 1.5 else { return .wait }; wish = 0
        return t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .close : .send
    }
    /// Looks until the line is gone.
    func watch(_ look: @escaping () -> Bool) { let k = turn; DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { if self.on, self.turn == k, look() { self.watch(look) } } }

    /// Is the microphone on for a program that is an input method?
    static func recording() -> Bool {
        guard #available(macOS 14.2, *) else { return false }
        func get<T>(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ v: T) -> T { var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0), r = v, n = UInt32(MemoryLayout<T>.size); AudioObjectGetPropertyData(o, &a, 0, nil, &n, &r); return r }
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0), n: UInt32 = 0; let sys = AudioObjectID(kAudioObjectSystemObject)
        AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &n); var d = [AudioObjectID](repeating: 0, count: Int(n) / 4); AudioObjectGetPropertyData(sys, &a, 0, nil, &n, &d)
        return d.contains { get($0, kAudioProcessPropertyIsRunningInput, UInt32(0)) != 0 && method(get($0, kAudioProcessPropertyPID, pid_t(0))) }
    }
    private static func method(_ p: pid_t) -> Bool { guard p > 0 else { return false }; var b = [CChar](repeating: 0, count: 4096); guard proc_pidpath(p, &b, 4096) > 0 else { return false }; let s = String(cString: b); return s.contains("/Input Methods/") || s.lowercased().contains("inputmethod") }

    private static func tell(_ s: TISInputSource, _ k: CFString) -> Any? { TISGetInputSourceProperty(s, k).map { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() } }
    private static func foreign(_ s: TISInputSource) -> Bool { let b = tell(s, kTISPropertyBundleID) as? String ?? ""; return !b.isEmpty && !b.hasPrefix("com.apple.") && tell(s, kTISPropertyInputSourceCategory) as? String == kTISCategoryKeyboardInputSource as String && tell(s, kTISPropertyInputSourceType) as? String != kTISTypeKeyboardLayout as String }
    /// With the plain alphabet, or one of Apple's, the key for speaking does nothing: their other one is chosen as long as our line is open. Gives back what was there before, nil when it stays.
    private static func change() -> TISInputSource? {
        guard let now = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(), !foreign(now), let L = TISCreateInputSourceList(nil, false)?.takeRetainedValue() as? [TISInputSource] else { return nil }
        guard let s = L.first(where: { foreign($0) && (tell($0, kTISPropertyInputSourceIsSelectCapable) as? Bool ?? false) }) else { return nil }; return TISSelectInputSource(s) == noErr ? now : nil
    }
}

extension Talk {
    /// Instead of the microphone. The same key once more sends what is there, or closes the line when nothing is.
    func dictate() {
        let here = bar.isVisible && bar.isKeyWindow && !settings
        if here, typist.on || composing || !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { if !typist.on { follow() }; typist.ask(); return }
        open(); if !settings { follow() }
    }
    private func follow() {
        typist.begin(); let from = uptime()
        typist.watch { [weak self] in
            guard let self else { return false }; guard !self.settings, self.bar.isVisible, self.bar.isKeyWindow || uptime() - from < 1 else { self.typist.end(); return false }
            switch self.typist.look(self.typed, all: (self.bar.firstResponder as? NSTextView)?.string ?? self.typed, composing: self.composing) { case .wait: return true; case .send: self.typist.end(); self.send(); case .close: self.close() }; return false
        }
    }
    var composing: Bool { (bar.firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false }
    /// Somebody is at our line just now: what the box wants to press waits for them.
    var writing: Bool { if typist.on { return uptime() - max(touched, typist.changed) < (typed.isEmpty && !composing ? 5 : 15) }; return !typed.isEmpty && uptime() - touched <= 15 }
}
