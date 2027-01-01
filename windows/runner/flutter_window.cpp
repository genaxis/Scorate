#include "flutter_window.h"

#include <optional>
#include <string>
#include <cwchar>
#include <commdlg.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include "utils.h"

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  flutter::MethodChannel<> files(flutter_controller_->engine()->messenger(),
      "scorate/files", &flutter::StandardMethodCodec::GetInstance());
  files.SetMethodCallHandler([this](const auto& call, auto result) {
    const wchar_t* filter = nullptr;
    const wchar_t* default_name = nullptr;
    std::wstring collection_name;
    const wchar_t* extension = nullptr;
    const auto& method = call.method_name();
    if (method == "cover") {
      filter = L"PNG, JPEG, WebP\0*.png;*.jpg;*.jpeg;*.webp\0\0";
    } else if (method == "saveCalendar") {
      filter = L"iCalendar\0*.ics\0\0";
      default_name = L"Scorate.ics";
      extension = L"ics";
    } else if (method == "saveCollectionMarkdown") {
      filter = L"Markdown\0*.md\0\0";
      default_name = L"Scorate-collection.md";
      extension = L"md";
    } else if (method == "saveCollectionPng") {
      filter = L"PNG\0*.png\0\0";
      const auto* start = std::get_if<int32_t>(call.arguments());
      collection_name = L"Scorate-collection";
      if (start && *start > 1) {
        collection_name += L"-" + std::to_wstring(*start);
      }
      collection_name += L".png";
      default_name = collection_name.c_str();
      extension = L"png";
    } else if (method == "saveTierPng" || method == "saveCardPng") {
      filter = L"PNG\0*.png\0\0";
      default_name = method == "saveTierPng" ? L"Scorate-tier-list.png"
                                             : L"Scorate-card.png";
      extension = L"png";
    } else if (method == "openLibraryCopy" || method == "saveLibraryCopy") {
      filter = L"SQLite\0*.sqlite;*.sqlite3;*.db\0\0";
      if (method == "saveLibraryCopy") {
        default_name = L"Scorate-library.sqlite";
        extension = L"sqlite";
      }
    } else if (method == "saveLibraryJson") {
      filter = L"JSON\0*.json\0\0";
      default_name = L"Scorate-library.json";
      extension = L"json";
    } else if (method == "openLibraryCsv") {
      filter = L"CSV / TSV\0*.csv;*.tsv\0\0";
    } else if (method == "saveLibraryCsv") {
      filter = L"CSV\0*.csv\0\0";
      default_name = L"Scorate-library.csv";
      extension = L"csv";
    } else {
      result->NotImplemented();
      return;
    }
    const bool save = default_name != nullptr;
    wchar_t path[32768] = {};
    OPENFILENAMEW dialog{};
    dialog.lStructSize = sizeof(dialog);
    dialog.hwndOwner = GetHandle();
    dialog.lpstrFilter = filter;
    dialog.lpstrFile = path;
    dialog.nMaxFile = _countof(path);
    dialog.Flags = OFN_NOCHANGEDIR | OFN_EXPLORER |
                   (save ? OFN_PATHMUSTEXIST | OFN_OVERWRITEPROMPT : OFN_FILEMUSTEXIST);
    if (save) {
      wcscpy_s(path, default_name);
      dialog.lpstrDefExt = extension;
    }
    if (save ? GetSaveFileNameW(&dialog) : GetOpenFileNameW(&dialog)) {
      result->Success(flutter::EncodableValue(Utf8FromUtf16(path)));
    } else if (CommDlgExtendedError() != 0) {
      result->Error("file_dialog", "Could not open the file dialog.");
    } else {
      result->Success();
    }
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
