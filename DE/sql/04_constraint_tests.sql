-- =====================================================================
--  CineBook - File 04: Constraint tests
--
--  Every statement below tries to put WRONG data into the database.
--  Each one must be REJECTED with an error. Nothing is saved.
--
--  Run in psql (the \echo lines are psql commands):
--      psql -d cinebook -f DE/sql/04_constraint_tests.sql
--  (Do not use -v ON_ERROR_STOP=1 here - the errors are the point.)
-- =====================================================================
\set VERBOSITY terse
\pset footer off

\echo ''
\echo '=== 1. NOT NULL: a customer without a name ==='
INSERT INTO customers (full_name, email, phone, date_of_birth)
VALUES (NULL, 'no.name@example.com', '9000000001', DATE '2000-01-01');

\echo ''
\echo '=== 2. UNIQUE (case-insensitive): email already used, only the case differs ==='
INSERT INTO customers (full_name, email, phone, date_of_birth)
VALUES ('Aarav Duplicate', 'AARAV.SHARMA@example.com', '9000000002', DATE '2000-01-01');

\echo ''
\echo '=== 3. UNIQUE: phone number already registered ==='
INSERT INTO customers (full_name, email, phone, date_of_birth)
SELECT 'Phone Copy', 'phone.copy@example.com', phone, DATE '2000-01-01'
  FROM customers WHERE lower(email) = 'aarav.sharma@example.com';

\echo ''
\echo '=== 4. CHECK: phone must be a 10-digit Indian mobile number ==='
INSERT INTO customers (full_name, email, phone, date_of_birth)
VALUES ('Bad Phone', 'bad.phone@example.com', '12345', DATE '2000-01-01');

\echo ''
\echo '=== 5. CHECK: email must look like an email ==='
INSERT INTO customers (full_name, email, phone, date_of_birth)
VALUES ('Bad Email', 'not-an-email', '9000000003', DATE '2000-01-01');

\echo ''
\echo '=== 6. CHECK: rating must be between 1 and 5 ==='
INSERT INTO reviews (customer_id, movie_id, rating)
SELECT c.customer_id, m.movie_id, 6
  FROM customers c, movies m
 WHERE lower(c.email) = 'aarav.sharma@example.com' AND m.title = 'Little Tiger';

\echo ''
\echo '=== 7. PRIMARY KEY: second review by the same customer for the same movie ==='
INSERT INTO reviews (customer_id, movie_id, rating)
SELECT customer_id, movie_id, 3 FROM reviews LIMIT 1;

\echo ''
\echo '=== 8. FOREIGN KEY: booking for a customer that does not exist ==='
INSERT INTO bookings (customer_id, show_id)
SELECT 999999, max(show_id) FROM shows;

\echo ''
\echo '=== 9. FOREIGN KEY with ON DELETE RESTRICT: delete a movie that has shows ==='
DELETE FROM movies WHERE title = 'Code Red: Mumbai';

\echo ''
\echo '=== 10. DOUBLE BOOKING: a second booking tries to take a seat that is already sold ==='
INSERT INTO tickets (booking_id, show_id, seat_id, price)
SELECT other.booking_id, t.show_id, t.seat_id, 250
  FROM tickets t
  JOIN bookings other ON other.show_id = t.show_id AND other.booking_id <> t.booking_id
 WHERE t.status = 'BOOKED'
 LIMIT 1;

\echo ''
\echo '=== 11. COMPOSITE FOREIGN KEY: ticket says show X but its booking is for show Y ==='
INSERT INTO tickets (booking_id, show_id, seat_id, price)
SELECT b.booking_id, b.show_id + 1, t.seat_id, 250
  FROM bookings b
  JOIN tickets t ON t.booking_id = b.booking_id
 LIMIT 1;

\echo ''
\echo '=== 12. TRIGGER: the seat belongs to a different screen than the show ==='
INSERT INTO tickets (booking_id, show_id, seat_id, price)
SELECT b.booking_id, b.show_id, s.seat_id, 250
  FROM bookings b
  JOIN shows sh ON sh.show_id = b.show_id
  JOIN seats s  ON s.screen_id <> sh.screen_id
 WHERE sh.starts_at > now()
 LIMIT 1;

\echo ''
\echo '=== 13. EXCLUDE: two shows on the same screen at overlapping times ==='
INSERT INTO shows (movie_id, screen_id, starts_at, base_price)
SELECT movie_id, screen_id, starts_at + interval '30 minutes', 250
  FROM shows
 WHERE starts_at > now()
 ORDER BY starts_at
 LIMIT 1;

\echo ''
\echo '=== 14. TRIGGER: a show before the movie''s release date ==='
INSERT INTO shows (movie_id, screen_id, starts_at, base_price)
SELECT m.movie_id, 1, CURRENT_DATE + 1 + TIME '23:30', 250
  FROM movies m
 WHERE m.title = 'Galaxy Cricket League';

\echo ''
\echo '=== 15. TRIGGER: booking a show that has already started ==='
INSERT INTO bookings (customer_id, show_id)
SELECT 1, show_id FROM shows WHERE starts_at < now() ORDER BY starts_at LIMIT 1;

\echo ''
\echo '=== 16. UNIQUE (1:1): a second payment for the same booking ==='
INSERT INTO payments (booking_id, amount, method)
SELECT booking_id, amount, 'CARD' FROM payments LIMIT 1;

\echo ''
\echo '=== 17. CHECK across columns: REFUNDED payment without refund amount/time ==='
UPDATE payments SET status = 'REFUNDED'
 WHERE payment_id = (SELECT min(payment_id) FROM payments WHERE status = 'SUCCESS');

\echo ''
\echo '=== 18. CHECK: refund larger than the amount paid ==='
UPDATE payments
   SET status = 'REFUNDED', refund_amount = amount + 1, refunded_at = now()
 WHERE payment_id = (SELECT min(payment_id) FROM payments WHERE status = 'SUCCESS');

\echo ''
\echo '=== 19. TRIGGER: re-opening a cancelled booking ==='
UPDATE bookings SET status = 'CONFIRMED', cancelled_at = NULL
 WHERE booking_id = (SELECT min(booking_id) FROM bookings WHERE status = 'CANCELLED');

\echo ''
\echo '=== 20. CHECK: movie duration must be 30-240 minutes ==='
INSERT INTO movies (title, language, duration_min, certificate, release_date)
VALUES ('Endless Film', 'English', 600, 'U', CURRENT_DATE);

\echo ''
\echo 'All 20 statements above should have failed. Proof that nothing was saved:'
SELECT count(*) AS customers_named_like_tests
  FROM customers
 WHERE email IN ('no.name@example.com', 'phone.copy@example.com',
                 'bad.phone@example.com', 'not-an-email');
