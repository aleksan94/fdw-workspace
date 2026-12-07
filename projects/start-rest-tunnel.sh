#!/usr/bin/env bash
set -euo pipefail

workspace_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
config_file="$workspace_dir/.env.tunnel"

if [[ ! -f "$config_file" ]]; then
    printf '%s\n' 'Создайте .env.tunnel из .env.tunnel.example и укажите параметры SSH-туннеля.' >&2
    exit 1
fi

source "$config_file"

: "${SSH_TARGET:?Укажите SSH_TARGET в .env.tunnel}"
: "${SSH_PORT:?Укажите SSH_PORT в .env.tunnel}"
: "${SSH_FORWARD:?Укажите SSH_FORWARD в .env.tunnel}"
: "${SSH_PASSWORD_FILE:?Укажите SSH_PASSWORD_FILE в .env.tunnel}"

exec sshpass -f "$SSH_PASSWORD_FILE" ssh -N -o LogLevel=VERBOSE \
    -p "$SSH_PORT" -L "$SSH_FORWARD" -o ServerAliveInterval=60 \
    -o ExitOnForwardFailure=yes -- "$SSH_TARGET"
