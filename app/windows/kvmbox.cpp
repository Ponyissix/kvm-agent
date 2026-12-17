// The little program on Windows; the same as app/mac. The box does the work; this tells it what cannot be seen from outside (names of controls, which program
// is in front, whether somebody is there), puts text on the clipboard and is the MCP door for the agents on this computer. It talks to the box over the USB cable.
//   KVMBox.exe            from the box's disk: asks, installs itself, hands the box to the agents found here. Installed: works in the background
//   KVMBox.exe mcp        MCP over stdin/stdout, for agents             KVMBox.exe register HOME PROGRAM     only writes the agents' settings
#define UNICODE
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <initguid.h>
#include <setupapi.h>
#include <devguid.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <shlguid.h>
#include <commctrl.h>
#include <uiautomation.h>
#include <mmdeviceapi.h>
#include <audiopolicy.h>
#include <algorithm>
#include <atomic>
#include <fstream>
#include <functional>
#include <map>
#include <mutex>
#include <regex>
#include <set>
#include <sstream>
#include <string>
#include <thread>
#include <vector>
using namespace std;

static wstring W(const string& s) { int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), 0, 0); wstring r(n, 0); MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), &r[0], n); return r; }
static string U(const wstring& s) { int n = WideCharToMultiByte(CP_UTF8, 0, s.data(), (int)s.size(), 0, 0, 0, 0); string r(n, 0); WideCharToMultiByte(CP_UTF8, 0, s.data(), (int)s.size(), &r[0], n, 0, 0); return r; }
static double clk() { static LARGE_INTEGER f; LARGE_INTEGER t; if (!f.QuadPart) QueryPerformanceFrequency(&f); QueryPerformanceCounter(&t); return (double)t.QuadPart / f.QuadPart; }

// ---- JSON: values stay as they were written ----
static string q(const string& s) { string r = "\""; for (unsigned char c : s) { if (c == '"' || c == '\\') { r += '\\'; r += c; } else if (c < 32) { char b[8]; snprintf(b, 8, "\\u%04x", c); r += b; } else r += c; } return r + "\""; }
static size_t ws(const string& s, size_t i) { while (i < s.size() && strchr(" \t\r\n", s[i])) i++; return i; }
static size_t past(const string& s, size_t i) {  // the end of the value that starts at i; npos when it is no JSON
    if (i >= s.size()) return string::npos;
    if (s[i] == '"') { for (i++; i < s.size(); i++) { if (s[i] == '\\') i++; else if (s[i] == '"') return i + 1; } return string::npos; }
    if (s[i] == '{' || s[i] == '[') { char e = s[i] == '{' ? '}' : ']'; bool o = e == '}'; i = ws(s, i + 1); if (i < s.size() && s[i] == e) return i + 1;
        while (i < s.size()) { if (o) { if (s[i] != '"') return string::npos; i = past(s, i); if (i == string::npos) return i; i = ws(s, i); if (i >= s.size() || s[i] != ':') return string::npos; i = ws(s, i + 1); }
            i = past(s, i); if (i == string::npos) return i; i = ws(s, i); if (i >= s.size()) return string::npos; if (s[i] == e) return i + 1; if (s[i] != ',') return string::npos; i = ws(s, i + 1); }
        return string::npos; }
    size_t k = i; while (i < s.size() && (isalnum((unsigned char)s[i]) || strchr("+-.", s[i]))) i++; return i > k ? i : string::npos;
}
static string unq(const string& s) { string r; if (s.size() < 2 || s[0] != '"') return s; for (size_t i = 1; i + 1 < s.size(); i++) { if (s[i] != '\\') { r += s[i]; continue; } char c = s[++i]; if (c == 'n') r += '\n'; else if (c == 't') r += '\t'; else if (c == 'r') r += '\r'; else if (c == 'b') r += '\b'; else if (c == 'f') r += '\f';
        else if (c == 'u') { wstring w; for (i--; i + 5 < s.size() && s[i] == '\\' && s[i + 1] == 'u'; i += 6) w += (wchar_t)stoi(s.substr(i + 2, 4), 0, 16); i--; r += U(w); } else r += c; } return r; }
typedef vector<pair<string, string>> Obj;
static bool obj(const string& s, Obj& r) { size_t i = ws(s, 0); if (past(s, i) == string::npos || s[i] != '{') return false; i = ws(s, i + 1); while (s[i] != '}') { size_t e = past(s, i); string k = unq(s.substr(i, e - i)); i = ws(s, ws(s, e) + 1); e = past(s, i); r.push_back({k, s.substr(i, e - i)}); i = ws(s, e); if (s[i] == ',') i = ws(s, i + 1); } return true; }
static string get(const Obj& o, const string& k) { for (auto& p : o) if (p.first == k) return p.second; return ""; }
static string put(const Obj& o, const string& in = "") { string r = "{"; for (auto& p : o) r += (r.size() > 1 ? "," : "") + (in.empty() ? "" : "\n" + in) + q(p.first) + ": " + p.second; return r + (in.empty() ? "}" : "\n" + in.substr(2) + "}"); }
static void set_(Obj& o, const string& k, const string& v) { for (auto& p : o) if (p.first == k) { p.second = v; return; } o.push_back({k, v}); }

static wstring folder(REFKNOWNFOLDERID id) { PWSTR p = 0; wstring r; if (SHGetKnownFolderPath(id, 0, 0, &p) == S_OK) r = p; CoTaskMemFree(p); return r; }
static wstring self() { wchar_t b[2048]; GetModuleFileNameW(0, b, 2048); return b; }
static wstring dir() { static wstring d = folder(FOLDERID_LocalAppData) + L"\\KVMBox"; return d; }
static wstring home() { return dir() + L"\\KVMBox.exe"; }
static bool there(const wstring& p) { return GetFileAttributesW(p.c_str()) != INVALID_FILE_ATTRIBUTES; }
static bool load(const wstring& p, string& s) { HANDLE h = CreateFileW(p.c_str(), GENERIC_READ, 7, 0, OPEN_EXISTING, 0, 0); if (h == INVALID_HANDLE_VALUE) return false; char b[65536]; DWORD n; s.clear(); while (ReadFile(h, b, sizeof b, &n, 0) && n) s.append(b, n); CloseHandle(h); return true; }
static bool store(const wstring& p, const string& s) { wstring t = p + L".kvm-new"; HANDLE h = CreateFileW(t.c_str(), GENERIC_WRITE, 0, 0, CREATE_ALWAYS, 0, 0); if (h == INVALID_HANDLE_VALUE) return false; DWORD n; bool ok = WriteFile(h, s.data(), (DWORD)s.size(), &n, 0) && n == s.size(); CloseHandle(h); return ok && MoveFileExW(t.c_str(), p.c_str(), MOVEFILE_REPLACE_EXISTING); }

// ---- what the box cannot see: places in pixels of its picture, 1920x1080 ----
struct Fit { double w, h, s, ox, oy; Fit() { w = GetSystemMetrics(SM_CXSCREEN); h = GetSystemMetrics(SM_CYSCREEN); s = min(1920 / w, 1080 / h); ox = (1920 - w * s) / 2; oy = (1080 - h * s) / 2; } double x(double v) { return ox + v * s; } double y(double v) { return oy + v * s; } };
static string num(double v) { char b[32]; snprintf(b, 32, "%.3f", v); return b; }
static string list(initializer_list<double> l) { string r = "["; for (double v : l) r += (r.size() > 1 ? "," : "") + to_string((int)(v + 0.5)); return r + "]"; }
static wstring program(HWND w) { DWORD p = 0, n = 1024; wchar_t b[1024]; GetWindowThreadProcessId(w, &p); HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, p); if (!h) return L""; bool ok = QueryFullProcessImageNameW(h, 0, b, &n); CloseHandle(h); if (!ok) return L""; wstring s = b; s = s.substr(s.rfind(L'\\') + 1); if (s.size() > 4) s.resize(s.size() - 4);
    if (s == L"ApplicationFrameHost") { wchar_t t[256] = {}; GetWindowTextW(w, t, 256); s = t; } return s; }
static RECT frame(HWND w) { RECT r; typedef HRESULT(WINAPI * F)(HWND, DWORD, PVOID, DWORD); static F f = (F)GetProcAddress(LoadLibraryW(L"dwmapi.dll"), "DwmGetWindowAttribute"); if (!f || f(w, 9, &r, sizeof r) != S_OK) GetWindowRect(w, &r); return r; }  // 9: without the invisible border
static bool micUse() {
    bool r = false; IMMDeviceEnumerator* e = 0; IMMDevice* d = 0; IAudioSessionManager2* m = 0; IAudioSessionEnumerator* l = 0; int n = 0;
    if (CoCreateInstance(__uuidof(MMDeviceEnumerator), 0, CLSCTX_ALL, __uuidof(IMMDeviceEnumerator), (void**)&e) == S_OK && e->GetDefaultAudioEndpoint(eCapture, eConsole, &d) == S_OK && d->Activate(__uuidof(IAudioSessionManager2), CLSCTX_ALL, 0, (void**)&m) == S_OK && m->GetSessionEnumerator(&l) == S_OK && l->GetCount(&n) == S_OK)
        for (int i = 0; i < n; i++) { IAudioSessionControl* c = 0; AudioSessionState s; if (l->GetSession(i, &c) == S_OK) { if (c->GetState(&s) == S_OK && s == AudioSessionStateActive) r = true; c->Release(); } }
    if (l) l->Release(); if (m) m->Release(); if (d) d->Release(); if (e) e->Release(); return r;
}
static string now() {
    static double at = 0; static bool mic = false; static mutex k; double t = clk(); { lock_guard<mutex> g(k); if (t - at > 1) { mic = micUse(); at = t; } }
    LASTINPUTINFO i = {sizeof i, 0}; GetLastInputInfo(&i); HWND w = GetForegroundWindow(); Fit f; Obj o = {{"front", q(U(program(w)))}, {"speaking", mic ? "true" : "false"}, {"idle", num((GetTickCount() - i.dwTime) / 1000.0)}, {"t", num(clk())}};
    if (w) { RECT r = frame(w); if (r.right - r.left >= 100 && r.bottom - r.top >= 100) o.push_back({"win", list({max(0.0, f.x(r.left)), max(0.0, f.y(r.top)), min(1920.0, f.x(r.right)), min(1080.0, f.y(r.bottom))})}); }
    return put(o);
}
static string wins(const set<string>& names) {
    Fit f; string r = "["; for (HWND w = GetTopWindow(0); w; w = GetWindow(w, GW_HWNDNEXT)) { if (!IsWindowVisible(w) || IsIconic(w) || (GetWindowLongW(w, GWL_EXSTYLE) & WS_EX_TOPMOST)) continue; RECT a = frame(w); int cw = a.right - a.left, ch = a.bottom - a.top; if (cw < 1 || ch < 1) continue;
        if (names.count(U(program(w)))) r += (r.size() > 1 ? "," : "") + list({f.x(a.left), f.y(a.top), cw * f.s, ch * f.s}); else if (cw >= 100 && ch >= 100) break; }
    return r + "]";
}

static const map<int, string> ROLE = {{UIA_ButtonControlTypeId, "button"}, {UIA_CheckBoxControlTypeId, "checkbox"}, {UIA_ComboBoxControlTypeId, "combobox"}, {UIA_EditControlTypeId, "textfield"}, {UIA_HyperlinkControlTypeId, "link"}, {UIA_ImageControlTypeId, "image"}, {UIA_ListItemControlTypeId, "listitem"}, {UIA_ListControlTypeId, "list"},
    {UIA_MenuItemControlTypeId, "menuitem"}, {UIA_RadioButtonControlTypeId, "radiobutton"}, {UIA_SliderControlTypeId, "slider"}, {UIA_SpinnerControlTypeId, "incrementor"}, {UIA_TabItemControlTypeId, "tab"}, {UIA_TextControlTypeId, "statictext"}, {UIA_TreeItemControlTypeId, "treeitem"}, {UIA_DataItemControlTypeId, "cell"},
    {UIA_SplitButtonControlTypeId, "menubutton"}, {UIA_WindowControlTypeId, "window"}, {UIA_DocumentControlTypeId, "webarea"}, {UIA_HeaderItemControlTypeId, "button"}, {UIA_TableControlTypeId, "table"}};
static const set<string> ACTS = {"button", "link", "checkbox", "combobox", "menubutton", "menuitem", "radiobutton", "slider", "switch", "tab", "textfield", "treeitem", "cell", "incrementor", "listitem"};
static IUIAutomation* UI = 0;
static string bs(BSTR b) { string r; if (b) { r = U(wstring(b, SysStringLen(b))); SysFreeString(b); } while (!r.empty() && isspace((unsigned char)r.back())) r.pop_back(); return r; }
static string cut(string s) { if (s.size() > 900) { s.resize(900); while (!s.empty() && (s.back() & 0xC0) == 0x80) s.pop_back(); if (!s.empty()) s.pop_back(); } return s; }
struct Walk {
    Fit f; string out; int n = 0; double end = clk() + 3; bool web = false;
    long val(IUIAutomationElement* e, PROPERTYID p) { VARIANT v; VariantInit(&v); long r = -1; if (e->GetCachedPropertyValueEx(p, TRUE, &v) == S_OK) { if (v.vt == VT_I4) r = v.lVal; else if (v.vt == VT_BOOL) r = v.boolVal ? 1 : 0; } VariantClear(&v); return r; }
    string txt(IUIAutomationElement* e, PROPERTYID p) { VARIANT v; VariantInit(&v); string r; if (e->GetCachedPropertyValueEx(p, TRUE, &v) == S_OK && v.vt == VT_BSTR) { BSTR b = v.bstrVal; v.vt = VT_EMPTY; r = bs(b); } VariantClear(&v); return r; }
    string go(IUIAutomationElement* e, bool in, const string& up, int depth) {
        if (++n > 5000 || depth > 80 || clk() > end) return "";
        CONTROLTYPEID c = 0; e->get_CachedControlType(&c); auto k = ROLE.find(c); string role = k == ROLE.end() ? "group" : k->second; BSTR b = 0; e->get_CachedName(&b); string name = bs(b), value; BOOL pw = 0; e->get_CachedIsPassword(&pw); if (pw) return "";  // never read a password
        if (role == "textfield" || role == "combobox" || role == "slider" || role == "webarea" || role == "cell") value = txt(e, UIA_ValueValuePropertyId);
        if (role == "webarea") { if (val(e, UIA_ValueIsReadOnlyPropertyId) == 0) role = "textfield"; else { in = web = true; value = ""; } }
        RECT r = {}; e->get_CachedBoundingRectangle(&r); double w = r.right - r.left, h = r.bottom - r.top; BOOL off = 0, en = 1, fo = 0; e->get_CachedIsOffscreen(&off); e->get_CachedIsEnabled(&en); e->get_CachedHasKeyboardFocus(&fo); bool act = ACTS.count(role);
        string st; auto add = [&](const char* s) { st += (st.empty() ? "" : ",") + q(s); }; long tg = act ? val(e, UIA_ToggleToggleStatePropertyId) : -1; if (tg == 1) add("checked"); if (act && val(e, UIA_SelectionItemIsSelectedPropertyId) == 1) add(role == "radiobutton" ? "checked" : "selected"); if (act && val(e, UIA_ExpandCollapseExpandCollapseStatePropertyId) == 1) add("expanded"); if (act && !en) add("disabled"); if (fo) add("focused");
        size_t mark = out.size(); string said, inner; swap(inner, out); IUIAutomationElementArray* a = 0; int m = 0;
        if (e->GetCachedChildren(&a) == S_OK && a) { a->get_Length(&m); for (int i = 0; i < m; i++) { IUIAutomationElement* x = 0; if (a->GetElement(i, &x) == S_OK && x) { string t = go(x, in, act ? (name.empty() ? up : name) : up, depth + 1); if (said.size() < 300 && !t.empty()) said += (said.empty() ? "" : " ") + t; x->Release(); } } a->Release(); }
        swap(inner, out); (void)mark; if (act && name.empty() && role != "textfield") name = said;
        if (w > 0 && (act || !name.empty() || !value.empty())) out += (out.empty() ? "" : ",") + put({{"role", q(role)}, {"name", q(cut(name))}, {"value", q(cut(value))}, {"x", num(f.x(r.left))}, {"y", num(f.y(r.top))}, {"w", num(w * f.s)}, {"h", num(h * f.s)}, {"off", off || w < 3 || h < 3 ? "true" : "false"}, {"states", "[" + st + "]"}, {"web", in ? "true" : "false"}, {"up", q(cut(up))}});
        if (!inner.empty()) out += (out.empty() ? "" : ",") + inner; return name.empty() ? said : name;
    }
};
static string tree() {
    HWND w = FindWindowW(L"#32768", 0); if (!w || !IsWindowVisible(w)) w = GetForegroundWindow(); if (!w || !UI) return "{}";  // a menu that hangs open is what counts
    IUIAutomationCacheRequest* c = 0; if (UI->CreateCacheRequest(&c) != S_OK) return "{}"; c->put_TreeScope(TreeScope_Subtree); IUIAutomationCondition* v = 0; if (UI->get_ControlViewCondition(&v) == S_OK) { c->put_TreeFilter(v); v->Release(); }
    for (PROPERTYID p : {UIA_NamePropertyId, UIA_ControlTypePropertyId, UIA_BoundingRectanglePropertyId, UIA_IsOffscreenPropertyId, UIA_IsEnabledPropertyId, UIA_HasKeyboardFocusPropertyId, UIA_IsPasswordPropertyId, UIA_ValueValuePropertyId, UIA_ValueIsReadOnlyPropertyId, UIA_ToggleToggleStatePropertyId, UIA_SelectionItemIsSelectedPropertyId, UIA_ExpandCollapseExpandCollapseStatePropertyId}) c->AddProperty(p);
    string r = "{}"; for (int k = 0; k < 6; k++) { IUIAutomationElement* e = 0; if (UI->ElementFromHandleBuildCache(w, c, &e) != S_OK || !e) break; Walk a; a.go(e, false, "", 0); e->Release(); RECT b = frame(w); r = "{\"items\":[" + a.out + "],\"box\":" + list({max(0.0, a.f.x(b.left)), max(0.0, a.f.y(b.top)), min(1920.0, a.f.x(b.right)), min(1080.0, a.f.y(b.bottom))}) + "}";
        if (!a.web || a.n > 40) break; Sleep(120); }  // a browser that has only just been asked
    c->Release(); return r;
}

static wstring key(const wstring& s) { wstring r; for (wchar_t c : s) if (!wcschr(L" -_", c)) r += towlower(c); return r; }
/// Programs are opened by the box through the start menu: Windows lets nobody else come to the front. Here only: is there one of exactly this name?
static string find(const string& name) {
    static const map<wstring, wstring> AL = {{L"微信", L"wechat"}, {L"wechat", L"微信"}, {L"飞书", L"feishu"}, {L"lark", L"飞书"}, {L"chrome", L"googlechrome"}, {L"谷歌浏览器", L"googlechrome"}, {L"edge", L"microsoftedge"}, {L"计算器", L"calculator"}, {L"calculator", L"计算器"}, {L"记事本", L"notepad"}, {L"notepad", L"记事本"}, {L"设置", L"settings"}, {L"settings", L"设置"}};
    wstring k = key(W(name)), other = AL.count(k) ? AL.at(k) : L"", hit; IShellItem* f = 0; IEnumShellItems* l = 0; if (SHGetKnownFolderItem(FOLDERID_AppsFolder, KF_FLAG_DEFAULT, 0, IID_PPV_ARGS(&f)) != S_OK) return "null";
    if (f->BindToHandler(0, BHID_EnumItems, IID_PPV_ARGS(&l)) == S_OK) { IShellItem* i = 0; while (l->Next(1, &i, 0) == S_OK) { PWSTR p = 0; if (i->GetDisplayName(SIGDN_NORMALDISPLAY, &p) == S_OK) { wstring n = key(p); if (n == k || (hit.empty() && !other.empty() && n == other)) hit = p; CoTaskMemFree(p); } i->Release(); } l->Release(); }
    f->Release(); return hit.empty() ? put({{"error", q("这台电脑没有装「" + name + "」")}}) : put({{"search", q(U(hit))}});
}

/// Keeps what was on the clipboard (in memory only) and puts it back afterwards, unless somebody copied something meanwhile.
struct Clip {
    vector<pair<UINT, string>> saved; bool has = false; DWORD mine = 0; mutex k;
    static bool open() { for (int i = 0; i < 20; i++) { if (OpenClipboard(0)) return true; Sleep(15); } return false; }
    static void in(UINT f, const string& d) { HGLOBAL g = GlobalAlloc(GMEM_MOVEABLE, d.size()); memcpy(GlobalLock(g), d.data(), d.size()); GlobalUnlock(g); if (!SetClipboardData(f, g)) GlobalFree(g); }
    bool put(const string& t) {
        lock_guard<mutex> l(k); if (!open()) return false;
        if (!has || GetClipboardSequenceNumber() != mine) { saved.clear(); for (UINT f = 0; (f = EnumClipboardFormats(f));) { if (f == CF_BITMAP || f == CF_PALETTE || f == CF_ENHMETAFILE || f == CF_METAFILEPICT || (f >= CF_PRIVATEFIRST && f <= CF_GDIOBJLAST)) continue; HANDLE h = GetClipboardData(f); if (!h) continue; void* p = GlobalLock(h); if (p) { saved.push_back({f, string((char*)p, GlobalSize(h))}); GlobalUnlock(h); } } has = true; }
        EmptyClipboard(); wstring w; for (wchar_t c : W(t)) { if (c == L'\n') w += L'\r'; w += c; } in(CF_UNICODETEXT, string((char*)w.c_str(), (w.size() + 1) * 2)); CloseClipboard(); mine = GetClipboardSequenceNumber(); return true;
    }
    void back() { lock_guard<mutex> l(k); if (!has) return; has = false; if (GetClipboardSequenceNumber() == mine && open()) { EmptyClipboard(); for (auto& p : saved) in(p.first, p.second); CloseClipboard(); } saved.clear(); }
} clip;

// ---- two-way pipes: the cable and the agents ----
struct Duplex {
    HANDLE h, re, we; mutex k; Duplex(HANDLE x) : h(x), re(CreateEventW(0, 1, 0, 0)), we(CreateEventW(0, 1, 0, 0)) {} ~Duplex() { CloseHandle(h); CloseHandle(re); CloseHandle(we); }
    int read(char* b, int n) { OVERLAPPED o = {}; o.hEvent = re; DWORD d = 0; if (!ReadFile(h, b, n, 0, &o) && GetLastError() != ERROR_IO_PENDING) return -1; return GetOverlappedResult(h, &o, &d, TRUE) ? (int)d : -1; }
    bool write(const string& s) { lock_guard<mutex> l(k); size_t i = 0; while (i < s.size()) { OVERLAPPED o = {}; o.hEvent = we; DWORD d = 0; if (!WriteFile(h, s.data() + i, (DWORD)min<size_t>(s.size() - i, 16384), 0, &o) && GetLastError() != ERROR_IO_PENDING) return false; if (WaitForSingleObject(we, 8000) != WAIT_OBJECT_0) { CancelIoEx(h, &o); GetOverlappedResult(h, &o, &d, TRUE); return false; } if (!GetOverlappedResult(h, &o, &d, FALSE)) return false; i += d; } return true; }
};
struct Lines { string b; vector<string> add(const char* p, int n) { b.append(p, n); vector<string> r; size_t i; while ((i = b.find('\n')) != string::npos) { r.push_back(b.substr(0, i)); b.erase(0, i + 1); } return r; } };

struct Line {
    shared_ptr<Duplex> d; mutex k; atomic<bool> watching{false}, stop{false}; atomic<double> heard{0}; bool installed = false; int n = 0; map<int, function<void(const string*)>> waiting;
    shared_ptr<Duplex> now_() { lock_guard<mutex> g(k); return d; }
    bool there() { return now_() && clk() - heard < 6; }
    void send(const string& s) { auto x = now_(); if (x) x->write(s + "\n"); }
    void hello() { Fit f; send("{\"hello\":" + put({{"os", "\"windows\""}, {"natural", "false"}, {"screen", list({f.w, f.h})}, {"area", list({f.ox, f.oy, f.w * f.s, f.h * f.s})}, {"ax", "true"}, {"installed", installed ? "true" : "false"}, {"version", "1"}}) + "}"); }
    static wstring port() {
        wstring r; HDEVINFO s = SetupDiGetClassDevsW(&GUID_DEVCLASS_PORTS, 0, 0, DIGCF_PRESENT); SP_DEVINFO_DATA i = {sizeof i}; wchar_t b[512];
        for (DWORD k = 0; s != INVALID_HANDLE_VALUE && SetupDiEnumDeviceInfo(s, k, &i); k++) { if (!SetupDiGetDeviceInstanceIdW(s, &i, b, 512, 0) || !wcsstr(b, L"VID_38EB&PID_0006")) continue; HKEY h = SetupDiOpenDevRegKey(s, &i, DICS_FLAG_GLOBAL, 0, DIREG_DEV, KEY_READ); DWORD n = sizeof b; if (h != INVALID_HANDLE_VALUE) { if (RegQueryValueExW(h, L"PortName", 0, 0, (BYTE*)b, &n) == 0) r = b; RegCloseKey(h); } }
        if (s != INVALID_HANDLE_VALUE) SetupDiDestroyDeviceInfoList(s); return r;
    }
    /// The box shows up as a second screen: it has to show the same as the first one. Only when there are exactly these two.
    static void mirror() { int n = 0; bool box = false; DISPLAY_DEVICEW a = {sizeof a}; for (DWORD i = 0; EnumDisplayDevicesW(0, i, &a, 0); i++) if (a.StateFlags & DISPLAY_DEVICE_ATTACHED_TO_DESKTOP) { n++; DISPLAY_DEVICEW m = {sizeof m}; for (DWORD j = 0; EnumDisplayDevicesW(a.DeviceName, j, &m, 0); j++) if (wcsstr(m.DeviceID, L"AUS24B2")) box = true; } if (n == 2 && box) SetDisplayConfig(0, 0, 0, 0, SDC_TOPOLOGY_CLONE | SDC_APPLY); }
    void start() {
        thread([this] { CoInitializeEx(0, COINIT_MULTITHREADED); while (!stop) { wstring p = port(); HANDLE h = p.empty() ? INVALID_HANDLE_VALUE : CreateFileW((L"\\\\.\\" + p).c_str(), GENERIC_READ | GENERIC_WRITE, 0, 0, OPEN_EXISTING, FILE_FLAG_OVERLAPPED, 0); if (h == INVALID_HANDLE_VALUE) { Sleep(1000); continue; }
                DCB c = {sizeof c}; GetCommState(h, &c); c.BaudRate = 115200; c.ByteSize = 8; c.Parity = NOPARITY; c.StopBits = ONESTOPBIT; c.fBinary = 1; c.fOutxCtsFlow = c.fOutxDsrFlow = c.fOutX = c.fInX = c.fNull = 0; c.fDtrControl = DTR_CONTROL_ENABLE; c.fRtsControl = RTS_CONTROL_ENABLE; SetCommState(h, &c); COMMTIMEOUTS t = {MAXDWORD, MAXDWORD, 1000, 0, 0}; SetCommTimeouts(h, &t); PurgeComm(h, PURGE_RXCLEAR | PURGE_TXCLEAR);
                auto x = make_shared<Duplex>(h); { lock_guard<mutex> g(k); d = x; } send(""); mirror(); hello(); if (installed) thread([this] { Sleep(3000); if (there()) for (string m : {"{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2025-06-18\",\"capabilities\":{},\"clientInfo\":{\"name\":\"KVMBox\",\"version\":\"1\"}}}", "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/list\"}"}) { Obj o; obj(m, o); mcp(m, o, [](const string&) {}); } }).detach();  // kept for agents that start before the box is plugged in
                Lines L; vector<char> b(65536); int m; while (!stop && (m = x->read(b.data(), 65536)) >= 0) for (auto& l : L.add(b.data(), m)) { Obj o; if (obj(l, o)) { heard = clk(); got(o); } }
                { lock_guard<mutex> g(k); d = 0; } watching = false; drop(); } }).detach();
        thread([this] { CoInitializeEx(0, COINIT_MULTITHREADED); double last = 0; while (!stop) { if (now_() && (watching || clk() - last > 1.5)) { last = clk(); send("{\"now\":" + now() + "}"); } Sleep(watching ? 30 : 200); } }).detach();
    }
    void drop() { map<int, function<void(const string*)>> w; { lock_guard<mutex> g(k); swap(w, waiting); } for (auto& p : w) p.second(0); }
    void got(const Obj& m) {
        if (!get(m, "hello").empty()) { drop(); hello(); return; }
        string w = get(m, "watch"), i = get(m, "mcp"); if (!w.empty()) { watching = w == "true"; if (!watching) thread([this] { Sleep(600); if (!watching) clip.back(); }).detach(); return; }
        if (!i.empty()) { function<void(const string*)> f; { lock_guard<mutex> g(k); auto p = waiting.find(stoi(i)); if (p != waiting.end()) { f = p->second; waiting.erase(p); } } string r = get(m, "r"); if (r == "null") r = ""; if (f) f(&r); return; }
        string ask = unq(get(m, "ask")), id = get(m, "id"); if (ask.empty() || id.empty()) return;
        thread([this, m, ask, id] { CoInitializeEx(0, COINIT_MULTITHREADED); string r = "null"; if (ask == "now") r = now(); else if (ask == "tree") r = tree(); else if (ask == "clip") r = clip.put(unq(get(m, "text"))) ? "true" : "false"; else if (ask == "open") r = find(unq(get(m, "name"))); else if (ask == "wins") r = wins({"WeChat", "Weixin", "微信"}); send("{\"id\":" + id + ",\"data\":" + r + "}"); CoUninitialize(); }).detach();
    }
    /// An agent's message goes to the box as it is. What the box said about itself is kept, so that an agent may start before the box is plugged in.
    void mcp(const string& raw, const Obj& m, function<void(const string&)> back) {
        string how = unq(get(m, "method")), id = get(m, "id"); bool first = how == "initialize" || how == "tools/list"; wstring keep = dir() + L"\\mcp-" + (how == "initialize" ? L"initialize" : L"tools") + L".json";
        auto lost = [=](const string& why) { if (id.empty()) return; string s; Obj o; if (first && load(keep, s) && obj(s, o)) { set_(o, "id", id); back(put(o)); return; } back(how == "tools/call" ? "{\"jsonrpc\":\"2.0\",\"id\":" + id + ",\"result\":{\"isError\":true,\"content\":[{\"type\":\"text\",\"text\":" + q(why) + "}]}}" : "{\"jsonrpc\":\"2.0\",\"id\":" + id + ",\"error\":{\"code\":-32000,\"message\":" + q(why) + "}}"); };
        if (!there()) { lost("没找到键鼠盒子：看看它的 USB 线插好没有。"); return; }
        int i; { lock_guard<mutex> g(k); i = ++n; waiting[i] = [=](const string* r) { if (!r) { lost("盒子中途断开了，这一步做没做完不知道。先 look 看一眼，再决定要不要重做。"); return; } if (r->empty()) return; if (first) store(keep, *r); back(*r); }; } send("{\"mcp\":" + to_string(i) + ",\"m\":" + raw + "}");
    }
    static wstring name() { DWORD s = 0; ProcessIdToSessionId(GetCurrentProcessId(), &s); return L"\\\\.\\pipe\\KVMBox-" + to_wstring(s); }
    void door() { thread([this] { while (true) { HANDLE h = CreateNamedPipeW(name().c_str(), PIPE_ACCESS_DUPLEX | FILE_FLAG_OVERLAPPED, PIPE_REJECT_REMOTE_CLIENTS, PIPE_UNLIMITED_INSTANCES, 1 << 20, 1 << 16, 0, 0); if (h == INVALID_HANDLE_VALUE) { Sleep(1000); continue; } OVERLAPPED o = {}; o.hEvent = CreateEventW(0, 1, 0, 0); DWORD d; bool ok = ConnectNamedPipe(h, &o) || GetLastError() == ERROR_PIPE_CONNECTED || (GetLastError() == ERROR_IO_PENDING && GetOverlappedResult(h, &o, &d, TRUE)); CloseHandle(o.hEvent); if (!ok) { CloseHandle(h); continue; }
            auto x = make_shared<Duplex>(h); thread([this, x] { Lines L; vector<char> b(65536); int m; while ((m = x->read(b.data(), 65536)) > 0) for (auto& l : L.add(b.data(), m)) { Obj o; if (obj(l, o)) mcp(l, o, [x](const string& r) { x->write(r + "\n"); }); } }).detach(); } }).detach(); }
} line;

static bool run(const wstring& cmd, DWORD wait, const wchar_t* at = 0) { STARTUPINFOW s = {sizeof s}; PROCESS_INFORMATION p; wstring c = cmd; if (!CreateProcessW(0, &c[0], 0, 0, 0, CREATE_NO_WINDOW, 0, at, &s, &p)) return false; DWORD r = 0; if (wait) { if (WaitForSingleObject(p.hProcess, wait) != WAIT_OBJECT_0) { TerminateProcess(p.hProcess, 1); r = 1; } else GetExitCodeProcess(p.hProcess, &r); } CloseHandle(p.hProcess); CloseHandle(p.hThread); return r == 0; }

static int bridge() {
    HANDLE h = INVALID_HANDLE_VALUE; for (int i = 0; i < 100 && h == INVALID_HANDLE_VALUE; i++) { h = CreateFileW(Line::name().c_str(), GENERIC_READ | GENERIC_WRITE, 0, 0, OPEN_EXISTING, FILE_FLAG_OVERLAPPED, 0); if (h == INVALID_HANDLE_VALUE) { if (!i) run(L"\"" + (there(home()) ? home() : self()) + L"\" quiet", 0); Sleep(100); } }
    if (h == INVALID_HANDLE_VALUE) return 1; Duplex d(h); HANDLE in = GetStdHandle(STD_INPUT_HANDLE), out = GetStdHandle(STD_OUTPUT_HANDLE);
    thread([&] { vector<char> b(65536); int n; DWORD w; while ((n = d.read(b.data(), 65536)) > 0) { for (int i = 0; i < n; i += w) if (!WriteFile(out, b.data() + i, n - i, &w, 0)) break; } ExitProcess(0); }).detach();
    Lines L; vector<char> b(65536); DWORD n; while (ReadFile(in, b.data(), 65536, &n, 0) && n) for (auto& l : L.add(b.data(), n)) if (l.size() > 1) d.write(l + "\n"); Sleep(1000); ExitProcess(0);
}

/// The agents on this computer get the box as an MCP server called "kvm". Only those that are here; what else stands in their files stays as it is.
static vector<string> agents(const wstring& h, const wstring& roam, const wstring& me) {
    vector<string> done; auto keep = [](const wstring& p) { CopyFileW(p.c_str(), (p + L".before-kvm").c_str(), TRUE); };
    auto json = [&](const wstring& p) { string s; Obj o, m; bool had = load(p, s) && ws(s, 0) < s.size(); if (had && s.compare(0, 3, "\xEF\xBB\xBF") == 0) s.erase(0, 3); if (had && !obj(s, o)) return false; if (had) keep(p); string t = get(o, "mcpServers"); if (!t.empty() && !obj(t, m)) return false; set_(m, "kvm", "{\"command\": " + q(U(me)) + ", \"args\": [\"mcp\"]}"); set_(o, "mcpServers", put(m, "    ")); return store(p, put(o, "  ")); };
    if (there(h + L"\\.claude.json") || there(h + L"\\.claude")) { wstring c = L"cmd /s /c \"set \"PATH=%USERPROFILE%\\.local\\bin;%PATH%\" & claude mcp remove --scope user kvm & claude mcp add --scope user kvm -- \"" + me + L"\" mcp\""; if (run(c, 25000) || json(h + L"\\.claude.json")) done.push_back("Claude Code"); }
    if (there(roam + L"\\Claude") && json(roam + L"\\Claude\\claude_desktop_config.json")) done.push_back("Claude");
    if (there(h + L"\\.codex")) { wstring p = h + L"\\.codex\\config.toml"; string s; if (load(p, s)) keep(p); string add = "[mcp_servers.kvm]\ncommand = '" + U(me) + "'\nargs = [\"mcp\"]\n"; size_t i = s.find("[mcp_servers.kvm]"); if (i != string::npos && (!i || s[i - 1] == '\n')) { size_t e = s.find("\n[", i); s = s.substr(0, i) + add + (e == string::npos ? "" : s.substr(e)); } else s += (s.empty() ? "" : s.back() == '\n' ? "\n" : "\n\n") + add; if (store(p, s)) done.push_back("Codex"); }
    if (there(h + L"\\.cursor") && json(h + L"\\.cursor\\mcp.json")) done.push_back("Cursor");
    if (there(h + L"\\.gemini") && json(h + L"\\.gemini\\settings.json")) done.push_back("Gemini CLI");
    if (there(h + L"\\.codeium\\windsurf") && json(h + L"\\.codeium\\windsurf\\mcp_config.json")) done.push_back("Windsurf");
    return done;
}
static int dialog(const wchar_t* head, const wstring& text, const wchar_t* yes, const wchar_t* no) {
    TASKDIALOG_BUTTON b[] = {{100, yes}, {101, no}}; TASKDIALOGCONFIG c = {}; c.cbSize = sizeof c; c.hInstance = GetModuleHandleW(0); c.dwFlags = TDF_ALLOW_DIALOG_CANCELLATION | TDF_SIZE_TO_CONTENT; c.pszWindowTitle = L"KVM 盒子"; c.pszMainInstruction = head; c.pszContent = text.c_str(); c.cButtons = no ? 2 : 1; c.pButtons = b; c.nDefaultButton = 100;
    c.pfCallback = [](HWND w, UINT m, WPARAM, LPARAM, LONG_PTR) -> HRESULT { if (m == TDN_CREATED) { SetWindowPos(w, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE); SetForegroundWindow(w); } return S_OK; }; int r = 0; TaskDialogIndirect(&c, &r, 0, 0); return r;
}

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int) {
    int n; LPWSTR* a = CommandLineToArgvW(GetCommandLineW(), &n); wstring how = n > 1 ? a[1] : L""; CoInitializeEx(0, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
    if (how == L"mcp") return bridge(); if (how == L"register" && n > 3) { agents(a[2], wstring(a[2]) + L"\\AppData\\Roaming", a[3]); return 0; }
    thread([] { CoInitializeEx(0, COINIT_MULTITHREADED); CoCreateInstance(__uuidof(CUIAutomation), 0, CLSCTX_INPROC_SERVER, __uuidof(IUIAutomation), (void**)&UI); Sleep(INFINITE); }).detach();
    line.installed = _wcsicmp(self().c_str(), home().c_str()) == 0; HANDLE m = CreateMutexW(0, 0, L"Local\\KVMBox"); if (line.installed) { if (WaitForSingleObject(m, 8000) == WAIT_TIMEOUT) return 0; line.door(); } line.start();
    if (!line.installed) {
        int r = dialog(L"让 AI 用这个盒子操作这台电脑", L"同意后会做这几件事：\n\n•  装一个小程序，开机自动运行。它告诉 AI 屏幕上有哪些按钮，帮 AI 打中文。\n•  把盒子接到这台电脑上的 AI：Claude Code、Claude、Codex、Cursor、Gemini CLI、Windsurf，有哪个接哪个。\n\nAI 能看到屏幕，也能用键盘鼠标。你一碰鼠标键盘，它就停。发送、删除、付款要你先同意。\n\n装好后不再弹窗口。在 AI 里新开一个对话，直接说要做什么。", L"同意并安装", L"以后再说");
        if (r != 100) { line.send("{\"later\":true}"); Sleep(300); return 0; }
        CreateDirectoryW(dir().c_str(), 0); if (there(home())) { run(L"taskkill /f /fi \"PID ne " + to_wstring(GetCurrentProcessId()) + L"\" /im KVMBox.exe", 5000); Sleep(300); }
        if (!CopyFileW(self().c_str(), home().c_str(), FALSE)) { dialog(L"没装上", L"文件写不进 " + dir(), L"好", 0); return 1; } SetFileAttributesW(home().c_str(), FILE_ATTRIBUTE_NORMAL);
        wstring v = L"\"" + home() + L"\" quiet"; RegSetKeyValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Run", L"KVMBox", REG_SZ, v.c_str(), (DWORD)(v.size() + 1) * 2);
        string who; for (auto& s : agents(folder(FOLDERID_Profile), folder(FOLDERID_RoamingAppData), home())) who += (who.empty() ? "" : "、") + s;
        line.send("{\"bye\":true}"); Sleep(300); line.stop = true; line.d = 0; run(v, 0, dir().c_str());
        if (who.empty()) dialog(L"装好了，还要接上你的 AI", L"这台电脑上没找到认识的 AI。把下面这行填成它的 MCP 命令：\n\n" + home() + L" mcp", L"好", 0); return 0;  // only when something is left to do
    }
    if (how != L"quiet") dialog(L"已经装好了", L"KVMBox 在后台运行，不用再打开。", L"好", 0); else { Sleep(4000); line.send("{\"ejected\":true}"); }
    Sleep(INFINITE); return 0;
}
