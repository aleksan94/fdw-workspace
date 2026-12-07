#!/usr/bin/env bash
set -euo pipefail

workspace_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

while IFS= read -r network || [[ -n "$network" ]]; do
    case "$network" in
        ''|\#*) continue ;;
    esac

    if docker network inspect "$network" >/dev/null 2>&1; then
        printf 'Сеть уже существует: %s\n' "$network"
        continue
    fi

    if docker network create --driver bridge -- "$network" >/dev/null ||
        docker network inspect "$network" >/dev/null; then
        printf 'Сеть готова: %s\n' "$network"
    else
        exit 1
    fi
done < "$workspace_dir/docker-networks.txt"
