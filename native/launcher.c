#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wchar.h>
#include "bootstrap_payload.h"

static void show_error(const wchar_t *title, const wchar_t *detail) {
    wchar_t text[2048];
    _snwprintf(text, 2047, L"Spoolman Windows Companion could not start PowerShell.\n\n%s\n\nNo console window was opened.", detail);
    text[2047] = L'\0';
    MessageBoxW(NULL, text, title, MB_OK | MB_ICONERROR);
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE previous, PWSTR command_line, int show) {
    (void)instance; (void)previous; (void)command_line; (void)show;
    wchar_t self[32768];
    DWORD n = GetModuleFileNameW(NULL, self, (DWORD)(sizeof(self)/sizeof(self[0])));
    if (!n || n >= (DWORD)(sizeof(self)/sizeof(self[0]))) {
        show_error(L"Spoolman Windows Companion - launch stopped", L"Could not resolve the launcher's full path.");
        return 2;
    }
    if (!SetEnvironmentVariableW(L"SPOOLMAN_INSTALLER_SELF", self)) {
        show_error(L"Spoolman Windows Companion - launch stopped", L"Could not set the installer path for the bootstrapper.");
        return 2;
    }
    wchar_t system_dir[MAX_PATH + 1];
    UINT slen = GetSystemDirectoryW(system_dir, MAX_PATH);
    if (!slen || slen >= MAX_PATH) {
        show_error(L"Spoolman Windows Companion - launch stopped", L"Could not locate the Windows system directory.");
        return 2;
    }
    wchar_t powershell[MAX_PATH + 64];
    if (_snwprintf(powershell, sizeof(powershell)/sizeof(powershell[0]), L"%s\\WindowsPowerShell\\v1.0\\powershell.exe", system_dir) >= (int)(sizeof(powershell)/sizeof(powershell[0]))) {
        show_error(L"Spoolman Windows Companion - launch stopped", L"The Windows PowerShell path is too long.");
        return 2;
    }
    wchar_t cmd[32768];
    if (_snwprintf(cmd, sizeof(cmd)/sizeof(cmd[0]), L"\"%s\" -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -EncodedCommand %ls", powershell, bootstrap_payload_b64) >= (int)(sizeof(cmd)/sizeof(cmd[0]))) {
        show_error(L"Spoolman Windows Companion - launch stopped", L"The bootstrap command line is too long.");
        return 2;
    }
    STARTUPINFOW si; PROCESS_INFORMATION pi;
    ZeroMemory(&si, sizeof(si)); ZeroMemory(&pi, sizeof(pi));
    si.cb = sizeof(si);
    if (!CreateProcessW(powershell, cmd, NULL, NULL, FALSE, CREATE_NO_WINDOW, NULL, NULL, &si, &pi)) {
        DWORD e = GetLastError();
        wchar_t detail[256];
        _snwprintf(detail, 255, L"CreateProcessW failed (Windows error %lu).", (unsigned long)e);
        detail[255] = L'\0';
        show_error(L"Spoolman Windows Companion - launch stopped", detail);
        return 2;
    }
    CloseHandle(pi.hThread);
    WaitForSingleObject(pi.hProcess, INFINITE);
    DWORD code = 1;
    GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hProcess);
    return (int)code;
}
