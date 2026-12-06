-- =====================================================================
--  CineBook - File 08: Health check for the deliberately duplicated data
--
--  The design copies a few values on purpose (see DE/03_normalization.md,
--  section 6). Each query counts rows where the copy DISAGREES with the
--  original. Every count must be 0.
--
--  Run in psql:  psql -d cinebook -f DE/sql/08_verify_denormalized_data.sql
-- =====================================================================
\pset footer off

SELECT * FROM (
SELECT '1. movies.rating_sum / rating_count  vs  reviews' AS check_name,
       count(*) AS wrong_rows
  FROM movies m
  LEFT JOIN (SELECT movie_id, sum(rating) AS s, count(*) AS c
               FROM reviews GROUP BY movie_id) r ON r.movie_id = m.movie_id
 WHERE m.rating_sum   <> COALESCE(r.s, 0)
    OR m.rating_count <> COALESCE(r.c, 0)

UNION ALL
SELECT '2. shows.ends_at  vs  starts_at + duration + 15 min',
       count(*)
  FROM shows sh
  JOIN movies m ON m.movie_id = sh.movie_id
 WHERE sh.ends_at <> sh.starts_at + make_interval(mins => m.duration_min + 15)

UNION ALL
SELECT '3. tickets.show_id  vs  bookings.show_id',
       count(*)
  FROM tickets t
  JOIN bookings b ON b.booking_id = t.booking_id
 WHERE t.show_id <> b.show_id

UNION ALL
SELECT '4. tickets.status  vs  bookings.status',
       count(*)
  FROM tickets t
  JOIN bookings b ON b.booking_id = t.booking_id
 WHERE (b.status = 'CANCELLED' AND t.status <> 'CANCELLED')
    OR (b.status = 'CONFIRMED' AND t.status <> 'BOOKED')

UNION ALL
SELECT '5. payments.amount  vs  SUM(tickets.price)',
       count(*)
  FROM payments p
  JOIN (SELECT booking_id, sum(price) AS total
          FROM tickets GROUP BY booking_id) t ON t.booking_id = p.booking_id
 WHERE p.amount <> t.total

UNION ALL
SELECT '6. seats sold twice for the same show',
       count(*)
  FROM (SELECT show_id, seat_id
          FROM tickets
         WHERE status = 'BOOKED'
         GROUP BY show_id, seat_id
        HAVING count(*) > 1) AS dup
) AS checks
ORDER BY check_name;
