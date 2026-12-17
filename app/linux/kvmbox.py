#!/usr/bin/env python3
"""The little program on Linux; the same as app/mac. The box does the work; this tells it what cannot be seen from outside (names of controls, which program is
in front, whether somebody is there), puts text on the clipboard and is the MCP door for the agents on this computer. It talks to the box over the USB cable.
  python3 kvmbox.py                   from the box's disk: asks, installs itself, hands the box to the agents found here
  python3 ~/.local/share/kvmbox/kvmbox.py serve | mcp     in the background | MCP over stdin/stdout, for agents
Nothing to install: Python and what a desktop brings along (gi with Atspi and Gio, wl-copy, xclip or xsel). What is missing is left out."""
import glob, json, os, re, select, shutil, socket, subprocess, sys, threading, time, tty

DATA = os.path.expanduser("~/.local/share/kvmbox"); HOME = DATA + "/kvmbox.py"; SOCK = DATA + "/sock"; W, H = 1920, 1080; VID, PID = "38eb", "0006"
WAYLAND = os.environ.get("XDG_SESSION_TYPE") == "wayland" or bool(os.environ.get("WAYLAND_DISPLAY"))
try:
    import gi; gi.require_version("Gio", "2.0"); from gi.repository import Gio, GLib
except Exception: Gio = None
try: gi.require_version("Atspi", "2.0"); from gi.repository import Atspi; Atspi.init()
except Exception: Atspi = None
ROLES = {"push button": "button", "button": "button", "toggle button": "button", "check box": "checkbox", "combo box": "combobox", "entry": "textfield", "password text": "", "text": "textfield", "link": "link", "list item": "listitem", "menu item": "menuitem", "check menu item": "menuitem", "radio menu item": "menuitem",
         "menu": "menuitem", "page tab": "tab", "radio button": "radiobutton", "slider": "slider", "spin button": "incrementor", "label": "statictext", "static": "statictext", "paragraph": "statictext", "heading": "heading", "tree item": "treeitem", "table cell": "cell", "document web": "webarea", "image": "image", "icon": "listitem", "switch": "switch"}
ACTS = {"button", "link", "checkbox", "combobox", "menuitem", "radiobutton", "slider", "switch", "tab", "textfield", "treeitem", "cell", "incrementor", "listitem"}


def out(*a, text=None, wait=3):
    try: r = subprocess.run(a, input=text, capture_output=True, text=True, timeout=wait); return r.stdout if r.returncode == 0 else None
    except (OSError, subprocess.TimeoutExpired): return None


class Screen:
    """Places are given in pixels of the box's picture, 1920x1080."""
    def __init__(self): self.size = self.measure(); self.bus = Gio.bus_get_sync(Gio.BusType.SESSION) if Gio else None; self.active = (0, "", None); self.mic = (0, False); self.saved = None; self.mine = None; self.no_idle = False

    def measure(self):
        for p in sorted(glob.glob("/sys/class/drm/card*-*/modes")):  # the box's own screen is 1920x1080 and shows the same: any other size is the computer's
            m = open(p).read().split()
            if m and m[0] != "1920x1080": w, h = re.match(r"(\d+)x(\d+)", m[0]).groups(); return int(w), int(h)
        return W, H

    def fit(self): w, h = self.size; s = min(W / w, H / h); return s, (W - w * s) / 2, (H - h * s) / 2

    def idle(self):
        if self.bus and not self.no_idle:
            try: return self.bus.call_sync("org.gnome.Mutter.IdleMonitor", "/org/gnome/Mutter/IdleMonitor/Core", "org.gnome.Mutter.IdleMonitor", "GetIdletime", None, None, 0, 300, None).unpack()[0] / 1000
            except Exception: self.no_idle = True
        x = None if WAYLAND else out("xprintidle", wait=1); return int(x) / 1000 if x and x.strip().isdigit() else 9999.0  # not to be known here

    def window(self):
        """(program, accessible window) in front; asked at most three times a second."""
        if Atspi and time.monotonic() - self.active[0] > 0.3:
            name, win = "", None
            try:
                d = Atspi.get_desktop(0)
                for i in range(d.get_child_count()):
                    a = d.get_child_at_index(i)
                    for j in range(a.get_child_count() if a else 0):
                        w = a.get_child_at_index(j)
                        if w and w.get_state_set().contains(Atspi.StateType.ACTIVE): name, win = a.get_name(), w
            except Exception: pass
            self.active = (time.monotonic(), name, win)
        return self.active[1:]

    def now(self):
        if time.monotonic() - self.mic[0] > 1.5: x = out("pactl", "list", "short", "source-outputs", wait=1); self.mic = (time.monotonic(), bool(x and x.strip()))
        r = {"front": self.window()[0], "speaking": self.mic[1], "idle": self.idle(), "t": time.monotonic()}; w = self.window()[1]
        if w and not WAYLAND:  # Wayland tells nobody where a window is
            try: e = w.get_extents(Atspi.CoordType.SCREEN); s, ox, oy = self.fit(); r["win"] = [round(max(0, ox + e.x * s)), round(max(0, oy + e.y * s)), round(min(W, ox + (e.x + e.width) * s)), round(min(H, oy + (e.y + e.height) * s))]
            except Exception: pass
        return r

    def tree(self):
        w = self.window()[1]
        if not w or WAYLAND: return {}
        R = []; end = time.monotonic() + 3; s, ox, oy = self.fit(); S = Atspi.StateType

        def walk(e, web, up, depth):
            if depth > 60 or len(R) > 4000 or time.monotonic() > end: return ""
            role = ROLES.get(e.get_role_name(), "group")
            if not role: return ""  # never read a password
            st = e.get_state_set(); name = (e.get_name() or "").strip(); value = ""; web = web or role == "webarea"; act = role in ACTS
            if role in ("textfield", "statictext"):
                try: t = Atspi.Text.get_text(e, 0, min(400, Atspi.Text.get_character_count(e))).replace("￼", "").strip()
                except Exception: t = ""
                if role == "textfield": value = t
                else: name = name or t
            try: x = e.get_extents(Atspi.CoordType.SCREEN)
            except Exception: x = None
            at = len(R); R.append(None); said = []
            if st.contains(S.SHOWING) or depth < 3:
                for i in range(min(e.get_child_count(), 500)):
                    c = e.get_child_at_index(i); t = walk(c, web, (name or up) if act else up, depth + 1) if c else ""
                    if t: said.append(t)
            said = " ".join(said)[:200]; name = name or (said if act and role != "textfield" else "")
            if x and x.width > 0 and (act or name or value):
                R[at] = {"role": role, "name": name[:400], "value": value, "x": ox + x.x * s, "y": oy + x.y * s, "w": x.width * s, "h": x.height * s, "off": not st.contains(S.SHOWING) or x.width < 3 or x.height < 3, "web": web, "up": up[:400],
                         "states": [n for n, k in (("checked", S.CHECKED), ("selected", S.SELECTED), ("expanded", S.EXPANDED), ("focused", S.FOCUSED)) if st.contains(k)] + ([] if st.contains(S.SENSITIVE) or not act else ["disabled"])}
            return name or said
        try: walk(w, False, "", 0)
        except Exception: pass
        return {"items": [r for r in R if r], "box": self.now().get("win")}

    def board(self, text=None):
        """Reads (None) or sets the clipboard."""
        for r, w in (((["wl-paste", "-n"], ["wl-copy"]),) if WAYLAND else ()) + ((["xclip", "-sel", "c", "-o"], ["xclip", "-sel", "c", "-i"]), (["xsel", "-b", "-o"], ["xsel", "-b", "-i"])):
            if shutil.which(w[0]):
                if text is None: return out(*r, wait=1)
                try: p = subprocess.Popen(w, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, text=True); p.stdin.write(text); p.stdin.close(); return True
                except OSError: return False
        return None if text is None else False

    def clip(self, text):
        have = self.board()
        if have != self.mine: self.saved = have
        self.mine = text; return bool(self.board(text))

    def back(self):
        if self.mine is not None and self.saved is not None and self.board() == self.mine: self.board(self.saved)
        self.mine = self.saved = None

    def open(self, name):
        key = lambda t: re.sub(r"[\s_-]", "", t or "").lower()
        if not Gio: return None
        a = next((a for a in Gio.AppInfo.get_all() if key(name) in (key(a.get_name()), key(a.get_display_name()), key(a.get_executable()), key((a.get_id() or "").removesuffix(".desktop")))), None)
        if not a: return {"error": f"这台电脑没有装「{name}」"}
        was = self.window()[0]; a.launch([], None); t = time.monotonic()
        while time.monotonic() - t < 6:
            time.sleep(0.2); f = self.window()[0]
            if f and (f != was or key(f) == key(name)): return {"front": f}
        return {"front": a.get_name()}


class Line:
    def __init__(self, installed): self.fd = None; self.lock = threading.Lock(); self.heard = 0; self.watching = False; self.n = 0; self.waiting = {}; self.installed = installed; self.screen = Screen()

    there = property(lambda self: self.fd is not None and time.monotonic() - self.heard < 6)

    @staticmethod
    def port():
        for p in glob.glob("/sys/class/tty/ttyACM*"):
            d = os.path.realpath(p + "/device/..")
            try:
                if open(d + "/idVendor").read().strip() == VID and open(d + "/idProduct").read().strip() == PID: return "/dev/" + os.path.basename(p)
            except OSError: pass

    def send(self, m):
        d = json.dumps(m, ensure_ascii=False).encode() + b"\n"
        with self.lock:
            while d and self.fd is not None:
                try: d = d[os.write(self.fd, d):]
                except BlockingIOError: select.select([], [self.fd], [], 0.2)
                except OSError: return

    def hello(self): w, h = self.screen.size; s, ox, oy = self.screen.fit(); self.send({"hello": {"os": "linux", "natural": False, "screen": [w, h], "area": [ox, oy, w * s, h * s], "installed": self.installed, "version": 1}})

    def run(self):
        threading.Thread(target=self.beat, daemon=True).start()
        while True:
            p = self.port()
            try: fd = os.open(p, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK) if p else None
            except OSError: fd = None
            if fd is None: time.sleep(1); continue
            try: tty.setraw(fd)
            except Exception: pass
            self.fd = fd; buf = b""; self.hello()
            if self.installed: threading.Timer(3, self.ahead).start()
            while True:
                try: select.select([fd], [], [], 5); b = os.read(fd, 1 << 16)
                except BlockingIOError: continue
                except OSError: break
                if not b: break
                *L, buf = (buf + b).split(b"\n")
                for l in L:
                    try: m = json.loads(l)
                    except ValueError: continue
                    if isinstance(m, dict): self.heard = time.monotonic(); self.got(m)
            with self.lock: self.fd = None; os.close(fd)
            self.watching = False; self.drop(); time.sleep(0.5)

    def ahead(self):
        """Kept for agents that start before the box is plugged in."""
        if self.there: [self.mcp({"jsonrpc": "2.0", "id": i, "method": m, "params": p}, lambda r: None) for i, (m, p) in enumerate((("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "KVMBox", "version": "1"}}), ("tools/list", {})))]

    def beat(self):
        last = 0
        while True:
            if self.fd is not None and (self.watching or time.monotonic() - last > 1.5): last = time.monotonic(); self.send({"now": self.screen.now()})
            time.sleep(0.04 if self.watching else 0.2)

    def drop(self): w, self.waiting = self.waiting, {}; [f(None) for f in w.values()]

    def got(self, m):
        if "hello" in m: self.drop(); self.hello()
        elif "watch" in m:
            self.watching = m["watch"]
            if not self.watching: threading.Timer(0.6, lambda: self.watching or self.screen.back()).start()
        elif "mcp" in m: f = self.waiting.pop(m["mcp"], None); f and f(m.get("r") or {})
        elif "ask" in m: threading.Thread(target=self.answer, args=(m,), daemon=True).start()

    def answer(self, m):
        s = self.screen
        try: r = {"now": s.now, "tree": s.tree, "clip": lambda: s.clip(m["text"]), "open": lambda: s.open(m["name"])}.get(m["ask"], lambda: None)()
        except Exception as x: r = {"error": repr(x)} if m["ask"] == "open" else None
        self.send({"id": m["id"], "data": r})

    def mcp(self, m, back):
        """An agent's message goes to the box as it is. What the box said about itself is kept, so that an agent may start before the box is plugged in."""
        how, i = m.get("method") or "", m.get("id"); keep = DATA + "/mcp-" + how.replace("/", "-") + ".json"; first = how in ("initialize", "tools/list")

        def lost(why):
            if i is None: return
            if first and os.path.exists(keep): return back({**json.load(open(keep)), "id": i})
            back({"jsonrpc": "2.0", "id": i, **({"result": {"isError": True, "content": [{"type": "text", "text": why}]}} if how == "tools/call" else {"error": {"code": -32000, "message": why}})})

        def done(r):
            if r is None: return lost("盒子中途断开了，这一步做没做完不知道。先 look 看一眼，再决定要不要重做。")
            if r and first: json.dump(r, open(keep, "w"))
            if r: back(r)
        if not self.there: return lost("没找到键鼠盒子：看看它的 USB 线插好没有。")
        with self.lock: self.n += 1; n = self.n; self.waiting[n] = done
        self.send({"mcp": n, "m": m})

    def door(self):
        s = socket.socket(socket.AF_UNIX); s.settimeout(1)
        try: s.connect(SOCK); sys.exit("KVMBox runs already")
        except OSError: pass
        if os.path.exists(SOCK): os.unlink(SOCK)
        s = socket.socket(socket.AF_UNIX); s.bind(SOCK); os.chmod(SOCK, 0o600); s.listen(16)

        def one(c):
            k = threading.Lock()

            def back(r):
                with k:
                    try: c.sendall(json.dumps(r, ensure_ascii=False).encode() + b"\n")
                    except OSError: pass
            for l in c.makefile("rb"):
                try: m = json.loads(l)
                except ValueError: continue
                if isinstance(m, dict): self.mcp(m, back)
            c.close()

        def loop():
            while True: threading.Thread(target=one, args=(s.accept()[0],), daemon=True).start()
        threading.Thread(target=loop, daemon=True).start()


def bridge():
    for k in range(100):
        s = socket.socket(socket.AF_UNIX)
        try: s.connect(SOCK); break
        except OSError:
            s.close()
            if not k: subprocess.Popen([sys.executable, HOME, "serve"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            time.sleep(0.1)
    else: sys.exit("KVMBox does not start")

    def back():
        while b := s.recv(1 << 16): sys.stdout.buffer.write(b); sys.stdout.buffer.flush()
        os._exit(0)
    threading.Thread(target=back, daemon=True).start()
    for l in sys.stdin.buffer: s.sendall(l if l.endswith(b"\n") else l + b"\n")
    time.sleep(1)


def register(home, program):
    """The agents on this computer get the box as an MCP server called "kvm". Only those that are here; what else stands in their files stays as it is."""
    done = []; there = lambda p: os.path.exists(f"{home}/{p}"); cmd, args = sys.executable, [program, "mcp"]

    def save(p, t):
        b = p + ".before-kvm"; mode = os.stat(p).st_mode & 0o777 if os.path.exists(p) else 0o600
        if os.path.exists(p) and not os.path.exists(b): shutil.copy2(p, b)
        with open(p + ".new", "w") as f: f.write(t)
        os.chmod(p + ".new", mode); os.replace(p + ".new", p); return True

    def put(f):
        p = f"{home}/{f}"; t = open(p).read() if os.path.exists(p) else ""
        try: o = json.loads(t) if t.strip() else {}; o.setdefault("mcpServers", {})["kvm"] = {"command": cmd, "args": args}
        except (ValueError, AttributeError, TypeError): return False  # not ours to understand
        return save(p, json.dumps(o, ensure_ascii=False, indent=2))
    if there(".claude.json") or there(".claude"):
        env = {**os.environ, "HOME": home, "PATH": f"{home}/.local/bin:/usr/local/bin:" + os.environ.get("PATH", "")}; c = shutil.which("claude", path=env["PATH"]); ok = False
        if c:
            try: subprocess.run([c, "mcp", "remove", "--scope", "user", "kvm"], env=env, capture_output=True, timeout=25); ok = subprocess.run([c, "mcp", "add", "--scope", "user", "kvm", "--", cmd, *args], env=env, capture_output=True, timeout=25).returncode == 0
            except (OSError, subprocess.TimeoutExpired): pass
        if ok or put(".claude.json"): done.append("Claude Code")
    if there(".config/Claude") and put(".config/Claude/claude_desktop_config.json"): done.append("Claude")
    if there(".codex"):
        p = f"{home}/.codex/config.toml"; t = open(p).read() if os.path.exists(p) else ""; new = f"[mcp_servers.kvm]\ncommand = {json.dumps(cmd)}\nargs = {json.dumps(args)}\n"
        t2 = re.sub(r"(?m)^\[mcp_servers\.kvm\]\n(?:(?!\[).*\n?)*", lambda m: new + "\n", t) if "[mcp_servers.kvm]" in t else t + ("" if not t else "\n" if t.endswith("\n") else "\n\n") + new
        if save(p, t2): done.append("Codex")
    for d, f, n in ((".cursor", ".cursor/mcp.json", "Cursor"), (".gemini", ".gemini/settings.json", "Gemini CLI"), (".codeium/windsurf", ".codeium/windsurf/mcp_config.json", "Windsurf")):
        if there(d) and put(f): done.append(n)
    return done


def ask(title, text, yes=None):
    """A window when the desktop has one to offer, else the terminal. True: agreed."""
    if shutil.which("zenity"): return subprocess.run(["zenity", "--question" if yes else "--info", "--no-markup", "--width=460", "--title", "KVM 盒子", "--text", title + "\n\n" + text] + (["--ok-label", yes, "--cancel-label", "以后再说"] if yes else []), stderr=subprocess.DEVNULL).returncode == 0
    if shutil.which("kdialog"): return subprocess.run(["kdialog", "--title", "KVM 盒子"] + (["--yes-label", yes, "--no-label", "以后再说", "--yesno"] if yes else ["--msgbox"]) + [title + "\n\n" + text], stderr=subprocess.DEVNULL).returncode == 0
    print("\n" + title + "\n\n" + text); return not yes or input(f"\n{yes}？(y/n) ").strip().lower() in ("y", "yes", "是")


def setup():
    line = Line(False); threading.Thread(target=line.run, daemon=True).start()
    if not ask("让 AI 用这个盒子操作这台电脑", "同意后会做这几件事：\n\n•  装一个小程序，开机自动运行。它告诉 AI 屏幕上有哪些按钮，帮 AI 打中文。\n•  让它能用盒子的 USB 线（系统会问一次管理员密码）。\n•  把盒子接到这台电脑上的 AI：Claude Code、Claude、Codex、Cursor、Gemini CLI、Windsurf，有哪个接哪个。\n\nAI 能看到屏幕，也能用键盘鼠标。你一碰鼠标键盘，它就停。发送、删除、付款要你先同意。\n\n装好后不再弹窗口。在 AI 里新开一个对话，直接说要做什么。", "同意并安装"):
        line.send({"later": True}); time.sleep(0.3); return
    os.makedirs(DATA, mode=0o700, exist_ok=True); shutil.copyfile(os.path.abspath(__file__), HOME)
    rule = f'SUBSYSTEM=="tty", ATTRS{{idVendor}}=="{VID}", ATTRS{{idProduct}}=="{PID}", TAG+="uaccess", ENV{{ID_MM_DEVICE_IGNORE}}="1"'; R = "/etc/udev/rules.d/70-kvmbox.rules"
    if not os.path.exists(R): subprocess.run(["pkexec" if shutil.which("pkexec") else "sudo", "sh", "-c", f"printf '%s\\n' '{rule}' > {R}; udevadm control --reload; udevadm trigger --subsystem-match=tty"])
    auto = os.path.expanduser("~/.config/autostart"); os.makedirs(auto, exist_ok=True); open(auto + "/kvmbox.desktop", "w").write(f"[Desktop Entry]\nType=Application\nName=KVMBox\nExec={sys.executable} {HOME} serve\nNoDisplay=true\n")
    if Gio: out("gsettings", "set", "org.gnome.desktop.interface", "toolkit-accessibility", "true")
    who = register(os.path.expanduser("~"), HOME); line.send({"bye": True}); time.sleep(0.3)
    if line.fd is not None: os.close(line.fd); line.fd = None
    subprocess.Popen([sys.executable, HOME, "serve"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    if not who: ask("装好了，还要接上你的 AI", f"这台电脑上没找到认识的 AI。把下面这行填成它的 MCP 命令：\n\n{sys.executable} {HOME} mcp")  # only when something is left to do


if __name__ == "__main__":
    how = sys.argv[1] if len(sys.argv) > 1 else ""
    if how == "mcp": bridge()
    elif how == "register": print("、".join(register(sys.argv[2], HOME)))
    elif how == "serve": os.makedirs(DATA, mode=0o700, exist_ok=True); l = Line(True); l.door(); l.run()
    else: setup()
