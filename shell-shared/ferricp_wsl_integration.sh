# shellcheck shell=sh

# --- Internal helpers for ferricp in WSL ---

# Convert Linux paths (absolute or relative) to Windows; leave C:\, C:/ and \\server\share as-is
_fcp_to_win_path() {
  _p="$1"
  # shellcheck disable=SC1003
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

# Check whether $2 appears under clap's "Commands:" section in "$1 --help"
_fcp_is_subcommand() {
  _bin="$1"
  _cmd="$2"
  case "$_cmd" in
    ""|-*|*/*|*\\*) return 1 ;;
  esac
  "$_bin" --help 2>/dev/null | tr -d '\r' | awk -v target="$_cmd" '
    /^Commands:/ { in_cmds = 1; next }
    in_cmds && /^$/ { exit 1 }
    in_cmds && /^[^ ]/ { exit 1 }
    in_cmds && /^  [^ ]/ {
      if ($1 == target) { found = 1; exit 0 }
    }
    END { exit(found ? 0 : 1) }
  '
}

# Detect subcommands or flags that take no source file and do not read stdin
_fcp_is_passthrough() {
  _probe_bin="$1"
  shift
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
          if [ "$_arg" = "send" ]; then
            _saw_cmd=1
          elif _fcp_is_subcommand "$_probe_bin" "$_arg"; then
            return 0
          else
            _saw_file=1
          fi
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
  _passthrough="$3"
  shift 3

  if [ "$_passthrough" -eq 1 ]; then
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
  _win_bin=$(command -v ferricp.exe 2>/dev/null)
  if [ -z "$_win_bin" ]; then
    printf '%s\n' "fcpw: error: ferricp.exe not found on Windows PATH." >&2
    exit 1
  fi
  if ! command -v wslpath >/dev/null 2>&1; then
    printf '%s\n' "fcpw: error: wslpath is not available." >&2
    exit 1
  fi

  _passthrough=0
  if _fcp_is_passthrough "$_win_bin" "$@"; then
    _passthrough=1
  fi

  _tmp_in=""
  trap 'if [ -n "$_tmp_in" ]; then rm -f "$_tmp_in"; fi' EXIT INT TERM

  if [ "$_passthrough" -eq 0 ] && _fcp_needs_stdin "$@"; then
    _tmp_in=$(mktemp) || exit 1
    cat > "$_tmp_in" || exit 1
  fi

  _fcp_exec_win "$_win_bin" "$_tmp_in" "$_passthrough" "$@"
); }

# fcpa: run WSL ferricp (if installed) followed by Windows ferricp.exe (if installed)
fcpa() { (
  _linux_bin=$(command -v ferricp 2>/dev/null)
  _win_bin=$(command -v ferricp.exe 2>/dev/null)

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

  _probe_bin="${_win_bin:-$_linux_bin}"
  _passthrough=0
  if _fcp_is_passthrough "$_probe_bin" "$@"; then
    _passthrough=1
  fi

  _tmp_in=""
  trap 'if [ -n "$_tmp_in" ]; then rm -f "$_tmp_in"; fi' EXIT INT TERM

  if [ "$_passthrough" -eq 0 ] && _fcp_needs_stdin "$@"; then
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
    _fcp_exec_win "$_win_bin" "$_tmp_in" "$_passthrough" "$@"
    _rc_win=$?
  fi

  [ "$_rc_linux" -ne 0 ] && exit "$_rc_linux"
  exit "$_rc_win"
); }

# --- Completions for fcpw and fcpa (reuses fcp completion if already loaded) ---
case "$-" in
  *i*)
    if [ -n "${BASH_VERSION:-}" ]; then
      # shellcheck disable=SC3044
      _fcp_spec=$(complete -p fcp 2>/dev/null || true)
      case "$_fcp_spec" in
        *" fcp") eval "${_fcp_spec% fcp} fcpw fcpa" ;;
      esac
      unset _fcp_spec
    elif [ -n "${ZSH_VERSION:-}" ] && command -v compdef >/dev/null 2>&1 && command -v _fcp >/dev/null 2>&1; then
      compdef _fcp fcpw fcpa
    fi
    ;;
esac
