"""What the box sees: the picture of the computer's screen (pic.c) and the text on it (eye.c, PP-OCRv6 on the AI chip)."""
import ctypes as C, io, os, subprocess, time
HERE = os.path.dirname(os.path.abspath(__file__)); W, H = 1920, 1080; ALL = (0, 0, W, H)
L = C.CDLL(os.path.join(HERE, "libeye.so")); L.eye_why.restype = L.pic_why.restype = C.c_char_p; L.pic_diff.restype = C.c_float
CHIP = "/sys/bus/i2c/devices/%s/" % (open("/proc/gl-hw-info/hdmipatch").read().strip() if os.path.exists("/proc/gl-hw-info/hdmipatch") else "0-0058")


class _Line(C.Structure): _fields_ = [(n, C.c_int) for n in "xywh"] + [("sure", C.c_float), ("text", C.c_char * 512)]


class NoPicture(RuntimeError): pass


class Pic:
    """One picture, 1920x1080. Its memory is used again when nobody holds it any more."""
    free = []

    def __init__(self): self.b = Pic.free.pop() if Pic.free else (C.c_uint8 * (W * H * 3))()

    def __del__(self): Pic.free.append(self.b)

    def diff(self, other, box=(0, 28, W, H), by=25, but=None, step=2):
        x0, y0, x1, y1 = max(0, box[0]), max(0, box[1]), min(W, box[2]), min(H, box[3])
        return L.pic_diff(self.b, other.b, x0, y0, x1, y1, step, by, (C.c_int * 4)(*but) if but else None)

    def rolled(self, other, box, side=False, sign=1):
        """(how far the content of box went from this picture to the other one, None when it changed in another way; first and last line of what moved)"""
        x0, y0, x1, y1 = max(0, box[0]), max(0, box[1]), min(W, box[2]), min(H, box[3]); part = (C.c_int * 2)(); d = L.pic_shift(self.b, other.b, x0, y0, x1, y1, int(side), sign, part)
        return (None if d == 99999 else d), part[0], part[1]

    def cover(self, box):
        """One grey patch over it: what lies there is neither read nor counted as a change."""
        if len(box) == 4:
            x0, y0, x1, y1 = max(0, box[0]), max(0, box[1]), min(W, box[2]), min(H, box[3])
            if x1 > x0 and y1 > y0:
                a = C.addressof(self.b)
                for y in range(y0, y1): C.memset(a + (y * W + x0) * 3, 128, (x1 - x0) * 3)

    def image(self):
        from PIL import Image
        return Image.frombuffer("RGB", (W, H), self.b)

    def jpeg(self, quality=80): f = io.BytesIO(); self.image().save(f, "JPEG", quality=quality); return f.getvalue()


def signal():
    try: return open(CHIP + "resolution").read().strip()
    except OSError: return "no signal"


class Eye:
    """The maker's ustreamer sets the video chip up and keeps it running; we take the pictures from the chip ourselves."""
    CAPTURE = ["/usr/bin/ustreamer", "--device=/dev/video0", "-r 1920x1080", "--venc-format=0", "--vi-buffer-num=4", "--vi-format=4", "--unix=/run/kvm-us.sock", "--unix-rm", "--exit-on-parent-death", "--h264-bitrate=1000", "--h264-gop=60", "--zero-delay=false", "--venc-mode=normal"]

    ours = staticmethod(lambda: ())  # where KVMBox's own line stands on the screen, see Helper.ours in kvm.py

    def __init__(self):
        p = lambda f: os.path.join(HERE, f).encode(); r = L.eye_start(p("det_npu2.axmodel"), p("rec_npu2.axmodel"), p("keys.txt")); self.buf = (_Line * 1500)(); self.us = None; self.on = False
        if r: raise RuntimeError(f"eye_start {r}: {L.eye_why().decode(errors='replace')}")

    def up(self, limit=15):
        t = time.time()
        while time.time() - t < limit:
            if signal() != "no signal":
                if not self.us or self.us.poll() is not None: self.us = subprocess.Popen(self.CAPTURE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL); self.on = False
                L.pic_stop(); self.on = False; x = Pic()
                if "(VIN" in open("/proc/ax_proc/link_table").read() and L.pic_start(0) == 0:
                    for _ in range(3):
                        if L.pic_get(x.b, 0, 500) >= 0: self.on = True; return True
            time.sleep(0.2)
        raise NoPicture("电脑没有送来画面（睡着了、线没插好，或显示器设置里没有给盒子画面）" if signal() == "no signal" else "盒子取不到画面：" + L.pic_why().decode(errors="replace"))

    def see(self, fresh=True):
        """The screen now: a picture begun after this call."""
        x = Pic()
        for _ in range(2):
            if self.on and L.pic_get(x.b, int(fresh), 400) >= 0: x.cover(self.ours()); return x
            self.up()
        raise NoPicture("盒子取不到画面：" + L.pic_why().decode(errors="replace"))

    def lines(self, pic, box=ALL):
        """[(text, x, y, w, h)] inside box."""
        n = L.eye_read(pic.b, W, *(int(v) for v in box), self.buf, 1500)
        if n < 0: raise RuntimeError(f"eye_read {n}: {L.eye_why().decode(errors='replace')}")
        return [(l.text.decode("utf-8", "replace"), l.x, l.y, l.w, l.h) for l in self.buf[:n]]

    def near(self, pic, box, k):
        """What stands in one line of text, read from an enlarged picture of it: small traditional letters come out wrong one time and right the next."""
        c = pic.image().crop(tuple(int(v) for v in box)); w, h = round(c.size[0] * k), round(c.size[1] * k); n = L.eye_read(c.resize((w, h), 3).tobytes(), w, 0, 0, w, h, self.buf, 1500)
        return [l.text.decode("utf-8", "replace") for l in self.buf[:max(0, n)]]

    def close(self):
        L.pic_stop(); self.on = False
        if self.us and self.us.poll() is None:  # never kill it: the video chip stays stuck until the box restarts
            self.us.terminate()
            try: self.us.wait(10)
            except subprocess.TimeoutExpired: pass
