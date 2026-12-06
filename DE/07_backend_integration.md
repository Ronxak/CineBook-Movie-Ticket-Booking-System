# 7. Database ↔ backend integration

## 7.1 Architecture

```
 Browser (HTML pages)                          Python backend (Flask)                               PostgreSQL 18
 ───────────────────                           ──────────────────────                               ─────────────
  Movies / seat map / My bookings   HTTP  ──►  app/views/*.py      (routes: read the form,      ──►  14 tables, 3 views,
  Admin / SQL Lab                   ◄──  HTML   app/services/*.py   decide what to do)        SQL    6 triggers, constraints,
                                               app/db.py           (connection pool,         ◄──    indexes
                                                                    transactions, errors)     rows
```

* **No ORM.** Every query is plain SQL written in `app/services/*.py`, so the SQL that runs is exactly the SQL in the code (this is also what the viva asks about).
* **Driver:** `psycopg 3` (the standard PostgreSQL driver for Python) with a **connection pool** (`psycopg_pool.ConnectionPool`, up to 10 connections). Opening a database connection is slow (a TCP handshake + login), so connections are opened once and reused by every request.
* **Rows come back as dictionaries** (`row["title"]`), so templates can use column names.
* Every connection sets `timezone = Asia/Kolkata`, so show times are shown in Indian time.

## 7.2 How the backend talks to the database

All database access goes through four small helpers in [`app/db.py`](../app/db.py):

| Helper | Used for | What it does |
|---|---|---|
| `query(sql, params)` | SELECT many rows | borrows a pooled connection, runs the query, returns a list of dicts |
| `query_one(sql, params)` | SELECT one row | same, returns one dict or `None` |
| `execute(sql, params)` | single INSERT / UPDATE / DELETE | runs one statement (auto-commit) and returns the `RETURNING` row |
| `transaction()` | several writes that belong together | sends `BEGIN`, runs the block, then `COMMIT` – or `ROLLBACK` if anything raises |

**Parameterised queries (protection from SQL injection).** Values are never pasted into the SQL string. They are passed separately and the driver sends them to PostgreSQL as parameters:

```python
query_one("SELECT customer_id, full_name FROM customers WHERE lower(email) = lower(%s)", (email,))
```

Even if someone types `' OR 1=1 --` into the email box, it is treated as text, not as SQL.

**Errors from the database become friendly messages.** When a constraint rejects data, psycopg raises an exception that includes the **constraint name**. `friendly_error()` maps names to messages, and the page shows both the friendly text and PostgreSQL's own words (`data_error()` does the same for wrong types and sizes, e.g. a name longer than 100 characters):

```python
FRIENDLY_MESSAGES = {
    "uq_customers_email": "An account with this email already exists.",
    "chk_customers_phone": "Please enter a valid 10-digit mobile number (it must start with 6, 7, 8 or 9).",
    "uq_tickets_seat_per_show": "Sorry! One of the seats you picked was just booked by someone else. Please choose again.",
    "no_overlapping_shows": "That screen already has a show running at that time. ...",
    ...
}
```

## 7.3 Which feature uses which SQL (CRUD map)

| Feature (page) | Operation | SQL | Code |
|---|---|---|---|
| Sign up | **Create** | `INSERT INTO customers … RETURNING customer_id` | `services/accounts.py → create_customer()` |
| Sign in | Read | `SELECT … FROM customers WHERE lower(email) = lower(%s)` (uses the expression index) | `accounts.find_by_email()` |
| Home – movies in my city | Read | movies + genres with `EXISTS` (upcoming show in the city) | `catalog.now_showing()` |
| Movie page – showtimes | Read | shows ⋈ screens ⋈ cinemas, seats-left subqueries (like Q01) | `catalog.showtimes()` |
| Seat map | Read | seats ⋈ seat_types ⟕ tickets (like Q02) | `catalog.seat_map()` |
| **Book seats** | **Create ×3 (transaction)** | `INSERT bookings` → `INSERT tickets … SELECT` → `INSERT payments … SELECT sum(price)` | `bookings.book_seats()` |
| My bookings | Read | view `v_booking_summary` | `bookings.my_bookings()` |
| **Cancel booking** | **Update ×2 + trigger (transaction)** | `SELECT … FOR UPDATE` → `UPDATE bookings` (trigger updates tickets) → `UPDATE payments` | `bookings.cancel_booking()` |
| Rate a movie | Create / Update (upsert) | `INSERT … ON CONFLICT (customer_id, movie_id) DO UPDATE` | `accounts.save_review()` |
| Delete my review | **Delete** | `DELETE FROM reviews WHERE customer_id = %s AND movie_id = %s` | `accounts.delete_review()` |
| Admin – add / edit movie | Create / Update (transaction) | `INSERT/UPDATE movies` + replace rows in `movie_genres` | `admin.save_movie()` |
| Admin – delete movie | **Delete** | `DELETE FROM movies …` (blocked by FK if it has shows) | `admin.delete_movie()` |
| Admin – schedule show | Create | `INSERT INTO shows …` (trigger sets `ends_at`; EXCLUDE checks overlap) | `admin.schedule_show()` |
| Admin – delete show | **Delete** | `DELETE FROM shows …` (blocked by FK if it has bookings) | `admin.delete_show()` |
| Admin dashboard | Read | queries Q09, Q10, Q12, Q13, Q15 + view `v_show_occupancy` + health check | `views/admin.py` |
| SQL Lab | Read (DML rolled back) | the 16 queries from `DE/sql/03_queries.sql` | `services/sql_lab.py` |

## 7.4 Walk-through: what happens when a customer clicks "Pay & book"

1. The browser sends `POST /show/764/book` with `seat_id=445&seat_id=446&method=UPI`.
2. `views/public.py → book()` calls `book_seats(customer_id, show_id, seat_ids, method)`.
3. Python checks the simple rules (1–10 seats, valid payment method).
4. `book_seats()` opens a **transaction** and sends these statements – this is the real log captured from the app:

```sql
BEGIN;

SELECT sh.show_id, m.title, m.certificate,
       sh.starts_at > now() AS is_open
  FROM shows sh
  JOIN movies m ON m.movie_id = sh.movie_id
 WHERE sh.show_id = 764
   FOR SHARE OF sh;                    -- show can't be changed/deleted while we book

INSERT INTO bookings (customer_id, show_id)
VALUES (1, 764)
RETURNING booking_id;                  -- -> 20497

INSERT INTO tickets (booking_id, show_id, seat_id, price)
SELECT 20497, sh.show_id, s.seat_id,
       round(sh.base_price * st.price_multiplier)      -- price decided by the DB
  FROM shows sh
  JOIN seats s       ON s.screen_id  = sh.screen_id
  JOIN seat_types st ON st.seat_type = s.seat_type
 WHERE sh.show_id = 764
   AND s.seat_id  = ANY(ARRAY[445, 446])
RETURNING ticket_id;                   -- 2 rows

INSERT INTO payments (booking_id, amount, method)
SELECT 20497, sum(price), 'UPI'
  FROM tickets
 WHERE booking_id = 20497;

COMMIT;
```

5. If any statement fails – for example the unique index finds that seat 445 was sold a moment earlier – psycopg raises `UniqueViolation`, the transaction is **rolled back** (the booking row disappears too) and the user sees *"Sorry! One of the seats you picked was just booked by someone else."*
6. On success the browser is redirected to the ticket page, which reads the booking back from the view `v_booking_summary`.

The Python code (from [`app/services/bookings.py`](../app/services/bookings.py)):

```python
try:
    with transaction() as conn:                                   # BEGIN
        show = conn.execute("""SELECT ... FROM shows sh ... WHERE sh.show_id = %s
                               FOR SHARE OF sh""", (show_id,)).fetchone()
        if not show["is_open"]:
            raise AppError("Bookings for this show are closed ...")   # -> ROLLBACK
        booking = conn.execute("""INSERT INTO bookings (customer_id, show_id)
                                  VALUES (%s, %s) RETURNING booking_id""",
                               (customer_id, show_id)).fetchone()
        tickets = conn.execute("""INSERT INTO tickets ... SELECT ...
                                  WHERE sh.show_id = %(show)s AND s.seat_id = ANY(%(seats)s)
                                  RETURNING ticket_id""", {...}).fetchall()
        conn.execute("""INSERT INTO payments (booking_id, amount, method)
                        SELECT %(booking)s, sum(price), %(method)s FROM tickets
                        WHERE booking_id = %(booking)s""", {...})
                                                                  # COMMIT
except psycopg.errors.IntegrityError as exc:                      # e.g. seat already sold
    raise friendly_error(exc) from exc                            # already rolled back
```

## 7.5 Evidence

**The SQL inspector.** Every page has a dark box at the bottom that lists the exact SQL statements the backend sent to PostgreSQL for that page, with timings. After a form is submitted, a red **"Last action"** box shows the statements of that action – for a booking you see `BEGIN`, the three `INSERT`s and `COMMIT`.

![Booking confirmation with the transaction SQL](images/app_booking_transaction_sql.png)

**Seat selection** – the seat map is built from `seats ⋈ seat_types ⟕ tickets`; sold seats are grey:

![Seat map](images/app_seat_map.png)

**The database protecting the data through the app:**

| What the user did | What PostgreSQL did | Screenshot |
|---|---|---|
| Tried to book a seat that was sold a moment earlier | unique index `uq_tickets_seat_per_show` refused it, whole transaction rolled back | ![double booking](images/app_double_booking_refused.png) |
| Signed up with phone `12345` | `CHECK chk_customers_phone` refused it | ![check constraint](images/app_signup_check_constraint.png) |
| Scheduled a show 30 minutes into another show on the same screen | `EXCLUDE no_overlapping_shows` refused it | ![exclusion](images/app_admin_overlap_refused.png) |
| Deleted a movie that has shows | `fk_shows_movie … ON DELETE RESTRICT` refused it | ![restrict](images/app_admin_delete_restricted.png) |

**Data entered in the app is really in the database.** Sign up in the app as, say, *Ritika Sen* with a valid phone, then in psql:

```sql
SELECT customer_id, full_name, email, phone, created_at
  FROM customers
 WHERE lower(email) = 'ritika.sen@example.com';
```

The new row is there with the id that the app showed in its welcome message. The same works for a booking (`SELECT * FROM v_booking_summary WHERE booking_id = <id from the ticket page>`) and for a review (`SELECT rating_sum, rating_count, avg_rating FROM movies WHERE movie_id = …` changes immediately because of the trigger).

**More screenshots:** [home](images/app_home.png) · [movie page](images/app_movie.png) · [my bookings](images/app_my_bookings.png) · [admin dashboard](images/app_admin_dashboard.png) · [SQL Lab](images/app_sql_lab.png)
