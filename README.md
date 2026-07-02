# DBMS — Лабораторные работы по СУБД

Репозиторий с материалами для лабораторных работ по курсу «Системы управления базами данных» (СУБД).
Содержит SQL-скрипты, Docker-конфигурацию для развёртывания кластера SQL Server и инструменты управления.

---

## 📁 Структура проекта

```
DBMS/
├── docker-compose.yml          # Кластер из 3-х SQL Server + MailHog
├── lab_control.ps1             # PowerShell-скрипт управления лабораторными
├── start_lab_webapp.ps1        # Запуск веб-интерфейса
├── webapp_ssms/                # Веб-приложение (Node.js + Express)
│   └── server.js
├── volumes/                    # Персистентные данные контейнеров
├── скрипты/                    # SQL-скрипты по лабораторным
│   ├── скрипты лаба 1/
│   ├── скрипты лаба 2/
│   ├── скрипты лаба 3/
│   ├── скрипты лаба 4/
│   ├── скрипты лаба 5/
│   ├── скрипты лаба 6/
│   └── скрипты лаба 7/
└── SCRIPT_AUDIT.md             # Аудит изменений в скриптах
```

---

## 🐳 Docker-кластер (docker-compose.yml)

Поднимает 4 контейнера в сети `mirror_net`:

| Сервис | Образ | Порт (внешний) | Порт (внутренний) | Назначение |
|--------|-------|----------------|-------------------|------------|
| **sql1** | `mcr.microsoft.com/mssql/server:2022-latest` | 14331, 5022 | 1433, 5022 | Основной узел (Primary), Mirroring, Log Shipping, Replication, MailHog |
| **sql2** | `mcr.microsoft.com/mssql/server:2022-latest` | 14332, 5023 | 1433, 5022 | Вторичный узел (Secondary) для Mirroring |
| **sql3** | `mcr.microsoft.com/mssql/server:2022-latest` | 14333, 5024 | 1433, 5022 | Subscriber для Replication |
| **mailhog** | `mailhog/mailhog:latest` | 8025 (UI), 1025 (SMTP) | 8025, 1025 | Тестовый SMTP-сервер для Lab 7 |

**Учётные данные (все узлы):**
- Login: `sa`
- Password: `P@ssw0rd2026Str0ng!`

**Алиасы в сети:**
- `sql1.localnet`, `sql2.localnet`, `sql3.localnet`

---

## 🚀 Быстрый старт

### 1. Поднять кластер
```powershell
docker-compose up -d
```

Проверить статус:
```powershell
docker-compose ps
```

### 2. Запустить веб-интерфейс
```powershell
.\start_lab_webapp.ps1
```
Откроется на `http://localhost:3000` (порт может отличаться — см. консоль).

### 3. Управление через PowerShell
```powershell
# Список доступных лабораторных и скриптов
.\lab_control.ps1 -Action list

# Запустить конкретный скрипт (пример)
.\lab_control.ps1 -Action run -Lab lab1 -Script SQLFile2.sql

# Запустить весь сценарий лабораторной
.\lab_control.ps1 -Action run-all -Lab lab2
```

---

## 📚 Лабораторные работы

| Лаба | Тема | Основные скрипты | Статус автоматизации |
|------|------|------------------|----------------------|
| **Lab 1** | Основы T-SQL, создание БД, Linked Servers | `SQLFile1.sql`, `SQLFile2.sql`, `бдшка.sql`, `типа связь.sql` | ✅ Готово |
| **Lab 2** | Индексы, статистика, ограничения, Partitioning | `SQLQuery1..9.sql` | ✅ Почти полностью |
| **Lab 3** | Транзакции, уровни изоляции, Deadlocks | `SQLQuery_*.sql` (требует БД `bookstore`) | ⚠️ Требует предсоздания БД |
| **Lab 4** | Хранимые процедуры, триггеры, курсор | `*.sql` | ✅ Готово |
| **Lab 5** | **Репликация**, **Mirroring**, **Log Shipping** | `repser*.sql`, `mirroringser*.sql`, `logshipser*.sql` | ⚠️ Mirroring — ручной режим |
| **Lab 6** | Always On Availability Groups | `*.sql` (работает с `ProjectDB_Lab6`) | ⚠️ Нет скрипта создания БД |
| **Lab 7** | Database Mail, Agent Jobs, Deadlock + MailHog | `mailhogser*.sql`, `deadlock*.sql` | ✅ Через MailHog |

> Подробный аудит изменений в скриптах см. в [`SCRIPT_AUDIT.md`](SCRIPT_AUDIT.md).

---

## 🔧 Рекомендуемый порядок выполнения

1. **Поднять Docker** → `docker-compose up -d`
2. **Lab 1** → создать БД `bookstore` (`бдшка.sql`), настроить Linked Server (`типа связь.sql`)
3. **Lab 2** → индексы, партиционирование, проверка ограничений
4. **Lab 3** → транзакции (требует `bookstore` из Lab 1)
5. **Lab 4** → процедуры и триггеры
6. **Lab 7** → Deadlock + MailHog (использует `mailhog:1025`)
7. **Lab 5** → Replication (✅), Log Shipping (⚠️ нужен backup), Mirroring (⚠️ ручной)
8. **Lab 6** → Always On (требует предсоздания `ProjectDB_Lab6`)

---

## 🌐 Веб-интерфейс (webapp_ssms)

Простое SPA на Node.js/Express для запуска SQL-скриптов по кнопке.

**Запуск:**
```powershell
cd webapp_ssms
npm install
node server.js
```

**Функции:**
- Выбор лабораторной и скрипта
- Запуск на выбранном контейнере (sql1/sql2/sql3)
- Просмотр результата/ошибок
- История запусков

---

## 📝 Полезные команды

```powershell
# Логи конкретного контейнера
docker logs -f sql1

# Подключиться к sql1 через sqlcmd
docker exec -it sql1 /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P "P@ssw0rd2026Str0ng!" -C

# Остановить и удалить volumes (ПОЛНАЯ ОЧИСТКА)
docker-compose down -v

# Пересобрать после изменений в docker-compose.yml
docker-compose up -d --build
```

---

## ⚠️ Известные ограничения

- **Lab 5 Mirroring**: скрипты `mirroringser1/2/3.sql` содержат перемешанные этапы (partner, witness, failover). Безопасного one-click запуска нет — выполняйте пошагово в SSMS.
- **Lab 5/7 Log Shipping**: предполагают наличие готового backup'а `ProjectDB_Lab5`. Сначала создайте БД и сделайте полный бэкап.
- **Lab 6**: нет отдельного скрипта создания `ProjectDB_Lab6` — создайте вручную или адаптируйте из Lab 1.
- **Lab 3**: зависит от `bookstore`. `lab_control.ps1` пытается поднять её из `lab1/бдшка.sql` автоматически.

---

## 🛠 Требования

- **Docker Desktop** (Windows/Mac) или Docker Engine + Compose (Linux)
- **PowerShell 5.1+** (встроен в Windows) или PowerShell Core 7+
- **Node.js 18+** (для веб-интерфейса)
- Минимум **8 ГБ RAM** (3× SQL Server + MailHog)

---

## 📄 Лицензия

Учебный проект. Используйте свободно для обучения и курсов.

---

## 👤 Автор

**senyainjenerka** — студент, курс СУБД.

> Если нашли ошибку или хотите улучшить — PR welcome!