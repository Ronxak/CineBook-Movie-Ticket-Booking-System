"""Customers (sign-up / sign-in) and movie reviews."""
from datetime import date

import psycopg

from app.db import AppError, data_error, execute, friendly_error, query, query_one


def create_customer(full_name, email, phone, date_of_birth, city_id):
    """
    Sign-up. Python only tidies the input (trims spaces, lower-cases the
    email), checks that nothing is empty and that the birth date is in the
    past. Everything else - valid email, 10-digit mobile, unique
    email/phone, name length - is checked by PostgreSQL constraints, and a
    violation comes back as a friendly message.
    """
    full_name = " ".join((full_name or "").split())
    email = (email or "").strip().lower()
    phone = (phone or "").replace(" ", "").strip()
    if not (full_name and email and phone and date_of_birth):
        raise AppError("Please fill in name, email, phone and date of birth.")
    try:
        dob = date.fromisoformat(str(date_of_birth))
    except ValueError:
        raise AppError("Please enter a valid date of birth.")
    # Checked here and not with a CHECK constraint on purpose: a CHECK must
    # give the same answer for a row forever, but "today" keeps changing.
    if dob >= date.today():
        raise AppError("Date of birth must be in the past.")

    try:
        return execute("""
            INSERT INTO customers (full_name, email, phone, date_of_birth, city_id)
            VALUES (%s, %s, %s, %s, %s)
            RETURNING customer_id, full_name
        """, (full_name, email, phone, dob, city_id or None))
    except psycopg.errors.IntegrityError as exc:
        raise friendly_error(exc) from exc
    except psycopg.errors.DataError as exc:          # e.g. a name longer than 100 characters
        raise data_error(exc) from exc


def find_by_email(email):
    # lower(email) matches the expression index uq_customers_email
    return query_one("""
        SELECT customer_id, full_name, email
          FROM customers
         WHERE lower(email) = lower(%s)
    """, ((email or "").strip(),))


def get_customer(customer_id):
    return query_one("""
        SELECT c.customer_id, c.full_name, c.email, c.phone, c.date_of_birth,
               c.city_id, ci.name AS city
          FROM customers c
          LEFT JOIN cities ci ON ci.city_id = c.city_id
         WHERE c.customer_id = %s
    """, (customer_id,))


def demo_accounts():
    return query("""
        SELECT c.full_name, c.email, ci.name AS city
          FROM customers c
          LEFT JOIN cities ci ON ci.city_id = c.city_id
         WHERE c.customer_id <= 5
         ORDER BY c.customer_id
    """)


# --- reviews -----------------------------------------------------------------
def has_watched(customer_id, movie_id):
    """Rule kept in the app: you can only review a movie you have watched."""
    row = query_one("""
        SELECT EXISTS (
            SELECT 1
              FROM bookings b
              JOIN shows s ON s.show_id = b.show_id
             WHERE b.customer_id = %s
               AND s.movie_id    = %s
               AND b.status      = 'CONFIRMED'
               AND s.ends_at     < now()
        ) AS watched
    """, (customer_id, movie_id))
    return row["watched"]


def my_review(customer_id, movie_id):
    return query_one("""
        SELECT rating, comment, created_at
          FROM reviews
         WHERE customer_id = %s AND movie_id = %s
    """, (customer_id, movie_id))


def save_review(customer_id, movie_id, rating, comment):
    """Insert a review, or replace the customer's old one (upsert)."""
    if not has_watched(customer_id, movie_id):
        raise AppError("You can review a movie only after watching it with a CineBook ticket.")
    try:
        rating = int(rating)
    except (TypeError, ValueError):
        raise AppError("Please choose a rating from 1 to 5 stars.")
    comment = (comment or "").strip() or None
    try:
        execute("""
            INSERT INTO reviews (customer_id, movie_id, rating, comment)
            VALUES (%s, %s, %s, %s)
            ON CONFLICT (customer_id, movie_id)
            DO UPDATE SET rating     = EXCLUDED.rating,
                          comment    = EXCLUDED.comment,
                          created_at = now()
        """, (customer_id, movie_id, rating, comment))
    except psycopg.errors.IntegrityError as exc:
        raise friendly_error(exc) from exc
    except psycopg.errors.DataError as exc:          # e.g. comment longer than 500 characters
        raise data_error(exc) from exc


def delete_review(customer_id, movie_id):
    return execute("DELETE FROM reviews WHERE customer_id = %s AND movie_id = %s",
                   (customer_id, movie_id))


def movies_to_review(customer_id):
    """Same logic as query Q16: watched, but not reviewed yet."""
    return query("""
        SELECT m.movie_id, m.title
          FROM movies m
         WHERE EXISTS (SELECT 1
                         FROM bookings b
                         JOIN shows s ON s.show_id = b.show_id
                        WHERE b.customer_id = %(c)s
                          AND b.status      = 'CONFIRMED'
                          AND s.movie_id    = m.movie_id
                          AND s.ends_at     < now())
           AND NOT EXISTS (SELECT 1 FROM reviews r
                            WHERE r.customer_id = %(c)s AND r.movie_id = m.movie_id)
         ORDER BY m.title
    """, {"c": customer_id})
