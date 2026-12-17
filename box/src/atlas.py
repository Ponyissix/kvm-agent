"""A map of every program, made by nothing but using it: which press leads where. It is the same for all programs, nobody writes anything for a single one. With it
  a press is checked against what came of it the last times: there already means go on at once, something else means stop before the next key goes to the wrong place;
  a name that is not to be seen now is walked to, when it is known behind which button it stands (steps.py, `way`);
  the model is told which names it may write although it cannot see them, and so gives the whole list in one go (brain.py, `hints`).
Kept for each press: the program, what was pressed, by what the screen before was known, what came and what went, how often. No places: windows are pulled wider, lists narrower. No pictures.
Of the text on the screen there are only short fingerprints, made with a number that only this box has; in plain words stands nothing but the name of what was pressed itself."""
import functools, hashlib, json, os, re, secrets, threading, time, unicodedata
KEEP, MOST, WAYS, OUTS = 800, 48, 6, 3  # presses kept, fingerprints for each side, screens for the same button, different results of one press
flat = lambda t: re.sub(r"[\W_]", "", unicodedata.normalize("NFKC", t)).lower()


def worth(k):
    """Is this (flat) text good for knowing a screen again? Not a time, a price, a number of messages, and not what somebody has written."""
    return 2 <= len(k) <= 16 and sum(c.isdigit() for c in k) * 3 < len(k)


def alone(f):
    """The settings and the model read while the steps may be learning."""
    @functools.wraps(f)
    def g(self, *a, **k):
        with self.lock: return f(self, *a, **k)
    return g


class Walk:
    """One press that is under way."""
    def __init__(self, app, act, name, before, e): self.app, self.act, self.name, self.before, self.e = app, act, name, before, e; self.t = time.monotonic(); self.o = None


class Atlas:
    def __init__(self, path=None):
        self.path, self.all, self.gone = path, {}, {}; self.lock = threading.RLock(); self.on = lambda: True; self.tame = lambda name: True; self.dirty = False; self.salt = secrets.token_hex(8); self.known = {}
        self.lines = 0; self.fresh = set()  # lines in the file; presses that are not in it yet as they are now
        try:
            for i, l in enumerate(open(path, encoding="utf8") if path else ()):
                self.lines += 1
                try:
                    e = json.loads(l)
                    if i == 0: self.salt = str(e["salt"]); continue
                    if e["app"] and e["act"] and e["name"] and e["n"] > 0 and isinstance(e["from"], dict) and e["outs"] and all(isinstance(o["new"], dict) and isinstance(o["went"], dict) and o["n"] > 0 and o["took"] >= 0 for o in e["outs"]): self.all[e["id"]] = e  # a later line is the newer one
                except (ValueError, KeyError, TypeError):
                    if i == 0: self.all = {}; self.lines = 0; break  # without its number no fingerprint means anything. A broken map costs some thinking, nothing else
        except (OSError, ValueError): pass

    def save(self):
        """Once at the end of a list of steps, not after every press. Only what is new goes to the disk, behind the rest; now and then, and when something was deleted, the whole file is written anew."""
        with self.lock:
            if not (self.dirty or self.fresh) or not self.path: return
            if not self.dirty and self.lines and self.lines + len(self.fresh) < 2 * len(self.all) + 200:
                with open(self.path, "a", encoding="utf8") as f: f.writelines(json.dumps(self.all[i], ensure_ascii=False, separators=(",", ":")) + "\n" for i in self.fresh if i in self.all)
                self.lines += len(self.fresh); self.fresh = set(); return
            for k in sorted(self.all, key=lambda k: self.all[k]["at"])[:-KEEP]: del self.all[k]
            os.makedirs(os.path.dirname(self.path), mode=0o700, exist_ok=True); t = self.path + ".new"
            with open(os.open(t, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf8") as f: f.writelines(json.dumps(x, ensure_ascii=False, separators=(",", ":")) + "\n" for x in [{"salt": self.salt}, *self.all.values()])
            os.replace(t, self.path); self.lines = len(self.all) + 1; self.dirty = False; self.fresh = set()

    # ---- fingerprints ----
    def mark(self, name, kind=""):
        """Ten signs are enough to tell one from another, and a name that is cut short in a narrow list still has them."""
        k = kind + flat(name)[:10]
        if k not in self.known:
            if len(self.known) > 6000: self.known.clear()
            self.known[k] = hashlib.blake2b(k.encode(), digest_size=5, key=self.salt.encode()).hexdigest()
        return self.known[k]

    def marks(self, names): return frozenset(self.mark(n) for n in names if worth(flat(n)))

    @staticmethod
    def core(d, n): return {k for k, c in d.items() if c >= 0.6 * n} if n > 1 else set(d)  # what was there most of the times, not what somebody wrote that day

    def like(self, e, now):
        """From 0 to 1: is this the screen this press was made on?"""
        c = self.core(e["from"], e["n"]); k = len(c & now)
        return 0 if k < min(3, len(c)) else k / len(c) if c else float(len(now) < 3)

    same = lambda self, e, now: self.like(e, now) >= (0.5 if e["n"] > 1 else 0.3)

    # ---- one press ----
    def entries(self, app, act=None): return [e for e in list(self.all.values()) if e["app"] == app and act in (None, e["act"])]

    def begin(self, app, act, name, before):
        """Just before the button goes down. before: the fingerprints of what is to be read now, None when nobody has read it."""
        E = [(self.like(e, before), e["at"], e) for e in self.entries(app, act) if self.same(e, before)] if before is not None else []; return Walk(app, act, name, before, max(E, key=lambda x: x[:2])[2] if E else None)

    def signs(self, w, o):
        """(what should come, what should go) after this press, as far as it says anything: what was there before already proves nothing."""
        return self.core(o["new"], o["n"]) - w.before, self.core(o["went"], o["n"]) & w.before

    def fits(self, w, o, now, share=None):
        """What came counts. That something went away says little, every other screen lacks it too: only where nothing came (a menu that closes)."""
        A, B = self.signs(w, o); S, hit = (A, len(A & now)) if A else (B, len(B - now)); return bool(S) and hit >= max(min(2, len(S)), (share or (0.5 if o["n"] > 1 else 0.34)) * len(S))

    def tells(self, w): return bool(w.e and any(any(self.signs(w, o)) for o in w.e["outs"]))

    def came(self, w, now, main=False):
        """Is it there, what came of this press before? None: nothing is known that could be looked for. main: what comes of it nearly always, not what came of it once when something had gone wrong."""
        return any(self.fits(w, o, now) for o in ([max(w.e["outs"], key=lambda o: o["n"])] if main else w.e["outs"])) if self.tells(w) else None

    def whole(self, w, now):
        """Not only is the right screen there, but nearly all that belongs to it: no need to wait any longer. Only for a press that was seen before more than once."""
        return any(o["n"] >= 2 and self.fits(w, o, now, 0.8) for o in w.e["outs"]) if self.tells(w) else None

    def tried(self, w): return sum(e["n"] for e in self.entries(w.app, w.act))

    def sure(self, w, kind=None):
        """Known so well that something else means: wrong place. kind: how the screen is read now; read another way everything looks different, then nobody can say."""
        if not w.e: return False
        O = w.e["outs"]; o = max(O, key=lambda o: o["n"]); return kind in (None, o.get("kind")) and o["n"] >= 3 and o["n"] >= 0.8 * sum(x["n"] for x in O) and sum(map(len, self.signs(w, o))) >= 2

    def took(self, w): return max((o["took"] for o in w.e["outs"]), default=0) if w.e else 0

    def learn(self, w, now, kind=None):
        """What is to be read after it. Either once more the same, or another thing this press can lead to."""
        if w.before is None or not self.on(): return
        new, went, t = now - w.before, w.before - now, round(time.monotonic() - w.t, 2)
        with self.lock:
            e = w.e if w.e and w.e["id"] in self.all else None
            if not e:
                for x in sorted(self.entries(w.app, w.act), key=lambda e: e["at"])[:-WAYS + 1]: del self.all[x["id"]]; self.dirty = True
                i = secrets.token_hex(5); e = w.e = self.all[i] = {"id": i, "app": w.app, "act": w.act, "name": "", "from": {}, "n": 0, "outs": [], "at": 0}
            o = next((o for o in sorted(e["outs"], key=lambda o: -o["n"]) if self.fits(w, o, now)), None) if new or went else next((o for o in e["outs"] if not o["new"] and not o["went"]), None)  # nothing to be read came of it (cmd+a): that is worth knowing too
            if o:  # a sign that says nothing this time, because it was so before already, keeps its standing
                for d, good, fresh in ((o["new"], lambda k: k in now, new), (o["went"], lambda k: k not in w.before or k not in now, went)):
                    for k in d: d[k] += good(k)
                    for k in fresh - set(d): d[k] = 1
                o["n"] += 1; o["took"] = round(max(t, o["took"] * 0.7), 2); o["kind"] = kind
            else:
                o = {"new": dict.fromkeys(sorted(new)[:MOST], 1), "went": dict.fromkeys(sorted(went)[:MOST], 1), "n": 1, "took": t, "kind": kind}
                e["outs"] = sorted(e["outs"], key=lambda o: -o["n"])[:OUTS - 1] + [o]
            for k in w.before: e["from"][k] = e["from"].get(k, 0) + 1
            e["n"] += 1; e["at"] = int(time.time()); e["name"] = w.name.strip()[:40]; w.o = o
            if o["n"] > 6:  # what was true a hundred times must not need a hundred times to be forgotten when the program has changed
                for d in (o["new"], o["went"]): d.update({k: round(c * 6 / o["n"], 2) for k, c in d.items()})
                o["n"] = 6
            if e["n"] > 12: e["from"] = {k: round(c * 12 / e["n"], 2) for k, c in e["from"].items()}; e["n"] = 12
            self.thin(e["from"], e["n"]); self.thin(o["new"], o["n"]); self.thin(o["went"], o["n"]); self.fresh.add(e["id"])

    @staticmethod
    def thin(d, n):
        for k in [k for k, c in d.items() if n > 2 and c < 0.34 * n] + sorted(d, key=lambda k: (-d[k], k))[MOST:]: d.pop(k, None)

    def follows(self, w, name, kind=""):
        """What was pressed next: it stands behind this press. Kept apart from what is only to be read there: of a full screen not everything is kept."""
        with self.lock:
            if w and w.o and w.e["id"] in self.all and self.on():
                T = w.o.setdefault("to", {}); k = self.mark(name, kind); T[k] = T.get(k, 0) + 1; self.fresh.add(w.e["id"])
                for k in sorted(T, key=lambda k: -T[k])[MOST:]: del T[k]

    behind = lambda self, o: self.core(o["new"], o["n"]) | set(o.get("to", ()))

    # ---- the way to something that is not to be seen ----
    def doors(self, E, want):
        """{fingerprint: the one press it stands behind}. What was found behind two different ones is left out: 「详情」 behind one person and behind another is not the same thing, and the map cannot know who is meant."""
        pressed, read = {}, {}
        for e in E:
            for o in e["outs"]:
                for k in want & o.get("to", {}).keys(): pressed.setdefault(k, set()).add(e["act"])
                for k in want & o["new"].keys():
                    if o["n"] < 2 or o["new"][k] >= 0.6 * o["n"]: read.setdefault(k, set()).add(e["act"])
        return {k: next(iter(A)) for k in want if len(A := pressed.get(k) or read.get(k) or ()) == 1}

    def way(self, app, want, now, here, may):
        """[(act, name), …]: the presses that lead to where `want` (a fingerprint) can be seen; [] when nobody knows. now: what is to be read at present. here(e): can the button of e be pressed right now?
        may(e): is it harmless to press it without being told to? Three presses at most."""
        E = [e for e in self.entries(app) if e["act"].startswith("click ")]; rest = []
        for _ in range(3):
            a = self.doors(E, {want}).get(want); L = sorted((e for e in E if e["act"] == a and any(want in self.behind(o) for o in e["outs"])), key=lambda e: (-e["n"], -e["at"]))
            if not L or not all(map(may, L)) or any(a == x for x, _ in rest): return []
            rest = [(a, max(L, key=lambda e: e["at"])["name"]), *rest]
            # pressed from here before, or from two different screens with the same result, and then from everywhere: the tabs of a side bar
            if any((self.same(e, now) or len(L) > 1) and here(e) for e in L): return rest
            want = self.mark(a[10:], "see ") if a.startswith("click see ") else self.mark(rest[0][1])
        return []

    # ---- for the model ----
    TOLD = "（地图"

    def tell(self, front, said, shown):
        """For the message of the model, "" when there is nothing: of the program in front what is used, of all others only what the person speaks of."""
        L = []
        for a in dict.fromkeys([front, *(e["app"] for e in list(self.all.values()))]) if self.on() else ():
            G = {}
            for door, name in self.hints(a, said, shown, a != front) if a else (): G.setdefault(door, []).append(name)
            if G: L.append(f"{a}：" + "；".join(f"「{d}」里有 " + "、".join(N) for d, N in G.items()))
        return self.TOLD + "：下面这些现在看不见，也可以直接写 click 名字，程序自己走过去，不用先点别的。「」里是它在哪个按钮后面：不是这次要的那一处，就别用。后面带 | see 的照样带上）\n" + "\n".join(L[:6]) if L else ""

    @alone
    def hints(self, app, said, shown, spoken=False, most=30):
        """[(what it stands behind, name), …]: what the model may write although it cannot see it now: the box knows the way. What the person speaks of first, then what is used most; nothing that was pressed only once and has nothing to do with it.
        spoken: only the first."""
        pairs = lambda t: {t[i:i + 2] for i in range(len(t) - 1)}; t, s, N, R = pairs(flat(said)), flat(shown), {}, []; last = lambda E: max(E, key=lambda e: e["at"])["name"]
        for e in self.entries(app):
            if e["act"].startswith("click "): N.setdefault(e["act"], []).append(e)
        for a, E in N.items():
            name, n, see = last(E), sum(e["n"] for e in E), a.startswith("click see "); k = flat(name); p = pairs(k); near = len(p & t) / len(p) if p else 0
            if len(k) > 1 and k not in s and (n > 1 and not spoken or near >= 0.5) and self.tame(name): R.append((near >= 0.5, n, name + (" | see" if see else ""), self.mark(a[10:], "see ") if see else self.mark(name)))
        D = self.doors([e for E in N.values() for e in E], {r[3] for r in R}) if R else {}
        return [(d, r[2]) for r in sorted(R, key=lambda r: (not r[0], -r[1], r[2])) if r[3] in D and self.tame(d := last(N[D[r[3]]]))][:most]

    # ---- for the page in the settings ----
    @alone
    def plain(self):
        """One line for every button, the programs that were used last first."""
        G = {}
        for e in self.all.values(): G.setdefault((e["app"], e["act"]), []).append(e)
        G = {k: E for k, E in G.items() if any(o["new"] or o["went"] or o.get("to") for e in E for o in e["outs"])}  # of the others it only knows that they change nothing
        last = {}
        for (a, _), E in G.items(): last[a] = max([last.get(a, 0), *(e["at"] for e in E)])
        return [{"id": E[0]["id"], "app": a, "act": act.split(" ")[0], "name": max(E, key=lambda e: e["at"])["name"], "n": sum(e["n"] for e in E), "at": max(e["at"] for e in E)} for (a, act), E in sorted(G.items(), key=lambda g: (-last[g[0][0]], g[0][0], -sum(e["n"] for e in g[1])))]

    @property
    def size(self): return len(self.plain())

    def strike(self, id):
        """The button with all that is known about it."""
        with self.lock:
            e = self.all.get(id)
            if not e: return False
            E = self.entries(e["app"], e["act"]); self.gone[id] = E; self.dirty = True
            for x in E: del self.all[x["id"]]
            self.save(); return True

    def back(self, id):
        with self.lock:
            E = self.gone.pop(id, None)
            if not E: return False
            self.all.update({e["id"]: e for e in E}); self.dirty = True; self.save(); return True

    def wipe(self):
        with self.lock: self.all, self.gone, self.known = {}, {}, {}; self.salt = secrets.token_hex(8); self.dirty = True; self.save()
