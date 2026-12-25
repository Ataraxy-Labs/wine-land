/*
 * powershell.exe: hands the call to the PowerShell 7 (pwsh) of the Unix host
 *
 * Copyright 2017 Jactry Zeng for CodeWeavers
 *
 * This library is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 *
 * This library is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
 * Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public
 * License along with this library; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301, USA
 */

/*
 * What a script sees: it runs in the host's PowerShell, which is LINUX
 * PowerShell and not Windows PowerShell. $IsLinux is true, paths are Unix
 * paths, the registry, COM, WMI and Windows-only cmdlets are absent, and
 * programs it starts are Unix programs. Scripts that only compute, print,
 * touch files by relative path or call the network work; scripts that need
 * Windows do not.
 *
 * The host program is LAND_PWSH if that is set, else /usr/bin/pwsh, else
 * /opt/microsoft/powershell/7/pwsh, else pwsh on the Unix PATH. Without one
 * we say so on stderr and behave as the old stub did (return 0).
 *
 * How it is started: Wine can start a Unix program from CreateProcess, but
 * gives back no process handle, so we cannot wait for it or read its exit
 * code directly. We start /bin/sh instead, which runs pwsh and writes its
 * own pid and then pwsh's exit code to a file that we watch.
 *
 * Arguments are passed on as they are, except:
 *  - the path after -File is turned into a Unix path;
 *  - -WindowStyle <x>, -Sta and -Mta are dropped (pwsh refuses them on Unix).
 * Paths inside a -Command string or in script arguments are not converted.
 *
 * Standard input and output are the caller's. Standard error is the caller's
 * standard output when both are the same object (2>&1), else it is the Unix
 * stderr of the Wine session; a separate 2>file is not honoured. The script
 * sees the Unix environment of the Wine session, not variables set later
 * inside Wine. Exit codes come back modulo 256, as on any Unix.
 */

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "windef.h"
#include "winbase.h"
#include "winnls.h"
#include "winternl.h"

#include "wine/debug.h"

WINE_DEFAULT_DEBUG_CHANNEL(powershell);

static WCHAR *cmdline;
static size_t cmdline_len, cmdline_size;

static void append_char( WCHAR c )
{
    if (cmdline_len + 1 >= cmdline_size)
    {
        cmdline_size = max( 256, cmdline_size * 2 );
        cmdline = realloc( cmdline, cmdline_size * sizeof(WCHAR) );
    }
    cmdline[cmdline_len++] = c;
    cmdline[cmdline_len] = 0;
}

/* add an argument to the command line, quoted so that it comes out unchanged */
static void append_arg( const WCHAR *arg )
{
    int i, backslashes = 0;

    if (cmdline_len) append_char( ' ' );
    append_char( '"' );
    for ( ; *arg; arg++)
    {
        if (*arg == '\\') backslashes++;
        else
        {
            if (*arg == '"') for (i = 0; i <= backslashes; i++) append_char( '\\' );
            backslashes = 0;
        }
        append_char( *arg );
    }
    for (i = 0; i < backslashes; i++) append_char( '\\' );
    append_char( '"' );
}

static WCHAR *get_unix_path( const WCHAR *path )
{
    char *unix_name;
    WCHAR *ret;
    int len;

    if (!(unix_name = wine_get_unix_file_name( path ))) return NULL;
    len = MultiByteToWideChar( CP_UNIXCP, 0, unix_name, -1, NULL, 0 );
    ret = malloc( len * sizeof(WCHAR) );
    MultiByteToWideChar( CP_UNIXCP, 0, unix_name, -1, ret, len );
    HeapFree( GetProcessHeap(), 0, unix_name );
    return ret;
}

static BOOL unix_file_exists( const WCHAR *unix_name )
{
    WCHAR path[MAX_PATH];

    swprintf( path, ARRAY_SIZE(path), L"\\\\?\\unix%s", unix_name );
    return GetFileAttributesW( path ) != INVALID_FILE_ATTRIBUTES;
}

static const WCHAR *find_host_pwsh(void)
{
    static WCHAR env[MAX_PATH];
    DWORD len = GetEnvironmentVariableW( L"LAND_PWSH", env, ARRAY_SIZE(env) );

    if (len && len < ARRAY_SIZE(env)) return env;
    if (unix_file_exists( L"/usr/bin/pwsh" )) return L"/usr/bin/pwsh";
    if (unix_file_exists( L"/opt/microsoft/powershell/7/pwsh" )) return L"/opt/microsoft/powershell/7/pwsh";
    return L"pwsh";  /* the shell looks on the Unix PATH */
}

/* check for an option the way pwsh does: any prefix of the name, any case */
static BOOL is_option( const WCHAR *arg, const WCHAR *name )
{
    size_t len = wcslen( arg ) - 1;

    return arg[0] == '-' && len && len <= wcslen( name ) && !wcsnicmp( arg + 1, name, len );
}

/* read what the shell has written so far: its pid, then pwsh's exit code or "none" */
static int read_status( const WCHAR *file, unsigned int *pid, char result[16] )
{
    char buffer[64];
    DWORD size = 0;
    HANDLE handle;
    int count;

    handle = CreateFileW( file, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                          NULL, OPEN_EXISTING, 0, 0 );
    if (handle == INVALID_HANDLE_VALUE) return 0;
    ReadFile( handle, buffer, sizeof(buffer) - 1, &size, NULL );
    CloseHandle( handle );
    buffer[size] = 0;
    if (!strchr( buffer, '\n' )) return 0;
    count = sscanf( buffer, "%u %15s", pid, result );
    if (count == 2 && buffer[size - 1] != '\n') count = 1;
    return max( count, 0 );
}

/* returns FALSE if there is no PowerShell on the host */
static BOOL run_host_pwsh( int argc, WCHAR *argv[], int *exit_code )
{
    WCHAR temp_dir[MAX_PATH], status_file[MAX_PATH], script[256], proc[64], *unix_name;
    STARTUPINFOW si = { sizeof(si) };
    PROCESS_INFORMATION pi;
    BOOL ret = FALSE, check_pid, dead = FALSE;
    unsigned int pid;
    char result[16];
    int i, count;

    if (!GetTempPathW( ARRAY_SIZE(temp_dir), temp_dir ) ||
        !GetTempFileNameW( temp_dir, L"psh", 0, status_file ))
        return FALSE;
    if (!(unix_name = get_unix_path( status_file ))) goto done;

    si.dwFlags = STARTF_USESTDHANDLES;
    si.hStdInput = GetStdHandle( STD_INPUT_HANDLE );
    si.hStdOutput = GetStdHandle( STD_OUTPUT_HANDLE );
    si.hStdError = GetStdHandle( STD_ERROR_HANDLE );

    /* a Unix child only gets our stdin and stdout, so the shell has to make stderr follow stdout */
    swprintf( script, ARRAY_SIZE(script),
              L"echo $$ >\"$0\"; if command -v \"$1\" >/dev/null 2>&1; then \"$@\"%s; echo $? >>\"$0\"; "
              L"else echo none >>\"$0\"; fi",
              NtCompareObjects( si.hStdOutput, si.hStdError ) ? L"" : L" 2>&1" );

    append_arg( L"sh" );
    append_arg( L"-c" );
    append_arg( script );
    append_arg( unix_name );
    append_arg( find_host_pwsh() );
    free( unix_name );
    for (i = 1; i < argc; i++)
    {
        if (is_option( argv[i], L"sta" ) || is_option( argv[i], L"mta" )) continue;
        if (is_option( argv[i], L"windowstyle" ))
        {
            i++;
            continue;
        }
        append_arg( argv[i] );
        if (is_option( argv[i], L"file" ) && i < argc - 1)
        {
            i++;
            if (argv[i][0] != '/' && (unix_name = get_unix_path( argv[i] )))
            {
                append_arg( unix_name );
                free( unix_name );
            }
            else append_arg( argv[i] );
            /* what follows belongs to the script */
            while (++i < argc) append_arg( argv[i] );
        }
    }

    WINE_TRACE( "starting %s\n", wine_dbgstr_w(cmdline) );
    if (!CreateProcessW( L"\\\\?\\unix\\bin\\sh", cmdline, NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi ))
    {
        WINE_WARN( "failed to start /bin/sh, error %lu\n", GetLastError() );
        goto done;
    }
    if (pi.hThread) CloseHandle( pi.hThread );
    if (pi.hProcess) CloseHandle( pi.hProcess );

    check_pid = unix_file_exists( L"/proc/self" );
    for (;;)
    {
        count = read_status( status_file, &pid, result );
        if (count == 2) break;
        if (dead)  /* the shell went away without leaving an exit code */
        {
            strcpy( result, "1" );
            break;
        }
        swprintf( proc, ARRAY_SIZE(proc), L"/proc/%u", pid );
        if (count == 1 && check_pid && !unix_file_exists( proc )) dead = TRUE;
        else Sleep( 10 );
    }
    if (strcmp( result, "none" ))
    {
        *exit_code = atoi( result );
        ret = TRUE;
    }

done:
    DeleteFileW( status_file );
    return ret;
}

int __cdecl wmain(int argc, WCHAR *argv[])
{
    int i, exit_code;

    if (run_host_pwsh( argc, argv, &exit_code )) return exit_code;

    fputs( "powershell: PowerShell (pwsh) was not found on the host, nothing was run\n", stderr );

    WINE_FIXME("stub.\n");
    for (i = 0; i < argc; i++)
    {
        WINE_FIXME("argv[%d] %s\n", i, wine_dbgstr_w(argv[i]));
        if (!wcsicmp(argv[i], L"-command") && i < argc - 1 && !wcscmp(argv[i + 1], L"-"))
        {
            char command[4096], *p;

            ++i;
            while (fgets(command, sizeof(command), stdin))
            {
                WINE_FIXME("command %s.\n", debugstr_a(command));
                p = command;
                while (*p && !isspace(*p)) ++p;
                *p = 0;
                if (!stricmp(command, "exit"))
                    break;
            }
        }
    }
    return 0;
}
