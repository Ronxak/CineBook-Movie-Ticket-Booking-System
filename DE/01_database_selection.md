# 1. Database selection and justification

## The application in one paragraph

**CineBook** is a movie-ticket booking system (like the apps people use to book cinema seats). Customers pick a city, browse the movies that are playing, choose a show, select seats on a seat map, pay, and can later cancel or review the movie. The cinema side schedules shows, manages movies and looks at reports (revenue, occupancy, best customers).

## Chosen database: **PostgreSQL 18** – a relational (SQL) database

### 1. Nature of the data – structured and highly connected

Every piece of data has a fixed shape and is linked to other data:

```
city ─< cinema ─< screen ─< seat              movie ─< show >─ screen
customer ─< booking >─ show        booking ─< ticket >─ seat        booking ─ payment (1:1)
movie >─< genre (M:N)              customer >─< movie through reviews (M:N)
```

* The columns are known in advance and the same for every row (a seat always has a row and a number; a payment always has an amount and a method) → a fixed **schema** fits.
* Nearly every screen of the app needs data from 4–6 tables at once (a seat map needs shows + seats + seat types + tickets). Relational **JOINs** are exactly built for this.
* The data contains **money** and **seat ownership**, so it must never be wrong or duplicated.

### 2. Read and write patterns, and how much data

| Operation | Type | How often |
|---|---|---|
| Browse movies / showtimes in a city (Q01) | read, joins | very often – every visitor |
| Load the seat map of a show (Q02) | read, join + aggregate | very often – several times per booking |
| Book seats (booking + tickets + payment) | **write, multi-table transaction** | often, in bursts (Friday releases, weekend evenings) |
| Cancel / refund | write, multi-table transaction | rare |
| Write a review | write (upsert) | occasional |
| Reports for the manager (Q09–Q15) | read, heavy aggregation | a few times a day |

Reads are far more common than writes (roughly 10–20 page views per booking), but the writes are the critical part: many people try to book the same popular show at the same time.

**Data volume.** The sample database (8 cinemas, 17 screens, 17 days) has about 3,000 customers, 1,150 shows, 20,000 bookings and 46,000 tickets – about 23 MB. A realistic chain of 50 cinemas × 5 screens × 4 shows a day would create ~365,000 shows and ~15–20 million tickets **per year**. That is comfortably within what one PostgreSQL server handles with the right indexes (see `08_architecture_and_decisions.md`, section 5).

### 3. Consistency and transactions – absolutely needed

* **No double booking.** Two people must never get the same seat for the same show – even if they click at the same millisecond. PostgreSQL enforces this with a *unique index* (`uq_tickets_seat_per_show`), not just with application code.
* **All-or-nothing bookings.** A booking writes three tables (bookings, tickets, payments). If the payment row fails, the booking and tickets must disappear too – this is what an **ACID transaction** gives us.
* **Correct money.** The payment must equal the sum of the ticket prices, and a refund must happen exactly once (row locking with `SELECT … FOR UPDATE`).
* **Strong consistency.** When a seat is sold, the next person who loads the seat map must see it as sold – immediately, not "eventually".

### 4. Alternatives we considered

| Option | Why it was **not** chosen |
|---|---|
| **MongoDB** (document database) | Our data is relational, not document-shaped. If tickets were embedded inside a *show* document, every booking would rewrite the same growing document (one hot document per popular show → write contention, and the document grows without limit). If they were kept in separate collections, every page would need `$lookup` joins and the "one seat per show" rule would need careful unique indexes plus multi-document transactions, which MongoDB supports but which are more expensive and not its natural model. Reports such as "top 2 movies per city" are simple SQL with window functions. MongoDB would be a good choice for flexible, self-contained data (e.g. a product catalogue with very different attributes) – not for seats and money. |
| **MySQL** | Also relational and would work. We preferred PostgreSQL for features we actually use: **EXCLUDE constraints** (no two shows overlap on one screen), **partial unique indexes** (a cancelled seat can be sold again), **generated columns**, `FILTER` in aggregates, transactional DDL, and richer `CHECK` constraints and triggers. |
| **Redis / in-memory seat locks** | Would add a second system to keep in sync. The unique index in PostgreSQL already solves double booking safely at our scale. |

**Conclusion:** structured, connected data + money + "no two people get the same seat" = a relational database with ACID transactions and strong constraints. PostgreSQL gives all of that out of the box, and the course tools (psql, pgAdmin) support it fully.

## Sample of the actual data

Upcoming shows (view `v_show_details`):

```text
 show_id |      title       |           cinema_name           |  city  | screen_name |         starts_at         | base_price
---------+------------------+---------------------------------+--------+-------------+---------------------------+------------
     683 | Deep Blue Line   | Starlight Multiplex Lower Parel | Mumbai | 4DX         | 2026-12-06 16:30:00+05:30 |     550.00
     687 | Code Red: Mumbai | Starlight Multiplex Lower Parel | Mumbai | Screen 1    | 2026-12-06 16:30:00+05:30 |     270.00
     691 | Code Red: Mumbai | CineVista Andheri               | Mumbai | IMAX        | 2026-12-06 16:30:00+05:30 |     490.00
     695 | Little Tiger     | CineVista Andheri               | Mumbai | Screen 1    | 2026-12-06 16:30:00+05:30 |     270.00
```

Bookings with their seats and payment (view `v_booking_summary`):

```text
 booking_id | customer_name  |       title       |           cinema_name           |         starts_at         |     seats      | amount  | method |  status
------------+----------------+-------------------+---------------------------------+---------------------------+----------------+---------+--------+-----------
          1 | Kavya Bose     | Starfall Protocol | Starlight Multiplex Lower Parel | 2026-11-26 09:30:00+05:30 | A1, A2, A3, A4 | 1880.00 | WALLET | CONFIRMED
          2 | Fatima Agarwal | Starfall Protocol | Starlight Multiplex Lower Parel | 2026-11-26 09:30:00+05:30 | B10            |  470.00 | UPI    | CONFIRMED
         41 | Aisha Singh    | Little Tiger      | Starlight Multiplex Lower Parel | 2026-11-26 20:00:00+05:30 | F3, F4         | 2420.00 | UPI    | CANCELLED
```

More rows from every table: [`05_sample_records.md`](05_sample_records.md).

## The 3 most frequent operations

1. **Showtimes of a movie in a city on a date** – query [Q01](06_queries.md#q01), used by the movie page.
2. **Seat map of a show** (which seats are free, and their price) – query [Q02](06_queries.md#q02); the app's version is `seat_map()` in `app/services/catalog.py`.
3. **Book seats** – one transaction that inserts into `bookings`, `tickets` and `payments` – `book_seats()` in `app/services/bookings.py` (a single-statement SQL version is [Q04](06_queries.md#q04)).
