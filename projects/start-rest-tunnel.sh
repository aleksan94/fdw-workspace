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
: "${SSH_PASSWORD_FILE:?Укажите SSH_PASSWORD_FILE в .env.tunnel}"

case "${1:-rest}" in
    rest) forward="${SSH_FORWARD:?Укажите SSH_FORWARD в .env.tunnel}" ;;
    database) forward="${SSH_FORWARD_DB:?Укажите SSH_FORWARD_DB в .env.tunnel}" ;;
    *) printf 'Неизвестный туннель: %s\n' "$1" >&2; exit 2 ;;
esac

exec sshpass -f "$SSH_PASSWORD_FILE" ssh -N -o LogLevel=VERBOSE \
    -p "$SSH_PORT" -L "$forward" -o ServerAliveInterval=60 \
    -o ExitOnForwardFailure=yes -- "$SSH_TARGET"
