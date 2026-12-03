#include "update.h"
#include "bootstrap.h"
#include "observer.h"
#include "update_labels.h"
#include "nl/json.h"
#include <chrono>
#include <future>

namespace nl::proxy::updater {
namespace {
struct UI {
  HMODULE user = LoadLibraryExW(L"user32.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
  HMODULE gdi = LoadLibraryExW(L"gdi32.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
#define NL_UI(lib, fn) decltype(&::fn) fn = lib ? reinterpret_cast<decltype(fn)>(GetProcAddress(lib, #fn)) : nullptr
  NL_UI(user, DialogBoxIndirectParamW);
  NL_UI(user, EndDialog);
  NL_UI(user, SetWindowLongPtrW);
  NL_UI(user, GetWindowLongPtrW);
  NL_UI(user, SetDlgItemTextW);
  NL_UI(user, GetDlgItem);
  NL_UI(user, EnableWindow);
  NL_UI(user, SetTimer);
  NL_UI(user, KillTimer);
  NL_UI(user, SetThreadDpiAwarenessContext);
  NL_UI(user, GetForegroundWindow);
  NL_UI(user, GetWindowThreadProcessId);
  NL_UI(gdi, CreateSolidBrush);
  NL_UI(gdi, DeleteObject);
  NL_UI(gdi, SetBkColor);
  NL_UI(gdi, SetTextColor);
#undef NL_UI
  bool ok() const {
    return DialogBoxIndirectParamW && EndDialog && SetWindowLongPtrW && GetWindowLongPtrW && SetDlgItemTextW &&
           GetDlgItem && EnableWindow && SetTimer && KillTimer && CreateSolidBrush && DeleteObject && SetBkColor &&
           SetTextColor;
  }
};
const UI& api() {
  static const UI ui;
  return ui;
}
std::wstring wide(std::string_view s) {
  if (s.empty()) return {};
  const int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s.data(), static_cast<int>(s.size()), nullptr, 0);
  if (!n) return L"?";
  std::wstring w(n, 0);
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s.data(), static_cast<int>(s.size()), w.data(), n);
  return w;
}
// A standard dialog template uses font-relative units. Windows supplies keyboard navigation and high-DPI layout.
struct Layout {
  std::vector<WORD> words;
  void dword(DWORD v) {
    words.push_back(LOWORD(v));
    words.push_back(HIWORD(v));
  }
  void text(const std::wstring& s) {
    for (auto c : s) words.push_back(c);
    words.push_back(0);
  }
  void control(WORD id, WORD cls, WORD x, WORD y, WORD w, WORD h, DWORD style, const std::wstring& label) {
    if (words.size() % 2) words.push_back(0);
    dword(WS_CHILD | WS_VISIBLE | style);
    dword(0);
    words.insert(words.end(), {x, y, w, h, id, 0xffff, cls});
    text(label);
    words.push_back(0);
  }
};
constexpr WORD message_id = 100, install_id = 101, page_id = 102;
struct Dialog {
  json::Value labels;
  Review reviewed;
  bool online = false;
  std::future<Review> work;
  bool installing = false, withdrawing = false;
  std::string previous;
  HBRUSH brush{};
  ~Dialog() {
    if (brush) api().DeleteObject(brush);
  }
  std::string label(const char* key) const { return labels.find(key)->as_string(); }
  void show(HWND h, std::string text) {
    if (!previous.empty()) text += "\r\n\r\n" + label("previous") + " " + previous;
    api().SetDlgItemTextW(h, message_id, wide(text).c_str());
  }
  void buttons(HWND h, bool installable, bool page) {
    api().EnableWindow(api().GetDlgItem(h, install_id), installable);
    api().EnableWindow(api().GetDlgItem(h, page_id), page);
  }
  void tick(HWND h) {
    if (!work.valid() || work.wait_for(std::chrono::seconds(0)) != std::future_status::ready) return;
    reviewed = work.get();
    if (installing) {
      show(h, withdrawing ? label("withdrawn") : label("ready"));
      buttons(h, false, reviewed.record.has_value());
      api().SetDlgItemTextW(h, IDCANCEL, wide(label("close")).c_str());
      api().EnableWindow(api().GetDlgItem(h, IDCANCEL), TRUE);
      return;
    }
    if (!reviewed.record) {
      show(h, label("none"));
      return;
    }
    const auto& r = *reviewed.record;
    std::string info =
        label("installed") + " " + reviewed.installed + "     " + label("offered") + " " + r.version + "\r\n";
    for (std::size_t i = 0; i < 2; ++i)
      info += "\r\nbin\\win64\\" + std::string(update::names[i]) + ".dll     " + std::to_string(r.files[i].size) + " " +
              label("bytes");
    info += "\r\n\r\n" + label("signed") + " " + r.key + "\r\n" +
            (reviewed.source == update::package_source ? label("frompackage") : label("fromgithub")) + "\r\n\r\n";
    if (reviewed.pending || reviewed.again) {
      // The same button withdraws a waiting approval, or installs a version rolled back here before, deliberately.
      show(h, info + (reviewed.pending ? label("waiting") : label("again")));
      api().SetDlgItemTextW(h, install_id, wide(reviewed.pending ? label("withdraw") : label("reinstall")).c_str());
      buttons(h, true, true);
      return;
    }
    if (reviewed.message.empty())
      info += label("explain");
    else if (r.disabled)
      info += label("disabled");
    else if (reviewed.message == "The installed loader is already up to date.")
      info += label("current");
    else
      info += label("stopped") + " " + reviewed.message;
    show(h, info);
    buttons(h, reviewed.message.empty(), true);
  }
};
INT_PTR CALLBACK proc(HWND h, UINT msg, WPARAM w, LPARAM l) noexcept {
  const auto& u = api();
  auto* d = reinterpret_cast<Dialog*>(u.GetWindowLongPtrW(h, DWLP_USER));
  try {
    if (msg == WM_INITDIALOG) {
      d = reinterpret_cast<Dialog*>(l);
      u.SetWindowLongPtrW(h, DWLP_USER, l);
      d->buttons(h, false, false);
      d->show(h, d->label("checking"));
      if (!u.SetTimer(h, 1, 100, nullptr)) throw std::runtime_error("The review window timer could not be created.");
      d->work = std::async(std::launch::async, [online = d->online] { return review(online); });
      return TRUE;
    }
    if (!d) return FALSE;
    switch (msg) {
      case WM_CTLCOLORDLG:
      case WM_CTLCOLORSTATIC:
        u.SetBkColor(reinterpret_cast<HDC>(w), RGB(30, 32, 36));
        u.SetTextColor(reinterpret_cast<HDC>(w), RGB(239, 242, 245));
        return reinterpret_cast<INT_PTR>(d->brush);
      case WM_TIMER:
        d->tick(h);
        return TRUE;
      case WM_CLOSE:
        if (!d->installing || !d->work.valid()) u.EndDialog(h, IDCANCEL);
        return TRUE;
      case WM_COMMAND:
        if (LOWORD(w) == IDCANCEL) {
          if (!d->installing || !d->work.valid()) u.EndDialog(h, IDCANCEL);
          return TRUE;
        }
        if (LOWORD(w) == page_id && d->reviewed.record) {
          open_page(d->reviewed);
          return TRUE;
        }
        if (LOWORD(w) == install_id && !d->installing && d->reviewed.record &&
            (d->reviewed.message.empty() || d->reviewed.pending || d->reviewed.again)) {
          d->installing = true;
          d->withdrawing = d->reviewed.pending;
          d->buttons(h, false, false);
          d->show(h, d->withdrawing ? d->label("checking") : d->label("downloading"));
          u.EnableWindow(u.GetDlgItem(h, IDCANCEL), FALSE);
          d->work = std::async(std::launch::async, [r = d->reviewed] {
            if (r.pending)
              withdraw();
            else
              install(r, r.again);
            return r;
          });
          return TRUE;
        }
        return FALSE;
      case WM_DESTROY:
        u.KillTimer(h, 1);
        return TRUE;
    }
  } catch (const std::exception& e) {
    log(g_bootstrap.root, e.what());
    if (d) {
      d->buttons(h, false, d->reviewed.record.has_value());
      d->show(h, d->label("stopped") + " " + e.what());
      u.EnableWindow(u.GetDlgItem(h, IDCANCEL), TRUE);
      u.SetDlgItemTextW(h, IDCANCEL, wide(d->label("close")).c_str());
    }
    return TRUE;
  } catch (...) {
    u.EndDialog(h, IDCANCEL);
  }
  return FALSE;
}
}  // namespace
void window(bool online) {
  const auto& u = api();
  if (!u.ok()) throw std::runtime_error("Windows could not create the loader update window.");
  if (u.SetThreadDpiAwarenessContext) u.SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  const auto all = json::parse(update_labels);
  const auto* lang = all.find(observer::game_language(g_bootstrap.root));
  Dialog d;
  d.online = online;
  d.labels = lang ? *lang : *all.find("en");
  d.brush = u.CreateSolidBrush(RGB(30, 32, 36));
  try {
    d.previous =
        update::WindowsStore(g_bootstrap.root).read("native-loader/updates/last-result.txt", 1024).value_or("");
  } catch (...) {
  }
  Layout t;
  t.dword(WS_POPUP | WS_CAPTION | WS_SYSMENU | DS_CENTER | DS_SETFONT | DS_MODALFRAME);
  // The window answers the player's click in the game's menu, so the game is the foreground application and the
  // window takes the focus from the game. If anything else is in front (a request that did not come from a click
  // in the game), it opens without taking the focus from that application.
  DWORD front = 0;
  if (u.GetForegroundWindow && u.GetWindowThreadProcessId)
    if (const auto window = u.GetForegroundWindow()) u.GetWindowThreadProcessId(window, &front);
  t.dword(WS_EX_APPWINDOW | (front == GetCurrentProcessId() ? 0 : WS_EX_NOACTIVATE));
  t.words.insert(t.words.end(), {4, 0, 0, 390, 202, 0, 0});
  t.text(wide(d.label("title")));
  t.words.push_back(10);
  t.text(L"Segoe UI");
  t.control(message_id, 0x82, 12, 10, 366, 158, SS_LEFT | SS_NOPREFIX, L"");
  t.control(IDCANCEL, 0x80, 295, 172, 82, 21, WS_TABSTOP | BS_DEFPUSHBUTTON, wide(d.label("later")));
  t.control(install_id, 0x80, 12, 172, 145, 21, WS_TABSTOP | WS_DISABLED, wide(d.label("install")));
  t.control(page_id, 0x80, 160, 172, 132, 21, WS_TABSTOP | WS_DISABLED, wide(d.label("page")));
  if (u.DialogBoxIndirectParamW(GetModuleHandleW(nullptr), reinterpret_cast<LPCDLGTEMPLATE>(t.words.data()), nullptr,
                                proc, reinterpret_cast<LPARAM>(&d)) == -1)
    throw std::runtime_error("Windows could not display the update review.");
}
}  // namespace nl::proxy::updater
