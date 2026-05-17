#!/usr/bin/env bash

# wsl2-smart-proxy
# Shell-level proxy environment manager for WSL2
#
# IMPORTANT:
# - Use `source bin/smart-proxy.sh on` to modify the current shell.
# - Use `source bin/smart-proxy.sh off` to unset variables from the current shell.
# - Use `source bin/smart-proxy.sh restore` to restore backed up Git proxy config.
# - Use `bash bin/smart-proxy.sh status|doctor|print-env` for read-only operations.

SMART_PROXY_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SMART_PROXY_STATE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/wsl2-smart-proxy"
SMART_PROXY_STATE_FILE="$SMART_PROXY_STATE_DIR/state.env"
SMART_PROXY_DEFAULT_PROFILE="minimal"
SMART_PROXY_CONNECT_TIMEOUT="${SMART_PROXY_CONNECT_TIMEOUT:-2}"

smart_proxy_log() {
  printf '%s\n' "$*" >&2
}

smart_proxy_err() {
  printf 'ERROR: %s\n' "$*" >&2
}

smart_proxy_is_sourced() {
  [[ "${BASH_SOURCE[0]}" != "$0" ]]
}

smart_proxy_require_sourced() {
  if ! smart_proxy_is_sourced; then
    smart_proxy_err "This command must be sourced to affect the current shell."
    smart_proxy_err "Example: source bin/smart-proxy.sh on"
    return 1
  fi
}

smart_proxy_mkdir_state() {
  mkdir -p "$SMART_PROXY_STATE_DIR"
}

smart_proxy_state_escape() {
  printf '%q' "$1"
}

smart_proxy_load_state() {
  if [ -f "$SMART_PROXY_STATE_FILE" ]; then
    # shellcheck disable=SC1090
    . "$SMART_PROXY_STATE_FILE"
    return 0
  fi
  return 1
}

smart_proxy_save_state() {
  local profile host http_port socks_port no_proxy git_mode git_http git_https
  profile="${1:-$(smart_proxy_effective_profile)}"
  host="${2:-$(smart_proxy_effective_proxy_host)}"
  http_port="${3:-$(smart_proxy_effective_http_port)}"
  socks_port="${4:-${SMART_PROXY_SOCKS_PORT:-}}"
  no_proxy="${5:-$(smart_proxy_effective_no_proxy)}"
  git_mode="${6:-${SMART_PROXY_GIT_MODE:-off}}"
  git_http="${SMART_PROXY_PREVIOUS_GIT_HTTP_PROXY:-}"
  git_https="${SMART_PROXY_PREVIOUS_GIT_HTTPS_PROXY:-}"

  smart_proxy_mkdir_state
  cat > "$SMART_PROXY_STATE_FILE" <<EOF
SP_STATE_PROFILE=$(smart_proxy_state_escape "$profile")
SP_STATE_PROXY_HOST=$(smart_proxy_state_escape "$host")
SP_STATE_HTTP_PORT=$(smart_proxy_state_escape "$http_port")
SP_STATE_SOCKS_PORT=$(smart_proxy_state_escape "$socks_port")
SP_STATE_NO_PROXY=$(smart_proxy_state_escape "$no_proxy")
SP_STATE_GIT_MODE=$(smart_proxy_state_escape "$git_mode")
SP_STATE_PREVIOUS_GIT_HTTP_PROXY=$(smart_proxy_state_escape "$git_http")
SP_STATE_PREVIOUS_GIT_HTTPS_PROXY=$(smart_proxy_state_escape "$git_https")
EOF
}

smart_proxy_usage() {
  cat <<'EOF'
Usage:
  source bin/smart-proxy.sh on [--profile NAME] [--proxy-host HOST] [--http-port PORT] [--no-proxy LIST] [--git on|off] [--skip-connectivity-check]
  source bin/smart-proxy.sh off
  source bin/smart-proxy.sh restore
  bash bin/smart-proxy.sh status
  bash bin/smart-proxy.sh doctor [--profile NAME] [--proxy-host HOST] [--http-port PORT] [--no-proxy LIST]
  bash bin/smart-proxy.sh print-env [--profile NAME] [--proxy-host HOST] [--http-port PORT] [--no-proxy LIST]

Commands:
  on         Export proxy variables into the current shell
  off        Unset proxy variables from the current shell
  restore    Restore previously backed-up Git proxy settings
  status     Show current shell, state, and Git proxy status
  doctor     Run prerequisite diagnostics and port reachability checks
  print-env  Print export statements without modifying the caller shell
  help       Show this help message

Notes:
  - `on`, `off`, and `restore` must be sourced.
  - `status`, `doctor`, and `print-env` may be run with bash.
  - `on` performs a TCP reachability check by default unless --skip-connectivity-check is used.
EOF
}

smart_proxy_profile_path() {
  local profile
  profile="${1:-$(smart_proxy_effective_profile)}"
  printf '%s\n' "$SMART_PROXY_ROOT/profiles/${profile}.env"
}

smart_proxy_load_profile_file() {
  local profile path
  profile="${1:-$(smart_proxy_effective_profile)}"
  path="$(smart_proxy_profile_path "$profile")"

  if [ ! -f "$path" ]; then
    smart_proxy_err "Profile not found: $profile"
    smart_proxy_err "Expected file: $path"
    return 1
  fi

  unset SMART_PROXY_PROFILE_NO_PROXY
  # shellcheck disable=SC1090
  . "$path"

  if [ -z "${SMART_PROXY_PROFILE_NO_PROXY:-}" ]; then
    smart_proxy_err "Profile file did not define SMART_PROXY_PROFILE_NO_PROXY: $path"
    return 1
  fi

  return 0
}

smart_proxy_detect_gateway() {
  ip route show default 2>/dev/null | awk '{print $3}' | head -n 1
}

smart_proxy_is_wsl() {
  if [ -n "${WSL_DISTRO_NAME:-}" ]; then
    return 0
  fi

  if grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null; then
    return 0
  fi

  return 1
}

smart_proxy_effective_proxy_host() {
  if [ -n "${SMART_PROXY_PROXY_HOST:-}" ]; then
    printf '%s\n' "$SMART_PROXY_PROXY_HOST"
    return 0
  fi

  if smart_proxy_load_state >/dev/null 2>&1 && [ -n "${SP_STATE_PROXY_HOST:-}" ]; then
    printf '%s\n' "$SP_STATE_PROXY_HOST"
    return 0
  fi

  smart_proxy_detect_gateway
}

smart_proxy_effective_http_port() {
  if [ -n "${SMART_PROXY_HTTP_PORT:-}" ]; then
    printf '%s\n' "$SMART_PROXY_HTTP_PORT"
    return 0
  fi

  if smart_proxy_load_state >/dev/null 2>&1 && [ -n "${SP_STATE_HTTP_PORT:-}" ]; then
    printf '%s\n' "$SP_STATE_HTTP_PORT"
    return 0
  fi

  printf '%s\n' '7897'
}

smart_proxy_effective_profile() {
  if [ -n "${SMART_PROXY_PROFILE:-}" ]; then
    printf '%s\n' "$SMART_PROXY_PROFILE"
    return 0
  fi

  if smart_proxy_load_state >/dev/null 2>&1 && [ -n "${SP_STATE_PROFILE:-}" ]; then
    printf '%s\n' "$SP_STATE_PROFILE"
    return 0
  fi

  printf '%s\n' "$SMART_PROXY_DEFAULT_PROFILE"
}

smart_proxy_effective_no_proxy() {
  if [ -n "${SMART_PROXY_NO_PROXY:-}" ]; then
    printf '%s\n' "$SMART_PROXY_NO_PROXY"
    return 0
  fi

  if smart_proxy_load_profile_file "$(smart_proxy_effective_profile)"; then
    printf '%s\n' "$SMART_PROXY_PROFILE_NO_PROXY"
    return 0
  fi

  return 1
}

smart_proxy_git_status() {
  local git_http git_https
  git_http="$(git config --global --get http.proxy 2>/dev/null || true)"
  git_https="$(git config --global --get https.proxy 2>/dev/null || true)"

  printf 'git http.proxy: %s\n' "${git_http:-<unset>}"
  printf 'git https.proxy: %s\n' "${git_https:-<unset>}"
}

smart_proxy_backup_git() {
  SMART_PROXY_PREVIOUS_GIT_HTTP_PROXY="$(git config --global --get http.proxy 2>/dev/null || true)"
  SMART_PROXY_PREVIOUS_GIT_HTTPS_PROXY="$(git config --global --get https.proxy 2>/dev/null || true)"
}

smart_proxy_apply_git_proxy() {
  local host port proxy_url
  host="$(smart_proxy_effective_proxy_host)"
  port="$(smart_proxy_effective_http_port)"

  if [ -z "$host" ] || [ -z "$port" ]; then
    smart_proxy_err "Cannot apply Git proxy without proxy host and HTTP port."
    return 1
  fi

  proxy_url="http://${host}:${port}"
  git config --global http.proxy "$proxy_url"
  git config --global https.proxy "$proxy_url"
}

smart_proxy_restore_git() {
  smart_proxy_load_state || {
    smart_proxy_err "No saved state found at $SMART_PROXY_STATE_FILE"
    return 1
  }

  if [ -n "${SP_STATE_PREVIOUS_GIT_HTTP_PROXY:-}" ]; then
    git config --global http.proxy "$SP_STATE_PREVIOUS_GIT_HTTP_PROXY"
  else
    git config --global --unset http.proxy 2>/dev/null || true
  fi

  if [ -n "${SP_STATE_PREVIOUS_GIT_HTTPS_PROXY:-}" ]; then
    git config --global https.proxy "$SP_STATE_PREVIOUS_GIT_HTTPS_PROXY"
  else
    git config --global --unset https.proxy 2>/dev/null || true
  fi
}

smart_proxy_test_tcp_port() {
  local host port
  host="$1"
  port="$2"

  if [ -z "$host" ] || [ -z "$port" ]; then
    return 1
  fi

  timeout "$SMART_PROXY_CONNECT_TIMEOUT" bash -c "</dev/tcp/$host/$port" >/dev/null 2>&1
}

smart_proxy_validate_http_port() {
  local host port
  host="$(smart_proxy_effective_proxy_host)"
  port="$(smart_proxy_effective_http_port)"

  if [ -z "$host" ]; then
    smart_proxy_err "Could not determine proxy host. Use --proxy-host HOST."
    return 1
  fi

  if [ -z "$port" ]; then
    smart_proxy_err "Could not determine HTTP proxy port. Use --http-port PORT."
    return 1
  fi

  if ! smart_proxy_test_tcp_port "$host" "$port"; then
    smart_proxy_err "Could not reach ${host}:${port} from WSL."
    smart_proxy_err "Possible causes: Windows proxy app not running, wrong port, allow-lan disabled, or firewall blocking access."
    return 1
  fi

  return 0
}

smart_proxy_emit_exports() {
  local host port no_proxy
  host="$(smart_proxy_effective_proxy_host)"
  port="$(smart_proxy_effective_http_port)"
  no_proxy="$(smart_proxy_effective_no_proxy)" || return 1

  if [ -z "$host" ]; then
    smart_proxy_err "Could not determine proxy host. Use --proxy-host HOST."
    return 1
  fi

  cat <<EOF
export http_proxy="http://${host}:${port}"
export https_proxy="http://${host}:${port}"
export HTTP_PROXY="http://${host}:${port}"
export HTTPS_PROXY="http://${host}:${port}"
export no_proxy="${no_proxy}"
export NO_PROXY="${no_proxy}"
EOF
}

smart_proxy_emit_unsets() {
  cat <<'EOF'
unset http_proxy
unset https_proxy
unset HTTP_PROXY
unset HTTPS_PROXY
unset no_proxy
unset NO_PROXY
EOF
}

smart_proxy_cmd_on() {
  local exports host port resolved_no_proxy profile
  smart_proxy_require_sourced || return 1

  profile="$(smart_proxy_effective_profile)"
  host="$(smart_proxy_effective_proxy_host)"
  port="$(smart_proxy_effective_http_port)"
  resolved_no_proxy="$(smart_proxy_effective_no_proxy)" || return 1

  if [ "${SMART_PROXY_SKIP_CONNECTIVITY_CHECK:-0}" != "1" ]; then
    smart_proxy_validate_http_port || return 1
  fi

  exports="$(smart_proxy_emit_exports)" || return 1
  eval "$exports"

  if [ "${SMART_PROXY_GIT_MODE:-off}" = "on" ]; then
    smart_proxy_backup_git
    smart_proxy_apply_git_proxy || return 1
  fi

  smart_proxy_save_state "$profile" "$host" "$port" "${SMART_PROXY_SOCKS_PORT:-}" "$resolved_no_proxy" "${SMART_PROXY_GIT_MODE:-off}"

  smart_proxy_log "smart-proxy enabled for current shell"
  smart_proxy_log "profile: $profile"
  smart_proxy_log "proxy: ${http_proxy:-<unset>}"
  smart_proxy_log "no_proxy: ${no_proxy:-<unset>}"
  if [ "${SMART_PROXY_GIT_MODE:-off}" = "on" ]; then
    smart_proxy_log "git proxy: applied and previous values backed up"
  fi
}

smart_proxy_cmd_off() {
  smart_proxy_require_sourced || return 1
  eval "$(smart_proxy_emit_unsets)"
  smart_proxy_log "smart-proxy disabled for current shell"
  smart_proxy_log "Git proxy configuration was left unchanged. Use restore if you previously enabled --git on."
}

smart_proxy_cmd_restore() {
  smart_proxy_require_sourced || return 1
  smart_proxy_restore_git || return 1
  smart_proxy_log "Git proxy settings restored from state file"
}

smart_proxy_cmd_status() {
  local last_profile last_host last_http_port last_no_proxy last_git_mode
  last_profile='<none>'
  last_host='<none>'
  last_http_port='<none>'
  last_no_proxy='<none>'
  last_git_mode='<none>'

  if smart_proxy_load_state >/dev/null 2>&1; then
    last_profile="${SP_STATE_PROFILE:-<none>}"
    last_host="${SP_STATE_PROXY_HOST:-<none>}"
    last_http_port="${SP_STATE_HTTP_PORT:-<none>}"
    last_no_proxy="${SP_STATE_NO_PROXY:-<none>}"
    last_git_mode="${SP_STATE_GIT_MODE:-<none>}"
  fi

  printf 'project root: %s\n' "$SMART_PROXY_ROOT"
  printf 'state file: %s\n' "$SMART_PROXY_STATE_FILE"
  printf 'current profile: %s\n' "$(smart_proxy_effective_profile)"
  printf 'http_proxy: %s\n' "${http_proxy:-<unset>}"
  printf 'https_proxy: %s\n' "${https_proxy:-<unset>}"
  printf 'no_proxy: %s\n' "${no_proxy:-<unset>}"
  printf 'last saved profile: %s\n' "$last_profile"
  printf 'last saved proxy host: %s\n' "$last_host"
  printf 'last saved HTTP port: %s\n' "$last_http_port"
  printf 'last saved no_proxy: %s\n' "$last_no_proxy"
  printf 'last saved git mode: %s\n' "$last_git_mode"
  smart_proxy_git_status
}

smart_proxy_cmd_doctor() {
  local rc wsl_status gateway profile profile_path host port no_proxy state_status tcp_status
  rc=0
  gateway="$(smart_proxy_detect_gateway)"
  profile="$(smart_proxy_effective_profile)"
  profile_path="$(smart_proxy_profile_path "$profile")"
  host="$(smart_proxy_effective_proxy_host)"
  port="$(smart_proxy_effective_http_port)"
  no_proxy="$(smart_proxy_effective_no_proxy 2>/dev/null || true)"

  if smart_proxy_is_wsl; then
    wsl_status='yes'
  else
    wsl_status='no'
    rc=1
  fi

  if [ -f "$SMART_PROXY_STATE_FILE" ]; then
    state_status='present'
  else
    state_status='absent'
  fi

  if [ -f "$profile_path" ]; then
    :
  else
    rc=1
  fi

  if [ -n "$host" ] && [ -n "$port" ] && smart_proxy_test_tcp_port "$host" "$port"; then
    tcp_status='reachable'
  else
    tcp_status='unreachable'
    rc=1
  fi

  printf 'WSL detected: %s\n' "$wsl_status"
  printf 'default gateway candidate: %s\n' "${gateway:-<not detected>}"
  printf 'selected profile: %s\n' "$profile"
  printf 'profile file: %s\n' "$profile_path"
  printf 'state file: %s (%s)\n' "$SMART_PROXY_STATE_FILE" "$state_status"
  printf 'selected proxy host: %s\n' "${host:-<not set>}"
  printf 'selected HTTP proxy port: %s\n' "${port:-<not set>}"
  printf 'effective no_proxy: %s\n' "${no_proxy:-<not resolved>}"
  printf 'HTTP proxy TCP reachability: %s\n' "$tcp_status"
  printf '\n'
  smart_proxy_git_status
  printf '\n'

  if [ "$wsl_status" = 'no' ]; then
    printf 'Doctor note: this does not look like a WSL environment.\n'
  fi

  if [ -z "$gateway" ]; then
    printf 'Doctor note: no default gateway detected. Auto host detection may fail; use --proxy-host HOST.\n'
  fi

  if [ ! -f "$profile_path" ]; then
    printf 'Doctor note: profile file is missing. Create %s or choose another --profile.\n' "$profile_path"
  fi

  if [ "$tcp_status" = 'unreachable' ]; then
    printf 'Doctor note: WSL could not open a TCP connection to %s:%s.\n' "${host:-<unknown>}" "${port:-<unknown>}"
    printf 'Possible causes: Windows proxy app not running, wrong port, allow-lan disabled, or firewall blocking access.\n'
  fi

  if [ "$rc" -eq 0 ]; then
    printf 'Doctor verdict: basic prerequisites look good for shell-level HTTP proxy usage.\n'
  else
    printf 'Doctor verdict: prerequisite failures detected. Fix the notes above before using `on`.\n'
  fi

  return "$rc"
}

smart_proxy_cmd_print_env() {
  smart_proxy_emit_exports
}

smart_proxy_parse_args() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --profile)
        SMART_PROXY_PROFILE="$2"
        shift 2
        ;;
      --proxy-host)
        SMART_PROXY_PROXY_HOST="$2"
        shift 2
        ;;
      --http-port)
        SMART_PROXY_HTTP_PORT="$2"
        shift 2
        ;;
      --socks-port)
        SMART_PROXY_SOCKS_PORT="$2"
        shift 2
        ;;
      --no-proxy)
        SMART_PROXY_NO_PROXY="$2"
        shift 2
        ;;
      --git)
        SMART_PROXY_GIT_MODE="$2"
        shift 2
        ;;
      --skip-connectivity-check)
        SMART_PROXY_SKIP_CONNECTIVITY_CHECK=1
        shift
        ;;
      --help|-h)
        smart_proxy_usage
        return 1
        ;;
      *)
        smart_proxy_err "Unknown option: $1"
        return 1
        ;;
    esac
  done
}

smart_proxy_main() {
  local command
  command="${1:-help}"
  if [ "$#" -gt 0 ]; then
    shift
  fi

  smart_proxy_parse_args "$@" || return 1

  case "$command" in
    on)
      smart_proxy_cmd_on
      ;;
    off)
      smart_proxy_cmd_off
      ;;
    restore)
      smart_proxy_cmd_restore
      ;;
    status)
      smart_proxy_cmd_status
      ;;
    doctor)
      smart_proxy_cmd_doctor
      ;;
    print-env)
      smart_proxy_cmd_print_env
      ;;
    help)
      smart_proxy_usage
      ;;
    *)
      smart_proxy_err "Unknown command: $command"
      smart_proxy_usage
      return 1
      ;;
  esac
}

smart_proxy_main "$@"
