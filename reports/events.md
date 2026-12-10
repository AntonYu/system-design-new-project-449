## Прогноз

TODO. Шаг «Отказы». Прогноз каждого опыта, записанный до его запуска, отдельным абзацем на опыт.

### Опыт 1

При отказе из-за того что мы сохраняем поездку вместе с фактом в `outbox` в транзакции, действует принцип все или ничего. При отказе сохранения поездки или факта, транзакция не исполнится и откатится. При отказе `fail-next`, последующий `complete` вернет ошибку и не должен обновлять в базе статус поездки на `completed` и дату завершения, а также создавать факт в `outbox`. Статус поездки останется `accepted`, как после создания поездки. В `outbox` записи `completed` для этой поездки не будет.

После `fail-clear` и последующего `complete`, поездка примет статус `completed`, а в `outbox` появится запись `completed` для этой поездки. Последующий `complete` вернет текущую запись (у нее и так уже статус `completed`) и запись в `outbox` не создаст, время завершения не поменяется.


### Опыт 2

При недоступности провайдера все факты должны сохраняться в `outbox`, через `Debezium` доставляться в `Kafka`, новые записи в `notify_inbox` появляются, оффсет в кафка-топике сдвигается. `make trip` должен проходить быстро при недоступности провайдера, потому что мы отправляем в него сообщения асинхронно.

* `make notifications` - в `notification_jobs` хранится невыполненная работа, покажет записи по уведомлениям в состоянии `pending`, `attempts` у заданий должны расти со временем. после перехода в `MODE=healthy` все записи в `notification_jobs` должны перейти в статус `delivered`. В таблицу `provider_deliveries` должно добавиться записей по количеству созданных поездок;
* `make source-report` должен показать созданные в рамках опыта поездки;
* `make reconcile` - показатели должны сходиться, потому что они независимы от провайдера.

### Опыт 3

При потере ответа от провайдера будет создаваться запись в `provider_deliveries` и `provider_attempts`, в `notification_jobs` будет висеть запись со `state=pending`. При повторной доставке новые записи в `provider_deliveries` не добавятся, только в `provider_attempts`. Второй HTTP-запрос не должен давать второе сообщение в пределах договора провайдера, потому что с каждым запросом провайдеру мы отправляем `Idempotency-Key`, равным `event_id` задания. Провайдер запоминает этот ключ на 24 часа и повтор задания с этим же ключем не создает новое отправление, а возвращает его.
Ответ `delivered` вернется только после восстановления `MODE=healthy`.


### Опыт 4

При остановке синхронизации уведомлений из топика Kafka `events.trip` в инбокс таблицу уведомлений, в `notify_inbox` перестанут создаваться записи, как следствие - по новым поездкам в `notification_jobs` записей не будет тоже, никаких попыток доставок уведомлений до пользователя не будет, оффсет для этой группы консьюмеров не сдвигается, но топик продолжает наполняться. При выполнении `make status` статус у этой группы консьюмеров будет `PAUSED`. Показатели при этом должны работать, потому что они выполняются через другую группу консьюмеров, `make reconcile` должен показать 0 расхождений. При возобновлении работы коннектор должен продолжить чтение с последней несинхронизированной записи, в `notify_inbox` и `notification_jobs` появятся факты и задания по поездкам, созданным во время паузы синхронизации. Уведомления должны будут быть доставлены как обычно, по одному на поездку, без дублей и пропусков.


### Опыт 5

При повторном чтении фактов могут появиться дубли в `trip_facts`, но дублей не должно быть в отчете. Для удаленного факта при перечитывании всех фактов дублей не будет, у всех остальных старых фактов в таблице появятся дубли. `make reconcile` должен показывать 0 расхождений. Число эффектов в `provider_deliveries` не должно увеличиться, также по 1 на каждую поездку, потому что мы работает с коннектором показателей (`projection-sink`), а не уведомлений (`notification-sink`).


### Опыт 6

Для факта `created` увеличится счетчик по дню из поля `occurredAt` (время создания поездки). После команды `make traffic N=12 DAYS_BACK=3` 12 фактов `created` прибавятся к сегодняшнему дню.
Для факта `completed` увеличится счетчик по дню из поля `occurredAt` (время завершения поездки). После команды `make traffic N=12 DAYS_BACK=3` 12 фактов `completed` прибавятся случайно по 3 последним суткам.
`make reconcile` не должен показать расхождений, сверка в базе группирует по `completed_at`.


## Условия опыта

TODO. Шаг «Требования». Исходный режим `direct` и режимы провайдера. Шаг «Расширение». Граница публикации, ключ, число партиций, срок хранения, темп и объём замера свежести. Шаг «Отказы». Команды и граница сверки каждого опыта.

Исходный режим `direct` делает синхронный вызов к провайдеру при создании поездки.
Режимы провайдеров:
* при `slow` провайдер обрабатывает запрос 2 секунды;
* при `unavailable` провайдер отвечает 503 ошибкой;

Тайм-аут ответа провайдера - 2 секунды, без ретраев.

Расширение: публикация в режиме `transaction` (факт в `outbox` в одной транзакции с поездкой), топик `events.trip`, ключ `tripId`, 3 партиции, хранение 8 суток, на локальном тестовом стенде 1 брокер. Замер свежести: 200 поездок с темпом 10 RPS, провайдер `healthy`.

### Условия опыта 1

Команды опыта: make trip, fail-next, complete, fail-clear, дважды complete. Сверяли `trips.status` по `id` поездки, полученной из `make trip`; наличие записей в `outbox` по `aggregateid` с тем же `id` из `make trip`; `trips.completed_at` после двойного завершения поездки.


### Условия опыта 2

Команды опыта: make trip 3 раза, make notifications 2 раза, make source-report, make reconcile. Сверяли наличие добавленных поездок со статусом `accepted`, наличие записей в `notification_jobs` со статусом `pending` и количеством `attempts`, отсутствие расхождения в отчете показателей. После восстановления провайдера - отсутствие записей с `notifications_jobs.state="pending"`, а также наличие записей в `provider_deliveries` для каждой поездки.


### Условия опыта 3

Команды опыта: устанавливаем режим `MODE=lost-response`, make trip. В режиме `MODE=lost-response` сверяли статус задания и количество попыток в `notification_jobs`, количество попыток на стороне провайдера в `provider_attempts` и наличие доставки в `provider_deliveries`.


### Условия опыта 4

Команды опыта: отключаем синхронизацию уведомлений `make pause SINK=notification-sink`. Создали 3 поездки - make trip. Убедились что нет записей в таблице инбокса уведомлений `notify_inbox` и заданий `notification_jobs`. После включения синхронизации уведомлений все они оказались доставлены, проверяем наличие записей в `provider_deliveries` по созданным поездкам. Во время отключения синхронизации не должно быть расхождений в показателях при `make reconcile`.


### Условия опыта 5

Команды опыта: удаляем один факт из `trip_facts`, смотрим количество записей в `provider_deliveries` и количество дублей в `trip_facts` до синхронизации. `make reconcile` должен показать расхождение в 1 поездку. После `make replay SINK=projection-sink` расхождений в `make reconcile` быть не должно, количество уведомлений в `provider_deliveries` такое же, удаленная запись о поездке в `trip_facts` присутствует. Дубли в `trip_facts` есть для всех записей, присутствоваших ранее в таблице, кроме удаленного факта.


### Условия опыта 6

Команды опыта: добавляем поездки, завершенные в прошлом `make traffic N=12 DAYS_BACK=3`, смотрим схождение по `make reconcile`.

## Итоги прогона

TODO. Шаг «Требования». Время создания поездки при `slow` и `unavailable`, записи `provider_deliveries`. Шаг «Расширение». Размер полезной нагрузки, время создания при `slow`, вывод `make freshness`. Шаг «Отказы». Наблюдения каждого опыта.

Логи итогов прогона на тестовом стенде:

Режим `slow`:

```
❯ make provider MODE=slow
docker compose exec -T -e LIMIT=100 app node bin/provider.ts slow
{"mode":"slow","limit":100}

❯ time make trip
2
make trip  0.06s user 0.04s system 4% cpu 2.269 total
```

Режим `unavailable`:
```
❯ make provider MODE=unavailable
docker compose exec -T -e LIMIT=100 app node bin/provider.ts unavailable
{"mode":"unavailable","limit":100}

❯ time make trip
3
make trip  0.06s user 0.03s system 36% cpu 0.234 total
```

| Режим провайдера | Время создания поездок |
| :--- | :--- |
| slow | ~2.3 сек | 
| unavailable | 0.2 сек | 

Итоговые записи в таблице `provider_deliveries` (поездка id=1 была создана в `healthy` режиме до опыта):
```

taxi=# select * from provider_deliveries;
 id |                 key                  | trip_id |      text      |          created_at           | template_version
----+--------------------------------------+---------+----------------+-------------------------------+------------------
  1 | afdfd0ae-6158-4bc8-866c-9017df3e9eb2 |       1 | Заказ 1 принят | 2026-12-05 14:47:14.35556+00  | direct
  2 | 46af0629-cd6e-46c6-967a-2efa11b998cf |       2 | Заказ 2 принят | 2026-12-05 16:10:03.807709+00 | direct
(2 rows)

```

### Итоги прогона после настройки публикации в Kafka

```
❯ make traffic N=20
docker compose exec -T -e N=20 -e HOT=0.7 -e DAYS_BACK=0 -e RPS=0 app node bin/traffic.ts
завершено поездок: 20
Длительность генерации 0.14 с, фактический темп 147.06 поездок/с

❯ make report
docker compose exec -T db psql -U postgres -d taxi -v ON_ERROR_STOP=1 -q < db/report.sql

❯ make reconcile
docker compose exec -T app node bin/reconcile.ts
kazan 2026-12-06 completed: база 1 / 727, показатели 1 / 727, ok
kazan 2026-12-06 created: база 1 / 727, показатели 1 / 727, ok
moscow 2026-12-05 created: база 3 / 1500, показатели 3 / 1500, ok
moscow 2026-12-06 completed: база 16 / 10945, показатели 16 / 10945, ok
moscow 2026-12-06 created: база 16 / 10945, показатели 16 / 10945, ok
sochi 2026-12-06 completed: база 2 / 1115, показатели 2 / 1115, ok
sochi 2026-12-06 created: база 2 / 1115, показатели 2 / 1115, ok
spb 2026-12-06 completed: база 1 / 851, показатели 1 / 851, ok
spb 2026-12-06 created: база 1 / 851, показатели 1 / 851, ok
Расхождений: 0

❯ make notifications
docker compose exec -T db psql -U postgres -d taxi -c 'SELECT state, count(*), max(attempts) AS attempts FROM notification_jobs GROUP BY state'
   state   | count | attempts
-----------+-------+----------
 delivered |    20 |        1
(1 row)
```

Сверка без расхождений, старые поездки (moscow 2026-12-05) тоже посчитаны. Уведомлений 20 - только на новые поездки, по 3 старым ничего не отправилось.

### Итоги создания заказа для режима transaction

```
❯ time make trip
24
make trip  0.06s user 0.03s system 37% cpu 0.230 total
```

В режиме `direct` создание занимало ~2.3с, сейчас 0.23с. Приложение не ждет провайдера, укладывается в бюджет 1500 мс. Провайдер в `slow` отвечает за 2 с, а отправитель ждет 700 мс, поэтому ответа не дожидался и повторял. Провайдер при этом сообщение сохранил, а повторы с тем же ключом дублей не дали: в `provider_deliveries` по поездке 24 одна запись. После возврата `healthy` задание стало `delivered` (202 попытки).


### Замер свежести 

```
❯ make traffic N=200 RPS=10
docker compose exec -T -e N=200 -e HOT=0.7 -e DAYS_BACK=0 -e RPS=10 app node bin/traffic.ts
завершено поездок: 200
Длительность генерации 20.21 с, фактический темп 9.90 поездок/с

❯  make freshness
docker compose exec -T app node bin/freshness.ts
{
  "expected": {
    "notifications": "200",
    "projection": "400"
  },
  "complete": true,
  "notifications": {
    "samples": "200",
    "p95_seconds": 0.9886703
  },
  "projection": {
    "samples": "400",
    "p95_seconds": 0.88330075
  },
  "attempts": {
    "peak_attempts_per_second": "15"
  },
  "jobs": [
    {
      "state": "delivered",
      "n": "200"
    }
  ]
}
```


Судя по отчету, заданный темп в 10 RPS выдержан - фактический темп 9.90 RPS. 
Объем: 200 поездок, 400 фактов.
p95 доставки уведомлений (200): требование 10с, фактически - 0.99с
p95 применения фактов (400): требование свежести 15с, фактически - 0.88с
Пик попыток/c = 15, лимит провайдера - 100/c. 
Ограничения замера: тестовый локальный стенд, провайдер всегда в режиме `healthy`, всего 200 поездок, отсутствие отказов.


### Итоги опыта 1

```
❯ make trip
201

❯ make fail-next TRIP=201 WHERE=outbox
docker compose exec -T db psql -U postgres -d taxi -q -c "INSERT INTO chaos_poison (trip_id, at) VALUES (201, 'outbox') ON CONFLICT DO NOTHING"

❯ make complete TRIP=201
docker compose exec -T app curl -sS -X POST localhost:8080/trips/201/complete -H 'content-type: application/json' -d '{}'; echo
{"error":"internal error"}

❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT id, status, completed_at FROM trips WHERE id =201;
 id  |  status  | completed_at
-----+----------+--------------
 201 | accepted |
(1 row)

taxi=# SELECT type, payload->>'eventId' FROM outbox WHERE aggregateid = '201';
  type   |               ?column?
---------+--------------------------------------
 created | de8a5546-5ad0-4bf8-9050-d1fb496c0f14
(1 row)

❯ make fail-clear
docker compose exec -T db psql -U postgres -d taxi -q -c "DELETE FROM chaos_poison"

❯ make complete TRIP=201
docker compose exec -T app curl -sS -X POST localhost:8080/trips/201/complete -H 'content-type: application/json' -d '{}'; echo
{"id":201,"passengerId":1,"driverId":1,"status":"completed","city":"moscow","price":500,"createdAt":"2026-12-10T15:42:06.167Z","completedAt":"2026-12-10T15:43:18.593Z"}

❯ make complete TRIP=201
docker compose exec -T app curl -sS -X POST localhost:8080/trips/201/complete -H 'content-type: application/json' -d '{}'; echo
{"id":201,"passengerId":1,"driverId":1,"status":"completed","city":"moscow","price":500,"createdAt":"2026-12-10T15:42:06.167Z","completedAt":"2026-12-10T15:43:18.593Z"}

❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT type, payload->>'eventId' FROM outbox WHERE aggregateid = '201';
   type    |               ?column?
-----------+--------------------------------------
 created   | de8a5546-5ad0-4bf8-9050-d1fb496c0f14
 completed | 63382a1b-262a-4d72-aa9b-a0a624fa37d1
(2 rows)
```


### Итоги опыта 2

```
❯ make provider MODE=unavailable
docker compose exec -T -e LIMIT=100 app node bin/provider.ts unavailable
{"mode":"unavailable","limit":100}

❯ make trip
202

❯ make trip
203

❯ make trip
204

❯ make notifications
docker compose exec -T db psql -U postgres -d taxi -c 'SELECT state, count(*), max(attempts) AS attempts FROM notification_jobs GROUP BY state'
   state   | count | attempts
-----------+-------+----------
 pending   |     3 |       10
 delivered |   201 |        1
(2 rows)


❯ make notifications
docker compose exec -T db psql -U postgres -d taxi -c 'SELECT state, count(*), max(attempts) AS attempts FROM notification_jobs GROUP BY state'
   state   | count | attempts
-----------+-------+----------
 pending   |     3 |       34
 delivered |   201 |        1
(2 rows)


❯ make source-report
docker compose exec -T db psql -U postgres -d taxi -c "SELECT city, status, count(*) FROM trips GROUP BY city, status ORDER BY city, status"
  city  |  status   | count
--------+-----------+-------
 kazan  | completed |    21
 moscow | accepted  |     3
 moscow | completed |   142
 sochi  | completed |    20
 spb    | completed |    18
(5 rows)


❯ make reconcile
docker compose exec -T app node bin/reconcile.ts
kazan 2026-12-06 completed: база 21 / 13223, показатели 21 / 13223, ok
kazan 2026-12-06 created: база 21 / 13223, показатели 21 / 13223, ok
moscow 2026-12-06 completed: база 141 / 91231, показатели 141 / 91231, ok
moscow 2026-12-06 created: база 141 / 91231, показатели 141 / 91231, ok
moscow 2026-12-10 completed: база 1 / 500, показатели 1 / 500, ok
moscow 2026-12-10 created: база 4 / 2000, показатели 4 / 2000, ok
sochi 2026-12-06 completed: база 20 / 12128, показатели 20 / 12128, ok
sochi 2026-12-06 created: база 20 / 12128, показатели 20 / 12128, ok
spb 2026-12-06 completed: база 18 / 11486, показатели 18 / 11486, ok
spb 2026-12-06 created: база 18 / 11486, показатели 18 / 11486, ok
Расхождений: 0

❯ make provider MODE=healthy
docker compose exec -T -e LIMIT=100 app node bin/provider.ts healthy
{"mode":"healthy","limit":100}

❯ make notifications
docker compose exec -T db psql -U postgres -d taxi -c 'SELECT state, count(*), max(attempts) AS attempts FROM notification_jobs GROUP BY state'
   state   | count | attempts
-----------+-------+----------
 delivered |   204 |       76
(1 row)


❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT trip_id, count(*) FROM provider_deliveries WHERE trip_id IN (202, 203, 204) GROUP BY trip_id;
 trip_id | count
---------+-------
     202 |     1
     203 |     1
     204 |     1
(3 rows)
```

### Итоги опыта 3

```
❯ make provider MODE=lost-response
docker compose exec -T -e LIMIT=100 app node bin/provider.ts lost-response
{"mode":"lost-response","limit":100}

❯ make trip
205

❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT event_id, state, attempts FROM notification_jobs WHERE trip_id = 205;
               event_id               |  state  | attempts
--------------------------------------+---------+----------
 3c2edd14-e449-41a6-b0e1-7efc116b4601 | pending |       54
(1 row)

taxi=# SELECT count(*) FROM provider_deliveries WHERE trip_id = 205;
 count
-------
     1
(1 row)

taxi=# SELECT count(*) FROM provider_attempts
taxi-# WHERE key = (SELECT event_id FROM notification_jobs WHERE trip_id = 205);
 count
-------
   112
(1 row)

taxi=# SELECT count(*) FROM provider_attempts
WHERE key = (SELECT event_id FROM notification_jobs WHERE trip_id = 205);
 count
-------
   127
(1 row)


❯ make provider MODE=healthy
docker compose exec -T -e LIMIT=100 app node bin/provider.ts healthy
{"mode":"healthy","limit":100}

❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT event_id, state, attempts FROM notification_jobs WHERE trip_id = 205;
               event_id               |   state   | attempts
--------------------------------------+-----------+----------
 3c2edd14-e449-41a6-b0e1-7efc116b4601 | delivered |      141
(1 row)

taxi=# SELECT count(*) FROM provider_deliveries WHERE trip_id = 205;
 count
-------
     1
(1 row)
```

### Итоги опыта 4

```
❯ make pause SINK=notification-sink
docker compose exec -T app node bin/sink.ts pause notification-sink
notification-sink: на паузе

❯ make status SINK=notification-sink
docker compose exec -T app node bin/sink.ts status notification-sink
notification-sink: PAUSED, задачи: PAUSED

❯ make trip
206

❯ make trip
207

❯ make trip
208

❯ make reconcile
docker compose exec -T app node bin/reconcile.ts
kazan 2026-12-06 completed: база 21 / 13223, показатели 21 / 13223, ok
kazan 2026-12-06 created: база 21 / 13223, показатели 21 / 13223, ok
moscow 2026-12-06 completed: база 141 / 91231, показатели 141 / 91231, ok
moscow 2026-12-06 created: база 141 / 91231, показатели 141 / 91231, ok
moscow 2026-12-10 completed: база 1 / 500, показатели 1 / 500, ok
moscow 2026-12-10 created: база 8 / 4000, показатели 8 / 4000, ok
sochi 2026-12-06 completed: база 20 / 12128, показатели 20 / 12128, ok
sochi 2026-12-06 created: база 20 / 12128, показатели 20 / 12128, ok
spb 2026-12-06 completed: база 18 / 11486, показатели 18 / 11486, ok
spb 2026-12-06 created: база 18 / 11486, показатели 18 / 11486, ok
Расхождений: 0

❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT count(*) FROM notify_inbox WHERE tripid IN (206, 207, 208);
 count
-------
     0
(1 row)

taxi=# SELECT count(*) FROM notification_jobs WHERE trip_id IN (206, 207, 208);
 count
-------
     0
(1 row)

❯ make resume SINK=notification-sink
docker compose exec -T app node bin/sink.ts resume notification-sink
notification-sink: возобновлён

❯ make status SINK=notification-sink
docker compose exec -T app node bin/sink.ts status notification-sink
notification-sink: RUNNING, задачи: RUNNING

❯ make notifications
docker compose exec -T db psql -U postgres -d taxi -c 'SELECT state, count(*), max(attempts) AS attempts FROM notification_jobs GROUP BY state'
   state   | count | attempts
-----------+-------+----------
 delivered |   208 |      141
(1 row)

❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT trip_id, count(*) FROM provider_deliveries
taxi-# WHERE trip_id IN (206, 207, 208) GROUP BY trip_id;
 trip_id | count
---------+-------
     206 |     1
     207 |     1
     208 |     1
(3 rows)
```

### Итоги опыта 5

```
❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT eventid, tripid, eventtype FROM trip_facts LIMIT 1;
               eventid                | tripid | eventtype
--------------------------------------+--------+-----------
 35ba5539-f244-4473-b527-f744c6855bb0 |      2 | created
(1 row)

taxi=# DELETE FROM trip_facts WHERE eventid = '35ba5539-f244-4473-b527-f744c6855bb0';
DELETE 1
taxi=# SELECT count(*) AS rows, count(DISTINCT eventid) AS unique_facts FROM trip_facts;
 rows | unique_facts
------+--------------
  408 |          408
(1 row)

taxi=# SELECT count(*) FROM provider_deliveries;
 count
-------
   208
(1 row)

❯ make reconcile
docker compose exec -T app node bin/reconcile.ts
kazan 2026-12-06 completed: база 21 / 13223, показатели 21 / 13223, ok
kazan 2026-12-06 created: база 21 / 13223, показатели 21 / 13223, ok
moscow 2026-12-06 completed: база 141 / 91231, показатели 141 / 91231, ok
moscow 2026-12-06 created: база 141 / 91231, показатели 140 / 90482, РАСХОЖДЕНИЕ
moscow 2026-12-10 completed: база 1 / 500, показатели 1 / 500, ok
moscow 2026-12-10 created: база 8 / 4000, показатели 8 / 4000, ok
sochi 2026-12-06 completed: база 20 / 12128, показатели 20 / 12128, ok
sochi 2026-12-06 created: база 20 / 12128, показатели 20 / 12128, ok
spb 2026-12-06 completed: база 18 / 11486, показатели 18 / 11486, ok
spb 2026-12-06 created: база 18 / 11486, показатели 18 / 11486, ok
Расхождений: 1
make: *** [reconcile] Error 1

❯ make replay SINK=projection-sink
docker compose exec -T app node bin/sink.ts replay projection-sink
projection-sink: позиция сброшена, события читаются с начала

❯ make reconcile
docker compose exec -T app node bin/reconcile.ts
kazan 2026-12-06 completed: база 21 / 13223, показатели 21 / 13223, ok
kazan 2026-12-06 created: база 21 / 13223, показатели 21 / 13223, ok
moscow 2026-12-06 completed: база 141 / 91231, показатели 141 / 91231, ok
moscow 2026-12-06 created: база 141 / 91231, показатели 141 / 91231, ok
moscow 2026-12-10 completed: база 1 / 500, показатели 1 / 500, ok
moscow 2026-12-10 created: база 8 / 4000, показатели 8 / 4000, ok
sochi 2026-12-06 completed: база 20 / 12128, показатели 20 / 12128, ok
sochi 2026-12-06 created: база 20 / 12128, показатели 20 / 12128, ok
spb 2026-12-06 completed: база 18 / 11486, показатели 18 / 11486, ok
spb 2026-12-06 created: база 18 / 11486, показатели 18 / 11486, ok
Расхождений: 0

❯ make psql
docker compose exec db psql -U postgres -d taxi
psql (18.7)
Type "help" for help.

taxi=# SELECT count(*) FROM trip_facts WHERE eventid = '35ba5539-f244-4473-b527-f744c6855bb0';
 count
-------
     1
(1 row)

taxi=# SELECT count(*) AS rows, count(DISTINCT eventid) AS unique_facts FROM trip_facts;
 rows | unique_facts
------+--------------
  817 |          409
(1 row)

taxi=# SELECT count(*) FROM provider_deliveries;
 count
-------
   208
(1 row)
```


### Итоги опыта 6

```
❯ make traffic N=12 DAYS_BACK=3
docker compose exec -T -e N=12 -e HOT=0.7 -e DAYS_BACK=3 -e RPS=0 app node bin/traffic.ts
завершено поездок: 12
Длительность генерации 0.07 с, фактический темп 173.91 поездок/с

❯ make reconcile
docker compose exec -T app node bin/reconcile.ts
kazan 2026-12-06 completed: база 21 / 13223, показатели 21 / 13223, ok
kazan 2026-12-06 created: база 21 / 13223, показатели 21 / 13223, ok
kazan 2026-12-10 completed: база 1 / 944, показатели 1 / 944, ok
kazan 2026-12-10 created: база 1 / 944, показатели 1 / 944, ok
moscow 2026-12-06 completed: база 141 / 91231, показатели 141 / 91231, ok
moscow 2026-12-06 created: база 141 / 91231, показатели 141 / 91231, ok
moscow 2026-12-08 completed: база 1 / 529, показатели 1 / 529, ok
moscow 2026-12-09 completed: база 4 / 3650, показатели 4 / 3650, ok
moscow 2026-12-10 completed: база 4 / 2946, показатели 4 / 2946, ok
moscow 2026-12-10 created: база 16 / 10625, показатели 16 / 10625, ok
sochi 2026-12-06 completed: база 20 / 12128, показатели 20 / 12128, ok
sochi 2026-12-06 created: база 20 / 12128, показатели 20 / 12128, ok
sochi 2026-12-08 completed: база 1 / 539, показатели 1 / 539, ok
sochi 2026-12-09 completed: база 1 / 563, показатели 1 / 563, ok
sochi 2026-12-10 created: база 2 / 1102, показатели 2 / 1102, ok
spb 2026-12-06 completed: база 18 / 11486, показатели 18 / 11486, ok
spb 2026-12-06 created: база 18 / 11486, показатели 18 / 11486, ok
spb 2026-12-10 completed: база 1 / 634, показатели 1 / 634, ok
spb 2026-12-10 created: база 1 / 634, показатели 1 / 634, ok
Расхождений: 0
```

## Вывод

TODO. Шаг «Требования». Почему исходный договор не отвечает новым требованиям. Шаг «Расширение». Принятые решения и их цена. Шаг «Отказы». Сопоставление прогнозов с результатами и причина каждого расхождения.

Исходный режим `direct` отправляет уведомление синхронно внутри запроса при создании поездки, без повтора и без записи о неотправленной работе. Исходный договор допускает недоставленное уведомление. Новые требования этого не допускают: принятая работа не должна теряться при остановке провайдера до 10 минут, а создание поездки не должно ждать провайдера. Поэтому:
- время создания зависит от провайдера: при `slow` - ~2,3 сек при бюджете 1500 мс;
- при обрыве по таймауту результат неизвестен: приложение не дождалось ответа, а поездка с id=2 есть в `provider_deliveries`;
- при `unavailable` поездка создается успешно за 0.2 сек, поездки 3 в `provider_deliveries` нет, уведомление потеряно без возможности повтора. Требование "10 минут остановки без потери" не выполняется, как и "восстановление свежести за 5 минут" (неотправленная работа нигде не сохраняется, не знаем что именно надо доотправить);
- факты для показателей не публикуются вовсе.

Расширение:
- outbox в одной транзакции с поездкой - создание не ждет ни провайдера, ни Kafka. Цена: Debezium и Kafka в системе;
- показатели отбрасывают дубли при чтении - не нужна миграция. Цена: дубли лежат в таблице, фильтрация дублей в отчете.

### Опыт 1

Итоги опыта 1 совпали с прогнозом, потому что при завершении поездки, изменение ее статуса и запись этого факта в `outbox` находятся в транзакции. Действует принцип "все или ничего". Повторное завершение поездки видит статус `completed` и возвращает поездку как есть, не меняя время завершения поездки `completed_at` и нового факта в `outbox` не создает.

### Опыт 2

Итоги опыта 2 совпали с прогнозом. Пути уведомлений и показателей независимы, поэтому отказ провайдер никак не влиял на пересчет отчета показателей (сверка прошла без расхождений, с новыми поездками в отчете). Неотправленная работа ждала в `notification_jobs` в `state=pending` и повторялась. После возврата провайдера каждое уведомление доставлено ровно один раз, хотя попыток было до 76: повторы шли с тем же ключом.


### Опыт 3

Итоги опыта 3 совпали с прогнозом. При невозможности получить ответ от провайдера продолжались попытки отправить работу из `notification_jobs`, которая оставалась в `state=pending` и повторялась. По `provider_attempts` видно, что попытки продолжались, в `provider_deliveries` нескольких доставок не было, потому что в `provider_keys` был сохранен `event_id`. С этим же `event_id` в роли ключа идемпотентности мы совершали запросы. Как только переключили на `MODE=healthy`, задача из `notification_jobs` успешно завершилась.

Расхождение с прогнозом: попыток у провайдера больше, чем у отправителя (112 против 54). Похоже что HTTP клиент сам повторяет запрос при обрыве соединения. На результат это не влияет: повторы идут с тем же ключом идемпотентности, доставка в таблице одна.


### Опыт 4

Итоги опыта 4 совпали с прогнозом. При отключенной синхронизации Kafka-топика в инбокс таблицу уведомлений, не появляется новых записей в
`notify_inbox` и `notification_jobs`. При этом расчет показателей работает, потому что у них другая консьюмер группа в Kafka, `make reconcile` показал 0 расхождений. После включения синхронизации, все созданные во время выключенной синхронизации поездки получили уведомления - присутствуют записи в `provider_deliveries`, по одному уведомлению на поездку. Это происходит благодаря тому, что `Kafka Connector` после включения продолжает работать с места предыдущего останова.


### Опыт 5

Итоги опыта 5 совпали с прогнозом. При удалении факта из `trip_facts` появились расхождения в `make reconcile`. После повторной синхронизации, удаленный факт снова появился, как и дубли существовавших ранее записей. Это ожидаемое поведение, дубли мы убираем на этапе построения отчета. После синхронизации `make reconcile` показал 0 расхождений. Количество уведомлений пользователю не увеличилось, потому что мы синхронизировали показатели, а не уведомления.


### Опыт 6

Итоги опыта 6 совпали с прогнозом. При добавлении поездок в прошлом происходит обновление отчета по полю `occurredAt`, которое есть не что иное как `trips.completed_at` для завершенной поездки. Поэтому `make reconcile` выдает 0 расхождений. Факты `created` добавились к сегодняшней дате, `completed` - на случайную дату в промежутке 3-х последних суток до сегодня.


### Результат

- не опубликованное ждет в `outbox`, Debezium подтверждает чтение позицией в журнале базы;
- не прочитанное ждет в Kafka, каждый приемник подтверждает свой offset после записи в свою таблицу;
- не отправленное ждет в `notification_jobs` в `pending`, отправитель подтверждает `delivered` после ответа провайдера;
- провайдер подтверждает, что сохранил сообщение, и помнит ключ 24 часа.
