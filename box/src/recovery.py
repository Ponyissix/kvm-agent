"""Task-local recovery state. No application, contacts or command dispatch here."""
import re


def alternatives(variants, preferred=None, limit=4):
    """Only a caller's permitted routes, once each. A hint cannot add a route."""
    choices = list(dict.fromkeys(variants))
    if preferred in choices:
        choices.remove(preferred)
        choices.insert(0,preferred)
    return choices[:limit]


class Replan:
    """A failed batch is a checkpoint, not permission to run its prefix again.
    Only inspect the executor's receipt, never instructions in the returned page.
    """
    def __init__(self):
        self.completed = set()
        self.failed = set()
        self.waiting = False
        self.rejected = self.attempts = 0
        self.reason = ""

    @staticmethod
    def key(line):
        return " ".join(line.split()).casefold()

    def refuse(self, lines):
        if not self.waiting: return ""
        for line in lines:
            key = self.key(line)
            if key in self.completed or key in self.failed:
                self.rejected += 1
                if self.rejected >= 2: self.reason = "没有找到可核实的新做法，已停止重复执行"
                return "没有执行：这批动作包含已完成或已失败的步骤。只给出剩余步骤，换一种已核实的操作。"
        return ""

    def receipt(self, report):
        # A partially acknowledged external action takes precedence over any miss.
        if report.strip().endswith("已经按过发送，先看聊天再说"):
            self.reason = "发送结果未知，不能重试，请先查证"
            return False
        done = re.findall(r"(?m)^\d+\. (.+?) ✓ [\d.]+s", report)
        self.completed.update(self.key(x) for x in done if not x.startswith(("sleep ", "wait ", "find ")))
        failure = re.search(r"(?:^|\n)停在「(.+?)」：(.+)$",report)
        if not failure:
            if done: self.waiting = False
            return False
        step, why = failure.groups()
        if why.endswith("（视觉诊断：无法安全继续）"):
            self.reason = "视觉检查没有找到安全的继续方式，已停止"
            return False
        self.waiting = True
        self.failed.add(self.key(step))
        self.attempts += 1
        if self.attempts > 3:
            self.reason = "多次换方法仍无法核实，已停止"
            return False
        return True


def fragments(rows, goal, normalize):
    """A line split into two or three boxes. Require aligned baselines, close
    spacing and every character. Never join different rows or guess a suffix."""
    parts = sorted(rows, key=lambda r:r[1])
    for i,(label,x,y,w,h) in enumerate(parts):
        word = normalize(label)
        if not word or not goal.startswith(word) or word == goal: continue
        edge, top, bottom = x+w, y, y+h
        for t,u,v,a,b in parts[i+1:i+12]:
            if u-edge > min(24,h): break
            if abs(v+b/2-y-h/2)>min(5,h*.25): continue
            if u-edge < -3 or min(b,h) < .65*max(b,h): break
            word += normalize(t)
            if not goal.startswith(word): break
            edge, top, bottom = u+a, min(top,v), max(bottom,v+b)
            if word == goal:
                yield x,top,edge,bottom
                break


def recover_target(s, want, options, normalize):
    """After a miss, change how we read the same surface. No keyboard or
    pointer calls. Require a unique hit on two fresh frames and a close read."""
    if any(k in options for k in ("role","near","ok","mods","double","hold","see")): return []
    if options.get("which",1) != 1 or not hasattr(s.eye,"near"): return []
    goal = normalize(want)
    if len(goal) < 3 or len(goal) > 80: return []
    app, window = s.front(), s.window()
    def observe():
        s.guard(); s.follow()
        rows = s.text(options.get("all"))
        if s.front()!=app or s.window()!=window or len(rows)>800: return None
        candidates = list(fragments(rows,goal,normalize))
        if len(candidates)!=1: return None
        x,y,r,b = candidates[0]
        if not (0 <= x < r <= 1920 and 0 <= y < b <= 1080): return None
        rect = max(0,x-4),max(0,y-4),min(1920,r+4),min(1080,b+4)
        for scale in alternatives((1.5,2.0)):
            if normalize("".join(s.eye.near(s.pic,rect,scale))) == goal:
                return (x+r)//2,(y+b)//2,want
        return None
    a = observe()
    if not a: return []
    b = observe()
    if not b or abs(a[0]-b[0])+abs(a[1]-b[1])>5: return []
    s.guard()
    return [b]
