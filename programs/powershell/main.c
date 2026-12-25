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
 * gives back no process handle, hands it only stdin and stdout, only when
 * they are Unix files, and gives it the Unix environment of the Wine session.
 * So we start /bin/sh with a small script, which
 *  - sets the variables of our Windows environment (all but PATH, HOME, PWD,
 *    TEMP, TMP, TMPDIR and XDG_*, which mean something else on Unix);
 *  - writes its pid, runs pwsh, and writes pwsh's exit code to a file that we
 *    watch, since there is nothing to wait on;
 *  - sends stdout to a file that we copy to our stdout as it grows, when our
 *    stdout is a Wine pipe (for /f, a | b); stderr goes the same way, or to
 *    stdout when both are the same object (2>&1);
 *  - reads stdin from a file that we fill from our stdin first, when that is
 *    a Wine pipe and an argument is "-" (-Command -). Otherwise a Wine pipe
 *    on stdin is not read and the script sees an empty stdin.
 *
 * Arguments are passed on as they are, except:
 *  - the path after -File is turned into a Unix path;
 *  - -WindowStyle <x>, -Sta and -Mta are dropped (pwsh refuses them on Unix).
 * Paths inside a -Command string or in script arguments are not converted.
 *
 * Exit codes come back modulo 256, as on any Unix.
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

static BOOL create_temp_file( WCHAR path[MAX_PATH] )
{
    WCHAR dir[MAX_PATH];

    return GetTempPathW( ARRAY_SIZE(dir), dir ) && GetTempFileNameW( dir, L"psh", 0, path );
}

static BOOL is_wine_pipe( HANDLE handle )
{
    DWORD flags;

    return GetNamedPipeInfo( handle, &flags, NULL, NULL, NULL );
}

/* write our environment as a shell script */
static void write_environment( const WCHAR *file )
{
    static const WCHAR * const skip[] = { L"PATH", L"HOME", L"PWD", L"TEMP", L"TMP", L"TMPDIR" };
    WCHAR *env = GetEnvironmentStringsW(), *var, *next, *p;
    FILE *f = _wfopen( file, L"wb" );
    unsigned int i;
    char *value;
    int len;

    for (var = env; f && *var; var = next)
    {
        next = var + wcslen( var ) + 1;
        for (p = var; *p && *p != '='; p++)
            if (!(*p == '_' || (*p < 128 && (isalpha( *p ) || (p > var && isdigit( *p )))))) break;
        if (*p != '=' || p == var || !wcsnicmp( var, L"XDG_", 4 )) continue;
        *p = 0;
        for (i = 0; i < ARRAY_SIZE(skip); i++) if (!wcsicmp( var, skip[i] )) break;
        if (i < ARRAY_SIZE(skip)) continue;

        len = WideCharToMultiByte( CP_UNIXCP, 0, p + 1, -1, NULL, 0, NULL, NULL );
        value = malloc( len );
        WideCharToMultiByte( CP_UNIXCP, 0, p + 1, -1, value, len, NULL, NULL );
        fprintf( f, "export %ls='", var );
        for (i = 0; value[i]; i++)
        {
            if (value[i] == '\'') fputs( "'\\''", f );
            else fputc( value[i], f );
        }
        fputs( "'\n", f );
        free( value );
    }
    if (f) fclose( f );
    FreeEnvironmentStringsW( env );
}

/* a file that the Unix side writes and that we copy to one of our handles */
struct relay
{
    WCHAR  path[MAX_PATH];
    HANDLE file;
    HANDLE dest;
};

static void relay_output( struct relay *relay )
{
    char buffer[4096];
    DWORD size, written;

    if (!relay->file) return;
    while (ReadFile( relay->file, buffer, sizeof(buffer), &size, NULL ) && size)
        WriteFile( relay->dest, buffer, size, &written, NULL );
}

/* add the Unix name of a new temporary file to the command line */
static void append_temp_file( WCHAR path[MAX_PATH] )
{
    WCHAR *unix_name = NULL;

    if (create_temp_file( path )) unix_name = get_unix_path( path );
    else path[0] = 0;
    append_arg( unix_name ? unix_name : L"" );
    free( unix_name );
}

static void append_relay( struct relay *relay, HANDLE dest )
{
    append_temp_file( relay->path );
    relay->dest = dest;
    relay->file = CreateFileW( relay->path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                               NULL, OPEN_EXISTING, 0, 0 );
    if (relay->file == INVALID_HANDLE_VALUE) relay->file = 0;
}

static void close_relay( struct relay *relay )
{
    relay_output( relay );
    if (relay->file) CloseHandle( relay->file );
    if (relay->path[0]) DeleteFileW( relay->path );
}

/* returns FALSE if there is no PowerShell on the host */
static BOOL run_host_pwsh( int argc, WCHAR *argv[], int *exit_code )
{
    /* $0 is the status file, $1 to $3 are files for stdin, stdout and stderr or empty, the rest is the command */
    static const WCHAR script[] =
        L". \"$0\"; echo $$ >\"$0\"; in=$1 out=$2 err=$3; shift 3; "
        L"if ! command -v \"$1\" >/dev/null 2>&1; then echo none >>\"$0\"; exit; fi; "
        L"if [ -n \"$in\" ]; then exec <\"$in\"; fi; "
        L"if [ -n \"$out\" ]; then exec >\"$out\"; fi; "
        L"case $err in -) exec 2>&1;; ?*) exec 2>\"$err\";; esac; "
        /* without a terminal to read from, keep pwsh from writing terminal set-up sequences */
        L"if ! [ -t 0 ]; then export TERM=dumb; fi; "
        L"\"$@\"; echo $? >>\"$0\"";
    WCHAR status_file[MAX_PATH], stdin_file[MAX_PATH] = L"", proc[64], *unix_name;
    struct relay out = {{0}}, err = {{0}};
    STARTUPINFOW si = { sizeof(si) };
    PROCESS_INFORMATION pi;
    BOOL ret = FALSE, check_pid, dead = FALSE, read_stdin = FALSE;
    unsigned int pid = 0;
    char result[16];
    int i, count;

    if (!create_temp_file( status_file )) return FALSE;
    if (!(unix_name = get_unix_path( status_file ))) goto done;
    write_environment( status_file );

    si.dwFlags = STARTF_USESTDHANDLES;
    si.hStdInput = GetStdHandle( STD_INPUT_HANDLE );
    si.hStdOutput = GetStdHandle( STD_OUTPUT_HANDLE );
    si.hStdError = GetStdHandle( STD_ERROR_HANDLE );

    for (i = 1; i < argc && !is_option( argv[i], L"file" ); i++)
        if (!wcscmp( argv[i], L"-" )) read_stdin = TRUE;
    if (i < argc - 1 && !wcscmp( argv[i + 1], L"-" )) read_stdin = TRUE;

    append_arg( L"sh" );
    append_arg( L"-c" );
    append_arg( script );
    append_arg( unix_name );
    free( unix_name );

    if (read_stdin && is_wine_pipe( si.hStdInput ))
    {
        char buffer[4096];
        DWORD size, written;
        HANDLE file;

        append_temp_file( stdin_file );
        file = CreateFileW( stdin_file, GENERIC_WRITE, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, 0 );
        if (file != INVALID_HANDLE_VALUE)
        {
            while (ReadFile( si.hStdInput, buffer, sizeof(buffer), &size, NULL ) && size)
                WriteFile( file, buffer, size, &written, NULL );
            CloseHandle( file );
        }
    }
    else append_arg( L"" );

    if (is_wine_pipe( si.hStdOutput )) append_relay( &out, si.hStdOutput );
    else append_arg( L"" );

    if (!NtCompareObjects( si.hStdOutput, si.hStdError )) append_arg( L"-" );
    else append_relay( &err, si.hStdError );

    append_arg( find_host_pwsh() );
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
            if (argv[i][0] != '/' && wcscmp( argv[i], L"-" ) && (unix_name = get_unix_path( argv[i] )))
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
        relay_output( &out );
        relay_output( &err );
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
    close_relay( &out );
    close_relay( &err );
    if (stdin_file[0]) DeleteFileW( stdin_file );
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
