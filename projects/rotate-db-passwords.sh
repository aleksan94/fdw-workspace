mariadb_query() {
    local password=$1 sql=$2
    shift 2
    printf '%s\n%s\n' "$password" "$sql" |
        "${project_compose[@]}" exec -T "$db_service" sh -c '
            IFS= read -r MYSQL_PWD || exit 1
            export MYSQL_PWD
            exec mariadb --batch --skip-column-names --raw "$@"
        ' sh "$@"
}

sql_literal() {
    local value=${1//\'/\'\'}
    printf "'%s'" "$value"
}

rotate_db_passwords() (
    local db_service=$1 prefix=$2
    local username_key="${prefix}_DB_USERNAME"
    local database_key="${prefix}_DB_DATABASE"
    local password_key="${prefix}_DB_PASSWORD"
    local root_key="${prefix}_DB_ROOT_PASSWORD"
    local username database app_password root_password current_password
    local root_hosts app_hosts host sql root_local= published container gateway

    if [[ ! -v "$username_key" || ! -v "$database_key" || ! -v "$password_key" ]]; then
        printf 'Задайте %s, %s и %s в .workspace/.env.\n' "$username_key" "$database_key" "$password_key" >&2
        exit 1
    fi
    username=${!username_key}
    database=${!database_key}
    app_password=${!password_key}
    root_password=${!root_key-$app_password}
    if [[ -z "$username" || -z "$database" || "$username$database$app_password$root_password" == *$'\n'* || "$username$database$app_password$root_password" == *$'\r'* ]]; then
        printf '%s\n' 'Имена пользователя и базы должны быть непустыми. Настройки должны занимать одну строку.' >&2
        exit 1
    fi
    if [[ "$username" == root && "$app_password" != "$root_password" ]]; then
        printf '%s\n' 'Для подключения приложения под root оба новых пароля должны совпадать.' >&2
        exit 1
    fi
    if [[ "$project" == LkBack && ( -z "$app_password" || -z "$root_password" || ! -v "$root_key" ) ]]; then
        printf 'Задайте непустые %s и %s в .workspace/.env.\n' "$password_key" "$root_key" >&2
        exit 1
    fi

    # Resolve the published endpoint before making any changes.
    published=$("${project_compose[@]}" port "$db_service" 3306)
    container=$("${project_compose[@]}" ps -q "$db_service")
    gateway=$(docker inspect --format '{{range .NetworkSettings.Networks}}{{.Gateway}}{{end}}' "$container")
    if [[ -z "$gateway" || ! "${published##*:}" =~ ^[0-9]+$ ]]; then
        printf '%s\n' 'Не удалось определить опубликованный адрес MariaDB.' >&2
        exit 1
    fi

    cd "$project_path"
    flock -n 9 || { printf '%s\n' 'Обновление паролей уже запущено.' >&2; exit 1; }
    IFS= read -rs -p 'Текущий пароль root в MariaDB: ' current_password </dev/tty
    printf '\n'

    root_hosts=$(mariadb_query "$current_password" "SELECT Host FROM mysql.user WHERE User = 'root'" -u root) || {
        printf '%s\n' 'Вход с текущим паролем root не удался.' >&2
        exit 1
    }
    if ! mariadb_query "$current_password" 'SELECT DATABASE()' -u root "--database=$database" >/dev/null; then
        printf '%s\n' 'Проверьте имя базы. Задача обновляет пароли существующей базы.' >&2
        exit 1
    fi
    if [[ "$username" != root ]]; then
        app_hosts=$(mariadb_query "$current_password" "SET SESSION sql_mode='NO_BACKSLASH_ESCAPES'; SELECT Host FROM mysql.user WHERE User = $(sql_literal "$username")" -u root)
        if [[ -z "$app_hosts" ]]; then
            printf '%s\n' 'Учётная запись приложения отсутствует. Эта задача обновляет пароли существующих пользователей.' >&2
            exit 1
        fi
    fi

    sql="SET SESSION sql_mode='NO_BACKSLASH_ESCAPES';"$'\n'
    if [[ "$username" != root ]]; then
        while IFS= read -r host; do
            sql+="SET PASSWORD FOR $(sql_literal "$username")@$(sql_literal "$host") = PASSWORD($(sql_literal "$app_password"));"$'\n'
        done <<< "$app_hosts"
    fi
    while IFS= read -r host; do
        if [[ "$host" == localhost ]]; then
            root_local="SET PASSWORD FOR 'root'@'localhost' = PASSWORD($(sql_literal "$root_password"));"
        else
            sql+="SET PASSWORD FOR 'root'@$(sql_literal "$host") = PASSWORD($(sql_literal "$root_password"));"$'\n'
        fi
    done <<< "$root_hosts"
    if ! mariadb_query "$current_password" "$sql$root_local" -u root >/dev/null 2>&1; then
        printf '%s\n' 'MariaDB не выполнила все изменения. Часть паролей могла обновиться. Проверьте вход и повторите задачу с действующим паролем root.' >&2
        exit 1
    fi

    mariadb_query "$root_password" 'SELECT CURRENT_USER()' -u root
    mariadb_query "$app_password" 'SELECT CURRENT_USER()' -u "$username" "--database=$database" --protocol=tcp -h "$gateway" -P "${published##*:}"
    if [[ "$username" != root && $'\n'"$root_hosts"$'\n' == *$'\n%\n'* ]]; then
        mariadb_query "$root_password" 'SELECT CURRENT_USER()' -u root --protocol=tcp -h "$gateway" -P "${published##*:}"
    fi

    if declare -F prepare_start >/dev/null; then
        prepare_start
    fi
    # Refresh the application even if Compose cannot detect changes in its bind-mounted .env.
    "${project_compose[@]}" up -d --no-build --no-deps --force-recreate "$build_service"
) 9<"$project_path"
