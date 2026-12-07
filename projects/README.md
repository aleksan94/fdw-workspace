# Проекты FDW

Запускайте команды из `.workspace`. Доступные проекты — `CRM`, `LkBack` и `LkFront`.

```bash
bash project.sh CRM install
bash project.sh CRM build
bash project.sh CRM start
bash project.sh CRM compose ps
```

`install` устанавливает зависимости через прокси, `build` собирает образ через прокси, `start` запускает уже собранный проект. Адрес прокси задаётся через `FDW_PROXY_URL` в `.workspace/.env`.

Чтобы добавить проект, создайте каталог в `projects/` по образцу существующего. В `project.conf` задаются путь к репозиторию, исходные Compose-файлы, сервисы сборки и команды установки. В `compose.tools.yml` задаётся контейнер для установки зависимостей. Общие настройки инструментов наследуются из `projects/compose.tools.yml`.

## Локальные настройки Compose

Редактируйте `projects/<проект>/compose.override.yml`. Этот файл применяется поверх исходных Compose-файлов при сборке, запуске и проверке конфигурации.

Например, чтобы передать значение из `.workspace/.env` в контейнер CRM, добавьте `FDW_CRM_LOG_LEVEL=debug` в этот файл и добавьте поле `environment` к существующему сервису `laravel.test` в `projects/CRM/compose.override.yml` рядом с `ports`:

```yaml
    environment:
      LOG_LEVEL: "${FDW_CRM_LOG_LEVEL:-info}"
```

`.workspace/.env` задаёт значения для подстановки. Поле `environment` передаёт выбранные значения в контейнер. Для томов и `env_file` относительные пути считаются от каталога исходного Compose-файла проекта. Например, `../.workspace/shared` из override CRM указывает на `.workspace/shared`.

## Порты

Добавьте нужные переменные в `.workspace/.env`. Например, эти значения разводят HTTP-порты CRM и ЛК Backend, а также порты двух MariaDB.

```dotenv
FDW_CRM_HTTP_PORT=8081
FDW_LK_BACKEND_DB_PORT=3307
```

Переменные портов перечислены в `compose.override.yml` каждого проекта. Они меняют опубликованные порты на хосте. Без этих переменных действуют прежние значения проектов.

Запускайте команды из `.workspace`. Вместо `CRM` можно указать `LkBack` или `LkFront`.

```bash
bash project.sh CRM compose config
bash project.sh CRM start
bash project.sh CRM compose ps
```

Задача VS Code «FDW | Запустить проект» использует те же настройки. Для запуска по-прежнему нужны проектные `.env` и Docker-сети, указанные в исходных Compose-файлах.

Списки `ports: !override` целиком заменяют публикации соответствующих сервисов. Если проект добавит новый публикуемый порт, добавьте его и в файл workspace.

## Настройки и пересоздание MariaDB

В `.workspace/.env.example` перечислены настройки глобального запуска. Для
нового workspace скопируйте его в `.workspace/.env` и задайте свои пароли.
При переносе существующей базы используйте её текущие учётные данные. Файлы
`.env` приложений по-прежнему нужны для настроек Laravel, Nuxt и интеграций.

`FDW_CRM_DB_*` и `FDW_LK_BACKEND_DB_*` задают подключение приложения и
параметры инициализации MariaDB. При глобальном запуске CRM скрипт синхронизирует
ключи `DB_*` в локальном `.env` CRM. PHPUnit по-прежнему может выбрать свою
базу `crm_test`. ЛК Backend получает настройки подключения через окружение
контейнера. ЛК Frontend работает через API и отдельно к MariaDB не подключается.

`DB_PORT` с префиксом проекта — опубликованный порт на хосте.
`DB_INTERNAL_PORT` — порт MariaDB для приложения внутри Docker. Обычно это
`3306`, даже при пробросе ЛК на `3307`.

После изменения опубликованного порта запустите проект штатно из
`.workspace`. Compose пересоздаст нужные контейнеры с тем же томом.

```bash
bash project.sh CRM start
bash project.sh LkBack start
```

MariaDB применяет имя базы, имя пользователя и пароли из окружения при
инициализации пустого тома. Чтобы сохранить данные, сначала измените учётную
запись в самой MariaDB или создайте нужную схему и перенесите в неё данные.
Затем обновите `.workspace/.env` и запустите проект. Если Laravel использует
кэш конфигурации, очистите его через `php artisan config:clear` в контейнере
приложения. Для CRM при смене пароля root также проверьте настройки доступа
`crm_test` в вашей тестовой среде.

Для чистой инициализации локальной базы остановите проект, удалите **только
его том MariaDB** и снова запустите проект. Удаление тома стирает все базы в нём.
Команды для стандартных имён томов:

```bash
# Только CRM
bash project.sh CRM compose down
docker volume rm capybara-crm-ui_sail-mariadb
bash project.sh CRM start
bash project.sh CRM compose exec laravel.test php artisan migrate

# Только ЛК Backend, миграции запускаются через entrypoint
bash project.sh LkBack compose down
docker volume rm lk-backend_dbdata
bash project.sh LkBack start
```

### Обновление паролей с сохранением тома

Запишите новые пароли в `.workspace/.env` и запустите в VS Code задачу
**FDW | Обновить пароли БД** или вызовите её из терминала:

```bash
bash project.sh LkBack rotate-db-passwords
bash project.sh CRM rotate-db-passwords
```

MariaDB должна быть запущена. Задача запросит действующий пароль `root`
со скрытым вводом. Если действующий пароль пустой, нажмите Enter. Задача
обновит существующие учётные записи, проверит вход через опубликованный
порт и пересоздаст контейнер приложения. Для CRM, если приложение использует
`root`, новые пароли приложения и администратора должны совпадать.
После смены пароля обновите сохранённые подключения в DBeaver и других клиентах.
