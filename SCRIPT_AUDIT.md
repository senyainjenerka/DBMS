# Аудит скриптов

## Что уже сделано

- `lab_control.ps1` и `webapp_ssms/server.js` теперь видят папки `скрипты\скрипты лаба N` как `lab1..lab7`.
- Веб-интерфейс и `lab_control.ps1 -Action list` теперь правильно показывают ваши SQL-файлы.
- Для части файлов автоматически подставляется правильный контейнер:
  - `lab1/SQLFile2.sql -> sql2`
  - `lab1/типа связь.sql -> sql2`
  - `lab3/SQLQuery_secondser.sql -> sql2`
  - `lab5/repser2.sql -> sql3`

## Что я исправил в SQL

- `lab2/SQLQuery6.sql`, `lab2/SQLQuery7.sql`
  - путь `/var/opt/mssql/archive_data/...` заменён на существующий `/var/opt/mssql/adddata/...`
- `lab2/SQLQuery8.sql`
  - убран хрупкий `DROP CONSTRAINT` по случайному имени PK
  - сделан динамический поиск PK через `sys.key_constraints`
- `lab1/типа связь.sql`
  - старый адрес сервера заменён на `sql1,1433`
  - старый пароль заменён на текущий docker `sa`-пароль
  - убран мгновенный `sp_dropserver REMOTE_NODE`, который ломал саму проверку linked server
- `lab5/logshipser2.sql`, `lab7/logshipser2.sql`
  - `sql4.localnet` заменён на `sql1.localnet`
  - имена job-ов синхронизированы под `sql1`
- `lab5/repser1.sql`
  - subscriber заменён с `sql5` на `sql3`
  - пароль синхронизирован с compose
- `lab5/repser2.sql`
  - создание `ProjectDB_Lab5_Repl` сделано повторно запускаемым
- `lab5/mirroringser3.sql`
  - убрана опасная смена пароля `sa`
- `lab7/mailhogser1_1.sql`
  - Gmail заменён на `MailHog`
  - SMTP теперь `mailhog:1025`
  - убрана зависимость от app password
  - создание `Lab7` сделано безопаснее при повторном запуске

## Что уже можно делать

- Открывать веб-интерфейс и запускать отдельные `.sql` по кнопке.
- Запускать `lab7` через сценарий deadlock + MailHog.
- Запускать `lab2` и `lab4` ближе к автоматическому сценарию.

## Что ещё остаётся ограничением

- `lab5` mirroring:
  - ваши `mirroringser1/2/3.sql` содержат перемешанные этапы
  - одной кнопкой безопасно не запускаются
  - их нужно либо разделить на фазы, либо запускать вручную по шагам
- `lab5` и `lab7` log shipping:
  - скрипты всё ещё предполагают наличие подготовленной базы/backup для `ProjectDB_Lab5`
- `lab6`:
  - скрипт работает с `ProjectDB_Lab6`, но отдельного скрипта создания этой БД у вас нет
- `lab3`:
  - зависит от базы `bookstore`
  - если её нет, `lab_control.ps1` теперь пытается поднять её из `lab1/бдшка.sql`

## Рекомендуемый порядок

1. Поднять Docker и контейнеры.
2. Прогнать `lab1` и создать `bookstore`.
3. Прогнать `lab2`.
4. Прогнать `lab3` и `lab4`.
5. Для `lab7` использовать MailHog-сценарий.
6. Для `lab5` mirroring пока считать ручным сценарием.
