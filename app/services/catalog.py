"""Read-only queries used by the public pages: cities, movies, showtimes, seat map."""
from app.db import query, query_one


def cities_with_cinemas():
    return query("""
        SELECT ci.city_id, ci.name, ci.state, count(c.cinema_id) AS cinemas
          FROM cities ci
          JOIN cinemas c ON c.city_id = ci.city_id
         GROUP BY ci.city_id, ci.name, ci.state
         ORDER BY ci.name
    """)


def all_cities():
    return query("SELECT city_id, name, state FROM cities ORDER BY name")


def get_city(city_id):
    return query_one("SELECT city_id, name, state FROM cities WHERE city_id = %s", (city_id,))


def default_city():
    return query_one("SELECT city_id, name, state FROM cities WHERE name = 'Mumbai'")


def genres():
    return query("SELECT genre_id, name FROM genres ORDER BY name")


def languages():
    return [r["language"] for r in query("SELECT DISTINCT language FROM movies ORDER BY language")]


def now_showing(city_id, language=None, genre_id=None):
    """Movies that have at least one upcoming show in the chosen city."""
    return query("""
        SELECT m.movie_id, m.title, m.language, m.certificate, m.duration_min,
               m.avg_rating, m.rating_count, m.release_date,
               string_agg(DISTINCT g.name, ', ' ORDER BY g.name) AS genres,
               (SELECT count(*)
                  FROM shows sh
                  JOIN screens sc ON sc.screen_id = sh.screen_id
                  JOIN cinemas c  ON c.cinema_id  = sc.cinema_id
                 WHERE sh.movie_id = m.movie_id
                   AND c.city_id   = %(city)s
                   AND sh.starts_at > now()) AS upcoming_shows
          FROM movies m
          LEFT JOIN movie_genres mg ON mg.movie_id = m.movie_id
          LEFT JOIN genres g        ON g.genre_id  = mg.genre_id
         WHERE EXISTS (SELECT 1
                         FROM shows sh
                         JOIN screens sc ON sc.screen_id = sh.screen_id
                         JOIN cinemas c  ON c.cinema_id  = sc.cinema_id
                        WHERE sh.movie_id = m.movie_id
                          AND c.city_id   = %(city)s
                          AND sh.starts_at > now())
           AND (%(language)s::text IS NULL OR m.language = %(language)s)
           AND (%(genre)s::int IS NULL OR EXISTS (SELECT 1 FROM movie_genres x
                                                   WHERE x.movie_id = m.movie_id
                                                     AND x.genre_id = %(genre)s))
         GROUP BY m.movie_id
         ORDER BY upcoming_shows DESC, m.avg_rating DESC
    """, {"city": city_id, "language": language, "genre": genre_id})


def coming_soon():
    return query("""
        SELECT m.movie_id, m.title, m.language, m.certificate, m.duration_min, m.release_date,
               string_agg(g.name, ', ' ORDER BY g.name) AS genres
          FROM movies m
          LEFT JOIN movie_genres mg ON mg.movie_id = m.movie_id
          LEFT JOIN genres g        ON g.genre_id  = mg.genre_id
         WHERE m.release_date > CURRENT_DATE
         GROUP BY m.movie_id
         ORDER BY m.release_date
    """)


def get_movie(movie_id):
    return query_one("""
        SELECT m.*,
               string_agg(g.name, ', ' ORDER BY g.name) AS genres
          FROM movies m
          LEFT JOIN movie_genres mg ON mg.movie_id = m.movie_id
          LEFT JOIN genres g        ON g.genre_id  = mg.genre_id
         WHERE m.movie_id = %s
         GROUP BY m.movie_id
    """, (movie_id,))


def show_dates(movie_id, city_id):
    """The next days on which this movie has shows in this city."""
    rows = query("""
        SELECT DISTINCT sh.starts_at::date AS day
          FROM shows sh
          JOIN screens sc ON sc.screen_id = sh.screen_id
          JOIN cinemas c  ON c.cinema_id  = sc.cinema_id
         WHERE sh.movie_id = %s
           AND c.city_id   = %s
           AND sh.starts_at > now()
         ORDER BY day
         LIMIT 7
    """, (movie_id, city_id))
    return [r["day"] for r in rows]


def showtimes(movie_id, city_id, day):
    """All shows of a movie in a city on one day, with the number of free seats."""
    return query("""
        SELECT sh.show_id, sh.starts_at, sh.base_price,
               c.cinema_id, c.name AS cinema_name, c.address,
               sc.name AS screen_name, sc.screen_format,
               (SELECT count(*) FROM seats s WHERE s.screen_id = sh.screen_id)
             - (SELECT count(*) FROM tickets t
                 WHERE t.show_id = sh.show_id AND t.status = 'BOOKED') AS seats_left
          FROM shows sh
          JOIN screens sc ON sc.screen_id = sh.screen_id
          JOIN cinemas c  ON c.cinema_id  = sc.cinema_id
         WHERE sh.movie_id = %s
           AND c.city_id   = %s
           AND sh.starts_at >= %s::date
           AND sh.starts_at <  %s::date + 1
           AND sh.starts_at > now()
         ORDER BY c.name, sh.starts_at
    """, (movie_id, city_id, day, day))


def get_show(show_id):
    return query_one("SELECT * FROM v_show_details WHERE show_id = %s", (show_id,))


def seat_map(show_id):
    """Every seat of the show's screen with its price and whether it is sold."""
    seats = query("""
        SELECT s.seat_id, s.row_label, s.seat_number, s.seat_type,
               round(sh.base_price * st.price_multiplier) AS price,
               (t.ticket_id IS NOT NULL)                  AS is_booked
          FROM shows sh
          JOIN seats s       ON s.screen_id  = sh.screen_id
          JOIN seat_types st ON st.seat_type = s.seat_type
          LEFT JOIN tickets t ON t.show_id = sh.show_id
                             AND t.seat_id = s.seat_id
                             AND t.status  = 'BOOKED'
         WHERE sh.show_id = %s
         ORDER BY s.row_label, s.seat_number
    """, (show_id,))
    rows = {}
    for seat in seats:
        rows.setdefault(seat["row_label"], []).append(seat)
    return rows


def seat_prices(show_id):
    return query("""
        SELECT st.seat_type, st.description, round(sh.base_price * st.price_multiplier) AS price
          FROM shows sh CROSS JOIN seat_types st
         WHERE sh.show_id = %s
         ORDER BY st.price_multiplier
    """, (show_id,))


def movie_reviews(movie_id, limit=8):
    return query("""
        SELECT r.rating, r.comment, r.created_at, c.full_name
          FROM reviews r
          JOIN customers c ON c.customer_id = r.customer_id
         WHERE r.movie_id = %s
         ORDER BY r.created_at DESC
         LIMIT %s
    """, (movie_id, limit))


def rating_breakdown(movie_id):
    return query("""
        SELECT r.rating, count(*) AS votes
          FROM reviews r
         WHERE r.movie_id = %s
         GROUP BY r.rating
         ORDER BY r.rating DESC
    """, (movie_id,))
