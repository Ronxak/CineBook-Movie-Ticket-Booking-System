-- =====================================================================
--  CineBook - File 02: Sample data
--
--  Run after 01_schema.sql:   psql -d cinebook -f DE/sql/02_seed.sql
--
--  Part A is written by hand (cities, cinemas, screens, movies, genres...).
--  Part B is generated with generate_series() and a PL/pgSQL loop so the
--  database has a realistic amount of data (about 3,000 customers,
--  1,100+ shows, ~14,000 bookings, ~35,000 tickets) for reports and
--  indexing tests.
--
--  Dates are relative to CURRENT_DATE: there are always past shows
--  (with history, reviews and reports) and upcoming shows to book.
--  setseed() makes the "random" data identical on every run.
-- =====================================================================
SET client_min_messages = warning;
SET TIME ZONE 'Asia/Kolkata';

BEGIN;

-- Fixed seed for random(): the generated data is the same on every run.
DO $$ BEGIN PERFORM setseed(0.2026); END $$;

-- =====================================================================
-- PART A - hand-written master data
-- =====================================================================

INSERT INTO cities (name, state) VALUES
    ('Mumbai',    'Maharashtra'),
    ('Pune',      'Maharashtra'),
    ('Bengaluru', 'Karnataka'),
    ('Hyderabad', 'Telangana'),
    ('Chennai',   'Tamil Nadu'),
    ('New Delhi', 'Delhi'),
    ('Kolkata',   'West Bengal');      -- no cinema yet (used by a LEFT JOIN query)

INSERT INTO cinemas (city_id, name, address)
SELECT c.city_id, v.name, v.address
  FROM (VALUES
        ('Mumbai',    'CineVista Andheri',              'Link Road, Andheri West, Mumbai 400053'),
        ('Mumbai',    'Starlight Multiplex Lower Parel','Senapati Bapat Marg, Lower Parel, Mumbai 400013'),
        ('Pune',      'Moonbeam Cinemas Kothrud',       'Karve Road, Kothrud, Pune 411038'),
        ('Bengaluru', 'Orion Screens Koramangala',      '80 Feet Road, Koramangala 4th Block, Bengaluru 560034'),
        ('Bengaluru', 'Lotus Talkies Jayanagar',        '11th Main Road, Jayanagar 4th Block, Bengaluru 560011'),
        ('Hyderabad', 'Sunrise Cinemas Hitech City',    'Cyber Towers Road, Madhapur, Hyderabad 500081'),
        ('Chennai',   'Marina Picture Palace',          'Radhakrishnan Salai, Mylapore, Chennai 600004'),
        ('New Delhi', 'Capital Cineplex Saket',         'Press Enclave Marg, Saket, New Delhi 110017')
       ) AS v (city, name, address)
  JOIN cities c ON c.name = v.city;

-- Screen layouts: number of rows and seats per row.
CREATE TEMP TABLE tmp_screen_layout (cinema text, screen text, format text, row_count int, seats_per_row int);
INSERT INTO tmp_screen_layout VALUES
    ('CineVista Andheri',               'Screen 1',  '2D',   10, 14),
    ('CineVista Andheri',               'Screen 2',  '3D',    8, 12),
    ('CineVista Andheri',               'IMAX',      'IMAX', 12, 16),
    ('Starlight Multiplex Lower Parel', 'Screen 1',  '2D',    9, 12),
    ('Starlight Multiplex Lower Parel', '4DX',       '4DX',   6, 10),
    ('Moonbeam Cinemas Kothrud',        'Screen 1',  '2D',   10, 12),
    ('Moonbeam Cinemas Kothrud',        'Screen 2',  '2D',    8, 10),
    ('Orion Screens Koramangala',       'Screen 1',  '2D',   10, 14),
    ('Orion Screens Koramangala',       'Screen 2',  '3D',    9, 12),
    ('Orion Screens Koramangala',       'Screen 3',  '2D',    8, 12),
    ('Lotus Talkies Jayanagar',         'Main Hall', '2D',   12, 16),
    ('Sunrise Cinemas Hitech City',     'Screen 1',  '2D',   10, 14),
    ('Sunrise Cinemas Hitech City',     'IMAX',      'IMAX', 11, 16),
    ('Marina Picture Palace',           'Screen 1',  '2D',   10, 14),
    ('Marina Picture Palace',           'Screen 2',  '2D',    8, 12),
    ('Capital Cineplex Saket',          'Screen 1',  '2D',   10, 12),
    ('Capital Cineplex Saket',          'Screen 2',  '3D',    9, 12);

INSERT INTO screens (cinema_id, name, screen_format)
SELECT c.cinema_id, l.screen, l.format
  FROM tmp_screen_layout l
  JOIN cinemas c ON c.name = l.cinema
 ORDER BY c.cinema_id, l.screen;

INSERT INTO seat_types (seat_type, price_multiplier, description) VALUES
    ('REGULAR',  1.00, 'Standard seat in the front rows'),
    ('PREMIUM',  1.40, 'Middle rows with the best view'),
    ('RECLINER', 2.20, 'Powered recliner in the back rows');

-- Seats: row A is closest to the screen. Back row(s) are recliners,
-- the middle block is premium and the front block is regular.
INSERT INTO seats (screen_id, row_label, seat_number, seat_type)
SELECT sc.screen_id,
       chr(64 + r)  AS row_label,             -- 1 -> 'A', 2 -> 'B' ...
       n            AS seat_number,
       CASE WHEN r > l.row_count - CASE WHEN l.row_count >= 9 THEN 2 ELSE 1 END THEN 'RECLINER'
            WHEN r > ceil(l.row_count * 0.4)                                  THEN 'PREMIUM'
            ELSE 'REGULAR'
       END          AS seat_type
  FROM tmp_screen_layout l
  JOIN cinemas c  ON c.name = l.cinema
  JOIN screens sc ON sc.cinema_id = c.cinema_id AND sc.name = l.screen
 CROSS JOIN generate_series(1, l.row_count)     AS r
 CROSS JOIN generate_series(1, l.seats_per_row) AS n
 ORDER BY sc.screen_id, r, n;

INSERT INTO genres (name) VALUES
    ('Action'), ('Comedy'), ('Drama'), ('Thriller'), ('Romance'), ('Sci-Fi'),
    ('Horror'), ('Family'), ('Animation'), ('Mystery'), ('Musical'),
    ('Documentary');                      -- no movie yet (used by a LEFT JOIN query)

INSERT INTO movies (title, language, duration_min, certificate, release_date, synopsis) VALUES
    ('The Last Monsoon',       'Hindi',     148, 'UA', CURRENT_DATE - 24,
     'A retired fisherman and his estranged daughter sail out one last time before the monsoon closes the sea.'),
    ('Code Red: Mumbai',       'Hindi',     156, 'UA', CURRENT_DATE - 10,
     'A cyber-crime officer has six hours to stop a blackout that would shut down the whole city.'),
    ('Starfall Protocol',      'English',   138, 'UA', CURRENT_DATE - 17,
     'When a satellite starts falling towards Earth, a young engineer discovers it was never meant to come down by accident.'),
    ('Chai & Chaos',           'Hindi',     124, 'U',  CURRENT_DATE - 31,
     'Three friends open a tea stall outside a college and accidentally become the most talked-about startup in town.'),
    ('Kaveri Nights',          'Tamil',     161, 'UA', CURRENT_DATE - 12,
     'A night-shift taxi driver in Chennai becomes the only witness to a crime nobody wants solved.'),
    ('Rocket Raja',            'Telugu',    172, 'UA', CURRENT_DATE - 6,
     'A small-town mechanic builds a rocket for a school science fair and ends up racing a billionaire to the Moon.'),
    ('The Quiet Orbit',        'English',   117, 'U',  CURRENT_DATE - 38,
     'An astronaut on a long mission learns sign language to talk to the only other person on the space station.'),
    ('Haunted Haveli Returns', 'Hindi',     131, 'A',  CURRENT_DATE - 20,
     'A family inherits a palace in Rajasthan and finds out the previous owners never really left.'),
    ('Little Tiger',           'English',    96, 'U',  CURRENT_DATE - 27,
     'An animated story of a tiger cub who gets lost in the Sundarbans and makes friends with a fishing cat.'),
    ('Deep Blue Line',         'English',   142, 'UA', CURRENT_DATE - 3,
     'A navy diver investigates the disappearance of a research submarine off the Andaman coast.'),
    ('Mysuru Express',         'Kannada',   133, 'U',  CURRENT_DATE - 15,
     'Strangers on an overnight train help an old man reach his granddaughter''s wedding on time.'),
    ('Midnight Ragas',         'Malayalam', 128, 'UA', CURRENT_DATE - 22,
     'A classical singer and a rock guitarist are forced to share a rehearsal room for one summer.'),
    ('Galaxy Cricket League',  'English',   125, 'U',  CURRENT_DATE + 20,
     'Earth''s cricket team is invited to an interplanetary tournament, and the aliens do not know the rules.');

INSERT INTO movie_genres (movie_id, genre_id)
SELECT m.movie_id, g.genre_id
  FROM (VALUES
        ('The Last Monsoon', 'Drama'),        ('The Last Monsoon', 'Romance'),
        ('Code Red: Mumbai', 'Action'),       ('Code Red: Mumbai', 'Thriller'),
        ('Starfall Protocol', 'Sci-Fi'),      ('Starfall Protocol', 'Action'),
        ('Starfall Protocol', 'Thriller'),
        ('Chai & Chaos', 'Comedy'),           ('Chai & Chaos', 'Family'),
        ('Kaveri Nights', 'Drama'),           ('Kaveri Nights', 'Thriller'),
        ('Kaveri Nights', 'Mystery'),
        ('Rocket Raja', 'Action'),            ('Rocket Raja', 'Comedy'),
        ('The Quiet Orbit', 'Sci-Fi'),        ('The Quiet Orbit', 'Drama'),
        ('Haunted Haveli Returns', 'Horror'), ('Haunted Haveli Returns', 'Comedy'),
        ('Little Tiger', 'Animation'),        ('Little Tiger', 'Family'),
        ('Deep Blue Line', 'Thriller'),       ('Deep Blue Line', 'Mystery'),
        ('Mysuru Express', 'Drama'),          ('Mysuru Express', 'Family'),
        ('Midnight Ragas', 'Romance'),        ('Midnight Ragas', 'Musical'),
        ('Galaxy Cricket League', 'Animation'), ('Galaxy Cricket League', 'Comedy'),
        ('Galaxy Cricket League', 'Family')
       ) AS v (title, genre)
  JOIN movies m ON m.title = v.title
  JOIN genres g ON g.name  = v.genre;


-- =====================================================================
-- PART B - generated data
-- =====================================================================

-- Helper data used only while seeding (temporary tables disappear at the
-- end of the session).
--   hype    : how popular the movie is (affects how full its shows are)
--   quality : average rating viewers give it
CREATE TEMP TABLE tmp_movie_profile (title text, hype numeric, quality numeric);
INSERT INTO tmp_movie_profile VALUES
    ('The Last Monsoon',       1.00, 4.3),
    ('Code Red: Mumbai',       1.30, 3.9),
    ('Starfall Protocol',      1.20, 4.1),
    ('Chai & Chaos',           0.90, 3.7),
    ('Kaveri Nights',          1.00, 4.4),
    ('Rocket Raja',            1.25, 3.5),
    ('The Quiet Orbit',        0.60, 4.6),
    ('Haunted Haveli Returns', 0.80, 3.2),
    ('Little Tiger',           0.70, 4.0),
    ('Deep Blue Line',         1.10, 3.8),
    ('Mysuru Express',         0.75, 4.2),
    ('Midnight Ragas',         0.65, 4.0),
    ('Galaxy Cricket League',  1.00, 4.0);

-- Which languages each city's cinemas play.
CREATE TEMP TABLE tmp_city_language (city text, language text);
INSERT INTO tmp_city_language
SELECT c.name, l.language
  FROM cities c
 CROSS JOIN (VALUES ('Hindi'), ('English')) AS l (language)
 WHERE c.name <> 'Chennai' OR l.language = 'English'
UNION ALL
SELECT * FROM (VALUES
    ('Chennai', 'Tamil'),     ('Chennai', 'Telugu'),    ('Chennai', 'Malayalam'), ('Chennai', 'Hindi'),
    ('Bengaluru', 'Kannada'), ('Bengaluru', 'Tamil'),   ('Bengaluru', 'Telugu'),  ('Bengaluru', 'Malayalam'),
    ('Hyderabad', 'Telugu')
) AS extra (city, language);

-- B1. Customers: 60 first names x 50 surnames = 3,000 unique people.
INSERT INTO customers (full_name, email, phone, date_of_birth, city_id, created_at)
SELECT f.name || ' ' || l.name,
       lower(f.name || '.' || l.name) || '@example.com',
       ((6 + i % 4) * 1000000000::bigint + 123456789 + i * 104729)::text,  -- unique 10-digit mobile
       DATE '1966-01-01' + floor(random() * (DATE '2011-06-30' - DATE '1966-01-01'))::int,
       (SELECT city_id FROM cities WHERE name = CASE
            WHEN w < 0.22 THEN 'Mumbai'    WHEN w < 0.34 THEN 'Pune'
            WHEN w < 0.56 THEN 'Bengaluru' WHEN w < 0.70 THEN 'Hyderabad'
            WHEN w < 0.82 THEN 'Chennai'   WHEN w < 0.94 THEN 'New Delhi'
            WHEN w < 0.96 THEN 'Kolkata'   ELSE NULL END),
       now() - make_interval(days => 30 + floor(random() * 500)::int)
  FROM (SELECT i, random() AS w FROM generate_series(0, 2999) AS i) AS gen
  JOIN unnest(ARRAY[
        'Aarav','Priya','Rohan','Ananya','Vikram','Sneha','Arjun','Kavya','Ishaan','Meera',
        'Rahul','Neha','Siddharth','Pooja','Karan','Diya','Aditya','Riya','Manav','Tanvi',
        'Harsh','Nisha','Kabir','Aisha','Yash','Shreya','Dev','Simran','Varun','Anjali',
        'Nikhil','Divya','Aman','Sana','Rohit','Pallavi','Akash','Ira','Sameer','Kritika',
        'Vivek','Lakshmi','Arnav','Fatima','Pranav','Gauri','Tushar','Nandini','Omkar','Swati',
        'Rajat','Mitali','Farhan','Bhavna','Abhishek','Zoya','Suresh','Revathi','Gautam','Hema'
       ]) WITH ORDINALITY AS f (name, pos) ON f.pos = gen.i % 60 + 1
  JOIN unnest(ARRAY[
        'Sharma','Nair','Mehta','Iyer','Singh','Kulkarni','Reddy','Menon','Gupta','Joshi',
        'Verma','Patil','Rao','Desai','Malhotra','Banerjee','Kumar','Chatterjee','Shah','Deshpande',
        'Pillai','Agarwal','Bose','Kapoor','Naidu','Hegde','Saxena','Mishra','Pandey','Jain',
        'Khan','Fernandes','Pereira','Gill','Bhat','Krishnan','Mukherjee','Chopra','Sinha','Thakur',
        'Shetty','Dutta','Rajan','Ghosh','Yadav','Qureshi','Naik','Srinivasan','Sethi','Prasad'
       ]) WITH ORDINALITY AS l (name, pos) ON l.pos = (gen.i / 60 + gen.i) % 50 + 1
 ORDER BY gen.i;

-- B2. Shows: every screen, 4 shows a day, from 10 days ago to 6 days ahead.
--     Each slot gets a movie that is running on that date and is in a
--     language the city plays (weighted random pick by popularity).
--     DISTINCT ON keeps one movie per (day, screen, slot): the candidate
--     with the highest weighted random score.
INSERT INTO shows (movie_id, screen_id, starts_at, base_price)
SELECT DISTINCT ON (d, sc.screen_id, t.slot)
       m.movie_id,
       sc.screen_id,
       d::date + t.slot,
       (CASE sc.screen_format WHEN '2D' THEN 200 WHEN '3D' THEN 260
                              WHEN 'IMAX' THEN 420 ELSE 480 END)
       + CASE WHEN t.slot = TIME '09:30' THEN -40 WHEN t.slot = TIME '20:00' THEN 40 ELSE 0 END
       + CASE WHEN extract(isodow FROM d) IN (6, 7) THEN 40 ELSE 0 END
       + CASE WHEN ci.name IN ('Mumbai', 'New Delhi') THEN 30 ELSE 0 END
  FROM screens sc
  JOIN cinemas c  ON c.cinema_id = sc.cinema_id
  JOIN cities  ci ON ci.city_id  = c.city_id
 CROSS JOIN generate_series(CURRENT_DATE - 10, CURRENT_DATE + 6, interval '1 day') AS d
 CROSS JOIN (VALUES (TIME '09:30'), (TIME '13:00'), (TIME '16:30'), (TIME '20:00')) AS t (slot)
  JOIN movies m             ON d::date BETWEEN m.release_date AND m.release_date + 34  -- 5-week run
  JOIN tmp_movie_profile p  ON p.title = m.title
  JOIN tmp_city_language cl ON cl.language = m.language AND cl.city = ci.name
 ORDER BY d, sc.screen_id, t.slot,
          random() ^ (1.0 / p.hype) DESC;                -- weighted random choice

-- B3. Bookings, tickets and payments.
--     For every show we walk through the seats row by row; at each free
--     seat a group of 1-4 friends may start a booking. Busier for popular
--     movies, evenings and weekends; future shows are still filling up.
CREATE TEMP TABLE tmp_customer_pool AS
SELECT city_id,
       array_agg(customer_id ORDER BY customer_id) AS ids,
       array_agg(customer_id ORDER BY customer_id)
           FILTER (WHERE date_of_birth <= CURRENT_DATE - interval '18 years') AS adult_ids
  FROM customers
 WHERE city_id IS NOT NULL
 GROUP BY city_id;

DO $$
DECLARE
    sh           record;
    seat_row     record;
    v_all        int[];
    v_all_adults int[];
    v_pool       int[];
    v_fill       numeric;
    v_p_start    numeric;
    v_days_ahead numeric;
    v_n          int;
    v_i          int;
    v_size       int;
    v_seat_ids   int[];
    v_customer   int;
    v_booking    int;
    v_booked_at  timestamptz;
    v_cancel_at  timestamptz;
    v_latest_cancel timestamptz;
    v_amount     numeric;
    v_method     text;
    v_roll       float8;
BEGIN
    SELECT array_agg(customer_id ORDER BY customer_id),
           array_agg(customer_id ORDER BY customer_id)
               FILTER (WHERE date_of_birth <= CURRENT_DATE - interval '18 years')
      INTO v_all, v_all_adults
      FROM customers;

    FOR sh IN
        SELECT s.show_id, s.screen_id, s.starts_at, s.base_price,
               m.certificate, p.hype, c.city_id,
               extract(hour FROM s.starts_at) AS start_hour
          FROM shows s
          JOIN movies m   ON m.movie_id   = s.movie_id
          JOIN tmp_movie_profile p ON p.title = m.title
          JOIN screens sc ON sc.screen_id = s.screen_id
          JOIN cinemas c  ON c.cinema_id  = sc.cinema_id
         ORDER BY s.show_id
    LOOP
        -- 1) how full should this show be?
        IF sh.starts_at < now() THEN
            v_fill := 0.05 + 0.25 * sh.hype + 0.12 * random()
                      + CASE WHEN sh.start_hour >= 20 THEN 0.10
                             WHEN sh.start_hour < 10  THEN -0.08 ELSE 0 END
                      + CASE WHEN extract(isodow FROM sh.starts_at) IN (6, 7) THEN 0.08 ELSE 0 END;
        ELSE
            v_days_ahead := extract(epoch FROM sh.starts_at - now()) / 86400.0;
            v_fill := (0.06 + 0.22 * sh.hype) * greatest(0.15, 1 - v_days_ahead / 7.0)
                      + 0.04 * random();
        END IF;
        v_fill    := least(greatest(v_fill, 0.02), 0.80);
        v_p_start := least(1.0, v_fill / (2.4 * (1 - v_fill)));

        -- 2) who books? mostly people from the same city (adults only for 'A' movies)
        SELECT CASE WHEN sh.certificate = 'A' THEN adult_ids ELSE ids END
          INTO v_pool
          FROM tmp_customer_pool
         WHERE city_id = sh.city_id;
        IF v_pool IS NULL THEN
            v_pool := CASE WHEN sh.certificate = 'A' THEN v_all_adults ELSE v_all END;
        END IF;

        -- 3) walk the rows
        FOR seat_row IN
            SELECT row_label, array_agg(seat_id ORDER BY seat_number) AS ids
              FROM seats
             WHERE screen_id = sh.screen_id
             GROUP BY row_label
             ORDER BY row_label
        LOOP
            v_n := array_length(seat_row.ids, 1);
            v_i := 1;
            WHILE v_i <= v_n LOOP
                IF random() >= v_p_start THEN
                    v_i := v_i + 1;               -- seat stays empty
                    CONTINUE;
                END IF;

                v_roll := random();
                v_size := CASE WHEN v_roll < 0.15 THEN 1 WHEN v_roll < 0.62 THEN 2
                               WHEN v_roll < 0.82 THEN 3 ELSE 4 END;
                v_seat_ids := seat_row.ids[v_i : least(v_i + v_size - 1, v_n)];

                IF random() < 0.85 THEN
                    v_customer := v_pool[1 + floor(random() * array_length(v_pool, 1))::int];
                ELSIF sh.certificate = 'A' THEN
                    v_customer := v_all_adults[1 + floor(random() * array_length(v_all_adults, 1))::int];
                ELSE
                    v_customer := v_all[1 + floor(random() * array_length(v_all, 1))::int];
                END IF;

                IF sh.starts_at < now() THEN
                    v_booked_at := sh.starts_at - interval '15 minutes' - (random() ^ 2) * interval '4 days';
                ELSE
                    v_booked_at := now() - random() * interval '2 days';
                END IF;

                INSERT INTO bookings (customer_id, show_id, booked_at)
                VALUES (v_customer, sh.show_id, v_booked_at)
                RETURNING booking_id INTO v_booking;

                INSERT INTO tickets (booking_id, show_id, seat_id, price)
                SELECT v_booking, sh.show_id, s.seat_id, round(sh.base_price * st.price_multiplier)
                  FROM seats s
                  JOIN seat_types st ON st.seat_type = s.seat_type
                 WHERE s.seat_id = ANY (v_seat_ids);

                v_roll   := random();
                v_method := CASE WHEN v_roll < 0.55 THEN 'UPI'    WHEN v_roll < 0.78 THEN 'CARD'
                                 WHEN v_roll < 0.92 THEN 'WALLET' ELSE 'NETBANKING' END;

                INSERT INTO payments (booking_id, amount, method, paid_at)
                SELECT v_booking, sum(price), v_method, v_booked_at
                  FROM tickets
                 WHERE booking_id = v_booking
                RETURNING amount INTO v_amount;

                -- about 4 % of bookings are cancelled (at least 2 hours before the show)
                v_latest_cancel := least(sh.starts_at - interval '2 hours', now());
                IF random() < 0.04 AND v_latest_cancel > v_booked_at THEN
                    v_cancel_at := v_booked_at + random() * (v_latest_cancel - v_booked_at);
                    UPDATE bookings
                       SET status = 'CANCELLED', cancelled_at = v_cancel_at
                     WHERE booking_id = v_booking;            -- trigger also cancels the tickets
                    UPDATE payments
                       SET status        = 'REFUNDED',
                           refunded_at   = v_cancel_at,
                           refund_amount = CASE WHEN sh.starts_at - v_cancel_at >= interval '24 hours'
                                                THEN v_amount ELSE round(v_amount * 0.5, 2) END
                     WHERE booking_id = v_booking;
                END IF;

                v_i := v_i + v_size + floor(random() * 2)::int;   -- small gap before the next group
            END LOOP;
        END LOOP;
    END LOOP;
END
$$;

-- B4. Reviews: about 30 % of people who watched a movie leave a review.
INSERT INTO reviews (customer_id, movie_id, rating, comment, created_at)
SELECT w.customer_id,
       w.movie_id,
       w.rating,
       CASE WHEN random() < 0.2 THEN NULL ELSE
           (CASE w.rating
                WHEN 5 THEN ARRAY['Absolutely loved it, worth every rupee.',
                                  'Brilliant performances and a great story.',
                                  'Watched it twice already. Must watch!',
                                  'Best movie I have seen this year.']
                WHEN 4 THEN ARRAY['Really good film, the second half drags a little.',
                                  'Great visuals and music. Enjoyed it with family.',
                                  'Solid entertainer, would recommend.',
                                  'Good story and strong acting.']
                WHEN 3 THEN ARRAY['Decent one-time watch.',
                                  'Some good moments but too long.',
                                  'Average. Expected more after the trailer.',
                                  'Okay movie, nice songs.']
                WHEN 2 THEN ARRAY['Story was very predictable.',
                                  'Too slow, I almost fell asleep.',
                                  'Not as good as people said.',
                                  'Weak script, good actors wasted.']
                ELSE        ARRAY['Waste of time and money.',
                                  'Could not sit through it.',
                                  'Very disappointing.',
                                  'Did not like it at all.']
            END)[1 + floor(random() * 4)::int]
       END,
       w.ends_at + random() * least(now() - w.ends_at, interval '3 days')
  FROM (
        SELECT x.customer_id, x.movie_id, x.ends_at,
               greatest(1, least(5, round(p.quality + (random() + random() + random() - 1.5) * 1.3)))::smallint AS rating
          FROM (
                SELECT DISTINCT ON (b.customer_id, sh.movie_id)
                       b.customer_id, sh.movie_id, sh.ends_at
                  FROM bookings b
                  JOIN shows sh ON sh.show_id = b.show_id
                 WHERE b.status = 'CONFIRMED'
                   AND sh.ends_at < now()
                 ORDER BY b.customer_id, sh.movie_id, sh.ends_at
               ) AS x
          JOIN movies m ON m.movie_id = x.movie_id
          JOIN tmp_movie_profile p ON p.title = m.title
         WHERE random() < 0.30
         ORDER BY x.customer_id, x.movie_id
       ) AS w;

COMMIT;

-- Fresh statistics for the query planner.
ANALYZE;

-- Quick summary of what was loaded.
SELECT t.table_name, t.row_count
  FROM (VALUES
        (1,  'cities',       (SELECT count(*) FROM cities)),
        (2,  'cinemas',      (SELECT count(*) FROM cinemas)),
        (3,  'screens',      (SELECT count(*) FROM screens)),
        (4,  'seat_types',   (SELECT count(*) FROM seat_types)),
        (5,  'seats',        (SELECT count(*) FROM seats)),
        (6,  'movies',       (SELECT count(*) FROM movies)),
        (7,  'genres',       (SELECT count(*) FROM genres)),
        (8,  'movie_genres', (SELECT count(*) FROM movie_genres)),
        (9,  'shows',        (SELECT count(*) FROM shows)),
        (10, 'customers',    (SELECT count(*) FROM customers)),
        (11, 'bookings',     (SELECT count(*) FROM bookings)),
        (12, 'tickets',      (SELECT count(*) FROM tickets)),
        (13, 'payments',     (SELECT count(*) FROM payments)),
        (14, 'reviews',      (SELECT count(*) FROM reviews))
       ) AS t (n, table_name, row_count)
 ORDER BY t.n;
