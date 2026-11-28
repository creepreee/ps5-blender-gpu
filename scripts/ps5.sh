#!/usr/bin/env bash
# SSH wrapper for the PS5.
#
#   ./scripts/ps5.sh                  -> interactive shell
#   ./scripts/ps5.sh 'uname -a'       -> run one command
#   ./scripts/ps5.sh -c 'cmd'         -> same, explicit form
#
# Auth: key-based login only. Copy your public key to the console once
#   ssh-copy-id ps5@ps5
# and set PS5_HOST / PS5_USER if yours differs from the defaults below.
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
