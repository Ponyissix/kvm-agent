"""A list of steps goes in, the box's mouse and keyboard do them in one go, the text on the screen comes back. Recoverable failures can request a scoped visual review.
Places come from the text on the picture; when the little program runs on the computer (helper), also from the names of its controls."""
import base64, contextlib, functools, io, json, os, re, threading, time
from eye import ALL, H, W, NoPicture
from form_fields import PRIVATE as HIDE, blocked, shown
from hands import MOD
from recovery import recover_target
import review_frame
HERE = os.path.dirname(os.path.abspath(__file__)); CONF = os.path.join(HERE, "conf.json")
ACTS = {"button", "link", "checkbox", "combobox", "menubutton", "menuitem", "option", "radiobutton", "slider", "switch", "tab", "textfield", "treeitem", "cell", "incrementor", "listitem", "dockitem"}
RISKY = "发送|發送|傳送|传送|送出|send|删除|刪除|delete|付款|支付|付费|付費|pay|购买|購買|buy|购物车|購物車|領券|领券|下单|下單|提交|submit|发布|發布|發佈|发表|發表|publish|post|转账|轉帳|轉賬|清空|抹掉|erase|格式化|登出|退出登录|退出登錄"
ALLOW = "允许|允許|allow|同意|agree|授权|授權|authorize"
GUARDED = "想要使用你|想要使用您|想要存取|想要访问你|想要訪問|想要进行更改|想要進行更改|想要更改|wants to use your|wants to access|wants to make changes|输入密码以允许|輸入密碼以允許|enter your password to allow"  # how the windows of the system begin that want a password or a permission
CHAT = ("wechat", "lark", "feishu", "messages", "mail", "telegram", "slack", "qq", "dingtalk", "whatsapp", "discord", "outlook", "teams", "微信", "企业微信", "企業微信", "飞书", "飛書", "信息", "訊息", "邮件", "郵件", "钉钉", "釘釘")
WECHAT = ("wechat", "微信")
REMOTE = ("uu远程", "uuremote", "parsec", "screen sharing", "螢幕共享", "屏幕共享", "todesk", "awesun", "向日葵", "sunloginclient", "rustdesk", "anydesk", "teamviewer", "windows app", "microsoft remote desktop", "moonlight", "vnc viewer", "jump desktop", "splashtop", "parallels desktop", "vmware fusion", "utm")
ROLL = ("down", "up", "left", "right")
abroad = lambda f: bool(f) and any(r in f.lower() for r in REMOTE)  # the name of a window that shows another computer
norm = lambda t: re.sub(r"[\s·.,，。:：;；…!！?？|｜~～^＾♥●○◎>＞<＜]", "", t).lower()
ONCE = "下载|下載|download|加入|添加|新增|新建|创建|建立|add|new|create|拨打|撥打|呼叫|call|打印|列印|print|赞|讚|收藏|关注|關注|追蹤|like|follow|star|播放|暂停|暫停|play|pause|静音|靜音|mute|录制|錄製|录音|錄音|record|心形|爱心|愛心|喇叭|铃|鈴|bell|订阅|訂閱|subscribe|开关|開關|toggle|展开|展開|收起|折叠|摺疊"  # a second click would do it twice or take it back, and nothing might be seen of the first
EDGE = "dock|程序坞|程式塢|桌面|desktop|任务栏|工作列|taskbar|菜单栏|菜單列|选单列|選單列|状态栏|狀態列|menu ?bar|屏幕|螢幕"  # says itself that it is not in the window
SECRET = ("SecurityAgent", "coreauthd")  # the windows of the system that ask for a password
CELLS = [(x, max(28, y), x + 120, y + 120) for y in range(0, H, 120) for x in range(0, W, 120)]
danger = lambda t: re.fullmatch(f"(立即|确认|確認|一键)?({RISKY})(笔记|消息|訊息)?", t.strip(), re.I)


LEAVES = "关闭|關閉|close|退出|結束|结束|quit|exit|离开|離開|取消|cancel|确定|確定|确认|確認|\\bok\\b|完成|done|保存|存储|儲存|save|移除|remove|重置|reset|替换|取代|replace|安装|安裝|install|更新|update|重启|重新啟動|restart"  # nobody is led through these: they end something or change it
EDITS = "编辑|編輯|edit|修改|更改|改名|重命名|rename|备注|備註|设为|設為|set as|置顶|置頂|pin|移动|移動|move|转发|轉發|forward|分享|share|回复|回覆|reply|评论|評論|comment|接受|accept|拒绝|拒絕|decline|reject|屏蔽|拉黑|block|举报|舉報|report|静音|靜音|mute|归档|歸檔|archive|粘贴|貼上|paste|剪切|剪下|撤销|撤銷|undo|还原|還原|恢复|恢復|restore|开始|開始|start|停止|stop|运行|執行|run|通话|通話|写信|寫信|compose|上传|上傳|upload|导出|匯出|export|导入|匯入|import"
SEARCH = re.compile("搜|查找|尋找|search|find", re.I)
tame = lambda t: not (danger(t) or re.search("|".join((RISKY, ONCE, LEAVES, EDITS, ALLOW)), t, re.I))  # only looks at something: it may be walked to, and through. What changes something is meant for what is open now, and the map may know it from another note, another person


def spare(f):
    """The map only helps: when something is wrong with it, the steps go on without it."""
    @functools.wraps(f)
    def g(self, *a):
        try: return f(self, *a)
        except Exception as x: print("atlas:", f.__name__, type(x).__name__, x, flush=True); self.walk = None
    return g
HAND = "负责人动了鼠标或键盘，已交还控制权。本轮停止，不要立即重试。下次先核对屏幕，已经办成的不要重做"


def without(pic, box):
    """The picture as a JPEG with one part of it grey. On a copy: the picture itself is still compared with later ones."""
    i = pic.image().copy(); i.paste((128, 128, 128), box); f = io.BytesIO(); i.save(f, "JPEG", quality=90); return f.getvalue()


class Wrong(Exception): pass
class Unconfirmed(Wrong): pass  # requested UI state was not observed
class Missing(Wrong): pass  # only a failed read, never a permission or identity failure
class InUse(Exception):
    """Only an explicit, identified takeover is a user action."""
    def __init__(self, reason=None):
        super().__init__(HAND if reason is None else f"控制已暂停：{reason}。本轮停止。下次先核对屏幕，已经办成的不要重做")
class Halt(Exception): pass
class Moved(Exception): pass  # it stands somewhere else by now


LISTED = re.compile(r"(?:\[\w+\]\s*)?(.*?)\s*@\s*(\d{1,4})\s*[,，]\s*(\d{1,4})")  # how things are written in what we give back: [button] 搜索@372,242

BARE = re.compile(r"[(（]?\s*(\d{1,4})\s*[,，\s]\s*(\d{1,4})\s*[)）]?")  # a place written where a name belongs
CUT = re.compile(r"(…|⋯|\.{2,}|。{2,})\s*$")  # a name the program had no room for
TOEND = re.compile("到头|到頭|到顶|到頂|到底|end|top|bottom", re.I)
PARTS = re.compile(r"搜[尋寻索一].*|[尋寻]找.*|[發发][現现]|聊天.*|微信|通[訊讯][錄录]|朋友圈|[動动][態态].*|影音[號号]|[視视][頻频].*|直播.*|看一看|游[戲戏]|遊戲|小[程][序式].*|收藏|[設设][置定]|手[機机]|更多|返回|[關关][閉闭]|取消|[確确][定認认]|完成|登[錄录入].*|[進进]入微信|[切][換换].*|[讚赞]|[評评][論论].*|回[覆复]|拒[絕绝]|接受|同意|添加.*|新增.*|[輸输]入.*|表情.*|文件|[檔档]案|截[圖图]|[語语]音.*|[複复][製制]|[貼贴]上|粘[貼贴]|[轉转][發发]|引用|撤回|多[選选]|全[選选]|[隱隐]藏.*|[顯显]示.*|[關关][於于].*", re.I)  # WeChat's own buttons: these are no chats
STATES = re.compile(r"(.+?)(?:\s+(?:checked|selected|expanded|disabled|focused))+")  # what our list writes behind a name is no part of it

FIELD = re.compile(r"(?:输入|輸入|打字|写字|寫字|文本|编辑|編輯)(?:文字|消息|訊息|内容|內容)?的?(?:框|栏|欄|条|條|区域|區域|区|區|地方|位置)|(?:message|text|chat|input) ?(?:input ?)?(?:box|field|area)", re.I)
BEHIND = re.compile(r"[里裡内內中]?[面边邊]?的?(?:空白|空的|中间|中間|正中)?的?(?:处|處|地方|区域|區域|部分|位置|那[块塊片])?(?:[（(]有内容[)）])?(?:at the bottom|below)?(?:[，,、；;（(].*)?")
OTHERS = re.compile("搜|查找|尋找|寻找|search|find|密码|密碼|password|验证|驗證|备注|備註|公告|名[称稱字]|[昵暱][称稱]|标[签题]|標[籤題]|评论|評論|朋友圈|笔记|筆記|收藏|描述|手机|手機|电话|電話|金额|金額|地址|[账賬帳][号號]", re.I)
BESIDE = re.compile("(?:图标|圖標|圖示|按钮|按鈕|按键|按鍵|表情|笑脸|笑臉|文件夹|資料夾|剪刀|话筒|話筒|麦克风|麥克風|加号|加號|图片|圖片|icon|button)$", re.I)
TALK = re.compile("聊天|消息|訊息|讯息|信息|对话|對話|会话|會話|底部|下方|最下|下面|下边|下邊|右侧|右側|右边|右邊|传送|傳送|发送|發送|微信|wechat|chat|message", re.I)


def writes(t):
    """Is it the place where one writes in a chat that is meant, in whatever words? Not what stands beside it (输入框下边的笑脸图标), not the field of a search, a name or a notice."""
    t = re.sub(r"\s+", " ", t.strip()); m = None
    for m in FIELD.finditer(t): pass
    return bool(m and not OTHERS.search(t) and not BESIDE.search(t) and BEHIND.fullmatch(t[m.end():].strip()) and (TALK.search(t[:m.end()]) or re.fullmatch("[空白色文字的那这這个個条條片块塊长長大一当當前 ]*", t[:m.start()])))


LONG = re.compile(r"(?:hold|long ?press|long|长按|長按|按住)\s*(\d+(?:\.\d+)?)?\s*(?:s|sec|秒|秒钟|秒鐘)?", re.I)  # a long press, so many seconds (1 when not said)
SIGNS = {"⌘": "cmd", "⌃": "ctrl", "⇧": "shift", "⌥": "alt", "opt": "alt", "ctl": "ctrl"}
WAYS = {"down": "下", "up": "上", "left": "左", "right": "右"}


def held(p):
    """「hold ctrl」「按住 cmd+shift」「ctrl」: modifier keys held down for the whole step, written as hands.key reads them. None: these are other words."""
    w = re.sub(r"^(?:hold|with|按住|按着|按著)\s*", "", p.strip().lower()); k = [SIGNS.get(x.strip(), x.strip()) for x in w.split("+")]
    return "+".join(k) if w and all(x in MOD for x in k) else None


def kept(o):
    """What the result says about a press that was held."""
    m, h = o.get("mods"), o.get("hold"); return f"（{'按住 ' + m if m else ''}{'，' if m and h else ''}{f'长按 {h:g} 秒' if h else ''}）" if m or h else ""


cleaned = lambda t: [l.strip() for l in t.splitlines() if l.strip() and not l.strip().startswith("#")]
needs_yes = lambda l: "ok" in [p.strip() for p in l.split(" | ")[1:]]


class Feed:
    """A list that is still being written: its first lines are done while the next ones come in over the cable. Nothing that needs the person's yes comes this way."""
    def __init__(self): self.lines = []; self.over = False; self.picture = False; self.c = threading.Condition()

    def add(self, text="", over=False, picture=False):
        with self.c: self.lines += cleaned(text); self.over |= over; self.picture |= picture; self.c.notify_all()

    def wait(self, k, limit):
        """True once line k is there or nothing more will come."""
        with self.c: return self.c.wait_for(lambda: len(self.lines) > k or self.over, limit)


class Steps:
    bare = False  # the program opened last is in front, but no window of it is to be seen

    def __init__(self, eye, hands, helper):
        self.eye, self.hands, self.helper = eye, hands, helper; self.E = []; self.pic = None; self.reached = None; self.clicked = self.sent = False; self.read_at = None; self.t0 = 0; self.old = None; self.told = 0; self.title = self.shown = ""; self.shut = None; self.there = ""; self.came = []
        try: self.conf = json.load(open(CONF))
        except (OSError, ValueError): self.conf = {}

    # ---- the computer ----
    @property
    def os(self): return self.helper.hello.get("os") or self.conf.get("os") or ""

    @property
    def mac(self): return self.os in ("mac", "")

    def save(self): json.dump(self.conf, open(CONF, "w"))

    def need_os(self):
        if not self.os: raise Wrong("还不知道这台电脑是什么系统，先加一行 os mac、os windows 或 os linux（看屏幕就知道），盒子会记住")

    def ask(self, what, wait=8, **k): return self.helper.ask(what, wait, **k) if self.helper.here else None
    # who looks for a thing without a name, and is there anybody who can: kvm.py puts the assistant in the box here
    atlas = None; walk = None; lately = None; detour = []; led = []; touched = ""; L = []  # the map (atlas.py): the press whose result is still to come; what was read last, (when, fingerprints); the presses that were added to get to a name, in this step and in this list; what was pressed last
    icons = None; recalled = None  # things without a name that were found before (icons.py); the one just clicked that was known from there

    def find(self, what, picture, wait, at=None): return self.ask("point", wait, thing=what, picture=picture)
    def judge(self, Q, jpeg, wait=12): return None  # is it so, what these questions say of a picture? None: nobody can look
    def eyes(self): return self.helper.here

    def front(self): return (self.helper.now() or {}).get("front")

    def holding(self, o):
        """The modifier keys of `| hold ctrl`, held down around what the mouse does."""
        return self.hands.holding(o["mods"]) if o.get("mods") else contextlib.nullcontext()

    def stopped(self):
        """The person said stop. While a key is held down the computer repeats it, and to guard() that looks like somebody typing: then only this counts."""
        if getattr(self.helper, "takeover", 0) > self.t0: raise InUse
        if getattr(self.helper, "unknown_input", 0) > self.t0: raise InUse("输入来源未确认（设备）")
        if self.helper.halt > self.t0: raise Halt

    def check_input(self):
        """Runs inside the USB write loop. Never block for a status request."""
        self.stopped()
        if self.controlled and not self.helper.here: raise InUse("助手连接中断")

    controlled = False

    def claim(self, alone):
        """Watching streams status only. The Mac lends its pointer separately,
        on the UI thread, after installing the actual input monitors."""
        h = self.helper
        self.controlled = getattr(h, "control_required", False) or "control" in (h.hello.get("can") or ())
        if self.controlled: h.watch(True)
        while not alone():
            self.stopped()
            n = h.now()
            if n and n.get("locked"): return "电脑锁着，没有动。等用户解开"
            if not (n and n.get("speaking")):
                if self.controlled:
                    self.check_input()
                    reply = h.ask("control", 2)
                    self.check_input()
                    if reply == "ready": break
                    if reply == "cooldown": raise InUse("上次接管后的等待时间未满")
                    if reply == "interrupted": raise InUse("控制请求被中断")
                    if reply == "off": raise InUse("助手未就绪")
                    if reply is None: raise InUse("申请控制权超时")
                    if reply != "wait": raise InUse("未识别的控制响应")
                elif not n or n["input"] <= self.hands.mine + 0.4 or time.monotonic() - n["input"] >= 1.5:
                    break  # older helpers only supply the combined idle clock
            if time.monotonic() - self.t0 > 40: return "控制已暂停：等了 40 秒仍未空闲，没有动"
            time.sleep(0.2)
        if not self.controlled and not alone(): h.watch(True)
        self.stopped()


    def guard(self):
        """Stops when a person took over. Without the helper the box cannot know."""
        self.check_input(); n = self.helper.now()
        # A blocking status request may have raced a takeover. An attribution
        # applies only to this sample, never to the next report or a legacy Mac.
        self.check_input()
        if self.controlled and n and n.get("ownInput") is True: return
        if n and n["input"] > self.hands.mine + 0.4 and n["input"] > self.began:
            self.back = None  # no input method shortcut after an ambiguous handoff
            raise InUse("输入来源未确认（输入时间异常）")

    def hush(self):
        """The person has begun to say something to KVMBox: nothing new is begun until they have finished. It says so about once a second; when that stops, we go on."""
        while 0 <= time.monotonic() - self.helper.held < 2.5: self.guard(); time.sleep(0.03)

    @property
    def reached(self):
        """The program we work in. A password window that comes in between is not one: when the person is done with it, we are still where we were."""
        return self.workplace

    @reached.setter
    def reached(self, f):
        if f not in SECRET: self.workplace = f

    def follow(self):
        f = self.front()
        if f and f != self.reached and self.clicked: self.reached = f
        return self.reached

    def asks(self):
        """A window that asks for a password is the person's alone, whoever made it come up."""
        if self.front() in SECRET: raise Wrong("电脑上弹出了密码窗口（比如钥匙串），在等负责人自己处理，没有动。不要碰它，等他处理完再来")

    @property
    def away(self):
        """Is the window of another computer in front, and may we press in it?"""
        f = self.front(); return abroad(f) and f == self.there

    def heavy(self, n):
        """Does a button of this name do something that is asked about first? Over there the questions of the system itself count too, they look like any other picture."""
        return danger(n) or self.away and bool(re.search(ALLOW, n, re.I))

    def ready(self, o=None):
        """Before anything is pressed: nobody else there, the right program in front, no window that asks for a password or passes keys on to another computer."""
        self.guard(); self.asks(); f = self.front()
        if abroad(f) and f != self.there: raise Wrong(f"最前面是 {f}，按键会传到另一台电脑，没有按。只有用户自己在那个窗口里、又亲口说要在那边做的，才能在里面点和打字。不要换办法再试，把这一点告诉他")
        if f and self.reached and f != self.reached:
            if self.clicked: self.reached = f
            else: raise Wrong(f"前面换成了 {f}，不是 {self.reached}，没有动")

    # ---- what is on the screen ----
    def look(self, fresh=True): self.pic = self.eye.see(fresh); return self.pic

    def window(self):
        if self.E and self.box: return self.box
        w = (self.helper.now() or {}).get("win"); return tuple(w) if w and w[2] - w[0] > 60 and w[3] - w[1] > 40 else ALL

    box = None; over = []  # what floats over the window in front and belongs to other programs: [{name, boxes, items}]

    def text(self, whole=False):
        self.look(); t = time.monotonic(); L = self.eye.lines(self.pic, ALL if whole else self.window())
        if not whole and not self.E: self.L = L; self.read(t, (l[0] for l in L))
        return L

    def tree(self):
        """What the front window says about itself, [] when it says nothing useful or there is no helper."""
        t = time.monotonic(); self.look(); d = self.ask("tree") or {}; self.E = d.get("items") or []; self.box = tuple(d["box"]) if d.get("box") else None; self.over = d.get("over") or []; self.title = next((e["name"] for e in self.E if e["role"] == "window"), "")
        if sum(bool(e["name"] or e["value"]) for e in self.E) < 8: self.E = []
        if self.E: x0, y0, x1, y1 = self.window(); self.read(t, (e["name"] for e in self.E if e["name"] and not e["off"] and x0 <= e["x"] + e["w"] / 2 < x1 and y0 <= e["y"] + e["h"] / 2 < y1))
        return self.E

    # ---- the map: what came of a press, and what stands behind which button ----
    @spare
    def read(self, t, names):
        if self.atlas and self.began: self.lately = t, self.atlas.marks(names)

    def mapped(self):
        """The program whose map counts here, None where there is none: the window of another computer, a window that wants a password, no helper."""
        f = self.front() if self.atlas and not self.off else None; return f if f and f not in SECRET and f != "KVMBox" and not abroad(f) else None

    off = False  # the map is left alone: `chat` checks every step by itself, and whom one writes to is nobody's business

    def glance(self):
        """What is to be read now, as fingerprints."""
        if not self.tree(): self.text()
        return self.lately[1] if self.lately else frozenset()

    @spare
    def arrived(self):
        """The press before this one: what has been read since is what came of it."""
        w = self.walk
        if w and self.lately and self.lately[0] > w.t + 0.1:
            if self.mapped(): self.atlas.learn(w, self.lately[1], self.kind())
            self.walk = None; return w

    def kind(self): return "tree" if self.E else "text"

    @spare
    def set_out(self, act, name):
        """Just before something is pressed. What was read last tells where we are, if nothing was pressed since."""
        was = self.arrived(); self.walk = None; f = self.mapped()
        if not f or not name or len(name) > 40 or HIDE.search(name): return
        if was and was.app == f and act.startswith("click "): self.atlas.follows(was, *((act[10:], "see ") if act.startswith("click see ") else (name,)))  # it stands behind the press before it
        s = self.lately if self.lately and (not self.pressed_at or self.lately[0] > self.pressed_at) and time.monotonic() - self.lately[0] < 20 else None
        self.walk = self.atlas.begin(f, act, name, s[1] if s else None)

    @spare
    def recollect(self, pic, box):
        """Pressed without anything having been read (known): the map still has to know what was there before. Read now from the picture of then, while the program is busy with its answer."""
        w = self.walk
        if w and w.before is None: v = self.atlas.begin(w.app, w.act, w.name, self.atlas.marks(l[0] for l in self.eye.lines(pic, box))); v.t = w.t; self.walk = v

    pressed_at = 0  # when something was last done with the mouse or the keys

    def act(self, what, see=False):
        """What a press is called on the map: a thing without a name by what it is known as among the icons."""
        if not see: return "click " + norm(what)
        e = self.icons.entry(self.front(), what) if self.icons else None; return "click see " + (e[0]["id"] if e else norm(what))

    def there_yet(self, limit, main=False, whole=False):
        """Waits for what came of the last press before. True: it is there. False: something else, or nothing. None: nobody knows what to look for. whole: nearly all of it has to be there."""
        w = self.walk; t = time.monotonic()
        if not w or not self.mapped() or not self.atlas.tells(w): return None
        while True:
            self.guard(); n = self.glance()
            if self.lately[0] > w.t and (self.atlas.whole(w, n) if whole else self.atlas.came(w, n, main)): return True
            if time.monotonic() - t > limit: return False
            time.sleep(0.04)

    def assure(self):
        """Before keys or a click go to whatever is there now. When the last press is well known, it has to have led where it always leads: otherwise they would hit something else. One that is not known yet
        is looked at for a moment, so that it will be."""
        w = self.walk
        if not w or not self.mapped(): return
        if self.atlas.sure(w):
            if self.there_yet(max(1.5, 3 * self.atlas.took(w)), True) is False and self.atlas.sure(w, self.kind()):
                self.arrived(); raise Wrong(f"按了「{w.name}」，出来的跟以前每次都不一样，后面的没有按，免得按错地方。看清屏幕现在是什么，再接着来")
        elif w.before is not None and self.atlas.tried(w) < 3: self.settle(0.1, 0.8); self.glance()

    def lead(self, want, see=False):
        """A name that is not to be seen, but known to stand behind another button of this program: goes there, at most three presses, each of them checked. False: nobody knows the way."""
        f = self.mapped()
        if not f or len(self.detour) >= 3 or len(norm(want)) < 2 and not see or not tame(want) or writes(want): return False
        if self.walk and time.monotonic() - self.walk.t < 1 and self.there_yet(1) is None and time.monotonic() - self.walk.t < 0.5: return False  # what was pressed last is still on its way
        now = self.lately[1] if self.lately and self.lately[0] > max(self.pressed_at, time.monotonic() - 0.6) else self.glance()
        def here(e):
            if not e["act"].startswith("click see "): return self.atlas.mark(e["name"]) in now and bool([p for p in self.named(e["name"], {}) if not p[3]] if self.E else self.where(e["name"], {}, self.L))
            i = next((i for i in self.icons.all.values() if i["id"] == e["act"][10:]), None) if self.icons else None; a = i and self.icons.find(f, i["names"][0], self.pic, self.window()); self.icons and setattr(self.icons, "last", None); return bool(a and a[2])
        harmless = lambda e: tame(e["name"]) and not self.heavy(e["name"]) and not (e["act"].startswith("click see ") and (not self.icons or any(i["id"] == e["act"][10:] and i["risky"] for i in self.icons.all.values())))
        mark = self.atlas.mark(self.act(want, True)[10:], "see ") if see else self.atlas.mark(want); path = self.atlas.way(f, mark, now, here, harmless)
        if not path: return False
        self.arrived()
        for act, name in path[:3 - len(self.detour)]:
            o = {"see": True} if act.startswith("click see ") else {}
            if o:
                i = next((i for i in self.icons.all.values() if i["id"] == act[10:]), None); p = i and self.recall(i["names"][0])
                if not p or p[2]: return False
                self.button((*p[:2], name, False), o, name)
            else:
                try: p = self.free(self.pick(name, {}, 2, way=False))
                except Wrong: break  # not there after all, or there are two of them
                self.button(p, {}, name)
            self.detour = [*self.detour, name]
            if self.there_yet(max(1.5, 3 * self.atlas.took(self.walk)) if self.walk else 1) is False: break
        return True

    def floats(self):
        """The things in what floats on top. Where nothing tells its names, the text in it."""
        for w in self.over:
            if not w.get("items"): w["items"] = [{"role": "statictext", "name": l[0], "value": "", "x": l[1], "y": l[2], "w": l[3], "h": l[4], "off": False, "states": [], "web": False, "up": ""} for b in self.covers(w) for l in self.eye.lines(self.pic, b)]
        return [e for w in self.over for e in w["items"]]

    def covers(self, w): return [b for b in w["boxes"] if (b[2] - b[0]) * (b[3] - b[1]) < 0.8 * W * H]  # one over the whole screen lets the mouse through, or it is only a frame

    def above(self, x, y): return next((w["name"] for w in self.over for b in self.covers(w) if b[0] <= x < b[2] and b[1] <= y < b[3]), None)

    def free(self, p):
        """Something floats over the middle of it: another place of it that is free, else say what is in the way. Only for what is known by name alone; text that was read is to be seen."""
        if len(p) < 5 or p[4].get("float") or not (n := self.above(*p[:2])): return p
        e = p[4]; x0, y0, x1, y1 = self.window()
        for u, v in ((0.25, 0.5), (0.75, 0.5), (0.5, 0.25), (0.5, 0.75), (0.1, 0.5), (0.9, 0.5)):
            x, y = round(e["x"] + e["w"] * u), round(e["y"] + e["h"] * v)
            if x0 <= x < x1 and y0 <= y < y1 and not self.above(x, y): return (x, y, *p[2:])
        raise Unconfirmed(f"「{e['name'] or e['value']}」在 {p[0]},{p[1]}，被浮在上面的「{n}」挡住了，没有点。先把「{n}」关掉或拖开")

    def settle(self, quiet=0.2, limit=1.5):
        t0 = ok = time.monotonic(); a = self.look()
        while time.monotonic() - t0 < limit:
            time.sleep(0.03); b = self.look()
            if a.diff(b, ALL, 40, step=4) > 0.004: ok = time.monotonic()
            elif time.monotonic() - ok >= quiet: break
            a = b

    def answered(self, before, limit, share):
        t = time.monotonic()
        while time.monotonic() - t < limit:
            if before.diff(self.look()) > share: return True
        return False

    def stirred(self, before, limit, dead):
        """Did the screen answer a click? What moves by itself (a video, captions that run along) does not count."""
        if not dead: return self.answered(before, limit, 0.00005)
        t = time.monotonic(); live = [c for c in CELLS if c not in dead]
        while time.monotonic() - t < limit:
            b = self.look()
            if sum(before.diff(b, c) * (c[3] - c[1]) * 30 for c in live) > 26: return True
        return False

    # ---- finding places ----
    def named(self, want, o, E=None):
        """(x, y, label, off, thing) of what carries this name; the most fitting kind only. E: in what floats on top, not in the window."""
        w = norm(want) or want; x0, y0, x1, y1 = self.window() if E is None else ALL; best = {}
        for e in self.E if E is None else E:
            if e["role"] in ("window", "webarea") or o.get("role") and e["role"] != o["role"]: continue
            t = [norm(e["name"])] + ([norm(e["value"])] if e["role"] in ("statictext", "textfield", "combobox", "button") else []); full = w in t
            if not full and (len(w) < 2 or not any(w in v for v in t)): continue  # one letter or digit stands in every other name
            if not full and len(max(t, key=len)) > 6 * len(w) + 12 and e["role"] not in ("link", "button", "option", "menuitem"): continue  # a whole paragraph is no place
            k = (0 if full else 2) + (0 if e["role"] in ACTS else 1); cx, cy = e["x"] + e["w"] / 2, e["y"] + e["h"] / 2; off = e["off"] or not (x0 <= cx < x1 and y0 <= cy < y1)
            if e["role"] in ("group", "unknown", "heading", "article", "row", "list") and e["h"] > 90: continue
            best.setdefault((off, k), []).append((round(cx), round(cy), f"{e['role']} {(e['name'] or e['value'])[:24]}", off, e))
        for off in (False, True):
            for k in range(4):
                P = []
                for p in best.get((off, k), []):  # a link and the text in it are one place
                    if not any(abs(p[0] - q[0]) < max(12, q[4]["w"] / 2) and abs(p[1] - q[1]) < max(10, q[4]["h"] / 2) for q in P): P.append(p)
                if P: return P
        return []

    rests = None  # where the sign on the desktop lies, as long as the mouse has not been needed

    def uncover(self):
        """What was looked for may lie under the sign while that rests: it goes aside, once. Not before all else has failed, or it would not go straight to its work."""
        (x, y), (x0, y0, x1, y1) = self.hands.pos, self.window()
        if self.hands.pos != self.rests or not (x0 - 45 < x < x1 + 35 and y0 - 45 < y < y1 + 25): return False
        self.guard(); self.hands.move(x - 60 if x > 80 else x + 60, y - 60 if y > 80 else y + 60); time.sleep(0.15); return True

    def where(self, want, o, T):
        """Places where this text stands: whole lines first, then parts of lines."""
        w = norm(want) or want; whole = [l for l in T if norm(l[0]) == w or (len(norm(l[0])) - len(w) in (1, 2) and norm(l[0]).endswith(w) and len(w) > 1)]; P = []
        if whole and len(w) > 4: whole += [l for l in T if l not in whole and CUT.search(l[0]) and norm(l[0]).startswith(w)]  # a list cuts long names short, and the same name stands whole above what is open now: which of them is meant, the words have to say
        for l in whole or [l for l in T if len(w) > 1 and w in norm(l[0])]:
            t = norm(l[0]); i = t.index(w); wide = lambda s: sum(1.0 if ord(c) > 0x2e80 else 0.55 for c in s) or 1; k = (wide(t[:i]) if i else 0) + wide(w) / 2; P.append((round(l[1] + l[3] * k / wide(t)), round(l[2] + l[4] / 2), l[0]))
        return P

    def desk(self):
        """The place where one writes in the open chat of WeChat, like a thing with a name. WeChat tells nobody what its parts are called, and an empty place has nothing on it to be read or to be recognised by: looked for on
        the picture it was found and then denied, three times in a row, 33 seconds (2026-12-17). Measured it takes a few hundredths of a second. None: another program is in front, or one cannot write there."""
        if self.E or (self.front() or "").lower() not in WECHAT: return None
        import wechat
        try: d = wechat.Desk(self, self.window(), self.tops())
        except Wrong: return None
        a, b, c, e = d.at  # at the end of what may stand in it already, so that the next words do not come into the middle of it
        return c - 24, max((b + e) // 2, e - 18), "textfield 输入框", False, {"role": "textfield", "name": "输入框", "value": "", "x": a, "y": b, "w": c - a, "h": e - b, "off": False, "states": [], "web": False, "up": "", "desk": d}

    def tops(self): z = tuple(self.helper.ours() or ()); return [[w["name"], *b] for w in self.over for b in self.covers(w)] + ([["KVMBox", *z]] if len(z) == 4 else [])

    def chatty(self, want, o):
        """May this be a chat in WeChat's list that is only out of view?"""
        return not (self.E or o.get("near") or o.get("ok") or o.get("role") or o.get("see") or o.get("double") or o.get("which") not in (None, 1) or len(norm(want)) < 2 or re.fullmatch(r"[\W\d_]*", want) or PARTS.fullmatch(want.strip()) or writes(want)) and (self.front() or "").lower() in WECHAT

    def along(self, want, o):
        """Looks through WeChat's list of chats, down and then up, for one that is out of view. Programs that tell what their parts are called say where such a thing is (pick rolls to it); WeChat says nothing, so `click 官方賬號` only told
        that it is not there, two lines below the edge (2026-12-17). None: no list is open. Left as it was when it is not found."""
        import wechat
        if not self.chatty(want, o): return None
        try: C = wechat.Chats(self, self.window(), self.tops())
        except Wrong: return None
        def seen():
            for _ in range(4):  # what is said meanwhile moves a chat to the top: what we point at has to look as it did when it was read
                self.guard(); self.asks(); a = self.look(); p = C.find(want)
                if not p or a.diff(self.look(), (C.x, p[1] - 18, C.right, p[1] + 24), step=1) < 0.03: return p
            return None
        pace = None
        def page(way, px):
            """Once round with the wheel. How far it went, 0 at the end. roll feels its way first, in three or four steps; here the next screen only has to begin with what stood at the end of this one."""
            nonlocal pace
            self.ready(); self.hands.move(*C.at); n, gap = self.turns(px / pace if pace else 0.5 * px); go = lambda way: self.push(n, gap, way, *C.at, self.window())[0]; d = go(way); lost = 0
            if not pace and d is not None and d < 0: lost = d; self.flip = {**self.flip, False: -self.flip[False]}; d = go(way)  # the wheel works the other way round here
            if d is None and not pace: go("up" if way == "down" else "down"); r = self.roll(way, C.at, px=round(0.5 * px)); pace = self.pace; return r.get("px", 0)  # so quick that nothing of the old screen is left; now we know how quick
            if d is None: return round(self.reach(n, gap) * pace)
            if d > 0: pace = max(pace or 0, d / self.reach(n, gap))
            return max(0, d + lost) if d > 0 else 0
        self.ready(); self.arrived(); self.walk = None; self.hands.move(*C.at); time.sleep(0.12); gone = 0; n = 1; top = False
        try:
            if p := seen(): return p
            R = C.rows(); high = bool(R) and abs(R[0][2] - C.top - 23) <= 2; low = False; b = time.monotonic()  # high: a row begins right at the top edge, so the list has not been rolled
            for way, limit in (("down", 6),) if high else (("up", 5), ("down", 10)):  # from the middle: what is new and what is pinned stands above, only old ones below
                s = 1 if way == "down" else -1
                while -s * gone > 40 and (px := page(way, min(-s * gone, C.page))): gone += s * px  # back to where it stood; that has been read
                while time.monotonic() - b < limit:
                    if not (px := page(way, C.page)): top, low = top or way == "up", low or way == "down"; break
                    gone += s * px; n += 1
                    if p := seen(): return p
            if high:  # back to the top in one go: how far does not matter there
                for _ in range(6):
                    self.ready(); self.hands.move(*C.at)
                    if self.push(18, 0.02, "up", *C.at, self.window())[0] == 0: break
                if p := seen(): return p  # it was not the top after all, or somebody has written meanwhile
                top = [r[0] for r in C.rows()[:1]] == [R[0][0]]
            while not high and abs(gone) > 40 and (px := page("up" if gone > 0 else "down", min(abs(gone), C.page))): gone -= px if gone > 0 else -px
        finally: self.spot = None; self.proven = False
        raise Missing(f"屏幕上没有「{want}」，聊天列表也滚着找过了（看了 {n} 屏{'，上面到顶了' if top else ''}{'，下面到底了' if low else '，再往下的没看'}），没有叫这个名字的。是聊天就用 chat 按微信号或群名找")

    def writing(self, want, o, limit=0):
        """desk, when that is what is meant. limit: the chat may only be coming up."""
        t = time.monotonic()
        while writes(want) and not self.tree() and not o.get("ocr"):
            self.guard(); d = self.desk(); n = o.get("near")
            if d and n and not (d[4]["x"] - 40 <= n[0] <= d[4]["x"] + d[4]["w"] + 40 and d[4]["y"] - 40 <= n[1] <= d[4]["y"] + d[4]["h"] + 60) and any(abs(p[0] - n[0]) <= 12 and abs(p[1] - n[1]) <= 12 for p in self.where(want, o, self.text())): return None  # somebody has written this word in the chat, and that is meant
            if d or time.monotonic() - t >= limit: return d
            time.sleep(0.05)

    def called(self, want, o):
        """Is something of exactly this name to be seen right now?"""
        P = self.named(want, o) if self.tree() else []
        return self.exact(want, P) or not P and any(norm(want) == norm(l[0]) for l in self.text())

    def listed(self, x, y):
        """The name of what has its middle here, the way our list writes places. None: nobody has told this place, it was made up."""
        E = self.tree(); T = [(e["name"] or e["value"], e["x"] + e["w"] / 2, e["y"] + e["h"] / 2) for e in E + self.floats() if not e["off"] and e["role"] not in ("window", "webarea")]
        if not E: T += [(l[0], l[1] + l[3] / 2, l[2] + l[4] / 2) for l in self.text()] + [(d[4]["name"], *d[:2]) for d in [self.desk()] if d]
        T = [(abs(cx - x) + abs(cy - y), n) for n, cx, cy in T if n and abs(cx - x) <= 6 and abs(cy - y) <= 6]; return min(T)[1] if T else None

    def exact(self, want, P): return bool(P) and (norm(want) or want) in (norm(P[0][4]["name"]), norm(P[0][4]["value"]))

    def carries(self, x, y):
        """The name of the smallest thing at this place."""
        T = [(e["w"] * e["h"], e["name"]) for e in self.tree() + self.floats() if e["name"] and e["x"] <= x <= e["x"] + e["w"] and e["y"] <= y <= e["y"] + e["h"] and e["h"] < 90] or [(l[3] * l[4], l[0]) for l in self.text() if l[1] - 12 <= x <= l[1] + l[3] + 12 and l[2] - 8 <= y <= l[2] + l[4] + 8]
        return min(T)[1] if T else ""

    def edge(self, x, y):
        """The strip along the edge of the screen this place is in, when the window in front does not reach there: the menu bar, the icons of the programs (the Dock) and of the desktop.
        Not everything outside the window: a panel of the program itself may stand beside it."""
        x0, y0, x1, y1 = self.window()
        return next((b for b in ((0, 0, W, min(y0, 28)), (0, max(y1, H - 90), W, H), (0, 28, min(x0, 90), H), (max(x1, W - 90), 28, W, H)) if b[0] <= x < b[2] and b[1] <= y < b[3]), None) if not self.above(x, y) else None

    def sight(self, want, o):
        """A thing without a name: a model looks at the picture and says where it is (sight.py; Sight.swift as long as the box has no key)."""
        if not self.eyes(): raise Wrong("看图找东西要靠电脑上的 KVMBox，现在没连着")
        was = None; self.recalled = None
        if self.icons and (r := self.recall(want) or self.atlas and self.lead(want, True) and self.recall(want)): return self.may(want, o, *r)
        for _ in range(2):
            self.guard(); self.asks(); self.follow(); pic = self.look(); point = lambda but=None: self.find(want, base64.b64encode(without(pic, but) if but else pic.jpeg(90)).decode(), 12); r = point(); self.guard()
            if r and r.get("sure") and not re.search(EDGE, want, re.I) and (d := self.edge(r["x"], r["y"])):  # a gear in the window is meant, and the one of the system settings in the Dock looks more like one: look again without that strip
                q = point(d); self.guard()
                if not (q and q.get("sure")) or self.edge(q["x"], q["y"]): raise Wrong(f"前面的窗口里没看到「{want}」，只有屏幕边上 {r['x']},{r['y']} 有个像的（Dock、菜单栏或桌面上的图标），没有点。要打开程序就写 open 程序名；真要点那一个，写明是 Dock、菜单栏还是桌面上的")
                r = q
            if not r: self.asks(); raise Wrong(f"没看成「{want}」：KVMBox 12 秒内没有回答，可能是网络慢，也可能是旧版")
            if "x" not in r: raise Wrong(r.get("why") or f"看了图，没找到「{want}」")
            x, y = r["x"], r["y"]
            if not r.get("sure"): raise Wrong(f"看了图，最像「{want}」的在 {x},{y}，再核对时又说不是，没有点。换个说法：它长什么样、在哪一块、旁边是什么")
            if pic.diff(self.look(), (x - 40, y - 25, x + 40, y + 25), 40) < 0.1 or was and abs(was[0] - x) < 10 and abs(was[1] - y) < 10: break  # still what was looked at; or seen twice in the same place, and only what lies behind it moves
            was = x, y
        else: raise Wrong(f"「{want}」那里的画面一直在变，没有点。等它停下来再试")
        if self.icons: self.icons.learn(self.front(), want, pic, ALL if re.search(EDGE, want, re.I) else self.window(), x, y, r.get("risky"), self.hands.pos)
        return self.may(want, o, x, y, r.get("risky"))

    def known(self, want, o):
        """One the memory is sure of. The whole window is not read first for something that happens to be called the same: on a screen that has just changed that took one to two seconds. None: the long way.
        Only one that was checked before and does not say 发送 or 删除 itself. (Reading just the little piece around it was tried: a pale 傳送 became 得送 there, 13 of 22 were missed.)"""
        self.recalled = None
        if not self.icons or not o.get("ok") and not self.icons.checked(self.front(), want) or o.get("ocr") or o.get("near") or o.get("which") not in (None, 1) or not self.icons.knows(self.front(), want) or self.exact(want, self.named(want, o) if self.tree() else []): return None
        was = self.icons.last; r = self.recall(want, False)
        if not r: self.icons.last = was; return None  # nobody has been told a place yet
        return self.may(want, o, *r, True)  # looks the same, stands among the same: it does not say anything else today

    def recall(self, want, ask=True):
        """(x, y, risky) of something that was found before and looks the same: at once when it also stands the same, after a yes of the model when it does not (ask: it may be asked)."""
        self.guard(); self.asks(); self.follow(); pic = self.look(); app = self.front(); box = ALL if re.search(EDGE, want, re.I) else self.window(); a = self.icons.find(app, want, pic, box)
        if not a and ask and self.icons.knows(app, want) and box[0] <= self.hands.pos[0] < box[2] and box[1] <= self.hands.pos[1] < box[3]:  # the pointer may lie on it, from the last click
            self.hands.move(min(W - 2, self.hands.pos[0] + 48), min(H - 2, self.hands.pos[1] + 48)); time.sleep(0.12); pic = self.look(); a = self.icons.find(app, want, pic, box)
        if not a: return None
        x, y, sure, risky = a
        if not sure and not ask: return None
        if not sure:
            r = self.find(want, base64.b64encode(pic.jpeg(90)).decode(), 12, (x, y)); self.guard()
            if not r or not r.get("sure") or abs(r["x"] - x) > 14 or abs(r["y"] - y) > 14: return None
            risky = risky or r.get("risky"); self.icons.also(app, want); self.icons.seen(app, want, pic, box, x, y)
        if pic.diff(self.look(), (x - 14, y - 14, x + 14, y + 14), 40) >= 0.1: return None  # no longer what was looked at
        self.recalled = app, want; return x, y, risky

    def portrait(self):
        """For survey.py: the picture, the program in front and its window. Nothing is touched."""
        self.asks(); f = self.front()
        if not f: raise Wrong("认不出最前面是哪个软件")
        if abroad(f): raise Wrong(f"{f} 里是另一台电脑的画面，不能认")
        pic = self.look(); return pic, f, self.window(), self.hands.pos

    def may(self, want, o, x, y, risky, checked=False):
        """Found. Does it send, delete or pay?"""
        if not o.get("ok") and risky: raise Wrong(f"「{want}」在 {x},{y}，看样子会发出去、删掉或花钱：先问负责人，再加 | ok")
        if not o.get("ok") and not checked:
            n = self.carries(x, y); bad = self.heavy(n)
            if self.icons: self.icons.check(self.front(), want, self.pic, x, y, not bad)
            if bad: raise Wrong(f"那里是「{n}」，会发出去、删掉或花钱：先问负责人，再加 | ok")
        return x, y, want, False

    # The model chooses from a bounded set. It cannot write a command, pass
    # an approval, change a recipient, supply content or replay the batch.
    diagnose = None
    reviewed = False
    review_budget = 0
    review_note = ""
    review_disabled = False

    def begin_review(self):
        self.review_disabled = False
        self.review_budget = 3
        self.reviewed = False
        self.review_note = ""

    def _review(self, phase, choices):
        if (self.review_disabled or not self.diagnose or self.reviewed or not self.review_budget or self.sent
                or getattr(self,"pressed",False) or not self.helper.here):
            return None,None
        self.ready()
        state = review_frame.surface(self.helper)
        if not state or abroad(state[0]) or state[0] in SECRET: return None,None
        private = state[0].lower() in CHAT
        self.reviewed = True
        self.review_budget -= 1
        try:
            pic = self.look()
            rows = self.eye.lines(pic,state[1])
            if any(review_frame.SECRET.search(t) or re.search(GUARDED,t,re.I) for t,*_ in rows):
                return None,None
            covers = [tuple(map(int,box)) for w in self.over for box in self.covers(w)]
            view = review_frame.View(state,pic,rows,self.E,private,phase=="navigate",covers)
            if not view.regions:
                choices = tuple(c for c in choices if c!="visual")
            self.ready()
            if state!=review_frame.surface(self.helper): raise Wrong("窗口已变，停止纠错")
            picture = view.controls() if "visual" in choices else view.diagram
            choice = self.diagnose(phase,choices,picture)
        except (Halt,InUse,Wrong): raise
        except Exception:
            self.guard()
            return None,None
        self.ready()
        if state!=review_frame.surface(self.helper): raise Wrong("视觉复核期间窗口已变，停止纠错")
        if not isinstance(choice,str) or choice not in choices: return None,None
        self.review_note = {
            "visual":"文字未命中，改用图形定位", "refresh":"可能仍在加载，重新读取",
            "alternate":"当前入口未命中，换一个入口", "inspect":"对局部候选逐字复核",
            "replan":"界面不符，需重新规划", "stop":"无法安全继续"
        }[choice]
        return choice,view

    def review_failure(self, phase, choices):
        return self._review(phase,choices)[0]

    def resolve(self, want, o, *args, **kw):
        """Catch only a genuine locator miss, never an ambiguous hit, refusal
        or action error. No change to the original scope or explicit options."""
        try:
            return self.pick(want,o,*args,**kw)
        except Missing:
            if (not self.diagnose or set(o)-{"which"} or o.get("which",1)!=1 or self.led
                    or self.detour or writes(want) or not tame(want) or len(want)>80
                    or review_frame.SECRET.search(want)
                    or re.search(r"wxid_|@|://|\d{4}|[=\n]|token|secret",want,re.I)):
                raise
            # In a messenger a bare string may be a person or message.
            if (self.front() or "").lower() in CHAT and not BESIDE.search(want):
                self.review_failure("locate",("replan","stop"))
                raise
            choice,view = self._review("locate",("visual","refresh","replan","stop"))
            if choice=="refresh":
                self.settle(.25,1.2)
                self.ready()
                if review_frame.surface(self.helper)!=view.state: raise Wrong("窗口已变，未继续")
                return self.pick(want,o,limit=.6,way=False)
            if choice!="visual": raise
            try: p = view.position(self,want)
            except (Halt,InUse,Wrong): raise
            except Exception:
                self.guard()
                p = None
            if not p: raise Wrong("图形位置未通过复核，没有点")
            result = self.may(want,o,*p,False)
            self.ready()
            if (view.state!=review_frame.surface(self.helper) or self.above(*p)
                    or view.pic.diff(self.look(),(p[0]-20,p[1]-20,p[0]+20,p[1]+20),32,step=1)>.04):
                raise Wrong("复核后目标已变，没有点")
            self.review_note += "并复核"
            return result

    def pick(self, want, o, limit=15, quick=False, last=None, calm=0, way=True, along=False):
        if o.get("see"):  # it has a name after all: that is surer and five times as quick as looking at the picture
            if not self.writing(want, o, 1):
                if r := self.known(want, o): return r
                if not self.called(want, o): return self.sight(want, o)
        t = still = time.monotonic(); seen = None; P = []; turns = 0; two = []; ask = [0.25, 1.2] if quick and way and self.atlas and not o.get("all") else []; dead = False; dist = lambda p: abs(p[0] - o["near"][0]) + abs(p[1] - o["near"][1])
        while True:
            self.guard(); self.follow(); P = []; began = time.monotonic()
            if not o.get("ocr"):
                P = self.named(want, o) if self.tree() else []
                if self.over and not self.exact(want, P):  # the whole name on top counts more than a part of one below
                    F = [f for f in self.named(want, o, self.floats()) if not f[3]]
                    if F and (not P or self.exact(want, F)): P = [(*f[:4], {**f[4], "float": True}) for f in F]
                if P and P[0][3]:  # it is there, but out of view: roll to it, in the column it stands in
                    x, y = P[0][:2]; x0, y0, x1, y1 = self.window(); mx, my = (x0 + x1) // 2, (y0 + y1) // 2; across = not x0 <= x < x1 and y0 <= y < y1
                    way = ("left" if x < mx else "right") if across else "up" if y < my else "down"; far = {"px": min(max(120, abs(x - mx) if across else abs(y - my)), 2 * ((x1 - x0) if across else (y1 - y0)))}
                    if turns >= 14 or not (self.roll(way, (mx, y) if across else (x, my) if x0 <= x < x1 else None, **far) or self.roll(way, **far)): raise Unconfirmed(f"「{want}」在页面里，但滚不到")
                    turns += 1; continue
            if not P: P = [d] if (d := self.writing(want, o)) else self.where(want, o, self.text(o.get("all")))
            if P and o.get("near"): P = sorted(P, key=dist)[:1]
            if P or time.monotonic() - t > o.get("n", limit): break
            if ask and time.monotonic() - t > ask[0]:
                ask.pop(0)
                if self.lead(want): t = still = time.monotonic(); seen = None; continue
            if quick and "n" not in o:  # nothing moves any more and it is not there: say so at once, do not sit out the whole time
                list_ = along and self.chatty(want, o)
                if list_ and not seen: seen, still = self.pic, began  # reading the whole window takes a second; when it looks the same afterwards it has stood still that long
                b = self.look()
                if not seen or seen.diff(b, self.window(), 40, step=4) > 0.003: seen, still = b, time.monotonic()
                elif list_ and time.monotonic() - still > 0.6:
                    if p := self.along(want, o): return p
                    along = False  # no list of chats is open: what was searched for may only be coming up
                elif time.monotonic() - still > 2.5: break
            if calm and "n" not in o:  # `wait`: a page that loads has at least a little wheel that turns, so every change counts here. But a cursor that blinks goes between two pictures only
                b = self.look(); B = self.window(); near = lambda a: a.diff(b, B, step=1) * (B[2] - B[0]) * (B[3] - B[1]) <= 12
                if not any(map(near, two)): two, still = [*two[-1:], b], time.monotonic()
                elif time.monotonic() - still > calm: dead = True; break
            time.sleep(0.1)
        if not P and not self.E and self.uncover(): P = self.where(want, o, self.text(o.get("all")))
        if not P and not self.away and not writes(want) and tame(want) and not self.over:
            self.asks()
            P = recover_target(self, want, o, norm)
            if P: self.corrected = True
        if not P and along and (p := self.along(want, o)): return p
        if not P and dead: self.asks(); raise Missing(f"没等到「{want}」：画面已经 {calm} 秒一点没动，没有再等。看清屏幕上实际写的是什么；确定它晚点才会出来，就写 wait {want} | 30")
        if not P and writes(want) and (self.front() or "").lower() in WECHAT: self.asks(); raise Unconfirmed("微信里没认出输入框：可能被别的窗口挡住了，或者打开的不是聊天。没有点")
        if not P: self.asks(); raise Missing(f"屏幕上没有「{want}」" + (f"（先按了{''.join(f'「{d}」' for d in self.detour)}去找，也没有）" if self.detour else "") + ("。它要是没有名字的图标，写 click 它的样子和在哪一块 | see" if quick else "") + ("。这个软件不报按钮的名字，没露出来的要先写 down 滚过去" if quick and not self.E and self.helper.here else ""))
        P.sort(key=lambda p: (round(p[1] / 12), p[0])); n = o.get("which")
        if n is None and len(P) > 1: raise Wrong(f"「{want}」有 {len(P)} 处：" + "；".join(f"{p[2][:24]} {p[0]},{p[1]}" for p in P[:8]) + "。加 | last、| 2 或 | near x,y")
        if n and n > len(P): raise Wrong(f"「{want}」只有 {len(P)} 处")
        p = P[(n or 1) - 1 if (n or 1) > 0 else -1]; was = self.pic; x, y = self.hands.pos
        if was.diff(self.look(), (p[0] - 80, p[1] - 25, p[0] + 80, p[1] + 25), but=(x - 35, y - 25, x + 45, y + 45), step=1) > 0.05:
            if last and abs(last[0] - p[0]) < 4 and abs(last[1] - p[1]) < 4: return p  # it stands still, only what lies behind it moves: a video
            self.settle(0.2, 1 if last else 0.6); return self.pick(want, o, limit, quick, p, calm, along=along)
        return p

    spot = None; proven = False  # where we were last told to point, and whether the wheel moved anything there
    flip = {False: 1, True: 1}; pace = None  # how far the page goes there, measured against reach; None: not known yet
    MAC = {0.02: (4, 42, 190, 408, 656, 930), 0.035: (4, 36, 156, 334, 557, 802), 0.06: (4, 27, 100, 216, 367, 549)}  # pixels after 1, 2, 3 ... notches with such a gap (measured, macOS 27)

    def reach(self, n, gap): return self.MAC[gap][n - 1] if self.mac else 100 * n  # the others go the same way with every notch

    def turns(self, want):
        """How many notches, and how quickly one after the other, come nearest to this without going past it."""
        T = [(self.reach(n, g), -g, n) for g in (self.MAC if self.mac else (0.02,)) for n in range(2 if self.mac else 1, 7)]; r, g, n = max([t for t in T if t[0] <= want * 1.05] or [min(T)]); return n, -g

    def push(self, n, gap, way, x, y, box):
        """Turns the wheel by n notches and waits until the page stands still. How far it went: less than 0 against our will, None when that cannot be told."""
        side, sign = way in ("left", "right"), 1 if way in ("down", "right") else -1; natural = self.mac and self.helper.hello.get("natural", True)  # macOS turns the wheel round when "natural scrolling" is on
        near = lambda r: (box[0], max(box[1], y - r), box[2], min(box[3], y + r)) if side else (max(box[0], x - r), box[1], min(box[2], x + r), box[3])
        self.guard(); a = b = self.look(); self.hands.wheel(n * sign * (1 if natural != side else -1) * self.flip[side], side, gap); t = calm = time.monotonic(); began = False
        while time.monotonic() - t < 1.2:
            time.sleep(0.025); c = self.look(); now = time.monotonic()
            if b.diff(c, near(300), 12) > 0.0002: calm, began = now, True
            elif now - calm > (0.1 if began else 0.35): break
            b = c
        r = (0, 0, 0); self.seen = a, c
        for wide in (110, 300, 2000):  # the column under the mouse; wider when it is mostly empty there
            d, p, q = a.rolled(c, near(wide), side, sign)
            if d: return d * sign, p, q
            if d is None: r = (None, p, q)
        return r

    def roll(self, way, at=None, far=1, px=None):
        """Rolls what lies under one place: far times what is to be seen of it, or px pixels. Every column of a page rolls by itself and only under the mouse, so without
        a place: where we were last told to point, then the middle of the window, then its two sides. {} when nothing moved."""
        self.ready(); self.arrived(); self.walk = None; self.pressed_at = time.monotonic(); self.look(); box = x0, y0, x1, y1 = self.window(); w, h = x1 - x0, y1 - y0; side = way in ("left", "right"); P = [tuple(at)] if at else []; s = self.spot
        if not at:
            if s and s[2] == self.front() and x0 <= s[0] < x1 and y0 <= s[1] < y1: P = [s[:2]]
            else: self.proven = False
            if not self.proven: P += [(x0 + w // 2, y0 + h // 2), (x0 + w * 4 // 5, y0 + h // 2), (x0 + w // 5, y0 + h // 2)]
        late = []; P = list(dict.fromkeys(P)); jumped = None; limit = 4 + 2 * far + (px or 0) / 300
        while P or late:
            x, y = P.pop(0) if P else late.pop(0); known = self.proven and s and s[:2] == (x, y); self.hands.move(x, y); time.sleep(0.06)
            if not (x0 <= x < x1 and y0 <= y < y1): box = ALL
            if not known:
                self.pace = None; b = self.look(); time.sleep(0.12); lively = b.diff(self.look(), (x - 110, y - 110, x + 110, y + 110), 12) > 0.01  # a video: first see whether something else rolls
                if lively and P: late.append((x, y)); continue
            first = 1 if known or not lively else 400; t = time.monotonic(); gone = size = blind = 0; end = again = False; left = px or far * 300
            while time.monotonic() - t < limit:
                n, gap = self.turns(min(left, 0.6 * size if size else 400) / self.pace if self.pace else first); first = 1; d, p, q = self.push(n, gap, way, x, y, box)  # never so far that nothing of the old picture is left
                if d is None:  # it changed, but how far it went cannot be seen
                    blind += 1
                    if not self.pace:  # pictures that turn over, a video, one thing at a time. Another column may be what is meant: one that stayed as it was
                        jumped = jumped or (x, y); a, b = self.seen; P, late = ([p for p in L if a.diff(b, (x0, p[1] - 110, x1, p[1] + 110) if side else (p[0] - 110, y0, p[0] + 110, y1), 12) < 0.002] for L in (P, late)); gone = 0; break
                    d, q = round(self.reach(n, gap) * self.pace), p  # what the same turn of the wheel did before
                    if blind > 2: gone += d; break
                if d < 0 and not gone and -d < 0.4 * (q - p): self.flip = {**self.flip, side: -self.flip[side]}; gone += d; continue  # the wheel works the other way round here
                if d <= 0:
                    self.pace = None
                    if not gone or again: end = True; break
                    again = True; time.sleep(0.4); continue  # the end, or more is just being loaded
                gone += d; size = max(size, q - p); self.pace = max(self.pace or 0, d / self.reach(n, gap)); left = (px or far * 0.85 * (size or h)) - gone  # a few lines stay in view
                if left < (20 if px else max(20, 0.1 * size)): break
            if gone > 0: self.spot, self.proven = (x, y, self.front()), True; return {"at": (x, y), "px": gone, "size": size or h, "end": end, "about": blind > 0}
        if jumped: self.spot, self.proven = (*jumped, self.front()), False; return {"at": jumped, "px": 0, "size": 0, "end": False}
        return {}

    def rush(self, way, at=None):
        """To the very top or bottom, as quickly as the wheel goes: how far is not measured, only whether anything still moves."""
        r = self.roll(way, at, 0.5)  # finds what rolls there and which way the wheel works
        if not r or r["end"] or not r["px"]: return r
        x, y = r["at"]; box = self.window(); t = time.monotonic(); stood = 0
        if not (box[0] <= x < box[2] and box[1] <= y < box[3]): box = ALL
        while time.monotonic() - t < 20 and stood < 2:
            if self.push(18, 0.02, way, x, y, box)[0] != 0: stood = 0; continue
            stood += 1; self.guard(); time.sleep(0.5 if stood < 2 else 0)  # an old conversation loads more when its top is reached
        self.spot, self.proven = (x, y, self.front()), True; return {**r, "end": stood > 1, "quick": True}

    def turn(self, way, at, keys, n):
        """The wheel with keys held down: ctrl or cmd and the wheel make most programs bigger or smaller, shift turns it sideways. How far the page went is not
        measured, it may not roll at all: only whether the picture changed. One notch at a time, a quarter of a second apart, so that the computer does not speed
        up: five notches do five times what one does. The way is the one in which the same notches without the keys roll the page."""
        self.ready(); self.arrived(); self.walk = None; self.pressed_at = time.monotonic(); self.look(); box = x0, y0, x1, y1 = self.window(); s = self.spot; n = max(1, min(20, n))
        if not at: at = s[:2] if s and s[2] == self.front() and x0 <= s[0] < x1 and y0 <= s[1] < y1 else ((x0 + x1) // 2, (y0 + y1) // 2)
        x, y = at; side, sign = way in ("left", "right"), 1 if way in ("down", "right") else -1; natural = self.mac and self.helper.hello.get("natural", True)
        if not (x0 <= x < x1 and y0 <= y < y1): box = ALL
        self.hands.move(x, y); self.settle(0.15, 0.6); a = self.look(); time.sleep(0.3); b = self.look(); dead = {c for c in CELLS if a.diff(b, c) > 0.0006}; self.start()  # a cursor that blinks, a video: what changes by itself does not count
        with self.hands.holding(keys):
            for _ in range(n): self.guard(); self.hands.wheel(sign * (1 if natural != side else -1) * self.flip[side], side)
        self.clicked = True; self.settle(0.25, 2); d = self.changed(b, self.look(), box, dead); self.spot, self.proven = (x, y, self.front()), False
        return f"按住 {keys} 在 {x},{y} 往{WAYS[way]}转了 {n} 格滚轮，" + ("画面变了" if d > 0.003 * (box[2] - box[0]) * (box[3] - box[1]) else "画面有一点变化，看一下是不是要的" if d > 60 else "画面没看出变化（这里可能不认这个组合，或者已经到头）")

    def changed(self, a, b, box, dead=()):
        """How many dots of the box are different, the cells where something changes by itself left out. A page that only writes a word or two counts as well:
        on a real test page one line of small text was all that changed, and a share of the whole window said 没变 (2026-12-21)."""
        n = 0
        for c in CELLS:
            k = max(c[0], box[0]), max(c[1], box[1]), min(c[2], box[2]), min(c[3], box[3])
            if c not in dead and k[0] < k[2] and k[1] < k[3]: n += a.diff(b, k, 25, step=1) * (k[2] - k[0]) * (k[3] - k[1])
        return n

    # ---- doing ----
    def button(self, p, o, what=None, row=None):
        """what: its name, when a second click does no harm. Some windows take the first one only to wake up, some buttons are drawn before they work.
        row: the picture on which it was found and what lies around it there. In WeChat's list every message pushes the chats down by one; between looking and pressing lie 0.2 s, and then it would be somebody else's."""
        if len(p) > 4 and "desk" in p[4] and not any(o.get(k) for k in ("right", "double", "hold", "mods")):  # nothing but a thin line shows that one can write now, and often it was there before
            self.ready(); self.arrived(); self.walk = None; self.touched = ""; self.pressed_at = time.monotonic(); self.hands.move(p[0], p[1]); time.sleep(0.03); self.hands.click(); self.clicked = True; time.sleep(0.1); self.follow(); self.spot = None; return ""
        self.ready(); known = "" if any(o.get(k) for k in ("right", "double", "hold", "mods")) else what or o.get("called") or ""; act = self.act(known, len(p) == 4) if known and self.atlas else ""  # held, it leads somewhere else than a click
        self.set_out(act, known); self.touched = known
        a = self.look(); place = self.window(); time.sleep(0.02); b = self.look(); own = next((c for c in CELLS if c[0] <= p[0] < c[2] and p[1] < c[3]), None)
        dead = {c for c in CELLS if a.diff(b, c) > 0.0006 or any(c[0] < q[2] and q[0] < c[2] and c[1] < q[3] and q[1] < c[3] for w in self.over for q in self.covers(w))}
        if self.above(*p[:2]): dead = {c for c in dead if a.diff(b, c) > 0.0006}  # the click goes to what floats on top: there the answer is to be seen
        self.hands.move(p[0], p[1]); time.sleep(0.03)
        for turn in range(2):
            before = self.look()
            if row and not turn and row[0].diff(before, row[1], 16, but=(p[0] - 38, p[1] - 28, p[0] + 48, p[1] + 48), step=1) > 0.04: raise Moved()
            self.start()
            with self.holding(o): self.hands.click(None, None, "right" if o.get("right") else "left", 2 if o.get("double") else 1, o.get("hold", 0), self.guard)
            self.clicked = True
            seen = len(p) == 4  # found on the picture (sight): whether it goes on and off with each click, nobody knows; that it was the right place is known
            more = not (turn or seen or what is None or any(o.get(k) for k in ("ok", "right", "double", "hold", "mods")) or danger(what) or re.search(ONCE, what, re.I) or len(p) > 4 and p[4]["role"] in ("checkbox", "switch"))
            if own in dead or self.stirred(before, 1.4 if more else 1, dead): r = "（第一下没反应，又点了一下）" if turn else ""; break  # in the middle of a video nobody can tell
            r = "（点了两下，画面都没变）" if turn else "（点了一下，画面没看出变化，没有再点）" if seen else "（点了，画面没变）"
            # A silent click might already have taken effect. Inspect before
            # any repeat and force a fresh plan if the effect is still unknown.
            if not turn and self.diagnose and what and tame(what) and not o and not self.off and not self.review_disabled:
                if not self.reviewed:
                    choice = self.review_failure("effect",("refresh","replan","stop"))
                    if choice=="refresh" and self.stirred(before,1.5,dead):
                        self.ready()
                        r = "（稍后画面有变化）"
                        break
                if self.reviewed or not self.review_budget:
                    self.walk = self.recalled = None
                    raise Wrong("视觉复核未确认点击效果，已按过一次，不要再点，换其他入口核对")
            if not more: break
            self.ready(); self.hands.move(p[0] + 2, p[1] + 1); self.hands.move(p[0], p[1])
            if self.stirred(before, 0.12, dead): r = ""; break  # it was only slow: the second one would go to what has just come
        if self.recalled and len(p) == 4 and r: self.icons.forget(*self.recalled)  # nothing came of it: next time the model looks again
        self.recalled = None; self.recollect(a, place)
        self.follow(); self.spot = None; return r + kept(o)  # what we rolled before may be gone now

    def start(self):
        self.pressed_at = time.monotonic()
        if self.walk: self.walk.t = self.pressed_at

    def press(self, combo, hold=0):
        self.assure(); self.ready(); c = combo.strip().lower()
        self.set_out("key " + c, c if ("+" in c or c in ("esc", "enter", "return")) and not hold else ""); self.start(); self.hands.key(combo, self.mac, hold, self.stopped) if hold else self.hands.key(combo, self.mac)

    def typing(self, text, own=False):
        """With the keyboard alone. A Chinese input method would swallow letters and turn signs into others: see whether one is on, then go over to English
        (and back at the end of the list). own: the field is empty but for what it suggests by itself."""
        for how in ("caps", "ctrl+space", "shift", None) if self.mac else ("shift", "ctrl+space", None):
            was = self.look(); self.hands.type("a"); time.sleep(0.25)
            T = [l for l in self.text(True) if self.new(was, l)]  # only what has just appeared; a full screen has many a "1" of its own
            one = [l for l in T if re.match(r"1\W?\s*[\u4e00-\u9fffaA]", l[0])]
            if not any("2" in l[0][1:] or any(m[0][:1] == "2" and abs(m[2] - l[2]) < 12 and 0 < m[1] - l[1] < 160 for m in T) for l in one): break  # no row of characters to choose from: English
            self.hands.key("esc"); time.sleep(0.1)
            if not how: raise Wrong("输入法切不到英文")
            self.switch(how); self.back = how
        self.hands.key(("cmd+a" if self.mac else "ctrl+a") if own else "backspace"); self.hands.type(text)

    back = None

    def switch(self, how):
        if how != "caps": self.hands.key(how); time.sleep(0.2); return
        self.hands.tap("capslock", 0.12)
        if self.hands.caps(): self.hands.tap("capslock", 0.12)  # here the key means capitals only

    def put_in(self, text):
        self.assure(); self.arrived(); self.walk = None; self.ready(); before = self.look(); self.pressed_at = time.monotonic()
        if self.ask("clip", text=text):
            if abroad(self.front()): time.sleep(0.8)  # the other computer gets the clipboard a moment later
            self.hands.key("cmd+v" if self.mac else "ctrl+v")
        elif text.isascii(): self.typing(text)
        else: raise Wrong("电脑上没有小程序，盒子只能打英文、数字和符号，打不了中文")
        if not self.answered(before, 1.5, 0.00004): raise Unconfirmed("未确认文字是否已输入，先核对内容，禁止重复粘贴")

    def stands(self, text, desk=False):
        """Is what was typed really there? desk: in the input box of the chat, not somewhere in the window, where the same words may have been said before."""
        w = norm(text)[:30]; t = time.monotonic(); over = abroad(self.front())
        while w and time.monotonic() - t < 1.5:
            if desk:
                try:
                    if not self.tree() and (d := self.desk()) and __import__("wechat").shows(text, d[4]["desk"].holds()): return " 字对"
                except Wrong: pass
                time.sleep(0.05); continue
            if any(w in norm(e["value"] or e["name"]).replace("×", "*").replace("÷", "/") for e in self.tree()): return " 字对"
            if (over or not self.E) and any(w[:8] in norm(l[0]) for l in self.text()): return " 字对"
            time.sleep(0.05)
        if over: raise Wrong("字已经粘贴过去，但在那边的画面上没看到，也可能粘成了那台电脑剪贴板里原来的东西。看清楚再接着做，先不要发送")
        if self.diagnose and not self.off and not self.review_disabled and self.review_budget:
            raise Unconfirmed("未核实输入结果，暂停后续动作，先读回核对，禁止重复输入")
        return " （没核对到打进去的字）"

    def launch(self, name):
        self.guard(); self.clicked = False; r = self.ask("open", 45, name=name); self.bare = bool(r and r.get("bare")); self.guard()
        if r and r.get("search"): name = r["search"]  # it is there under this name; Windows lets only the start menu bring it to the front
        elif r is not None:
            if not r.get("front"): raise Unconfirmed(r.get("error") or f"「{name}」没有打开")
            self.reached = None; self.reached = r["front"]; self.shown = ""; return  # the title it was told belongs to the program we have left
        self.need_os(); self.reached = None
        if not name.isascii() and not self.helper.here: raise Wrong("电脑上没有小程序，程序名只能用英文，比如 WeChat")
        before = self.look(); self.hands.key({"mac": "cmd+space", "windows": "win", "linux": "super"}[self.os])
        if not self.answered(before, 2, 0.002): raise Wrong("搜索框没有出来")
        time.sleep(0.25)
        if name.isascii(): self.typing(name, True)
        elif self.ask("clip", text=name): self.hands.key("ctrl+v")
        else: raise Wrong("名字没有打进搜索框")
        time.sleep(0.7); before = self.look(); self.hands.key("enter")
        if not self.answered(before, 6, 0.01): raise Unconfirmed(f"「{name}」没有打开")
        if r: time.sleep(0.5); self.reached = self.front()

    @property
    def quits(self): return "quit" in (self.helper.hello.get("can") or ()) and self.helper.here

    def quit(self, name):
        """The program closes by itself, as from its own menu. It need not be in front and nobody loses the mouse; one that is closed already stays closed."""
        if not self.quits: raise Wrong(f"这台电脑上的小程序还不会直接关程序。看屏幕，「{name}」还开着才写 open {name}，再 key {'cmd+q' if self.mac else 'alt+f4'}；已经关了就不用管")
        r = self.ask("quit", 9, name=name) or {}; s = r.get("state")
        self.stopped()
        if s not in ("gone", "quit"): raise Wrong(r.get("error") or f"「{name}」还没退出：可能在问要不要保存，也可能还在收尾，看屏幕")
        self.shut, self.clicked = name, True  # another program comes to the front now
        return "本来就没开着" if s == "gone" else "已经退出"

    @property
    def traces(self): return "trace" in (self.helper.hello.get("can") or ()) and self.helper.here

    def close(self, name):
        """Something that has been opened by mistake goes away again: a window, a page in a browser, a program. The computer knows what we have brought up and closes nothing else (Trace.swift)."""
        if not self.traces: raise Wrong(f"这台电脑上的小程序还不会按名字关。open 到「{name}」那个程序，看清前面就是它，再 key {'cmd+w' if self.mac else 'alt+f4'}（浏览器标签页是 {'cmd+w' if self.mac else 'ctrl+w'}）")
        self.guard(); self.asks(); self.came += self.things(); r = self.ask("close", 8, name=name) or {}  # first the list: the slip may have been in these same steps, and until it is on the list it counts as theirs
        if r.get("state") == "keys?":  # it has no button of its own that we could press from here: it has to come to the front
            self.guard(); r = self.ask("close", 8, name=name, **{"raise": True}) or {}
            if r.get("state") == "keys": self.clicked = True; self.ready(); self.hands.key("cmd+w" if self.mac else "ctrl+w"); time.sleep(0.3); r = self.ask("close", 8, name=name) or {}
        s = r.get("state"); self.clicked = True  # something else comes to the front now
        self.stopped()
        if s not in ("closed", "gone", "quit"): raise Wrong(r.get("error") or f"「{name}」还没关掉：可能在问要不要保存，看屏幕。里面有写过的东西就不要替他选")
        n = norm(name); i = next((i for i in reversed(range(len(self.came))) if self.came[i]["kind"] != "sound" and (t := norm(self.came[i].get("name") or "")) and (t in n or n in t)), None)
        if i is not None:  # no news any more; nor is the sound, if it has gone with it
            x = self.came.pop(i); loud = {y.get("program") for y in (self.ask("trace", 4, how="left", all=True, goal="") or {}).get("things") or [] if isinstance(y, dict) and y.get("kind") == "sound"}; self.came = [y for y in self.came if y["kind"] != "sound" or y["program"] != x["program"] or y["program"] in loud]
        return "已经不在了" if s == "gone" else "关掉了"

    def things(self): return [x for x in (self.ask("trace", 4) or {}).get("things") or [] if isinstance(x, dict)] if self.traces else []

    def meant(self, act):
        """Does what opens something on purpose. That is not told as news; what the steps before it have brought up still is."""
        self.came += self.things(); r = act(); self.things(); return r

    def news(self):
        """What these steps have brought up besides, for the one who wrote them; "" when there is nothing to be said."""
        T = self.came + self.things(); self.came = []; up = [x["told"] for x in T if x["kind"] != "sound"]; loud = [x["program"] for x in T if x["kind"] == "sound"]
        if not T: return ""
        return "\n" + "。".join((["这一串新开出来的：" + "；".join(up)] if up else []) + (["开始出声的：" + "、".join(loud)] if loud else [])) + "。不是他要的，就是开错了，现在就收掉：" + "；".join((["close 名字"] if up else []) + (["声音切过去按暂停"] if loud else []))

    def tidy(self, S):
        """「open X, key cmd+q」 brings X up only to close it, and starts it anew when it is closed already."""
        R = []
        for l in S if self.quits else ():
            k = len(R)
            while k and re.match(r"(sleep|wait)\b", R[k - 1]): k -= 1
            if k and re.fullmatch(r"key (cmd|command)\+q", l, re.I) and re.match(r"open (?!https?://)", R[k - 1]): R[k - 1:] = ["quit " + R[k - 1][5:].split(" | ")[0].strip()]
            else: R.append(l)
        return R or S

    def asked(self, l):
        """The button that confirms the closing of what has closed already."""
        w = "離開|离开|退出|結束|结束|quit|exit"; m = re.fullmatch(r"click (.+?)( \| .*)?", l); t = norm(m[1]) if m and self.shut else ""
        return bool(t) and bool(re.fullmatch(w, t) or re.search(w, t) and norm(self.shut) in t)

    def still(self, S):
        """Is everything as it was when the agent was last told what is on the screen? The person may have done it themselves in the meantime, or may be somewhere else by now. Then nothing is
        pressed, they are not dragged back, and above all nothing is opened again that they have closed: what is left to do, the agent decides anew. (the steps that go on, what to tell it)"""
        f, was = self.front(), self.reached; n = self.helper.now(); hand = bool(n) and n["input"] > max(self.hands.mine + 0.4, self.told - 1); first = next((l for l in S if not re.match(r"(sleep|look)\b", l)), "")
        if f in SECRET: return S, ""  # the step itself says that it waits for the person; nothing is brought in front of that window
        if not first or not f or not was or was == "KVMBox": was = self.reached = f
        if not first or re.match("(open|url|chat|os|quit|close)\\b", first): return S, ""  # that can be done anywhere, or it says itself where it wants to be
        if f != was:
            s = (self.ask("state", 3, name=was) or {}).get("state")
            if s in ("gone", "bare"): self.reached = f; return [], f"没有动，也没有重新打开：{was} " + ("已经退出了" if s == "gone" else "的窗口已经都关了") + ("（多半是负责人自己关的）" if hand else "") + f"，现在前面是 {f}。先看他要的是不是已经办成了：办成了就直接说办好了，不要再打开它"
            if hand and f != "KVMBox": self.reached = f; return [], f"没有动：负责人自己换到了 {f}，刚才是 {was}。先看他要的是不是已经办成了，办成了就不要重做。没办成、还要在 {was} 里做，就在第一行写 open {was}；要在 {f} 里做，照下面的清单重新写"
            try: self.launch(was); return S, f"（前面是 {f}，先回到 {was}）"
            except Wrong: self.reached = f; return [], f"没有动：刚才的窗口（{was}）不在了，现在前面是 {f}。看清屏幕再决定"  # a system dialog that has gone
        if hand and re.match(r"(key|at|paste|drag)\b", first) and self.shown:  # these hit whatever is there now: the tab that was meant may be closed already, and the next one would go
            self.tree()
            if self.title and self.title != self.shown: return [], f"没有动：负责人自己动过，窗口从「{self.shown[:40]}」换成了「{self.title[:40]}」。先看他要的是不是已经办成了，办成了就不要重做；没办成再照下面的清单重新写"
        return S, ""

    MENU = "檔案|文件|編輯|编辑|顯示方式|显示|顯示|視窗|窗口|輔助說明|帮助|說明|前往|File|Edit|View|Window|Help|Go|Finder|訪達|访达"

    def desktop(self):
        """Which system is it, and is somebody logged in? Told from the picture alone: a Mac has its menu on top, Windows its clock at the bottom right."""
        self.look()
        if sum(bool(re.search(f"^({self.MENU})$", w)) for l in self.eye.lines(self.pic, (0, 0, 1100, 34)) for w in l[0].split()) >= 2: return "mac"
        return "windows" if any(re.search(r"\d{1,2}:\d\d", l[0]) for l in self.eye.lines(self.pic, (W - 320, H - 70, W, H))) else ""

    def shows(self, what, limit=3):
        """Is this to be read somewhere on the picture?"""
        t = time.monotonic()
        while time.monotonic() - t < limit:
            if any(re.search(what, l[0].replace(" ", ""), re.I) for l in self.text(True)): return True
        return False

    def new(self, before, l): return before.diff(self.pic, (l[1] - 3, l[2] - 2, l[1] + l[3] + 3, l[2] + l[4] + 2)) > 0.04

    def url(self, u):
        if not re.match(r"https?://", u): raise Wrong("网址要以 http:// 或 https:// 开头")
        self.need_os()
        if self.helper.here and self.mac: self.launch(u); return self.settle(0.4, 6)  # the helper hands the page to the browser the person uses; nothing to type
        if self.helper.here or self.mac:
            self.launch("Google Chrome"); self.settle(0.15, 1.5); self.press("cmd+t" if self.mac else "ctrl+t"); time.sleep(0.3); self.put_in(u); time.sleep(0.15)
        elif self.os == "windows": self.hands.key("win+r"); time.sleep(0.6); self.typing(u, True)
        else: self.launch("Firefox"); self.settle(0.3, 5); self.hands.key("ctrl+t"); time.sleep(0.4); self.typing(u, True)
        x0, y0, x1, y1 = self.window(); page = (x0, y0 + 130, x1, y1); old = self.look(); self.hands.key("enter"); t = time.monotonic()
        while time.monotonic() - t < 8 and old.diff(self.look(), page) < 0.02: time.sleep(0.05)
        self.settle(0.3, 3)

    # ---- one line ----
    corrected = False

    def step(self, line):
        a, *opt = [p.strip() for p in line.split(" | ")]; verb, _, rest = a.partition(" "); rest = rest.strip(); o = {}
        for p in opt:
            if p in ("ok", "double", "right", "all", "ocr", "see"): o[p] = True
            elif p in ACTS or p == "statictext": o["role"] = p
            elif p == "last": o["which"] = -1
            elif verb == "chat" and p.startswith("file "): o["file"] = p[5:].strip()
            elif re.fullmatch(r"(near\b.*|@?\d+[ ,，]+\d+)", p) and len(v := re.findall(r"\d+", p)) == 2: o["near"] = tuple(map(int, v))
            elif re.fullmatch(r"\d+ ?(px|像素)", p): o["px"] = int(re.match(r"\d+", p)[0])
            elif verb in ROLL and TOEND.fullmatch(p): o["end"] = True
            elif verb in ROLL and re.fullmatch(r"\d+(\.\d+)?", p): o["far"] = min(30, float(p)); o["end"] = float(p) > 30  # nobody counts sixty screens: the very top or bottom is meant
            elif re.fullmatch(r"\d+(\.\d+)?", p): x = float(p); o["n" if verb in ("wait", "gone", "key") or x > 6 or x % 1 else "which"] = x if x % 1 else int(x)  # "2.0" is the second one; there is no one and a half, that is seconds
            elif m := LONG.fullmatch(p): o["hold"] = min(10.0, max(0.3, float(m[1] or 1)))
            elif k := held(p): o["mods"] = "+".join(filter(None, (o.get("mods"), k)))
            else: raise Wrong(f"看不懂「{p}」")
        if (o.get("hold") or o.get("mods")) and verb not in ("click", "at", "drag", "key", *ROLL): raise Wrong(f"「{verb}」不能按住。长按和按住键只用在 click、at、drag、key 和 down、up、left、right 上")
        if o.get("hold") and verb in ROLL: raise Wrong(f"滚轮没有长按。要按住键再滚，写 {verb} 960 540 | hold ctrl")
        if verb == "key" and o.get("mods"): rest = f"{o.pop('mods')}+{rest}"  # key a | hold cmd is cmd+a
        if verb == "key" and o.get("hold") and re.search(r"enter|return", rest, re.I): raise Wrong("回车不长按：按住会一直重复，可能发出去好几次。要按几下就写 key enter | 3")
        head, eq, text = rest.partition(" = ") if verb == "fill" else (rest, "", ""); q = LISTED.fullmatch(head) if verb in ("click", "fill", "wait", "find") else None
        if q:  # copied from our own list, place and all: the one that stands there is meant
            name, place = re.sub("（有内容）$", "", q[1]), (int(q[2]), int(q[3])); rest = name + eq + text; o.pop("see", None)  # where it is we know
            if not name and verb == "click": verb, rest = "at", f"{place[0]} {place[1]}"
            elif verb in ("click", "fill"): o.setdefault("near", place)
        if verb in ("look", "picture"): return "不用写，做完会自己把屏幕内容带回来"
        if verb in ("open", "url", "chat"): self.spot = None
        self.led += self.detour; self.detour = []
        if verb in ("open", "url", "chat"): self.led = []
        if self.led and not SEARCH.search(self.touched) and (verb in ("fill", "paste", "drag", "at") or o.get("ok") or verb == "click" and not tame(head) or verb == "key" and re.search("enter|return|delete|backspace|space|\\+[vxz]$", rest, re.I)): raise Wrong(f"刚才是先按了{''.join(f'「{d}」' for d in self.led)}才走到这里的，不一定是他要的那一个，所以没有接着写、没有按。看清楚现在打开的是什么，是的话再写一遍")
        if verb in ("open", "url", "chat", "quit", "close", "drag"): self.walk = None; self.pressed_at = time.monotonic()
        if verb == "key": self.proven = False
        if verb == "os":
            if rest not in ("mac", "windows", "linux"): raise Wrong("写 os mac、os windows 或 os linux")
            self.conf["os"] = rest; self.save(); return ""
        if verb == "open": self.meant(lambda: (self.launch(rest), self.settle(0.2, 2))); return "它在最前面，但没看到它的窗口" if self.bare else ""
        if verb == "quit": return self.quit(rest)
        if verb == "close": return self.close(LISTED.fullmatch(rest)[1] if LISTED.fullmatch(rest) else rest.strip("「」"))
        if verb == "url": self.meant(lambda: self.url(rest)); return ""
        if verb == "sleep":
            n = min(30, float(rest)); ok = time.monotonic(); end = ok + n
            if n <= 3 and (y := self.there_yet(n, whole=True)) is not None:
                if y: self.settle(0.15, max(0.1, end - time.monotonic()))
                return "已经出来了，没等满" if y else ""
            old = self.old if n <= 3 else None; a = self.look() if old else None
            while (d := end - time.monotonic()) > 0:
                self.guard(); time.sleep(min(d, 0.1))
                if not old: continue
                b = self.look()  # waiting for a page: enough when it is another one than before the last step and stands still
                if a.diff(b, ALL, 40, step=4) > 0.004: ok = time.monotonic()
                elif time.monotonic() - ok >= 0.5 and old.diff(b, self.window()) > 0.05: return "停稳了，没等满"
                a = b
            return ""
        if verb == "chat":
            self.off = True
            try: return self.meant(lambda: __import__("wechat").chat(self, *[p.strip() for p in (rest.split(" = ", 1) + [""])[:2]], o.get("ok"), o.get("file", "")))
            finally: self.off = False; self.walk = None; self.pressed_at = time.monotonic()
        self.follow(); told = ""
        if self.away and verb not in ("wait", "gone", "find") and any(re.search(GUARDED, l[0], re.I) for l in self.text()): raise Wrong("那台电脑上弹出了要密码或要授权的窗口，在等用户自己处理，没有动。不要碰它，等他处理完再来")
        if verb == "click" and not q and (m := BARE.fullmatch(rest)) and int(m[1]) < W and int(m[2]) < H and not self.called(rest, o):  # no name at all but a place: good only when it is one of our list, models are far off when they read one from the picture
            place = int(m[1]), int(m[2]); n = self.listed(*place); o.pop("see", None)
            if not n: raise Wrong(f"「{rest}」是个位置，不是名字，清单里那里也没有东西，多半是估的，会点偏，没有点。有名字就写 click 名字；没有名字就写 click 它的样子和在哪一块 | see")
            rest, q, told = n, True, f"（按位置点的，那里是「{n[:24]}」）"; o["near"] = place  # from here on as if the name had been written: what sends or pays is asked for all the same
        if verb in ("click", "fill", "find"):
            n, eq, text = rest.partition(" = ") if verb == "fill" else (rest, "", "")
            if (m := STATES.fullmatch(n)) and not self.called(n, o) and (n := next((c for c in (m[1], m[1].rpartition("=")[0]) if c and self.called(c, o)), None)): rest = n + eq + text
        risky = verb == "click" and (self.heavy(rest) or o.get("see") and re.search(RISKY + "|纸飞机|紙飛機", rest, re.I))
        if risky and self.writing(rest, o, 1): risky = False  # 发送按钮左边的空白输入区: that is not the button
        if verb == "click" and q and not risky and not o.get("see"):  # with its state behind the name ("Code=1 checked") nothing is called that: then the place counts
            try:
                p = self.pick(rest, {"n": 2, **o}); far = max(abs(p[0] - place[0]), abs(p[1] - place[1])) > 150
                if far and not (self.exact(rest, [p]) if len(p) > 4 else norm(p[2]) == norm(rest)): raise Wrong(f"{place[0]},{place[1]} 那里已经没有「{rest}」了，只在 {p[0]},{p[1]} 有「{p[2]}」，不一定是它，没有点。照现在的清单重新写")
                p = self.free(p); return f"{p[0]},{p[1]}{told}" + (f"（你写的是 {place[0]},{place[1]}，叫这个名字的在这里）" if far else "") + self.button(p, o, rest)
            except Wrong as x:
                if not str(x).startswith("屏幕上没有"): raise
                verb, rest = "at", f"{place[0]} {place[1]}"
        if verb == "at":  # a bare place may be a button that sends
            try: x, y = map(int, rest.replace(",", " ").split())
            except ValueError: raise Wrong("写成 at 500 300")
            if self.heavy(n := self.carries(x, y)): risky, rest = True, n
        if verb == "key" and re.search("enter|return", rest, re.I):
            f = self.front(); risky = f.lower() in CHAT if f else bool([l for l in self.text(True) if norm(l[0]) in ("发送", "傳送", "send") or l[2] < 34 and norm(l[0]) in CHAT])  # no helper: what the screen looks like
        if self.away:  # nobody tells which program is in front over there, nor what a button without words does
            if verb == "key" and re.fullmatch(r"(cmd|command)\+q|alt\+f4", rest, re.I): raise Wrong(f"没有按：{rest} 关掉的是 {self.there} 自己，不是那边的程序。要关那边的，点它窗口上的关闭按钮")
            if verb == "key" and re.search(r"enter|return|delete|\bdel\b|(cmd|command|ctrl|control)\+.*backspace", rest, re.I): risky = True
            if verb == "at" and not risky and not o.get("ok") and not n: raise Wrong("那里认不出字，不知道按下去会怎样。写 click 它的样子和在哪一块 | see")
        if verb == "fill" and blocked(rest.partition(" = ")[0]): raise Wrong("不输入密码或支付验证码，请用户自己来")
        if risky and not o.get("ok"): raise Wrong(f"「{rest}」会发出去、删掉或花钱：先问负责人，再加 | ok")
        via = lambda: f"（先按了{''.join(f'「{d}」' for d in self.detour)}才看到它）" if self.detour else ""
        if verb == "click":
            for k in range(4):
                p = self.free(self.resolve(rest, o, quick=True, along=True)); x, y = p[:2]
                try: return f"{x},{y}{via()}" + self.button(p, o, rest, None if k == 3 or self.E or not 100 <= x - self.window()[0] <= 320 or (self.front() or "").lower() not in WECHAT else (self.pic, (x - 110, y - 18, x + 150, y + 24)))
                except Moved: pass
        if verb == "at": self.assure(); r = self.button((x, y), {**o, "called": n if len(n) <= 24 else ""}); self.spot, self.proven = (x, y, self.front()), False; return r
        if verb == "drag":
            v = list(map(int, re.findall(r"\d+", rest)))
            if len(v) != 4: raise Wrong("写成 drag 100 200 500 200：从哪里拖到哪里")
            self.ready(); self.hands.move(*v[:2])
            with self.holding(o): self.hands.drag(*v[2:4], o["hold"], self.guard) if o.get("hold") else self.hands.drag(*v[2:4])
            self.clicked = True; return kept(o)
        if verb == "fill":
            place, _, text = rest.partition(" = "); p = self.free(self.pick(place, o, quick=True, way=bool(SEARCH.search(place)))); desk = p[4].get("desk") if len(p) > 4 else None
            if desk and (h := desk.holds()): raise Wrong(f"输入框里已经有「{h[:40]}」，没有动。要接在它后面写，就写 click 输入框，再写 paste 文字；不知道是谁留下的，先问负责人")
            self.button(p, o); time.sleep(0.1); self.put_in(text); return f"{p[0]},{p[1]}{via()}" + (self.stands(text, True) if desk else self.stands(text))
        if verb == "paste": self.put_in(rest); return self.stands(rest)
        if verb == "key" and self.quits and (f := self.front()) and re.fullmatch(r"(cmd|command)\+q", rest, re.I): self.ready(); return self.quit(f)  # some want the keys held down, or pressed twice, and nothing would say that it is still open
        if verb == "key":
            for _ in range(int(o.get("n", 1))): self.press(rest, o.get("hold", 0)); time.sleep(0.08)
            self.clicked = True; time.sleep(0.1); return kept(o)
        if verb == "wait": self.resolve(rest, {"which": 1, **o}, 15, calm=5); return ""
        if verb == "gone":
            t = time.monotonic()
            while [p for p in self.named(rest, o) if not p[3]] if self.tree() else self.where(rest, o, self.text(o.get("all"))):
                self.guard()
                if time.monotonic() - t > o.get("n", 15):
                    if not HIDE.search(rest) and self.review_failure("effect",("refresh","replan","stop"))=="refresh":
                        self.settle(.25,1.2)
                        self.ready()
                        if not (self.named(rest,o) if self.tree() else self.where(rest,o,self.text(o.get("all")))):
                            return ""
                    raise Wrong(f"「{rest}」还在")
                time.sleep(0.1)
            return ""
        if verb == "find": p = self.resolve(rest, {"which": 1, **o}, 1, along=True); return f"{p[0]},{p[1]}"
        if verb in ROLL:
            at = o.get("near"); v = re.fullmatch(r"(\d+)[ ,，]+(\d+)", rest)
            if v: at = int(v[1]), int(v[2])
            elif rest: at = self.pick(rest, {"which": 1, **{k: v for k, v in o.items() if k != "mods"}})[:2]
            if o.get("mods"):
                if o.get("px") or o.get("end"): raise Wrong(f"按住键滚的时候只写转几格，比如 {verb} 960 540 | hold ctrl | 3")
                return self.turn(verb, at, o["mods"], int(o.get("far", 1)))
            was = self.proven; r = self.rush(verb, at) if o.get("end") and not o.get("px") else self.roll(verb, at, o.get("far", 1), o.get("px"))
            if not r: return f"没动：{at[0]},{at[1]} 这里到头了，或者不能滚" if at else "到头了" if was and self.proven else f"没动：窗口中间和两边都滚不动。写上要滚的那一块里的位置，比如 {verb} 1050 400"
            if r.get("quick"): return f"在 {r['at'][0]},{r['at'][1]} " + ("一直滚到头了" if r["end"] else "连着滚了 20 秒，还没到头")
            return f"在 {r['at'][0]},{r['at'][1]} " + (f"滚了{'大约' if r.get('about') else ''} {r['px']} 像素，约 {r['px'] / r['size']:.1f} 屏" if r["size"] else f"转了一下滚轮，画面换了，但看不出是滚动（可能是翻图、视频，或者一次翻一条的页面）。要滚别的一栏，写它里面的位置，比如 {verb} 1050 400") + ("，到头了" if r["end"] else "")
        raise Wrong(f"没有「{verb}」这个动作")

    def page(self, E):
        """What is on the page, one line for the AI: what can be used first by kind, then plain text; what is out of view by name only."""
        web = any(e["web"] for e in E); x0, y0, x1, y1 = self.window(); on, off, seen, top = [], [], set(), []
        for e in E:
            if web and not e["web"] or e["role"] in ("window", "webarea") or not (e["name"] or e["value"] or e["role"] == "textfield"): continue
            if e["role"] == "statictext" and e["up"] and norm(e["name"] or e["value"]) in norm(e["up"]): continue  # already said by its button
            if e["role"] in ("group", "unknown", "article", "row", "list", "heading") and len(e["name"]) > 40: continue
            t = (e["name"] or e["value"])[:60]; cx, cy = round(e["x"] + e["w"] / 2), round(e["y"] + e["h"] / 2); key = (norm(t), cx // 12, cy // 12)
            if key in seen: continue
            seen.add(key); v = f"={e['value'][:40]}" if e["value"] and e["value"] != e["name"] and e["role"] != "statictext" else ""; st = "".join(f" {s}" for s in e["states"])
            if e["role"] == "textfield" and HIDE.search(t): v = ""
            if e["off"] or not (x0 <= cx < x1 and y0 <= cy < y1): off.append(t)
            else: on.append(f"{'' if e['role'] in ('statictext', 'group', 'heading') else '[' + e['role'] + '] '}{t}{v}{st}@{cx},{cy}")
        self.floats()
        for w in self.over:  # its buttons can be used like all others, but the window in front does not tell of them
            L = list(dict.fromkeys(f"{'' if e['role'] in ('statictext', 'group', 'heading') else '[' + e['role'] + '] '}{(e['name'] or e['value'])[:60]}@{round(e['x'] + e['w'] / 2)},{round(e['y'] + e['h'] / 2)}" for e in w["items"] if (e["name"] or e["value"]) and not e["off"] and e["role"] not in ("window", "webarea")))
            if L: top.append(f"\n浮在上面的「{w['name']}」：" + "  ".join(L[:40]))
        return on[:150] + top + ([f"\n不在视野里：{'、'.join(dict.fromkeys(off))[:900]}"] if off else [])

    def wake(self):
        """A sleeping computer sends no picture: touch a key that does nothing and wait."""
        try: return self.look()
        except NoPicture:
            for _ in range(2):
                try: self.hands.key("shift")
                except RuntimeError: pass
                try: self.eye.up(8); return self.look()
                except NoPicture as x: e = x
            raise e

    def unlock(self, word):
        """The person's own password at the lock screen of their Mac, typed as they would. Before every key the computer has to say again that it is still locked: a moment too late, and the password would
        land in whatever is in front. "open"; "there": somebody else has opened it; "hand": somebody is there; "late": the same, but it had been typed already; "wrong": typed, and still locked; "failed".
        The word is kept nowhere and stands in no message."""
        h = self.helper; t0 = self.t0 = time.monotonic(); typed = sent = False; key = [t0]

        def shut():
            """Is it locked? Said after the last key, not before."""
            t = time.monotonic()
            while not h.state or h.state["at"] <= key[0] + 0.02:
                if time.monotonic() - t > 1.5 or not h.here: raise Wrong("the computer does not say whether it is locked")
                time.sleep(0.01)
            n = h.state
            if h.halt > t0: raise Halt
            if n["input"] > max(self.hands.mine + 0.4, t0): raise InUse
            return n.get("locked") is True

        def still():
            if not shut(): raise Wrong("open already")
            key[0] = time.monotonic()

        def open_(limit):
            t = time.monotonic()
            while time.monotonic() - t < limit:
                key[0] = time.monotonic()
                if not shut(): return True
            return False
        h.watch(True)  # from now on it says so thirty times a second
        try:
            if not shut(): return "there"
            try: self.wake()
            except (NoPicture, RuntimeError): pass
            still(); self.hands.key("shift"); time.sleep(1)  # the field for the password comes with the first key
            if self.hands.caps(): still(); self.hands.tap("capslock", 0.12)
            still(); self.hands.key("cmd+a"); still(); self.hands.key("backspace"); typed = True
            self.hands.type(word, still, 0.03); still(); sent = True; self.hands.key("enter"); typed = False
            if open_(8): time.sleep(1); return "open"
            return "wrong"
        except InUse: return "late" if sent else "hand"
        except Wrong as x: return "late" if sent else "there" if str(x) == "open already" else "failed"
        except (Halt, RuntimeError, ValueError): return "late" if sent else "failed"
        finally:
            if typed and (h.state or {}).get("locked") is True:  # broken off: no half of it stays there for the next one to see how long it is
                try: self.hands.key("cmd+a"); self.hands.key("backspace")
                except RuntimeError: pass
            h.watch(False)

    @spare
    def mapped_out(self, out):
        """The end of a list: what came of the last press is on the screen now."""
        w = self.walk
        if w and self.lately and self.lately[0] > w.t and self.mapped():
            if self.atlas.sure(w, self.kind()) and self.atlas.came(w, self.lately[1], True) is False and out and " ✓ " in out[-1]: out[-1] += "（按完出来的跟以前每次都不一样，看清楚是不是他要的）"
            self.arrived()
        self.walk = None
        if self.atlas:
            try: self.atlas.save()
            except OSError as x: print("atlas:", x, flush=True)  # no room: it is remembered until the box is switched off

    def next(self, S, k, feed):
        """Line k of the list, None after the last one. One that is still being written is waited for; not for ever, and not when nobody is left who could write it."""
        t = time.monotonic()
        while feed and not feed.wait(k, 0.05) and self.helper.here and time.monotonic() - t < 90:
            self.stopped()
        return S[k] if k < len(S) else None

    def ahead(self, S, k, feed):
        """A list that is being written is tidied as it goes: 「open X」 waits for the line behind it, which may be the one that closes X again. (what to do instead of line k, how many lines that is)"""
        l = S[k]; j = k + 1
        if not feed or not self.quits or not re.match(r"open (?!https?://)", l): return l, 1
        while (n := self.next(S, j, feed)) and re.match(r"(sleep|wait)\b", n): j += 1
        R = self.tidy(S[k:j + 1]); return (R[0], j + 1 - k) if len(R) == 1 and n else (l, 1)

    def attempt(self, line):
        """Report a verified mismatch to the planner with a scoped visual
        diagnosis. Only resolve() can turn a miss into a position. A write,
        a click or an application launch is never replayed here."""
        if needs_yes(line): return self.sends(line)
        try:
            return self.step(line)
        except (Unconfirmed, Missing):
            if (not self.reviewed and not HIDE.search(line) and " | " not in line
                    and not line.startswith("chat ") and self.diagnose):
                self.review_failure("effect",("replan","stop"))
            raise

    def sends(self, l):
        """A step that may leave the house. Every one of them comes through here, whoever wanted it: an agent, the assistant, the list of what waits. So here it is told to the computer, which keeps the book of
        what has gone out (Sent.swift): what is in it is not done a second time. Not sure: the button was pressed, and what came of it was not seen."""
        self.review_disabled = True  # approval and externally visible actions are never recovery probes
        was, self.sent, fine = self.sent, False, False; f = self.front() or ""
        try: r = self.step(l); fine = True; return r
        finally:
            chat = l.startswith("chat ")
            if self.helper.here and (fine or self.sent): self.helper.send({"went": shown(l), "sure": fine, "front": f}); self.pressed |= not chat
            self.sent |= was
            self.review_disabled = False

    def do(self, text, feed=None):
        self.begin_review()
        out, t0 = [], time.monotonic(); self.t0 = t0; S = cleaned(text); self.clicked = self.sent = self.pressed = self.bare = False; self.began = 0; self.E = self.over = []; self.old = self.shut = None; self.done = 0; self.came = []; self.walk = None; self.lately = None; self.pressed_at = 0; self.led = []; self.detour = []; self.touched = ""
        if feed:
            with feed.c: feed.lines[:0] = S; S = feed.lines
        self.hands.area = self.helper.hello.get("area") or (0, 0, W, H)
        def untouched(reason):
            self.look()  # return a current picture even when the first request was declined
            return reason
        if S and (self.helper.now() or {}).get("locked"): return untouched("电脑锁着，没有动。等用户解开；不急的事可以用 task 排队（when: away）")
        if S:
            previous_check = getattr(self.hands, "check", None)
            try:
                if not feed: S = self.tidy(S)
                alone = lambda: not (feed and not feed.over) and all(re.match(r"(quit|sleep)\b", l) for l in (self.tidy(S) if feed else S))  # needs neither the mouse nor the keyboard: no reason to wait for them
                try:
                    why = self.claim(alone)
                    if why: return untouched(why)
                    if not alone():
                        self.hands.check = self.check_input
                        self.wake()
                    else:
                        self.look()
                    self.stopped()
                except InUse as x: return untouched("没有动：" + str(x))
                except Halt: return untouched("被叫停，没有动")
                self.rests = None
                if at := (self.helper.now() or {}).get("sign"): self.hands.pos = self.rests = tuple(at)  # there the sign lies (Marks.swift), and it is our pointer: the first move begins there, not where we were last, and goes straight to what is to be clicked
                self.began = float("inf") if alone() else time.monotonic(); k = 0
                try:
                    while feed and (l := self.next(S, k, feed)) and re.match(r"(sleep|look)\b", l): k += 1  # only the first line after these tells where it all is to be done
                    if t0 - self.told > 3: self.came += self.things()  # what came up by itself since the last list, a window that was slow
                    S, why = self.still(S)
                except Halt: S, why = [], "被叫停，没有动"
                except InUse as x: S, why = [], "没有动：" + str(x); self.reached = None
                if why: out.append(why)
                while S:
                    label = ""
                    try:
                        self.reviewed = False
                        self.review_note = ""
                        if not self.next(S, self.done, feed): break
                        k = self.done; l, many = self.ahead(S, k, feed); label = shown(l); self.hush(); t = time.monotonic()
                        if self.helper.here: self.helper.send({"doing": label})
                        if self.asked(l): out.append(f"{k + 1}. {label}：不用点，{self.shut} 已经关了"); self.done += 1; continue
                        if not re.match("sleep|quit", l): self.shut = None
                        then = S[k + many] if len(S) > k + many else "sleep" if feed and not feed.over else ""  # not written yet: it may be one
                        if not l.startswith("sleep"): self.old = self.look() if then.startswith("sleep") else None
                        if feed and needs_yes(l): raise Wrong("这一步要先问过用户")
                        if self.bare:  # what is to be seen belongs to other programs: the same names may stand there
                            seeing = not re.match(r"(key|open|quit|close|url|chat|sleep|look|os)\b", l)
                            if seeing: self.launch(self.reached)  # a slow one may have come by now
                            if seeing and self.bare: raise Wrong("刚打开的程序在最前面，但没看到它的窗口，屏幕上的是别的程序，所以没有动。看一下屏幕；要新开窗口多半是 key cmd+n")
                            if not l.startswith(("sleep", "look")): self.bare = False
                        self.corrected = False
                        r = self.attempt(l); self.done += many
                        if self.review_note: r = (r or "") + f"（视觉纠错：{self.review_note}）"
                        if self.corrected: r = (r or "") + "（重新定位，已放大复核）"
                        out.append(f"{k + 1}. {label} ✓ {time.monotonic() - t:.1f}s {r or ''}".rstrip())
                    except Halt: self.walk = None; out.append((f"停在「{label}」：" if label else "后面的没做：") + "被叫停" + ("。已经按过发送，先看聊天再说" if self.sent else "")); break
                    except InUse as x: self.walk = None; out.append((f"停在「{label}」：" if label else "后面的没做：") + str(x) + ("。已经按过发送，先看聊天再说" if self.sent else "")); self.reached = None; break
                    except (Wrong, RuntimeError, ValueError) as x:
                        note = f"（视觉诊断：{self.review_note}）" if self.review_note else ""
                        out.append(f"停在「{label}」：{x}{note}" + ("。已经按过发送，先看聊天再说" if self.sent else ""))
                        break
            finally:
                try:
                    if self.back: self.switch(self.back)
                except (Halt, InUse): pass  # never type a cleanup shortcut over the person
                finally:
                    self.back = None
                    self.hands.check = previous_check
                    self.controlled = False
                    self.helper.watch(False)
        else:
            self.look()  # a read-only look must never wiggle the mouse or press Shift
        self.settle(0.12, 1.5); E = self.tree()
        if self.walk and self.lately and self.mapped() and self.atlas.sure(self.walk, self.kind()) and self.atlas.came(self.walk, self.lately[1]) is False and self.there_yet(max(0.6, 2 * self.atlas.took(self.walk))): self.settle(0.12, 0.8); E = self.tree()  # still on its way: what is told now should be how it looks afterwards
        T = [] if E else self.text(); f = self.front(); self.mapped_out(out); self.reached = f or self.reached; rows = self.page(E); self.shown, self.told = self.shown if f in SECRET else self.title, time.monotonic()
        for l in sorted(T, key=lambda l: (round((l[2] + l[4] / 2) / 14), l[1])): rows.append(f"{l[0]}@{round(l[1] + l[3] / 2)},{round(l[2] + l[4] / 2)}")
        if not E and (d := self.desk()):  # only whether something is in it, not what: the words are in the list anyway, and what stands here would count as said (Sent.swift)
            try: full = "（有内容）" if d[4]["desk"].holds(T) else ""
            except Wrong: full = ""
            rows.append(f"[textfield] 输入框{full}@{d[0]},{d[1]}")
        if self.pressed and self.helper.here: self.helper.send({"seen": "  ".join(rows)[:8000], "window": self.window()})  # in which chat that was
        new = self.news() if S and f not in SECRET and not abroad(f) else ""
        where = f"前面是 {f}，窗口 {self.window()}" if f else "电脑上没有小程序：只靠看，不知道有没有人在用。请负责人打开名叫「KVM」的 U 盘，双击 KVMBox，点「同意并安装」"
        if f and self.helper.hello.get("ax") is False: where += "。小程序还看不到按钮的名字：请负责人在系统设置「隐私与安全性」里打开 KVMBox 的开关（「辅助功能」，新系统叫「装置控制和资料取用」）"
        return "\n".join(out) + f"\n用时 {time.monotonic() - t0:.1f}s，{where}{new}\n" + "  ".join(rows)
