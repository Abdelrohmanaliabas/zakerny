#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <mmsystem.h>

#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {

constexpr UINT kTrayIconId = 1001;
constexpr UINT kWmTrayIcon = WM_APP + 1;

constexpr UINT kIdmTrayOpen = 2001;
constexpr UINT kIdmTrayStopAudio = 2002;
constexpr UINT kIdmTrayPlayDhikr = 2003;
constexpr UINT kIdmTrayShowVerse = 2004;
constexpr UINT kIdmTrayExit = 2005;
constexpr UINT_PTR kShowFallbackTimerId = 3001;

constexpr const wchar_t kAutoStartRegKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr const wchar_t kAutoStartValueName[] = L"Zakerny";

std::wstring Utf8ToWide(const std::string& input) {
  if (input.empty()) {
    return L"";
  }
  const int required = ::MultiByteToWideChar(
      CP_UTF8, 0, input.data(), static_cast<int>(input.size()), nullptr, 0);
  if (required <= 0) {
    return L"";
  }
  std::wstring output(static_cast<size_t>(required), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, input.data(), static_cast<int>(input.size()),
                        output.data(), required);
  return output;
}

template <size_t N>
void CopyTruncatedWide(wchar_t (&dest)[N], const std::wstring& src) {
  if constexpr (N == 0) {
    return;
  } else {
    constexpr size_t max_chars = N - 1;
    if (src.size() <= max_chars) {
      ::wcsncpy_s(dest, N, src.c_str(), _TRUNCATE);
    } else {
      std::wstring trimmed = src.substr(0, max_chars - 1) + L"\u2026";
      ::wcsncpy_s(dest, N, trimmed.c_str(), _TRUNCATE);
    }
  }
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             bool start_minimized)
    : project_(project), start_minimized_(start_minimized) {}

FlutterWindow::~FlutterWindow() { RemoveTrayIcon(); }

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  restore_window_msg_ =
      ::RegisterWindowMessageW(L"ZakernyRestoreWindowMessage");
  taskbar_created_msg_ = ::RegisterWindowMessageW(L"TaskbarCreated");

  RECT frame = GetClientArea();

  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetupDesktopChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  AddTrayIcon();

  if (!start_minimized_) {
    flutter_controller_->engine()->SetNextFrameCallback([&]() {
      if (HWND hwnd = this->GetHandle()) {
        ::KillTimer(hwnd, kShowFallbackTimerId);
      }
      this->Show();
      this->SendTrayActionToDart("window_visibility", "visible");
    });
    if (HWND hwnd = GetHandle()) {
      ::SetTimer(hwnd, kShowFallbackTimerId, 1500, nullptr);
    }
    flutter_controller_->ForceRedraw();
  } else {
    needs_surface_refresh_ = true;
    SendTrayActionToDart("window_visibility", "hidden");
  }

  return true;
}

void FlutterWindow::OnDestroy() {
  if (HWND hwnd = GetHandle()) {
    ::KillTimer(hwnd, kShowFallbackTimerId);
  }
  RemoveTrayIcon();
  desktop_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::SetupDesktopChannel() {
  desktop_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.zakerny.app/windows_desktop",
          &flutter::StandardMethodCodec::GetInstance());

  desktop_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& method = call.method_name();
        const auto* args =
            std::get_if<flutter::EncodableMap>(call.arguments());

        if (method == "setMinimizeToTray") {
          bool enabled = true;
          if (args) {
            auto it = args->find(flutter::EncodableValue("enabled"));
            if (it != args->end()) {
              if (const auto* val = std::get_if<bool>(&it->second)) {
                enabled = *val;
              }
            }
          }
          minimize_to_tray_ = enabled;
          result->Success(flutter::EncodableValue(minimize_to_tray_));
        } else if (method == "setAutoStart") {
          bool enabled = false;
          if (args) {
            auto it = args->find(flutter::EncodableValue("enabled"));
            if (it != args->end()) {
              if (const auto* val = std::get_if<bool>(&it->second)) {
                enabled = *val;
              }
            }
          }
          const bool ok = SetAutoStartEnabled(enabled);
          result->Success(flutter::EncodableValue(ok));
        } else if (method == "isAutoStartEnabled") {
          result->Success(flutter::EncodableValue(IsAutoStartEnabled()));
        } else if (method == "restoreWindow") {
          RestoreFromTray();
          result->Success(flutter::EncodableValue(true));
        } else if (method == "isWindowVisible") {
          HWND hwnd = GetHandle();
          const bool visible =
              hwnd != nullptr && ::IsWindowVisible(hwnd) != FALSE;
          result->Success(flutter::EncodableValue(visible));
        } else if (method == "showBalloonNotification") {
          std::string title;
          std::string body;
          std::string payload;
          bool silent = false;
          if (args) {
            if (auto it = args->find(flutter::EncodableValue("title"));
                it != args->end()) {
              if (const auto* s = std::get_if<std::string>(&it->second)) {
                title = *s;
              }
            }
            if (auto it = args->find(flutter::EncodableValue("body"));
                it != args->end()) {
              if (const auto* s = std::get_if<std::string>(&it->second)) {
                body = *s;
              }
            }
            if (auto it = args->find(flutter::EncodableValue("payload"));
                it != args->end()) {
              if (const auto* s = std::get_if<std::string>(&it->second)) {
                payload = *s;
              }
            }
            if (auto it = args->find(flutter::EncodableValue("silent"));
                it != args->end()) {
              if (const auto* b = std::get_if<bool>(&it->second)) {
                silent = *b;
              }
            }
          }
          ShowTrayBalloon(Utf8ToWide(title), Utf8ToWide(body), payload, silent);
          result->Success(flutter::EncodableValue(true));
        } else if (method == "playBackgroundAudio") {
          std::string path;
          if (args) {
            if (auto it = args->find(flutter::EncodableValue("path"));
                it != args->end()) {
              if (const auto* s = std::get_if<std::string>(&it->second)) {
                path = *s;
              }
            }
          }
          const bool ok = PlayBackgroundAudio(Utf8ToWide(path));
          result->Success(flutter::EncodableValue(ok));
        } else if (method == "stopBackgroundAudio") {
          StopBackgroundAudio();
          result->Success(flutter::EncodableValue(true));
        } else if (method == "exitApp") {
          StopBackgroundAudio();
          force_quit_ = true;
          RemoveTrayIcon();
          if (HWND hwnd = GetHandle()) {
            ::DestroyWindow(hwnd);
          } else {
            ::PostQuitMessage(0);
          }
          result->Success(flutter::EncodableValue(true));
        } else {
          result->NotImplemented();
        }
      });
}

void FlutterWindow::AddTrayIcon() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr || tray_added_) {
    return;
  }

  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(NOTIFYICONDATAW);
  nid.hWnd = hwnd;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  nid.uCallbackMessage = kWmTrayIcon;
  nid.hIcon = static_cast<HICON>(::LoadImageW(
      ::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
      ::GetSystemMetrics(SM_CXSMICON), ::GetSystemMetrics(SM_CYSMICON),
      LR_SHARED));
  CopyTruncatedWide(
      nid.szTip,
      L"\u0630\u0643\u0631\u0646\u064a - \u0645\u0648\u0627\u0642\u064a\u062a \u0627\u0644\u0635\u0644\u0627\u0629 \u0648\u0627\u0644\u0623\u0630\u0643\u0627\u0631");

  if (::Shell_NotifyIconW(NIM_ADD, &nid)) {
    nid.uVersion = NOTIFYICON_VERSION_4;
    ::Shell_NotifyIconW(NIM_SETVERSION, &nid);
    tray_added_ = true;
  }
}

void FlutterWindow::RemoveTrayIcon() {
  HWND hwnd = GetHandle();
  if (!tray_added_ || hwnd == nullptr) {
    return;
  }
  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(NOTIFYICONDATAW);
  nid.hWnd = hwnd;
  nid.uID = kTrayIconId;
  ::Shell_NotifyIconW(NIM_DELETE, &nid);
  tray_added_ = false;
}

void FlutterWindow::ShowTrayContextMenu() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) {
    return;
  }

  HMENU menu = ::CreatePopupMenu();
  if (menu == nullptr) {
    return;
  }

  ::AppendMenuW(menu, MF_STRING, kIdmTrayOpen,
                L"\u0641\u062a\u062d \u0630\u0643\u0631\u0646\u064a");
  ::AppendMenuW(
      menu, MF_STRING, kIdmTrayStopAudio,
      L"\u0625\u064a\u0642\u0627\u0641 \u0627\u0644\u0623\u0630\u0627\u0646 / \u0627\u0644\u0635\u0648\u062a");
  ::AppendMenuW(
      menu, MF_STRING, kIdmTrayPlayDhikr,
      L"\u062a\u0634\u063a\u064a\u0644 \u0630\u0643\u0631 \u0635\u0648\u062a\u064a \u0627\u0644\u0622\u0646");
  ::AppendMenuW(
      menu, MF_STRING, kIdmTrayShowVerse,
      L"\u0625\u0638\u0647\u0627\u0631 \u0622\u064a\u0629 \u0642\u0631\u0622\u0646\u064a\u0629 \u0627\u0644\u0622\u0646");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(
      menu, MF_STRING, kIdmTrayExit,
      L"\u062e\u0631\u0648\u062c \u0646\u0647\u0627\u0626\u064a");

  POINT pt{};
  ::GetCursorPos(&pt);
  ::SetForegroundWindow(hwnd);
  ::TrackPopupMenu(menu, TPM_RIGHTALIGN | TPM_BOTTOMALIGN | TPM_RIGHTBUTTON,
                   pt.x, pt.y, 0, hwnd, nullptr);
  ::PostMessageW(hwnd, WM_NULL, 0, 0);
  ::DestroyMenu(menu);
}

void FlutterWindow::RefreshFlutterSurface(bool force_resize_nudge) {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr || !flutter_controller_) {
    return;
  }

  RECT rect = GetClientArea();
  const int width = rect.right - rect.left;
  const int height = rect.bottom - rect.top;
  HWND child = flutter_controller_->view()
                   ? flutter_controller_->view()->GetNativeWindow()
                   : nullptr;

  if (child != nullptr && width > 0 && height > 0) {
    if (force_resize_nudge && height > 1) {
      ::MoveWindow(child, rect.left, rect.top, width, height - 1, FALSE);
    }
    ::MoveWindow(child, rect.left, rect.top, width, height, TRUE);
    ::RedrawWindow(child, nullptr, nullptr,
                   RDW_INVALIDATE | RDW_UPDATENOW | RDW_FRAME);
  }

  flutter_controller_->ForceRedraw();
  ::RedrawWindow(hwnd, nullptr, nullptr,
                 RDW_INVALIDATE | RDW_ALLCHILDREN | RDW_UPDATENOW);
  needs_surface_refresh_ = false;
}

void FlutterWindow::RestoreFromTray() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) {
    return;
  }

  const bool was_hidden = (::IsWindowVisible(hwnd) == FALSE);
  const bool was_iconic = (::IsIconic(hwnd) != FALSE);

  if (::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONULL) == nullptr) {
    HMONITOR primary = ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTOPRIMARY);
    MONITORINFO mi{};
    mi.cbSize = sizeof(MONITORINFO);
    if (::GetMonitorInfoW(primary, &mi)) {
      const int x = mi.rcWork.left + 40;
      const int y = mi.rcWork.top + 40;
      ::SetWindowPos(hwnd, nullptr, x, y, 1280, 720,
                     SWP_NOZORDER | SWP_NOACTIVATE);
      needs_surface_refresh_ = true;
    }
  }

  if (was_iconic) {
    ::ShowWindow(hwnd, SW_RESTORE);
  } else if (::IsZoomed(hwnd)) {
    ::ShowWindow(hwnd, SW_SHOWMAXIMIZED);
  } else {
    ::ShowWindow(hwnd, SW_SHOW);
  }
  ::SetForegroundWindow(hwnd);

  SendTrayActionToDart("window_visibility", "visible");
  RefreshFlutterSurface(was_hidden || was_iconic || needs_surface_refresh_);
}

void FlutterWindow::HideToTray() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) {
    return;
  }
  AddTrayIcon();
  needs_surface_refresh_ = true;
  SendTrayActionToDart("window_visibility", "hidden");
  ::ShowWindow(hwnd, SW_HIDE);
  if (!shown_tray_hint_) {
    shown_tray_hint_ = true;
    ShowTrayBalloon(
        L"\u0630\u0643\u0631\u0646\u064a \u064a\u0639\u0645\u0644 \u0641\u064a \u0627\u0644\u062e\u0644\u0641\u064a\u0629",
        L"\u0633\u064a\u0633\u062a\u0645\u0631 \u0627\u0644\u0623\u0630\u0627\u0646 \u0648\u0627\u0644\u0630\u0643\u0631 \u0627\u0644\u0635\u0648\u062a\u064a \u0648\u0627\u0644\u0622\u064a\u0627\u062a \u0627\u0644\u0642\u0631\u0622\u0646\u064a\u0629 \u062a\u0644\u0642\u0627\u0626\u064a\u0627\u064b.",
        "", true);
  }
}

void FlutterWindow::ShowTrayBalloon(const std::wstring& title,
                                    const std::wstring& body,
                                    const std::string& payload,
                                    bool silent) {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) {
    return;
  }
  AddTrayIcon();
  last_balloon_payload_ = payload;

  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(NOTIFYICONDATAW);
  nid.hWnd = hwnd;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_INFO;
  nid.dwInfoFlags = NIIF_USER | NIIF_LARGE_ICON;
  if (silent) {
    nid.dwInfoFlags |= NIIF_NOSOUND;
  }
  nid.hBalloonIcon = static_cast<HICON>(::LoadImageW(
      ::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
      0, 0, LR_DEFAULTSIZE | LR_SHARED));
  CopyTruncatedWide(nid.szInfoTitle, title);
  CopyTruncatedWide(nid.szInfo, body);

  ::Shell_NotifyIconW(NIM_MODIFY, &nid);
}

bool FlutterWindow::SetAutoStartEnabled(bool enabled) {
  HKEY key = nullptr;
  const LONG open_res = ::RegOpenKeyExW(
      HKEY_CURRENT_USER, kAutoStartRegKey, 0, KEY_SET_VALUE, &key);
  if (open_res != ERROR_SUCCESS) {
    return false;
  }

  bool ok = false;
  if (enabled) {
    wchar_t exe_path[MAX_PATH]{};
    const DWORD len = ::GetModuleFileNameW(nullptr, exe_path, MAX_PATH);
    if (len > 0 && len < MAX_PATH) {
      std::wstring value = L"\"";
      value += exe_path;
      value += L"\" --minimized";
      const DWORD byte_len =
          static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t));
      ok = ::RegSetValueExW(key, kAutoStartValueName, 0, REG_SZ,
                            reinterpret_cast<const BYTE*>(value.c_str()),
                            byte_len) == ERROR_SUCCESS;
    }
  } else {
    const LONG del_res = ::RegDeleteValueW(key, kAutoStartValueName);
    ok = (del_res == ERROR_SUCCESS || del_res == ERROR_FILE_NOT_FOUND);
  }
  ::RegCloseKey(key);
  return ok;
}

bool FlutterWindow::IsAutoStartEnabled() const {
  HKEY key = nullptr;
  const LONG open_res = ::RegOpenKeyExW(
      HKEY_CURRENT_USER, kAutoStartRegKey, 0, KEY_QUERY_VALUE, &key);
  if (open_res != ERROR_SUCCESS) {
    return false;
  }
  DWORD type = 0;
  DWORD size = 0;
  const LONG query_res = ::RegQueryValueExW(
      key, kAutoStartValueName, nullptr, &type, nullptr, &size);
  ::RegCloseKey(key);
  return query_res == ERROR_SUCCESS && (type == REG_SZ || type == REG_EXPAND_SZ);
}

bool FlutterWindow::PlayBackgroundAudio(const std::wstring& file_path) {
  if (file_path.empty()) {
    return false;
  }
  HWND hwnd = GetHandle();
  ::mciSendStringW(L"stop zakerny_bg_audio", nullptr, 0, nullptr);
  ::mciSendStringW(L"close zakerny_bg_audio", nullptr, 0, nullptr);

  const std::wstring open_cmd =
      L"open \"" + file_path + L"\" type mpegvideo alias zakerny_bg_audio";
  if (::mciSendStringW(open_cmd.c_str(), nullptr, 0, nullptr) != 0) {
    return false;
  }
  ::mciSendStringW(L"setaudio zakerny_bg_audio volume to 1000", nullptr, 0,
                   nullptr);
  const std::wstring play_cmd =
      hwnd != nullptr ? L"play zakerny_bg_audio notify"
                      : L"play zakerny_bg_audio";
  if (::mciSendStringW(play_cmd.c_str(), nullptr, 0, hwnd) != 0) {
    ::mciSendStringW(L"close zakerny_bg_audio", nullptr, 0, nullptr);
    return false;
  }
  return true;
}

void FlutterWindow::StopBackgroundAudio() {
  ::mciSendStringW(L"stop zakerny_bg_audio", nullptr, 0, nullptr);
  ::mciSendStringW(L"close zakerny_bg_audio", nullptr, 0, nullptr);
}

void FlutterWindow::SendTrayActionToDart(const std::string& action,
                                         const std::string& payload) {
  if (!desktop_channel_) {
    return;
  }
  flutter::EncodableMap map;
  map[flutter::EncodableValue("action")] = flutter::EncodableValue(action);
  map[flutter::EncodableValue("payload")] = flutter::EncodableValue(payload);
  desktop_channel_->InvokeMethod("onTrayAction",
                                 std::make_unique<flutter::EncodableValue>(map));
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (restore_window_msg_ != 0 && message == restore_window_msg_) {
    RestoreFromTray();
    return 0;
  }
  if (taskbar_created_msg_ != 0 && message == taskbar_created_msg_) {
    tray_added_ = false;
    AddTrayIcon();
    return 0;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_CLOSE:
      if (minimize_to_tray_ && !force_quit_) {
        HideToTray();
        return 0;
      }
      RemoveTrayIcon();
      break;

    case kWmTrayIcon: {
      const UINT event = LOWORD(lparam);
      if (event == WM_LBUTTONUP || event == WM_LBUTTONDBLCLK) {
        RestoreFromTray();
        return 0;
      }
      if (event == WM_RBUTTONUP || event == WM_CONTEXTMENU) {
        ShowTrayContextMenu();
        return 0;
      }
      if (event == NIN_BALLOONUSERCLICK) {
        RestoreFromTray();
        if (!last_balloon_payload_.empty()) {
          SendTrayActionToDart("balloon_clicked", last_balloon_payload_);
        }
        return 0;
      }
      break;
    }

    case WM_COMMAND:
      switch (LOWORD(wparam)) {
        case kIdmTrayOpen:
          RestoreFromTray();
          return 0;
        case kIdmTrayStopAudio:
          SendTrayActionToDart("stop_audio");
          return 0;
        case kIdmTrayPlayDhikr:
          SendTrayActionToDart("play_dhikr");
          return 0;
        case kIdmTrayShowVerse:
          SendTrayActionToDart("show_verse");
          return 0;
        case kIdmTrayExit:
          force_quit_ = true;
          RemoveTrayIcon();
          ::DestroyWindow(hwnd);
          return 0;
        default:
          break;
      }
      break;

    case MM_MCINOTIFY:
      if (wparam == MCI_NOTIFY_SUCCESSFUL) {
        ::mciSendStringW(L"close zakerny_bg_audio", nullptr, 0, nullptr);
        SendTrayActionToDart("audio_finished");
      }
      return 0;

    case WM_TIMER:
      if (wparam == kShowFallbackTimerId) {
        ::KillTimer(hwnd, kShowFallbackTimerId);
        if (!start_minimized_ && ::IsWindowVisible(hwnd) == FALSE) {
          this->Show();
          SendTrayActionToDart("window_visibility", "visible");
          RefreshFlutterSurface(true);
        }
        return 0;
      }
      break;

    case WM_SHOWWINDOW:
      if (wparam == TRUE) {
        SendTrayActionToDart("window_visibility", "visible");
        if (needs_surface_refresh_) {
          RefreshFlutterSurface(true);
        }
      }
      break;

    case WM_DISPLAYCHANGE:
    case WM_POWERBROADCAST:
      needs_surface_refresh_ = true;
      if (::IsWindowVisible(hwnd) != FALSE && ::IsIconic(hwnd) == FALSE) {
        RefreshFlutterSurface(true);
      }
      break;

    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
