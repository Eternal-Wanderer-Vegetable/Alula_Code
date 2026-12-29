// Native test client for the Windows editor. Run with the editor focused.
// cl /std:c++17 /EHsc windows-popup-ranges.cpp ole32.lib user32.lib oleaut32.lib
#include <windows.h>
#include <UIAutomation.h>
#include <wrl/client.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

using Microsoft::WRL::ComPtr;

static int Probe(DWORD pid, bool extended) {
  ComPtr<IUIAutomation> ui;
  if (FAILED(CoCreateInstance(CLSID_CUIAutomation, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&ui)))) {
    return 2;
  }
  // Query the Flutter view first so the engine publishes its semantics tree.
  ComPtr<IUIAutomationElement> editor;
  HWND window = nullptr;
  for (int i = 0; i < 40; ++i) {
    Sleep(100);
    DWORD foreground = 0;
    HWND top = GetForegroundWindow();
    GetWindowThreadProcessId(top, &foreground);
    if (foreground != pid) continue;
    if (top != window) {
      window = top;
      HWND view = FindWindowExW(window, nullptr, L"FLUTTERVIEW", nullptr);
      ComPtr<IUIAutomationElement> root;
      if (!view || FAILED(ui->ElementFromHandle(view, &root))) return 3;
    }
    int owner = 0;
    CONTROLTYPEID role = 0;
    if (SUCCEEDED(ui->GetFocusedElement(&editor)) && editor &&
        SUCCEEDED(editor->get_CurrentProcessId(&owner)) &&
        static_cast<DWORD>(owner) == pid &&
        SUCCEEDED(editor->get_CurrentControlType(&role)) &&
        role == UIA_EditControlTypeId) {
      break;
    }
    editor.Reset();
  }
  if (!editor) {
    std::fprintf(stderr, "No focused editor in process %lu\n", pid);
    return 3;
  }
  ComPtr<IUIAutomationLegacyIAccessiblePattern> legacy;
  BSTR value = nullptr;
  bool readable = SUCCEEDED(editor->GetCurrentPatternAs(
                      UIA_LegacyIAccessiblePatternId, IID_PPV_ARGS(&legacy))) &&
                  legacy && SUCCEEDED(legacy->get_CurrentValue(&value)) &&
                  SysStringLen(value) != 0;
  SysFreeString(value);
  if (!readable) {
    std::fprintf(stderr, "Editor must expose non-empty text via MSAA\n");
    return 3;
  }

  std::vector<ComPtr<IUIAutomationTextRangeArray>> selections;
  std::vector<ComPtr<IUIAutomationTextRange>> documents;
  for (int i = 0; i < 300; ++i) {
    ComPtr<IUIAutomationTextPattern> text;
    HRESULT hr = editor->GetCurrentPatternAs(UIA_TextPatternId,
                                             IID_PPV_ARGS(&text));
    if (FAILED(hr) || static_cast<bool>(text) != extended) {
      std::fprintf(stderr, "Unexpected TextPattern (%08lx, %d)\n", hr, !!text);
      return 4;
    }
    if (!text) continue;
    ComPtr<IUIAutomationTextRangeArray> selection;
    ComPtr<IUIAutomationTextRange> document;
    if (FAILED(text->GetSelection(&selection)) || !selection ||
        FAILED(text->get_DocumentRange(&document)) || !document) {
      return 5;
    }
    selections.push_back(selection);
    documents.push_back(document);
  }
  // Keep the ranges alive across the next modal transition, then release them.
  std::printf("ready: 300 requests, %zu selections and %zu documents\n",
              selections.size(), documents.size());
  std::fflush(stdout);
  for (int i = 0; i < 200; ++i) {
    DWORD owner = 0;
    GetWindowThreadProcessId(window, &owner);
    if (owner != pid) return 7;
    DWORD_PTR result = 0;
    if (!SendMessageTimeoutW(window, WM_NULL, 0, 0, SMTO_BLOCK, 500, &result)) {
      std::fprintf(stderr, "Window unresponsive for 500 ms\n");
      return 6;
    }
    Sleep(50);
  }
  return 0;
}

int main(int argc, char** argv) {
  if (argc < 2 || argc > 3 || (argc == 3 && std::strcmp(argv[2], "--extended"))) {
    std::fprintf(stderr, "Usage: windows-popup-ranges PID [--extended]\n");
    return 1;
  }
  if (FAILED(CoInitializeEx(nullptr, COINIT_MULTITHREADED))) return 2;
  const DWORD pid = std::strtoul(argv[1], nullptr, 10);
  int result = pid ? Probe(pid, argc == 3) : 1;
  CoUninitialize();
  return result;
}
