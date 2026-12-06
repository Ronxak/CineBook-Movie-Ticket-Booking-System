# 3. Normalization (1NF → 2NF → 3NF → BCNF) and deliberate denormalization

**Result in one line:** every CineBook table is in **3NF**, and in fact in **BCNF** (every determinant is a candidate key). We broke the rules on purpose in four small places – each one is listed in [section 3.6](#36-where-we-deliberately-broke-normalization-and-how-we-keep-it-correct) with the reason and the code that keeps the copy correct.

---

## 3.0 Starting point: one big "booking register"

Imagine the cinema first kept all bookings in one spreadsheet:

| booking_no | customer | email | phone | movie | genres | lang | mins | cinema | city | state | screen | show_time | seats | seat_types | prices | total | paid_by |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| B1 | Aarav Sharma | aarav.sharma@example.com | 6123456789 | Code Red: Mumbai | Action, Thriller | Hindi | 156 | CineVista Andheri | Mumbai | Maharashtra | Screen 1 | 07-Dec 20:00 | G6, G7 | PREMIUM, PREMIUM | 378, 378 | 756 | UPI |
| B2 | Priya Nair | priya.nair@example.com | 7123561518 | Code Red: Mumbai | Action, Thriller | Hindi | 156 | CineVista Andheri | Mumbai | Maharashtra | Screen 1 | 07-Dec 20:00 | A1 | REGULAR | 270 | 270 | CARD |
| B3 | Aarav Sharma | aarav.sharma@example.com | 6123456789 | Little Tiger | Animation, Family | English | 96 | Moonbeam Cinemas Kothrud | Pune | Maharashtra | Screen 2 | 08-Dec 13:00 | C4, C5, C6 | REGULAR ×3 | 220 ×3 | 660 | UPI |

### Problems with this design (anomalies)

| Problem | Example |
|---|---|
| **Multi-valued cells** | `seats = "G6, G7"`, `genres = "Action, Thriller"`. We cannot ask "who is sitting in G7?" and the database cannot stop G7 from being sold twice. |
| **Redundancy** | Aarav's email and phone are repeated in every booking; "Maharashtra" is repeated for every booking in Mumbai and Pune; the movie length 156 is repeated thousands of times. |
| **Update anomaly** | If the running time of *Code Red: Mumbai* is corrected to 158 minutes, thousands of rows must be changed. Miss one and the data contradicts itself. |
| **Insert anomaly** | A new movie or a new cinema cannot be stored until somebody books a ticket for it. |
| **Delete anomaly** | Deleting the only booking of a cinema also deletes the only record of where that cinema is. |

---

## 3.1 First Normal Form (1NF)

**Rule:** every cell holds one atomic value, there are no repeating groups, and each row is identified by a key.

**What we did**

* Split the seats: **one row per seat sold** (a ticket) instead of `"G6, G7"` in one cell. The prices and seat types split with them.
* Moved the multi-valued `genres` into its own relation `MOVIE_GENRE(movie, genre)`.

```
BOOKING_TICKET(booking_no, seat, customer, email, phone, movie, lang, mins,
               cinema, city, state, screen, show_time, seat_type, base_price,
               price, total, paid_by)                       key = (booking_no, seat)
MOVIE_GENRE(movie, genre)                                   key = (movie, genre)
```

| booking_no | seat | customer | … | movie | … | seat_type | price | total |
|---|---|---|---|---|---|---|---|---|
| B1 | G6 | Aarav Sharma | … | Code Red: Mumbai | … | PREMIUM | 378 | 756 |
| B1 | G7 | Aarav Sharma | … | Code Red: Mumbai | … | PREMIUM | 378 | 756 |
| B2 | A1 | Priya Nair | … | Code Red: Mumbai | … | REGULAR | 270 | 270 |

Every cell is now atomic, but the redundancy is even worse (booking details now repeat once per seat).

## 3.2 Functional dependencies (FDs) of the 1NF relation

| # | Functional dependency | Meaning |
|---|---|---|
| FD1 | `booking_no → email, show_time, cinema, screen, total, paid_by` | a booking belongs to one customer and one show |
| FD2 | `(booking_no, seat) → price` | the price of one seat in one booking |
| FD3 | `email → customer, phone` | the email identifies the customer |
| FD4 | `(cinema, screen, show_time) → movie, base_price` | a show is identified by screen + time |
| FD5 | `movie → lang, mins, genres…` | facts about a movie |
| FD6 | `cinema → city`, `city → state` | location facts |
| FD7 | `(cinema, screen, seat) → seat_type` | the type of a physical seat |
| FD8 | `seat_type → multiplier` | the price multiplier of a seat type |

## 3.3 Second Normal Form (2NF)

**Rule:** 1NF **and** no non-key column depends on only *part* of a composite key.

The key is `(booking_no, seat)`, but most columns depend on `booking_no` alone (FD1) – a **partial dependency**. Only `price` (and the seat's type) needs the full key.

**What we did:** split the relation in two.

```
BOOKING(booking_no, email, customer, phone, movie, lang, mins, cinema, city, state,
        screen, show_time, base_price, total, paid_by)          key = booking_no
TICKET(booking_no, seat, seat_type, multiplier, price)          key = (booking_no, seat)
```

Now the booking's details are stored once per booking, not once per seat.

## 3.4 Third Normal Form (3NF)

**Rule:** 2NF **and** no **transitive dependency** – a non-key column must not depend on another non-key column.

`BOOKING` still has chains of dependencies:

| Transitive chain | Fix (new table) |
|---|---|
| `booking_no → email → customer, phone` | `customers(customer_id, full_name, email, phone, …)` |
| `booking_no → show → movie → lang, mins` | `shows(show_id, movie_id, screen_id, starts_at, base_price)` and `movies(movie_id, title, language, duration_min, …)` |
| `show → screen → cinema → city → state` | `screens(screen_id, cinema_id, …)`, `cinemas(cinema_id, city_id, …)`, `cities(city_id, name, state)` |
| `booking_no → total, paid_by` (a payment has its own life: paid → refunded) | `payments(payment_id, booking_id, amount, method, status, …)` |

`TICKET` too: `(booking_no, seat) → seat → seat_type → multiplier`

| Transitive chain | Fix |
|---|---|
| ticket → seat → seat_type | `seats(seat_id, screen_id, row_label, seat_number, seat_type)` |
| seat_type → multiplier | `seat_types(seat_type, price_multiplier, description)` |

Finally we replaced the "human" keys (email, screen + time …) with stable **surrogate keys** (`customer_id`, `show_id` …) and kept the human keys as `UNIQUE` constraints.

### Small before-and-after example (cinemas)

**Before** – `cinema_flat(cinema_id, name, address, city, state)`

| cinema_id | name | city | state |
|---|---|---|---|
| 1 | CineVista Andheri | Mumbai | Maharashtra |
| 2 | Starlight Multiplex Lower Parel | Mumbai | Maharash**t**ra ← typo, now Mumbai is in two states |

FDs: `cinema_id → name, address, city` and `city → state` ⇒ `cinema_id → city → state` is transitive.

**After**

```sql
CREATE TABLE cities  (city_id   int PRIMARY KEY, name varchar(60), state varchar(60), UNIQUE (name, state));
CREATE TABLE cinemas (cinema_id int PRIMARY KEY, city_id int REFERENCES cities, name varchar(100), address varchar(200));
```

The state is stored **once** per city, so the typo above cannot happen.

---

## 3.5 Final normalized schema with its functional dependencies

| Table | Functional dependencies (left side = determinant) | Candidate keys | Normal form |
|---|---|---|---|
| `cities` | `city_id → name, state`; `(name, state) → city_id` | city_id; (name, state) | BCNF |
| `cinemas` | `cinema_id → city_id, name, address`; `(city_id, name) → cinema_id` | cinema_id; (city_id, name) | BCNF |
| `screens` | `screen_id → cinema_id, name, screen_format`; `(cinema_id, name) → screen_id` | screen_id; (cinema_id, name) | BCNF |
| `seat_types` | `seat_type → price_multiplier, description` | seat_type | BCNF |
| `seats` | `seat_id → screen_id, row_label, seat_number, seat_type`; `(screen_id, row_label, seat_number) → seat_id` | seat_id; (screen_id, row_label, seat_number) | BCNF |
| `movies` | `movie_id → title, language, duration_min, certificate, release_date, synopsis`; `(title, language) → movie_id` | movie_id; (title, language) | BCNF ¹ |
| `genres` | `genre_id → name`; `name → genre_id` | genre_id; name | BCNF |
| `movie_genres` | – (all-key table) | (movie_id, genre_id) | BCNF |
| `shows` | `show_id → movie_id, screen_id, starts_at, base_price`; `(screen_id, starts_at) → show_id` ² | show_id; (screen_id, starts_at) | BCNF ¹ |
| `customers` | `customer_id → full_name, email, phone, date_of_birth, city_id, created_at`; `email → customer_id`; `phone → customer_id` | customer_id; email; phone | BCNF |
| `bookings` | `booking_id → customer_id, show_id, status, booked_at, cancelled_at` | booking_id | BCNF |
| `tickets` | `ticket_id → booking_id, show_id, seat_id, price, status` | ticket_id | BCNF ¹ |
| `payments` | `payment_id → booking_id, amount, method, status, paid_at, refund_amount, refunded_at`; `booking_id → payment_id` | payment_id; booking_id | BCNF |
| `reviews` | `(customer_id, movie_id) → rating, comment, created_at` | (customer_id, movie_id) | BCNF |

¹ except the deliberately copied columns explained in 3.6.
² because the EXCLUDE constraint forbids two overlapping shows on one screen, two shows can never start at the same moment on the same screen.

### One table in detail: `seats`

* Columns: `seat_id, screen_id, row_label, seat_number, seat_type`
* FDs:
  * `seat_id → screen_id, row_label, seat_number, seat_type`
  * `(screen_id, row_label, seat_number) → seat_id, seat_type` (one physical position = one seat)
* Both determinants are candidate keys (PK and `uq_seats_position`) ⇒ **BCNF**.
* The price multiplier is **not** in this table: it depends on `seat_type`, not on the seat (`seat_id → seat_type → price_multiplier` would be transitive). Keeping it in `seat_types` means changing the recliner price touches **one row**, not 400.

---

## 3.6 Where we deliberately broke normalization (and how we keep it correct)

Normalization removes duplicate data. In four places we **keep a copy on purpose**, because it buys either speed or a guarantee that only the database can give. Each copy has a mechanism that keeps it correct automatically, and [`sql/08_verify_denormalized_data.sql`](sql/08_verify_denormalized_data.sql) proves it (every check returns 0 – also visible on the admin dashboard).

| Copied column | It duplicates … | Why we keep it | How it stays correct |
|---|---|---|---|
| `movies.rating_sum`, `movies.rating_count` (+ `avg_rating`, a generated column) | `SUM()` / `COUNT()` of `reviews` | The home page shows the rating of every movie on every visit. Recomputing an average over thousands of reviews each time is wasteful. | Trigger `trg_reviews_rating_stats` on every INSERT / UPDATE / DELETE of `reviews`. `avg_rating` is `GENERATED ALWAYS … STORED`, so nobody can type a wrong value. `CHECK chk_movies_rating_stats` keeps sum and count possible. |
| `shows.ends_at` | `starts_at + movies.duration_min + 15 min` (transitive: show → movie → duration) | The `EXCLUDE` constraint that stops overlapping shows can only look at columns of the `shows` row itself, so the end time must be stored there. | Trigger `trg_shows_set_end_time` **always** calculates it (a hand-typed value is overwritten). Trigger `trg_movies_sync_show_end_times` recalculates it when a movie's duration (or release date) changes – and if that creates an overlap or a show before the release date, the whole update is refused. |
| `tickets.show_id` | `bookings.show_id` (ticket → booking → show) | The double-booking guard, the unique index `uq_tickets_seat_per_show (show_id, seat_id)`, needs both columns in one table. | **Composite foreign key** `(booking_id, show_id) → bookings(booking_id, show_id)`: the copy physically *cannot* differ from the booking's show. |
| `tickets.status` | the booking's status | The unique index is **partial** (`WHERE status = 'BOOKED'`) so that a cancelled seat can be sold again; an index condition can only see the ticket's own columns. | Trigger `trg_bookings_cancel_tickets`: cancelling a booking cancels its tickets in the same transaction. |

Two columns that look like duplicates but are **not**:

* `tickets.price` – the price **at the moment of sale**. Show prices change later (query Q06 raises them), but what a customer paid must never change. It is a historical fact, not a copy.
* `payments.amount` – the money actually charged. It is written in the same transaction as the tickets with `INSERT … SELECT sum(price) FROM tickets …` (check 5 of the health check verifies it).

### The code that maintains the rating copy

```sql
CREATE FUNCTION update_movie_rating_stats() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP IN ('UPDATE', 'DELETE') THEN          -- take the old rating out
        UPDATE movies
           SET rating_sum   = rating_sum - OLD.rating,
               rating_count = rating_count - 1
         WHERE movie_id = OLD.movie_id;
    END IF;

    IF TG_OP IN ('INSERT', 'UPDATE') THEN          -- put the new rating in
        UPDATE movies
           SET rating_sum   = rating_sum + NEW.rating,
               rating_count = rating_count + 1
         WHERE movie_id = NEW.movie_id;
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_reviews_rating_stats
    AFTER INSERT OR UPDATE OF rating, movie_id OR DELETE ON reviews
    FOR EACH ROW EXECUTE FUNCTION update_movie_rating_stats();
```

Why `rating_sum = rating_sum + NEW.rating` and not "recalculate the average"? If two people review the same movie at the same moment, the second `UPDATE` waits for the first one's row lock and then adds **on top of the new value**, so no review is lost. (Recalculating with a subquery could read an old snapshot and lose one review.)

### Try it

```sql
SELECT avg_rating, rating_count FROM movies WHERE title = 'Little Tiger';     -- e.g. 4.0 | 344
INSERT INTO reviews (customer_id, movie_id, rating)
SELECT 1, movie_id, 1 FROM movies WHERE title = 'Little Tiger';               -- a 1-star review
SELECT avg_rating, rating_count FROM movies WHERE title = 'Little Tiger';     -- count +1, average drops
\i /sql/08_verify_denormalized_data.sql                                       -- still all 0
```
