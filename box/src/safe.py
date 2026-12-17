"""The keys of the model makers, and which computers may use them.
A key lies in the box only locked (AES-256-GCM, from the OpenSSL that is there anyway), and what opens it is not in the box: every computer that was let in has a word of its own, the box keeps
the master key locked with each of these words. Switched off, stolen or taken apart, the box gives nothing away; it opens when it is plugged into a computer it knows, and forgets again when it is
switched off. A computer it does not know needs the pairing code, which any computer it knows can show. Skills and habits are not in here, they are plain text (book.py)."""
import base64, ctypes as C, hashlib, hmac, json, os, secrets

ABC = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"  # 32 signs, none that look alike


def _lib():
    for n in (os.environ.get("KVM_CRYPTO"), "libcrypto.so.3", "libcrypto.so.1.1", "/opt/homebrew/opt/openssl@3/lib/libcrypto.3.dylib", "/usr/local/opt/openssl@3/lib/libcrypto.3.dylib"):
        try:
            if n: L = C.CDLL(n); break
        except OSError: pass
    else: return None
    L.EVP_CIPHER_CTX_new.restype = L.EVP_aes_256_gcm.restype = C.c_void_p; return L


L = _lib()


def _gcm(seal, key, iv, data, tag=None):
    """Locks or opens. None when the key is not the right one or somebody has changed something."""
    x = C.c_void_p(L.EVP_CIPHER_CTX_new()); way = "Encrypt" if seal else "Decrypt"; out = C.create_string_buffer(len(data) + 16); n = C.c_int(0); k = C.c_int(0)
    try:
        if getattr(L, f"EVP_{way}Init_ex")(x, C.c_void_p(L.EVP_aes_256_gcm()), None, key, iv) != 1 or getattr(L, f"EVP_{way}Update")(x, out, C.byref(n), data, len(data)) != 1: raise RuntimeError("cipher")
        if seal:
            t = C.create_string_buffer(16)
            if L.EVP_EncryptFinal_ex(x, C.byref(out, n.value), C.byref(k)) != 1 or L.EVP_CIPHER_CTX_ctrl(x, 0x10, 16, t) != 1: raise RuntimeError("cipher")
            return out.raw[:n.value + k.value] + t.raw
        if L.EVP_CIPHER_CTX_ctrl(x, 0x11, 16, C.create_string_buffer(tag, 16)) != 1 or L.EVP_DecryptFinal_ex(x, C.byref(out, n.value), C.byref(k)) != 1: return None
        return out.raw[:n.value + k.value]
    finally: L.EVP_CIPHER_CTX_free(x)


def lock(key, data): iv = secrets.token_bytes(12); return base64.b64encode(iv + _gcm(True, key, iv, data)).decode()


def unlock(key, text):
    try: b = base64.b64decode(text)
    except ValueError: return None
    return _gcm(False, key, b[:12], b[12:-16], b[-16:]) if len(b) >= 28 else None


def write(path, data, mode=0o600):
    """All of it or nothing, also when the cable comes out in the middle."""
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True); t = path + ".new"
    with open(os.open(t, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, mode), "wb") as f: f.write(data if isinstance(data, bytes) else data.encode()); f.flush(); os.fsync(f.fileno())
    os.replace(t, path)


class Safe:
    def __init__(self, path):
        self.path = path; self.master = None
        try: self.j = json.load(open(path))
        except (OSError, ValueError): self.j = {"seats": {}, "keys": {}}

    def save(self): write(self.path, json.dumps(self.j, indent=1))

    @property
    def state(self): return "none" if not L else "open" if self.master else "shut" if self.j["seats"] else "new"  # none: a system without OpenSSL, nothing can be kept

    @property
    def id(self): return self.j.get("id", "")

    @staticmethod
    def _key(word, salt): return hmac.new(salt, b"kvm seat " + word.encode(), hashlib.sha256).digest()  # the words are drawn by lot and long: nothing to slow a guesser down is needed

    def _seat(self, id, word, name): s = secrets.token_bytes(16); self.j["seats"][id] = {"name": name[:60], "salt": s.hex(), "lock": lock(self._key(word, s), self.master)}

    def _try(self, word):
        for id, s in self.j["seats"].items():
            if m := unlock(self._key(word, bytes.fromhex(s["salt"])), s["lock"]): return m

    def enter(self, word, name=""):
        """A computer is there. The very first one is let in; afterwards only those that are known. True: open."""
        if len(word) < 20 or not L: return bool(self.master)
        if self.state == "new": self.j.setdefault("id", secrets.token_hex(8)); self.master = secrets.token_bytes(32); self._seat(secrets.token_hex(4), word, name); self.save()
        elif m := self._try(word): self.master = m
        elif not self.master or self.j["seats"]: self.master = None  # moved from a computer we know to one we do not, without having been switched off
        return bool(self.master)

    def leave(self): self.master = None

    def pair(self, code, word, name=""):
        """The code from another computer: from now on this one is known too."""
        s = self.j["seats"].get("code"); c = "".join(x for x in code.upper() if x in ABC); m = unlock(self._key(c, bytes.fromhex(s["salt"])), s["lock"]) if L and s and len(c) == 16 and len(word) >= 20 else None
        if not m: return False
        self.master = m; self._seat(secrets.token_hex(4), word, name); self.save(); return True

    def code(self):
        """A new code; the one before is no longer good."""
        if not self.master: return ""
        c = "".join(secrets.choice(ABC) for _ in range(16)); self._seat("code", c, ""); self.save(); return "-".join(c[i:i + 4] for i in range(0, 16, 4))

    def names(self): return [s["name"] for k, s in self.j["seats"].items() if k != "code"]

    def has(self, id): return id in self.j["keys"]

    def get(self, id): k = self.j["keys"].get(id); d = unlock(self.master, k) if k and self.master else None; return d.decode() if d else None

    def put(self, id, key):
        if not self.master: return False
        if key: self.j["keys"][id] = lock(self.master, key.encode())
        else: self.j["keys"].pop(id, None)
        self.save(); return True

    def forget(self):
        """Every key and every computer, for good."""
        self.j = {"seats": {}, "keys": {}}; self.master = None; self.save()
