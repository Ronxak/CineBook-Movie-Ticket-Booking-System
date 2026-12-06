-- =====================================================================
--  CineBook - File 07: Indexing and performance demo
--
--  Run in psql:  psql -d cinebook -f DE/sql/07_indexing_demo.sql
--  Read the plans: "Seq Scan" = reads the whole table,
--                  "Index Scan" / "Bitmap Index Scan" = jumps to the rows.
--  Nothing is changed permanently (Part 1 is rolled back, Part 3 drops
--  its test table).
-- =====================================================================
\pset footer off
SET client_min_messages = warning;

\echo ''
\echo '=== PART 1: "My bookings" page on the real bookings table ==='
\echo '--- with the index idx_bookings_customer (customer_id, booked_at DESC) ---'
EXPLAIN (ANALYZE, COSTS OFF)
SELECT booking_id, show_id, status, booked_at
  FROM bookings
 WHERE customer_id = 1
 ORDER BY booked_at DESC;

\echo '--- same query WITHOUT the index ---'
\echo '    (DROP INDEX inside a transaction, then ROLLBACK brings it back -'
\echo '     in PostgreSQL even DDL is transactional)'
BEGIN;
DROP INDEX idx_bookings_customer;
EXPLAIN (ANALYZE, COSTS OFF)
SELECT booking_id, show_id, status, booked_at
  FROM bookings
 WHERE customer_id = 1
 ORDER BY booked_at DESC;
ROLLBACK;


\echo ''
\echo '=== PART 2: the seat map uses the partial unique index ==='
\echo '    uq_tickets_seat_per_show both blocks double booking AND finds'
\echo '    the sold seats of one show quickly.'
EXPLAIN (ANALYZE, COSTS OFF)
SELECT seat_id
  FROM tickets
 WHERE show_id = (SELECT max(show_id) FROM shows)
   AND status  = 'BOOKED';


\echo ''
\echo '=== PART 3: what happens when the data grows (2 million bookings) ==='
DROP TABLE IF EXISTS perf_bookings;
CREATE TABLE perf_bookings AS
SELECT g                                         AS booking_id,
       1 + (random() * 199999)::int              AS customer_id,   -- 200,000 customers
       1 + (random() * 49999)::int               AS show_id,       -- 50,000 shows
       now() - random() * interval '365 days'    AS booked_at
  FROM generate_series(1, 2000000) AS g;
ANALYZE perf_bookings;

\echo '--- BEFORE: no index -> PostgreSQL scans all 2,000,000 rows ---'
EXPLAIN (ANALYZE, COSTS OFF)
SELECT * FROM perf_bookings WHERE customer_id = 4242 ORDER BY booked_at DESC;

CREATE INDEX idx_perf_bookings_customer ON perf_bookings (customer_id, booked_at DESC);

\echo '--- AFTER: with a B-tree index on (customer_id, booked_at DESC) ---'
EXPLAIN (ANALYZE, COSTS OFF)
SELECT * FROM perf_bookings WHERE customer_id = 4242 ORDER BY booked_at DESC;

\echo '--- size of the table vs. size of the index ---'
SELECT pg_size_pretty(pg_relation_size('perf_bookings'))              AS table_size,
       pg_size_pretty(pg_relation_size('idx_perf_bookings_customer')) AS index_size;

DROP TABLE perf_bookings;


\echo ''
\echo '=== All indexes of the CineBook schema ==='
SELECT tablename, indexname, indexdef
  FROM pg_indexes
 WHERE schemaname = 'public'
 ORDER BY tablename, indexname;
