"""Which model does the thinking, and how to talk to it. The same three ways as in app/mac/Model.swift:
  messages    Anthropic's Messages
  chat        OpenAI's Chat Completions, which nearly everybody else copies, the programs that run a model on one's own computer too
  responses   OpenAI's Responses: their newest models use tools only there
The conversation is kept in Anthropic's form. The other two are translated on the way out and on the way back, here and nowhere else."""
import asyncio, contextvars, json, re, secrets, time, urllib.parse
import aiohttp
from safe import write

TAIL = {"messages": "/messages", "chat": "/chat/completions", "responses": "/responses"}; NAMES = {"messages": "Anthropic", "chat": "OpenAI Chat", "responses": "OpenAI Responses"}
least = contextvars.ContextVar("least", default=False)  # looking for a place in a picture goes with as little thinking as there can be


class Trouble(Exception):
    """With words for the person."""
    def __init__(self, why, code=0): super().__init__(why); self.code = code


class Refused(Exception):
    def __init__(self, code, why): super().__init__(why); self.code, self.why = code, why


class Broken(Exception): """The line, not the model: worth a second try."""


def dump(o): return json.dumps(o, ensure_ascii=False, sort_keys=True, separators=(",", ":"))  # always in the same order: to a maker's cache another order is another beginning, read anew at the full price


def near(h): return bool(h) and ("." not in h or h.endswith(".local") or bool(re.match(r"(127|10|192\.168|172\.(1[6-9]|2\d|3[01]))\.[\d.]+$", h)))


def tidy(s):
    """Whatever somebody pastes becomes the beginning of the API and, where it can be seen, the way to talk."""
    t, way = re.split(r"[?#]", (s or "").strip())[0], None
    if not t: return "", None
    if "://" not in t: h = "" if t.startswith("[") else re.split(r"[:/]", t)[0]; t = ("http://" if not h or near(h.lower()) else "https://") + t
    t = t.rstrip("/")
    for w, x in TAIL.items():
        if t.lower().endswith(x): t = t[:-len(x)]; way = w
    u = urllib.parse.urlsplit(t); h, p = (u.hostname or "").lower(), u.path
    if not way: way = "messages" if h.endswith("anthropic.com") or "anthropic" in p.lower() else "responses" if h == "api.openai.com" else None
    if not p or way == "messages" and not re.search(r"/v\d+[a-z]*$", p): t += "/v1"
    return t, way


class Maker:
    """Where a model lives. url is where the API begins (…/v1)."""
    def __init__(self, id, name="", url="", way="chat", models=(), extra=None, own=False): self.id, self.name, self.url, self.way, self.models, self.extra, self.own = id, name, url, way if way in TAIL else "chat", list(models), extra or {}, own
    @property
    def host(self): return (urllib.parse.urlsplit(self.url).hostname or "").lower()
    @property
    def near(self): return near(self.host)
    @property
    def keyless(self): return self.own or self.near
    def at(self, *l): return any(self.host.endswith(x) for x in l)
    def plain(self): return {"id": self.id, "name": self.name, "url": self.url, "way": self.way, "model": self.models[0] if self.models else "", **({"extra": self.extra} if self.extra else {})}


KNOWN = [Maker("claude", "Claude", "https://api.anthropic.com/v1", "messages", ["claude-sonnet-5-5", "claude-opus-5-5", "claude-haiku-5-5"]),
         Maker("openai", "OpenAI", "https://api.openai.com/v1", "responses", ["gpt-6.3-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6-luna"]),
         Maker("gemini", "Gemini", "https://generativelanguage.googleapis.com/v1beta/openai"),
         Maker("deepseek", "DeepSeek", "https://api.deepseek.com/anthropic/v1", "messages", ["deepseek-flash", "deepseek-v4-pro"]),
         Maker("qwen", "千问（百炼）", "https://dashscope.aliyuncs.com/compatible-mode/v1", "chat", ["qwen4-max"]),
         Maker("kimi", "Kimi", "https://api.moonshot.cn/v1"), Maker("glm", "智谱 GLM", "https://open.bigmodel.cn/api/paas/v4"), Maker("ark", "豆包（火山方舟）", "https://ark.cn-beijing.volces.com/api/v3"),
         Maker("openrouter", "OpenRouter", "https://openrouter.ai/api/v1"), Maker("ollama", "Ollama（这台电脑）", "http://localhost:11434/v1"), Maker("lmstudio", "LM Studio（这台电脑）", "http://localhost:1234/v1")]


class Shelf:
    """What was chosen, the models people add themselves, and what each model turned out not to take. No key in here."""
    def __init__(self, path):
        self.path = path
        try: self.j = json.load(open(path, encoding="utf8"))
        except (OSError, ValueError): self.j = {}
        for k, v in (("maker", "claude"), ("model", "claude-sonnet-5-5"), ("last", {}), ("own", []), ("learned", {}), ("depth", {})): self.j.setdefault(k, v)

    def save(self): write(self.path, json.dumps(self.j, ensure_ascii=False, indent=1))

    @property
    def own(self): return [Maker(o["id"], o.get("name", ""), o["url"], o.get("way", "chat"), [o["model"]] if o.get("model") else [], o.get("extra"), True) for o in self.j["own"] if o.get("url") and o.get("id")]

    @property
    def maker(self): return next((m for m in KNOWN + self.own if m.id == self.j["maker"]), KNOWN[0])

    @property
    def model(self): return self.j["model"]

    def use(self, id, model, own=None, depth=None):
        if own is not None: self.j["own"] = [{k: o[k] for k in ("id", "name", "url", "way", "model", "extra") if k in o} for o in own if isinstance(o, dict) and o.get("url") and o.get("id")]
        self.j["maker"], self.j["model"] = str(id), str(model); self.j["last"][str(id)] = str(model)
        if depth is not None and depth != self.depth(self.maker, str(model)): self.j["depth"][f"{id} {model}"] = max(0, min(2, int(depth))); self.learned(self.maker, str(model))["calm"] = 0
        self.j["chosen"] = True; self.save()

    @property
    def chosen(self): return bool(self.j.get("chosen"))  # by somebody, not just what it begins with

    def clear(self): self.j = {"maker": "claude", "model": "claude-sonnet-5-5", "last": {}, "own": [], "learned": {}, "depth": {}}; self.save()

    def learned(self, m, model):
        """calm: which way of asking for little thinking it knows. blind: no pictures. bare: nothing but what is needed. still: not bit by bit."""
        return self.j["learned"].setdefault(f"{m.url} {model}", {"calm": 0, "blind": False, "bare": False, "still": False})

    def depth(self, m, model): return 0 if least.get() else max(0, min(2, self.j["depth"].get(f"{m.id} {model}", 0)))

    def calms(self, m, model):
        """Ways to ask for that much thinking, the best one first. As little as there can be is what the owner wants unless somebody says otherwise: quick."""
        off, on = {"thinking": {"type": "disabled"}}, {"thinking": {"type": "enabled"}}; d = self.depth(m, model); e = "low" if d == 1 else "high"
        if d:
            if m.way == "messages": return [{"output_config": {"effort": "medium" if d == 1 else "high"}}, {}] if m.at("anthropic.com") else [{**on, "output_config": {"effort": e}}, on, {}]
            if m.way == "responses" or m.at("openrouter.ai"): return [{"reasoning": {"effort": e}}, {}]
            if m.at("aliyuncs.com"):  # the older Qwens take an effort without a word and think on for a minute; a limit they all keep to
                much, most = {"enable_thinking": True, "reasoning_effort": e}, {"enable_thinking": True, "thinking_budget": 1024 if d == 1 else 16384}; return ([most, much] if model.startswith("qwen") else [much, most]) + [{"enable_thinking": True}, {}]
            return ([{**on, "reasoning_effort": e}, on] if m.at("bigmodel.cn", "z.ai", "volces.com", "deepseek.com") else [{"reasoning_effort": e}, on] if m.at("moonshot.cn", "moonshot.ai") else [{"reasoning_effort": e}]) + [{}]
        if m.way == "messages": return [{"output_config": {"effort": "low"}}, {}] if m.at("anthropic.com") else [off, {"output_config": {"effort": "low"}}, {}]  # Claude's thinking cannot be switched off
        if m.way == "responses": return [{"reasoning": {"effort": "none"}}, {"reasoning": {"effort": "low"}}, {}]
        if m.at("openrouter.ai"): return [{"reasoning": {"enabled": False}}, {"reasoning": {"effort": "low"}}, {}]
        return [{"enable_thinking": False} if m.at("aliyuncs.com") else off if m.at("moonshot.cn", "moonshot.ai", "bigmodel.cn", "z.ai", "volces.com", "deepseek.com") else {"reasoning_effort": "none"}, {"reasoning_effort": "low"}, {}]

    def after(self, l, why, m, model, pictures):
        """What to leave out after the server said no; None when nothing is left that could help."""
        has = lambda p: re.search(p, why, re.I); l = dict(l)
        if has(r"context.{0,20}(length|window|size)|too long|too many tokens|maximum.{0,30}tokens") or has("inappropriate content"): return None  # the second is Bailian's check of what is said: asking for more thinking would not help, and would stay
        if pictures and not l["blind"] and has("image|vision|visual|modal|图片|图像|视觉"): l["blind"] = True
        elif not l["still"] and has("stream") and not has("stream_options"): l["still"] = True
        elif l["calm"] < len(self.calms(m, model)) - 1: l["calm"] += 1
        elif not l["bare"]: l["bare"] = True
        elif pictures and not l["blind"]: l["blind"] = True
        else: return None
        return l


# ---- the way out ----
def said(c): return c if isinstance(c, str) else "\n".join(b["text"] for b in c or [] if isinstance(b, dict) and isinstance(b.get("text"), str))


def shots(c): return [f"data:{b['source'].get('media_type', 'image/jpeg')};base64,{b['source']['data']}" for b in (c if isinstance(c, list) else []) if isinstance(b, dict) and isinstance(b.get("source"), dict) and b["source"].get("data")]


def slim(x):
    """Some servers stumble over what others ask for in the description of a tool."""
    return {k: slim(v) for k, v in x.items() if k != "default" or isinstance(v, dict)} if isinstance(x, dict) else [slim(v) for v in x] if isinstance(x, list) else x


UNSEEN, LAST = "（有一张截图，但这个型号看不了图）", "（上一步的截图）"


def body(shelf, m, model, l, rules, msgs, tools):
    q = {"model": model, "stream": not l["still"]}; w = shelf.calms(m, model); q.update(w[min(l["calm"], len(w) - 1)])

    def turn(c):
        """A turn of the person: first what the tools gave back, then the words, pictures last. Only Anthropic allows pictures inside a tool's answer."""
        r, t, p = [], [], []
        for b in c:
            if b.get("type") == "tool_result": s = shots(b.get("content")); p += s; r.append((b.get("tool_use_id", ""), said(b.get("content")) + ("\n" + UNSEEN if l["blind"] and s else "")))
            elif isinstance(b.get("text"), str): t.append(b["text"])
            else: p += shots([b])
        if l["blind"]: p = []
        return r, "\n".join(t + ([LAST] if p and r else [])), p
    if m.way == "messages":
        q["max_tokens"] = 32000 if shelf.depth(m, model) else 8000; q["messages"] = msgs if not l["blind"] else [{**x, "content": [{"type": "text", "text": UNSEEN} if b.get("type") == "image" else {**b, "content": said(b["content"]) + "\n" + UNSEEN} if shots(b.get("content")) else b for b in x["content"]]} for x in msgs]
        if rules: q["system"] = rules
        if m.at("anthropic.com"):
            q["tools"] = [{"eager_input_streaming": True, **t} for t in tools]; q["cache_control"] = {"type": "ephemeral"}
            if "haiku" not in model: q["fallbacks"] = "default"  # when the safety check declines, another Claude answers
        else: q["tools"] = tools
    elif m.way == "chat":
        o = [{"role": "system", "content": rules}] if rules else []
        for x in msgs:
            c = x["content"]
            if x["role"] == "assistant":
                a = {} if l["bare"] else dict(next((b["fields"] for b in c if b.get("type") == "also" and "fields" in b), {})); t = "".join(b["text"] for b in c if b.get("type") == "text")
                calls = [{**(u.get("also") or {}), "id": u["id"], "type": "function", "function": {"name": u["name"], "arguments": dump(u.get("input") or {})}} for u in c if u.get("type") == "tool_use"]
                if not t and not calls: continue
                a.update(role="assistant", content=t or None, **({"tool_calls": calls} if calls else {})); o.append(a)
            else:
                r, t, p = turn(c); o += [{"role": "tool", "tool_call_id": i, "content": s} for i, s in r]
                if t or p: o.append({"role": "user", "content": t if not p else ([{"type": "text", "text": t}] if t else []) + [{"type": "image_url", "image_url": {"url": s}} for s in p]})
        q["messages"] = o; q["tools"] = [{"type": "function", "function": {"name": t["name"], "description": t.get("description", ""), "parameters": slim(t.get("input_schema") or {})}} for t in tools]
        if not l["bare"] and not l["still"]: q["stream_options"] = {"include_usage": True}
        if not l["bare"] and m.at("aliyuncs.com") and model.startswith("qwen4"): q["prompt_cache_options"] = {"mode": "implicit"}  # kept for sure, up to the last message; what it finds by itself is a matter of luck
    else:
        o = []
        for x in msgs:
            if x["role"] == "assistant": o += [b["item"] for b in x["content"] if "item" in b]; continue  # word for word as they came, the locked thoughts too
            r, t, p = turn(x["content"]); o += [{"type": "function_call_output", "call_id": i, "output": s} for i, s in r]
            if t or p: o.append({"role": "user", "content": ([{"type": "input_text", "text": t}] if t else []) + [{"type": "input_image", "image_url": s} for s in p]})
        if rules: q["instructions"] = rules
        q.update(input=o, store=False, tools=[{"type": "function", "name": t["name"], "description": t.get("description", ""), "parameters": slim(t.get("input_schema") or {}), "strict": False} for t in tools])
    if not tools: q.pop("tools")  # some do not take an empty list
    q.update(m.extra); return q


# ---- the way back ----
def lines(v):
    """Some models send the steps as a list, or as a list written down as text. One step a line from here on, so that nobody overlooks a "| ok" in it."""
    if isinstance(v, list): return "\n".join(map(lines, v))
    if isinstance(v, str):
        if v.strip().startswith("["):
            try:
                if isinstance(l := json.loads(v), list): return lines(l)
            except ValueError: pass
        return v
    return "" if v is None else str(v)


def listed(s): return [t for l in s.split("\n") if (t := l.strip()) and not t.startswith("#")]


class Peel:
    """Takes the steps out of a `do` while its JSON is still being written: every line is handed on as soon as it ends. Only the plain form, one text with a step a line;
    a list, or a list written down as text, waits for the end."""
    def __init__(self): self.at = "start"; self.key = self.line = ""; self.bare = True; self.esc = False

    def end(self):
        try: p = json.loads('"' + self.line + '"')
        except ValueError: self.at = "off"; return []  # not readable: whatever comes after it must not be done without it
        self.line = ""; l = listed(p)
        if self.bare and l and l[0].startswith("["): self.at = "off"; return []
        self.bare = self.bare and not l; return l

    def take(self, s):
        out = []
        for c in s:
            a, blank = self.at, c in " \n\r\t"
            if a == "off": return out
            if a == "start": self.at = "key" if c == "{" else a if blank else "off"
            elif a == "key":
                if c == '"': self.at = "quoted"; self.key = ""
                elif not blank and c != ",": self.at = "off"
            elif a == "quoted":
                if self.esc: self.esc = False; self.key += c
                elif c == "\\": self.esc = True; self.key += c
                elif c == '"': self.at = "colon"
                else: self.key += c
            elif a == "colon": self.at = "value" if c == ":" else a if blank else "off"
            elif a == "value":
                if blank: continue
                if self.key == "steps": self.at = "steps" if c == '"' else "off"
                elif c == '"': self.at = "skip"; self.line = "x"
                elif c in "{[": self.at = "off"
                else: self.at = "skip"; self.line = ""
            elif a == "skip":  # another field: a text up to its quote (line is not empty), anything else up to the comma
                if not self.line: self.at = "key" if c == "," else "off" if c == "}" else a
                elif self.esc: self.esc = False
                elif c == "\\": self.esc = True
                elif c == '"': self.line = ""
            elif self.esc:
                self.esc = False
                if c == "n": self.line = self.line[:-1]; out += self.end()
                else: self.line += c
            elif c == "\\": self.esc = True; self.line += c
            elif c == '"': out += self.end(); self.at = "off"
            else: self.line += c
        return out


class Use:
    """Tokens of one answer: read anew, read from the maker's cache, put into that cache, written."""
    def __init__(self): self.fresh = self.hit = self.put = self.out = 0
    @property
    def read(self): return self.fresh + self.hit + self.put

    def take(self, u, way):
        if not isinstance(u, dict): return
        n = lambda k, d=u: d.get(k) if isinstance(d, dict) and isinstance(d.get(k), int) else 0
        if way == "messages":
            for a, k in (("fresh", "input_tokens"), ("hit", "cache_read_input_tokens"), ("put", "cache_creation_input_tokens"), ("out", "output_tokens")): setattr(self, a, max(getattr(self, a), n(k)))
            return
        whole = max(n("prompt_tokens"), n("input_tokens")); more = u.get("prompt_tokens_details") or u.get("input_tokens_details")  # here what came from the cache is part of the whole
        if whole: self.hit = min(whole, max(n("cached_tokens", more), n("prompt_cache_hit_tokens"))); self.put = min(whole - self.hit, max(self.put, n("cache_creation_input_tokens", more))); self.fresh = whole - self.hit - self.put
        self.out = max(self.out, n("completion_tokens"), n("output_tokens"))


def parsed(p):
    if not p: return {}
    try: j = json.loads(p)
    except ValueError: j = None
    return j if isinstance(j, dict) else {"unreadable": p}


class Answer:
    """Puts an answer together from what comes in bit by bit. content is in Anthropic's form; what the others need to get back unchanged travels with it ("also", "item").
    Bits: ("words", more), ("end", the whole piece of text), ("step", one line of a `do`)."""
    def __init__(self, way): self.way = way; self.content = []; self.stop = ""; self.ended = False; self.use = Use(); self.first = 0; self.B = {}; self.part = {}; self.raw = ""; self.shown = 0; self.told = False; self.also = {}; self.peel = Peel(); self.lead = None

    def lines(self, i, d):
        """Only of the first thing it wants done: what comes after that waits for what came of it."""
        if self.lead is None: self.lead = i
        return [("step", l) for l in self.peel.take(d)] if self.lead == i and self.B.get(i, {}).get("name") == "do" else []

    @staticmethod
    def clean(s):
        """Models on one's own computer often think aloud, between <think> and </think>, before they answer."""
        t = s.lstrip()
        if not t or "<think>".startswith(t): return ""
        return s if not t.startswith("<think>") else t.split("</think>", 1)[1].lstrip() if "</think>" in t else ""

    def tell(self):
        if self.told or self.way != "chat" or not (t := self.clean(self.raw)): return []
        self.told = True; return [("end", t)]

    def take(self, e):
        if x := e.get("error"): raise Trouble(x.get("message") or "未知错误" if isinstance(x, dict) else str(x), -1)
        return getattr(self, "_" + self.way)(e)

    def _messages(self, e):
        i, k = e.get("index", 0), e.get("type"); B = self.B
        if k == "message_start": self.use.take((e.get("message") or {}).get("usage"), self.way)
        elif k == "content_block_start": B[i] = dict(e.get("content_block") or {})
        elif k == "content_block_delta":
            d = e.get("delta") or {}; t = d.get("type"); b = B.setdefault(i, {"type": "text", "text": ""})
            if t == "text_delta": b["text"] = b.get("text", "") + d["text"]; return [("words", d["text"])]
            if t == "input_json_delta": self.part[i] = self.part.get(i, "") + d["partial_json"]; return self.lines(i, d["partial_json"])
            for k in ("thinking", "signature"):
                if t == k + "_delta": b[k] = b.get(k, "") + d[k]
        elif k == "content_block_stop":
            b = B.get(i, {})
            if b.get("type") == "tool_use" and i in self.part: b["input"] = parsed(self.part[i])
            if b.get("type") == "text": return [("end", b.get("text", ""))]
        elif k == "message_delta": self.use.take(e.get("usage"), self.way); self.stop = (e.get("delta") or {}).get("stop_reason") or self.stop
        elif k == "message_stop": self.ended = True
        elif isinstance(e.get("content"), list): self.use.take(e.get("usage"), self.way); self.content = e["content"]; self.stop = e.get("stop_reason") or ""; self.ended = True; return [x for b in self.content if b.get("type") == "text" for x in (("words", b["text"]), ("end", b["text"]))]  # all at once
        return []

    def _chat(self, e):
        self.use.take(e.get("usage"), self.way); c = (e.get("choices") or [None])[0]; out = []
        if not c: return out
        d = c.get("delta") or c.get("message") or {}; t = d.get("content"); t = said(t) if isinstance(t, list) else t or d.get("refusal")
        if t:
            self.raw += t; v = self.clean(self.raw)
            if len(v) > self.shown: out.append(("words", v[self.shown:])); self.shown = len(v)
        for k, v in d.items():  # its thoughts under whatever name: some want them back
            if k in ("role", "content", "tool_calls", "function_call", "refusal", "annotations", "audio") or v is None or v == "": continue
            self.also[k] = self.also.get(k, type(v)()) + v if isinstance(v, (str, list)) and isinstance(self.also.get(k, v), type(v)) else v
        for t in d.get("tool_calls") or []:
            f = t.get("function") or {}; id, name, order = t.get("id") or "", f.get("name") or "", list(self.B)
            i = t.get("index"); i = i if i is not None else next((k for k in order if id and self.B[k]["id"] == id), len(order) if name else order[-1] if order else 0)  # some do not number them
            if i not in self.B: out += self.tell(); self.B[i] = {"type": "tool_use", "id": id or "call_" + secrets.token_hex(4), "name": name}
            elif name and not self.B[i]["name"]: self.B[i]["name"] = name
            a = f.get("arguments")
            if isinstance(a, str): self.part[i] = self.part.get(i, "") + a; out += self.lines(i, a)
            elif isinstance(a, dict): self.part[i] = dump(a)
            if more := {k: v for k, v in t.items() if k not in ("index", "id", "type", "function") and v is not None}: self.B[i]["also"] = {**self.B[i].get("also", {}), **more}  # Gemini signs its calls
        if s := c.get("finish_reason"): self.stop = {"length": "max_tokens", "content_filter": "refusal"}.get(s, s); self.ended = True; out += self.tell()
        return out

    def _responses(self, e):
        r = e.get("response") or (e if e.get("object") == "response" else {}); self.use.take(r.get("usage"), self.way); k = e.get("type") or "response." + str(r.get("status", "")); i = e.get("output_index", 0)
        if k in ("response.output_text.delta", "response.refusal.delta"): return [("words", e.get("delta", ""))]
        if k == "response.output_item.added" and (e.get("item") or {}).get("type") == "function_call": self.B[i] = e["item"]
        elif k == "response.function_call_arguments.delta": return self.lines(i, e.get("delta", ""))
        elif k == "response.output_item.done" and e.get("item"): return self.item(e["item"])
        elif k in ("response.completed", "response.incomplete"):
            self.ended = True
            if k.endswith("incomplete"): self.stop = "refusal" if (r.get("incomplete_details") or {}).get("reason") == "content_filter" else "max_tokens"
            if not self.content: return [y for x in r.get("output") or [] for b in self.item(x) for y in ([("words", b[1]), b] if b[0] == "end" and "type" not in e else [b])]
        elif k == "response.failed": raise Trouble((r.get("error") or {}).get("message") or "未知错误", -1)
        elif k == "error": raise Trouble(e.get("message") or "未知错误", -1)
        return []

    def item(self, x):
        if x.get("type") == "message": t = "".join(c.get("text") or c.get("refusal") or "" for c in x.get("content") or []); self.content.append({"type": "text", "text": t, "item": x}); return [("end", t)] if t else []
        self.content.append({"type": "tool_use", "id": x.get("call_id", ""), "name": x.get("name", ""), "input": parsed(x.get("arguments") or ""), "item": x} if x.get("type") == "function_call" else {"type": "also", "item": x}); return []

    def close(self):
        """Everything is there."""
        out = []
        if self.way == "messages" and not self.content: self.content = [b for b in self.B.values() if not (b.get("type") == "text" and not b.get("text"))]
        if self.way == "chat":
            out = self.tell(); t = self.clean(self.raw); rest = ([{"type": "text", "text": t}] if t else []) + [{**b, "input": parsed(self.part.get(i, ""))} for i, b in self.B.items()]; self.content = ([{"type": "also", "fields": self.also}] if self.also else []) + rest if rest else []
        return out


# ---- one thought ----
def reason(d):
    try: o = json.loads(d)
    except ValueError: t = d[:300].decode("utf8", "replace"); return "" if "<" in t else t
    if isinstance(o, list): o = o[0] if o else {}
    x = o.get("error") or o.get("detail") or o.get("message") or ""; t = x.get("message", "") if isinstance(x, dict) else x if isinstance(x, str) else ""; raw = ((x.get("metadata") or {}).get("raw") or "") if isinstance(x, dict) else ""; return (str(t or o.get("message") or "") + (" " + str(raw)[:200] if raw else ""))[:400]


class Mouth:
    """Asks the models."""
    def __init__(self, shelf, net): self.shelf, self.net = shelf, net

    async def think(self, m, model, key, rules, msgs, tools, bit=lambda b: None):
        """Sends the conversation, hands the words on as they come and gives back the whole answer. What the model does not take is left out the next time."""
        S = self.shelf; known = S.learned(m, model); l = dict(known)
        if least.get(): l["calm"] = 0
        before = dict(l); pics = any(shots(b.get("content")) or shots([b]) for x in msgs for b in x["content"])
        while True:
            try: a = await self.once(m, model, key, l, body(S, m, model, l, rules, msgs, tools), bit)
            except Refused as x:
                if l["bare"] and re.search(r"(tool|function).{0,60}(not support|unsupported|requires)|support.{0,20}(tool|function)|不支持.{0,10}(工具|函数)", x.why, re.I | re.S): raise Trouble(f"此型号不支持工具调用：{x.why}", x.code)
                l = S.after(l, x.why, m, model, pics)
                if not l: raise Trouble(f"{m.name} 错误{'' if x.code == 200 else f' {x.code}'}：{x.why}", x.code)
                continue
            if l != before: known.update({**l, "calm": known["calm"]} if least.get() else l); S.save()  # how it is told to think less is kept for the depth the person chose
            return a

    def head(self, m, key, q=None):
        h = {"content-type": "application/json"}; key = key or ""
        if m.way == "messages":
            h.update({"x-api-key": key, "anthropic-version": "2023-06-01"})
            if q and "fallbacks" in q: h["anthropic-beta"] = "server-side-fallback-2026-07-01"
        if key and not m.at("anthropic.com"): h["authorization"] = "Bearer " + key
        return h

    async def once(self, m, model, key, l, q, bit):
        u = urllib.parse.urlsplit(m.url + TAIL[m.way])
        if not u.hostname or u.scheme not in ("http", "https"): raise Trouble(f"接口地址无效：{m.url}")
        if u.scheme != "https" and not m.near: raise Trouble("请使用 https 地址")
        began = time.monotonic(); a = Answer(m.way); got = False
        try: r = await self.net.post(u.geturl(), dump(q).encode(), self.head(m, key, q), m.near)
        except (aiohttp.ClientError, asyncio.TimeoutError, OSError) as x: raise Broken(f"无法连接 {m.name}，请检查网络" if not m.near else f"{m.name} 未运行") from x
        try:
            if r.status != 200:
                c, why = r.status, reason(await r.content.read(20000))
                if c in (400, 422) or c == 404 and re.search("image|tool|reasoning|parameter", why, re.I): raise Refused(c, why)
                if c == 429 or c >= 500:
                    if c == 429: await asyncio.sleep(2)
                    raise Broken(f"{m.name} 繁忙（{c}）{why}")
                raise Trouble({401: f"{m.name} 密钥无效", 402: f"{m.name} 余额不足"}.get(c, f"地址或型号有误（{c}）{why}" if c in (404, 405) else f"{m.name} 错误 {c}：{why}"), c)
            flow = "event-stream" in r.headers.get("content-type", ""); buf = b""

            def one(d):
                nonlocal got
                try: e = json.loads(d)
                except ValueError: return False
                if not isinstance(e, dict): return False
                a.first = a.first or time.monotonic() - began
                try:
                    for b in a.take(e): got = True; bit(b)
                except Trouble as x:
                    if x.code == -1 and not got and not a.content: raise Refused(200, str(x))
                    raise Trouble(f"{m.name}：{x}")
                return True
            async for b in r.content.iter_any():
                buf += b
                if not flow:
                    if len(buf) > 4 << 20: break
                    continue
                *L, buf = buf.split(b"\n")
                for x in L:
                    if x.startswith(b"data:"):
                        if (d := x[5:].strip()).startswith(b"[DONE]"): a.ended = True
                        else: one(d)
            if not flow and not one(buf): raise Trouble("接口地址有误", 404)
        except (aiohttp.ClientError, asyncio.TimeoutError, OSError) as x: raise Broken(f"{m.name} 连接中断") from x
        finally:
            if a.ended: r.release()
            else: r.close()  # cut off in the middle: the maker stops writing
        for b in a.close(): bit(b)
        if not a.ended: raise Broken(f"{m.name} 连接中断")
        return a


# ---- what it costs ----
def price(host, model, read, at=None):
    """(from the cache, read anew, put into the cache, written, coin) for a million tokens, as the makers' own pages said on 16 December 2026 (Cost.swift has the addresses). None: not known, then nothing is guessed."""
    if host == "api.deepseek.com":
        t = time.gmtime((time.time() if at is None else at) + 8 * 3600); k = 2 if t.tm_wday < 5 and (9 <= t.tm_hour < 12 or 14 <= t.tm_hour < 18) else 1  # twice as much at these hours in Beijing
        if model in ("deepseek-flash", "deepseek-v4-flash", "deepseek-v4-flash-vision-exp"): return 0.02 * k, k, k, 4 * k, "元"
        if model == "deepseek-v4-pro": return 0.15 * k, 4.5 * k, 4.5 * k, 13.5 * k, "元"
    if host == "api.anthropic.com" and model == "claude-haiku-5-5": k = 5 if read > 100000 else 1; return 0.01 * k, 0.1 * k, 0.125 * k, 0.5 * k, "美元"
    return {("dashscope.aliyuncs.com", "qwen3.8-omni-flash"): (0.1, 0.8, 0.8, 2.7, "元"), ("dashscope.aliyuncs.com", "qwen4-max"): (0.5, 10, 12.5, 30, "元"), ("api.anthropic.com", "claude-sonnet-5-5"): (0.1, 2, 2.5, 10, "美元"), ("api.anthropic.com", "claude-opus-5-5"): (0.2, 4, 5, 20, "美元")}.get((host, model))


class Bill:
    """All the thoughts about one thing together."""
    def __init__(self): self.money = 0.0; self.coin = ""; self.read = self.out = 0; self.unknown = False; self.free = True

    def add(self, u, m, model):
        self.read += u.read; self.out += u.out
        if m.near: return
        self.free = False; p = price(m.host, model, u.read)
        if p and self.coin in ("", p[4]): self.money += (u.hit * p[0] + u.fresh * p[1] + u.put * p[2] + u.out * p[3]) / 1e6; self.coin = p[4]
        else: self.unknown = True

    @property
    def text(self):
        if self.free or not self.read + self.out: return ""
        much = lambda n: str(n) if n < 10000 else f"{n / 1e4:.1f} 万"
        if self.unknown: return f"输入 {much(self.read)}，输出 {much(self.out)} token"
        return ("不到 1 分钱" if self.coin == "元" else "不到 1 美分") if self.money < 0.01 else f"约 {self.money:.2f} {self.coin}"
