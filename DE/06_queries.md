# 6. Project queries with explanations and real outputs

All 16 queries are in [`sql/03_queries.sql`](sql/03_queries.sql). They answer real questions of the CineBook app and of the cinema manager – no textbook examples. Each one can be run three ways:

* in **psql**: `./scripts/psql.sh < DE/sql/03_queries.sql` (or `\i /sql/03_queries.sql` inside psql),
* in **pgAdmin**: open the file in the Query Tool,
* in the **web app**: the *SQL Lab* page (`http://localhost:8000/sql-lab`) reads the same file and shows the result. The admin dashboard is built from Q09, Q10, Q12, Q13 and Q15.

The outputs below were captured on **06 Dec 2026** from the sample data. Dates in the data are relative to the day you load it, so your numbers will be similar but not identical. Queries Q03–Q08 change data; their outputs were captured inside `BEGIN … ROLLBACK` so the sample data stayed the same.

| # | Business question | SQL concepts |
|---|---|---|
| [Q01](#q01) | Showtimes: where and when is "Code Red: Mumbai" playing in Mumbai tomorrow? | SELECT, INNER JOIN of 5 tables, WHERE filter, ORDER BY, scalar subqueries |
| [Q02](#q02) | Seat map: for tomorrow's 8 PM show in CineVista Andheri (Screen 1), how many seats are free in each row and what do they cost? | LEFT JOIN, GROUP BY, COUNT, aggregate FILTER, string_agg, CTE |
| [Q03](#q03) | INSERT: a new customer signs up. If the email or phone is already registered the row is skipped instead of raising an error, so this script can be run again safely (the app shows the UNIQUE error instead). | INSERT ... VALUES, scalar subquery for the foreign key, ON CONFLICT DO NOTHING, RETURNING |
| [Q04](#q04) | INSERT into 3 tables in ONE atomic statement: Aarav books the two best free PREMIUM seats for the last scheduled "Starfall Protocol" show and pays by UPI (booking + 2 tickets + payment). | data-modifying CTEs (INSERT inside WITH), NOT EXISTS, price computed by the database, all-or-nothing statement |
| [Q05](#q05) | UPDATE: Priya cancels her next booking (more than 24 hours before the show, so she gets a full refund). Her seats become free again because trigger trg_bookings_cancel_tickets cancels the tickets. | UPDATE ... FROM, data-modifying CTE, trigger side effect, RETURNING |
| [Q06](#q06) | UPDATE: weekend evening demand is high, so raise the base price of upcoming Saturday/Sunday shows (4 PM onwards) of "Code Red: Mumbai" by 10 %. Tickets already sold keep their old price (tickets.price). | UPDATE ... FROM (join in an update), date functions, RETURNING |
| [Q07](#q07) | UPSERT: Aarav rates "Starfall Protocol" 5 stars. If he already reviewed it, his old review is replaced instead of failing. Trigger trg_reviews_rating_stats updates the movie's rating. | INSERT ... ON CONFLICT DO UPDATE (upsert), EXCLUDED, composite key |
| [Q08](#q08) | DELETE: remove upcoming shows that have not sold a single ticket, so the slot can be given to another movie. Shows WITH bookings are protected anyway by the foreign key fk_bookings_show (ON DELETE RESTRICT). | DELETE ... USING, NOT EXISTS (correlated subquery), RETURNING |
| [Q09](#q09) | Box office: tickets sold and revenue per movie (cancelled tickets excluded), best seller first. | aggregate functions (COUNT, SUM, AVG), GROUP BY, ORDER BY |
| [Q10](#q10) | Loyal customers: who spent more than Rs 12,000 on confirmed bookings in the last 30 days? (for a loyalty reward) | GROUP BY with HAVING, COUNT(DISTINCT), LEFT JOIN, LIMIT |
| [Q11](#q11) | Movies rated above the overall average rating. | scalar subquery in WHERE, denormalised rating columns |
| [Q12](#q12) | Top 2 movies by revenue in each city. | CTE, window function RANK() OVER (PARTITION BY ... ORDER BY ...) |
| [Q13](#q13) | Daily sales for the last 7 complete days, with a running total and the change compared with the previous day. | CTE, date functions, window functions SUM() OVER and LAG() |
| [Q14](#q14) | Expansion planning: cinemas, screens and registered customers per city, including cities that have NO cinema yet. | LEFT JOIN (keeps cities without cinemas), COUNT(DISTINCT), correlated subquery in SELECT |
| [Q15](#q15) | When are cinemas fullest? Average occupancy of past shows per time slot, weekdays vs weekends (used to justify the price rise in Q06). | query on a VIEW, aggregate FILTER clause, date functions, GROUP BY |
| [Q16](#q16) | Movies Aarav has watched but not reviewed yet (the app shows a "Rate it" button for these). | EXISTS and NOT EXISTS (correlated subqueries), CTE |

---

## Q01

**Showtimes: where and when is "Code Red: Mumbai" playing in Mumbai tomorrow?**

*Concepts:* SELECT, INNER JOIN of 5 tables, WHERE filter, ORDER BY, scalar subqueries  
*Used by:* Movie page -> showtimes list

```sql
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
```

**Explanation.** A customer in Mumbai opens *Code Red: Mumbai* and wants tomorrow's showtimes. The query joins `shows` → `movies` (to filter by title) → `screens` → `cinemas` → `cities` (to filter by city). Two small subqueries count the seats of the screen and the seats already sold, so the page can show **seats left**. `ORDER BY` lists the shows in time order.

**Output**

```text
             cinema              |  screen  | format |    show_time     | base_price | seats_left 
---------------------------------+----------+--------+------------------+------------+------------
 CineVista Andheri               | Screen 1 | 2D     | 07 Dec, 09:30 AM |     190.00 |        101
 Starlight Multiplex Lower Parel | Screen 1 | 2D     | 07 Dec, 09:30 AM |     190.00 |         78
 CineVista Andheri               | IMAX     | IMAX   | 07 Dec, 01:00 PM |     450.00 |        127
 Starlight Multiplex Lower Parel | Screen 1 | 2D     | 07 Dec, 01:00 PM |     230.00 |         81
(4 rows)
```

---

## Q02

**Seat map: for tomorrow's 8 PM show in CineVista Andheri (Screen 1), how many seats are free in each row and what do they cost?**

*Concepts:* LEFT JOIN, GROUP BY, COUNT, aggregate FILTER, string_agg, CTE  
*Used by:* Seat selection page

```sql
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
```

**Explanation.** This feeds the seat-selection page. Every seat of the screen is joined to `tickets` with a **LEFT JOIN** – a seat without a `BOOKED` ticket comes back with NULLs, which means it is free. `GROUP BY` gives one line per row of the hall, `count(t.ticket_id)` counts only the sold seats, and `string_agg(...) FILTER (WHERE t.ticket_id IS NULL)` lists only the free seat numbers. Price = base price × seat-type multiplier.

**Output**

```text
       title       | row | seat_type | price | total_seats | booked | free |       free_seat_numbers        
-------------------+-----+-----------+-------+-------------+--------+------+--------------------------------
 Starfall Protocol | A   | REGULAR   |   270 |          14 |      3 |   11 | 1 2 3 6 7 8 9 10 11 12 13
 Starfall Protocol | B   | REGULAR   |   270 |          14 |      3 |   11 | 1 2 3 4 5 6 7 8 9 10 14
 Starfall Protocol | C   | REGULAR   |   270 |          14 |      7 |    7 | 1 3 4 5 6 9 12
 Starfall Protocol | D   | REGULAR   |   270 |          14 |      8 |    6 | 1 2 6 7 8 12
 Starfall Protocol | E   | PREMIUM   |   378 |          14 |      1 |   13 | 1 2 3 4 6 7 8 9 10 11 12 13 14
 Starfall Protocol | F   | PREMIUM   |   378 |          14 |      4 |   10 | 1 2 5 6 9 10 11 12 13 14
 Starfall Protocol | G   | PREMIUM   |   378 |          14 |      3 |   11 | 1 2 3 7 8 9 10 11 12 13 14
 Starfall Protocol | H   | PREMIUM   |   378 |          14 |      6 |    8 | 4 5 6 7 9 12 13 14
 Starfall Protocol | I   | RECLINER  |   594 |          14 |      7 |    7 | 3 4 5 6 7 10 14
 Starfall Protocol | J   | RECLINER  |   594 |          14 |      1 |   13 | 1 2 3 4 5 6 7 8 9 10 12 13 14
(10 rows)
```

---

## Q03

**INSERT: a new customer signs up. If the email or phone is already registered the row is skipped instead of raising an error, so this script can be run again safely (the app shows the UNIQUE error instead).**

*Concepts:* INSERT ... VALUES, scalar subquery for the foreign key, ON CONFLICT DO NOTHING, RETURNING  
*Used by:* Sign-up page

```sql
INSERT INTO customers (full_name, email, phone, date_of_birth, city_id)
VALUES ('Ritika Sen', 'ritika.sen@example.com', '9876543210', DATE '2001-08-15',
        (SELECT city_id FROM cities WHERE name = 'Kolkata'))
ON CONFLICT DO NOTHING
RETURNING customer_id, full_name, email, phone, city_id, created_at;
```

**Explanation.** Sign-up inserts one row into `customers`. The city id is looked up by name with a scalar subquery, so no foreign-key number is hard-coded. `RETURNING` gives back the generated `customer_id` and `created_at` without a second query. `ON CONFLICT DO NOTHING` skips the row if the email or phone already exists, so the script can be run again without an error (the web app instead shows the UNIQUE violation as a message). This insert is protected by `NOT NULL`, `UNIQUE` (email, phone) and `CHECK` (email/phone format) constraints. (If you run it after other inserts have failed or been rolled back, the new id can be higher than 3,001: identity numbers that were handed out are never reused, so gaps in ids are normal and harmless.)

**Output** (run inside `BEGIN … ROLLBACK`)

```text
 customer_id | full_name  |         email          |   phone    | city_id |            created_at            
-------------+------------+------------------------+------------+---------+----------------------------------
        3001 | Ritika Sen | ritika.sen@example.com | 9876543210 |       7 | 2026-12-06 15:22:18.628824+05:30
(1 row)
```

---

## Q04

**INSERT into 3 tables in ONE atomic statement: Aarav books the two best free PREMIUM seats for the last scheduled "Starfall Protocol" show and pays by UPI (booking + 2 tickets + payment).**

*Concepts:* data-modifying CTEs (INSERT inside WITH), NOT EXISTS, price computed by the database, all-or-nothing statement  
*Used by:* Booking flow (the app does the same steps inside BEGIN ... COMMIT)

```sql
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
```

**Explanation.** A complete booking in **one SQL statement** using data-modifying CTEs: create the booking, then the two tickets, then the payment whose amount is the `SUM` of the ticket prices. Free seats are found with `NOT EXISTS`. Because it is a single statement it is atomic – if any part fails (for example a seat was sold a moment earlier) nothing is saved. The web app performs the same steps inside `BEGIN … COMMIT` (see `app/services/bookings.py`).

**Output** (run inside `BEGIN … ROLLBACK`)

```text
 payment_id | booking_id | amount  | method | status  
------------+------------+---------+--------+---------
      20508 |      20508 | 1036.00 | UPI    | SUCCESS
(1 row)
```

---

## Q05

**UPDATE: Priya cancels her next booking (more than 24 hours before the show, so she gets a full refund). Her seats become free again because trigger trg_bookings_cancel_tickets cancels the tickets.**

*Concepts:* UPDATE ... FROM, data-modifying CTE, trigger side effect, RETURNING  
*Used by:* My bookings -> Cancel

```sql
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
```

**Explanation.** Cancelling touches two tables. The first CTE finds Priya's next booking that is more than 24 hours away, the second marks it `CANCELLED`, and the outer `UPDATE` refunds the payment. Trigger `trg_bookings_cancel_tickets` then marks the booking's tickets as `CANCELLED`, so the partial unique index no longer counts those seats and they can be sold again.

**Output** (run inside `BEGIN … ROLLBACK`)

```text
 booking_id | amount | refund_amount |  status  
------------+--------+---------------+----------
      16894 | 900.00 |        900.00 | REFUNDED
(1 row)
```

---

## Q06

**UPDATE: weekend evening demand is high, so raise the base price of upcoming Saturday/Sunday shows (4 PM onwards) of "Code Red: Mumbai" by 10 %. Tickets already sold keep their old price (tickets.price).**

*Concepts:* UPDATE ... FROM (join in an update), date functions, RETURNING  
*Used by:* Admin -> pricing

```sql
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
```

**Explanation.** `UPDATE … FROM` joins `shows` with `movies` so we can filter by title. Only future Saturday/Sunday shows from 4 PM onwards are changed (`extract(isodow …)`, `extract(hour …)`). Tickets that were already sold are **not** affected, because each ticket stores the price it was sold for (`tickets.price`).

**Output** (run inside `BEGIN … ROLLBACK`)

```text
 show_id |    show_time     | new_base_price 
---------+------------------+----------------
     687 | Sun 06 Dec 16:30 |         297.00
     691 | Sun 06 Dec 16:30 |         539.00
     700 | Sun 06 Dec 20:00 |         407.00
     708 | Sun 06 Dec 20:00 |         308.00
     723 | Sun 06 Dec 16:30 |         264.00
     727 | Sun 06 Dec 16:30 |         506.00
     728 | Sun 06 Dec 20:00 |         550.00
     743 | Sun 06 Dec 16:30 |         297.00
    1095 | Sat 12 Dec 16:30 |         297.00
    1112 | Sat 12 Dec 20:00 |         308.00
    1124 | Sat 12 Dec 20:00 |         308.00
    1132 | Sat 12 Dec 20:00 |         308.00
    1143 | Sat 12 Dec 16:30 |         264.00
    1152 | Sat 12 Dec 20:00 |         341.00
(14 rows)
```

---

## Q07

**UPSERT: Aarav rates "Starfall Protocol" 5 stars. If he already reviewed it, his old review is replaced instead of failing. Trigger trg_reviews_rating_stats updates the movie's rating.**

*Concepts:* INSERT ... ON CONFLICT DO UPDATE (upsert), EXCLUDED, composite key  
*Used by:* Movie page -> "Rate this movie"

```sql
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
```

**Explanation.** An **upsert**: `INSERT … ON CONFLICT (customer_id, movie_id) DO UPDATE`. The composite primary key of `reviews` allows only one review per customer per movie; instead of failing on a second review we replace the old one. `EXCLUDED` means "the row we tried to insert". Trigger `trg_reviews_rating_stats` then updates `movies.rating_sum` / `rating_count`.

**Output** (run inside `BEGIN … ROLLBACK`)

```text
 customer_id | movie_id | rating |                      comment                      
-------------+----------+--------+---------------------------------------------------
           1 |        3 |      5 | Loved the climax, watching it again this weekend!
(1 row)
```

---

## Q08

**DELETE: remove upcoming shows that have not sold a single ticket, so the slot can be given to another movie. Shows WITH bookings are protected anyway by the foreign key fk_bookings_show (ON DELETE RESTRICT).**

*Concepts:* DELETE ... USING, NOT EXISTS (correlated subquery), RETURNING  
*Used by:* Admin -> schedule clean-up

```sql
DELETE FROM shows sh
 USING movies m
 WHERE m.movie_id = sh.movie_id
   AND sh.starts_at > now()
   AND NOT EXISTS (SELECT 1 FROM bookings b WHERE b.show_id = sh.show_id)
RETURNING sh.show_id, m.title, to_char(sh.starts_at, 'DD Mon HH24:MI') AS show_time;
```

**Explanation.** `DELETE … USING` joins `movies`; `NOT EXISTS` keeps only shows with zero bookings. Even if this condition were forgotten, the foreign key `fk_bookings_show` (`ON DELETE RESTRICT`) would stop PostgreSQL from deleting a show that has bookings.

**Output** (run inside `BEGIN … ROLLBACK`)

```text
 show_id |         title          |  show_time   
---------+------------------------+--------------
    1079 | Midnight Ragas         | 11 Dec 16:30
    1153 | Haunted Haveli Returns | 12 Dec 09:30
    1094 | Deep Blue Line         | 12 Dec 13:00
    1091 | Haunted Haveli Returns | 12 Dec 16:30
(4 rows)
```

---

## Q09

**Box office: tickets sold and revenue per movie (cancelled tickets excluded), best seller first.**

*Concepts:* aggregate functions (COUNT, SUM, AVG), GROUP BY, ORDER BY  
*Used by:* Admin dashboard -> "Revenue by movie"

```sql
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
```

**Explanation.** Classic aggregation: `movies` → `shows` → `tickets`, keep only active (`BOOKED`) tickets, `GROUP BY` movie, then `COUNT`, `SUM` and `AVG`. `count(DISTINCT sh.show_id)` counts the shows that sold at least one ticket.

**Output**

```text
         title          | language  | shows | tickets_sold |  revenue   | avg_ticket_price 
------------------------+-----------+-------+--------------+------------+------------------
 Code Red: Mumbai       | Hindi     |   181 |         8775 | 3453380.00 |           393.55
 Starfall Protocol      | English   |   178 |         7769 | 2989866.00 |           384.85
 The Last Monsoon       | Hindi     |   157 |         5749 | 2361372.00 |           410.74
 Chai & Chaos           | Hindi     |    98 |         4072 | 1628932.00 |           400.03
 Little Tiger           | English   |   120 |         3752 | 1566410.00 |           417.49
 Haunted Haveli Returns | Hindi     |   112 |         3514 | 1495542.00 |           425.60
 Deep Blue Line         | English   |   102 |         3579 | 1361394.00 |           380.38
 The Quiet Orbit        | English   |    54 |         1986 |  782090.00 |           393.80
 Rocket Raja            | Telugu    |    54 |         2108 |  689700.00 |           327.18
 Kaveri Nights          | Tamil     |    38 |         1748 |  554748.00 |           317.36
 Midnight Ragas         | Malayalam |    33 |          942 |  288252.00 |           306.00
 Mysuru Express         | Kannada   |    25 |          745 |  232100.00 |           311.54
(12 rows)
```

---

## Q10

**Loyal customers: who spent more than Rs 12,000 on confirmed bookings in the last 30 days? (for a loyalty reward)**

*Concepts:* GROUP BY with HAVING, COUNT(DISTINCT), LEFT JOIN, LIMIT  
*Used by:* Admin dashboard -> "Top customers"

```sql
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
```

**Explanation.** `WHERE` filters rows **before** grouping (only confirmed bookings of the last 30 days); `HAVING` filters groups **after** aggregation (only customers whose total is above ₹12,000). The `LEFT JOIN` to `cities` keeps customers who did not choose a city.

**Output**

```text
 customer_id |     full_name      |   city    | bookings | tickets | total_spent 
-------------+--------------------+-----------+----------+---------+-------------
        2539 | Manav Khan         | Mumbai    |       15 |      40 |    21064.00
         250 | Meera Iyer         | Mumbai    |       15 |      39 |    20802.00
        2593 | Siddharth Krishnan | Mumbai    |       13 |      35 |    20150.00
         826 | Gauri Sinha        | Mumbai    |       13 |      35 |    19354.00
         739 | Manav Sharma       | Mumbai    |       13 |      30 |    19040.00
        2396 | Zoya Bhat          | Mumbai    |       13 |      28 |    18744.00
        2871 | Rajat Chatterjee   | Mumbai    |       11 |      27 |    18730.00
        2889 | Ishaan Mukherjee   | Mumbai    |       15 |      42 |    18580.00
        1769 | Varun Srinivasan   | Mumbai    |       16 |      37 |    18394.00
         640 | Kritika Prasad     | Hyderabad |       10 |      29 |    18232.00
(10 rows)
```

---

## Q11

**Movies rated above the overall average rating.**

*Concepts:* scalar subquery in WHERE, denormalised rating columns  
*Used by:* Home page -> "Critics' picks" style shelf

```sql
SELECT title, language, avg_rating, rating_count
  FROM movies
 WHERE rating_count > 0
   AND avg_rating > (SELECT avg(avg_rating) FROM movies WHERE rating_count > 0)
 ORDER BY avg_rating DESC, rating_count DESC;
```

**Explanation.** The inner query calculates one number – the average rating of all rated movies – and the outer query lists the movies above it. Thanks to the stored rating columns on `movies`, this does not need to scan the 3,000+ rows of `reviews`.

**Output**

```text
       title       | language  | avg_rating | rating_count 
-------------------+-----------+------------+--------------
 The Quiet Orbit   | English   |        4.5 |          216
 Kaveri Nights     | Tamil     |        4.3 |          129
 The Last Monsoon  | Hindi     |        4.2 |          422
 Mysuru Express    | Kannada   |        4.2 |           63
 Starfall Protocol | English   |        4.1 |          512
 Midnight Ragas    | Malayalam |        4.1 |           92
 Little Tiger      | English   |        4.0 |          341
(7 rows)
```

---

## Q12

**Top 2 movies by revenue in each city.**

*Concepts:* CTE, window function RANK() OVER (PARTITION BY ... ORDER BY ...)  
*Used by:* Admin dashboard -> city report

```sql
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
```

**Explanation.** The CTE computes revenue per (city, movie). `RANK() OVER (PARTITION BY city ORDER BY revenue DESC)` numbers the movies inside each city separately, and the outer query keeps ranks 1 and 2. A plain `GROUP BY … LIMIT` cannot do "top 2 *per city*".

**Output**

```text
   city    | rank_in_city |       title       | tickets |  revenue   
-----------+--------------+-------------------+---------+------------
 Bengaluru |            1 | Code Red: Mumbai  |    1526 |  478212.00
 Bengaluru |            2 | Starfall Protocol |    1508 |  465588.00
 Chennai   |            1 | Starfall Protocol |     915 |  285032.00
 Chennai   |            2 | Code Red: Mumbai  |     915 |  264800.00
 Hyderabad |            1 | Code Red: Mumbai  |    1725 |  812164.00
 Hyderabad |            2 | The Last Monsoon  |    1494 |  649016.00
 Mumbai    |            1 | Code Red: Mumbai  |    2746 | 1266060.00
 Mumbai    |            2 | Starfall Protocol |    2371 | 1118846.00
 New Delhi |            1 | Starfall Protocol |    1366 |  538376.00
 New Delhi |            2 | Code Red: Mumbai  |     846 |  330768.00
 Pune      |            1 | Code Red: Mumbai  |    1017 |  301376.00
 Pune      |            2 | Starfall Protocol |     878 |  245208.00
(12 rows)
```

---

## Q13

**Daily sales for the last 7 complete days, with a running total and the change compared with the previous day.**

*Concepts:* CTE, date functions, window functions SUM() OVER and LAG()  
*Used by:* Admin dashboard -> sales trend

```sql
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
```

**Explanation.** Revenue per day for the last 7 complete days. `SUM(revenue) OVER (ORDER BY day)` adds a running total and `LAG()` reads the previous day's revenue, so the percentage change can be calculated in SQL. The Friday/Saturday jump is clearly visible.

**Output**

```text
    day     | weekday | tickets_sold |  revenue   | running_total | change_pct 
------------+---------+--------------+------------+---------------+------------
 2026-11-29 | Sun     |         3446 | 1383592.00 |    1383592.00 |           
 2026-11-30 | Mon     |         3138 | 1189618.00 |    2573210.00 |      -14.0
 2026-12-01 | Tue     |         3127 | 1177246.00 |    3750456.00 |       -1.0
 2026-12-02 | Wed     |         3314 | 1262712.00 |    5013168.00 |        7.3
 2026-12-03 | Thu     |         2826 | 1088480.00 |    6101648.00 |      -13.8
 2026-12-04 | Fri     |         4296 | 1665178.00 |    7766826.00 |       53.0
 2026-12-05 | Sat     |         6961 | 2718244.00 |   10485070.00 |       63.2
(7 rows)
```

---

## Q14

**Expansion planning: cinemas, screens and registered customers per city, including cities that have NO cinema yet.**

*Concepts:* LEFT JOIN (keeps cities without cinemas), COUNT(DISTINCT), correlated subquery in SELECT  
*Used by:* Admin -> business report

```sql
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
```

**Explanation.** The `LEFT JOIN` keeps every city, even Kolkata which has no cinema (its counts become 0). The result tells the business that Kolkata already has registered customers but no cinema – a good place to open next.

**Output**

```text
   city    |    state    | cinemas | screens | registered_customers 
-----------+-------------+---------+---------+----------------------
 Kolkata   | West Bengal |       0 |       0 |                   66
 Hyderabad | Telangana   |       1 |       2 |                  437
 New Delhi | Delhi       |       1 |       2 |                  369
 Chennai   | Tamil Nadu  |       1 |       2 |                  366
 Pune      | Maharashtra |       1 |       2 |                  341
 Mumbai    | Maharashtra |       2 |       5 |                  672
 Bengaluru | Karnataka   |       2 |       4 |                  646
(7 rows)
```

---

## Q15

**When are cinemas fullest? Average occupancy of past shows per time slot, weekdays vs weekends (used to justify the price rise in Q06).**

*Concepts:* query on a VIEW, aggregate FILTER clause, date functions, GROUP BY  
*Used by:* Admin -> pricing decisions

```sql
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
```

**Explanation.** Reads the view `v_show_occupancy` (seats sold vs. capacity for every show). The aggregate `FILTER` clause computes two averages side by side – weekdays and weekends – in one pass. Evening and weekend shows are the fullest, which is the reason for the price rise in Q06.

**Output**

```text
 show_slot | shows | weekday_occupancy_pct | weekend_occupancy_pct 
-----------+-------+-----------------------+-----------------------
 09:30     |   187 |                  27.0 |                  36.4
 13:00     |   187 |                  36.3 |                  47.2
 16:30     |   170 |                  36.0 |                  43.6
 20:00     |   170 |                  47.5 |                  56.6
(4 rows)
```

---

## Q16

**Movies Aarav has watched but not reviewed yet (the app shows a "Rate it" button for these).**

*Concepts:* EXISTS and NOT EXISTS (correlated subqueries), CTE  
*Used by:* My bookings -> "Rate the movies you watched"

```sql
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
```

**Explanation.** Two correlated subqueries: `EXISTS` checks that the customer has a confirmed booking for a show of this movie that has already ended; `NOT EXISTS` checks that there is no review yet. *My bookings* uses this to show "Rate it" buttons.

**Output**

```text
 movie_id |       title       | language 
----------+-------------------+----------
        9 | Little Tiger      | English
        3 | Starfall Protocol | English
(2 rows)
```

