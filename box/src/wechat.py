"""A message or a file to one person or one group in WeChat.
Nothing in here knows where anything stands. The person stretches the window, the list of chats and the input box, has an article or a second chat in front, dark colours, another language. So each time anew:
  which window   the little program brings WeChat's own one forward, and it counts only when what we typed shows up in its search field
  which part     the list ends at a line that runs through the whole window, the input box is the closed frame at the bottom (seams)
  who            the line that carries their WeChat ID is clicked; the chat that opens has to bear the name that stood on that line, or the one from the contacts
  what           the input box is empty before, holds ours afterwards, and is empty again when it has gone out. Empty is two things at once: nothing drawn in it, and the button that sends is not green
The pointer covers what it points at (Marks.swift: 35 dots to the left of its tip, 25 above, 45 to the right and below). So it is moved aside before anything is read.
One of them not seen: nothing goes out, and it says which. Numbers in here are sizes inside WeChat's own parts, which nobody can change, never places in the window."""
import difflib, os, re, time, unicodedata
from hans import HANS
from steps import Wrong
plain = lambda t: re.sub(r"[\W_]", "", unicodedata.normalize("NFKC", t)).lower()  # emoji and spaces are not read reliably; ⑧ is an 8
code = lambda t: plain(t).translate(str.maketrans("il|oq", "11100"))  # letters and digits that look alike; WeChat itself has searched for the exact ID
fold = lambda t: plain(t).translate(HANS).translate(str.maketrans("il|o", "1110"))  # the same name in either writing; AI is read as Al
AGAIN = "什么都没发，可以再试"  # Away.swift looks for these words


CUT = re.compile(r"(…|⋯|\.{2,})\s*$")  # no room for the rest of the name


class Never(Wrong): pass  # trying again would not help
class Missing(Wrong): pass  # not among what was found; after a few seconds of looking that is final


def shows(want, got):
    """A long text may be cut off and single characters may be misread."""
    a, b = plain(want), plain(got)
    return bool(a and b) and (a in b or sum(m.size for m in difflib.SequenceMatcher(None, a, b, autojunk=False).get_matching_blocks()) >= 0.75 * min(len(a), len(b)))


PEOPLE = "(群[組组聊]|groups?|groupchats?)"
OTHERS = "(聯絡人|联系人|contacts?|聊天[記记][錄录]|chathistory|功能|features?|公[眾众][號号]|官方[賬账帳][號号戶户]|officialaccounts?|小程[序式]|miniprograms?|收藏|favorites?)"
COUNT = r"\s*[（(]\s*\d{1,4}\s*[)）]\s*$"  # how many are in a group, behind its name at the top. With one person there is none
HINT = "[語语]音[輸输]入$|^[Il|丨]$"  # its own grey words in an empty input box; the pointer over text
PICTURES = (".png", ".jpg", ".jpeg", ".gif", ".webp", ".heic", ".bmp", ".mp4", ".mov", ".m4v", ".avi", ".mkv", ".webm")  # these stand in the input box as a picture, without their name


def same(name, got):
    """A name as it stands somewhere in the window: whole, or cut off at the end because it is too long."""
    a, b = plain(name), plain(got); odd = plain("".join(c for c in name if unicodedata.category(c) != "No"))  # ⑧ is seen as 8 one time and not at all the next
    return a == b or odd != "" and odd == b or bool(re.search(r"(…|⋯|\.{2,})\s*$", got)) and len(b) >= 8 and a.startswith(b)


def nearly(name, got):
    """One letter of four or more read wrongly. Good enough only for the person whose WeChat ID stood on the line we clicked, never for a group: those may differ in one sign."""
    a, b = code(name), code(got); return min(len(a), len(b)) >= 4 and abs(len(a) - len(b)) <= 1 and sum(m.size for m in difflib.SequenceMatcher(None, a, b, autojunk=False).get_matching_blocks()) >= max(len(a), len(b)) - 1


def holds(wid, got):
    """This WeChat ID, whole or with a sign or two lost. WeChat has searched for the exact one, and where a part is lost the name above has to be read without a fault."""
    a, b = code(wid), code(got); m = difflib.SequenceMatcher(None, a, b, autojunk=False).find_longest_match(0, len(a), 0, len(b)); return a in b or m.size >= max(5, len(a) - 2)


def alike(a, b): return sum(m.size for m in difflib.SequenceMatcher(None, a, b, autojunk=False).get_matching_blocks()) / max(len(a), len(b), 1)


def ends(a, b):
    """Is b the end of a, but for two or three wrong signs in front of it? At least five that are right."""
    m = difflib.SequenceMatcher(None, a, b, autojunk=False).find_longest_match(0, len(a), 0, len(b)); return m.size >= 5 and m.a + m.size == len(a) and m.b <= 3 and len(b) - m.b - m.size <= 1


def seams(pic, box, side, over=()):
    """Where a line runs through (nearly) the whole of box, from top to bottom (side) or from left to right. Parts of a window end there, whatever their colours and wherever they were drawn to.
    Nothing that is written or sent in a chat is that long. The two edges of a thin line are one. Where something floats above it does not count."""
    from PIL import Image, ImageChops
    g = pic.image().crop(box).convert("L"); w, h = g.size; n, d = 80, 4
    if w <= d or h <= d: return []
    g = g.resize((w, n) if side else (n, h), Image.NEAREST); a, b = (g.crop((d, 0, w, n)), g.crop((0, 0, w - d, n))) if side else (g.crop((0, d, n, h)), g.crop((0, 0, n, h - d)))
    D = ImageChops.difference(a, b).point([0] * 4 + [255] * 252); k = 1 if side else 0; at = [box[k] + (i + 0.5) * (box[k + 2] - box[k]) / n for i in range(n)]
    keep = [i for i, v in enumerate(at) if not any(o[k] - 4 <= v <= o[k + 2] + 4 and o[1 - k] < box[3 - k] and o[3 - k] > box[1 - k] for _, *o in over)]
    if n // 4 <= len(keep) < n:
        m = Image.new("L", (w - d, len(keep)) if side else (len(keep), h - d))
        for j, i in enumerate(keep): m.paste(D.crop((0, i, w - d, i + 1) if side else (i, 0, i + 1, h - d)), (0, j) if side else (j, 0))
        D = m
    S = D.resize((w - d, 1) if side else (1, h - d), Image.BOX).tobytes(); R = []
    for i, v in enumerate(S):
        if v < 204: continue  # four fifths of the way
        if R and i - R[-1][1] <= 10: R[-1][1] = i
        else: R.append([i, i])
    return [(box[0] if side else box[1]) + (i + j + d) // 2 for i, j in R]


def moved(a, b, box, but):
    """Does something else stand in box now? Only the outlines of what is written are compared: the line under the pointer gets another colour. but: the pointer itself."""
    from PIL import Image, ImageChops
    def lines(p): g = p.image().crop(box).convert("L"); w, h = g.size; e = ImageChops.difference(g.crop((1, 0, w, h)), g.crop((0, 0, w - 1, h))).point([0] * 30 + [255] * 226); e.paste(0, (but[0] - box[0], but[1] - box[1], but[2] - box[0], but[3] - box[1])); return e
    p, q = lines(a), lines(b); n = lambda i: i.histogram()[255]; return n(ImageChops.difference(p, q)) > 0.6 * max(60, n(p))


class Room:
    """The chat in this window, measured on the picture that has just been taken. field: the text in the search field, None for a window that has none: a chat taken out into one of its own.
    over: [name, x0, y0, x1, y1] of what other programs let float above it: the bar of an input method, a little icon, a notice."""
    def __init__(s, steps, win, field, over=()):
        x, y, w, h = win; s.steps, s.pic, s.field, s.over = steps, steps.pic, field, over; steps.room = s; s.x, s.y, s.r, s.b = max(0, x), max(0, y), min(1920, x + w), min(1080, y + h); s.left = s.x
        if field:
            s.left = next((v for v in seams(s.pic, (s.x, s.y + 8, s.r, s.b - 8), True, over) if v > field[1] + field[3]), 0)
            if not s.left: raise Wrong("没认出聊天列表和聊天内容的分界" + s.hidden((s.x, s.y, s.r, s.b), 0.1))
        m = field[2] + field[4] // 2 if field else 0; L = sorted((l for l in s.lines(s.left + 2, m - 17, s.r, m + 17) if field) if field else s.lines(s.x, s.y, s.r, s.y + 56), key=lambda l: l[1]); s.title = []; end = s.left + 20
        for l in L:  # it begins at the left; the little pictures of the buttons far to the right are read as signs now and then
            if not plain(l[0]): continue
            if l[1] - end > 40 and (s.title or field): break
            s.title.append(l[0].strip()); end = l[1] + l[3]

    def lines(s, x0, y0, x1, y1): return s.steps.eye.lines(s.pic, (max(0, x0), max(0, y0), min(1920, x1), min(1080, y1)))

    def hidden(s, box, much=0.02):
        """Who covers a good part of this, for the person to read."""
        for n, *o in s.over:
            if max(0, min(box[2], o[2]) - max(box[0], o[0])) * max(0, min(box[3], o[3]) - max(box[1], o[1])) > much * (box[2] - box[0]) * (box[3] - box[1]): return f"，被「{n}」的窗口挡住了"
        return ""

    @property
    def box(s):
        """Where one writes: the frame that stands on the bottom of the window and is closed on both sides. Pages one cannot write on (articles, notices) have none. What is in it may draw lines of its own across it."""
        def closed(y): V = seams(s.pic, (s.left, y + 10, s.r, s.b - 20), True, s.over); return any(4 < v - s.left <= 16 for v in V) and any(5 < s.r - v <= 16 for v in V)  # the corners are round
        top = next((v for v in seams(s.pic, (s.left + 16, s.y, s.r - 16, s.b), False, s.over) if v < s.b - 80 and closed(v)), 0)
        if not top: raise Wrong("没认出输入框" + s.hidden((s.left, s.b - 150, s.r, s.b)))
        return s.left + 12, top + 4, s.r - 14, s.b - 50  # below that stand its buttons

    def written(s, box): return [l for l in s.lines(*box) if not re.search(HINT, l[0].strip()) and not any(o[0] - 4 < l[1] + l[3] // 2 < o[2] + 4 and o[1] - 4 < l[2] + l[4] // 2 < o[3] + 4 for _, *o in s.over)]

    def drawn(s, box, over):
        """How much of it is not its own background, without the grey hint and these things that float above."""
        g = s.pic.image().crop(box).convert("L"); w, h = g.size; back = max(range(256), key=g.histogram().__getitem__); P = [(l[1] - 3, l[2] - 3, l[1] + l[3] + 3, l[2] + l[4] + 3) for l in s.lines(*box) if re.search(HINT, l[0].strip())] + [(o[0] - 4, o[1] - 4, o[2] + 4, o[3] + 4) for _, *o in over]
        for a, b, c, d in P:
            a, b, c, d = max(0, a - box[0]), max(0, b - box[1]), min(w, c - box[0]), min(h, d - box[1])
            if c > a and d > b: g.paste(back, (a, b, c, d))
        return sum(n for v, n in enumerate(g.histogram()) if abs(v - back) > 25) / (w * h)

    @property
    def lit(s):
        """The button that sends is green as soon as there is something to send, grey before."""
        a, b, c = s.pic.image().crop((s.r - 120, s.b - 56, s.r - 14, s.b - 12)).split(); from PIL import ImageChops as I
        d = I.subtract(I.lighter(I.lighter(a, b), c), I.darker(I.darker(a, b), c)).histogram(); return sum(d[90:]) > 0.06 * sum(d)

    def bare(s, box):
        """Nothing in it. Two thin signs are 0.0043 of it. What is read does not count: the blinking line is a 1 now and then."""
        if s.lit: return False
        if s.drawn(box, ()) < 0.004: return True
        if x := s.hidden(box, 0.3): raise Wrong("看不清输入框" + x)
        return s.drawn(box, s.over) < 0.004


class Desk(Room):
    """Only where one writes, in the window of WeChat that is in front, as the person has left it: nothing has been typed into its search field, so nobody says where that is. Of all lines from top to bottom the chat begins at the
    one that has the closed frame right behind it, or at the edge when it has a window of its own. at: the place, from left to right and from top to bottom."""
    def __init__(s, steps, win, over=()):
        s.steps, s.pic, s.field, s.over, s.title = steps, steps.pic, None, over, []; s.x, s.y, s.r, s.b = max(0, win[0]), max(0, win[1]), min(1920, win[2]), min(1080, win[3])
        for s.left in [v for v in reversed(seams(s.pic, (s.x, s.y + 8, s.r, s.b - 8), True, over)) if v < s.r - 200] + [s.x] if s.r - s.x >= 300 and s.b - s.y >= 300 else []:
            try: s.at = s.box; return
            except Wrong: pass
        raise Wrong("没认出输入框")

    def holds(s, lines=None):
        """What is in it already: the words, or that it is something else. Empty when there is nothing. lines: what has been read of this picture before, so that it is not read once more."""
        if lines is not None: s.lines = lambda a, b, c, d: [l for l in lines if a <= l[1] + l[3] / 2 < c and b <= l[2] + l[4] / 2 < d]
        if s.bare(s.at): return ""
        return "".join(l[0] for l in s.written(s.at) if len(plain(l[0])) > 1 or plain(l[0]) not in ("", "1", "i", "l")) or "图片或表情"


WHEN = re.compile(r"\s*((昨天|前天|yesterday)?\s*\d{1,2}\s*[:：]\s*\d\d|昨天|前天|yesterday|(星期|週|周)[一二三四五六日天]|(mon|tues|wednes|thurs|fri|satur|sun)day|(\d{2,4}/)?\d{1,2}/\d{1,2})\s*$", re.I)  # behind a name in the list: when something was said there last


CLOSER = (1, 110, 17), (1.25, 110, 17), (1.5, 114, 17), (2, 114, 17), (1.25, 114, 17), (2.25, 110, 17), (1, 114, 14), (1.75, 114, 14), (1.1, 114, 20), (1.4, 112, 15)  # how often enlarged, from where, how high: each reading is a little different, 80 ms


class Chats:
    """The list of chats at the left of WeChat's own window, as the person has left it. WeChat tells nobody what stands in it, not even that there is more than is to be seen. Below each name stands what was said there last; that is never taken for a name.
    A chat in a window of its own, an article, a search that is going on have no such list."""
    def __init__(s, steps, win, over=()):
        s.steps = steps; s.over = over; s.x, s.y, s.r, s.b = max(0, win[0]), max(0, win[1]), min(1920, win[2]), min(1080, win[3]); s.right = 0
        if s.r - s.x >= 400 and s.b - s.y >= 300: s.right = next((v for v in seams(steps.pic, (s.x, s.y + 8, s.r, s.b - 8), True, over) if v - s.x > 190 and v < s.r - 200), 0)
        if not s.right or not any(re.search("搜|[尋寻]|search", l[0], re.I) for l in steps.eye.lines(steps.pic, (s.x + 90, s.y, s.right, s.y + 52))): raise Wrong("没认出聊天列表")
        s.top = s.y + 52; s.at = s.x + 70, (s.top + s.b) // 2; s.page = round(0.8 * (s.b - s.top)); s.read = {}  # at: where the wheel is turned. Over the little pictures, so that the pointer covers no name

    def rows(s):
        """[(name, x, y)], from top to bottom: the middle of each name that is wholly to be seen now."""
        L = sorted((l for l in s.steps.eye.lines(s.steps.pic, (s.x + 60, s.top, s.right, s.b)) if 102 <= l[1] - s.x <= 136 and plain(l[0])), key=lambda l: l[2]); R = []; c = [l[2] + l[4] / 2 for l in L]
        for i, l in enumerate(L):
            if any(11 <= c[i] - v <= 31 for v in c) or c[i] > s.b - 12: continue  # something stands close above it: that is the name, and this is what was said
            if c[i] < s.top + 36 and not any(11 <= v - c[i] <= 31 for v in c): continue  # cut off at the top: may be either
            n = WHEN.sub("", l[0]).strip()
            if plain(n) and not any(o[0] - 4 < l[1] + 20 < o[2] + 4 and o[1] - 4 < c[i] < o[3] + 4 for _, *o in s.over): R.append((n, l[1] + min(l[3], 60) // 2, round(c[i])))
        return R

    def again(s, a, n, y):
        """Is it a that stands in this line, read as n? Looked at closer, a few times."""
        if (a, n, y) not in s.read:
            B = [fold(n)]
            for k, l, d in CLOSER:
                if (v := voted(a, B)) is not None: break
                T = [fold(WHEN.sub("", t)) for t in s.steps.eye.near(s.steps.pic, (s.x + l, max(s.top, y - d), s.right - 8, min(s.b, y + d)), k)]; B.append(max((t for t in T if t), key=lambda t: alike(a, t), default=""))
            s.read[a, n, y] = bool(voted(a, B))
        return s.read[a, n, y]

    def find(s, want):
        """(x, y, name) of the chat of exactly this name, None when it is not to be seen now. One that is only like it, or has no room for its whole name, is told with its place and left alone: the right name in the wrong chat is worse than none.
        So is everything with a sign like ⑧ in it: ⑱ is read as that too."""
        a, R = fold(want), s.rows(); odd = any(unicodedata.category(c) == "No" for c in want); P = [(x, y, n) for n, x, y in R if a and fold(n) == a]
        if not P and len(a) >= 2 and not odd: P = [(x, y, want) for n, x, y in sorted(R, key=lambda r: -alike(a, fold(r[0])))[:3] if not CUT.search(n) and 0.5 <= alike(a, fold(n)) and s.again(a, n, y)]
        if len(P) == 1 and not odd: return P[0]
        def like(n): b = fold(n); return bool(CUT.search(n)) and len(b) >= 4 and a.startswith(b) or len(a) >= 2 and b.startswith(a) and len(b) - len(a) <= 3 or len(a) >= 3 and a in b or nearly(a, b)
        N = P or [(x, y, n) for n, x, y in R if a and like(n)]
        if not N: return None
        raise Wrong("聊天列表里" + ("叫这个名字的不止一个：" if len(P) > 1 else "有像的，名字不完全一样：") + "，".join(f"「{n}」@{x},{y}" for x, y, n in N[:5]) + f"。没有点。是它就写 click {N[0][2]}@{N[0][0]},{N[0][1]}")


def voted(a, B):
    """Do these readings of one line say a, taken together? None: not clear yet. Each sign of it has to be read at its place at least twice, and no other sign there more often; nothing may be added.
    檔案傳輸 came out as 案傳翰, 檔案傳輸, 案傳輸 (2026-12-17): the chip loses a small traditional letter every other time. So a lost sign only means: read once more. Another sign in its place, three times and never the right one, means another name."""
    yes = [0] * len(a); other = [{} for _ in a]; more = 0
    for b in B:
        for op, i, j, p, q in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes():
            if op == "insert" or op == "replace" and q - p > j - i: more += 1
            for k in range(i, j):
                if op == "equal": yes[k] += 1
                elif op == "replace" and q - p == j - i: other[k][b[p + k - i]] = other[k].get(b[p + k - i], 0) + 1
    if not a or more > 1 or any(not y and max(o.values(), default=0) > 2 for y, o in zip(yes, other)): return False
    return len(B) > 2 and all(y >= 2 and y >= max(o.values(), default=0) for y, o in zip(yes, other)) or None


def chat(s, *a, **k):
    try: return go(s, *a, **k)
    except Wrong as x:
        r = getattr(s, "room", None); print("wechat:", "sent" if s.sent else "not sent", r and {"window": (r.x, r.y, r.r, r.b), "list ends": r.left, "field": r.field and r.field[1:], "floating": [o[1:] for o in r.over]}, flush=True)  # where things stood, nothing of what was said
        if s.sent or isinstance(x, Never): raise
        raise Wrong(f"{x}。{AGAIN}") from x


def go(s, to, say, ok, file=""):
    if not s.helper.here: raise Never("微信要靠电脑上的小程序核对是谁，它现在不在")
    g = re.fullmatch(r"群[:：]\s*(.+)", to); m = None if g else re.fullmatch(r"(.+?)\s+([A-Za-z][\w-]{5,19})", to)  # name and WeChat ID, as the agent looked them up
    p = {"name": g[1], "id": g[1]} if g else {"name": m[1], "id": m[2]} if m else s.ask("person", 30, to=to) or {"error": f"还要加上微信号，写成 chat {to} 微信号 = 文字。先查清楚，不要猜"}
    if p.get("error"): raise Never(p["error"])
    name, wid = p["name"], p["id"]; thing = os.path.basename(file); names = [name]; main = field = None
    if not plain(name): raise Never(f"这个{'群名' if g else '名字'}只有符号，盒子核对不了，没有动")
    s.launch("WeChat")

    near = lambda a, b: all(abs(p - q) <= 6 for p, q in zip(a, b))

    def win():
        """The window of WeChat that is in front. What is too small for a chat hangs over one."""
        w = [v for v in s.ask("wins") or [] if v[2] >= 360 and v[3] >= 300]
        if not w: raise Wrong("微信窗口没有出来")
        return w[0]

    def until(f, limit=4):  # the check itself says what is wrong
        t = time.monotonic()
        while True:
            s.guard()
            try: return f()
            except Never: raise
            except Wrong:
                if time.monotonic() - t > limit: raise
            time.sleep(0.05)

    def floats(): z = tuple(s.helper.ours() or ()); return [[o["name"], *b] for o in s.ask("over", name="WeChat") or [] for b in o["boxes"]] + ([["KVMBox", *z]] if len(z) == 4 else [])

    def aside(v):
        """The pointer away from names, results and the input box: to the right, where only old messages stand."""
        s.guard(); s.hands.move(v[0] + v[2] - 60, v[1] + int(v[3] * 0.4)); s.look()

    def room():
        s.look(); v = win(); (px, py) = s.hands.pos
        if v[0] - 45 < px < v[0] + v[2] + 35 and not v[1] + 85 < py < v[1] + v[3] * 0.45: aside(v)
        return Room(s, v, field if near(v, main) else None, floats())

    def raised():
        """WeChat's own window, not an article or a second chat: brought forward, whole on the screen."""
        nonlocal main
        r = s.ask("raise", name="WeChat") or {"error": "电脑上的 KVMBox 没有回应"} if "raise" in (s.helper.hello.get("can") or ()) else {"win": win()}  # the one for Windows cannot do it yet: then the one in front has to be the right one
        if "win" not in r: raise Wrong(r.get("error") or "微信的主窗口没有出来")
        if not near(win(), r["win"]): time.sleep(0.15); raise Wrong("微信的主窗口没有到前面来")
        main = r["win"]

    def typed():
        """What we typed, in a search field at the top left of this window: then it is the main one, and we know where its search field is. A long name is longer than the field, then its end is seen: the first sign cut through,
        and the little glass before it read as a Q. On 2026-12-17 that failed four times in a row with a list 300 wide, until somebody pulled it wider."""
        x, y, w, h = main; a = code(wid); return min((l for l in s.eye.lines(s.pic, (max(0, x), max(0, y), min(1920, x + w), min(1080, y + 56))) if l[1] < x + 200 and (b := code(l[0])) and (a[:8] in b or ends(a, b))), key=lambda l: l[1], default=None)

    def searched():
        nonlocal field
        s.look(); field = typed()
        if not field: raise Wrong("要搜的字没有进搜索框，撤销了，没有动别的")

    def found():
        """What hangs below the search field, from top to bottom. Below the heading for the web nothing is ours."""
        s.look(); L = sorted(s.eye.lines(s.pic, (max(0, field[1] - 30), field[2] + field[4] + 8, min(1920, field[1] + 310), min(1080, main[1] + main[3]))), key=lambda l: l[2])
        return L[:next((i for i, l in enumerate(L) if re.search("搜[尋寻索][網网][路絡络]|搜一搜|searchtheweb|searchweb", plain(l[0]))), len(L))]

    def person():
        """The line with this WeChat ID, and the name above it."""
        L = found(); other = ""
        for l in L:
            if not holds(wid, l[0]) or re.search("包含|contain", l[0], re.I) or l[1] > field[1] + 120: continue  # a chat in which somebody wrote it, or a group with this person in it
            for n in [l] + [n for n in L if 6 < l[2] - n[2] < 40 and abs(n[1] - l[1]) < 40]:
                if plain(name) in (plain(n[0]) if n is not l else plain(l[0]).replace(plain(wid), "")) or n is not l and code(wid) in code(l[0]) and shows(name, n[0]): return n[1] + min(n[3], 60) // 2, (n[2] + l[2] + l[4]) // 2, "" if n is l else n[0]
                if n is not l: other = n[0]
        raise Missing(f"微信号 {wid} 搜到的是「{other}」，不是「{name}」，没有打开" if other else f"没搜到 {name}（{wid}），没有打开")

    def group():
        """Where it stands in what was found: under the heading for groups. What was used last comes first and may be a person of that name, the top of the chat tells."""
        part, sure, maybe = "", [], []
        for l in found():
            t = plain(l[0])
            if re.fullmatch(PEOPLE, t) and t != plain(name): part = "g"
            elif re.fullmatch(OTHERS, t) and t != plain(name): part = "o"
            elif same(name, l[0]) and l[1] < field[1] + 120 and part != "o": (sure if part == "g" else maybe).append((l[1] + min(l[3], 60) // 2, l[2] + l[4] // 2, ""))
        L = sure or maybe
        if len(L) > 1: raise Missing(f"叫「{name}」的群搜到 {len(L)} 个，分不清是哪个，没有打开")
        if not L: raise Missing(f"微信里没搜到叫「{name}」的群，没有打开。群名要一字不差")
        return L[0]

    def pick():
        """The very line that was read is clicked, and only when it still stands there: more may be found meanwhile and push it down. With the pointer on it the line cannot be read again, but it can be seen that nothing around the pointer has changed."""
        f = group if g else person; px, py = s.hands.pos
        if field[1] - 90 < px < field[1] + 370 and py > main[1]: aside(main)
        a = f(); time.sleep(0.1); b = f(); was = s.pic; x, y = b[:2]
        if abs(a[0] - b[0]) + abs(a[1] - y) > 10: raise Wrong("搜索结果还在变，没有打开")
        s.guard(); s.hands.move(x, y)
        if moved(was, s.look(), (field[1] - 30, y - 45, field[1] + 250, y + 45), (x - 35, y - 25, x + 45, y + 45)): raise Wrong("搜索结果还在变，没有打开")
        s.guard(); s.hands.click()
        if b[2]: names.append(b[2])  # what the same eyes read there is what they will read at the top

    def its(title):
        """Is this the name of the one we want? People at a company have it behind their name: 张三 @某某公司."""
        t = "".join(title)
        if g: return bool(re.search(COUNT, t)) and same(name, re.sub(COUNT, "", t))
        if re.search(COUNT, t): return any(plain(n) == plain(t) for n in names)
        return any(same(n, v) or nearly(n, v) for n in names for v in (t, re.sub(r"(?<=.)[@＠].*$", "", t)))

    def gate(has=None):
        """The open chat is this one; the input box is empty (None), holds this text, or does not matter (False)."""
        r = room()
        if not its(r.title): raise Wrong(f"打开的聊天是「{''.join(r.title)}」，不是「{name}」{'这个群' if g else ''}，没有动" if r.title else f"没认出打开的是谁的聊天{r.hidden((r.left, r.y, r.r, r.y + 50))}，没有动")
        if r.field and typed(): raise Wrong("搜索还开着，没有动")
        if has is False: return r
        b = r.box
        if has is None and not r.bare(b): w = "".join(l[0] for l in r.written(b)); raise Wrong(f"输入框里已经有{'字「' + w + '」' if w else '东西（图片或表情）'}，没有动")
        if has and not shows(has, "".join(l[0] for l in r.written(b))): raise Wrong(f"输入框里是「{''.join(l[0] for l in r.written(b))}」，不是要发的话，没有发送")
        return r
    until(raised); aside(main); s.press("cmd+f"); time.sleep(0.15); s.press("cmd+a")
    try: s.put_in(wid); until(searched, 1.5)
    except Wrong: s.press("cmd+z"); raise
    try: until(pick, 5)
    except Missing as x: raise Never(str(x))
    until(lambda: gate(None if say or file else False), 6)
    if not say and not file: return f"{name} 的聊天开着"

    def out(what, limit):
        """Sends, and sees it gone: the chat is still this one, the input box is empty again and something has come into the chat. The words need not be read there, a short one is missed now and then."""
        r = gate(False); old, talk = r.pic, (r.left + 8, r.y + 60, r.r - 8, r.box[1] - 12); s.press("enter"); s.sent = True

        def gone():
            r = gate(False)
            if not r.bare(r.box): raise Wrong(f"{what}还留在输入框里")
            if old.diff(r.pic, talk, 40) < 0.0015: raise Wrong(f"聊天里还没看到{what}")
        until(gone, limit)

    def clear():
        """Takes out again what we put in."""
        s.press("cmd+a"); s.press("backspace")
        try: until(lambda: gate(None), 2)
        except Wrong: raise Never("没有发送，但放进输入框的东西没清干净，请看一眼输入框")
    if file:  # first, and by itself: the words belong below it
        s.ready()
        if not s.ask("clip", file=file): raise Never(f"电脑上没有这个文件，或者拿不到：{file}")
        s.press("cmd+v")

        def there():  # what was put on the clipboard is known; here it only has to be seen that it has arrived, and nothing else
            r = gate(False); b = r.box; got = "".join(l[0] for l in r.written(b))
            if not (len(plain(got)) >= min(6, len(plain(thing))) and shows(thing, got)) and not (thing.lower().endswith(PICTURES) and r.lit and r.drawn(b, r.over) > 0.02): raise Wrong(f"输入框里没看到文件「{thing}」，没有发送")
        try: until(there, 8)
        except Wrong: clear(); raise
        if not ok: clear()
        else:
            out(f"文件「{thing}」", 10)
            if not say: return f"发给 {name} 了：文件「{thing}」"
        if not say: return f"试过了：{name} 的聊天对、文件对，没有发送，输入框已清空"
    s.put_in(say); time.sleep(0.1)

    def right():  # signs alone (a lone "?") are not read: then something small must stand in a box that was empty
        r = gate(say if plain(say) else False)
        if not plain(say) and (r.bare(r.box) or r.drawn(r.box, r.over) > 0.03): raise Wrong("输入框里没看到要发的字，没有发送")
    try: until(right, 2.5)
    except Wrong: clear(); raise
    if not ok: clear(); return f"试过了：{name} 的聊天对、{'文件对、' if file else ''}字对，没有发送，输入框已清空"
    out("这句话", 5); return f"发给 {name} 了：" + (f"文件「{thing}」，" if file else "") + say
