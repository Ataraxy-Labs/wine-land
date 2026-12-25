/* Says what Wine answers about the three standard handles, to the file named in argv[1].
 * These are the calls libuv makes before Node will write to a pipe (uv_guess_handle, uv_pipe_open). */
#include <windows.h>
#include <winternl.h>
#include <stdio.h>

NTSTATUS NTAPI NtSetInformationFile(HANDLE, IO_STATUS_BLOCK *, void *, ULONG, int);

static NTSTATUS query(HANDLE h, int class, void *buf, ULONG len)
{
    IO_STATUS_BLOCK io;
    memset(buf, 0, len);
    return NtQueryInformationFile(h, &io, buf, len, class);
}

int main(int argc, char **argv)
{
    static const DWORD ids[3] = { STD_INPUT_HANDLE, STD_OUTPUT_HANDLE, STD_ERROR_HANDLE };
    static const char *names[3] = { "stdin ", "stdout", "stderr" };
    FILE *f = fopen(argv[1], "a");
    int i;

    if (!f) return 2;
    for (i = 0; i < 3; i++)
    {
        HANDLE h = GetStdHandle(ids[i]), dup = 0;
        ULONG buf[16], pipe_info[2] = { 0, 0 }; /* byte stream, queue operation */
        DWORD type = GetFileType(h), mode = PIPE_READMODE_BYTE | PIPE_WAIT, state = 0xdead, console = 0;
        IO_STATUS_BLOCK io;
        NTSTATUS st;
        BOOL ok;

        fprintf(f, "%s GetFileType=%lu(%s) console=%d\n", names[i], type,
                type == 1 ? "DISK" : type == 2 ? "CHAR" : type == 3 ? "PIPE" : "?", GetConsoleMode(h, &console));
        if (type != FILE_TYPE_PIPE) continue;
        ok = DuplicateHandle(GetCurrentProcess(), h, GetCurrentProcess(), &dup, 0, FALSE, DUPLICATE_SAME_ACCESS);
        fprintf(f, "  DuplicateHandle=%d err=%lu\n", ok, ok ? 0 : GetLastError());
        st = query(dup, 8, buf, sizeof(buf));
        fprintf(f, "  NtQueryInformationFile(FileAccessInformation)    = %08lx access=%08lx\n", (ULONG)st, buf[0]);
        st = query(dup, 16, buf, sizeof(buf));
        fprintf(f, "  NtQueryInformationFile(FileModeInformation)      = %08lx mode=%08lx\n", (ULONG)st, buf[0]);
        st = query(dup, 23, buf, sizeof(buf));
        fprintf(f, "  NtQueryInformationFile(FilePipeInformation)      = %08lx\n", (ULONG)st);
        st = query(dup, 24, buf, sizeof(buf));
        fprintf(f, "  NtQueryInformationFile(FilePipeLocalInformation) = %08lx\n", (ULONG)st);
        st = NtSetInformationFile(dup, &io, pipe_info, sizeof(pipe_info), 23);
        fprintf(f, "  NtSetInformationFile(FilePipeInformation)        = %08lx\n", (ULONG)st);
        SetLastError(0);
        ok = SetNamedPipeHandleState(dup, &mode, NULL, NULL);
        fprintf(f, "  SetNamedPipeHandleState(BYTE|WAIT)=%d err=%lu\n", ok, GetLastError());
        SetLastError(0);
        ok = GetNamedPipeHandleStateA(dup, &state, NULL, NULL, NULL, NULL, 0);
        fprintf(f, "  GetNamedPipeHandleState=%d err=%lu state=%lx\n", ok, GetLastError(), state);
    }
    fclose(f);
    return 0;
}
