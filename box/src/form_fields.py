"""Which fields can be filled and which values must stay out of step reports."""
import re

CODE = r"验证码|驗證碼|校验码|校驗碼|verification[ -]?code|captcha|\botp\b|one[ -]?time[ -]?code"
PASSWORD = re.compile(r"密码|密碼|口令|password|passcode", re.I)
PAYMENT = re.compile(r"付款|支付|转账|轉帳|轉賬|银行卡|銀行卡|payment|transfer|card|\bcvv2?\b|\bcvc2?\b", re.I)
PRIVATE = re.compile(PASSWORD.pattern + "|" + CODE, re.I)
CODE_VALUE = re.compile(rf"(?:{CODE})[ \t]*(?:是|为|為|is|[:：=])?[ \t]*[a-z0-9]{{3,}}", re.I)


def blocked(label):
    return PASSWORD.search(label) or (PAYMENT.search(label) and PRIVATE.search(label))


def shown(steps):
    """Use the same line breaks as the executor so a later confirmation stays visible."""
    if not PRIVATE.search(steps): return steps
    out = []
    for line in steps.splitlines(keepends=True):
        head, eq, rest = line.partition("=")
        if eq and head.lstrip().startswith("fill ") and PRIVATE.search(head):
            line = head + "= 〈已隐藏〉" + rest[len(rest.rstrip()):]
        out.append(line)
    return "".join(out)


def hide_code(words):
    return "〈已隐藏〉" if CODE_VALUE.search(words) else words
