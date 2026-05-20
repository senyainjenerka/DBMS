# SSMS Lite Lab Studio

Отдельный интерфейс для лабораторных SQL в стиле "урезанного SSMS".

## Запуск

```powershell
cd d:\docker_lab\webapp_ssms
npm start
```

Открыть: `http://localhost:3310`

## Что умеет

- Lab Explorer (`lab1..lab8`, `ticket_restore_import`)
- Выбор скрипта и загрузка содержимого в SQL editor
- Автоподстановка целевого контейнера и default database при выборе скрипта
- Гибкие параметры подключения (`container/host`, server, port, db, login, password)
- Автоподстановка host-портов по контейнеру (`sql1->14331`, `sql2->14332`, `sql3->14333`) в режиме `host`
- Проверка host-mode: если на хосте нет `sqlcmd`, режим `host` блокируется с понятной ошибкой
- Параметры лабораторий и пользовательские параметры скрипта
- Для `lab7` можно задать `deadlockEmail` (почта получателя уведомлений о deadlock)
- Запуск всей лабы через `lab_control.ps1`
- Отдельный сценарий `Lab7 Deadlock Demo` (параллельные сессии A/B для реальной имитации deadlock)
- Запуск SQL-скрипта как шаблона (`{{paramName}}` подстановка)
- Ad-hoc SQL query запуск (мини-режим SSMS)
- Очередь задач + live log (SSE)
- Авто-отчеты по каждому запуску в `webapp_ssms/reports/*.md` и `*.pdf`
- PDF-отчет включает расширенный контекст: параметры запуска, метрики, ошибки и подробный хвост логов

## API

- `GET /api/health`
- `GET /api/labs`
- `GET /api/status`
- `GET /api/jobs`
- `GET /api/jobs/:id`
- `GET /api/jobs/:id/stream`
- `GET /api/reports`
- `GET /api/reports/:name` (`.md` как JSON-preview, `.pdf` как inline-файл)
- `POST /api/actions/up`
- `POST /api/actions/lab7-deadlock`
- `POST /api/actions/run-lab`
- `POST /api/actions/preview-script`
- `POST /api/actions/run-script`
- `POST /api/actions/run-query`

## Важно

- Исходный `webapp` не изменяется, это отдельное приложение-пример.
- Для SQL-запуска через режим `container` используется `docker exec ... sqlcmd` внутри контейнера.
- Для режима `host` нужен `sqlcmd` на хосте.
