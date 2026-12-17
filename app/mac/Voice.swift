// Listening. A model that hears and understands does it (Cloud.swift); the recognizer that macOS has on board listens along and goes on by itself when that one is not there. With it alone nothing that is said leaves the Mac,
// only the words go to the model. Answers are written, never spoken.
import AVFoundation
import Speech

/// Cuts what is said into sentences. `part` comes about once a second while somebody speaks, `whole` right after they pause; `none` when there were no words in it after all.
/// `early`: they have just paused, long before that is the end of a sentence, and these are all the words until there. The last words would come half a second late; a bit of
/// silence handed over at once brings them out. They are not settled by it: when the person goes on, the sentence goes on.
@available(macOS 26.0, *) class Ear {
    static var make: () -> Ear = { Ear() }
    let engine = AVAudioEngine(); var analyzer: SpeechAnalyzer?, feed: AsyncStream<AnalyzerInput>.Continuation?, conv: AVAudioConverter?, want: AVAudioFormat?, reader: Task<Void, Never>?, watcher: NSObjectProtocol?
    var part: (String) -> Void = { _ in }, whole: (String) -> Void = { _ in }, level: (Float) -> Void = { _ in }, none: () -> Void = {}, early: (String) -> Void = { _ in }
    private var floor: Float = 0.004, loud = 0.0, talking = false, quietFor = 0.0, text = "", paused = false, soon: DispatchWorkItem?
    /// The microphone is on before the recognizer is: what is said meanwhile waits for it here.
    private let gate = NSLock(); private var waits: [AVAudioPCMBuffer] = [], ready = false, fed = false
    /// Was there a voice at all? From the noise of a room alone the recognizer makes up a word now and then when it is told to finish.
    var voiced = false
    /// The one that understands, as long as it answers. `kept`: what macOS has made out since its last answer, and up to when that goes; it counts only when no answer comes.
    private var cloud: Cloud? { get { gate.withLock { line } } set { gate.withLock { line = newValue } } }
    private var line: Cloud?, names: [String] = [], kept: [(text: String, end: Double)] = [], upTo = 0.0, conv16: AVAudioConverter?, ended = (word: 0.0, at: 0.0), closing = false, tries = 0
    private static let plain = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
    /// Seconds of sound so far, and when the last voice was in it. `late`: so long after the last word it is certain that no answer comes.
    private var clock = 0.0, last = 0.0; static var late = 3.5
    /// Words that were heard but not confirmed.
    var rest: String { text }
    static let pause = 0.65; static var breath = 0.2, pad = 1.0  // seconds of silence that end a sentence; that may be the end of one; that are handed over then

    static func module() async throws -> SpeechTranscriber {
        guard SpeechTranscriber.isAvailable else { throw Trouble("此 Mac 不支持本机语音识别") }
        let l = Locale.preferredLanguages.contains { $0.hasPrefix("zh") } ? Locale(identifier: "zh-CN") : Locale.current
        guard let loc = await SpeechTranscriber.supportedLocale(equivalentTo: l) else { throw Trouble("不支持当前语言") }
        if await SpeechTranscriber.installedLocales.contains(where: { $0.identifier == loc.identifier }) { _ = try? await AssetInventory.reserve(locale: loc) }
        return SpeechTranscriber(locale: loc, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
    }
    /// Is the language there, or does macOS have to fetch it first?
    static func missing() async -> Bool { guard let m = try? await module() else { return false }; return await AssetInventory.status(forModules: [m]) != .installed }
    static func fetch() async throws { let m = try await module(); if let r = try await AssetInventory.assetInstallationRequest(supporting: [m]) { try await r.downloadAndInstall() } }

    /// The line to the one that understands. What is said until it stands is not lost, it waits in there.
    private func dial() {
        guard Cloud.on, !closing else { return }; let c = Cloud(Array((Cloud.people() + names).prefix(90))), was = clock; c.part = { [weak self, weak c] t in guard let self, let c, c === self.cloud else { return }; self.text = t; self.part(t); if self.paused { self.settle(0.3) } }
        c.wish = { [weak self, weak c] t, end in guard let self, let c, c === self.cloud else { return }; self.upTo = was + end; self.kept.removeAll { $0.end <= self.upTo + 0.3 }; self.text = ""; self.soon?.cancel(); self.soon = nil; if t.isEmpty || Self.noise(t) { self.none() } else { self.whole(t) } }
        c.lost = { [weak self, weak c] _ in guard let self, let c, c === self.cloud else { return }; self.alone() }
        cloud = c; Task { if let p = await Cloud.pass() { c.dial(p) } else { await MainActor.run { if c === self.cloud { self.alone(); self.tries = 9 } } } }
    }
    /// A cough or a chair, written down as a word. One syllable counts only when it answers something.
    static func noise(_ t: String) -> Bool { let w = letters(t); return w == "you" || w.count < 2 && !"停好行发对是不别嗯0123456789一二三四五六七八九".contains(w) }
    /// It is gone, or says nothing: what it has not answered is taken as macOS has made it out. A little later the line is tried again.
    private func alone() {
        guard let c = cloud else { return }; cloud = nil; c.close(); let K = kept; kept = []; text = K.isEmpty ? text : ""; for k in K { whole(k.text) }
        tries += 1; if tries < 4, !closing { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in guard let self, self.cloud == nil, self.analyzer != nil, !self.talking else { return }; self.dial() } }
    }
    private func watch() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in guard let self, self.cloud != nil, let k = self.kept.first else { return }; if !self.talking, self.clock - k.end > Self.late { self.alone() } else { self.watch() } } }
    /// A sentence as macOS has made it out.
    private func local(_ s: String) {
        let end = talking && clock - ended.at > 1.2 ? clock : ended.word; guard cloud != nil else { text = ""; soon?.cancel(); if s.isEmpty { none() } else { whole(s) }; return }
        if s.isEmpty || end <= upTo + 0.3 { return }; kept.append((s, end)); if kept.count == 1 { watch() }
    }

    func prepare(_ names: [String]) async throws {
        self.names = names; await MainActor.run { self.dial() }
        let t = try await Self.module(), a = SpeechAnalyzer(modules: [t]), (s, c) = AsyncStream<AnalyzerInput>.makeStream(); want = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]); analyzer = a; feed = c
        let x = AnalysisContext(); x.contextualStrings = [.general: names]; try? await a.setContext(x)
        reader = Task { [weak self] in
            do { for try await r in t.results { guard let self else { return }; let s = String(r.text.characters).trimmingCharacters(in: .whitespacesAndNewlines); DispatchQueue.main.async { if r.isFinal { self.local(s) } else if !s.isEmpty, self.cloud == nil { self.text = s; self.part(s); if self.soon != nil { self.settle() } } } } } catch {}
        }
        try await a.start(inputSequence: s); gate.withLock { ready = true }
    }
    /// The words come in a burst: once no more of them follow.
    private func settle(_ s: Double = 0.06) {
        soon?.cancel(); let w = DispatchWorkItem { [weak self] in guard let self else { return }; self.soon = nil; if !self.text.isEmpty { self.early(self.text) } }; soon = w; DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: w)
    }
    private func lull(_ on: Bool) { if on { settle(0.12) } else { soon?.cancel(); soon = nil } }
    func take(_ b: AVAudioPCMBuffer) {
        guard b.frameLength > 0 else { return }; gate.lock(); if !ready { if let c = Self.copy(b), waits.count < 1500 { waits.append(c) }; gate.unlock(); return }; let w = waits; waits = []; gate.unlock()
        for x in w { chew(x) }; chew(b)
    }
    private static func copy(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let c = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameLength) else { return nil }; c.frameLength = b.frameLength
        for (x, y) in zip(UnsafeMutableAudioBufferListPointer(b.mutableAudioBufferList), UnsafeMutableAudioBufferListPointer(c.mutableAudioBufferList)) { if let p = x.mData, let q = y.mData { memcpy(q, p, Int(min(x.mDataByteSize, y.mDataByteSize))) } }; return c
    }
    private func chew(_ b: AVAudioPCMBuffer) {
        guard let want else { return }
        if conv == nil || conv!.inputFormat != b.format { conv = AVAudioConverter(from: b.format, to: want); conv?.primeMethod = .none }
        guard let conv, let o = AVAudioPCMBuffer(pcmFormat: want, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * want.sampleRate / b.format.sampleRate) + 64) else { return }
        var given = false; conv.convert(to: o, error: nil) { _, st in if given { st.pointee = .noDataNow; return nil }; given = true; st.pointee = .haveData; return b }
        if o.frameLength > 0 { fed = true; feed?.yield(AnalyzerInput(buffer: o)) }
        if let c = cloud {
            if conv16 == nil || conv16!.inputFormat != b.format { conv16 = AVAudioConverter(from: b.format, to: Self.plain); conv16?.primeMethod = .none }
            if let x = conv16, let p = AVAudioPCMBuffer(pcmFormat: Self.plain, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * 16000 / b.format.sampleRate) + 64) {
                var once = false; x.convert(to: p, error: nil) { _, st in if once { st.pointee = .noDataNow; return nil }; once = true; st.pointee = .haveData; return b }
                if p.frameLength > 0, let d = p.int16ChannelData { c.hear(Data(bytes: d[0], count: Int(p.frameLength) * 2)) }
            }
        }
        // how loud: the quietest of late is the room, clearly above it is a voice
        guard let d = b.floatChannelData else { return }; var sum: Float = 0; for i in 0..<Int(b.frameLength) { sum += d[0][i * b.stride] * d[0][i * b.stride] }
        let v = sqrt(sum / Float(b.frameLength)), t = Double(b.frameLength) / b.format.sampleRate; floor = v < floor ? v * 0.5 + floor * 0.5 : floor * 1.002 + 0.000001; level(v); clock += t
        if v > max(0.006, floor * 3) { loud += t; quietFor = 0; if loud > 0.12 { talking = true; voiced = true; last = clock; if paused { paused = false; DispatchQueue.main.async { self.lull(false) } } } } else {
            quietFor += t; if quietFor > 0.3 { loud = 0 }; if talking, !paused, quietFor > Self.breath { paused = true
                if Self.pad > 0, let z = AVAudioPCMBuffer(pcmFormat: want, frameCapacity: AVAudioFrameCount(Self.pad * want.sampleRate)) { z.frameLength = z.frameCapacity; for c in UnsafeMutableAudioBufferListPointer(z.mutableAudioBufferList) { if let p = c.mData { memset(p, 0, Int(c.mDataByteSize)) } }; feed?.yield(AnalyzerInput(buffer: z)) }
                DispatchQueue.main.async { self.lull(true) } }
            if talking, quietFor > Self.pause { talking = false; paused = false; let z = (last, clock); DispatchQueue.main.async { self.ended = z }; let a = analyzer; Task { try? await a?.finalize(through: nil) } }
        }
    }
    /// The microphone alone. The recognizer (`prepare`) may come after it.
    func open() async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw Trouble("请在系统设置中允许使用麦克风") }
        watcher = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in self?.engine.inputNode.removeTap(onBus: 0); self?.conv = nil; try? self?.tap() }  // another microphone was chosen
        try tap()
    }
    func tap() throws {
        let n = engine.inputNode, f = n.outputFormat(forBus: 0); guard f.sampleRate > 0, f.channelCount > 0 else { throw Trouble("未检测到麦克风") }
        n.installTap(onBus: 0, bufferSize: 1024, format: f) { [weak self] b, _ in self?.take(b) }; engine.prepare(); try engine.start()
    }
    private func off() { guard let w = watcher else { return }; watcher = nil; NotificationCenter.default.removeObserver(w); engine.inputNode.removeTap(onBus: 0); engine.stop() }
    /// The microphone goes off, what was said until then is still made out: it comes with `whole`, before this is over. What then still stands in `rest` did not come in time.
    func close() async {
        closing = true; off(); let w = gate.withLock { let w = waits; waits = []; return ready ? w : [] }; for x in w { chew(x) }; feed?.finish(); guard let a = analyzer else { return }; analyzer = nil
        guard fed else { cloud?.close(); cloud = nil; Task { await a.cancelAndFinishNow() }; reader?.cancel(); return }  // with nothing to listen to it never comes to an end
        if let c = cloud { c.end(); async let mac: Void = finish(a); await answer(); _ = await mac; await gone() } else { await finish(a) }
    }
    /// Until it has answered to the last word. A key that clicks is louder than the room, too, so it is not waited for longer than an answer takes.
    @MainActor private func gone() { if let c = cloud { c.close(); cloud = nil; kept = [] } }
    @MainActor private func answer() async {
        let t = uptime(); guard voiced else { return }
        while cloud != nil, uptime() - t < Self.late { if upTo + 0.5 >= last || text.isEmpty && kept.isEmpty && uptime() - t > 1 { return }; try? await Task.sleep(nanoseconds: 30_000_000) }; alone()
    }
    private func finish(_ a: SpeechAnalyzer) async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let one = NSLock(); nonisolated(unsafe) var over = false; let go = { if one.withLock({ let f = !over; over = true; return f }) { c.resume() } }, r = reader
            Task { try? await a.finalizeAndFinishThroughEndOfInput(); await r?.value; go() }; Task { try? await Task.sleep(nanoseconds: 2_500_000_000); go(); await a.cancelAndFinishNow() }
        }
    }
    /// For tests: as if the net had gone.
    func cut() { cloud?.cut() }
    func stop() { closing = true; cloud?.close(); cloud = nil; off(); feed?.finish(); let a = analyzer; Task { await a?.cancelAndFinishNow() }; reader?.cancel(); analyzer = nil }
}
