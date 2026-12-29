"""Things without a name, most of all icons, are found by looking at the picture: app/mac/Sight.swift, in the box. The model is asked for nothing but this, without a word more: once about the whole
screen, once about the part around it twice as large, and then in two ways whether the ring is round the right thing. When one of them says no, the screen is looked through again in four parts.
Nothing is clicked without two that say yes. The pictures are in memory only, for as long as the question takes."""
import asyncio, base64, io, re
from model import Trouble, least, said
FIND = "在这张屏幕截图里找到：%s。只输出它的中心点，格式 <point>x y</point>，x、y 都是 0 到 1000 的千分比（左上角 0 0，右下角 1000 1000）。不要输出别的。"
CHECKS = [("这是电脑屏幕的一小块，放大了。红圈圈住的是不是：%s？只答「是」或「不是」。", 320), ("红圈里的是「%s」吗？只答「是」或「不是」。", 640)]
KIND = "红圈里的图标是什么？从这些里选一个，只答这个词：发送、删除、付款、其他。"  # an icon has no name that the box could check for sending or deleting, so the model says what kind it is
W, H = 1920, 1080; ALL = (0, 0, W, H)
bare = lambda s: s.strip("「\"“ \n")


def place(s):
    """The first two numbers in an answer, however they are wrapped up; thousandths become 0…1."""
    m = re.search(r"(\d+(?:\.\d+)?)[^\d.]{1,12}?(\d+(?:\.\d+)?)", s)
    return (float(m[1]) / 1000, float(m[2]) / 1000) if m and float(m[1]) <= 1000 and float(m[2]) <= 1000 else None


def around(p, w, h): return (min(max(0, round(p[0] - w / 2)), W - w), min(max(0, round(p[1] - h / 2)), H - h), w, h)


def cut(image, r, size, ring=None):
    """That part as large as size, with a ring round one place of it."""
    from PIL import Image, ImageDraw
    x, y, w, h = r; i = image.crop((int(x), int(y), int(x + w), int(y + h))).resize(size, Image.BICUBIC); s = size[0] / w
    if ring: a, b = (ring[0] - x) * s, (ring[1] - y) * s; k = 16 * s; ImageDraw.Draw(i).ellipse((a - k, b - k, a + k, b + k), outline=(255, 0, 0), width=max(2, round(2 * s)))
    f = io.BytesIO(); i.save(f, "JPEG", quality=85); return f.getvalue()


async def true(mouth, m, model, key, Q, jpeg, used=lambda u: None):
    """Is it so, what these questions say of a piece of the screen? Asked all at once, and only when every answer is a clear 是. None: nobody could look at it."""
    if mouth.shelf.learned(m, model)["blind"]: return None
    before = least.set(True); p = {"type": "image", "source": {"type": "base64", "media_type": "image/jpeg", "data": base64.b64encode(jpeg).decode()}}

    async def ask(q): a = await mouth.think(m, model, key, "", [{"role": "user", "content": [p, {"type": "text", "text": q + "只答「是」或「不是」。"}]}], []); used(a.use); return bare(said(a.content)).startswith("是")
    try: A = await asyncio.gather(*map(ask, Q)); return None if mouth.shelf.learned(m, model)["blind"] else all(A)
    except Exception: return None
    finally: least.reset(before)


async def sight(mouth, m, model, key, what, jpeg, used=lambda u: None, at=None):
    """Where `what` stands in the picture: x and y, and whether that is sure. why: when there is no answer. at: a place that looks like it (icons.py): one round of questions says whether it is, and only when not the whole screen is looked at."""
    from PIL import Image
    S = mouth.shelf; cannot = f"{m.name} 的 {model} 看不了图，换一个能看图的型号，或者用别的办法"; loop = asyncio.get_running_loop()
    if S.learned(m, model)["blind"]: return {"why": cannot}
    try: image = await loop.run_in_executor(None, lambda: Image.open(io.BytesIO(jpeg)).convert("RGB"))
    except Exception: image = None
    if not image or image.size != (W, H): return {"why": "没拿到画面"}

    async def ask(r, size, t, ring=None, last=True):
        d = jpeg if r == ALL and not ring else await loop.run_in_executor(None, cut, image, r, size, ring); p, w = {"type": "image", "source": {"type": "base64", "media_type": "image/jpeg", "data": base64.b64encode(d).decode()}}, {"type": "text", "text": t}
        a = await mouth.think(m, model, key, "", [{"role": "user", "content": [p, w] if last else [w, p]}], []); used(a.use)
        if S.learned(m, model)["blind"]: raise Trouble(cannot)
        return said(a.content)

    async def look(r, last=True):
        """One try that begins with this part of the screen: (the place, how many of the two checks say yes, may it send, delete or pay). The three are asked at once, to save time. Anything but a clear 其他 counts as risky."""
        q = FIND % what; a = place(await ask(r, (W, H), q, last=last))
        if not a: return None
        n = around((r[0] + a[0] * r[2], r[1] + a[1] * r[3]), 640, 360); b = place(await ask(n, (1280, 720), q))
        if not b: return None
        return await tell((n[0] + b[0] * 640, n[1] + b[1] * 360))

    async def tell(p):
        k, *Y = await asyncio.gather(ask(around(p, 320, 180), (1280, 720), KIND, p), *(ask(around(p, w, w * 9 // 16), (1280, 720), t % what, p) for t, w in CHECKS))
        return [p, sum(bare(y).startswith("是") for y in Y), not bare(k).startswith("其他")]
    found = lambda z, sure: {"x": round(z[0][0]), "y": round(z[0][1]), "sure": sure, "risky": z[2]}
    before = least.set(True)
    try:
        if at and (a := await tell(at))[1] == 2: return found(a, True)
        a = await look(ALL)
        if a and a[1] == 2: return found(a, True)
        G = [a] if a else []
        for b in await asyncio.gather(look(ALL, False), *(look((x, y, 1120, 630)) for x in (0, 800) for y in (0, 450)), return_exceptions=True):
            if not isinstance(b, list): continue
            g = next((g for g in G if abs(g[0][0] - b[0][0]) <= 14 and abs(g[0][1] - b[0][1]) <= 14), None)
            if g: g[1] += b[1]; g[2] = g[2] or b[2]
            else: G.append(b)
        if not G: return {"why": f"看了图，没找到「{what}」"}
        z = max(G, key=lambda g: g[1]); return found(z, z[1] >= 2 and sum(g[1] == z[1] for g in G) == 1)
    except Exception as x: return {"why": str(x) or type(x).__name__}
    finally: least.reset(before)
