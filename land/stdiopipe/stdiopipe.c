/* stdiopipe PROGRAM [ARGS...]
 *
 * Runs PROGRAM with Windows pipes in place of every standard handle that is a Unix pipe, and copies the bytes
 * through. Its exit code is the program's.
 *
 * Why: when Wine is started with its output piped (wine node.exe x.js | grep y), the program's stdout is a
 * handle on the Unix pipe. GetFileType calls it FILE_TYPE_PIPE, but it is not a named pipe object, and
 * SetNamedPipeHandleState on it fails with ERROR_INVALID_FUNCTION. libuv makes that call on every pipe it is
 * handed, so Node dies with "Error: open EISDIR" before it prints anything. A pipe made by CreatePipe inside
 * Wine is a real named pipe and libuv takes it, which is also what a program gets from cmd.exe on Windows.
 */
#include <windows.h>
#include <winternl.h>

struct pump { HANDLE from, to; };

static DWORD WINAPI pump_thread(void *arg)
{
    struct pump *p = arg;
    char *b = HeapAlloc(GetProcessHeap(), 0, 65536);
    DWORD n, done, w;

    while (ReadFile(p->from, b, 65536, &n, NULL) && n)
        for (done = 0; done < n; done += w)
            if (!WriteFile(p->to, b + done, n - done, &w, NULL)) goto out;
out:
    /* closing both ends tells the reader "end of file" and the writer "nobody is reading" */
    CloseHandle(p->from);
    CloseHandle(p->to);
    return 0;
}

/* a Unix pipe or socket handed to Wine: a pipe by type, but it cannot answer a named pipe question */
static BOOL is_unix_pipe(HANDLE h)
{
    IO_STATUS_BLOCK io;
    ULONG info[16];

    if (GetFileType(h) != FILE_TYPE_PIPE) return FALSE;
    return NtQueryInformationFile(h, &io, info, sizeof(info), 24 /* FilePipeLocalInformation */) != 0;
}

static WCHAR *skip_first_word(WCHAR *p)
{
    if (*p == '"') { for (p++; *p && *p != '"'; p++) ; if (*p) p++; }
    else while (*p && *p != ' ' && *p != '\t') p++;
    while (*p == ' ' || *p == '\t') p++;
    return p;
}

int main(void)
{
    static const DWORD ids[3] = { STD_INPUT_HANDLE, STD_OUTPUT_HANDLE, STD_ERROR_HANDLE };
    static const char usage[] = "usage: stdiopipe PROGRAM [ARGS...]\n";
    static struct pump pumps[3];
    SECURITY_ATTRIBUTES sa = { sizeof(sa), NULL, FALSE };
    HANDLE std[3], child_end[3] = { 0 }, threads[3] = { 0 };
    WCHAR *cmdline = skip_first_word(GetCommandLineW());
    STARTUPINFOW si = { sizeof(si) };
    PROCESS_INFORMATION pi;
    DWORD code = 127, n;
    int i;

    for (i = 0; i < 3; i++) std[i] = GetStdHandle(ids[i]);
    if (!*cmdline)
    {
        WriteFile(std[2], usage, sizeof(usage) - 1, &n, NULL);
        return 2;
    }
    for (i = 0; i < 3; i++)
    {
        HANDLE rd, wr;

        if (!is_unix_pipe(std[i])) continue;
        if (!CreatePipe(&rd, &wr, &sa, 65536)) continue;
        if (i == 0) { child_end[i] = rd; pumps[i].from = std[i]; pumps[i].to = wr; }
        else        { child_end[i] = wr; pumps[i].from = rd; pumps[i].to = std[i]; }
        SetHandleInformation(child_end[i], HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT);
        /* the program gets the pipe, not a second way to the Unix handle behind it */
        SetHandleInformation(std[i], HANDLE_FLAG_INHERIT, 0);
    }
    si.dwFlags = STARTF_USESTDHANDLES;
    si.hStdInput  = child_end[0] ? child_end[0] : std[0];
    si.hStdOutput = child_end[1] ? child_end[1] : std[1];
    si.hStdError  = child_end[2] ? child_end[2] : std[2];
    if (!CreateProcessW(NULL, cmdline, NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi))
    {
        static const char msg[] = "stdiopipe: cannot start the program\n";
        WriteFile(std[2], msg, sizeof(msg) - 1, &n, NULL);
        return 127;
    }
    for (i = 0; i < 3; i++)
    {
        if (!child_end[i]) continue;
        CloseHandle(child_end[i]);
        threads[i] = CreateThread(NULL, 0, pump_thread, &pumps[i], 0, NULL);
    }
    WaitForSingleObject(pi.hProcess, INFINITE);
    GetExitCodeProcess(pi.hProcess, &code);
    /* everything the program wrote is still on its way out; its input no longer matters */
    for (i = 1; i < 3; i++) if (threads[i]) WaitForSingleObject(threads[i], INFINITE);
    ExitProcess(code);
}
