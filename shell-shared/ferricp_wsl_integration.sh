# shellcheck shell=sh

# --- Internal helpers for ferricp in WSL ---

# Find Linux ferricp only in $PATH entries that are NOT under /mnt/*
_fcp_find_linux() {
  _rest="$PATH:"
  while [ -n "$_rest" ]; do
    _dir="${_rest%%:*}"
    _rest="${_rest#*:}"
    [ -n "$_dir" ] || continue
    case "$_dir" in
      /mnt/*) continue ;;
    esac
    if [ -f "$_dir/ferricp" ] && [ -x "$_dir/ferricp" ]; then
      printf '%s\n' "$_dir/ferricp"
      return 0
    fi
  done
  return 1
}

# Find Windows ferricp.exe only under /mnt/<drive>/* (Scoop or other installers),
# falling back to cmd.exe/where if appendWindowsPath=false in /etc/wsl.conf
_fcp_find_win() {
  _rest="$PATH:"
  while [ -n "$_rest" ]; do
    _dir="${_rest%%:*}"
    _rest="${_rest#*:}"
    [ -n "$_dir" ] || continue
    case "$_dir" in
      /mnt/[a-zA-Z]/*)
        if [ -f "$_dir/ferricp.exe" ] && [ -x "$_dir/ferricp.exe" ]; then
          printf '%s\n' "$_dir/ferricp.exe"
          return 0
        fi
        ;;
    esac
  done
  if command -v cmd.exe >/dev/null 2>&1 && command -v wslpath >/dev/null 2>&1; then
    _win_path=$(cmd.exe /d /c "where ferricp.exe" </dev/null 2>/dev/null | head -n 1 | tr -d '\r')
    if [ -n "$_win_path" ]; then
      _wsl_exe=$(wslpath -u "$_win_path" 2>/dev/null)
      if [ -n "$_wsl_exe" ] && [ -f "$_wsl_exe" ] && [ -x "$_wsl_exe" ]; then
        printf '%s\n' "$_wsl_exe"
        return 0
      fi
    fi
  fi
  return 1
}

# Convert Linux paths (absolute or relative) to Windows; leave C:\, C:/ and \\server\share as-is
_fcp_to_win_path() {
  _p="$1"
  case "$_p" in
    [a-zA-Z]:/* | [a-zA-Z]:'\'* | '\\'*)
      printf '%s\n' "$_p"
      return 0
      ;;
    /*)
      wslpath -w "$_p"
      ;;
    *)
      # Prefix with $PWD so names starting with "-" do not confuse wslpath
      wslpath -w "$PWD/$_p"
      ;;
  esac
}

# Convert a file of stdin paths line by line (strip \r and skip empty lines)
_fcp_convert_stdin() {
  _in="$1"
  _out="$2"
  _cr=$(printf '\r')
  : > "$_out" || return 1
  while IFS= read -r _line || [ -n "$_line" ]; do
    _line="${_line%"$_cr"}"
    [ -n "$_line" ] || continue
    _wline=$(_fcp_to_win_path "$_line") || return 1
    printf '%s\n' "$_wline" >> "$_out" || return 1
  done < "$_in"
}

# Detect subcommands or flags that take no source file and do not read stdin
_fcp_is_passthrough() {
  _expect_val=0
  _saw_cmd=0
  _saw_file=0
  for _arg in "$@"; do
    if [ "$_expect_val" -eq 1 ]; then
      _expect_val=0
      continue
    fi
    case "$_arg" in
      --) return 1 ;;
      -h|--help|-V|--version) return 0 ;;
      -t|--to|--key) _expect_val=1 ;;
      -*) ;;
      *)
        if [ "$_saw_cmd" -eq 0 ] && [ "$_saw_file" -eq 0 ]; then
          case "$_arg" in
            send) _saw_cmd=1 ;;
            list|forget|help|routes|config|completions|install-menu|uninstall-menu) return 0 ;;
            *) _saw_file=1 ;;
          esac
        else
          _saw_file=1
        fi
        ;;
    esac
  done
  return 1
}

# Return 0 if [FILE] was omitted and paths should be read from stdin
_fcp_needs_stdin() {
  _expect_val=0
  _saw_cmd=0
  _end_opts=0
  for _arg in "$@"; do
    if [ "$_expect_val" -eq 1 ]; then
      _expect_val=0
      continue
    fi
    if [ "$_end_opts" -eq 0 ]; then
      case "$_arg" in
        --) _end_opts=1; continue ;;
        -t|--to|--key) _expect_val=1; continue ;;
        -*) continue ;;
      esac
    fi
    if [ "$_end_opts" -eq 0 ] && [ "$_saw_cmd" -eq 0 ] && [ "$_arg" = "send" ]; then
      _saw_cmd=1
      continue
    fi
    return 1
  done
  # Do not block waiting on stdin when a value is missing after -t/--to/--key
  [ "$_expect_val" -eq 0 ]
}

# Run ferricp.exe converting [FILE] and -t/--to values (or pre-read stdin)
_fcp_exec_win() {
  _win_bin="$1"
  _stdin_file="$2"
  shift 2

  if _fcp_is_passthrough "$@"; then
    "$_win_bin" "$@"
    return $?
  fi

  _n=$#
  _i=0
  _end_opts=0
  _expect_path=0
  _expect_key=0
  _saw_cmd=0
  _has_file=0

  while [ "$_i" -lt "$_n" ]; do
    _arg="$1"
    shift
    _i=$((_i + 1))

    if [ "$_expect_path" -eq 1 ]; then
      _warg=$(_fcp_to_win_path "$_arg") || return 1
      set -- "$@" "$_warg"
      _expect_path=0
      continue
    fi

    if [ "$_expect_key" -eq 1 ]; then
      set -- "$@" "$_arg"
      _expect_key=0
      continue
    fi

    if [ "$_end_opts" -eq 0 ]; then
      case "$_arg" in
        --) _end_opts=1; set -- "$@" "$_arg"; continue ;;
        -t|--to) _expect_path=1; set -- "$@" "$_arg"; continue ;;
        --to=*)
          _wval=$(_fcp_to_win_path "${_arg#--to=}") || return 1
          set -- "$@" "--to=$_wval"
          continue
          ;;
        -t?*)
          _wval=$(_fcp_to_win_path "${_arg#-t}") || return 1
          set -- "$@" "-t$_wval"
          continue
          ;;
        --key) _expect_key=1; set -- "$@" "$_arg"; continue ;;
        --key=*) set -- "$@" "$_arg"; continue ;;
        -*) set -- "$@" "$_arg"; continue ;;
      esac
    fi

    if [ "$_end_opts" -eq 0 ] && [ "$_saw_cmd" -eq 0 ] && [ "$_has_file" -eq 0 ] && [ "$_arg" = "send" ]; then
      _saw_cmd=1
      set -- "$@" "$_arg"
      continue
    fi

    _has_file=1
    _warg=$(_fcp_to_win_path "$_arg") || return 1
    set -- "$@" "$_warg"
  done

  if [ -n "$_stdin_file" ]; then
    _tmp_win=$(mktemp) || return 1
    if ! _fcp_convert_stdin "$_stdin_file" "$_tmp_win"; then
      rm -f "$_tmp_win"
      return 1
    fi
    FERRICP_FORCE_PROGRESS=1 WSLENV="${WSLENV:+$WSLENV:}FERRICP_FORCE_PROGRESS" "$_win_bin" "$@" < "$_tmp_win"
    _rc=$?
    rm -f "$_tmp_win"
    return "$_rc"
  fi

  FERRICP_FORCE_PROGRESS=1 WSLENV="${WSLENV:+$WSLENV:}FERRICP_FORCE_PROGRESS" "$_win_bin" "$@"
}

# --- Public commands ---

# fcpw: run only Windows ferricp.exe (exit 1 if missing)
fcpw() { (
  _win_bin=$(_fcp_find_win)
  if [ -z "$_win_bin" ]; then
    printf '%s\n' "fcpw: error: ferricp.exe not found on Windows PATH." >&2
    exit 1
  fi
  if ! command -v wslpath >/dev/null 2>&1; then
    printf '%s\n' "fcpw: error: wslpath is not available." >&2
    exit 1
  fi

  _tmp_in=""
  trap 'if [ -n "$_tmp_in" ]; then rm -f "$_tmp_in"; fi' EXIT INT TERM

  if ! _fcp_is_passthrough "$@" && _fcp_needs_stdin "$@"; then
    _tmp_in=$(mktemp) || exit 1
    cat > "$_tmp_in" || exit 1
  fi

  _fcp_exec_win "$_win_bin" "$_tmp_in" "$@"
); }

# fcpa: run WSL ferricp (if installed) followed by Windows ferricp.exe (if installed)
fcpa() { (
  _linux_bin=$(_fcp_find_linux)
  _win_bin=$(_fcp_find_win)

  if [ -z "$_linux_bin" ] && [ -z "$_win_bin" ]; then
    printf '%s\n' "fcpa: error: neither WSL ferricp nor Windows ferricp.exe was found." >&2
    exit 1
  fi
  if [ -z "$_linux_bin" ]; then
    printf '%s\n' "fcpa: warning: WSL ferricp not found; running Windows only." >&2
  fi
  if [ -z "$_win_bin" ]; then
    printf '%s\n' "fcpa: warning: Windows ferricp.exe not found; running WSL only." >&2
  fi
  if [ -n "$_win_bin" ] && ! command -v wslpath >/dev/null 2>&1; then
    printf '%s\n' "fcpa: warning: wslpath is not available; skipping Windows." >&2
    _win_bin=""
    [ -n "$_linux_bin" ] || exit 1
  fi

  _tmp_in=""
  trap 'if [ -n "$_tmp_in" ]; then rm -f "$_tmp_in"; fi' EXIT INT TERM

  if ! _fcp_is_passthrough "$@" && _fcp_needs_stdin "$@"; then
    _tmp_in=$(mktemp) || exit 1
    cat > "$_tmp_in" || exit 1
  fi

  _rc_linux=0
  _rc_win=0

  if [ -n "$_linux_bin" ]; then
    printf '%s\n' "[fcpa] -> WSL" >&2
    if [ -n "$_tmp_in" ]; then
      "$_linux_bin" "$@" < "$_tmp_in"
    else
      "$_linux_bin" "$@"
    fi
    _rc_linux=$?
  fi

  if [ -n "$_win_bin" ]; then
    printf '%s\n' "[fcpa] -> Windows" >&2
    _fcp_exec_win "$_win_bin" "$_tmp_in" "$@"
    _rc_win=$?
  fi

  [ "$_rc_linux" -ne 0 ] && exit "$_rc_linux"
  exit "$_rc_win"
); }