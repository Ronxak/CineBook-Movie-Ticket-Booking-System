-- =====================================================================
--  CineBook - File 05: Transaction demo (atomicity)
--
--  Booking tickets changes THREE tables: bookings, tickets, payments.
--  Either all three rows are saved, or none of them.
--
--    Part A - a booking that succeeds  -> COMMIT saves everything
--    Part B - a booking that fails half-way (seat already taken)
--             -> ROLLBACK, the half-made booking disappears
--
--  Run in psql:  psql -d cinebook -f DE/sql/05_transaction_demo.sql
--  Note: Part A really books two seats for Aarav (customer 1).
-- =====================================================================
\set VERBOSITY terse
\pset footer off

\echo ''
\echo '--- Setup: the last scheduled show of "Deep Blue Line" and two free seats ---'
SELECT sh.show_id, sh.base_price
  FROM shows sh
  JOIN movies m ON m.movie_id = sh.movie_id
 WHERE m.title = 'Deep Blue Line'
   AND sh.starts_at > now()
 ORDER BY sh.starts_at DESC
 LIMIT 1 \gset

SELECT min(seat_id) AS seat1, max(seat_id) AS seat2
  FROM (SELECT s.seat_id
          FROM seats s
          JOIN shows sh ON sh.screen_id = s.screen_id
         WHERE sh.show_id = :show_id
           AND NOT EXISTS (SELECT 1 FROM tickets t
                            WHERE t.show_id = sh.show_id
                              AND t.seat_id = s.seat_id
                              AND t.status  = 'BOOKED')
         ORDER BY s.seat_id
         LIMIT 2) AS free \gset

\echo 'show_id =' :show_id ', seats =' :seat1 'and' :seat2


\echo ''
\echo '=== PART A: successful booking ==='
BEGIN;

    -- step 1: the booking (header row)
    INSERT INTO bookings (customer_id, show_id)
    VALUES (1, :show_id)
    RETURNING booking_id \gset

    -- step 2: one ticket per seat; the price comes from the database
    INSERT INTO tickets (booking_id, show_id, seat_id, price)
    SELECT :booking_id, :show_id, s.seat_id, round(:base_price * st.price_multiplier)
      FROM seats s
      JOIN seat_types st ON st.seat_type = s.seat_type
     WHERE s.seat_id IN (:seat1, :seat2);

    -- step 3: the payment = exact sum of the tickets
    INSERT INTO payments (booking_id, amount, method)
    SELECT :booking_id, sum(price), 'UPI'
      FROM tickets
     WHERE booking_id = :booking_id;

COMMIT;

SELECT booking_id, customer_name, title, seats, amount, status
  FROM v_booking_summary
 WHERE booking_id = :booking_id;


\echo ''
\echo '=== PART B: booking that fails half-way ==='
SELECT count(*) AS bookings_before FROM bookings;

BEGIN;

    -- step 1 works: a booking row is created for Priya (customer 2) ...
    INSERT INTO bookings (customer_id, show_id)
    VALUES (2, :show_id)
    RETURNING booking_id AS failed_booking_id \gset

    -- step 2 FAILS: seat1 was sold to Aarav in Part A
    INSERT INTO tickets (booking_id, show_id, seat_id, price)
    VALUES (:failed_booking_id, :show_id, :seat1, 300);

    -- after an error PostgreSQL refuses every further command in this
    -- transaction ("current transaction is aborted") ...
    INSERT INTO payments (booking_id, amount, method)
    VALUES (:failed_booking_id, 300, 'UPI');

-- ... so the only way out is ROLLBACK, which undoes step 1 as well.
ROLLBACK;

SELECT count(*) AS bookings_after FROM bookings;   -- same number as before

\echo 'Does the half-made booking exist? (expect 0)'
SELECT count(*) AS half_made_booking FROM bookings WHERE booking_id = :failed_booking_id;
