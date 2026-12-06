-- =====================================================================
--  CineBook - File 06: Concurrency demo (two users at the same moment)
--
--  This demo needs TWO psql windows open at the same time:
--      Terminal A:  ./scripts/psql.sh        (or psql -d cinebook)
--      Terminal B:  ./scripts/psql.sh
--  Copy the steps one by one, in the order of the step numbers.
--
--  Isolation level: PostgreSQL default, READ COMMITTED.
--  An automatic version (20 users clicking the same seat at once) is in
--  scripts/concurrency_test.py.
-- =====================================================================


-- ---------------------------------------------------------------------
-- DEMO 1 - Two customers try to book the SAME seat at the same time
-- ---------------------------------------------------------------------

-- STEP 0 (run in BOTH terminals): pick the same show and the same free seat.
SELECT sh.show_id
  FROM shows sh JOIN movies m ON m.movie_id = sh.movie_id
 WHERE m.title = 'Rocket Raja' AND sh.starts_at > now()
 ORDER BY sh.starts_at DESC LIMIT 1 \gset
SELECT min(s.seat_id) AS seat_id
  FROM seats s JOIN shows sh ON sh.screen_id = s.screen_id
 WHERE sh.show_id = :show_id
   AND NOT EXISTS (SELECT 1 FROM tickets t WHERE t.show_id = sh.show_id
                      AND t.seat_id = s.seat_id AND t.status = 'BOOKED') \gset
\echo show :show_id seat :seat_id

-- STEP 1 (Terminal A): start booking, but do not commit yet
BEGIN;
INSERT INTO bookings (customer_id, show_id) VALUES (1, :show_id) RETURNING booking_id \gset
INSERT INTO tickets (booking_id, show_id, seat_id, price) VALUES (:booking_id, :show_id, :seat_id, 300);
--   -> INSERT 0 1   (A now holds the seat, but nobody else can see it yet)

-- STEP 2 (Terminal B): the second customer tries the same seat
BEGIN;
INSERT INTO bookings (customer_id, show_id) VALUES (2, :show_id) RETURNING booking_id \gset
INSERT INTO tickets (booking_id, show_id, seat_id, price) VALUES (:booking_id, :show_id, :seat_id, 300);
--   -> B FREEZES here. The unique index uq_tickets_seat_per_show already
--      has an uncommitted entry for this seat from A, so B must wait to
--      see whether A commits or rolls back.

-- STEP 3 (Terminal A): finish A's booking
INSERT INTO payments (booking_id, amount, method) VALUES (:booking_id, 300, 'UPI');
COMMIT;

-- STEP 4 (Terminal B): B wakes up immediately with
--   ERROR:  duplicate key value violates unique constraint "uq_tickets_seat_per_show"
--   DETAIL: Key (show_id, seat_id)=(...) already exists.
ROLLBACK;
--   B's booking row is gone too, so there is no half-made booking.
--   (If A had done ROLLBACK in step 3 instead, B would have got the seat.)

-- STEP 5 (either terminal): exactly one ticket exists for that seat
SELECT t.ticket_id, t.booking_id, b.customer_id, t.status
  FROM tickets t JOIN bookings b ON b.booking_id = t.booking_id
 WHERE t.show_id = :show_id AND t.seat_id = :seat_id;


-- ---------------------------------------------------------------------
-- DEMO 2 - The same booking is cancelled twice at the same moment
--          (double click / two browser tabs). Without a lock the
--          customer could be refunded twice.
--          The app locks the booking row with SELECT ... FOR UPDATE.
-- ---------------------------------------------------------------------

-- STEP 0 (run in BOTH terminals): the booking created in Demo 1
SELECT max(booking_id) AS booking_id FROM bookings WHERE customer_id = 1 \gset

-- STEP 1 (Terminal A)
BEGIN;
SELECT booking_id, status FROM bookings WHERE booking_id = :booking_id FOR UPDATE;
--   -> status = CONFIRMED, and A now holds the row lock

-- STEP 2 (Terminal B)
BEGIN;
SELECT booking_id, status FROM bookings WHERE booking_id = :booking_id FOR UPDATE;
--   -> B FREEZES (waits for A's lock)

-- STEP 3 (Terminal A): cancel + refund, then commit
UPDATE bookings SET status = 'CANCELLED', cancelled_at = now() WHERE booking_id = :booking_id;
UPDATE payments SET status = 'REFUNDED', refund_amount = amount, refunded_at = now()
 WHERE booking_id = :booking_id;
COMMIT;

-- STEP 4 (Terminal B): B wakes up and its SELECT now shows status = CANCELLED
--   (READ COMMITTED re-reads the latest committed row after the wait),
--   so the app stops with "This booking is already cancelled" - no second refund.
ROLLBACK;
