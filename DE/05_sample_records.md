# 5. Sample records

The sample data is loaded by [`sql/02_seed.sql`](sql/02_seed.sql):

* **Hand-written master data** – 7 cities, 8 cinemas, 17 screens, 3 seat types, 13 movies, 12 genres and their links.
* **Generated data** (with `generate_series()` and a PL/pgSQL loop) – 2,112 seats, 3,000 customers, ~1,150 shows over 17 days (10 days in the past, today, 6 days ahead), ~20,000 bookings, ~46,000 tickets, one payment per booking, ~3,300 reviews.
* Dates are relative to `CURRENT_DATE`, so the app always has past shows (history, reviews, reports) **and** upcoming shows to book. `setseed()` makes the generated data the same every time.
* All generated rows go through the same constraints and triggers as real data (for example, no minor is ever booked into an *A*-certified movie, and no seat is sold twice).

Row counts after loading:

```text
  table_name  | row_count 
--------------+-----------
 cities       |         7
 cinemas      |         8
 screens      |        17
 seat_types   |         3
 seats        |      2112
 movies       |        13
 genres       |        12
 movie_genres |        29
 shows        |      1156
 customers    |      3000
 bookings     |     20507
 tickets      |     46296
 payments     |     20507
 reviews      |      3308
```

### cities

```sql
SELECT * FROM cities ORDER BY city_id;
```
```text
 city_id |   name    |    state    
---------+-----------+-------------
       1 | Mumbai    | Maharashtra
       2 | Pune      | Maharashtra
       3 | Bengaluru | Karnataka
       4 | Hyderabad | Telangana
       5 | Chennai   | Tamil Nadu
       6 | New Delhi | Delhi
       7 | Kolkata   | West Bengal
```

### cinemas

```sql
SELECT cinema_id, city_id, name, address FROM cinemas ORDER BY cinema_id;
```
```text
 cinema_id | city_id |              name               |                        address                        
-----------+---------+---------------------------------+-------------------------------------------------------
         1 |       1 | Starlight Multiplex Lower Parel | Senapati Bapat Marg, Lower Parel, Mumbai 400013
         2 |       1 | CineVista Andheri               | Link Road, Andheri West, Mumbai 400053
         3 |       2 | Moonbeam Cinemas Kothrud        | Karve Road, Kothrud, Pune 411038
         4 |       3 | Lotus Talkies Jayanagar         | 11th Main Road, Jayanagar 4th Block, Bengaluru 560011
         5 |       3 | Orion Screens Koramangala       | 80 Feet Road, Koramangala 4th Block, Bengaluru 560034
         6 |       4 | Sunrise Cinemas Hitech City     | Cyber Towers Road, Madhapur, Hyderabad 500081
         7 |       5 | Marina Picture Palace           | Radhakrishnan Salai, Mylapore, Chennai 600004
         8 |       6 | Capital Cineplex Saket          | Press Enclave Marg, Saket, New Delhi 110017
```

### screens (first 6)

```sql
SELECT * FROM screens ORDER BY screen_id LIMIT 6;
```
```text
 screen_id | cinema_id |   name   | screen_format 
-----------+-----------+----------+---------------
         1 |         1 | 4DX      | 4DX
         2 |         1 | Screen 1 | 2D
         3 |         2 | IMAX     | IMAX
         4 |         2 | Screen 1 | 2D
         5 |         2 | Screen 2 | 3D
         6 |         3 | Screen 1 | 2D
```

### seat_types

```sql
SELECT * FROM seat_types ORDER BY price_multiplier;
```
```text
 seat_type | price_multiplier |            description            
-----------+------------------+-----------------------------------
 REGULAR   |             1.00 | Standard seat in the front rows
 PREMIUM   |             1.40 | Middle rows with the best view
 RECLINER  |             2.20 | Powered recliner in the back rows
```

### seats (row A and the recliner rows of screen 1, sample)

```sql
SELECT * FROM seats WHERE screen_id = 1 AND (row_label = 'A' AND seat_number <= 3 OR row_label = 'J' AND seat_number <= 3) ORDER BY row_label, seat_number;
```
```text
 seat_id | screen_id | row_label | seat_number | seat_type 
---------+-----------+-----------+-------------+-----------
       1 |         1 | A         |           1 | REGULAR
       2 |         1 | A         |           2 | REGULAR
       3 |         1 | A         |           3 | REGULAR
```

### movies

```sql
SELECT movie_id, title, language, duration_min, certificate, release_date, rating_sum, rating_count, avg_rating FROM movies ORDER BY movie_id;
```
```text
 movie_id |         title          | language  | duration_min | certificate | release_date | rating_sum | rating_count | avg_rating 
----------+------------------------+-----------+--------------+-------------+--------------+------------+--------------+------------
        1 | The Last Monsoon       | Hindi     |          148 | UA          | 2026-11-12   |       1788 |          422 |        4.2
        2 | Code Red: Mumbai       | Hindi     |          156 | UA          | 2026-11-26   |       2104 |          542 |        3.9
        3 | Starfall Protocol      | English   |          138 | UA          | 2026-11-19   |       2105 |          512 |        4.1
        4 | Chai & Chaos           | Hindi     |          124 | U           | 2026-11-05   |       1266 |          344 |        3.7
        5 | Kaveri Nights          | Tamil     |          161 | UA          | 2026-11-24   |        556 |          129 |        4.3
        6 | Rocket Raja            | Telugu    |          172 | UA          | 2026-11-30   |        450 |          130 |        3.5
        7 | The Quiet Orbit        | English   |          117 | U           | 2026-10-29   |        967 |          216 |        4.5
        8 | Haunted Haveli Returns | Hindi     |          131 | A           | 2026-11-16   |        954 |          298 |        3.2
        9 | Little Tiger           | English   |           96 | U           | 2026-11-09   |       1357 |          341 |        4.0
       10 | Deep Blue Line         | English   |          142 | UA          | 2026-12-03   |        845 |          219 |        3.9
       11 | Mysuru Express         | Kannada   |          133 | U           | 2026-11-21   |        264 |           63 |        4.2
       12 | Midnight Ragas         | Malayalam |          128 | UA          | 2026-11-14   |        375 |           92 |        4.1
       13 | Galaxy Cricket League  | English   |          125 | U           | 2026-12-26   |          0 |            0 |        0.0
```

### genres

```sql
SELECT * FROM genres ORDER BY genre_id;
```
```text
 genre_id |    name     
----------+-------------
        1 | Action
        2 | Comedy
        3 | Drama
        4 | Thriller
        5 | Romance
        6 | Sci-Fi
        7 | Horror
        8 | Family
        9 | Animation
       10 | Mystery
       11 | Musical
       12 | Documentary
```

### movie_genres (first 8)

```sql
SELECT mg.movie_id, m.title, mg.genre_id, g.name AS genre FROM movie_genres mg JOIN movies m USING (movie_id) JOIN genres g USING (genre_id) ORDER BY mg.movie_id, mg.genre_id LIMIT 8;
```
```text
 movie_id |       title       | genre_id |  genre   
----------+-------------------+----------+----------
        1 | The Last Monsoon  |        3 | Drama
        1 | The Last Monsoon  |        5 | Romance
        2 | Code Red: Mumbai  |        1 | Action
        2 | Code Red: Mumbai  |        4 | Thriller
        3 | Starfall Protocol |        1 | Action
        3 | Starfall Protocol |        4 | Thriller
        3 | Starfall Protocol |        6 | Sci-Fi
        4 | Chai & Chaos      |        2 | Comedy
```

### shows (first 6 upcoming)

```sql
SELECT show_id, movie_id, screen_id, starts_at, ends_at, base_price FROM shows WHERE starts_at > now() ORDER BY starts_at, show_id LIMIT 6;
```
```text
 show_id | movie_id | screen_id |         starts_at         |          ends_at          | base_price 
---------+----------+-----------+---------------------------+---------------------------+------------
     683 |       10 |         1 | 2026-12-06 16:30:00+05:30 | 2026-12-06 19:07:00+05:30 |     550.00
     687 |        2 |         2 | 2026-12-06 16:30:00+05:30 | 2026-12-06 19:21:00+05:30 |     270.00
     691 |        2 |         3 | 2026-12-06 16:30:00+05:30 | 2026-12-06 19:21:00+05:30 |     490.00
     695 |        9 |         4 | 2026-12-06 16:30:00+05:30 | 2026-12-06 18:21:00+05:30 |     270.00
     699 |        4 |         5 | 2026-12-06 16:30:00+05:30 | 2026-12-06 18:49:00+05:30 |     330.00
     703 |        8 |         6 | 2026-12-06 16:30:00+05:30 | 2026-12-06 18:56:00+05:30 |     240.00
```

### customers (first 6)

```sql
SELECT customer_id, full_name, email, phone, date_of_birth, city_id FROM customers ORDER BY customer_id LIMIT 6;
```
```text
 customer_id |   full_name    |           email            |   phone    | date_of_birth | city_id 
-------------+----------------+----------------------------+------------+---------------+---------
           1 | Aarav Sharma   | aarav.sharma@example.com   | 6123456789 | 1977-01-02    |       5
           2 | Priya Nair     | priya.nair@example.com     | 7123561518 | 1985-01-03    |       1
           3 | Rohan Mehta    | rohan.mehta@example.com    | 8123666247 | 2002-04-13    |       1
           4 | Ananya Iyer    | ananya.iyer@example.com    | 9123770976 | 1989-06-26    |       2
           5 | Vikram Singh   | vikram.singh@example.com   | 6123875705 | 1998-04-01    |       5
           6 | Sneha Kulkarni | sneha.kulkarni@example.com | 7123980434 | 2006-09-20    |       3
```

### bookings (first 6, plus a cancelled one)

```sql
(SELECT * FROM bookings ORDER BY booking_id LIMIT 6) UNION ALL (SELECT * FROM bookings WHERE status = 'CANCELLED' ORDER BY booking_id LIMIT 1) ORDER BY booking_id;
```
```text
 booking_id | customer_id | show_id |  status   |            booked_at             |           cancelled_at           
------------+-------------+---------+-----------+----------------------------------+----------------------------------
          1 |         908 |       1 | CONFIRMED | 2026-11-22 11:11:09.770629+05:30 | 
          2 |        2924 |       1 | CONFIRMED | 2026-11-23 12:51:32.895344+05:30 | 
          3 |        2149 |       1 | CONFIRMED | 2026-11-24 11:09:20.540625+05:30 | 
          4 |         997 |       1 | CONFIRMED | 2026-11-26 03:04:16.860181+05:30 | 
          5 |        1417 |       1 | CONFIRMED | 2026-11-25 20:23:01.386564+05:30 | 
          6 |        1089 |       1 | CONFIRMED | 2026-11-22 10:37:46.44524+05:30  | 
         41 |        1284 |       4 | CANCELLED | 2026-11-25 12:05:11.262763+05:30 | 2026-11-26 07:11:32.656826+05:30
```

### tickets of those bookings

```sql
SELECT * FROM tickets WHERE booking_id IN (SELECT booking_id FROM bookings ORDER BY booking_id LIMIT 3) OR booking_id = (SELECT min(booking_id) FROM bookings WHERE status = 'CANCELLED') ORDER BY ticket_id;
```
```text
 ticket_id | booking_id | show_id | seat_id |  price  |  status   
-----------+------------+---------+---------+---------+-----------
         1 |          1 |       1 |       4 |  470.00 | BOOKED
         2 |          1 |       1 |       3 |  470.00 | BOOKED
         3 |          1 |       1 |       2 |  470.00 | BOOKED
         4 |          1 |       1 |       1 |  470.00 | BOOKED
         5 |          2 |       1 |      20 |  470.00 | BOOKED
         6 |          3 |       1 |      25 |  470.00 | BOOKED
         7 |          3 |       1 |      24 |  470.00 | BOOKED
        87 |         41 |       4 |      54 | 1210.00 | CANCELLED
        88 |         41 |       4 |      53 | 1210.00 | CANCELLED
```

### payments of those bookings

```sql
SELECT * FROM payments WHERE booking_id IN (SELECT booking_id FROM bookings ORDER BY booking_id LIMIT 3) OR booking_id = (SELECT min(booking_id) FROM bookings WHERE status = 'CANCELLED') ORDER BY payment_id;
```
```text
 payment_id | booking_id | amount  | method |  status  |             paid_at              | refund_amount |           refunded_at            
------------+------------+---------+--------+----------+----------------------------------+---------------+----------------------------------
          1 |          1 | 1880.00 | WALLET | SUCCESS  | 2026-11-22 11:11:09.770629+05:30 |               | 
          2 |          2 |  470.00 | UPI    | SUCCESS  | 2026-11-23 12:51:32.895344+05:30 |               | 
          3 |          3 |  940.00 | WALLET | SUCCESS  | 2026-11-24 11:09:20.540625+05:30 |               | 
         41 |         41 | 2420.00 | UPI    | REFUNDED | 2026-11-25 12:05:11.262763+05:30 |       1210.00 | 2026-11-26 07:11:32.656826+05:30
```

### reviews (5 most recent)

```sql
SELECT customer_id, movie_id, rating, comment, created_at FROM reviews ORDER BY created_at DESC LIMIT 5;
```
```text
 customer_id | movie_id | rating |                      comment                      |            created_at            
-------------+----------+--------+---------------------------------------------------+----------------------------------
        2803 |        1 |      5 | Best movie I have seen this year.                 | 2026-12-06 15:21:48.760054+05:30
         816 |        4 |      4 | Really good film, the second half drags a little. | 2026-12-06 15:21:18.101984+05:30
         722 |        4 |      3 | Average. Expected more after the trailer.         | 2026-12-06 15:20:30.895916+05:30
        1893 |        4 |      3 | Average. Expected more after the trailer.         | 2026-12-06 15:20:05.981791+05:30
        1746 |        1 |      4 |                                                   | 2026-12-06 15:19:36.991001+05:30
```

### The same data through a view: v_booking_summary (one customer)

```sql
SELECT booking_id, title, cinema_name, starts_at, seats, amount, method, status FROM v_booking_summary WHERE customer_id = 1 ORDER BY starts_at;
```
```text
 booking_id |       title       |      cinema_name      |         starts_at         |       seats        | amount  | method |  status   
------------+-------------------+-----------------------+---------------------------+--------------------+---------+--------+-----------
       8898 | Little Tiger      | Marina Picture Palace | 2026-12-01 20:00:00+05:30 | I1, I2             | 1056.00 | CARD   | CONFIRMED
      11784 | Code Red: Mumbai  | Marina Picture Palace | 2026-12-03 09:30:00+05:30 | E4, E5, E6         |  672.00 | UPI    | CONFIRMED
      13201 | Starfall Protocol | Marina Picture Palace | 2026-12-04 20:00:00+05:30 | A11, A12, A13, A14 |  960.00 | CARD   | CONFIRMED
      19727 | The Last Monsoon  | Marina Picture Palace | 2026-12-10 09:30:00+05:30 | F11, F12, F13, F14 |  896.00 | CARD   | CONFIRMED
```

