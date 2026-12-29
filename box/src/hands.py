"""The box as a USB keyboard and mouse: reports written straight to the USB port."""
import contextlib, math, os, random, select, time
W, H = 1920, 1080
K = {c: 4 + i for i, c in enumerate("abcdefghijklmnopqrstuvwxyz")} | {c: 30 + i for i, c in enumerate("1234567890")} | {f"f{i}": 57 + i for i in range(1, 13)} | {
    "enter": 40, "return": 40, "esc": 41, "escape": 41, "backspace": 42, "tab": 43, "space": 44, " ": 44, "-": 45, "=": 46, "[": 47, "]": 48, "\\": 49, ";": 51, "'": 52, "`": 53, ",": 54, ".": 55, "/": 56, "capslock": 57,
    "printscreen": 70, "insert": 73, "home": 74, "pageup": 75, "del": 76, "forwarddelete": 76, "end": 77, "pagedown": 78, "right": 79, "left": 80, "down": 81, "up": 82, "menu": 101}
MOD = {"ctrl": 1, "control": 1, "shift": 2, "alt": 4, "option": 4, "cmd": 8, "command": 8, "meta": 8, "win": 8, "super": 8, "rctrl": 16, "rshift": 32, "ralt": 64, "rcmd": 128}
UP = dict(zip('~!@#$%^&*()_+{}|:"<>?', "`1234567890-=[]\\;',./"))
BUTTON = {"left": 1, "right": 2, "middle": 4}


class Unplugged(RuntimeError): pass


def mods(combo):
    """ctrl, cmd+shift, ...: the modifier keys of a keyboard report. None when one of them is no modifier key."""
    m = 0
    for k in [p.strip().lower() for p in str(combo).split("+")] if combo else ():
        if k not in MOD: return None
        m |= MOD[k]
    return m


class Hands:
    check = None  # bound only while the box has control
    _releasing = False
    _keys_down = False
    _button_up = None

    def __init__(self):
        self.kb, self.ms = (os.open(f"/dev/hidg{i}", os.O_RDWR | os.O_NONBLOCK) for i in (0, 1)); self.pos = (W // 2, H // 2); self.held = 0; self.mine = time.monotonic()

    def _out(self, fd, report):
        t = time.monotonic()
        while time.monotonic() - t < 1:
            try:
                ready = select.select([], [fd], [], 0.02 if self.check else 0.2)[1]
                # The person can take over during the wait for the USB port.
                if not self._releasing and self.check: self.check()
                if ready: os.write(fd, bytes(report)); self.mine = time.monotonic(); return
            except BlockingIOError: pass
            except OSError: time.sleep(0.05)
        raise Unplugged("键盘鼠标送不到电脑：线没插好，或电脑睡着了")

    def _send(self, fd, report):
        if self.check: self.check()
        self._out(fd, report)
        if fd == self.kb: self._keys_down = True
        elif report[0]: self._button_up = (0, *report[1:5], 0, 0)

    def _release(self, fd):
        """Only releases bypass a stop. Repeat the last HID coordinates verbatim:
        pos may still be the start of an interrupted drag, or the desktop sign."""
        self._releasing = True
        try:
            if fd == self.kb:
                if self._keys_down:
                    self._out(fd, bytes(8))
                    self._keys_down = False
            else:
                self.held = 0
                if self._button_up:
                    self._out(fd, self._button_up)
                    self._button_up = None
        finally: self._releasing = False

    # ---- mouse ----
    area = (0, 0, W, H)  # where the computer's screen lies in the picture
    last = None  # the place in the last report. Not always pos: that is where the next move begins, and a piece of work begins at the sign (steps.py, do)

    def _at(self, x, y, wheel=0, pan=0):
        x0, y0, w, h = self.area; ax, ay = (max(0, min(32767, int((v + 0.5) * 32768 / n))) for v, n in ((x - x0, w), (y - y0, h)))
        self._send(self.ms, (self.held, ax & 255, ax >> 8, ay & 255, ay >> 8, wheel & 255, pan & 255))
        self.last = x, y

    def move(self, x, y, base=0.06, per=0.06):
        (x0, y0), d = self.pos, math.dist(self.pos, (x, y)); dur = base + per * math.log2(1 + d / 20) if d > 1 else 0; bend = random.uniform(-0.06, 0.06) * d; t0 = time.monotonic()
        if not dur: self._at(x + (3 if x < W // 2 else -3), y); time.sleep(0.012)  # we think it lies there, but the program on the computer gives it back to the person after every piece of work, or a hand moved it; and the computer takes no notice of a place that is the same as in the last report
        while dur and (u := (time.monotonic() - t0) / dur) < 1:  # as a hand moves: slow, fast, slow, on a slight bow
            s = 10 * u**3 - 15 * u**4 + 6 * u**5; b = math.sin(math.pi * s) * bend
            self._at(x0 + (x - x0) * s - (y - y0) / d * b, y0 + (y - y0) * s + (x - x0) / d * b); time.sleep(0.006)
        self._at(x, y); self.pos = (x, y)

    def keep(self, seconds, check=None):
        """Poll even while a key or button stays down, until its caller releases it."""
        end = time.monotonic() + seconds
        while (d := end - time.monotonic()) > 0:
            if self.check: self.check()
            if check: check()
            time.sleep(min(d, 0.02 if self.check else 0.1))

    def click(self, x=None, y=None, button="left", times=1, hold=0, check=None):
        """hold: a long press, seconds the button stays down."""
        if x is not None: self.move(x, y)
        for k in range(times):
            time.sleep(0.04)
            try: self.held = BUTTON[button]; self._at(*self.pos); self.keep(hold or 0.06, check if hold else None)
            finally: self._release(self.ms)

    def drag(self, x, y, hold=0, check=None):
        """hold: seconds the button stays down before it moves (things that have to be held a while before they come loose)."""
        try: self.held = 1; self._at(*self.pos); self.keep(max(0.12, hold), check if hold else None); self.move(x, y, 0.2, 0.1); self.keep(0.12)
        finally: self._release(self.ms)

    @contextlib.contextmanager
    def holding(self, combo):
        """Modifier keys held down while the mouse clicks, drags or turns the wheel: cmd and a click, ctrl and the wheel. The computer puts the keys of the keyboard
        together with what the mouse does, wherever they come from. Let go of whatever happens."""
        m = mods(combo)
        if m is None: raise ValueError(f"「{combo}」不是 ctrl、shift、alt、cmd 这几个键")
        if not m: yield; return
        try: self._send(self.kb, (m, 0, 0, 0, 0, 0, 0, 0)); time.sleep(0.05); yield; time.sleep(0.05)
        finally: self._release(self.kb); time.sleep(0.03)

    turned = 0

    def wheel(self, n, side=False, gap=0.02):
        """n single notches, one every gap seconds; side: the wheel that rolls to the left and right. Begins after a pause: macOS speeds up for as long as notches keep coming."""
        self.keep(max(0, 0.25 - (time.monotonic() - self.turned)))
        for _ in range(abs(n)): self._at(*self.pos, **{"pan" if side else "wheel": 1 if n > 0 else -1}); self.turned = time.monotonic(); time.sleep(gap)

    # ---- keyboard ----
    def key(self, combo, mac=True, hold=0, check=None):
        """cmd+shift+a, enter, ... hold: seconds the keys stay down (the computer repeats a key that is held, as it does for a hand)."""
        mods, keys = 0, []
        for k in [p.strip().lower() for p in combo.replace("++", "+=").split("+")]:
            k = ("backspace" if mac else "del") if k == "delete" else {"arrowup": "up", "arrowdown": "down", "arrowleft": "left", "arrowright": "right", "pgup": "pageup", "pgdn": "pagedown", "": "="}.get(k, k)
            if k in MOD: mods |= MOD[k]
            elif k in K: keys.append(K[k])
            else: raise ValueError(f"没有「{k}」这个键")
        try:
            if mods: self._send(self.kb, (mods, 0, 0, 0, 0, 0, 0, 0)); time.sleep(0.03)
            if keys: self._send(self.kb, [mods, 0] + (keys + [0] * 6)[:6]); time.sleep(0.04)
            if hold: self.keep(hold, check)
            if mods and keys: self._send(self.kb, (mods, 0, 0, 0, 0, 0, 0, 0)); time.sleep(0.02)
        finally: self._release(self.kb)

    led = 0

    def caps(self):
        """The computer says by the lamp whether Caps Lock is on."""
        while True:
            try: b = os.read(self.kb, 8)
            except BlockingIOError: return bool(self.led & 2)
            if not b: return bool(self.led & 2)
            self.led = b[-1]

    def tap(self, k, hold):
        try: self._send(self.kb, (MOD.get(k, 0), 0, K.get(k, 0), 0, 0, 0, 0, 0)); self.keep(hold)
        finally: self._release(self.kb); time.sleep(0.12)

    def type(self, text, before=None, gap=0.012):
        """Letters, digits and signs of a US keyboard. before: asked before every key."""
        for c in text:
            if before: before()
            k = "enter" if c == "\n" else "tab" if c == "\t" else UP.get(c) or c.lower(); m = 2 if c in UP or c.isupper() else 0
            if k not in K: raise ValueError(f"键盘上没有「{c}」")
            try: self._send(self.kb, (m, 0, K[k], 0, 0, 0, 0, 0)); time.sleep(0.012)
            finally: self._release(self.kb)
            time.sleep(gap)

    def rest(self):
        for fd in (self.kb, self.ms):
            try: self._release(fd)
            except (OSError, Unplugged): pass
