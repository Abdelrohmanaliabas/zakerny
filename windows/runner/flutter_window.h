#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <shellapi.h>

#include <memory>
#include <string>

#include "win32_window.h"

// A window that hosts the Flutter view and manages the Windows System Tray.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project,
                         bool start_minimized = false);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void SetupDesktopChannel();
  void AddTrayIcon();
  void RemoveTrayIcon();
  void ShowTrayContextMenu();
  void RestoreFromTray();
  void HideToTray();
  void RefreshFlutterSurface(bool force_resize_nudge);
  void ShowTrayBalloon(const std::wstring& title,
                       const std::wstring& body,
                       const std::string& payload,
                       bool silent);
  bool SetAutoStartEnabled(bool enabled);
  bool IsAutoStartEnabled() const;
  bool PlayBackgroundAudio(const std::wstring& file_path);
  void StopBackgroundAudio();
  void SendTrayActionToDart(const std::string& action,
                            const std::string& payload = "");

  flutter::DartProject project_;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      desktop_channel_;

  bool start_minimized_ = false;
  bool minimize_to_tray_ = true;
  bool force_quit_ = false;
  bool tray_added_ = false;
  bool shown_tray_hint_ = false;
  bool needs_surface_refresh_ = false;
  UINT restore_window_msg_ = 0;
  UINT taskbar_created_msg_ = 0;
  std::string last_balloon_payload_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
