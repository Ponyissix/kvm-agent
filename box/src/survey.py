"""「认一下这个软件」: once, because the person clicked it, all icons of the window in front are learned from one picture (icons.py). Nothing is clicked, no page is changed, no program is opened.
The window is looked through in parts, each twice as large; the model lists what is there without words. What it lists is only believed when, with a ring round it, it says twice that this is it: the
same questions as for a single thing (sight.py). Every name is asked about by itself; and still the first time it is used the model has to say yes once more (icons.py, entry). The picture is in memory only."""
import asyncio, base64, io, re
from icons import core, key
from model import Trouble, least, said
from sight import CHECKS, FIND, KIND, H, W, around, bare, cut, place
MOST, ATONCE = 40, 6
LIST = """这是软件窗口的一块，放大了。列出里面没有文字的图标按钮：工具栏、侧边栏、输入框旁边、窗口角上那些，固定在界面上的。
不要：头像、照片、封面、文件、聊天和列表里的内容、带文字的按钮、每一行都重复出现的图标、窗口的关闭最小化最大化按钮。几个挨着的图标分开写，不要合成一个。
每个一行，格式：<point>x y</point> 样子 | 用途
x、y 是中心点，0 到 1000 的千分比。样子用 2 到 8 个字写它画的是什么，比如：齿轮。用途用 2 到 8 个字，比如：设置；拿不准就不写。一个都没有就只答：无"""


def parts(b, w=720, h=405, over=40):
    """The window in parts that overlap a little, so that nothing is cut in two everywhere."""
    def along(a, z, n, top):
        if z - a <= n: return [min(max(0, a - (n - (z - a)) // 2), top - n)]
        k = -(-(z - a - over) // (n - over)); return [round(a + i * (z - a - n) / (k - 1)) for i in range(k)]
    x0, y0, x1, y1 = (int(v) for v in b); return [(x, y, w, h) for y in along(max(0, y0), min(H, y1), h, H) for x in along(max(0, x0), min(W, x1), w, W)]


def listed(s):
    """[(x, y, [names])], places from 0 to 1."""
    o = []
    for l in s.splitlines():
        p = place(l)
        if not p: continue
        m = re.search(r"\d[\d.]*[^\d.]{1,12}?\d[\d.]*\s*(?:</point>|[)）\]】:：,，、-])*", l); N = []
        for t in re.split(r"[|｜]", l[m.end():]):
            t = re.sub(r"(图标|圖標|按钮|按鈕)$", "", re.sub(r"^(样子|用途)\s*[:：]\s*", "", t.strip(" 「」\"“”*·.。")))
            if 1 <= len(t) <= 12 and key(t) and not re.search(r"[<>]|不确定|拿不准|未知|无$", t) and key(t) not in map(key, N): N.append(t)
        if N: o.append((*p, N[:2]))
    return o


async def survey(mouth, m, model, k, jpeg, box, used=lambda u: None, news=lambda done, all: None):
    """[{x, y, names, risky}] of what stands in the window."""
    from PIL import Image
    S = mouth.shelf; loop = asyncio.get_running_loop(); gate = asyncio.Semaphore(ATONCE); cannot = f"{m.name} 的 {model} 看不了图，换一个能看图的型号"
    if S.learned(m, model)["blind"]: raise Trouble(cannot)
    image = await loop.run_in_executor(None, lambda: Image.open(io.BytesIO(jpeg)).convert("RGB"))

    async def ask(r, size, t, ring=None):
        async with gate:
            d = await loop.run_in_executor(None, cut, image, r, size, ring)
            a = await mouth.think(m, model, k, "", [{"role": "user", "content": [{"type": "image", "source": {"type": "base64", "media_type": "image/jpeg", "data": base64.b64encode(d).decode()}}, {"type": "text", "text": t}]}], []); used(a.use)
            if S.learned(m, model)["blind"]: raise Trouble(cannot)
            return said(a.content)
    near = lambda a, b: abs(a[0] - b[0]) <= 14 and abs(a[1] - b[1]) <= 14; inside = lambda p: box[0] <= p[0] <= box[2] and box[1] <= p[1] <= box[3]
    yes = lambda p, n, w, t: ask(around(p, w, w * 9 // 16), (1280, 720), t % n, p)

    async def sure(p, N):
        """The exact place, the names that are right, and whether it sends, deletes or pays. None: not what was said."""
        n = around(p, 640, 360); a = place(await ask(n, (1280, 720), FIND % (N[0] + "图标" + (f"（{N[1]}）" if len(N) > 1 else ""))))
        if not a: return None
        q = (n[0] + a[0] * 640, n[1] + a[1] * 360)
        if not inside(q) or abs(q[0] - p[0]) > 90 or abs(q[1] - p[1]) > 90: return None
        (t1, w1), (t2, w2) = CHECKS; kind, one, two, *more = await asyncio.gather(ask(around(q, 320, 180), (1280, 720), KIND, q), yes(q, N[0] + "图标", w1, t1), yes(q, N[0] + "图标", w2, t2), *(yes(q, f"{n}图标", w, t) for n in N[1:] for t, w in CHECKS))
        ok = [N[0]] if all(bare(x).startswith("是") for x in (one, two)) else []; ok += [n for i, n in enumerate(N[1:]) if all(bare(x).startswith("是") for x in more[2 * i:2 * i + 2])]
        return {"x": round(q[0]), "y": round(q[1]), "names": ok, "risky": not bare(kind).startswith("其他")} if ok else None
    before = least.set(True); T = []
    async def all_of(C):
        """One that goes wrong leaves the others alone; when it is stopped, all are."""
        T[:] = [asyncio.ensure_future(c) for c in C]; return await asyncio.gather(*T, return_exceptions=True)
    try:
        P = parts(box); A = await all_of(ask(r, (1280, 720), LIST) for r in P); bad = [a for a in A if isinstance(a, BaseException)]
        if len(bad) == len(A): raise bad[0]
        G = []
        for r, a in zip(P, A):
            if isinstance(a, BaseException): continue
            for x, y, N in listed(a):
                p = (r[0] + x * r[2], r[1] + y * r[3])
                if inside(p) and not any(near(p, g[0]) for g in G): G.append((p, N))
        G = G[:MOST]; done = 0; news(0, len(G))
        async def one(g):
            nonlocal done
            try: return await sure(*g)
            finally: done += 1; news(done, len(G))
        R = await all_of(one(g) for g in G); bad = [r for r in R if isinstance(r, BaseException)]
        if bad and len(bad) == len(R): raise bad[0]
        O = []
        for r in R:
            if not isinstance(r, dict): continue
            o = next((o for o in O if near((o["x"], o["y"]), (r["x"], r["y"]))), None)
            if o: o["names"] += [n for n in r["names"] if key(n) not in map(key, o["names"])]; o["risky"] = o["risky"] or r["risky"]
            else: O.append(r)
        count = {}
        for o in O:
            for n in o["names"]: count[core(n)] = count.get(core(n), 0) + 1
        for o in O: o["names"] = [n for n in o["names"] if count[core(n)] == 1]  # two that are called the same: the name does not say which
        return [o for o in O if o["names"]]
    finally:
        for t in T: t.cancel()
        least.reset(before)
