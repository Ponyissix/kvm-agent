"""Things without a name that were found once are known again by how they look: no model is asked, nothing leaves the box, and it takes a few hundredths of a second instead of seconds (icon.c).
Kept is a grey picture of 28 x 28 dots, what it was called, the program, and its company: what else is drawn right beside it, above and below. It counts as found only when
  it looks like it, and the same neighbours stand around it as before. However the window is pulled, things that stand together stay together; the distance to an edge does not (a chat list made wider).
  One with fewer than three neighbours is not known by them: then one place alone must look like it, and stand where it stood, measured from two edges next to each other.
The same drawing somewhere else may be another button: then the model is asked, but only yes or no.
It has several names: what was once found at the same place under other words is the same thing. 右上角的齿轮 for a 齿轮 that does stand at the top right counts too, but the first time the model has to say yes.
Whatever is not clear goes to the model as before. What it sends, deletes or pays is kept with it and asked about every time."""
import base64, ctypes as C, json, os, re, secrets, threading, time, unicodedata
SIZE, LEAST, CLEAR, KEEP, FAR = 28, 0.88, 0.12, 400, 260  # FAR: how far away a neighbour may be
SCALES = (1, 0.955, 1.05, 0.9, 1.11, 0.85, 1.18)  # the person may have set the screen to other sizes
ONE = re.compile("第.{1,3}[个個条條行张張篇]|[上下]一[条條行]|最后|最後|那[条條行个個]|这[条條行个個]|[《「“\"]")  # one of many: which, the words say and not the look
key = lambda t: re.sub(r"[\W_]|的|那个|图标|圖標|圖示|按钮|按鈕", "", unicodedata.normalize("NFKC", t)).lower()
PLACE = re.compile("^(左上角|右上角|左下角|右下角|左侧栏|左边栏|侧边栏|左侧|左边|左栏|右侧栏|右边栏|右侧|右边|右栏|顶部|底部|上方|下方|上面|下面|最上面|最下面|工具栏|导航栏)(里面|里|中|上)?(的)?")  # only where it stands, at the beginning; 加号右边的 is something else


def split(t):
    """(what it is, where it is said to stand): 右上角的齿轮图标 → 齿轮, 右上."""
    t = unicodedata.normalize("NFKC", t).strip(); w = ""
    while m := PLACE.match(t): w += m[1]; t = t[m.end():]
    return key(t), w


core = lambda t: split(t)[0] or key(t)


def stands(where, e):
    """Is it there, as far as the words say?"""
    a, b, c, d = e["edges"]; return not ("左" in where and a > c or "右" in where and a < c or re.search("上|顶", where.replace("栏上", "")) and b > d or re.search("下|底", where) and b < d)


class _Hit(C.Structure): _fields_ = [("x", C.c_int), ("y", C.c_int), ("fit", C.c_float)]


class Icons:
    def __init__(self, lib, path=None):
        self.L, self.path, self.all = lib, path, {}; self.last = None; self.lock = threading.RLock(); self.gone = {}; self.on = lambda: True  # gone: what was deleted, until the box is switched off; on: may it learn by itself?
        try: self.all = {(e["app"], e["what"]): e for e in map(json.loads, open(path, encoding="utf8")) if len(e["edges"]) == 4 and e["look"] and e["id"] and isinstance(e["names"], list)} if path else {}
        except (OSError, ValueError, KeyError, TypeError): pass  # a broken list costs some seconds, nothing else

    def save(self):
        if not self.path: return
        for k in sorted(self.all, key=lambda k: self.all[k]["at"])[:-KEEP]: del self.all[k]
        os.makedirs(os.path.dirname(self.path), mode=0o700, exist_ok=True); t = self.path + ".new"
        with open(os.open(t, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf8") as f: f.writelines(json.dumps(e, ensure_ascii=False) + "\n" for e in self.all.values())
        os.replace(t, self.path)

    def at(self, pic, box, look, s, least=LEAST - CLEAR):
        """Every place that looks like it at this size, the best first."""
        out = (_Hit * 64)(); n = SIZE if s == 1 else round(SIZE * s); t = look
        if s != 1: from PIL import Image; t = Image.frombytes("L", (SIZE, SIZE), look).resize((n, n), Image.BICUBIC).tobytes()
        k = self.L.icon_find(pic.b, *(int(v) for v in box), t, n, n, C.c_float(least), out); return [(h.x + n // 2, h.y + n // 2, h.fit) for h in out[:k]]

    def hits(self, pic, box, look, sizes=SCALES): return next((H for s in sizes if (H := self.at(pic, box, look, s)) and H[0][2] >= LEAST), [])  # the first size at which there is one counts

    # ---- its neighbours ----
    def grey(self, pic, x, y): h = SIZE // 2; t = (C.c_uint8 * (SIZE * SIZE))(); self.L.icon_grey(pic.b, int(x) - h, int(y) - h, SIZE, SIZE, t); return bytes(t)

    def company(self, pic, box, x, y, look, pointer=None):
        """[[dx, dy, look], …] of what is drawn next to it, six at most. [] when that does not tell it from all others on this very picture (the same three little buttons in every row)."""
        out = (C.c_int * 32)(); n = self.L.icon_near(pic.b, *(int(v) for v in box), int(x), int(y), FAR, out); P = sorted(((out[2 * i], out[2 * i + 1]) for i in range(n)), key=lambda p: abs(p[0] - x) + abs(p[1] - y)); R = []; h = SIZE // 2
        for a, b in P:
            if len(R) > 5 or not (h <= a < 1920 - h and h <= b < 1080 - h) or pointer and -24 < pointer[0] - a < 20 and -28 < pointer[1] - b < 20: continue
            l = self.grey(pic, a, b)
            if self.beside(pic, (a, b), l, 1, 2): R.append([int(a - x), int(b - y), base64.b64encode(l).decode()])
        if len(R) < 3: return []
        V = [self.friends(pic, R, *h[:2], 1) for h in self.at(pic, box, look, 1) if abs(h[0] - x) > 3 or abs(h[1] - y) > 3]; return [] if V and max(V) > 1 else R

    def beside(self, pic, at, look, s, off):
        """Is this drawing here, within a few dots?"""
        h = round(SIZE * s) / 2 + off + 1; b = (max(0, int(at[0] - h)), max(0, int(at[1] - h)), min(1920, int(at[0] + h) + 1), min(1080, int(at[1] + h) + 1)); return bool(self.at(pic, b, look, s, 0.8))

    def met(self, pic, near, x, y, s): return [self.beside(pic, (x + dx * s, y + dy * s), base64.b64decode(l), s, 3 + 0.05 * max(abs(dx), abs(dy))) for dx, dy, l, *_ in near]
    def friends(self, pic, near, x, y, s): return sum(self.met(pic, near, x, y, s))

    def among(self, pic, box, e):
        """(x, y, how many of its old neighbours stand around it, is it the only place with that many, the only one that looks like it, the size of the whole window today), None when it is not there."""
        look, N = base64.b64decode(e["look"]), e["near"]; best = None
        for s in SCALES:
            A = self.at(pic, box, look, s); V = sorted(((self.friends(pic, N, h[0], h[1], s), h) for h in A if h[2] >= LEAST - 0.04), key=lambda v: (-v[0], -v[1][2]))
            if not V or not V[0][0]: continue
            k, h = V[0]
            if not best or k > best[2]: best = h[0], h[1], k, len(V) < 2 or V[1][0] < min(k, 2), len(A) < 2 or A[1][2] < h[2] - CLEAR, s
            if k == len(N) or s == 1 and k > 2 and 2 * k >= len(N): break  # no other size will be better
        return best

    def mingle(self, e, pic, box, x, y, s):
        """Some neighbours come and go (a face, a red dot, a line of text). Those that were missing three times running make room for others."""
        if not self.on(): return
        with self.lock:
            M = self.met(pic, e["near"], x, y, s); old = len(e["near"])
            for n, there in zip(e["near"], M): n[3:] = [0 if there else (n[3] if len(n) > 3 else 0) + 1]
            e["near"] = [n for n in e["near"] if n[3] < 3]
            if s == 1 and len(e["near"]) < 6:
                for n in self.company(pic, box, x, y, base64.b64decode(e["look"])):
                    if len(e["near"]) < 6 and not any(abs(n[0] - o[0]) < 9 and abs(n[1] - o[1]) < 9 for o in e["near"]): e["near"].append([*n, 0])
            if not all(M) or len(e["near"]) != old: self.save()

    def entry(self, app, what):
        """(what was kept, is it called just that?) or None. What was learned with many others at once (survey.py) is not sure of its name until the model has said yes to it in use: of 12 icons one had a wrong name."""
        k = key(what); L = [e for e in list(self.all.values()) if e["app"] == app]; E = [e for e in L if k in map(key, e["names"])]
        if len(E) == 1: return E[0], k not in E[0].get("new", ())
        c, where = split(what)
        if E or len(c) < 2 or ONE.search(what): return None
        E = [e for e in L if any(core(n) == c for n in e["names"]) and stands(where, e)]; return (E[0], False) if len(E) == 1 else None

    def knows(self, app, what): return self.entry(app, what) is not None

    def checked(self, app, what):
        """Was it read once what is written there, and is it nothing that sends, deletes or pays?"""
        f = self.entry(app, what); return bool(f and f[0].get("clear") and not f[0]["risky"])

    def check(self, app, what, pic, x, y, good):
        """It was read. Good counts only when what is kept is really what stands there: the model may have found another one that could not be learned."""
        with self.lock:
            f = self.entry(app, what); good = good and bool(f) and self.same(pic, x, y, f[0])
            if f and bool(f[0].get("clear")) != good: f[0]["clear"] = good; self.save()

    def also(self, app, what):
        """The model said yes: from now on it is called that too."""
        with self.lock:
            if not (f := self.entry(app, what)) or f[1]: return
            e, k = f[0], key(what)
            if k in e.get("new", ()): e["new"].remove(k)
            elif len(e["names"]) < 8: e["names"].append(what)
            self.save()

    def find(self, app, what, pic, box):
        """(x, y, sure, risky) or None. sure is False: it looks like it, but somebody has to say yes."""
        f = self.entry(app, what)
        if not f: return None
        e, named = f; again = self.last and self.last[0] == (app, key(what)) and time.monotonic() - self.last[1] < 30  # asked for again at once: perhaps it was the wrong one
        fit = lambda x, y, high=999: [abs(a - b) <= min(high if i % 2 else 999, 8 + 0.06 * min(a, b)) for i, (a, b) in enumerate(zip((x - box[0], y - box[1], box[2] - x, box[3] - y), e["edges"]))]; corner = lambda f: (f[0] or f[2]) and (f[1] or f[3]); bar = lambda f: any(f[i] and e["edges"][i] <= 60 for i in range(4))
        if e.get("near") and (p := self.among(pic, box, e)):  # the more of them there are, the less it has to stand where it stood
            x, y, k, one, only, s = p; f = fit(x, y)
            if one and (k > (2 if s == 1 else 3) and 2 * k >= len(e["near"]) or only and not e.get("alike") and (k > 1 and (corner(f) or bar(f)) or corner(f))): self.last = (app, key(what)), time.monotonic(); self.mingle(e, pic, box, x, y, s); return x, y, not again and named, e["risky"]
        H = self.hits(pic, box, base64.b64decode(e["look"]))
        if not H: return None
        x, y, g = H[0]; was = e["edges"]; f = fit(x, y, 24)  # the same drawing one line further down is another button
        if len(H) > 1 and H[1][2] > g - CLEAR:  # more than one: good only when a single one stands exactly where it was
            same = [h for h in H if h[2] > g - CLEAR and self.there((h[0] - box[0], h[1] - box[1], box[2] - h[0], box[3] - h[1]), was)]
            if len(same) != 1: return None
            return *same[0][:2], False, e["risky"]
        self.last = (app, key(what)), time.monotonic(); sure = corner(f) and not again and named and not e.get("near")  # it had company, and that is not here: somebody has to say yes
        if "near" not in e and sure: self.befriend(e, pic, box, x, y)  # from the time before there were neighbours
        return x, y, sure, e["risky"]

    def befriend(self, e, pic, box, x, y):
        if not self.on(): return
        with self.lock: look = base64.b64decode(e["look"]); e["near"] = self.company(pic, box, x, y, look); e["alike"] = len(self.at(pic, box, look, 1)) > 1; self.save()

    def seen(self, app, what, pic, box, x, y):
        """The model has said yes to this place: it stands elsewhere now, or among others."""
        if f := self.entry(app, what):
            e = f[0]; p = self.among(pic, box, e) if e.get("near") else None
            if p and abs(p[0] - x) < 4 and abs(p[1] - y) < 4: self.mingle(e, pic, box, x, y, p[5])
            elif self.on():
                self.befriend(e, pic, box, x, y)
                with self.lock: e["edges"] = [int(x - box[0]), int(y - box[1]), int(box[2] - x), int(box[3] - y)]; self.save()

    @staticmethod
    def there(now, was): f = [abs(a - b) <= 8 + 0.06 * min(a, b) for a, b in zip(now, was)]; return (f[0] or f[2]) and (f[1] or f[3])

    def learn(self, app, what, pic, box, x, y, risky, pointer=None, asked=False):
        """Right after the model was sure. Not when it would not be known again: nothing drawn there, several alike, or the pointer lies on it. asked: the person wants it learned (survey.py)."""
        if not asked and not self.on(): return False
        if not app or not key(what) or ONE.search(what) or not (box[0] + SIZE <= x < box[2] - SIZE // 2 and box[1] + SIZE // 2 <= y < box[3] - SIZE // 2) and not (box[0] + SIZE // 2 <= x): return False
        if pointer and -24 < pointer[0] - x < 20 and -28 < pointer[1] - y < 20: return False
        h = SIZE // 2
        if not (h <= x < 1920 - h and h <= y < 1080 - h): return False
        t = (C.c_uint8 * (SIZE * SIZE))(); self.L.icon_grey(pic.b, int(x) - h, int(y) - h, SIZE, SIZE, t); look = bytes(t); H = self.hits(pic, box, look, (1,))
        if not H or abs(H[0][0] - x) > 2 or abs(H[0][1] - y) > 2 or len(H) > 1 and H[1][2] > H[0][2] - CLEAR and self.there((H[1][0] - box[0], H[1][1] - box[1], box[2] - H[1][0], box[3] - H[1][1]), (x - box[0], y - box[1], box[2] - x, box[3] - y)): return False
        edges = [int(x - box[0]), int(y - box[1]), int(box[2] - x), int(box[3] - y)]; k = key(what)
        with self.lock:
            f = self.entry(app, what); named = f[0] if f and k in map(key, f[0]["names"]) else None; here = named or next((e for e in self.all.values() if e["app"] == app and self.there(edges, e["edges"]) and self.same(pic, x, y, e)), None)
            if asked and named and not self.there(edges, named["edges"]): return False  # called that already, and found by its use: that counts for more
            new = here or {"app": app, "what": k if (app, k) not in self.all else k + secrets.token_hex(2), "names": [], "id": secrets.token_hex(5), "risky": False}
            if k not in map(key, new["names"]): new["names"] = new["names"][:7] + [what.strip()]; new["new"] = new.get("new", []) + ([k] if asked else [])
            elif not asked and k in new.get("new", ()): new["new"].remove(k)
            new.update(look=base64.b64encode(look).decode(), near=self.company(pic, box, x, y, look, pointer), alike=len(H) > 1 or len(self.at(pic, box, look, 1)) > 1, edges=edges, risky=bool(risky) or bool(here and here["risky"]), clear=False, at=int(time.time())); self.all[app, new["what"]] = new; self.save(); return True

    def same(self, pic, x, y, e): return any(abs(h[0] - x) <= 3 and abs(h[1] - y) <= 3 for h in self.hits(pic, (max(0, x - 24), max(0, y - 24), min(1920, x + 24), min(1080, y + 24)), base64.b64decode(e["look"]), (1,)))

    def forget(self, app, what):
        with self.lock:
            if (f := self.entry(app, what)) and self.all.pop((app, f[0]["what"]), None): self.save()

    # ---- for the page in the settings, where the person looks at them and changes them ----
    def plain(self): return [{k: e[k] for k in ("id", "app", "names", "look", "risky", "at")} for e in sorted(list(self.all.values()), key=lambda e: (e["app"], -e["at"]))]

    def rename(self, id, name):
        """Empty when it is done, else why not. The new name stands first, the old ones still count."""
        name = " ".join(name.split()); k = key(name)
        with self.lock:
            e = next((e for e in self.all.values() if e["id"] == id), None)
            if not e: return "图标已不存在"
            if not k or len(name) > 30: return "名称需为 1 至 30 字"
            if ONE.search(name): return "名称不可包含「第几个」或「这个」"
            if any(o is not e and o["app"] == e["app"] and k in map(key, o["names"]) for o in self.all.values()): return f"{e['app']} 中已有「{name}」"
            e["names"] = [name] + [n for n in e["names"] if key(n) != k][:7]; e["new"] = [n for n in e.get("new", []) if n != k]; self.save(); return ""

    def strike(self, id):
        with self.lock:
            k = next((k for k, e in self.all.items() if e["id"] == id), None)
            if k: self.gone[id] = self.all.pop(k); self.save()
            return bool(k)

    def back(self, id):
        with self.lock:
            e = self.gone.pop(id, None)
            if not e: return False
            if (e["app"], e["what"]) in self.all: e["what"] += secrets.token_hex(2)
            self.all[e["app"], e["what"]] = e; self.save(); return True

    def wipe(self):
        with self.lock: self.all, self.gone, self.last = {}, {}, None; self.save()
