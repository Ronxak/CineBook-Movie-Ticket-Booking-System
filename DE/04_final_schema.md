# 4. Final database schema

The complete DDL is in [`sql/01_schema.sql`](sql/01_schema.sql) (tables, constraints, indexes, triggers, views). This page lists what is **actually in the database** – it was generated from PostgreSQL's own catalogue (`information_schema` and `pg_constraint`), so it matches the running database exactly.

**14 tables · 3 views · 6 triggers · 65 named constraints (plus NOT NULL on 64 columns) · 36 indexes**

Naming convention used everywhere: `pk_` primary key, `fk_` foreign key, `uq_` unique, `chk_` check, `idx_` index, `trg_` trigger, `v_` view. Because every constraint has a clear name, an error message such as *violates check constraint "chk_customers_phone"* tells you immediately which rule was broken.

## `cities`

A city and its state. Kept separate so *state* is stored once per city (3NF).

| Column | Type | Null? | Default / generated |
|---|---|---|---|
| `city_id` | integer | **NOT NULL** | identity (always) |
| `name` | varchar(60) | **NOT NULL** |  |
| `state` | varchar(60) | **NOT NULL** |  |

| Constraint | Kind | Definition |
|---|---|---|
| `pk_cities` | PRIMARY KEY | `PRIMARY KEY (city_id)` |
| `uq_cities_name_state` | UNIQUE | `UNIQUE (name, state)` |

## `cinemas`

A cinema building in a city. 1 city : N cinemas.

| Column | Type | Null? | Default / generated |
|---|---|---|---|
| `cinema_id` | integer | **NOT NULL** | identity (always) |
| `city_id` | integer | **NOT NULL** |  |
| `name` | varchar(100) | **NOT NULL** |  |
| `address` | varchar(200) | **NOT NULL** |  |

| Constraint | Kind | Definition |
|---|---|---|
| `pk_cinemas` | PRIMARY KEY | `PRIMARY KEY (cinema_id)` |
| `fk_cinemas_city` | FOREIGN KEY | `FOREIGN KEY (city_id) REFERENCES cities(city_id) ON DELETE RESTRICT` |
| `uq_cinemas_city_name` | UNIQUE | `UNIQUE (city_id, name)` |
| `idx_cinemas_city` | INDEX | `btree (city_id)` |

## `screens`

An auditorium inside a cinema. 1 cinema : N screens.

| Column | Type | Null? | Default / generated |
|---|---|---|---|
| `screen_id` | integer | **NOT NULL** | identity (always) |
| `cinema_id` | integer | **NOT NULL** |  |
| `name` | varchar(30) | **NOT NULL** |  |
| `screen_format` | varchar(5) | **NOT NULL** | '2D' |

| Constraint | Kind | Definition |
|---|---|---|
| `pk_screens` | PRIMARY KEY | `PRIMARY KEY (screen_id)` |
| `fk_screens_cinema` | FOREIGN KEY | `FOREIGN KEY (cinema_id) REFERENCES cinemas(cinema_id) ON DELETE CASCADE` |
| `uq_screens_cinema_name` | UNIQUE | `UNIQUE (cinema_id, name)` |
| `chk_screens_format` | CHECK | `CHECK (((screen_format) = ANY ((ARRAY['2D', '3D', 'IMAX', '4DX']))))` |

## `seat_types`

Lookup table: REGULAR / PREMIUM / RECLINER and their price multiplier.

| Column | Type | Null? | Default / generated |
|---|---|---|---|
| `seat_type` | varchar(10) | **NOT NULL** |  |
| `price_multiplier` | numeric(3,2) | **NOT NULL** |  |
| `description` | varchar(100) | **NOT NULL** |  |

| Constraint | Kind | Definition |
|---|---|---|
| `pk_seat_types` | PRIMARY KEY | `PRIMARY KEY (seat_type)` |
| `chk_seat_types_multiplier` | CHECK | `CHECK (((price_multiplier >= 1.00) AND (price_multiplier <= 5.00)))` |

## `seats`

Physical seats of a screen (row + number). 1 screen : N seats.

| Column | Type | Null? | Default / generated |
|---|---|---|---|
| `seat_id` | integer | **NOT NULL** | identity (always) |
| `screen_id` | integer | **NOT NULL** |  |
| `row_label` | char(1) | **NOT NULL** |  |
| `seat_number` | smallint | **NOT NULL** |  |
| `seat_type` | varchar(10) | **NOT NULL** |  |

| Constraint | Kind | Definition |
|---|---|---|
| `pk_seats` | PRIMARY KEY | `PRIMARY KEY (seat_id)` |
| `fk_seats_screen` | FOREIGN KEY | `FOREIGN KEY (screen_id) REFERENCES screens(screen_id) ON DELETE CASCADE` |
| `fk_seats_type` | FOREIGN KEY | `FOREIGN KEY (seat_type) REFERENCES seat_types(seat_type) ON DELETE RESTRICT` |
| `uq_seats_position` | UNIQUE | `UNIQUE (screen_id, row_label, seat_number)` |
| `chk_seats_number` | CHECK | `CHECK (((seat_number >= 1) AND (seat_number <= 40)))` |
| `chk_seats_row_label` | CHECK | `CHECK (((row_label >= 'A'::bpchar) AND (row_label <= 'Z'::bpchar)))` |

## `movies`

Movie catalogue. Also stores the running rating totals (deliberate denormalisation).

| Column | Type | Null? | Default / generated |
|---|---|---|---|
| `movie_id` | integer | **NOT NULL** | identity (always) |
| `title` | varchar(150) | **NOT NULL** |  |
| `language` | varchar(30) | **NOT NULL** |  |
| `duration_min` | smallint | **NOT NULL** |  |
| `certificate` | varchar(2) | **NOT NULL** |  |
| `release_date` | date | **NOT NULL** |  |
| `synopsis` | text | yes |  |
| `rating_sum` | integer | **NOT NULL** | 0 |
| `rating_count` | integer | **NOT NULL** | 0 |
| `avg_rating` | numeric(2,1) | yes | generated: ` CASE WHEN (rating_count = 0) THEN (0)::numeric ELSE round(((rating_sum)::numeric / (rating_count)::numeric), 1) END` |

| Constraint | Kind | Definition |
|---|---|---|
| `pk_movies` | PRIMARY KEY | `PRIMARY KEY (movie_id)` |
| `uq_movies_title_lang` | UNIQUE | `UNIQUE (title, language)` |
| `chk_movies_certificate` | CHECK | `CHECK (((certificate) = ANY ((ARRAY['U', 'UA', 'A', 'S']))))` |
| `chk_movies_duration` | CHECK | `CHECK (((duration_min >= 30) AND (duration_min <= 240)))` |
| `chk_movies_rating_stats` | CHECK | `CHECK (((rating_count >= 0) AND ((rating_sum >= rating_count) AND (rating_sum <= (5 * rating_count)))))` |
| `chk_movies_title` | CHECK | `CHECK ((length(TRIM(BOTH FROM title)) > 0))` |
| `trg_movies_sync_show_end_times` | TRIGGER | AFTER UPDATE OF duration_min, release_date → `sync_show_end_times()` |

## `genres`

Lookup table of genres.

| Column | Type | Null? | Default / generated |
|---|---|---|---|
| `genre_id` | smallint | **NOT NULL** | identity (always) |
| `name` | varchar(30) | **NOT NULL** |  |

| Constraint | Kind | Definition |
|---|---|---|
| `pk_genres` | PRIMARY KEY | `PRIMARY KEY (genre_id)` |
| `uq_genres_name` | UNIQUE | `UNIQUE (name)` |

## `movie_genres`

Junction table resolving the M:N relationship movies ↔ genres.

| Column | Type | Null? | Default / generated |
|---|---|---|---|
| `movie_id` | integer | **NOT NULL** |  |
| `genre_id` | smallint | **NOT NULL** |  |

| Constraint | Kind | Definition |
|---|---|---|
| `pk_movie_genres` | PRIMARY KEY | `PRIMARY KEY (movie_id, genre_id)` |
| `fk_movie_genres_genre` | FOREIGN KEY | `FOREIGN KEY (genre_id) REFERENCES genres(genre_id) ON DELETE CASCADE` |
| `fk_movie_genres_movie` | FOREIGN KEY | `FOREIGN KEY (movie_id) REFERENCES movies(movie_id) ON DELETE CASCADE` |
| `idx_movie_genres_genre` | INDEX | `btree (genre_id)` |

## `shows`

One movie on one screen at one time. Two shows on the same screen can never overlap (EXCLUDE).

| Column | Type | Null? | Default / generated |
|---|---|---|---|
| `show_id` | integer | **NOT NULL** | identity (always) |
| `movie_id` | integer | **NOT NULL** |  |
| `screen_id` | integer | **NOT NULL** |  |
| `starts_at` | timestamptz | **NOT NULL** |  |
| `ends_at` | timestamptz | **NOT NULL** |  |
| `base_price` | numeric(7,2) | **NOT NULL** |  |

| Constraint | Kind | Definition |
|---|---|---|
| `pk_shows` | PRIMARY KEY | `PRIMARY KEY (show_id)` |
| `fk_shows_movie` | FOREIGN KEY | `FOREIGN KEY (movie_id) REFERENCES movies(movie_id) ON DELETE RESTRICT` |
| `fk_shows_screen` | FOREIGN KEY | `FOREIGN KEY (screen_id) REFERENCES screens(screen_id) ON DELETE RESTRICT` |
| `no_overlapping_shows` | EXCLUDE | `EXCLUDE USING gist (screen_id WITH =, tstzrange(starts_at, ends_at) WITH &&)` |
| `chk_shows_price` | CHECK | `CHECK (((base_price >= (50)) AND (base_price <= (2000))))` |
| `chk_shows_time_order` | CHECK | `CHECK ((ends_at > starts_at))` |
| `idx_shows_movie_start` | INDEX | `btree (movie_id, starts_at)` |
| `idx_shows_start` | INDEX | `btree (starts_at)` |
| `trg_shows_set_end_time` | TRIGGER | BEFORE INSERT OR UPDATE OF starts_at, movie_id, ends_at → `set_show_end_time()` |

## `customers`

Registered users of the app.

| Column | Type | Null? | Default / generated |
|---|---|---|---|
| `customer_id` | integer | **NOT NULL** | identity (always) |
| `full_name` | varchar(100) | **NOT NULL** |  |
| `email` | varchar(120) | **NOT NULL** |  |
| `phone` | varchar(10) | **NOT NULL** |  |
| `date_of_birth` | date | **NOT NULL** |  |
| `city_id` | integer | yes |  |
| `created_at` | timestamptz | **NOT NULL** | now() |

| Constraint | Kind | Definition |
|---|---|---|
| `pk_customers` | PRIMARY KEY | `PRIMARY KEY (customer_id)` |
| `fk_customers_city` | FOREIGN KEY | `FOREIGN KEY (city_id) REFERENCES cities(city_id) ON DELETE SET NULL` |
| `uq_customers_phone` | UNIQUE | `UNIQUE (phone)` |
| `chk_customers_dob` | CHECK | `CHECK ((date_of_birth > '1900-01-01'::date))` |
| `chk_customers_email` | CHECK | `CHECK (((email) ~* '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$'))` |
| `chk_customers_name` | CHECK | `CHECK ((length(TRIM(BOTH FROM full_name)) >= 2))` |
| `chk_customers_phone` | CHECK | `CHECK (((phone) ~ '^[6-9][0-9]{9}$'))` |
| `idx_customers_city` | INDEX | `btree (city_id)` |
| `uq_customers_email` | INDEX | `btree (lower((email)))` |

## `bookings`

An order: one customer, one show, one payment, one or more tickets.

| Column | Type | Null? | Default / generated |
|---|---|---|---|
| `booking_id` | integer | **NOT NULL** | identity (always) |
| `customer_id` | integer | **NOT NULL** |  |
| `show_id` | integer | **NOT NULL** |  |
| `status` | varchar(10) | **NOT NULL** | 'CONFIRMED' |
| `booked_at` | timestamptz | **NOT NULL** | now() |
| `cancelled_at` | timestamptz | yes |  |

| Constraint | Kind | Definition |
|---|---|---|
| `pk_bookings` | PRIMARY KEY | `PRIMARY KEY (booking_id)` |
| `fk_bookings_customer` | FOREIGN KEY | `FOREIGN KEY (customer_id) REFERENCES customers(customer_id) ON DELETE RESTRICT` |
| `fk_bookings_show` | FOREIGN KEY | `FOREIGN KEY (show_id) REFERENCES shows(show_id) ON DELETE RESTRICT` |
| `uq_bookings_id_show` | UNIQUE | `UNIQUE (booking_id, show_id)` |
| `chk_bookings_cancel_after_booking` | CHECK | `CHECK (((cancelled_at IS NULL) OR (cancelled_at >= booked_at)))` |
| `chk_bookings_cancel_time` | CHECK | `CHECK ((((status) = 'CANCELLED') = (cancelled_at IS NOT NULL)))` |
| `chk_bookings_status` | CHECK | `CHECK (((status) = ANY ((ARRAY['CONFIRMED', 'CANCELLED']))))` |
| `idx_bookings_customer` | INDEX | `btree (customer_id, booked_at DESC)` |
| `idx_bookings_show` | INDEX | `btree (show_id)` |
| `trg_bookings_cancel_tickets` | TRIGGER | AFTER UPDATE OF status → `cancel_booking_tickets()` |
| `trg_bookings_check_window` | TRIGGER | BEFORE INSERT → `check_booking_window()` |

## `tickets`

One seat in one booking – junction table resolving bookings ↔ seats (and shows ↔ seats). Holds the double-booking guard.

| Column | Type | Null? | Default / generated |
|---|---|---|---|
| `ticket_id` | integer | **NOT NULL** | identity (always) |
| `booking_id` | integer | **NOT NULL** |  |
| `show_id` | integer | **NOT NULL** |  |
| `seat_id` | integer | **NOT NULL** |  |
| `price` | numeric(7,2) | **NOT NULL** |  |
| `status` | varchar(10) | **NOT NULL** | 'BOOKED' |

| Constraint | Kind | Definition |
|---|---|---|
| `pk_tickets` | PRIMARY KEY | `PRIMARY KEY (ticket_id)` |
| `fk_tickets_booking` | FOREIGN KEY | `FOREIGN KEY (booking_id, show_id) REFERENCES bookings(booking_id, show_id) ON DELETE CASCADE` |
| `fk_tickets_seat` | FOREIGN KEY | `FOREIGN KEY (seat_id) REFERENCES seats(seat_id) ON DELETE RESTRICT` |
| `chk_tickets_price` | CHECK | `CHECK ((price > (0)))` |
| `chk_tickets_status` | CHECK | `CHECK (((status) = ANY ((ARRAY['BOOKED', 'CANCELLED']))))` |
| `idx_tickets_booking` | INDEX | `btree (booking_id)` |
| `idx_tickets_seat` | INDEX | `btree (seat_id)` |
| `uq_tickets_seat_per_show` | INDEX | `btree (show_id, seat_id) WHERE ((status) = 'BOOKED')` |
| `trg_tickets_check_seat` | TRIGGER | BEFORE INSERT OR UPDATE OF seat_id, show_id → `check_ticket_seat_in_screen()` |

## `payments`

Exactly one payment per booking (1:1). Refund details live here.

| Column | Type | Null? | Default / generated |
|---|---|---|---|
| `payment_id` | integer | **NOT NULL** | identity (always) |
| `booking_id` | integer | **NOT NULL** |  |
| `amount` | numeric(9,2) | **NOT NULL** |  |
| `method` | varchar(12) | **NOT NULL** |  |
| `status` | varchar(10) | **NOT NULL** | 'SUCCESS' |
| `paid_at` | timestamptz | **NOT NULL** | now() |
| `refund_amount` | numeric(9,2) | yes |  |
| `refunded_at` | timestamptz | yes |  |

| Constraint | Kind | Definition |
|---|---|---|
| `pk_payments` | PRIMARY KEY | `PRIMARY KEY (payment_id)` |
| `fk_payments_booking` | FOREIGN KEY | `FOREIGN KEY (booking_id) REFERENCES bookings(booking_id) ON DELETE RESTRICT` |
| `uq_payments_booking` | UNIQUE | `UNIQUE (booking_id)` |
| `chk_payments_amount` | CHECK | `CHECK ((amount > (0)))` |
| `chk_payments_method` | CHECK | `CHECK (((method) = ANY ((ARRAY['UPI', 'CARD', 'NETBANKING', 'WALLET']))))` |
| `chk_payments_refund_fields` | CHECK | `CHECK (((((status) = 'REFUNDED') = ((refund_amount IS NOT NULL) AND (refunded_at IS NOT NULL))) AND ((refund_amount IS NULL) = (refunded_at IS NULL))))` |
| `chk_payments_refund_range` | CHECK | `CHECK (((refund_amount IS NULL) OR ((refund_amount >= (0)) AND (refund_amount <= amount))))` |
| `chk_payments_status` | CHECK | `CHECK (((status) = ANY ((ARRAY['SUCCESS', 'REFUNDED']))))` |

## `reviews`

Rating + comment. Junction table resolving the M:N relationship customers ↔ movies.

| Column | Type | Null? | Default / generated |
|---|---|---|---|
| `customer_id` | integer | **NOT NULL** |  |
| `movie_id` | integer | **NOT NULL** |  |
| `rating` | smallint | **NOT NULL** |  |
| `comment` | varchar(500) | yes |  |
| `created_at` | timestamptz | **NOT NULL** | now() |

| Constraint | Kind | Definition |
|---|---|---|
| `pk_reviews` | PRIMARY KEY | `PRIMARY KEY (customer_id, movie_id)` |
| `fk_reviews_customer` | FOREIGN KEY | `FOREIGN KEY (customer_id) REFERENCES customers(customer_id) ON DELETE CASCADE` |
| `fk_reviews_movie` | FOREIGN KEY | `FOREIGN KEY (movie_id) REFERENCES movies(movie_id) ON DELETE CASCADE` |
| `chk_reviews_rating` | CHECK | `CHECK (((rating >= 1) AND (rating <= 5)))` |
| `idx_reviews_movie` | INDEX | `btree (movie_id, created_at DESC)` |
| `trg_reviews_rating_stats` | TRIGGER | AFTER INSERT OR DELETE OR UPDATE OF rating, movie_id → `update_movie_rating_stats()` |

## Views

| View | What it gives |
|---|---|
| `v_show_details` | One row per show with movie, screen, cinema and city already joined (used by most pages). |
| `v_show_occupancy` | Total seats, seats sold and occupancy % for every show (dashboard, Q15). |
| `v_booking_summary` | One row per booking with the seat list (`A5, A6`), amount and payment status (*My bookings*, receipts). |

## Triggers (rules the database enforces by itself)

| Trigger | Table / event | What it does |
|---|---|---|
| `trg_shows_set_end_time` | shows, BEFORE INSERT/UPDATE | Sets `ends_at = starts_at + duration + 15 min`; refuses a show before the release date. |
| `trg_movies_sync_show_end_times` | movies, AFTER UPDATE OF duration_min, release_date | Re-checks every show of the movie: new `ends_at` (the EXCLUDE constraint re-checks overlaps) and no show before the new release date. |
| `trg_bookings_check_window` | bookings, BEFORE INSERT | A booking must be made before the show starts. |
| `trg_bookings_cancel_tickets` | bookings, AFTER UPDATE OF status | Cancelling a booking cancels its tickets (frees the seats); a cancelled booking cannot be re-opened. |
| `trg_tickets_check_seat` | tickets, BEFORE INSERT/UPDATE | The seat must belong to the screen where the show is playing. |
| `trg_reviews_rating_stats` | reviews, AFTER INSERT/UPDATE/DELETE | Keeps `movies.rating_sum` / `rating_count` equal to the reviews table. |

