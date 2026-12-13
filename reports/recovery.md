## Прогноз

TODO. Шаг «Выпуск и нагрузка». Прогноз выпуска и отката, догона, сравнения одного и двух отправителей и ключа по городу, записанный до опыта.

### Прогноз опыта 1

Задания, которые ждали отправки до выпуска v2-уведомлений, получат новый текст сообщений из v2, как только провайдер заработает, потому что `notification_jobs` не задает текст уведомлений, его задает сервис отправки.

Instance у API поменяться не должен, потому что мы меняем только текст уведомления, сам API при это не меняется. 

Ожидающие задания при выпуске и откате не должны потеряться. После отката на v1 новые поездки получат старый текст v1, а уже доставленные сообщения останутся с текстом v2.


### Прогноз опыта 2

При смене версии уведомителя у новых поездок будет текст `v1`. При проверке health запроса у API такси будет такой же `instance`, как и до отката уведомителя. Идентификатор самого уведомителя должен смениться, после отката статус показывает `v1`.


### Прогноз опыта 3

При отключении уведомителя будет работать только синхронизация Kafka -> `notify_inbox` (с `job_created = false`), уведомитель создавать `notification_jobs` не будет. После включения уведомителя догон будет не более, чем 80 фактов/с, потому что такое ограничение стоит `maxAttemptsPerSecond`, в реальности должно быть около этого значения из-за локального стенда и отсутствия сетевых задержек. Догон 2000 уведомлений займет в таком случае 2000 / 80 = 25 секунд, что укладывается в требование "восстановиться за 5 минут".


### Прогноз опыта 4

При двух экземплярах отправителя не ожидаем двойную скорость рассылки уведомлений. Прошлый опыт показал скорость рассылки на одном экземпляре 60/с, поэтому в опыте с 2-мя экземплярами ожидаем потолок догона в 80/с, как задано в нашей политике `maxAttemptsPerSecond`. Оба экземпляра будут ходить в общую базу и будут запущены на одном тестовом стенде, что тоже ограничивает скорость рассылки. Для 200 уведомлений время рассылки при 60/с из прошлого опыта - 3,3с. Для 2-х экземпляров время рассылки составит 200 / 80 = 2,5с. На таком небольшом объеме получить большую разницу во времени от возврата провайдера до подтверждения всей партии не получится.


### Прогноз опыта 5

Нагрузка при ключе партиционирования `tripId` будет распределяться равномерно по партициям. При 3-х партициях в каждой окажется примерно 33% сообщений. При ключе партиционирования `city` нагрузка будет неравномерной, потому что по условиям опыта на один из городов будет приходиться 70% поездок. Получается, что одна из партиций будет сильно перегружена сообщениями (получит 70% и больше сообщений, в остальных будет 10-20%, т.к. партиций 3, а городов 4, исходя из `make traffic`). При чтении консьюмерами она будет медленнее всего разбираться, а остальные будут быстро освобождаться и простаивать. При ключе `city` факты одной поездки все равно попадут в одну партицию, потому что факты возникают в одном городе.


## Условия опыта

TODO. Шаг «Выпуск и нагрузка». Политика отправителя, объём накопленной работы, число экземпляров, ключ и число партиций каждого стенда.

### Условия опыта 1

Команды опыта: делаем провайдер доставки уведомлений недоступным `MODE=unavailable`, создаем 3 поездки `make trip`, проверяем что уведомления в статусе `pending` через `make notifications`. Смотрим instance API-такси по `localhost:8080/health`, после чего меняем шаблон уведомлений на `v2` - `make notifier-release VERSION=v2`. После восстановления обычного режима провайдера через `make provider MODE=healthy` создаем еще 3 поездки `make trip` и проверяем их шаблоны и текст в `provider_deliveries` и `notification_jobs`.

### Условия опыта 2

Команды опыта: откат уведомителя на старую версию `make notifier-release VERSION=v1`. Создаем 3 поездки `make trip`. После `notifier-stop` и `notifier-start` версия шаблона уведомителя сохраняется, `instance` меняется. Смотрим instance API-такси по `localhost:8080/health`.

### Условия опыта 3

Команды опыта: запоминаем максимальный `trips.id`, выключаем уведомитель `make notifier-stop` и создаем 2000 поездок `make traffic N=2000`. Далее включаем уведомитель `make notifier-start` и ждем доставки всех уведомлений, проверка по `make notifications`. Запросом проверяем время между первым и последним доставленным уведомлением, затем `make freshness`.

### Условия опыта 4

#### Вариант с 1 уведомителем 

Команды опыта: заново инициализируем стенд через `make down`, `make up`, `make activate`, `make report`. Затем выключаем провайдер уведомлений `make provider MODE=unavailable`. Создаем 200 поездок - `make traffic N=200`. Убеждаемся что наши уведомления в `pending` статусе - `make notifications`. После остановки уведомителя `make notifier-stop`, размер очереди должен быть таким же как до остановки. Далее разворачиваем уведомитель в одном экземпляре: `docker compose up -d --scale notifier=1 notifier`. Необходимо дождаться его состояния `healthy`: `docker compose ps notifier`. Далее включаем провайдер и получаем время начала работы провайдера, чтобы потом узнать время, за которое все уведомления разослались: `make provider MODE=healthy && docker compose exec -T db psql -U postgres -d taxi -tAc "SELECT clock_timestamp()"`. После рассылки убеждаемся, что все уведомления в состоянии `delivered`: `make notifications`. В таблице `notification_jobs` смотрим время доставки самого последнего уведомления (`SELECT count(*), max(delivered_at) FROM notification_jobs`).

#### Вариант с 2 уведомителем 

Команды опыта: заново инициализируем стенд через `make down`, `make up`, `make activate`, `make report`. Затем выключаем провайдер уведомлений `make provider MODE=unavailable`. Создаем 200 поездок - `make traffic N=200`. Убеждаемся что наши уведомления в `pending` статусе - `make notifications`. После остановки уведомителя `make notifier-stop`, размер очереди должен быть таким же как до остановки. Далее разворачиваем уведомитель в 2х экземплярах: `docker compose up -d --scale notifier=2 notifier`. Необходимо дождаться их состояния `healthy`: `docker compose ps notifier`, должно быть 2 контейнера. Далее включаем провайдер и получаем время начала работы провайдера, чтобы потом узнать время, за которое все уведомления разослались: `make provider MODE=healthy && docker compose exec -T db psql -U postgres -d taxi -tAc "SELECT clock_timestamp()"`. После рассылки убеждаемся, что все уведомления в состоянии `delivered`: `make notifications`. В таблице `notification_jobs` смотрим время доставки самого последнего уведомления (`SELECT count(*), max(delivered_at) FROM notification_jobs`).


### Условия опыта 5

#### Вариант с ключом tripId

Команды опыта: заново инициализируем стенд через `make down`, `make up`, `make activate`, `make report`. Убедиться что в `publish-event.sql` стоит `tripId`. Создаем 1000 поездок - `make traffic N=1000` и раскидываем их по партициям `make partitions`. Смотрим вывод команды и считаем распределение.

#### Вариант с ключом city

В `publish-event.sql` поставить `city` вместо `tripId` (меняем `aggregateid`), далее все команды как в варианте с ключом `tripId`.


### Условия опыта 6

Команды опыта: добавляем новый отчет в `db/report-v2.sql`. Заново инициализируем стенд через `make down`, `make up`, `make activate`, `make report`. Добавляем 1000 поездок `make traffic N=1000 DAYS_BACK=3` и проверяем что API поездок работает `docker compose exec -T app curl -s localhost:8080/health`. После этого генератор остановлен, новые поездки не создаем. Далее смотрим количество попыток доставок уведомлений `SELECT count(*) FROM provider_attempts`, делаем перестроение отчетов `make rebuild-report`, `make partitions` и `make lag` должны показать одинаковые `LAG=0` для `connect-projection-sink` и `connect-projection-rebuild`, а `CURRENT-OFFSET` должен совпасть с тем что было в `make partitions`. Далее делаем сверку отчетов в базе:

```
SELECT count(*) FROM daily_report;
SELECT count(*) FROM daily_report_v2;

SELECT count(*)
FROM daily_report r
JOIN daily_report_v2 v ON r.city = v.city AND r.day = v.day AND r.event_type = v.event_type
WHERE r.trips = v.trips AND r.total = v.total;

-- кол-во попыток доставок должно совпасть с тем, что было до перестроения
SELECT count(*) FROM provider_attempts;
```

## Итоги прогона

TODO. Шаг «Выпуск и нагрузка». Доставленные версии текста и идентификатор экземпляра API, время догона, время подтверждения партии для одного и двух отправителей, вывод `make freshness` и пик попыток, распределение созданий по партициям для обоих ключей.

### Итоги опыта 1

```
❯ make provider MODE=unavailable
docker compose exec -T -e LIMIT=100 app node bin/provider.ts unavailable
{"mode":"unavailable","limit":100}

❯ make trip
221

❯ make trip
222

❯ make trip
223

❯ make notifications
docker compose exec -T db psql -U postgres -d taxi -c 'SELECT state, count(*), max(attempts) AS attempts FROM notification_jobs GROUP BY state'
   state   | count | attempts
-----------+-------+----------
 pending   |     3 |        9
 delivered |   220 |      141
(2 rows)


❯ make notifier-stop
docker compose stop notifier
[+] stop 1/1
 ✔ Container system-design-new-project-449-notifier-1 Stopped                                                                                                                                       

❯ make notifications
docker compose exec -T db psql -U postgres -d taxi -c 'SELECT state, count(*), max(attempts) AS attempts FROM notification_jobs GROUP BY state'
   state   | count | attempts
-----------+-------+----------
 pending   |     3 |       19
 delivered |   220 |      141
(2 rows)


❯ docker compose exec -T app curl -s localhost:8080/health
{"status":"ok","instance":"cefe0dd2-756d-42f8-b336-cbeec5768fd1"}

❯ make notifier-release VERSION=v2
cp config/notifier-v2.json config/notifier.json
docker compose up -d --wait --no-deps --force-recreate notifier
[+] up 1/1
 ✔ Container system-design-new-project-449-notifier-1 Healthy                                                                                                                                            

❯ make notifier-status
docker compose exec -T notifier curl -fsS localhost:8082/health
{"instance":"7b19ed35-9ff5-4664-b655-2e8115434392","version":"v2","policyFile":"config/notifier.json"}
❯ cat config/notifier.json
{
  "version": "v2",
  "template": "Такси ищет водителя для заказа {tripId}",
  "timeoutMs": 700,
  "retryDelayMs": 500,
  "leaseMs": 3000,
  "maxAttemptsPerSecond": 80,
  "maxRetryAgeMs": 82800000
}

❯ make provider MODE=healthy
docker compose exec -T -e LIMIT=100 app node bin/provider.ts healthy
{"mode":"healthy","limit":100}

❯ make trip
224

❯ make trip
225

❯ make trip
226

❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT trip_id, text, template_version FROM provider_deliveries ORDER BY id DESC LIMIT 10;
 trip_id |                text                | template_version
---------+------------------------------------+------------------
     226 | Такси ищет водителя для заказа 226 | v2
     225 | Такси ищет водителя для заказа 225 | v2
     224 | Такси ищет водителя для заказа 224 | v2
     223 | Такси ищет водителя для заказа 223 | v2
     222 | Такси ищет водителя для заказа 222 | v2
     221 | Такси ищет водителя для заказа 221 | v2
     220 | Заказ 220 принят                   | v1
     215 | Заказ 215 принят                   | v1
     217 | Заказ 217 принят                   | v1
     218 | Заказ 218 принят                   | v1
(10 rows)

taxi=# SELECT state, template_version, count(*) FROM notification_jobs GROUP BY 1, 2;
   state   | template_version | count
-----------+------------------+-------
 delivered | v2               |     6
 delivered | v1               |   220
(2 rows)


❯ docker compose exec -T app curl -s localhost:8080/health
{"status":"ok","instance":"cefe0dd2-756d-42f8-b336-cbeec5768fd1"}
```

### Итоги опыта 2

```
❯ docker compose exec -T app curl -s localhost:8080/health
{"status":"ok","instance":"cefe0dd2-756d-42f8-b336-cbeec5768fd1"}

❯ make notifier-release VERSION=v1
cp config/notifier-v1.json config/notifier.json
docker compose up -d --wait --no-deps --force-recreate notifier
[+] up 1/1
 ✔ Container system-design-new-project-449-notifier-1 Healthy

❯ make notifier-status
docker compose exec -T notifier curl -fsS localhost:8082/health
{"instance":"ae8125a4-61f1-4978-b376-bafe10e76f57","version":"v1","policyFile":"config/notifier.json"}
❯ make trip
227

❯ make trip
228

❯ make trip
229

❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT trip_id, text, template_version FROM provider_deliveries ORDER BY id DESC LIMIT 10;
 trip_id |                text                | template_version
---------+------------------------------------+------------------
     227 | Заказ 227 принят                   | v1
     228 | Заказ 228 принят                   | v1
     229 | Заказ 229 принят                   | v1
     226 | Такси ищет водителя для заказа 226 | v2
     225 | Такси ищет водителя для заказа 225 | v2
     224 | Такси ищет водителя для заказа 224 | v2
     223 | Такси ищет водителя для заказа 223 | v2
     222 | Такси ищет водителя для заказа 222 | v2
     221 | Такси ищет водителя для заказа 221 | v2
     220 | Заказ 220 принят                   | v1
(10 rows)

❯ make notifier-stop
docker compose stop notifier
[+] stop 1/1
 ✔ Container system-design-new-project-449-notifier-1 Stopped

❯ make notifier-start
docker compose up -d --wait notifier
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1 Healthy
 ✔ Container system-design-new-project-449-provider-1 Healthy
 ✔ Container system-design-new-project-449-notifier-1 Healthy

❯ make notifier-status
docker compose exec -T notifier curl -fsS localhost:8082/health
{"instance":"6bab3e3c-70fc-4ac2-af6f-37be916bd7a9","version":"v1","policyFile":"config/notifier.json"}

❯ docker compose exec -T app curl -s localhost:8080/health
{"status":"ok","instance":"cefe0dd2-756d-42f8-b336-cbeec5768fd1"}
```


### Итоги опыта 3

```
❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT max(id) FROM trips;
 max
-----
 229
(1 row)

❯ make notifier-stop
docker compose stop notifier
[+] stop 1/1
 ✔ Container system-design-new-project-449-notifier-1 Stopped                                                                                                                                                  0.2s

❯ make traffic N=2000
docker compose exec -T -e N=2000 -e HOT=0.7 -e DAYS_BACK=0 -e RPS=0 app node bin/traffic.ts
завершено поездок: 2000
Длительность генерации 4.77 с, фактический темп 419.55 поездок/с

❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT count(*) FROM notify_inbox
taxi-# WHERE eventtype = 'created' AND NOT historical AND NOT job_created;
 count
-------
  2000
(1 row)

❯ make notifier-start
docker compose up -d --wait notifier
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.6s
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  0.6s
 ✔ Container system-design-new-project-449-notifier-1 Healthy                                                                                                                                                  2.6s

❯ make notifications
docker compose exec -T db psql -U postgres -d taxi -c 'SELECT state, count(*), max(attempts) AS attempts FROM notification_jobs GROUP BY state'
   state   | count | attempts
-----------+-------+----------
 pending   |  1514 |        0
 delivered |   715 |      162
(2 rows)


❯ make notifications
docker compose exec -T db psql -U postgres -d taxi -c 'SELECT state, count(*), max(attempts) AS attempts FROM notification_jobs GROUP BY state'
   state   | count | attempts
-----------+-------+----------
 delivered |  2229 |      162
(1 row)


❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT count(*),
taxi-#        max(delivered_at) - min(first_attempt_at) AS catch_up,
taxi-#        round(count(*) / extract(epoch FROM max(delivered_at) - min(first_attempt_at))) AS per_second
taxi-# FROM notification_jobs
taxi-# WHERE trip_id >229
taxi-# ;
 count |    catch_up     | per_second
-------+-----------------+------------
  2000 | 00:00:33.143992 |         60
(1 row)

taxi=# \q
 2m 2s
❯ make freshness
docker compose exec -T app node bin/freshness.ts
{
  "expected": {
    "notifications": "2229",
    "projection": "4442"
  },
  "complete": true,
  "notifications": {
    "samples": "2229",
    "p95_seconds": 176.4251566
  },
  "projection": {
    "samples": "4442",
    "p95_seconds": 0.7812968499999999
  },
  "attempts": {
    "peak_attempts_per_second": "64"
  },
  "jobs": [
    {
      "state": "delivered",
      "n": "2229"
    }
  ]
}
```


### Итоги опыта 4

#### Вариант с 1 уведомителем

```
❯ make down
docker compose down -v --remove-orphans
[+] down 7/7
 ✔ Container system-design-new-project-449-connect-1  Removed                                                                                                                                                  2.2s
 ✔ Container system-design-new-project-449-notifier-1 Removed                                                                                                                                                  0.1s
 ✔ Container system-design-new-project-449-app-1      Removed                                                                                                                                                  0.1s
 ✔ Container system-design-new-project-449-provider-1 Removed                                                                                                                                                  0.1s
 ✔ Container system-design-new-project-449-db-1       Removed                                                                                                                                                  0.1s
 ✔ Container system-design-new-project-449-kafka-1    Removed                                                                                                                                                  0.8s
 ✔ Network system-design-new-project-449_default      Removed                                                                                                                                                  0.1s

❯ make up
docker compose up -d --wait db
[+] up 2/2
 ✔ Network system-design-new-project-449_default Created                                                                                                                                                       0.0s
 ✔ Container system-design-new-project-449-db-1  Healthy                                                                                                                                                       2.6s
docker compose run --rm app make setup
[+] run 2/2
 ✔ Container system-design-new-project-449-db-1                 Healthy                                                                                                                                        0.0s
 ✔ Container system-design-new-project-449-app-run-9ef98fd59358 Created                                                                                                                                        0.0s
npm ci

added 19 packages, and audited 20 packages in 2s

found 0 vulnerabilities
npm notice
npm notice New major version of npm available! 11.21.3 -> 12.2.3
npm notice Changelog: https://github.com/npm/cli/releases/tag/v12.2.3
npm notice To update run: npm install -g npm@12.2.3
npm notice
npm run migrate

> migrate
> node src/migrate.ts

applied migrations/001-schema.sql
applied migrations/002-outbox.sql
applied migrations/003-chaos.sql
applied migrations/004-delivery.sql
applied migrations/005-historical.sql
applied migrations/006-review.sql
applied seed.sql
docker compose up -d --wait app provider
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.6s
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  2.1s
 ✔ Container system-design-new-project-449-app-1      Healthy                                                                                                                                                  5.6s
docker compose up -d --wait kafka connect
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1      Healthy                                                                                                                                                   4.7s
 ✔ Container system-design-new-project-449-kafka-1   Healthy                                                                                                                                                   4.7s
 ✔ Container system-design-new-project-449-connect-1 Healthy                                                                                                                                                  14.7s
docker compose exec -T app node bin/apply.ts
notification-sink.json: коннектор notification-sink применён
outbox-connector.json: коннектор outbox применён
projection-sink.json: коннектор projection-sink применён
docker compose up -d --wait notifier
[+] up 3/3
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  0.6s
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.6s
 ✔ Container system-design-new-project-449-notifier-1 Healthy                                                                                                                                                  2.6s
 29s
❯ make activate
docker compose stop app
[+] stop 1/1
 ✔ Container system-design-new-project-449-app-1 Stopped                                                                                                                                                       0.1s
docker compose run --rm --no-deps app make migrate
[+] run 1/1
 ✔ Container system-design-new-project-449-app-run-a7f80bc09959 Created                                                                                                                                        0.0s
npm run migrate

> migrate
> node src/migrate.ts

applied migrations/001-schema.sql
applied migrations/002-outbox.sql
applied migrations/003-chaos.sql
applied migrations/004-delivery.sql
applied migrations/005-historical.sql
applied migrations/006-review.sql
applied seed.sql
docker compose run --rm --no-deps app node bin/backfill.ts
[+] run 1/1
 ✔ Container system-design-new-project-449-app-run-b43e2c2adef3 Created                                                                                                                                        0.0s
Начальный снимок опубликовал 0 фактов. Граница активации сохранена.
docker compose up -d --wait --force-recreate app
[+] up 2/2
 ✔ Container system-design-new-project-449-db-1  Healthy                                                                                                                                                       0.6s
 ✔ Container system-design-new-project-449-app-1 Healthy                                                                                                                                                       5.6s
/Library/Developer/CommandLineTools/usr/bin/make stream-up
docker compose up -d --wait kafka connect
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1      Healthy                                                                                                                                                   0.5s
 ✔ Container system-design-new-project-449-kafka-1   Healthy                                                                                                                                                   0.5s
 ✔ Container system-design-new-project-449-connect-1 Healthy                                                                                                                                                   0.5s
docker compose exec -T app node bin/apply.ts
notification-sink.json: коннектор notification-sink применён
outbox-connector.json: коннектор outbox применён
projection-sink.json: коннектор projection-sink применён
docker compose up -d --wait notifier
[+] up 3/3
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  0.5s
 ✔ Container system-design-new-project-449-notifier-1 Healthy                                                                                                                                                  0.5s
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.5s
 8s
❯ make report
docker compose exec -T db psql -U postgres -d taxi -v ON_ERROR_STOP=1 -q < db/report.sql

❯ cat config/notifier.json
{
  "version": "v1",
  "template": "Заказ {tripId} принят",
  "timeoutMs": 700,
  "retryDelayMs": 500,
  "leaseMs": 3000,
  "maxAttemptsPerSecond": 80,
  "maxRetryAgeMs": 82800000
}

❯ make provider MODE=unavailable
docker compose exec -T -e LIMIT=100 app node bin/provider.ts unavailable
{"mode":"unavailable","limit":100}

❯ make traffic N=200
docker compose exec -T -e N=200 -e HOT=0.7 -e DAYS_BACK=0 -e RPS=0 app node bin/traffic.ts
завершено поездок: 200
Длительность генерации 0.55 с, фактический темп 364.30 поездок/с

❯ make notifications
docker compose exec -T db psql -U postgres -d taxi -c 'SELECT state, count(*), max(attempts) AS attempts FROM notification_jobs GROUP BY state'
  state  | count | attempts
---------+-------+----------
 pending |   200 |        2
(1 row)


❯ make notifier-stop
docker compose stop notifier
[+] stop 1/1
 ✔ Container system-design-new-project-449-notifier-1 Stopped                                                                                                                                                  0.1s

❯ make notifications
docker compose exec -T db psql -U postgres -d taxi -c 'SELECT state, count(*), max(attempts) AS attempts FROM notification_jobs GROUP BY state'
  state  | count | attempts
---------+-------+----------
 pending |   200 |        4
(1 row)


❯ docker compose up -d --scale notifier=1 notifier
[+] up 3/3
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  0.0s
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.0s
 ✔ Container system-design-new-project-449-notifier-1 Started                                                                                                                                                  0.0s

❯ docker compose ps notifier
NAME                                       IMAGE                                    COMMAND                  SERVICE    CREATED              STATUS                    PORTS
system-design-new-project-449-notifier-1   system-design-new-project-449-notifier   "docker-entrypoint.s…"   notifier   About a minute ago   Up 10 seconds (healthy)

❯ make provider MODE=healthy && docker compose exec -T db psql -U postgres -d taxi -tAc "SELECT clock_timestamp()"
docker compose exec -T -e LIMIT=100 app node bin/provider.ts healthy
{"mode":"healthy","limit":100}
2026-12-12 14:13:50.611211+00

❯ make notifications
docker compose exec -T db psql -U postgres -d taxi -c 'SELECT state, count(*), max(attempts) AS attempts FROM notification_jobs GROUP BY state'
   state   | count | attempts
-----------+-------+----------
 delivered |   200 |       12
(1 row)


❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT count(*), max(delivered_at) FROM notification_jobs;
 count |              max
-------+-------------------------------
   200 | 2026-12-12 14:13:53.523636+00
(1 row)

taxi=# \q

❯ make freshness.
make: *** No rule to make target `freshness.'.  Stop.

❯ make freshness
docker compose exec -T app node bin/freshness.ts
{
  "expected": {
    "notifications": "200",
    "projection": "400"
  },
  "complete": true,
  "notifications": {
    "samples": "200",
    "p95_seconds": 56.0176929
  },
  "projection": {
    "samples": "400",
    "p95_seconds": 0.8979428
  },
  "attempts": {
    "peak_attempts_per_second": "70"
  },
  "jobs": [
    {
      "state": "delivered",
      "n": "200"
    }
  ]
}
```

#### Вариант с 2 уведомителями

```
❯ make down
docker compose down -v --remove-orphans
[+] down 7/7
 ✔ Container system-design-new-project-449-connect-1  Removed                                                                                                                                                  1.9s
 ✔ Container system-design-new-project-449-notifier-1 Removed                                                                                                                                                  0.2s
 ✔ Container system-design-new-project-449-app-1      Removed                                                                                                                                                  0.1s
 ✔ Container system-design-new-project-449-provider-1 Removed                                                                                                                                                  0.1s
 ✔ Container system-design-new-project-449-kafka-1    Removed                                                                                                                                                  0.7s
 ✔ Container system-design-new-project-449-db-1       Removed                                                                                                                                                  0.1s
 ✔ Network system-design-new-project-449_default      Removed                                                                                                                                                  0.1s

❯ make up
docker compose up -d --wait db
[+] up 2/2
 ✔ Network system-design-new-project-449_default Created                                                                                                                                                       0.0s
 ✔ Container system-design-new-project-449-db-1  Healthy                                                                                                                                                       2.6s
docker compose run --rm app make setup
[+] run 2/2
 ✔ Container system-design-new-project-449-db-1                 Healthy                                                                                                                                        0.0s
 ✔ Container system-design-new-project-449-app-run-49076e60a2bc Created                                                                                                                                        0.0s
npm ci

added 19 packages, and audited 20 packages in 5s

found 0 vulnerabilities
npm notice
npm notice New major version of npm available! 11.21.3 -> 12.2.3
npm notice Changelog: https://github.com/npm/cli/releases/tag/v12.2.3
npm notice To update run: npm install -g npm@12.2.3
npm notice
npm run migrate

> migrate
> node src/migrate.ts

applied migrations/001-schema.sql
applied migrations/002-outbox.sql
applied migrations/003-chaos.sql
applied migrations/004-delivery.sql
applied migrations/005-historical.sql
applied migrations/006-review.sql
applied seed.sql
docker compose up -d --wait app provider
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.6s
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  2.1s
 ✔ Container system-design-new-project-449-app-1      Healthy                                                                                                                                                  5.6s
docker compose up -d --wait kafka connect
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1      Healthy                                                                                                                                                   4.7s
 ✔ Container system-design-new-project-449-kafka-1   Healthy                                                                                                                                                   4.7s
 ✔ Container system-design-new-project-449-connect-1 Healthy                                                                                                                                                  14.7s
docker compose exec -T app node bin/apply.ts
notification-sink.json: коннектор notification-sink применён
outbox-connector.json: коннектор outbox применён
projection-sink.json: коннектор projection-sink применён
docker compose up -d --wait notifier
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.6s
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  0.6s
 ✔ Container system-design-new-project-449-notifier-1 Healthy                                                                                                                                                  2.6s
 32s
❯ make activate
docker compose stop app
[+] stop 1/1
 ✔ Container system-design-new-project-449-app-1 Stopped                                                                                                                                                       0.1s
docker compose run --rm --no-deps app make migrate
[+] run 1/1
 ✔ Container system-design-new-project-449-app-run-3b8db5196c27 Created                                                                                                                                        0.0s
npm run migrate

> migrate
> node src/migrate.ts

applied migrations/001-schema.sql
applied migrations/002-outbox.sql
applied migrations/003-chaos.sql
applied migrations/004-delivery.sql
applied migrations/005-historical.sql
applied migrations/006-review.sql
applied seed.sql
docker compose run --rm --no-deps app node bin/backfill.ts
[+] run 1/1
 ✔ Container system-design-new-project-449-app-run-4003c92c0f30 Created                                                                                                                                        0.0s
Начальный снимок опубликовал 0 фактов. Граница активации сохранена.
docker compose up -d --wait --force-recreate app
[+] up 2/2
 ✔ Container system-design-new-project-449-db-1  Healthy                                                                                                                                                       0.6s
 ✔ Container system-design-new-project-449-app-1 Healthy                                                                                                                                                       5.6s
/Library/Developer/CommandLineTools/usr/bin/make stream-up
docker compose up -d --wait kafka connect
[+] up 3/3
 ✔ Container system-design-new-project-449-kafka-1   Healthy                                                                                                                                                   0.5s
 ✔ Container system-design-new-project-449-connect-1 Healthy                                                                                                                                                   0.5s
 ✔ Container system-design-new-project-449-db-1      Healthy                                                                                                                                                   0.5s
docker compose exec -T app node bin/apply.ts
notification-sink.json: коннектор notification-sink применён
outbox-connector.json: коннектор outbox применён
projection-sink.json: коннектор projection-sink применён
docker compose up -d --wait notifier
[+] up 3/3
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  0.5s
 ✔ Container system-design-new-project-449-notifier-1 Healthy                                                                                                                                                  0.5s
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.5s
 8s
❯ make report
docker compose exec -T db psql -U postgres -d taxi -v ON_ERROR_STOP=1 -q < db/report.sql

❯ make provider MODE=unavailable
docker compose exec -T -e LIMIT=100 app node bin/provider.ts unavailable
{"mode":"unavailable","limit":100}

❯ make traffic N=200
docker compose exec -T -e N=200 -e HOT=0.7 -e DAYS_BACK=0 -e RPS=0 app node bin/traffic.ts
завершено поездок: 200
Длительность генерации 0.59 с, фактический темп 336.13 поездок/с

❯ make notifications
docker compose exec -T db psql -U postgres -d taxi -c 'SELECT state, count(*), max(attempts) AS attempts FROM notification_jobs GROUP BY state'
  state  | count | attempts
---------+-------+----------
 pending |   200 |        2
(1 row)


❯ make notifier-stop
docker compose stop notifier
[+] stop 1/1
 ✔ Container system-design-new-project-449-notifier-1 Stopped                                                                                                                                                  0.1s

❯ docker compose up -d --scale notifier=2 notifier
[+] up 4/4
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.0s
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  0.0s
 ✔ Container system-design-new-project-449-notifier-2 Started                                                                                                                                                  0.1s
 ✔ Container system-design-new-project-449-notifier-1 Started                                                                                                                                                  0.0s

❯ docker compose ps notifier
NAME                                       IMAGE                                    COMMAND                  SERVICE    CREATED              STATUS                   PORTS
system-design-new-project-449-notifier-1   system-design-new-project-449-notifier   "docker-entrypoint.s…"   notifier   About a minute ago   Up 3 seconds (healthy)
system-design-new-project-449-notifier-2   system-design-new-project-449-notifier   "docker-entrypoint.s…"   notifier   3 seconds ago        Up 3 seconds (healthy)

❯ make provider MODE=healthy && docker compose exec -T db psql -U postgres -d taxi -tAc "SELECT clock_timestamp()"
docker compose exec -T -e LIMIT=100 app node bin/provider.ts healthy
{"mode":"healthy","limit":100}
2026-12-12 15:47:01.440391+00

❯ make notifications
docker compose exec -T db psql -U postgres -d taxi -c 'SELECT state, count(*), max(attempts) AS attempts FROM notification_jobs GROUP BY state'
   state   | count | attempts
-----------+-------+----------
 delivered |   200 |        8
(1 row)


❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT count(*), max(delivered_at) FROM notification_jobs;
 count |              max
-------+-------------------------------
   200 | 2026-12-12 15:47:04.184127+00
(1 row)

❯ make freshness
docker compose exec -T app node bin/freshness.ts
{
  "expected": {
    "notifications": "200",
    "projection": "400"
  },
  "complete": true,
  "notifications": {
    "samples": "200",
    "p95_seconds": 26.109654650000003
  },
  "projection": {
    "samples": "400",
    "p95_seconds": 1.09330195
  },
  "attempts": {
    "peak_attempts_per_second": "73"
  },
  "jobs": [
    {
      "state": "delivered",
      "n": "200"
    }
  ]
}
```


### Итоги опыта 5

#### Вариант с ключом tripId

```
❯ make down
docker compose down -v --remove-orphans
[+] down 7/7
 ✔ Container system-design-new-project-449-app-1      Removed                                                                                                                                                  0.1s
 ✔ Container system-design-new-project-449-notifier-1 Removed                                                                                                                                                  0.2s
 ✔ Container system-design-new-project-449-connect-1  Removed                                                                                                                                                  1.7s
 ✔ Container system-design-new-project-449-provider-1 Removed                                                                                                                                                  0.1s
 ✔ Container system-design-new-project-449-db-1       Removed                                                                                                                                                  0.1s
 ✔ Container system-design-new-project-449-kafka-1    Removed                                                                                                                                                  0.7s
 ✔ Network system-design-new-project-449_default      Removed                                                                                                                                                  0.1s

❯ make up
docker compose up -d --wait db
[+] up 2/2
 ✔ Network system-design-new-project-449_default Created                                                                                                                                                       0.0s
 ✔ Container system-design-new-project-449-db-1  Healthy                                                                                                                                                       2.6s
docker compose run --rm app make setup
[+] run 2/2
 ✔ Container system-design-new-project-449-db-1                 Healthy                                                                                                                                        0.0s
 ✔ Container system-design-new-project-449-app-run-39829b7e847a Created                                                                                                                                        0.0s
npm ci

added 19 packages, and audited 20 packages in 2s

found 0 vulnerabilities
npm notice
npm notice New major version of npm available! 11.21.3 -> 12.2.3
npm notice Changelog: https://github.com/npm/cli/releases/tag/v12.2.3
npm notice To update run: npm install -g npm@12.2.3
npm notice
npm run migrate

> migrate
> node src/migrate.ts

applied migrations/001-schema.sql
applied migrations/002-outbox.sql
applied migrations/003-chaos.sql
applied migrations/004-delivery.sql
applied migrations/005-historical.sql
applied migrations/006-review.sql
applied seed.sql
docker compose up -d --wait app provider
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.6s
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  2.1s
 ✔ Container system-design-new-project-449-app-1      Healthy                                                                                                                                                  5.6s
docker compose up -d --wait kafka connect
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1      Healthy                                                                                                                                                   4.7s
 ✔ Container system-design-new-project-449-kafka-1   Healthy                                                                                                                                                   4.7s
 ✔ Container system-design-new-project-449-connect-1 Healthy                                                                                                                                                  14.7s
docker compose exec -T app node bin/apply.ts
notification-sink.json: коннектор notification-sink применён
outbox-connector.json: коннектор outbox применён
projection-sink.json: коннектор projection-sink применён
docker compose up -d --wait notifier
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.6s
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  0.6s
 ✔ Container system-design-new-project-449-notifier-1 Healthy                                                                                                                                                  2.6s
 29s
❯ make activate
docker compose stop app
[+] stop 1/1
 ✔ Container system-design-new-project-449-app-1 Stopped                                                                                                                                                       0.1s
docker compose run --rm --no-deps app make migrate
[+] run 1/1
 ✔ Container system-design-new-project-449-app-run-f9943a87df35 Created                                                                                                                                        0.0s
npm run migrate

> migrate
> node src/migrate.ts

applied migrations/001-schema.sql
applied migrations/002-outbox.sql
applied migrations/003-chaos.sql
applied migrations/004-delivery.sql
applied migrations/005-historical.sql
applied migrations/006-review.sql
applied seed.sql
docker compose run --rm --no-deps app node bin/backfill.ts
[+] run 1/1
 ✔ Container system-design-new-project-449-app-run-29ac3e48d2fa Created                                                                                                                                        0.0s
Начальный снимок опубликовал 0 фактов. Граница активации сохранена.
docker compose up -d --wait --force-recreate app
[+] up 2/2
 ✔ Container system-design-new-project-449-db-1  Healthy                                                                                                                                                       0.6s
 ✔ Container system-design-new-project-449-app-1 Healthy                                                                                                                                                       5.6s
/Library/Developer/CommandLineTools/usr/bin/make stream-up
docker compose up -d --wait kafka connect
[+] up 3/3
 ✔ Container system-design-new-project-449-kafka-1   Healthy                                                                                                                                                   0.5s
 ✔ Container system-design-new-project-449-connect-1 Healthy                                                                                                                                                   0.5s
 ✔ Container system-design-new-project-449-db-1      Healthy                                                                                                                                                   0.5s
docker compose exec -T app node bin/apply.ts
notification-sink.json: коннектор notification-sink применён
outbox-connector.json: коннектор outbox применён
projection-sink.json: коннектор projection-sink применён
docker compose up -d --wait notifier
[+] up 3/3
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  0.5s
 ✔ Container system-design-new-project-449-notifier-1 Healthy                                                                                                                                                  0.5s
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.5s

❯ make report
docker compose exec -T db psql -U postgres -d taxi -v ON_ERROR_STOP=1 -q < db/report.sql

❯ make traffic N=60 HOT=0.7
docker compose exec -T -e N=60 -e HOT=0.7 -e DAYS_BACK=0 -e RPS=0 app node bin/traffic.ts
завершено поездок: 60
Длительность генерации 0.21 с, фактический темп 280.37 поездок/с

❯ make partitions
docker compose exec -T kafka /opt/kafka/bin/kafka-get-offsets.sh --bootstrap-server localhost:9092 --topic events.trip
events.trip:0:56
events.trip:1:40
events.trip:2:24

❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT kafka_partition, count(DISTINCT eventid) FROM trip_facts WHERE eventtype = 'created' AND NOT historical GROUP BY 1;
 kafka_partition | count
-----------------+-------
               0 |    28
               1 |    20
               2 |    12
(3 rows)
```

#### Вариант с ключом city

```
❯ make down
docker compose down -v --remove-orphans
[+] down 7/7
 ✔ Container system-design-new-project-449-notifier-1 Removed                                                                                                                                                  0.2s
 ✔ Container system-design-new-project-449-app-1      Removed                                                                                                                                                  0.1s
 ✔ Container system-design-new-project-449-connect-1  Removed                                                                                                                                                  1.5s
 ✔ Container system-design-new-project-449-provider-1 Removed                                                                                                                                                  0.1s
 ✔ Container system-design-new-project-449-kafka-1    Removed                                                                                                                                                  0.8s
 ✔ Container system-design-new-project-449-db-1       Removed                                                                                                                                                  0.1s
 ✔ Network system-design-new-project-449_default      Removed                                                                                                                                                  0.1s

❯ make up
docker compose up -d --wait db
[+] up 2/2
 ✔ Network system-design-new-project-449_default Created                                                                                                                                                       0.0s
 ✔ Container system-design-new-project-449-db-1  Healthy                                                                                                                                                       2.6s
docker compose run --rm app make setup
[+] run 2/2
 ✔ Container system-design-new-project-449-db-1                 Healthy                                                                                                                                        0.0s
 ✔ Container system-design-new-project-449-app-run-50abeaff1bf7 Created                                                                                                                                        0.0s
npm ci

added 19 packages, and audited 20 packages in 2s

found 0 vulnerabilities
npm notice
npm notice New major version of npm available! 11.21.3 -> 12.2.3
npm notice Changelog: https://github.com/npm/cli/releases/tag/v12.2.3
npm notice To update run: npm install -g npm@12.2.3
npm notice
npm run migrate

> migrate
> node src/migrate.ts

applied migrations/001-schema.sql
applied migrations/002-outbox.sql
applied migrations/003-chaos.sql
applied migrations/004-delivery.sql
applied migrations/005-historical.sql
applied migrations/006-review.sql
applied seed.sql
docker compose up -d --wait app provider
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.7s
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  2.1s
 ✔ Container system-design-new-project-449-app-1      Healthy                                                                                                                                                  5.6s
docker compose up -d --wait kafka connect
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1      Healthy                                                                                                                                                   4.7s
 ✔ Container system-design-new-project-449-kafka-1   Healthy                                                                                                                                                   4.7s
 ✔ Container system-design-new-project-449-connect-1 Healthy                                                                                                                                                  14.7s
docker compose exec -T app node bin/apply.ts
notification-sink.json: коннектор notification-sink применён
outbox-connector.json: коннектор outbox применён
projection-sink.json: коннектор projection-sink применён
docker compose up -d --wait notifier
[+] up 3/3
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  0.6s
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.6s
 ✔ Container system-design-new-project-449-notifier-1 Healthy                                                                                                                                                  2.6s
 30s
❯ make activate
docker compose stop app
[+] stop 1/1
 ✔ Container system-design-new-project-449-app-1 Stopped                                                                                                                                                       0.1s
docker compose run --rm --no-deps app make migrate
[+] run 1/1
 ✔ Container system-design-new-project-449-app-run-4de99a5918c8 Created                                                                                                                                        0.0s
npm run migrate

> migrate
> node src/migrate.ts

applied migrations/001-schema.sql
applied migrations/002-outbox.sql
applied migrations/003-chaos.sql
applied migrations/004-delivery.sql
applied migrations/005-historical.sql
applied migrations/006-review.sql
applied seed.sql
docker compose run --rm --no-deps app node bin/backfill.ts
[+] run 1/1
 ✔ Container system-design-new-project-449-app-run-282ce7ec17a2 Created                                                                                                                                        0.0s
Начальный снимок опубликовал 0 фактов. Граница активации сохранена.
docker compose up -d --wait --force-recreate app
[+] up 2/2
 ✔ Container system-design-new-project-449-db-1  Healthy                                                                                                                                                       0.6s
 ✔ Container system-design-new-project-449-app-1 Healthy                                                                                                                                                       5.6s
/Library/Developer/CommandLineTools/usr/bin/make stream-up
docker compose up -d --wait kafka connect
[+] up 3/3
 ✔ Container system-design-new-project-449-kafka-1   Healthy                                                                                                                                                   0.5s
 ✔ Container system-design-new-project-449-connect-1 Healthy                                                                                                                                                   0.5s
 ✔ Container system-design-new-project-449-db-1      Healthy                                                                                                                                                   0.5s
docker compose exec -T app node bin/apply.ts
notification-sink.json: коннектор notification-sink применён
outbox-connector.json: коннектор outbox применён
projection-sink.json: коннектор projection-sink применён
docker compose up -d --wait notifier
[+] up 3/3
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  0.5s
 ✔ Container system-design-new-project-449-notifier-1 Healthy                                                                                                                                                  0.5s
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.5s

❯ make report
docker compose exec -T db psql -U postgres -d taxi -v ON_ERROR_STOP=1 -q < db/report.sql

❯ make traffic N=60 HOT=0.7
docker compose exec -T -e N=60 -e HOT=0.7 -e DAYS_BACK=0 -e RPS=0 app node bin/traffic.ts
завершено поездок: 60
Длительность генерации 0.21 с, фактический темп 284.36 поездок/с

❯ make partitions
docker compose exec -T kafka /opt/kafka/bin/kafka-get-offsets.sh --bootstrap-server localhost:9092 --topic events.trip
events.trip:0:6
events.trip:1:104
events.trip:2:10

❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT kafka_partition, count(DISTINCT eventid) FROM trip_facts WHERE eventtype = 'created' AND NOT historical GROUP BY 1;
 kafka_partition | count
-----------------+-------
               0 |     3
               1 |    52
               2 |     5
(3 rows)
```

### Итоги опыта 6

```
❯ make down
docker compose down -v --remove-orphans
[+] down 7/7
 ✔ Container system-design-new-project-449-notifier-1 Removed                                                                                                                                                  0.2s
 ✔ Container system-design-new-project-449-connect-1  Removed                                                                                                                                                  1.5s
 ✔ Container system-design-new-project-449-app-1      Removed                                                                                                                                                  0.1s
 ✔ Container system-design-new-project-449-provider-1 Removed                                                                                                                                                  0.1s
 ✔ Container system-design-new-project-449-kafka-1    Removed                                                                                                                                                  0.8s
 ✔ Container system-design-new-project-449-db-1       Removed                                                                                                                                                  0.2s
 ✔ Network system-design-new-project-449_default      Removed                                                                                                                                                  0.1s

❯ make up
docker compose up -d --wait db
[+] up 2/2
 ✔ Network system-design-new-project-449_default Created                                                                                                                                                       0.0s
 ✔ Container system-design-new-project-449-db-1  Healthy                                                                                                                                                       2.6s
docker compose run --rm app make setup
[+] run 2/2
 ✔ Container system-design-new-project-449-db-1                 Healthy                                                                                                                                        0.0s
 ✔ Container system-design-new-project-449-app-run-6e0ed5e28990 Created                                                                                                                                        0.0s
npm ci

added 19 packages, and audited 20 packages in 1s

found 0 vulnerabilities
npm run migrate

> migrate
> node src/migrate.ts

applied migrations/001-schema.sql
applied migrations/002-outbox.sql
applied migrations/003-chaos.sql
applied migrations/004-delivery.sql
applied migrations/005-historical.sql
applied migrations/006-review.sql
applied seed.sql
docker compose up -d --wait app provider
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.7s
 ✔ Container system-design-new-project-449-app-1      Healthy                                                                                                                                                  5.6s
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  2.1s
docker compose up -d --wait kafka connect
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1      Healthy                                                                                                                                                   4.7s
 ✔ Container system-design-new-project-449-kafka-1   Healthy                                                                                                                                                   4.7s
 ✔ Container system-design-new-project-449-connect-1 Healthy                                                                                                                                                  14.7s
docker compose exec -T app node bin/apply.ts
notification-sink.json: коннектор notification-sink применён
outbox-connector.json: коннектор outbox применён
projection-sink.json: коннектор projection-sink применён
docker compose up -d --wait notifier
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.6s
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  0.6s
 ✔ Container system-design-new-project-449-notifier-1 Healthy                                                                                                                                                  2.6s
 29s
❯ make activate
docker compose stop app
[+] stop 1/1
 ✔ Container system-design-new-project-449-app-1 Stopped                                                                                                                                                       0.1s
docker compose run --rm --no-deps app make migrate
[+] run 1/1
 ✔ Container system-design-new-project-449-app-run-ff6f64006187 Created                                                                                                                                        0.0s
npm run migrate

> migrate
> node src/migrate.ts

applied migrations/001-schema.sql
applied migrations/002-outbox.sql
applied migrations/003-chaos.sql
applied migrations/004-delivery.sql
applied migrations/005-historical.sql
applied migrations/006-review.sql
applied seed.sql
docker compose run --rm --no-deps app node bin/backfill.ts
[+] run 1/1
 ✔ Container system-design-new-project-449-app-run-e155bc92d466 Created                                                                                                                                        0.0s
Начальный снимок опубликовал 0 фактов. Граница активации сохранена.
docker compose up -d --wait --force-recreate app
[+] up 2/2
 ✔ Container system-design-new-project-449-db-1  Healthy                                                                                                                                                       0.6s
 ✔ Container system-design-new-project-449-app-1 Healthy                                                                                                                                                       5.6s
/Library/Developer/CommandLineTools/usr/bin/make stream-up
docker compose up -d --wait kafka connect
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1      Healthy                                                                                                                                                   0.5s
 ✔ Container system-design-new-project-449-kafka-1   Healthy                                                                                                                                                   0.5s
 ✔ Container system-design-new-project-449-connect-1 Healthy                                                                                                                                                   0.5s
docker compose exec -T app node bin/apply.ts
notification-sink.json: коннектор notification-sink применён
outbox-connector.json: коннектор outbox применён
projection-sink.json: коннектор projection-sink применён
docker compose up -d --wait notifier
[+] up 3/3
 ✔ Container system-design-new-project-449-db-1       Healthy                                                                                                                                                  0.5s
 ✔ Container system-design-new-project-449-provider-1 Healthy                                                                                                                                                  0.5s
 ✔ Container system-design-new-project-449-notifier-1 Healthy                                                                                                                                                  0.5s
 8s
❯ make report
docker compose exec -T db psql -U postgres -d taxi -v ON_ERROR_STOP=1 -q < db/report.sql

❯ make traffic N=1000 DAYS_BACK=3
docker compose exec -T -e N=1000 -e HOT=0.7 -e DAYS_BACK=3 -e RPS=0 app node bin/traffic.ts
завершено поездок: 1000
Длительность генерации 2.72 с, фактический темп 367.65 поездок/с

❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT count(*) FROM provider_attempts;
 count
-------
  1000
(1 row)


❯ make rebuild-report
docker compose exec -T app node bin/rebuild.ts
daily_report_v2 построено. Сверьте его с daily_report при остановленном генераторе.

❯ docker compose exec -T app curl -s localhost:8080/health
{"status":"ok","instance":"a5ee91f4-996a-420d-ac04-992b679790a9"}

❯ make partitions
docker compose exec -T kafka /opt/kafka/bin/kafka-get-offsets.sh --bootstrap-server localhost:9092 --topic events.trip
events.trip:0:702
events.trip:1:660
events.trip:2:638

❯ make lag
docker compose exec -T kafka /opt/kafka/bin/kafka-consumer-groups.sh --bootstrap-server localhost:9092 --describe --all-groups 2>/dev/null | grep -E 'GROUP|events' || true
GROUP                     TOPIC           PARTITION  CURRENT-OFFSET  LOG-END-OFFSET  LAG             CONSUMER-ID                                                                 HOST            CLIENT-ID
connect-notification-sink events.trip     0          702             702             0               connector-consumer-notification-sink-0-4926a7f5-a333-46a6-a444-505ec9314104 /172.19.0.6     connector-consumer-notification-sink-0
connect-notification-sink events.trip     1          660             660             0               connector-consumer-notification-sink-0-4926a7f5-a333-46a6-a444-505ec9314104 /172.19.0.6     connector-consumer-notification-sink-0
connect-notification-sink events.trip     2          638             638             0               connector-consumer-notification-sink-0-4926a7f5-a333-46a6-a444-505ec9314104 /172.19.0.6     connector-consumer-notification-sink-0
GROUP                      TOPIC           PARTITION  CURRENT-OFFSET  LOG-END-OFFSET  LAG             CONSUMER-ID                                                                  HOST            CLIENT-ID
connect-projection-rebuild events.trip     0          702             702             0               connector-consumer-projection-rebuild-0-26d29781-6564-4d63-9b09-9e239f815005 /172.19.0.6     connector-consumer-projection-rebuild-0
connect-projection-rebuild events.trip     1          660             660             0               connector-consumer-projection-rebuild-0-26d29781-6564-4d63-9b09-9e239f815005 /172.19.0.6     connector-consumer-projection-rebuild-0
connect-projection-rebuild events.trip     2          638             638             0               connector-consumer-projection-rebuild-0-26d29781-6564-4d63-9b09-9e239f815005 /172.19.0.6     connector-consumer-projection-rebuild-0
GROUP                   TOPIC           PARTITION  CURRENT-OFFSET  LOG-END-OFFSET  LAG             CONSUMER-ID                                                               HOST            CLIENT-ID
connect-projection-sink events.trip     0          702             702             0               connector-consumer-projection-sink-0-570b05db-c7e8-44c4-9306-67818326d4c0 /172.19.0.6     connector-consumer-projection-sink-0
connect-projection-sink events.trip     1          660             660             0               connector-consumer-projection-sink-0-570b05db-c7e8-44c4-9306-67818326d4c0 /172.19.0.6     connector-consumer-projection-sink-0
connect-projection-sink events.trip     2          638             638             0               connector-consumer-projection-sink-0-570b05db-c7e8-44c4-9306-67818326d4c0 /172.19.0.6     connector-consumer-projection-sink-0

❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT count(*) FROM daily_report;
 count
-------
    20
(1 row)

taxi=# SELECT count(*) FROM daily_report_v2;
 count
-------
    20
(1 row)

taxi=# SELECT count(*)
taxi-# FROM daily_report r
taxi-# JOIN daily_report_v2 v ON r.city = v.city AND r.day = v.day AND r.event_type = v.event_type
taxi-# WHERE r.trips = v.trips AND r.total = v.total;
 count
-------
    20
(1 row)

taxi=# SELECT count(*) FROM provider_attempts;
 count
-------
  1000
(1 row)
```


## Вывод

TODO. Шаг «Выпуск и нагрузка». Сопоставление с прогнозом и требованием восстановления, пределы вывода на одном компьютере и общей базе.

### Вывод по опыту 1

Данные опыта совпали с прогнозом. При остановленном провайдере, задачи на уведомления в `notification_jobs` находились в состоянии `pending`. Смена шаблона на `v2` на эти задания никак не повлияла, самих текстов уведомлений в этих заданиях нет. После перезагрузки сервиса уведомлений с новым шаблоном, все ожидающие задания отправились с новым шаблоном. Дублей уведомлений в `provider_deliveries` нет. `instance` у API-сервиса такси не поменялся после выпуска нового шаблона уведомлений, потому что сервисы API-такси и уведомлений независимые. При этом `instance` у сервиса уведомлений сменился.

### Вывод по опыту 2

Данные опыта совпали с прогнозом. После отката версии уведомителя, уведомления для новых поездок стали приходить с шаблоном `v1`. Инстанс API-сервиса такси, также как и в прошлом опыте, не поменялся. Версия шаблона `v1` сохранилась после остановки и запуска уведомителя. Уже доставленные сообщения с прошлого опыта остались с шаблоном `v2`. Инстанс уведомителя после остановки и нового запуска поменялся.

### Вывод по опыту 3

Данные опыта практически совпали с прогнозом. `make freshness` показывает, что все успешно доставлено (`complete: true`). Доставка 2000 уведомлений после включения сервиса произошла за 33с, это около 2000 / 33 = 60/с, что укладывается в требование "восстановление свежести за 5 минут после возобновления". Расхождение с прогнозом  (60/с вместо 80/с, 33 с вместо 25) - это потолок политики, а отправления у нас упираются в единственную копию уведомителя. `make freshness` показал p95 = 177 сек - это время простоя + догона уведомлений. Пиковое значение доставки уведомлений: 64/сек, сопоставимо с нашим прогнозом "до 80/сек". Опыт проводился на локальном стенде, поэтому в реальных боевых условиях и на разных базах могут быть другие результаты.

В расчетах для догона за 5 минут было необходимо минимум 28 уведомлений/с, а у нас 60/с. Это ниже теоретических расчетов 80/с и ниже лимитов провайдера 100/с. В лимит провайдера не упираемся, отправитель ограничен своей скоростью работы.

У показателей p95 = 0.781 сек, так что остановка уведомителя на них не повлияла.

### Вывод по опыту 4

#### Вариант с 1 уведомителем

Время между включением провайдера и последним доставленным уведомлением показывает, что 200 уведомлений разослались за 2.9с, получается 200 / 2.9 =
69 уведомлений/с. Пиковое значение попыток доставки уведомлений: 70/с, сопоставимо с нашим прогнозом "до 80/с". `notifications(p95)` из `freshness`
получилось 56 с, сюда еще входит время простоя (получается простой + догон). Здесь скорость выше, чем в опыте 3, потому что `notification_jobs` уже была заполнена.

#### Вариант с 2 уведомителями

Время между включением провайдера и последним доставленным уведомлением показывает, что 200 уведомлений разослались за 2.74с, получается 200 / 2.74 =
73 уведомления/с. Пиковое значение попыток доставки уведомлений: 73/с, то есть рассылка шла с максимальной пиковой скоростью. `notifications(p95)` из `freshness` получилось 26 с, сюда еще входит время простоя (получается простой + догон). Сравнивать p95 нет никакого смысла между этими двумя вариантами, потому что тут включено время выключения провайдера. Необходимо сравнивать время с начала работы провайдера до времени доставки последнего уведомления. По сравнению с вариантом с 1 уведомителем прибавка составила всего 4 уведомления/с. Прибавка маленькая, разница 0,16 с на один прогон по 200 заданий может быть просто случайностью.

По прогнозу ждали 2.5с для двух экземпляров уведомителя, получилось по факту 2.74с. Двукратного увеличения скорости не получилось. Немного не дотянули до порога политики в 80/с, это объясняется тем, что опыты запускаются на одном компьютере с базой. Два уведомителя не дают значимого ускорения, потому что у них общий лимит `maxAttemptsPerSecond` в 80/с, они делят, как и ресурсы тестового стенда и базу. Для более честного прогона надо создавать больше поездок, делать несколько повторов и запускать уведомители на разных машинах.


### Вывод по опыту 5

#### Вариант с ключом tripId

По распределению видно, что каждая партиция получила примерно равное количество сообщений:
```
 kafka_partition | count
-----------------+-------
               0 |    28
               1 |    20
               2 |    12
```
               
* 0 - 28 / 60 * 100 = 47%
* 1 - 20 / 60 * 100 = 33%
* 2 - 12 / 60 * 100 = 20%

Разница в 27% между самой заполненной и самой незаполненной партицией объясняется маленькими объемами событий. На 60 поездках разброс заметный, но требование по ключу `tripId` выполнено: все 3 партиции заняты, в самой загруженной 28 из 60 поездок, это меньше половины (30).


#### Вариант с ключом city

Видно что распределение неравномерное:
```
 kafka_partition | count
-----------------+-------
               0 |     3
               1 |    52
               2 |     5
```

* 0 - 3 / 60 * 100 = 5%
* 1 - 52 / 60 * 100 = 87%
* 2 - 5 / 60 * 100 = 8%

Так получилось, потому что 70% поездок были с одного города и на партицию `1` пришлось 2 города, поэтому там 87% поездок. Партиции 0 и 2 принимали сообщения из двух других городов. Прогноз "70% и больше, в остальных 10-20%" сбылся: 87%, 5%, 8%. 5% и 8% не дотягивают до 10%, это объясняется маленькими объемами данных. При догоне одному консьюмеру достанется 87% работы, а два других быстро закончат и будут простаивать.

В нашем случае ключ `tripId` показал равномерное распределение, что сошлось с прогнозом. Этот вариант лучше, чем `city`, потому что приемники нагружены равномерно, и при догоне работают все три.

Порядок фактов поездки сохраняется при любом из двух ключей, так что выбор решает только распределение.


### Вывод по опыту 6

По запросам в таблицы отчетов видно, что отчеты совпадают: 20 строк в каждом отчете, все 20 совпали по числу и сумме, лишних сочетаний нет. У групп консьюмеров одинаковое текущее смещение: сверка на границе 702/660/638 по партициям, обе группы дочитали до нее. Новых отправок уведомлений не было (1000 попыток до и 1000 после), потому что мы добавили только новую группу консьюмеров в показатели (у `projection-rebuild` своя группа, и пишет она только в свою таблицу `trip_facts_v2`, позиция `notification-sink` не сдвигается). Пересчет только перечитывает журнал и сдвигает оффсет своей группы консьюмеров, эту операцию можно делать сколько угодно раз. Отправка нотификаций вызывает внешнее действие - отправку уведомления пользователю - и перечитывание этой группой кносьюмеров может вызвать повторную отправку уведомлений пользователю. Действующий отчет `daily_report` работает, как и раньше, добавление нового отчета на нем не сказалось.
