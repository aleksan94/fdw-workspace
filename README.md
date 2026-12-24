# Локальное окружение FDW

`.workspace` объединяет команды установки зависимостей, сборки и запуска CRM, бэкенда и фронтенда личного кабинета через Docker Compose.

## Первый запуск

Понадобятся Bash и Docker Compose. Разместите `.workspace` рядом с репозиториями `capybara-crm-ui`, `lk-backend` и `lk-frontend`. Подготовьте локальный `.env` нужного приложения по его документации.

При первой настройке из каталога `.workspace` скопируйте шаблон:

```bash
cp .env.example .env
```

Укажите в `.env` адрес прокси, свободные порты и пароли локальных баз данных. Затем подготовьте Docker-сеть и запустите проект:

```bash
bash prepare-environment.sh
bash project.sh CRM install
bash project.sh CRM build
bash project.sh CRM start
bash project.sh CRM compose ps
```

Для личного кабинета используйте `LkBack` или `LkFront` вместо `CRM`.

## VS Code

Откройте в VS Code файл [fdw.code-workspace](fdw.code-workspace) из этого каталога. Он подключает `.workspace` и три соседних репозитория по относительным путям. Общие команды доступны как задачи с префиксом «FDW |».

Рабочая область включает автоисправления ESLint при ручном сохранении. Для ЛК фронта расширение ESLint использует конфигурацию из `lk-frontend/src`.

Задача «FDW | Запустить run.php» запускает локальный PHP-скрипт в контейнере выбранного проекта. Для CRM используется `capybara-crm-ui/.vscode/scripts/run.php`, для ЛК Backend — `lk-backend/src/.vscode/scripts/run.php`. Оба пути уже игнорируются Git в своих репозиториях. Из терминала можно выполнить `bash project.sh CRM run-php` и передать аргументы после `run-php`. Задача «FDW | Запустить run.php из папки» запускает `run.php` из указанной папки в `.vscode/scripts` (например, `app-status-change` запустит `.vscode/scripts/app-status-change/run.php`); из терминала для этого выполните `bash project.sh CRM run-php-dir <папка>`.

Если CRM нужен SSH-туннель к REST API, создайте `.env.tunnel` из [.env.tunnel.example](.env.tunnel.example), укажите параметры подключения и запустите задачу «FDW | Запустить туннель REST API». Пароль читается из файла, указанного в `SSH_PASSWORD_FILE`.

Настройки Compose, портов и MariaDB описаны в [документации проектов](projects/README.md).
