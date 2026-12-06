"""Admin side: dashboard numbers, managing movies (with genres) and the show schedule."""
from pathlib import Path

import psycopg

from app.db import AppError, connection, data_error, execute, friendly_error, query, query_one, transaction

SQL_DIR = Path(__file__).resolve().parents[2] / "DE" / "sql"


# --- dashboard ----------------------------------------------------------------
def kpis():
    return query_one("""
        SELECT (SELECT count(*) FROM customers)                                   AS customers,
               (SELECT count(*) FROM bookings WHERE status = 'CONFIRMED')         AS bookings,
               (SELECT count(*) FROM tickets  WHERE status = 'BOOKED')            AS tickets,
               (SELECT COALESCE(sum(price), 0) FROM tickets WHERE status = 'BOOKED') AS revenue,
               (SELECT count(*) FROM shows
                 WHERE starts_at >= CURRENT_DATE AND starts_at < CURRENT_DATE + 1) AS shows_today,
               (SELECT round(avg(occupancy_pct), 1)
                  FROM v_show_occupancy WHERE starts_at < now())                  AS avg_occupancy
    """)


def next_24h_occupancy():
    return query("""
        SELECT show_id, title, cinema_name, city, screen_name, starts_at,
               total_seats, booked_seats, occupancy_pct
          FROM v_show_occupancy
         WHERE starts_at > now()
           AND starts_at < now() + interval '24 hours'
         ORDER BY occupancy_pct DESC
         LIMIT 10
    """)


def integrity_checks():
    """Runs DE/sql/08_verify_denormalized_data.sql - every count must be 0."""
    text = (SQL_DIR / "08_verify_denormalized_data.sql").read_text()
    sql = "\n".join(line for line in text.splitlines() if not line.lstrip().startswith("\\"))
    with connection() as conn:
        return conn.execute(sql).fetchall()


# --- movies -----------------------------------------------------------------
def list_movies():
    return query("""
        SELECT m.movie_id, m.title, m.language, m.certificate, m.duration_min,
               m.release_date, m.avg_rating, m.rating_count,
               string_agg(g.name, ', ' ORDER BY g.name)                        AS genres,
               (SELECT count(*) FROM shows s WHERE s.movie_id = m.movie_id)     AS total_shows,
               (SELECT count(*) FROM shows s
                 WHERE s.movie_id = m.movie_id AND s.starts_at > now())          AS upcoming_shows
          FROM movies m
          LEFT JOIN movie_genres mg ON mg.movie_id = m.movie_id
          LEFT JOIN genres g        ON g.genre_id  = mg.genre_id
         GROUP BY m.movie_id
         ORDER BY m.release_date DESC, m.title
    """)


def movie_with_genre_ids(movie_id):
    movie = query_one("SELECT * FROM movies WHERE movie_id = %s", (movie_id,))
    if movie:
        movie["genre_ids"] = [r["genre_id"] for r in
                              query("SELECT genre_id FROM movie_genres WHERE movie_id = %s", (movie_id,))]
    return movie


def save_movie(form, genre_ids, movie_id=None):
    """
    Insert or update a movie AND its genres (M:N through movie_genres)
    in one transaction, so a movie never ends up with half its genres.
    """
    values = {
        "title": (form.get("title") or "").strip(),
        "language": (form.get("language") or "").strip(),
        "duration": form.get("duration_min") or None,
        "certificate": form.get("certificate"),
        "release": form.get("release_date") or None,
        "synopsis": (form.get("synopsis") or "").strip() or None,
        "genres": [int(g) for g in genre_ids],
    }
    if not (values["title"] and values["language"] and values["duration"] and values["release"]):
        raise AppError("Title, language, duration and release date are required.")
    try:
        with transaction() as conn:
            if movie_id is None:
                movie_id = conn.execute("""
                    INSERT INTO movies (title, language, duration_min, certificate, release_date, synopsis)
                    VALUES (%(title)s, %(language)s, %(duration)s, %(certificate)s, %(release)s, %(synopsis)s)
                    RETURNING movie_id
                """, values).fetchone()["movie_id"]
            else:
                values["id"] = movie_id
                # If the duration or release date changes, trigger
                # trg_movies_sync_show_end_times re-checks every show of this movie
                # (new end times, no overlaps, no show before the release date).
                conn.execute("""
                    UPDATE movies
                       SET title = %(title)s, language = %(language)s, duration_min = %(duration)s,
                           certificate = %(certificate)s, release_date = %(release)s,
                           synopsis = %(synopsis)s
                     WHERE movie_id = %(id)s
                """, values)
                conn.execute("DELETE FROM movie_genres WHERE movie_id = %s", (movie_id,))
            conn.execute("""
                INSERT INTO movie_genres (movie_id, genre_id)
                SELECT %s, unnest(%s::smallint[])
            """, (movie_id, values["genres"]))
        return movie_id
    except psycopg.errors.IntegrityError as exc:
        raise friendly_error(exc) from exc
    except psycopg.errors.DataError as exc:           # e.g. "abc" as duration, title too long
        raise data_error(exc) from exc


def delete_movie(movie_id):
    try:
        return execute("DELETE FROM movies WHERE movie_id = %s RETURNING title", (movie_id,))
    except psycopg.errors.IntegrityError as exc:      # fk_shows_movie (ON DELETE RESTRICT)
        raise friendly_error(exc) from exc


# --- shows ------------------------------------------------------------------
def screens():
    return query("""
        SELECT sc.screen_id, sc.name AS screen_name, sc.screen_format,
               c.name AS cinema_name, ci.name AS city
          FROM screens sc
          JOIN cinemas c  ON c.cinema_id = sc.cinema_id
          JOIN cities  ci ON ci.city_id  = c.city_id
         ORDER BY ci.name, c.name, sc.name
    """)


def cinemas():
    return query("""
        SELECT c.cinema_id, c.name, ci.name AS city
          FROM cinemas c JOIN cities ci ON ci.city_id = c.city_id
         ORDER BY ci.name, c.name
    """)


def upcoming_shows(cinema_id=None, day=None):
    return query("""
        SELECT o.show_id, o.title, o.cinema_name, o.city, o.screen_name, o.starts_at,
               d.ends_at, d.base_price, o.total_seats, o.booked_seats, o.occupancy_pct,
               EXISTS (SELECT 1 FROM bookings b WHERE b.show_id = o.show_id) AS has_bookings
          FROM v_show_occupancy o
          JOIN v_show_details d ON d.show_id = o.show_id
         WHERE o.starts_at > now()
           AND (%(cinema)s::int IS NULL OR d.cinema_id = %(cinema)s)
           AND (%(day)s::date IS NULL OR o.starts_at::date = %(day)s::date)
         ORDER BY o.starts_at, o.cinema_name, o.screen_name
         LIMIT 120
    """, {"cinema": cinema_id, "day": day})


def schedule_show(movie_id, screen_id, starts_at, base_price):
    """
    The database does the hard checks: trigger trg_shows_set_end_time
    computes ends_at and refuses dates before the release, and the EXCLUDE
    constraint no_overlapping_shows refuses a clash on the same screen.
    """
    if not (movie_id and screen_id and starts_at and base_price):
        raise AppError("Please choose a movie, a screen, a start time and a price.")
    try:
        row = execute("""
            INSERT INTO shows (movie_id, screen_id, starts_at, base_price)
            SELECT %s, %s, %s::timestamptz, %s
             WHERE %s::timestamptz > now()
            RETURNING show_id, starts_at, ends_at
        """, (movie_id, screen_id, starts_at, base_price, starts_at))
    except psycopg.errors.IntegrityError as exc:
        raise friendly_error(exc) from exc
    except psycopg.errors.DataError as exc:           # e.g. impossible date or price
        raise data_error(exc) from exc
    if not isinstance(row, dict):
        raise AppError("Shows can only be scheduled in the future.")
    return row


def delete_show(show_id):
    try:
        return execute("DELETE FROM shows WHERE show_id = %s RETURNING show_id", (show_id,))
    except psycopg.errors.IntegrityError as exc:      # fk_bookings_show (ON DELETE RESTRICT)
        raise friendly_error(exc) from exc
