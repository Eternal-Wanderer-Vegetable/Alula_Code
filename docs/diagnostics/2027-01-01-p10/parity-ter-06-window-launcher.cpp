#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <objbase.h>
#include <strsafe.h>
#include <cstdio>

struct Desktop {
    wchar_t name[96]{};
    HDESK handle = nullptr;
    DWORD error = ERROR_SUCCESS;
};

// The creating thread ends before the launcher waits or closes the handle.
// Neither the launcher nor its children need to activate the desktop.
static DWORD WINAPI CreateIsolatedDesktop(void* context) {
    auto& desk = *static_cast<Desktop*>(context);
    desk.handle = CreateDesktopW(desk.name, nullptr, nullptr, 0,
        DESKTOP_CREATEWINDOW | DESKTOP_READOBJECTS | DESKTOP_WRITEOBJECTS,
        nullptr);
    if (!desk.handle) desk.error = GetLastError();
    return desk.error;
}

static DWORD Error(const char* operation, DWORD code) {
    std::fprintf(stderr, "iso853: %s failed, win32=%lu\n", operation, code);
    return code ? code : ERROR_GEN_FAILURE;
}

static DWORD Run(wchar_t* desktop) {
    wchar_t image[32768];
    wchar_t command[32768];
    const DWORD length = GetFullPathNameW(L".\\alula_app.exe", ARRAYSIZE(image), image, nullptr);
    if (!length) return Error("GetFullPathNameW", GetLastError());
    if (length >= ARRAYSIZE(image) ||
        FAILED(StringCchPrintfW(command, ARRAYSIZE(command), L"\"%s\"", image))) {
        return Error("alula_app.exe path", ERROR_FILENAME_EXCED_RANGE);
    }
    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    startup.lpDesktop = desktop;
    PROCESS_INFORMATION process{};
    // Inherit the working directory and environment, including the smoke
    // directory. Do not inherit handles to any other desktop.
    if (!CreateProcessW(image, command, nullptr, nullptr, FALSE, 0, nullptr,
                        nullptr, &startup, &process)) {
        return Error("CreateProcessW", GetLastError());
    }
    CloseHandle(process.hThread);
    std::printf("iso853: pid=%lu desktop=%ls timeoutSeconds=140\n",
                process.dwProcessId, desktop);
    std::fflush(stdout);

    DWORD wait = WaitForSingleObject(process.hProcess, 140000);
    const bool timedOut = wait == WAIT_TIMEOUT;
    if (timedOut) {
        // Use the original process handle, never an image name, PID lookup,
        // or a process tree. The child might also have exited at the deadline.
        if (TerminateProcess(process.hProcess, ERROR_TIMEOUT)) {
            wait = WaitForSingleObject(process.hProcess, INFINITE);
        } else {
            const DWORD error = GetLastError();
            wait = WaitForSingleObject(process.hProcess, 5000);
            if (wait != WAIT_OBJECT_0) {
                CloseHandle(process.hProcess);
                return Error("TerminateProcess(smoke)", error);
            }
        }
    }
    DWORD code = 0;
    if (wait != WAIT_OBJECT_0 || !GetExitCodeProcess(process.hProcess, &code)) {
        const DWORD error = GetLastError();
        CloseHandle(process.hProcess);
        return Error("wait / GetExitCodeProcess", error);
    }
    CloseHandle(process.hProcess);
    std::printf("iso853: pid=%lu exitCode=%lu exitHex=0x%08lX timedOut=%s\n",
                process.dwProcessId, code, code, timedOut ? "true" : "false");
    std::fflush(stdout);
    return code;
}

int wmain() {
    if (!GetEnvironmentVariableW(L"ALULA_TERMINAL_WINDOW_SMOKE_DIR", nullptr, 0)) {
        return static_cast<int>(Error("ALULA_TERMINAL_WINDOW_SMOKE_DIR", ERROR_ENVVAR_NOT_FOUND));
    }
    wchar_t station[256]{};
    DWORD size = 0;
    if (!GetUserObjectInformationW(GetProcessWindowStation(), UOI_NAME,
                                   station, sizeof(station), &size)) {
        return static_cast<int>(Error("window station", GetLastError()));
    }
    GUID id{};
    wchar_t guid[40]{};
    Desktop desk{};
    wchar_t fullName[384]{};
    if (FAILED(CoCreateGuid(&id)) || !StringFromGUID2(id, guid, ARRAYSIZE(guid)) ||
        FAILED(StringCchPrintfW(desk.name, ARRAYSIZE(desk.name), L"AlulaSmoke853-%s", guid)) ||
        FAILED(StringCchPrintfW(fullName, ARRAYSIZE(fullName), L"%s\\%s", station, desk.name))) {
        return static_cast<int>(Error("desktop identity", ERROR_INVALID_NAME));
    }
    HANDLE creator = CreateThread(nullptr, 0, CreateIsolatedDesktop, &desk, 0, nullptr);
    if (!creator) return static_cast<int>(Error("CreateThread", GetLastError()));
    const DWORD wait = WaitForSingleObject(creator, INFINITE);
    CloseHandle(creator);
    if (wait != WAIT_OBJECT_0 || !desk.handle) {
        return static_cast<int>(Error("CreateDesktopW", desk.error));
    }
    const DWORD code = Run(fullName);
    if (!CloseDesktop(desk.handle)) Error("CloseDesktop", GetLastError());
    return static_cast<int>(code);
}
