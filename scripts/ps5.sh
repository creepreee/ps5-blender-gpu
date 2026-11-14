#!/usr/bin/env bash
# SSH wrapper for the PS5.
#
#   ./scripts/ps5.sh                  -> interactive shell
#   ./scripts/ps5.sh 'uname -a'       -> run one command
#   ./scripts/ps5.sh -c 'cmd'         -> same, explicit form
#
# Auth: key-based login is already configured on this machine, so no password is
# needed. Password login is ps5 / 2024 if you ever rebuild the host key store
# (requires sshpass, which is not installed on Windows by default).
set -euo pipefail

HOST="${PS5_HOST:-ps5}"
USER_NAME="${PS5_USER:-ps5}"

if [ $# -eq 0 ]; then
  exec ssh -o ConnectTimeout=10 "${USER_NAME}@${HOST}"
fi

if [ "$1" = "-c" ]; then
  shift
fi

exec ssh -o ConnectTimeout=10 "${USER_NAME}@${HOST}" "$*"
