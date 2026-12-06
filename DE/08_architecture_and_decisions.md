# 8. Architecture, data integrity and performance decisions

## 8.1 Summary of the main decisions

| Decision | Why |
|---|---|
| PostgreSQL (relational, ACID) | connected, structured data; money; "one seat = one person" needs transactions and constraints (see [01](01_database_selection.md)) |
| Schema in 3NF / BCNF | no update / insert / delete anomalies (see [03](03_normalization.md)) |
| 4 deliberate copies, each guarded by a trigger or foreign key | speed (ratings) or a database-level guarantee (no overlapping shows, no double booking) |
| Rules about **data truth** live in the database (constraints, triggers) | they then hold for every client – the web app, psql, pgAdmin, a future mobile app |
| Rules about **business policy** live in Python | they change often (refund %, seat limit) and need friendly messages |
| Plain SQL with psycopg + connection pool, no ORM | the SQL is visible, explainable and fast |
| Surrogate identity keys + UNIQUE natural keys | stable small keys for joins, but duplicates are still impossible |
| Every constraint is named (`chk_`, `uq_`, `fk_` …) | error messages tell exactly which rule failed; the app maps names to friendly messages |

## 8.2 Constraints – what the database enforces

| Kind | Examples in CineBook | Count |
|---|---|---|
| `PRIMARY KEY` | every table; composite in `movie_genres`, `reviews` | 14 |
| `FOREIGN KEY` | 16 foreign keys, including the **composite** `tickets (booking_id, show_id) → bookings (booking_id, show_id)` | 16 |
| `NOT NULL` | every column that must always have a value (64 columns) | 64 |
| `UNIQUE` | `(screen_id, row_label, seat_number)`, `customers.phone`, `payments.booking_id` (makes 1:1), `(title, language)` … | 9 |
| `UNIQUE INDEX` on an expression | `lower(email)` – email unique ignoring case | 1 |
| Partial `UNIQUE INDEX` | `tickets (show_id, seat_id) WHERE status = 'BOOKED'` – **no double booking** | 1 |
| `CHECK` | rating 1–5; price ranges; duration 30–240; phone `^[6-9][0-9]{9}$`; email pattern; status lists; refund ≤ amount; `(status = 'CANCELLED') = (cancelled_at IS NOT NULL)` … | 25 |
| `EXCLUDE` | `no_overlapping_shows`: same screen **and** overlapping time range → refused | 1 |
| Triggers | end-time calculation, booking window, seat-in-screen, cancel → tickets, rating totals | 6 |
| `GENERATED` column | `movies.avg_rating` computed from `rating_sum / rating_count` | 1 |

**FK actions were chosen per relationship:**

* `ON DELETE RESTRICT` where history matters – a movie with shows, a show with bookings, a customer with bookings, a booking with a payment cannot be deleted.
* `ON DELETE CASCADE` for pure "part-of" rows – a movie's genre links, a screen's seats (only possible while no show was ever scheduled there), a booking's tickets.
* `ON DELETE SET NULL` for an optional link – if a city were removed, customers just lose their *home city*.

Every one of these is demonstrated failing in [`sql/04_constraint_tests.sql`](sql/04_constraint_tests.sql) (20 wrong statements, 20 errors, nothing saved).

## 8.3 Database rules vs. application rules

| Rule | Where | Why there |
|---|---|---|
| A seat is sold at most once per show | **DB** – partial unique index | must hold even when two requests arrive at the same millisecond |
| Shows on one screen never overlap | **DB** – EXCLUDE constraint | same reason; also protects direct SQL by an admin |
| Seat must be in the show's screen; booking only before the show starts; show not before release | **DB** – triggers | rules across tables, which CHECK cannot express |
| Valid email / phone, unique email / phone, rating 1–5, prices in range | **DB** – CHECK / UNIQUE | data truth; every client gets it for free |
| Payment = sum of ticket prices | **DB** computes it (`INSERT … SELECT sum(price)`) in the same transaction | the browser can never send a fake price |
| At most 10 seats per booking | **App** (`MAX_SEATS_PER_BOOKING`) | business policy, may change |
| *A*-certified movies only for 18+ | **App** | policy; needs a clear message |
| Refund: 100 % ≥ 24 h before, 50 % ≥ 2 h, none after | **App** (`cancel_booking`) | policy that marketing may change |
| Review only after watching | **App** (`has_watched`) | policy |
| Date of birth must be in the past | **App** (`create_customer`) | a `CHECK` must give the same answer for a row forever, so it cannot use "today"; the DB only checks `date_of_birth > 1900-01-01` |
| Required fields, trimming spaces, lower-casing email | **App** | input tidying before the DB checks |

## 8.4 Duplicate, missing and invalid data

* **Duplicates:** primary keys, `UNIQUE` constraints and unique indexes (email ignoring case, phone, seat position, seat per show, one payment per booking, one review per customer and movie). Where a "duplicate" is a legitimate update, we use an **upsert** (`ON CONFLICT … DO UPDATE`) instead of failing.
* **Missing:** `NOT NULL` on every mandatory column; the app also checks required form fields so the user gets a clear message. Optional data is deliberately nullable (`customers.city_id`, `reviews.comment`, refund fields until a refund happens – and a `CHECK` makes sure the refund fields are filled *together*).
* **Invalid:** `CHECK` constraints (formats, ranges, allowed values), foreign keys (no orphan rows), triggers (cross-table rules), correct data types (`date`, `timestamptz`, `numeric(7,2)` for money – never `float`) and length limits (`varchar(100)` …). Type errors from PostgreSQL (class 22: value too long, not a number, impossible date) are also turned into clear messages by `data_error()` in `app/db.py`.

## 8.5 Transactions (atomicity)

| Operation | Rows changed together | Code |
|---|---|---|
| Book seats | 1 booking + N tickets + 1 payment | `bookings.book_seats()` |
| Cancel booking | booking + its tickets (trigger) + payment | `bookings.cancel_booking()` |
| Save a movie | movie + its genre links | `admin.save_movie()` |
| Write a review | review + the movie's rating totals (trigger, same transaction) | `accounts.save_review()` |

**If something fails halfway**, PostgreSQL marks the transaction as failed and refuses every further command until `ROLLBACK`; the rollback undoes every row the transaction wrote. Our `transaction()` helper sends `ROLLBACK` automatically when any exception is raised (a database error *or* one of our own Python checks). Proof: [`sql/05_transaction_demo.sql`](sql/05_transaction_demo.sql), Part B:

```text
 bookings_before
-----------------
           20491
BEGIN
INSERT 0 1                                       <- booking row created
ERROR:  duplicate key value violates unique constraint "uq_tickets_seat_per_show"
ERROR:  current transaction is aborted, commands ignored until end of transaction block
ROLLBACK
 bookings_after
----------------
           20491                                 <- the booking row is gone again
```

(One harmless side effect: identity numbers used by a rolled-back insert are not reused, so ids can have gaps.)

## 8.6 Concurrency – two users at the same time

PostgreSQL uses **MVCC**: readers never block writers and writers never block readers. We use the default isolation level, **READ COMMITTED** (each statement sees data committed before it started). Instead of a stricter isolation level we protect each risky situation explicitly:

| Situation | What protects it | What the second user experiences |
|---|---|---|
| Two people book **the same seat** of the same show | the unique index `uq_tickets_seat_per_show`. The second `INSERT` finds the first one's *uncommitted* index entry and **waits**. If the first commits, the second gets a unique-violation error → ROLLBACK → "seat was just booked". If the first rolls back, the second succeeds. | a friendly error after a few milliseconds |
| The same booking is **cancelled twice** at once (double click) | `SELECT … FOR UPDATE` on the booking row in `cancel_booking()`. The second transaction waits, then re-reads the row, sees `CANCELLED` and stops. | "This booking is already cancelled" – no double refund |
| Admin reschedules / deletes a show while someone is booking it | `SELECT … FOR SHARE` on the show row in `book_seats()`; the admin's UPDATE/DELETE waits until the booking commits (and then the FK forbids deleting a show with bookings) | the admin waits a moment |
| Two admins schedule overlapping shows at the same time | the `EXCLUDE` constraint locks the conflicting index entry the same way a unique index does | the second one is refused |
| Two reviews of the same movie at the same time | the trigger uses `rating_sum = rating_sum + NEW.rating`; the second UPDATE waits for the row lock and then adds to the **new** value | both reviews count – no lost update |

**Why not SERIALIZABLE?** It would also be correct, but conflicting transactions are aborted and must be retried by the application. Our invariants are protected by constraints and row locks, which is simpler and keeps bookings for *different* seats fully parallel.

**Proof (automatic):** `scripts/concurrency_test.py` (run it with `docker compose exec web python scripts/concurrency_test.py`) starts 10 threads that try to book the same seat at the same moment, using the app's own `book_seats()`:

```text
Show #1120, seat A1: 10 customers try to book it at the same moment...

customer    1: REFUSED  Sorry! One of the seats you picked was just booked by someone else. ...  [duplicate key value violates unique constraint "uq_tickets_seat_per_show"]
...
customer   10: SUCCESS  booking #20448

Successful bookings : 1
Tickets for the seat: 1
New booking rows    : 1 (refused attempts left nothing behind)
RESULT: PASS - no double booking
```

**Proof (by hand, two psql windows):** [`sql/06_concurrency_demo.sql`](sql/06_concurrency_demo.sql) – Terminal B visibly freezes until Terminal A commits, then gets the error.

## 8.7 Indexing

PostgreSQL automatically indexes primary keys and UNIQUE constraints. We added indexes for the columns used to **join and filter** most often (PostgreSQL does *not* index foreign keys automatically):

| Index | Used by |
|---|---|
| `idx_shows_movie_start (movie_id, starts_at)` | showtimes of a movie on a date (Q01, movie page) |
| `idx_shows_start (starts_at)` | "today / next 24 h" dashboard lists |
| `no_overlapping_shows` (GiST, screen + time range) | the overlap check itself |
| `uq_tickets_seat_per_show (show_id, seat_id) WHERE status='BOOKED'` | double-booking guard **and** the seat-map lookup of sold seats (Index Only Scan) |
| `idx_tickets_booking (booking_id)` | booking → its tickets (receipts, payment sum) |
| `idx_tickets_seat (seat_id)` | FK check when seats change |
| `idx_bookings_customer (customer_id, booked_at DESC)` | *My bookings* (already in the right order) |
| `idx_bookings_show (show_id)` | occupancy reports, FK check when deleting a show |
| `idx_reviews_movie (movie_id, created_at DESC)` | latest reviews of a movie |
| `idx_movie_genres_genre (genre_id)` | genre filter on the home page |
| `idx_cinemas_city`, `idx_customers_city` | city filters and FK checks |
| `uq_customers_email (lower(email))` | sign-in by email (expression index) |

**Measured with `EXPLAIN ANALYZE`** ([`sql/07_indexing_demo.sql`](sql/07_indexing_demo.sql); timings vary a little per run):

| Query | Without index | With index |
|---|---|---|
| *My bookings* on the real `bookings` table (~20,500 rows) | Seq Scan, reads all rows – **0.56 ms** | Bitmap Index Scan on `idx_bookings_customer` – **0.08 ms** |
| Same query on a 2,000,000-row copy | Parallel Seq Scan – **≈ 21 ms** | Bitmap Index Scan – **≈ 1.4 ms** (≈ 15× faster; the gap keeps growing with the data) |
| Sold seats of one show | – | Index **Only** Scan on `uq_tickets_seat_per_show` – **0.06 ms** |

The demo drops the index **inside a transaction** and rolls back afterwards – in PostgreSQL even DDL is transactional, so nothing is lost.

**Cost of indexes:** each index uses disk (the 2-million-row test table is 100 MB, its index 60 MB) and makes every INSERT a bit slower, so we only index columns that real queries filter or join on.

## 8.8 How the design copes with more data and more users

* **More users:** a connection pool (10 connections) instead of one connection per request; short transactions (a booking holds its locks for a few milliseconds); row-level locks only on the rows involved, so bookings for different seats or shows never wait for each other.
* **More data:** indexed lookups stay fast as tables grow (B-tree depth grows very slowly); list pages use `LIMIT`; reports read the compact `v_show_occupancy` view.
* **Next steps if CineBook became really large:**
  * **partition** `bookings` / `tickets` / `payments` by month (PostgreSQL declarative partitioning) and archive old partitions,
  * a **read replica** for browsing pages and reports, the primary only for bookings,
  * **materialized views** refreshed every few minutes for the dashboard,
  * cache the movie list for a short time; never cache seat availability (it must be exact),
  * monitor slow queries with `pg_stat_statements` and keep statistics fresh (`ANALYZE`, autovacuum).

## 8.9 Security and operations

* Parameterised queries everywhere (no SQL injection); prices are always computed by the database, never taken from the browser.
* Configuration (database URL, secret key) comes from environment variables, not from the code.
* In production the app should log in as a role that can only `SELECT/INSERT/UPDATE/DELETE` (no `DROP`/`ALTER`); the demo uses one role for simplicity.
* Backups: `pg_dump -Fc cinebook > cinebook.dump`, restore with `pg_restore`.

## 8.10 Known limitations (honest list)

* No passwords – sign-in is by email only, because the project focuses on the database.
* Payments are recorded, not processed through a real gateway.
* Seats are not "held" while the customer is paying; the unique index guarantees correctness, a real system would add a short seat hold (a `PENDING` booking that expires).
