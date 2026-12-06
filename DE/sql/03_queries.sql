-- =====================================================================
--  CineBook - File 03: Project queries (16 queries)
--
--  Every query answers a real question from the app or from the cinema
--  manager. The same queries can be run from:
--    * psql / pgAdmin  : psql -d cinebook -f DE/sql/03_queries.sql
--    * the web app     : "SQL Lab" page (http://localhost:8000/sql-lab)
--
--  Queries Q03-Q08 change data. In the SQL Lab they run inside a
--  transaction that is rolled back, so the sample data stays the same.
--  To do the same in psql:   BEGIN;   \i /sql/03_queries.sql   ROLLBACK;
--  Customers are looked up with lower(email) = '...', which matches the
--  case-insensitive unique index uq_customers_email (so it is an index scan).
--  The output of every query is in DE/06_queries.md.
-- =====================================================================


-- =====================================================================
-- Q01. Showtimes: where and when is "Code Red: Mumbai" playing in Mumbai tomorrow?
-- Concepts: SELECT, INNER JOIN of 5 tables, WHERE filter, ORDER BY, scalar subqueries
-- Used by: Movie page -> showtimes list
-- =====================================================================
SELECT c.name                                   AS cinema,
       sc.name                                  AS screen,
       sc.screen_format                         AS format,
       to_char(sh.starts_at, 'DD Mon, HH12:MI AM') AS show_time,
       sh.base_price,
       (SELECT count(*) FROM seats s WHERE s.screen_id = sh.screen_id)
     - (SELECT count(*) FROM tickets t
         WHERE t.show_id = sh.show_id AND t.status = 'BOOKED') AS seats_left
  FROM shows   sh
  JOIN movies  m  ON m.movie_id   = sh.movie_id
  JOIN screens sc ON sc.screen_id = sh.screen_id
  JOIN cinemas c  ON c.cinema_id  = sc.cinema_id
  JOIN cities  ci ON ci.city_id   = c.city_id
 WHERE m.title  = 'Code Red: Mumbai'
   AND ci.name  = 'Mumbai'
   AND sh.starts_at >= CURRENT_DATE + 1
   AND sh.starts_at <  CURRENT_DATE + 2
 ORDER BY sh.starts_at, c.name;


-- =====================================================================
-- Q02. Seat map: for tomorrow's 8 PM show in CineVista Andheri (Screen 1),
--      how many seats are free in each row and what do they cost?
-- Concepts: LEFT JOIN, GROUP BY, COUNT, aggregate FILTER, string_agg, CTE
-- Used by: Seat selection page
-- =====================================================================
WITH the_show AS (
    SELECT show_id, screen_id, base_price, title
      FROM v_show_details
     WHERE cinema_name = 'CineVista Andheri'
       AND screen_name = 'Screen 1'
       AND starts_at   = CURRENT_DATE + 1 + TIME '20:00'
)
SELECT ts.title,
       s.row_label                                        AS row,
       s.seat_type,
       round(ts.base_price * st.price_multiplier)         AS price,
       count(*)                                           AS total_seats,
       count(t.ticket_id)                                 AS booked,
       count(*) - count(t.ticket_id)                      AS free,
       string_agg(s.seat_number::text, ' ' ORDER BY s.seat_number)
           FILTER (WHERE t.ticket_id IS NULL)             AS free_seat_numbers
  FROM the_show ts
  JOIN seats s       ON s.screen_id  = ts.screen_id
  JOIN seat_types st ON st.seat_type = s.seat_type
  LEFT JOIN tickets t ON t.show_id   = ts.show_id
                     AND t.seat_id   = s.seat_id
                     AND t.status    = 'BOOKED'
 GROUP BY ts.title, s.row_label, s.seat_type, ts.base_price, st.price_multiplier
 ORDER BY s.row_label;


-- =====================================================================
-- Q03. INSERT: a new customer signs up. If the email or phone is already
--      registered the row is skipped instead of raising an error, so this
--      script can be run again safely (the app shows the UNIQUE error instead).
-- Concepts: INSERT ... VALUES, scalar subquery for the foreign key, ON CONFLICT DO NOTHING, RETURNING
-- Used by: Sign-up page
-- =====================================================================
INSERT INTO customers (full_name, email, phone, date_of_birth, city_id)
VALUES ('Ritika Sen', 'ritika.sen@example.com', '9876543210', DATE '2001-08-15',
        (SELECT city_id FROM cities WHERE name = 'Kolkata'))
ON CONFLICT DO NOTHING
RETURNING customer_id, full_name, email, phone, city_id, created_at;


-- =====================================================================
-- Q04. INSERT into 3 tables in ONE atomic statement: Aarav books the two
--      best free PREMIUM seats for the last scheduled "Starfall Protocol"
--      show and pays by UPI (booking + 2 tickets + payment).
-- Concepts: data-modifying CTEs (INSERT inside WITH), NOT EXISTS,
--           price computed by the database, all-or-nothing statement
-- Used by: Booking flow (the app does the same steps inside BEGIN ... COMMIT)
-- =====================================================================
WITH the_show AS (
    SELECT sh.show_id, sh.screen_id, sh.base_price
      FROM shows sh
      JOIN movies m ON m.movie_id = sh.movie_id
     WHERE m.title = 'Starfall Protocol'
       AND sh.starts_at > now()
     ORDER BY sh.starts_at DESC
     LIMIT 1
),
free_seats AS (
    SELECT s.seat_id, round(ts.base_price * st.price_multiplier) AS price
      FROM the_show ts
      JOIN seats s       ON s.screen_id  = ts.screen_id
      JOIN seat_types st ON st.seat_type = s.seat_type
     WHERE s.seat_type = 'PREMIUM'
       AND NOT EXISTS (SELECT 1 FROM tickets t
                        WHERE t.show_id = ts.show_id
                          AND t.seat_id = s.seat_id
                          AND t.status  = 'BOOKED')
     ORDER BY s.row_label DESC, s.seat_number
     LIMIT 2
),
new_booking AS (
    INSERT INTO bookings (customer_id, show_id)
    SELECT c.customer_id, ts.show_id
      FROM customers c CROSS JOIN the_show ts
     WHERE lower(c.email) = 'aarav.sharma@example.com'
    RETURNING booking_id, show_id
),
new_tickets AS (
    INSERT INTO tickets (booking_id, show_id, seat_id, price)
    SELECT nb.booking_id, nb.show_id, fs.seat_id, fs.price
      FROM new_booking nb CROSS JOIN free_seats fs
    RETURNING booking_id, price
)
INSERT INTO payments (booking_id, amount, method)
SELECT booking_id, sum(price), 'UPI'
  FROM new_tickets
 GROUP BY booking_id
RETURNING payment_id, booking_id, amount, method, status;


-- =====================================================================
-- Q05. UPDATE: Priya cancels her next booking (more than 24 hours before
--      the show, so she gets a full refund). Her seats become free again
--      because trigger trg_bookings_cancel_tickets cancels the tickets.
-- Concepts: UPDATE ... FROM, data-modifying CTE, trigger side effect, RETURNING
-- Used by: My bookings -> Cancel
-- =====================================================================
WITH target AS (
    SELECT b.booking_id
      FROM bookings b
      JOIN shows sh    ON sh.show_id     = b.show_id
      JOIN customers c ON c.customer_id  = b.customer_id
     WHERE lower(c.email) = 'priya.nair@example.com'
       AND b.status  = 'CONFIRMED'
       AND sh.starts_at > now() + interval '24 hours'
     ORDER BY sh.starts_at
     LIMIT 1
),
cancelled AS (
    UPDATE bookings b
       SET status = 'CANCELLED', cancelled_at = now()
      FROM target
     WHERE b.booking_id = target.booking_id
    RETURNING b.booking_id
)
UPDATE payments p
   SET status = 'REFUNDED', refund_amount = p.amount, refunded_at = now()
  FROM cancelled
 WHERE p.booking_id = cancelled.booking_id
RETURNING p.booking_id, p.amount, p.refund_amount, p.status;


-- =====================================================================
-- Q06. UPDATE: weekend evening demand is high, so raise the base price of
--      upcoming Saturday/Sunday shows (4 PM onwards) of "Code Red: Mumbai"
--      by 10 %. Tickets already sold keep their old price (tickets.price).
-- Concepts: UPDATE ... FROM (join in an update), date functions, RETURNING
-- Used by: Admin -> pricing
-- =====================================================================
UPDATE shows sh
   SET base_price = round(sh.base_price * 1.10)
  FROM movies m
 WHERE m.movie_id = sh.movie_id
   AND m.title    = 'Code Red: Mumbai'
   AND sh.starts_at > now()
   AND extract(isodow FROM sh.starts_at) IN (6, 7)
   AND extract(hour   FROM sh.starts_at) >= 16
RETURNING sh.show_id, to_char(sh.starts_at, 'Dy DD Mon HH24:MI') AS show_time,
          sh.base_price AS new_base_price;


-- =====================================================================
-- Q07. UPSERT: Aarav rates "Starfall Protocol" 5 stars. If he already
--      reviewed it, his old review is replaced instead of failing.
--      Trigger trg_reviews_rating_stats updates the movie's rating.
-- Concepts: INSERT ... ON CONFLICT DO UPDATE (upsert), EXCLUDED, composite key
-- Used by: Movie page -> "Rate this movie"
-- =====================================================================
INSERT INTO reviews (customer_id, movie_id, rating, comment)
SELECT c.customer_id, m.movie_id, 5, 'Loved the climax, watching it again this weekend!'
  FROM customers c, movies m
 WHERE lower(c.email) = 'aarav.sharma@example.com'
   AND m.title = 'Starfall Protocol'
ON CONFLICT (customer_id, movie_id)
DO UPDATE SET rating     = EXCLUDED.rating,
              comment    = EXCLUDED.comment,
              created_at = now()
RETURNING customer_id, movie_id, rating, comment;


-- =====================================================================
-- Q08. DELETE: remove upcoming shows that have not sold a single ticket,
--      so the slot can be given to another movie. Shows WITH bookings are
--      protected anyway by the foreign key fk_bookings_show (ON DELETE RESTRICT).
-- Concepts: DELETE ... USING, NOT EXISTS (correlated subquery), RETURNING
-- Used by: Admin -> schedule clean-up
-- =====================================================================
DELETE FROM shows sh
 USING movies m
 WHERE m.movie_id = sh.movie_id
   AND sh.starts_at > now()
   AND NOT EXISTS (SELECT 1 FROM bookings b WHERE b.show_id = sh.show_id)
RETURNING sh.show_id, m.title, to_char(sh.starts_at, 'DD Mon HH24:MI') AS show_time;


-- =====================================================================
-- Q09. Box office: tickets sold and revenue per movie (cancelled tickets
--      excluded), best seller first.
-- Concepts: aggregate functions (COUNT, SUM, AVG), GROUP BY, ORDER BY
-- Used by: Admin dashboard -> "Revenue by movie"
-- =====================================================================
SELECT m.title,
       m.language,
       count(DISTINCT sh.show_id)   AS shows,
       count(t.ticket_id)           AS tickets_sold,
       sum(t.price)                 AS revenue,
       round(avg(t.price), 2)       AS avg_ticket_price
  FROM movies m
  JOIN shows   sh ON sh.movie_id = m.movie_id
  JOIN tickets t  ON t.show_id   = sh.show_id
 WHERE t.status = 'BOOKED'
 GROUP BY m.movie_id, m.title, m.language
 ORDER BY revenue DESC;


-- =====================================================================
-- Q10. Loyal customers: who spent more than Rs 12,000 on confirmed
--      bookings in the last 30 days? (for a loyalty reward)
-- Concepts: GROUP BY with HAVING, COUNT(DISTINCT), LEFT JOIN, LIMIT
-- Used by: Admin dashboard -> "Top customers"
-- =====================================================================
SELECT c.customer_id,
       c.full_name,
       ci.name                        AS city,
       count(DISTINCT b.booking_id)   AS bookings,
       count(t.ticket_id)             AS tickets,
       sum(t.price)                   AS total_spent
  FROM customers c
  JOIN bookings b ON b.customer_id = c.customer_id
  JOIN tickets  t ON t.booking_id  = b.booking_id
  LEFT JOIN cities ci ON ci.city_id = c.city_id
 WHERE b.status    = 'CONFIRMED'
   AND b.booked_at >= now() - interval '30 days'
 GROUP BY c.customer_id, c.full_name, ci.name
HAVING sum(t.price) > 12000
 ORDER BY total_spent DESC
 LIMIT 10;


-- =====================================================================
-- Q11. Movies rated above the overall average rating.
-- Concepts: scalar subquery in WHERE, denormalised rating columns
-- Used by: Home page -> "Critics' picks" style shelf
-- =====================================================================
SELECT title, language, avg_rating, rating_count
  FROM movies
 WHERE rating_count > 0
   AND avg_rating > (SELECT avg(avg_rating) FROM movies WHERE rating_count > 0)
 ORDER BY avg_rating DESC, rating_count DESC;


-- =====================================================================
-- Q12. Top 2 movies by revenue in each city.
-- Concepts: CTE, window function RANK() OVER (PARTITION BY ... ORDER BY ...)
-- Used by: Admin dashboard -> city report
-- =====================================================================
WITH city_movie AS (
    SELECT ci.name           AS city,
           m.title,
           count(t.ticket_id) AS tickets,
           sum(t.price)       AS revenue
      FROM tickets t
      JOIN shows   sh ON sh.show_id   = t.show_id
      JOIN movies  m  ON m.movie_id   = sh.movie_id
      JOIN screens sc ON sc.screen_id = sh.screen_id
      JOIN cinemas c  ON c.cinema_id  = sc.cinema_id
      JOIN cities  ci ON ci.city_id   = c.city_id
     WHERE t.status = 'BOOKED'
     GROUP BY ci.name, m.title
)
SELECT city, rank_in_city, title, tickets, revenue
  FROM (SELECT cm.*,
               RANK() OVER (PARTITION BY city ORDER BY revenue DESC) AS rank_in_city
          FROM city_movie cm) AS ranked
 WHERE rank_in_city <= 2
 ORDER BY city, rank_in_city;


-- =====================================================================
-- Q13. Daily sales for the last 7 complete days, with a running total and
--      the change compared with the previous day.
-- Concepts: CTE, date functions, window functions SUM() OVER and LAG()
-- Used by: Admin dashboard -> sales trend
-- =====================================================================
WITH daily AS (
    SELECT b.booked_at::date   AS day,
           count(t.ticket_id)  AS tickets_sold,
           sum(t.price)        AS revenue
      FROM bookings b
      JOIN tickets  t ON t.booking_id = b.booking_id
     WHERE b.status = 'CONFIRMED'
       AND b.booked_at >= CURRENT_DATE - 7
       AND b.booked_at <  CURRENT_DATE              -- today is not over yet
     GROUP BY b.booked_at::date
)
SELECT day,
       to_char(day, 'Dy')                         AS weekday,
       tickets_sold,
       revenue,
       sum(revenue) OVER (ORDER BY day)           AS running_total,
       round(100.0 * (revenue - lag(revenue) OVER (ORDER BY day))
                   / lag(revenue) OVER (ORDER BY day), 1) AS change_pct
  FROM daily
 ORDER BY day;


-- =====================================================================
-- Q14. Expansion planning: cinemas, screens and registered customers per
--      city, including cities that have NO cinema yet.
-- Concepts: LEFT JOIN (keeps cities without cinemas), COUNT(DISTINCT),
--           correlated subquery in SELECT
-- Used by: Admin -> business report
-- =====================================================================
SELECT ci.name                       AS city,
       ci.state,
       count(DISTINCT c.cinema_id)   AS cinemas,
       count(sc.screen_id)           AS screens,
       (SELECT count(*) FROM customers cu
         WHERE cu.city_id = ci.city_id) AS registered_customers
  FROM cities ci
  LEFT JOIN cinemas c  ON c.city_id   = ci.city_id
  LEFT JOIN screens sc ON sc.cinema_id = c.cinema_id
 GROUP BY ci.city_id, ci.name, ci.state
 ORDER BY cinemas, registered_customers DESC;


-- =====================================================================
-- Q15. When are cinemas fullest? Average occupancy of past shows per
--      time slot, weekdays vs weekends (used to justify the price rise in Q06).
-- Concepts: query on a VIEW, aggregate FILTER clause, date functions, GROUP BY
-- Used by: Admin -> pricing decisions
-- =====================================================================
SELECT to_char(starts_at, 'HH24:MI')                       AS show_slot,
       count(*)                                            AS shows,
       round(avg(occupancy_pct) FILTER (
             WHERE extract(isodow FROM starts_at) <= 5), 1) AS weekday_occupancy_pct,
       round(avg(occupancy_pct) FILTER (
             WHERE extract(isodow FROM starts_at) >= 6), 1) AS weekend_occupancy_pct
  FROM v_show_occupancy
 WHERE starts_at < now()
 GROUP BY show_slot
 ORDER BY show_slot;


-- =====================================================================
-- Q16. Movies Aarav has watched but not reviewed yet (the app shows a
--      "Rate it" button for these).
-- Concepts: EXISTS and NOT EXISTS (correlated subqueries), CTE
-- Used by: My bookings -> "Rate the movies you watched"
-- =====================================================================
WITH me AS (
    SELECT customer_id FROM customers WHERE lower(email) = 'aarav.sharma@example.com'
)
SELECT m.movie_id, m.title, m.language
  FROM movies m, me
 WHERE EXISTS (SELECT 1
                 FROM bookings b
                 JOIN shows s ON s.show_id = b.show_id
                WHERE b.customer_id = me.customer_id
                  AND b.status      = 'CONFIRMED'
                  AND s.movie_id    = m.movie_id
                  AND s.ends_at     < now())
   AND NOT EXISTS (SELECT 1
                     FROM reviews r
                    WHERE r.customer_id = me.customer_id
                      AND r.movie_id    = m.movie_id)
 ORDER BY m.title;
