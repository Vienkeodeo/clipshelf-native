#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WEB_DIR="${SCRIPT_DIR}/web"
STATE_DIR="${HOME}/Library/Application Support/ClipShelf"
PID_FILE="${STATE_DIR}/server.pid"
PORT_FILE="${STATE_DIR}/server.port"
LOG_FILE="${STATE_DIR}/server.log"

mkdir -p "${STATE_DIR}"

find_available_port() {
  local port
  for port in {4173..4195}; do
    if ! lsof -i "tcp:${port}" >/dev/null 2>&1; then
      echo "${port}"
      return 0
    fi
  done

  echo "4196"
}

is_pid_running() {
  local pid="$1"
  [[ -n "${pid}" ]] && kill -0 "${pid}" >/dev/null 2>&1
}

PORT=""
if [[ -f "${PID_FILE}" && -f "${PORT_FILE}" ]]; then
  EXISTING_PID="$(cat "${PID_FILE}")"
  EXISTING_PORT="$(cat "${PORT_FILE}")"
  if is_pid_running "${EXISTING_PID}"; then
    PORT="${EXISTING_PORT}"
  fi
fi

if [[ -z "${PORT}" ]]; then
  PORT="$(find_available_port)"
  (
    cd "${WEB_DIR}"
    nohup /usr/bin/python3 -m http.server "${PORT}" >"${LOG_FILE}" 2>&1 &
    echo $! >"${PID_FILE}"
  )
  echo "${PORT}" >"${PORT_FILE}"
fi

URL="http://localhost:${PORT}"

for _ in {1..20}; do
  if curl -sf "${URL}" >/dev/null 2>&1; then
    break
  fi
  sleep 0.2
done

if [[ -d "/Applications/Google Chrome.app" ]]; then
  open -a "Google Chrome" "${URL}"
else
  open "${URL}"
fi
