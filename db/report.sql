-- Точка расширения для оперативных показателей. Исходное приложение
-- использует таблицу trips; новую модель и запрос проектирует студент.
-- Требуемые колонки daily_report: city, day, event_type, trips, total.
CREATE OR REPLACE VIEW trip_facts_unique AS
SELECT DISTINCT ON (eventid) *
FROM trip_facts
ORDER BY eventid, received_at;

CREATE OR REPLACE VIEW daily_report AS
SELECT
    city,
    (occurredat::timestamptz AT TIME ZONE 'UTC')::DATE AS day,
    eventtype as event_type,
    COUNT(*) AS trips,
    SUM(price) AS total
FROM trip_facts_unique
GROUP BY city, day, eventtype;
