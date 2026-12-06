-- Точка расширения для публикации. $1 содержит JSON снимка факта.
-- В исходном приложении mode = direct, поэтому файл не вызывается.
-- Составьте INSERT после выбора источника, контракта и границы транзакции.
INSERT INTO outbox (id, aggregatetype, aggregateid, type, payload, occurred_at)
VALUES (
    ($1::jsonb ->> 'eventId')::uuid,
    'trip',
    $1::jsonb ->> 'tripId',
    $1::jsonb ->> 'eventType',
    $1::jsonb,
    ($1::jsonb ->> 'occurredAt')::timestamptz AT TIME ZONE 'UTC'
);
