import Foundation
import CryptoKit
import Darwin

/// Compare the box's salted screen fragments locally. Never give the box the
/// contact list, an excerpt of a conversation, or any new digest to search for.
enum Peer {
    typealias Object = [String: Any]
    private static let unavailable = ["error":"无法核对联系人或近期私聊"] as Object
    private static let limit = 128 * 1024

    static var executable: URL? {
        guard let path = ProcessInfo.processInfo.environment["KVM_PEER_CLI"],
              path.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }

    static func check(_ request: Object, confirmed: String? = nil) -> Object {
        guard let exe = executable else { return unavailable }
        let end = ProcessInfo.processInfo.systemUptime + 11
        return verify(request, confirmed: confirmed) { tool, arguments in
            guard let data = try? JSONSerialization.data(withJSONObject: arguments),
                  let args = String(data: data, encoding: .utf8) else { return nil }
            return read(exe, ["tool","call",tool,"--json",args], timeout: min(6, end - ProcessInfo.processInfo.systemUptime))
        }
    }

    /// Run off the main thread. Never wait on stdin or an inherited pipe.
    static func read(_ exe: URL, _ args: [String], timeout: TimeInterval) -> Data? {
        guard timeout > 0 else { return nil }
        let until = ProcessInfo.processInfo.systemUptime + timeout
        let task = Process(), pipe = Pipe(), handle = pipe.fileHandleForReading
        task.executableURL = exe
        task.arguments = args
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        task.environment = environment
        task.standardInput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        task.standardOutput = pipe
        let fd = handle.fileDescriptor
        guard fcntl(fd, F_SETFL, O_NONBLOCK) != -1 else { return nil }
        do { try task.run() } catch { return nil }
        defer {
            if task.isRunning { _ = Darwin.kill(task.processIdentifier, SIGKILL) }
            try? handle.close()
        }
        var bytes = Data(), buffer = [UInt8](repeating: 0, count: 8192)
        while ProcessInfo.processInfo.systemUptime < until {
            let n = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            if n > 0 {
                guard bytes.count + n <= limit else { return nil }
                bytes.append(buffer, count: n)
            } else if n == 0 && !task.isRunning {
                return task.terminationStatus == 0 ? bytes : nil
            } else if n == 0 || errno == EAGAIN || errno == EINTR {
                usleep(12_000)
            } else { return nil }
        }
        return nil
    }

    // The CLI prints adjacent JSON objects, not a JSON array. Treat truncated
    // output as an error: a second contact with the same name might be missing.
    private static func records(_ data: Data?) -> [Object]? {
        guard let data, data.count <= limit else { return nil }
        var result: [Object] = [], start = 0, depth = 0, quoted = false, escaped = false
        for (i, b) in data.enumerated() {
            if quoted {
                if escaped { escaped = false }
                else if b == 92 { escaped = true }
                else if b == 34 { quoted = false }
            } else if b == 123 {
                if depth == 0 { start = i }
                depth += 1
            } else if depth == 0 {
                if ![9,10,13,32].contains(b) { return nil }
            } else if b == 34 { quoted = true }
            else if b == 125 {
                depth -= 1
                if depth == 0 {
                    guard let item = try? JSONSerialization.jsonObject(with: data[start...i]) as? Object else { return nil }
                    result.append(item)
                }
            }
        }
        return depth == 0 ? result : nil
    }

    private static func folded(_ value: String) -> String {
        value.precomposedStringWithCompatibilityMapping.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Match Python NFKC + lower + isalnum, counting Unicode scalars, not graphemes.
    private static func plain(_ message: Object) -> [Unicode.Scalar] {
        for key in ["type","msg_type","message_type","local_type"] where message[key] != nil {
            if message[key] as? Int != 1 { return [] }
        }
        guard message["id"] != nil, let sender = message["sender_username"] as? String, !sender.isEmpty,
              message["emoticon_md5"] == nil || message["emoticon_md5"] is NSNull || message["emoticon_md5"] as? String == "",
              let content = message["content"] as? String, content.utf8.count <= 8192 else { return [] }
        return body(content)
    }

    /// A link is not evidence. Keep only the preceding plain text, never
    /// join across a URL or use labels from a share card.
    private static func body(_ content: String) -> [Unicode.Scalar] {
        var s = folded(content)
        guard s.range(of: #"^[\[<\{【]|<[^>]+>"#, options:.regularExpression) == nil else { return [] }
        if let link = s.range(of: #"[a-z][a-z0-9+.-]*://|://|www\.|(?:^|\s)[a-z0-9.-]+\.[a-z]{2,}/"#, options:.regularExpression) {
            s = String(s[..<link.lowerBound])
        }
        return s.unicodeScalars.filter { scalar in
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .decimalNumber, .letterNumber, .otherNumber: return true
            default: return false
            }
        }
    }

    static func verify(_ request: Object, confirmed: String? = nil, fetch: (String,Object) -> Data?) -> Object {
        func hex(_ s: String) -> Bool { s.utf8.count == 32 && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } }
        func accountID(_ s: String) -> Bool {
            s.utf8.count <= 64 && s.range(of: #"\A[A-Za-z][A-Za-z0-9_-]{5,63}\z"#, options: .regularExpression) != nil
        }
        guard let name = request["name"] as? String, name.utf8.count <= 192,
              !folded(name).isEmpty, name.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil,
              let account = request["account"] as? String, accountID(account),
              let nonce = request["nonce"] as? String, hex(nonce),
              let proofs = request["proofs"] as? [String], (1...200).contains(proofs.count),
              proofs.allSatisfy(hex) else { return ["error":"私聊核验参数无效"] }

        guard let contacts = records(fetch("wechat/search_contacts", ["keyword":name.trimmingCharacters(in:.whitespaces)])) else { return unavailable }
        let exact = contacts.filter { $0["type"] as? Int == 1 && folded($0["display_name"] as? String ?? "") == folded(name) }
        guard exact.count == 1, let username = exact[0]["username"] as? String, accountID(username) else {
            return ["error":"未找到唯一同名微信好友"]
        }
        let alias = exact[0]["alias"] as? String
        guard account.lowercased().hasPrefix("wxid_") ? account == username : account == alias else {
            return ["error":"微信好友身份不符"]
        }
        guard let chat = records(fetch("wechat/get_session_history", ["session_id":username,"limit":12])),
              (1...12).contains(chat.count) else { return unavailable }
        var left = Set(proofs), matches = [String](), enough = false, budget = 32768
        let prefix = Data((nonce + ":").utf8)
        func digest(_ part: ArraySlice<Unicode.Scalar>) -> String {
            var data = prefix
            data.append(contentsOf: String(String.UnicodeScalarView(part)).utf8)
            return SHA256.hash(data:data).prefix(16).map { String(format:"%02x", $0) }.joined()
        }
        for row in chat {
            let letters = plain(row)
            guard letters.count >= 16, letters.count <= budget else { continue }
            budget -= letters.count
            enough = true
            for i in 0...(letters.count - 16) {
                let key = digest(letters[i..<(i + 16)])
                if left.remove(key) != nil { matches.append(key) }
                if left.isEmpty { break }
            }
            if left.isEmpty { break }
        }
        // The index may lag the actual device. This string is local, never
        // supplied by the requester. Account, name and history checks above
        // are still mandatory. Demand two distinct nonoverlapping fragments.
        if matches.isEmpty, let confirmed, confirmed.utf8.count <= 8192 {
            let letters = body(confirmed)
            var i = 0, hits = [String]()
            while i + 16 <= letters.count {
                let key = digest(letters[i..<(i + 16)])
                if left.remove(key) != nil {
                    hits.append(key)
                    if hits.count == 2 { return ["matched":hits] }
                    i += 16
                } else { i += 1 }
            }
        }
        return enough ? ["matched":matches] : ["error":"近期私聊没有足够的可核对文字"]
    }
}
