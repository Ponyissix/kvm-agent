// The little program on the Mac. The box does the work; this tells it what cannot be seen from outside (names of controls, which program is in front,
// whether somebody is there), puts text on the clipboard, opens programs, and is the MCP door for the agents on this Mac.
// It talks to the box over the USB cable: no network, no key.
//   KVMBox            started from the box's disk: asks, installs itself, hands the box to the agents found here. Installed: works in the background
//   KVMBox mcp        MCP over stdin/stdout, for agents        KVMBox do ["owner's words"] < steps        KVMBox look        KVMBox say "what to do" (to the assistant)        KVMBox task "what to do" (as another agent would)
//   KVMBox wait 12    ends when number 12 on the list is done (Queue.swift): for an agent that goes on with something afterwards
//   KVMBox learn FILE FOLDER   looks back at one thing that was done, see Skills.swift; with another model than the chosen one: KVM_USE="deepseek deepseek-flash"
//   KVMBox model URL NAME      tries a model out: can it be reached, does it use tools, does it see pictures. Its key, if it needs one, in the variable KVM_KEY; without that, the one kept here for the same address
import AppKit
setvbuf(stdout, nil, _IOLBF, 0); signal(SIGPIPE, SIG_IGN)
let args = Array(CommandLine.arguments.dropFirst())
switch args.first ?? "" {
case "mcp": bridge()
case "do", "look", "say", "task", "wait": exit(byHand(args))
case "install": do { print("接好了：" + (try install()).joined(separator: "、")); begin(); exit(0) } catch { print("没装上：\(error.localizedDescription)"); exit(1) }  // without the window
case "register": print(register(home: args.count > 1 ? args[1] : NSHomeDirectory(), program: Bundle.main.executablePath!).joined(separator: "、")); exit(0)
case "model":
    guard args.count == 3 else { print("KVMBox model 接口地址 型号"); exit(1) }
    Task {
        let m = Maker(id: "try", name: args[2], url: tidy(args[1]).0, way: .chat, own: true), key = ProcessInfo.processInfo.environment["KVM_KEY"] ?? (known + Shelf.read()).first { $0.host == m.host && Vault.has($0.id) }.flatMap { Vault.get($0.id) }
        let r = await probe(Maker(id: "try", name: args[2], url: args[1], way: .chat, own: true), args[2], key: key); print(r.says); if r.good { print("\(r.maker.way.name)　\(r.maker.url)") }; exit(r.good ? 0 : 1)
    }; dispatchMain()
case "see":  // KVMBox see PICTURE.jpg "what"…: where the model that is chosen sees it, for trying out. Several at once
    let d = UserDefaults.standard, e = ProcessInfo.processInfo.environment, id = e["KVM_MAKER"] ?? d.string(forKey: "maker") ?? "claude", m = (known + Shelf.read()).first { $0.id == id } ?? known[0], name = e["KVM_MODEL"] ?? (e["KVM_MAKER"] == nil ? d.string(forKey: "model") : nil) ?? m.models.first ?? ""
    guard args.count > 2, let p = FileManager.default.contents(atPath: args[1]) else { print("KVMBox see 1920x1080的截图.jpg 要找的东西"); exit(1) }
    guard let key = ProcessInfo.processInfo.environment["KVM_KEY"] else { print("钥匙放在变量 KVM_KEY 里。不从钥匙串读：自己编译的程序每次去读，系统都会弹密码框"); exit(1) }
    Task { for w in args.dropFirst(2) { let t = uptime(), r = await sight(m, name, key: key, w, p); print("\(name)\t\(w)\t\(r["x"] ?? "-"),\(r["y"] ?? "-")\t\(r["sure"] ?? r["why"] ?? "")\t\(String(format: "%.1f", uptime() - t))") }; exit(0) }; dispatchMain()
case "learn":  // looks back at one thing with the model that is chosen, in a folder of its own: to see what it would write down
    guard args.count == 3, let j = FileManager.default.contents(atPath: args[1]).flatMap(object) else { print("KVMBox learn 一件事.json 文件夹"); exit(1) }
    Task { @MainActor in
        let d = UserDefaults.standard, with = (env["KVM_USE"] ?? "").split(separator: " ").map(String.init), m = (known + Shelf.read()).first { $0.id == with.first ?? d.string(forKey: "maker") } ?? known[0], kept = with.count > 1 ? with[1] : with.isEmpty ? d.string(forKey: "model") ?? "" : "", n = kept.isEmpty ? m.models.first ?? "" : kept, b = Book(args[2]); var l = Lesson()
        l.who = j["who"] as? String ?? ""; l.front = j["front"] as? String ?? ""; l.said = j["said"] as? [String] ?? []; l.did = j["did"] as? [String] ?? []; l.end = j["end"] as? String ?? ""; l.seconds = j["seconds"] as? Double ?? 0; l.given = b.find(l.said.first ?? "").map(\.name); print("附上的做法：", l.given)
        var bill = Bill(); let news = await b.learn(l) { q in let a: Answer; do { a = try await think(m, n, key: Vault.get(m.id), rules: Book.rules, msgs: q, tools: [Book.desk]) } catch { print("没问成：\(m.name) \(n)：\(error.localizedDescription)"); throw error }; bill.add(a.use, m, n); print("它写的：", String(decoding: json(a.content.filter { $0["type"] as? String != "thinking" }), as: UTF8.self)); return a }
        print("结果：", news, bill.text); exit(0)
    }; dispatchMain()
default:
    let app = NSApplication.shared; let d = Main(); app.delegate = d; app.setActivationPolicy(.accessory); app.run()
}
