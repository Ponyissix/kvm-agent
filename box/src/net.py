"""The way out to the model makers. The box's own network first. When it has none, or a maker does not answer to it (Claude does not where the box's line comes out), the same request goes over the
USB cable and out through the computer. What travels there is locked between us and the maker (TLS ends in here): the computer sees which maker it is and nothing else, not the key either.
A model on the computer itself (Ollama) is always reached that way: its "localhost" is the computer and not the box."""
import asyncio, base64, ssl, time, urllib.parse
import aiohttp

LOCAL = ("localhost", "127.0.0.1", "::1")


class Net:
    def __init__(self, send=None):
        self.send = send  # send(message) puts one on the cable and waits until it is there; None: no cable, as in the tests
        self.open = {}; self.n = 0; self.s = None; self.door = None; self.over = {}; self.can = lambda: False  # can: does the computer's program know how to do this?

    async def session(self):
        if not self.s or self.s.closed: self.s = aiohttp.ClientSession(connector=aiohttp.TCPConnector(ssl=ssl.create_default_context(), keepalive_timeout=90, limit=12), auto_decompress=True)
        return self.s

    async def close(self):
        if self.s: await self.s.close()
        if self.door: self.door.close()

    async def post(self, url, body, head, near=False, get=False):
        """The answer, its status known and its content still to be read. Whoever calls this closes it."""
        s = await self.session(); u = urllib.parse.urlsplit(url); h = u.hostname or ""; t = aiohttp.ClientTimeout(total=None, connect=20, sock_connect=6, sock_read=300 if near else 60); local = h in LOCAL
        ask = lambda **k: s.request("GET" if get else "POST", url, data=None if get else body, headers=head, timeout=t, **k)
        if local and not self.can(): return await ask()  # in the tests; in the box nothing answers there
        if not local and time.monotonic() - self.over.get(h, -9e9) > 3600:
            try: r = await ask()
            except (aiohttp.ClientConnectorError, aiohttp.ServerTimeoutError, asyncio.TimeoutError):
                if not self.can(): raise
            else:
                if r.status != 403 or not self.can(): return r
                r.release()  # "not from where you are" or "not with this key": the second way tells
        r = await ask(proxy=await self.gate())
        if not local and r.status != 403: self.over[h] = time.monotonic()
        return r

    # ---- through the computer ----
    async def gate(self):
        """To aiohttp it looks like an ordinary proxy here in the box."""
        if not self.door: self.door = await asyncio.start_server(self.one, "127.0.0.1", 0)
        return "http://127.0.0.1:%d" % self.door.sockets[0].getsockname()[1]

    async def put(self, m): await asyncio.get_running_loop().run_in_executor(None, self.send, m)

    async def one(self, r, w):
        self.n += 1; n = self.n; q = self.open[n] = asyncio.Queue(); up = None
        try:
            head = await r.readuntil(b"\r\n\r\n"); a, rest = head.split(b"\r\n", 1); how, where, v = a.decode().split(" ", 2)
            if how == "CONNECT": host, port = where.rsplit(":", 1); first = b""
            else: u = urllib.parse.urlsplit(where); host, port = u.hostname, u.port or 80; first = f"{how} {u.path or '/'}{'?' + u.query if u.query else ''} {v}\r\n".encode() + rest  # without TLS it asks us for the whole address
            await self.put({"net": n, "open": [host.strip("[]"), int(port)]})
            try: m = await asyncio.wait_for(q.get(), 15)
            except asyncio.TimeoutError: m = {"end": "timeout"}
            if "ok" not in m: w.write(b"HTTP/1.1 502 no\r\n\r\n"); await w.drain(); return
            if how == "CONNECT": w.write(b"HTTP/1.1 200 ok\r\n\r\n"); await w.drain()

            async def out():
                b = first
                while True:
                    if b: await self.put({"net": n, "d": base64.b64encode(b).decode()})
                    b = await r.read(12288)
                    if not b: return
            up = asyncio.ensure_future(out())
            while True:
                g = asyncio.ensure_future(q.get()); done, _ = await asyncio.wait({g, up}, return_when=asyncio.FIRST_COMPLETED)
                if g not in done: g.cancel(); return
                m = g.result()
                if "d" not in m: return
                w.write(base64.b64decode(m["d"])); await w.drain()
        except (ConnectionError, asyncio.IncompleteReadError, ValueError): pass
        finally:
            if up: up.cancel()
            self.open.pop(n, None)
            try: await self.put({"net": n, "end": 1})
            except Exception: pass
            w.close()

    def got(self, j):
        """From the cable, in the loop."""
        if q := self.open.get(j.get("net")): q.put_nowait(j)

    def lost(self):
        """The cable is out."""
        for q in self.open.values(): q.put_nowait({"end": "lost"})
