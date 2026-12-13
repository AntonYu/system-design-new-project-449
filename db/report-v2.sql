-- Точка расширения для оперативных показателей. Исходное приложение
-- использует таблицу trips; новую модель и запрос проектирует студент.
-- Требуемые колонки daily_report_v2: city, day, event_type, trips, total.
CREATE OR REPLACE VIEW trip_facts_v2_unique AS
SELECT DISTINCT ON (eventid) *
FROM trip_facts_v2
ORDER BY eventid, received_at;

CREATE OR REPLACE VIEW daily_report_v2 AS
SELECT
    city,
    (occurredat::timestamptz AT TIME ZONE 'UTC')::DATE AS day,
    eventtype as event_type,
    COUNT(*) AS trips,
    SUM(price) AS total
FROM trip_facts_v2_unique
GROUP BY city, day, eventtype;
