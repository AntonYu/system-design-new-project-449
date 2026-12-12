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



## Условия опыта

TODO. Шаг «Выпуск и нагрузка». Политика отправителя, объём накопленной работы, число экземпляров, ключ и число партиций каждого стенда.

### Условия опыта 1

Команды опыта: делаем провайдер доставки уведомлений недоступным `MODE=unavailable`, создаем 3 поездки `make trip`, проверяем что уведомления в статусе `pending` через `make notifications`. Смотрим instance API-такси по `localhost:8080/health`, после чего меняем шаблон уведомлений на `v2` - `make notifier-release VERSION=v2`. После восстановления обычного режима провайдера через `make provider MODE=healthy` создаем еще 3 поездки `make trip` и проверяем их шаблоны и текст в `provider_deliveries` и `notification_jobs`.

### Условия опыта 2

Команды опыта: откат уведомителя на старую версию `make notifier-release VERSION=v1`. Создаем 3 поездки `make trip`. После `notifier-stop` и `notifier-start` версия шаблона уведомителя сохраняется, `instance` меняется. Смотрим instance API-такси по `localhost:8080/health`.

### Условия опыта 3

Команды опыта: запоминаем максимальный `trips.id`, выключаем уведомитель `make notifier-stop` и создаем 2000 поездок `make traffic N=2000`. Далее включаем уведомитель `make notifier-start` и ждем доставки всех уведомлений, проверка по `make notifications`. Запросом проверяем время между первым и последним доставленным уведомлением, затем `make freshness`.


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
