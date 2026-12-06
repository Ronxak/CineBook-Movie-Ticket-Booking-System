-- =====================================================================
--  CineBook - Movie Ticket Booking System
--  File 01: Database schema (PostgreSQL 14+; developed on PostgreSQL 18)
--
--  Run:  psql -d cinebook -f DE/sql/01_schema.sql
--  The script is re-runnable: it drops the old objects first.
--
--  Sections
--    0. Clean up + extensions
--    1. Location tables      : cities, cinemas, screens, seat_types, seats
--    2. Catalogue tables     : movies, genres, movie_genres, shows
--    3. Customer side tables : customers, bookings, tickets, payments, reviews
--    4. Indexes
--    5. Triggers (rules the database enforces by itself)
--    6. Views used by the application and the reports
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. Clean up + extensions
-- ---------------------------------------------------------------------
SET client_min_messages = warning;   -- hide "does not exist, skipping" notices

DROP VIEW  IF EXISTS v_booking_summary, v_show_occupancy, v_show_details CASCADE;
DROP TABLE IF EXISTS reviews, payments, tickets, bookings, customers,
                     shows, movie_genres, genres, movies,
                     seats, seat_types, screens, cinemas, cities CASCADE;
DROP FUNCTION IF EXISTS set_show_end_time()            CASCADE;
DROP FUNCTION IF EXISTS sync_show_end_times()          CASCADE;
DROP FUNCTION IF EXISTS check_booking_window()         CASCADE;
DROP FUNCTION IF EXISTS cancel_booking_tickets()       CASCADE;
DROP FUNCTION IF EXISTS check_ticket_seat_in_screen()  CASCADE;
DROP FUNCTION IF EXISTS update_movie_rating_stats()    CASCADE;

-- btree_gist lets one EXCLUDE constraint mix "=" on an integer column
-- with "&&" (overlaps) on a time range. Used by shows.no_overlapping_shows.
CREATE EXTENSION IF NOT EXISTS btree_gist;


-- ---------------------------------------------------------------------
-- 1. Location tables
-- ---------------------------------------------------------------------

-- A city belongs to a state. Kept in its own table so that "state" is not
-- repeated for every cinema (that would be a transitive dependency).
CREATE TABLE cities (
    city_id   integer GENERATED ALWAYS AS IDENTITY,
    name      varchar(60) NOT NULL,
    state     varchar(60) NOT NULL,
    CONSTRAINT pk_cities            PRIMARY KEY (city_id),
    CONSTRAINT uq_cities_name_state UNIQUE (name, state)
);

CREATE TABLE cinemas (
    cinema_id integer GENERATED ALWAYS AS IDENTITY,
    city_id   integer      NOT NULL,
    name      varchar(100) NOT NULL,
    address   varchar(200) NOT NULL,
    CONSTRAINT pk_cinemas           PRIMARY KEY (cinema_id),
    CONSTRAINT fk_cinemas_city      FOREIGN KEY (city_id)
                                    REFERENCES cities (city_id) ON DELETE RESTRICT,
    CONSTRAINT uq_cinemas_city_name UNIQUE (city_id, name)
);

-- One cinema has many screens (1:N). Deleting a cinema deletes its screens,
-- but only if no show was ever scheduled there (shows use RESTRICT).
CREATE TABLE screens (
    screen_id     integer GENERATED ALWAYS AS IDENTITY,
    cinema_id     integer     NOT NULL,
    name          varchar(30) NOT NULL,
    screen_format varchar(5)  NOT NULL DEFAULT '2D',
    CONSTRAINT pk_screens             PRIMARY KEY (screen_id),
    CONSTRAINT fk_screens_cinema      FOREIGN KEY (cinema_id)
                                      REFERENCES cinemas (cinema_id) ON DELETE CASCADE,
    CONSTRAINT uq_screens_cinema_name UNIQUE (cinema_id, name),
    CONSTRAINT chk_screens_format     CHECK (screen_format IN ('2D', '3D', 'IMAX', '4DX'))
);

-- Lookup table: the price multiplier depends only on the seat type,
-- so it lives here and not in every seat row.
CREATE TABLE seat_types (
    seat_type        varchar(10)  NOT NULL,
    price_multiplier numeric(3,2) NOT NULL,
    description      varchar(100) NOT NULL,
    CONSTRAINT pk_seat_types            PRIMARY KEY (seat_type),
    CONSTRAINT chk_seat_types_multiplier CHECK (price_multiplier BETWEEN 1.00 AND 5.00)
);

-- Physical seats of a screen. The same seat is reused by every show
-- that plays on this screen.
CREATE TABLE seats (
    seat_id     integer GENERATED ALWAYS AS IDENTITY,
    screen_id   integer     NOT NULL,
    row_label   char(1)     NOT NULL,
    seat_number smallint    NOT NULL,
    seat_type   varchar(10) NOT NULL,
    CONSTRAINT pk_seats             PRIMARY KEY (seat_id),
    CONSTRAINT fk_seats_screen      FOREIGN KEY (screen_id)
                                    REFERENCES screens (screen_id) ON DELETE CASCADE,
    CONSTRAINT fk_seats_type        FOREIGN KEY (seat_type)
                                    REFERENCES seat_types (seat_type) ON DELETE RESTRICT,
    CONSTRAINT uq_seats_position    UNIQUE (screen_id, row_label, seat_number),
    CONSTRAINT chk_seats_row_label  CHECK (row_label BETWEEN 'A' AND 'Z'),
    CONSTRAINT chk_seats_number     CHECK (seat_number BETWEEN 1 AND 40)
);


-- ---------------------------------------------------------------------
-- 2. Catalogue tables
-- ---------------------------------------------------------------------

CREATE TABLE movies (
    movie_id     integer GENERATED ALWAYS AS IDENTITY,
    title        varchar(150) NOT NULL,
    language     varchar(30)  NOT NULL,
    duration_min smallint     NOT NULL,
    certificate  varchar(2)   NOT NULL,
    release_date date         NOT NULL,
    synopsis     text,
    -- Deliberately denormalised: a running total of the reviews table.
    -- Kept correct by trigger trg_reviews_rating_stats (section 5).
    rating_sum   integer      NOT NULL DEFAULT 0,
    rating_count integer      NOT NULL DEFAULT 0,
    -- Computed by PostgreSQL itself from the two columns above.
    avg_rating   numeric(2,1) GENERATED ALWAYS AS (
                     CASE WHEN rating_count = 0 THEN 0
                          ELSE round(rating_sum::numeric / rating_count, 1) END
                 ) STORED,
    CONSTRAINT pk_movies              PRIMARY KEY (movie_id),
    CONSTRAINT uq_movies_title_lang   UNIQUE (title, language),
    CONSTRAINT chk_movies_title       CHECK (length(trim(title)) > 0),
    CONSTRAINT chk_movies_duration    CHECK (duration_min BETWEEN 30 AND 240),
    CONSTRAINT chk_movies_certificate CHECK (certificate IN ('U', 'UA', 'A', 'S')),
    CONSTRAINT chk_movies_rating_stats CHECK (rating_count >= 0
                                          AND rating_sum BETWEEN rating_count AND 5 * rating_count)
);

CREATE TABLE genres (
    genre_id smallint GENERATED ALWAYS AS IDENTITY,
    name     varchar(30) NOT NULL,
    CONSTRAINT pk_genres      PRIMARY KEY (genre_id),
    CONSTRAINT uq_genres_name UNIQUE (name)
);

-- Junction table that resolves the M:N relationship movies <-> genres.
CREATE TABLE movie_genres (
    movie_id integer  NOT NULL,
    genre_id smallint NOT NULL,
    CONSTRAINT pk_movie_genres       PRIMARY KEY (movie_id, genre_id),
    CONSTRAINT fk_movie_genres_movie FOREIGN KEY (movie_id)
                                     REFERENCES movies (movie_id) ON DELETE CASCADE,
    CONSTRAINT fk_movie_genres_genre FOREIGN KEY (genre_id)
                                     REFERENCES genres (genre_id) ON DELETE CASCADE
);

-- A show = one movie playing on one screen at one time.
CREATE TABLE shows (
    show_id    integer GENERATED ALWAYS AS IDENTITY,
    movie_id   integer      NOT NULL,
    screen_id  integer      NOT NULL,
    starts_at  timestamptz  NOT NULL,
    -- Deliberately stored (derived from the movie's duration + 15 minutes
    -- cleaning time) so that the EXCLUDE constraint below can use it.
    -- Filled in automatically by trigger trg_shows_set_end_time.
    ends_at    timestamptz  NOT NULL,
    base_price numeric(7,2) NOT NULL,
    CONSTRAINT pk_shows            PRIMARY KEY (show_id),
    CONSTRAINT fk_shows_movie      FOREIGN KEY (movie_id)
                                   REFERENCES movies (movie_id) ON DELETE RESTRICT,
    CONSTRAINT fk_shows_screen     FOREIGN KEY (screen_id)
                                   REFERENCES screens (screen_id) ON DELETE RESTRICT,
    CONSTRAINT chk_shows_price     CHECK (base_price BETWEEN 50 AND 2000),
    CONSTRAINT chk_shows_time_order CHECK (ends_at > starts_at),
    -- Two shows on the same screen can never overlap in time.
    CONSTRAINT no_overlapping_shows EXCLUDE USING gist (
        screen_id WITH =,
        tstzrange(starts_at, ends_at) WITH &&
    )
);


-- ---------------------------------------------------------------------
-- 3. Customer side tables
-- ---------------------------------------------------------------------

CREATE TABLE customers (
    customer_id   integer GENERATED ALWAYS AS IDENTITY,
    full_name     varchar(100) NOT NULL,
    email         varchar(120) NOT NULL,
    phone         varchar(10)  NOT NULL,
    date_of_birth date         NOT NULL,
    city_id       integer,                 -- preferred city, optional
    created_at    timestamptz  NOT NULL DEFAULT now(),
    CONSTRAINT pk_customers         PRIMARY KEY (customer_id),
    CONSTRAINT fk_customers_city    FOREIGN KEY (city_id)
                                    REFERENCES cities (city_id) ON DELETE SET NULL,
    CONSTRAINT uq_customers_phone   UNIQUE (phone),
    CONSTRAINT chk_customers_name   CHECK (length(trim(full_name)) >= 2),
    CONSTRAINT chk_customers_email  CHECK (email ~* '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$'),
    CONSTRAINT chk_customers_phone  CHECK (phone ~ '^[6-9][0-9]{9}$'),
    CONSTRAINT chk_customers_dob    CHECK (date_of_birth > DATE '1900-01-01')
);
-- Email must be unique ignoring upper/lower case (A@x.com = a@x.com).
CREATE UNIQUE INDEX uq_customers_email ON customers (lower(email));

-- A booking is the "order": one customer, one show, one payment, many tickets.
CREATE TABLE bookings (
    booking_id   integer GENERATED ALWAYS AS IDENTITY,
    customer_id  integer     NOT NULL,
    show_id      integer     NOT NULL,
    status       varchar(10) NOT NULL DEFAULT 'CONFIRMED',
    booked_at    timestamptz NOT NULL DEFAULT now(),
    cancelled_at timestamptz,
    CONSTRAINT pk_bookings          PRIMARY KEY (booking_id),
    CONSTRAINT fk_bookings_customer FOREIGN KEY (customer_id)
                                    REFERENCES customers (customer_id) ON DELETE RESTRICT,
    CONSTRAINT fk_bookings_show     FOREIGN KEY (show_id)
                                    REFERENCES shows (show_id) ON DELETE RESTRICT,
    -- Needed as the target of the composite foreign key in tickets.
    CONSTRAINT uq_bookings_id_show  UNIQUE (booking_id, show_id),
    CONSTRAINT chk_bookings_status  CHECK (status IN ('CONFIRMED', 'CANCELLED')),
    -- cancelled_at is filled if and only if the booking is cancelled.
    CONSTRAINT chk_bookings_cancel_time CHECK ((status = 'CANCELLED') = (cancelled_at IS NOT NULL)),
    CONSTRAINT chk_bookings_cancel_after_booking CHECK (cancelled_at IS NULL OR cancelled_at >= booked_at)
);

-- One ticket = one seat inside one booking.
-- This table resolves the M:N relationship "bookings <-> seats"
-- (and, through bookings, "shows <-> seats").
CREATE TABLE tickets (
    ticket_id  integer GENERATED ALWAYS AS IDENTITY,
    booking_id integer      NOT NULL,
    -- Copied from bookings.show_id on purpose, so that the unique index
    -- uq_tickets_seat_per_show can stop double booking. The composite
    -- foreign key guarantees it always matches the booking's show.
    show_id    integer      NOT NULL,
    seat_id    integer      NOT NULL,
    -- Price paid for this seat at booking time (a historical fact; later
    -- price changes of the show must not change old tickets).
    price      numeric(7,2) NOT NULL,
    status     varchar(10)  NOT NULL DEFAULT 'BOOKED',
    CONSTRAINT pk_tickets         PRIMARY KEY (ticket_id),
    CONSTRAINT fk_tickets_booking FOREIGN KEY (booking_id, show_id)
                                  REFERENCES bookings (booking_id, show_id) ON DELETE CASCADE,
    CONSTRAINT fk_tickets_seat    FOREIGN KEY (seat_id)
                                  REFERENCES seats (seat_id) ON DELETE RESTRICT,
    CONSTRAINT chk_tickets_price  CHECK (price > 0),
    CONSTRAINT chk_tickets_status CHECK (status IN ('BOOKED', 'CANCELLED'))
);
-- THE double-booking guard: a seat can be BOOKED only once per show.
-- Partial index (WHERE ...) so that a cancelled seat can be sold again.
CREATE UNIQUE INDEX uq_tickets_seat_per_show
    ON tickets (show_id, seat_id)
    WHERE status = 'BOOKED';

-- Exactly one payment per booking (1:1, enforced by UNIQUE on booking_id).
CREATE TABLE payments (
    payment_id    integer GENERATED ALWAYS AS IDENTITY,
    booking_id    integer      NOT NULL,
    amount        numeric(9,2) NOT NULL,
    method        varchar(12)  NOT NULL,
    status        varchar(10)  NOT NULL DEFAULT 'SUCCESS',
    paid_at       timestamptz  NOT NULL DEFAULT now(),
    refund_amount numeric(9,2),
    refunded_at   timestamptz,
    CONSTRAINT pk_payments          PRIMARY KEY (payment_id),
    CONSTRAINT fk_payments_booking  FOREIGN KEY (booking_id)
                                    REFERENCES bookings (booking_id) ON DELETE RESTRICT,
    CONSTRAINT uq_payments_booking  UNIQUE (booking_id),
    CONSTRAINT chk_payments_amount  CHECK (amount > 0),
    CONSTRAINT chk_payments_method  CHECK (method IN ('UPI', 'CARD', 'NETBANKING', 'WALLET')),
    CONSTRAINT chk_payments_status  CHECK (status IN ('SUCCESS', 'REFUNDED')),
    CONSTRAINT chk_payments_refund_range CHECK (refund_amount IS NULL
                                            OR refund_amount BETWEEN 0 AND amount),
    -- A refund has both an amount and a time, and only refunded payments have them.
    CONSTRAINT chk_payments_refund_fields CHECK (
        (status = 'REFUNDED') = (refund_amount IS NOT NULL AND refunded_at IS NOT NULL)
        AND (refund_amount IS NULL) = (refunded_at IS NULL)
    )
);

-- A customer can review many movies and a movie gets many reviews (M:N).
-- The composite primary key allows only one review per customer per movie.
CREATE TABLE reviews (
    customer_id integer     NOT NULL,
    movie_id    integer     NOT NULL,
    rating      smallint    NOT NULL,
    comment     varchar(500),
    created_at  timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT pk_reviews          PRIMARY KEY (customer_id, movie_id),
    CONSTRAINT fk_reviews_customer FOREIGN KEY (customer_id)
                                   REFERENCES customers (customer_id) ON DELETE CASCADE,
    CONSTRAINT fk_reviews_movie    FOREIGN KEY (movie_id)
                                   REFERENCES movies (movie_id) ON DELETE CASCADE,
    CONSTRAINT chk_reviews_rating  CHECK (rating BETWEEN 1 AND 5)
);


-- ---------------------------------------------------------------------
-- 4. Indexes
--    PostgreSQL indexes primary keys and UNIQUE constraints automatically.
--    The ones below support the joins/filters the application runs most.
-- ---------------------------------------------------------------------
CREATE INDEX idx_cinemas_city        ON cinemas (city_id);
CREATE INDEX idx_shows_movie_start   ON shows (movie_id, starts_at);      -- showtimes page
CREATE INDEX idx_shows_start         ON shows (starts_at);                -- "today's shows" reports
CREATE INDEX idx_bookings_customer   ON bookings (customer_id, booked_at DESC); -- "My bookings"
CREATE INDEX idx_bookings_show       ON bookings (show_id);
CREATE INDEX idx_tickets_booking     ON tickets (booking_id);
CREATE INDEX idx_tickets_seat        ON tickets (seat_id);
CREATE INDEX idx_movie_genres_genre  ON movie_genres (genre_id);
CREATE INDEX idx_reviews_movie       ON reviews (movie_id, created_at DESC);
CREATE INDEX idx_customers_city      ON customers (city_id);


-- ---------------------------------------------------------------------
-- 5. Triggers
-- ---------------------------------------------------------------------

-- 5.1  shows.ends_at = starts_at + movie duration + 15 min cleaning time.
--      Also refuses a show that starts before the movie's release date.
CREATE FUNCTION set_show_end_time() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    v_duration smallint;
    v_release  date;
BEGIN
    SELECT duration_min, release_date
      INTO v_duration, v_release
      FROM movies
     WHERE movie_id = NEW.movie_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Movie % does not exist', NEW.movie_id
              USING ERRCODE = 'foreign_key_violation', CONSTRAINT = 'fk_shows_movie';
    END IF;

    IF NEW.starts_at::date < v_release THEN
        RAISE EXCEPTION 'Show date % is before the release date % of movie %',
                        NEW.starts_at::date, v_release, NEW.movie_id
              USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_shows_after_release';
    END IF;

    NEW.ends_at := NEW.starts_at + make_interval(mins => v_duration + 15);
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_shows_set_end_time
    BEFORE INSERT OR UPDATE OF starts_at, movie_id, ends_at ON shows
    FOR EACH ROW EXECUTE FUNCTION set_show_end_time();

-- 5.2  If a movie's running time or release date is changed, every show of
--      that movie is touched once, so trg_shows_set_end_time runs again for
--      each show: the end time is recalculated and the release date is
--      re-checked. If that makes two shows overlap (EXCLUDE) or puts a show
--      before the new release date, the whole UPDATE is rolled back.
CREATE FUNCTION sync_show_end_times() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE shows
       SET ends_at = starts_at + make_interval(mins => NEW.duration_min + 15)
     WHERE movie_id = NEW.movie_id;
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_movies_sync_show_end_times
    AFTER UPDATE OF duration_min, release_date ON movies
    FOR EACH ROW
    WHEN (OLD.duration_min IS DISTINCT FROM NEW.duration_min
       OR OLD.release_date IS DISTINCT FROM NEW.release_date)
    EXECUTE FUNCTION sync_show_end_times();

-- 5.3  A booking must be made before the show starts.
CREATE FUNCTION check_booking_window() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    v_starts_at timestamptz;
BEGIN
    SELECT starts_at INTO v_starts_at FROM shows WHERE show_id = NEW.show_id;
    IF FOUND AND NEW.booked_at >= v_starts_at THEN
        RAISE EXCEPTION 'Bookings for show % are closed (it started at %)', NEW.show_id, v_starts_at
              USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_bookings_before_show';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_bookings_check_window
    BEFORE INSERT ON bookings
    FOR EACH ROW EXECUTE FUNCTION check_booking_window();

-- 5.4  tickets.status is a copy of the booking's state (needed by the
--      partial unique index). When a booking is cancelled, its tickets are
--      cancelled too, which frees the seats. A cancelled booking cannot be
--      "un-cancelled".
CREATE FUNCTION cancel_booking_tickets() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF OLD.status = 'CANCELLED' AND NEW.status <> 'CANCELLED' THEN
        RAISE EXCEPTION 'Booking % is already cancelled and cannot be re-opened', OLD.booking_id
              USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_bookings_no_reopen';
    END IF;

    IF NEW.status = 'CANCELLED' AND OLD.status <> 'CANCELLED' THEN
        UPDATE tickets
           SET status = 'CANCELLED'
         WHERE booking_id = NEW.booking_id
           AND status = 'BOOKED';
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_bookings_cancel_tickets
    AFTER UPDATE OF status ON bookings
    FOR EACH ROW EXECUTE FUNCTION cancel_booking_tickets();

-- 5.5  The seat of a ticket must belong to the screen where the show plays.
--      (A rule across three tables, so a CHECK constraint cannot do it.)
CREATE FUNCTION check_ticket_seat_in_screen() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
          FROM shows sh
          JOIN seats s ON s.screen_id = sh.screen_id
         WHERE sh.show_id = NEW.show_id
           AND s.seat_id  = NEW.seat_id
    ) THEN
        RAISE EXCEPTION 'Seat % is not in the screen where show % is playing', NEW.seat_id, NEW.show_id
              USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_tickets_seat_in_screen';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_tickets_check_seat
    BEFORE INSERT OR UPDATE OF seat_id, show_id ON tickets
    FOR EACH ROW EXECUTE FUNCTION check_ticket_seat_in_screen();

-- 5.6  Keep movies.rating_sum / rating_count in step with the reviews table.
--      "x = x + 1" style updates are safe when two reviews arrive at the
--      same time: the second UPDATE waits for the first one's row lock and
--      then adds on top of the new value (no lost update).
CREATE FUNCTION update_movie_rating_stats() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP IN ('UPDATE', 'DELETE') THEN
        UPDATE movies
           SET rating_sum   = rating_sum - OLD.rating,
               rating_count = rating_count - 1
         WHERE movie_id = OLD.movie_id;
    END IF;

    IF TG_OP IN ('INSERT', 'UPDATE') THEN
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


-- ---------------------------------------------------------------------
-- 6. Views
-- ---------------------------------------------------------------------

-- Everything about a show in one row (used by most pages).
CREATE VIEW v_show_details AS
SELECT sh.show_id,
       sh.starts_at,
       sh.ends_at,
       sh.base_price,
       m.movie_id,
       m.title,
       m.language,
       m.certificate,
       m.duration_min,
       sc.screen_id,
       sc.name          AS screen_name,
       sc.screen_format,
       c.cinema_id,
       c.name           AS cinema_name,
       ci.city_id,
       ci.name          AS city
  FROM shows   sh
  JOIN movies  m  ON m.movie_id   = sh.movie_id
  JOIN screens sc ON sc.screen_id = sh.screen_id
  JOIN cinemas c  ON c.cinema_id  = sc.cinema_id
  JOIN cities  ci ON ci.city_id   = c.city_id;

-- Capacity vs. seats sold for every show.
CREATE VIEW v_show_occupancy AS
SELECT d.show_id,
       d.title,
       d.cinema_name,
       d.city,
       d.screen_name,
       d.starts_at,
       cap.total_seats,
       COALESCE(sold.booked_seats, 0) AS booked_seats,
       round(100.0 * COALESCE(sold.booked_seats, 0) / cap.total_seats, 1) AS occupancy_pct
  FROM v_show_details d
  JOIN (SELECT screen_id, count(*) AS total_seats
          FROM seats GROUP BY screen_id) cap
    ON cap.screen_id = d.screen_id
  LEFT JOIN (SELECT show_id, count(*) AS booked_seats
               FROM tickets WHERE status = 'BOOKED' GROUP BY show_id) sold
    ON sold.show_id = d.show_id;

-- One row per booking with the seat list, used by "My bookings" and receipts.
CREATE VIEW v_booking_summary AS
SELECT b.booking_id,
       b.customer_id,
       cu.full_name                        AS customer_name,
       b.status,
       b.booked_at,
       b.cancelled_at,
       d.show_id,
       d.title,
       d.language,
       d.certificate,
       d.cinema_name,
       d.city,
       d.screen_name,
       d.starts_at,
       count(t.ticket_id)                  AS seat_count,
       string_agg(s.row_label || s.seat_number, ', '
                  ORDER BY s.row_label, s.seat_number) AS seats,
       p.amount,
       p.method,
       p.status                            AS payment_status,
       p.refund_amount
  FROM bookings  b
  JOIN customers cu ON cu.customer_id = b.customer_id
  JOIN v_show_details d ON d.show_id  = b.show_id
  JOIN tickets   t  ON t.booking_id   = b.booking_id
  JOIN seats     s  ON s.seat_id      = t.seat_id
  LEFT JOIN payments p ON p.booking_id = b.booking_id
 GROUP BY b.booking_id, cu.full_name, d.show_id, d.title, d.language, d.certificate,
          d.cinema_name, d.city, d.screen_name, d.starts_at,
          p.amount, p.method, p.status, p.refund_amount;


-- ---------------------------------------------------------------------
-- Comments (shown by pgAdmin / \d+ in psql)
-- ---------------------------------------------------------------------
COMMENT ON TABLE  tickets IS 'One row per seat sold. Junction between bookings and seats.';
COMMENT ON COLUMN tickets.show_id IS 'Copy of bookings.show_id (kept equal by composite FK) so a unique index can block double booking.';
COMMENT ON COLUMN tickets.status  IS 'Copy of the booking state (kept in sync by trg_bookings_cancel_tickets). Used by the partial unique index.';
COMMENT ON COLUMN tickets.price   IS 'Price at the moment of booking (historical, never recalculated).';
COMMENT ON COLUMN shows.ends_at   IS 'Derived: starts_at + movie duration + 15 min. Set by trg_shows_set_end_time.';
COMMENT ON COLUMN movies.rating_sum   IS 'Denormalised: SUM(reviews.rating). Maintained by trg_reviews_rating_stats.';
COMMENT ON COLUMN movies.rating_count IS 'Denormalised: COUNT(reviews). Maintained by trg_reviews_rating_stats.';
COMMENT ON TABLE  payments IS 'Exactly one payment per booking (1:1).';
