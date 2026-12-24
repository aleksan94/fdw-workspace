#!/usr/bin/env bash
set -euo pipefail

workspace_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

if [[ -f "$workspace_dir/.env" ]]; then
    set -a
    source "$workspace_dir/.env"
    set +a
fi

export WWWUSER="$(id -u)"
export WWWGROUP="$(id -g)"

project="${1:-}"
if [[ ! "$project" =~ ^[[:alnum:]_-]+$ || ! -f "$workspace_dir/projects/$project/project.conf" ]]; then
    printf '%s\n' 'Укажите проект из каталога projects.' >&2
    exit 2
fi

project_config="$workspace_dir/projects/$project"
source "$project_config/project.conf"
project_path="$workspace_dir/../$project_dir"

project_compose=(docker compose)
for file in "${compose_files[@]}"; do
    project_compose+=(-f "$project_path/$file")
done
project_compose+=(-f "$project_config/compose.override.yml")

tools_compose=(docker compose -p fdw-tools --project-directory "$workspace_dir"
    -f "$project_config/compose.tools.yml")

build_proxy_override() {
    printf 'services:\n'
    for service in "${build_proxy_services[@]}"; do
        printf '  %s:\n' "$service"
        cat <<'YAML'
    build:
      network: host
      args:
        HTTP_PROXY: ${FDW_PROXY_URL:-http://127.0.0.1:10808}
        HTTPS_PROXY: ${FDW_PROXY_URL:-http://127.0.0.1:10808}
        http_proxy: ${FDW_PROXY_URL:-http://127.0.0.1:10808}
        https_proxy: ${FDW_PROXY_URL:-http://127.0.0.1:10808}
YAML
    done
}

build_image() {
    cd "$project_path"
    build_proxy_override | "${project_compose[@]}" -f - build "$build_service"
}

sync_project_env() (
    local file=$1 temporary
    shift
    if [[ ! -f "$file" ]]; then
        printf 'Создайте %s/%s из примера проекта.\n' "$PWD" "$file" >&2
        exit 1
    fi

    temporary="$(mktemp "./$file.XXXXXXXX")"
    trap 'rm -f -- "$temporary"' EXIT
    awk '
        BEGIN {
            for (i = 1; i < ARGC - 1; i++) {
                key = ARGV[i]
                sub(/=.*/, "", key)
                replacement[key] = ARGV[i]
                keys[i] = key
                ARGV[i] = ""
            }
        }
        {
            key = $0
            sub(/^[[:space:]]*(export[[:space:]]+)?/, "", key)
            sub(/[[:space:]]*=.*/, "", key)
            if (key in replacement) {
                if (!seen[key]++) print replacement[key]
            } else print
        }
        END {
            for (i = 1; i < ARGC - 1; i++)
                if (!seen[keys[i]]) print replacement[keys[i]]
        }
    ' "$@" "$file" > "$temporary"
    if ! cmp -s -- "$file" "$temporary"; then
        chmod --reference="$file" "$temporary"
        mv -T -- "$temporary" "$file"
    fi
)

reinstall_dependencies() (
    local backup directory
    local -a prepared=()

    backup="$(mktemp -d "$project_path/.dependency-backup.XXXXXXXX")"

    rollback_dependencies() {
        local status=$? directory
        trap - EXIT INT TERM
        if (( status != 0 )); then
            mkdir -p "$backup/failed"
            for directory in "${prepared[@]}"; do
                if [[ -e "$directory" || -L "$directory" ]]; then
                    mkdir -p "$backup/failed/$(dirname -- "$directory")"
                    mv -T -- "$directory" "$backup/failed/$directory" || continue
                fi
                if [[ -e "$backup/$directory" || -L "$backup/$directory" ]]; then
                    mv -T -- "$backup/$directory" "$directory"
                fi
            done
        fi
        printf 'Резервная копия зависимостей: %s\n' "$backup"
        exit "$status"
    }

    trap rollback_dependencies EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    for directory in "$@"; do
        if [[ -e "$directory" || -L "$directory" ]]; then
            mkdir -p "$backup/$(dirname -- "$directory")"
            mv -T -- "$directory" "$backup/$directory"
        fi
        prepared+=("$directory")
    done

    (install_dependencies)
)

case "${2:-install}" in
    build)
        build_image
        ;;
    start)
        cd "$project_path"
        if declare -F prepare_start >/dev/null; then
            prepare_start
        fi
        exec "${project_compose[@]}" up -d --no-build
        ;;
    exec)
        cd "$project_path"
        shift 2
        if (( $# == 0 )); then
            set -- sh
        fi
        exec "${project_compose[@]}" exec "$build_service" "$@"
        ;;
    run-php)
        if [[ ! -v php_app_dir ]]; then
            printf '%s\n' 'Запуск run.php доступен для CRM и LkBack.' >&2
            exit 2
        fi

        script=.vscode/scripts/run.php
        cd "$project_path"
        if [[ ! -f "$php_app_dir/$script" ]]; then
            printf 'Создайте локальный скрипт %s.\n' "$project_path/$php_app_dir/$script" >&2
            exit 1
        fi

        shift 2
        exec "${project_compose[@]}" exec -w /var/www/html "$build_service" php "$script" "$@"
        ;;
    run-php-dir)
        if [[ ! -v php_app_dir ]]; then
            printf '%s\n' 'Запуск run.php доступен для CRM и LkBack.' >&2
            exit 2
        fi

        script_dir=${3:-}
        if [[ ! "$script_dir" =~ ^[[:alnum:]_-]+$ ]]; then
            printf '%s\n' 'Укажите папку скрипта в .vscode/scripts.' >&2
            exit 2
        fi

        script=".vscode/scripts/$script_dir/run.php"
        cd "$project_path"
        if [[ ! -f "$php_app_dir/$script" ]]; then
            printf 'Создайте локальный скрипт %s.\n' "$project_path/$php_app_dir/$script" >&2
            exit 1
        fi

        shift 3
        exec "${project_compose[@]}" exec -w /var/www/html "$build_service" php "$script" "$@"
        ;;
    compose)
        cd "$project_path"
        shift 2
        if [[ "${1:-}" == up ]] && declare -F prepare_start >/dev/null; then
            prepare_start
        fi
        exec "${project_compose[@]}" "$@"
        ;;
    rotate-db-passwords)
        source "$workspace_dir/projects/rotate-db-passwords.sh"
        case "$project" in
            CRM) rotate_db_passwords mysql FDW_CRM ;;
            LkBack) rotate_db_passwords db FDW_LK_BACKEND ;;
            *) printf '%s\n' 'У проекта нет локальной MariaDB.' >&2; exit 2 ;;
        esac
        ;;
    repair-deps)
        cd "$project_path"
        repair_dependencies
        ;;
    install)
        install_dependencies
        ;;
    *)
        printf '%s\n' 'Укажите действие: install, build, start, exec, run-php, run-php-dir, compose, repair-deps или rotate-db-passwords.' >&2
        exit 2
        ;;
esac
