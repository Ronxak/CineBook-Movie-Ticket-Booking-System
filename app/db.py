"""
Database layer of CineBook.

* One connection pool (psycopg 3) shared by the whole app.
* Plain SQL everywhere - no ORM - so every query the app runs is visible
  in the code and can be explained.
* Every statement is logged for the current request; the footer of each
  page shows exactly which SQL ran ("SQL inspector").
* Errors coming from PostgreSQL constraints are turned into friendly
  messages for the user (the original database message is kept too).
"""
import os
import re
import textwrap
import time
from contextlib import contextmanager
from datetime import date, datetime
from decimal import Decimal

import psycopg
from flask import g, has_request_context
from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

DATABASE_URL = os.environ.get(
    "DATABASE_URL", "postgresql://cinebook:cinebook@localhost:5432/cinebook"
)


# ---------------------------------------------------------------------------
# SQL logging (for the SQL inspector in the page footer)
# ---------------------------------------------------------------------------
def _literal(value):
    """Turn a Python value into SQL text - for DISPLAY only, never executed."""
    if value is None:
        return "NULL"
    if isinstance(value, bool):
        return "TRUE" if value else "FALSE"
    if isinstance(value, (int, float, Decimal)):
        return str(value)
    if isinstance(value, (list, tuple)):
        return "ARRAY[" + ", ".join(_literal(v) for v in value) + "]"
    if isinstance(value, datetime):
        return "'" + value.isoformat(sep=" ") + "'"
    if isinstance(value, date):
        return "'" + value.isoformat() + "'"
    return "'" + str(value).replace("'", "''") + "'"


def render_sql(query, params=None):
    """Show a parameterised query with its values filled in (display only)."""
    text = textwrap.dedent(str(query)).strip()
    if not params:
        return text
    try:
        if isinstance(params, dict):
            return re.sub(r"%\((\w+)\)s", lambda m: _literal(params[m.group(1)]), text)
        values = iter(params)
        return re.sub(r"%s", lambda m: _literal(next(values)), text)
    except Exception:  # pragma: no cover - logging must never break a page
        return f"{text}\n-- params: {params!r}"


def log_sql(text, duration_ms=None, rows=None):
    if has_request_context():
        if "sql_log" not in g:
            g.sql_log = []
        g.sql_log.append({"sql": text, "ms": duration_ms, "rows": rows})


class LoggedCursor(psycopg.Cursor):
    """A normal psycopg cursor that also records each statement it runs."""

    def execute(self, query, params=None, **kwargs):
        start = time.perf_counter()
        try:
            return super().execute(query, params, **kwargs)
        finally:
            if str(query).strip():            # skip the pool's empty "is the connection alive?" check
                elapsed = round((time.perf_counter() - start) * 1000, 2)
                rows = self.rowcount if self.rowcount is not None and self.rowcount >= 0 else None
                log_sql(render_sql(query, params), elapsed, rows)


# ---------------------------------------------------------------------------
# Connection pool
# ---------------------------------------------------------------------------
pool = ConnectionPool(
    DATABASE_URL,
    min_size=1,
    max_size=10,
    timeout=5,
    open=False,
    check=ConnectionPool.check_connection,   # replace dead connections (e.g. after a DB restart)
    kwargs={
        "autocommit": True,            # every statement commits on its own ...
        "row_factory": dict_row,       # rows come back as dictionaries
        "cursor_factory": LoggedCursor,
        "options": "-c timezone=Asia/Kolkata",
    },
)


def open_pool():
    pool.open(wait=False)


@contextmanager
def connection():
    with pool.connection() as conn:
        yield conn


@contextmanager
def transaction():
    """
    ... unless we group statements in a transaction:

        with transaction() as conn:
            conn.execute(...)
            conn.execute(...)

    BEGIN is sent first. If every statement succeeds -> COMMIT.
    If any statement (or our own Python check) raises -> ROLLBACK,
    so nothing from the block is saved. Isolation level is PostgreSQL's
    default, READ COMMITTED.
    """
    with pool.connection() as conn:
        log_sql("BEGIN;")
        try:
            with conn.transaction():
                yield conn
        except Exception:
            log_sql("ROLLBACK;")
            raise
        else:
            log_sql("COMMIT;")


def query(sql, params=None):
    """Run a SELECT and return all rows (list of dicts)."""
    with pool.connection() as conn:
        return conn.execute(sql, params).fetchall()


def query_one(sql, params=None):
    """Run a SELECT and return the first row (dict) or None."""
    with pool.connection() as conn:
        return conn.execute(sql, params).fetchone()


def execute(sql, params=None):
    """Run INSERT/UPDATE/DELETE; returns the RETURNING row if there is one."""
    with pool.connection() as conn:
        cur = conn.execute(sql, params)
        return cur.fetchone() if cur.description else cur.rowcount


# ---------------------------------------------------------------------------
# Friendly error messages for constraint violations
# ---------------------------------------------------------------------------
FRIENDLY_MESSAGES = {
    # customers
    "uq_customers_email": "An account with this email already exists.",
    "uq_customers_phone": "This phone number is already registered with another account.",
    "chk_customers_phone": "Please enter a valid 10-digit mobile number (it must start with 6, 7, 8 or 9).",
    "chk_customers_email": "Please enter a valid email address.",
    "chk_customers_name": "Please enter your full name (at least 2 characters).",
    "chk_customers_dob": "Please enter a valid date of birth.",
    # booking
    "uq_tickets_seat_per_show": "Sorry! One of the seats you picked was just booked by someone else. Please choose again.",
    "chk_tickets_seat_in_screen": "One of the selected seats is not part of this screen.",
    "chk_bookings_before_show": "Bookings for this show are closed because it has already started.",
    "chk_bookings_no_reopen": "A cancelled booking cannot be re-opened.",
    # movies and shows
    "uq_movies_title_lang": "A movie with this title and language already exists.",
    "chk_movies_duration": "Duration must be between 30 and 240 minutes.",
    "chk_movies_title": "Please enter a title.",
    "chk_movies_certificate": "Certificate must be U, UA, A or S.",
    "no_overlapping_shows": "That screen already has a show running at that time. Pick another time or another screen.",
    "chk_shows_after_release": "A movie cannot have shows before its release date.",
    "chk_shows_price": "Base price must be between Rs 50 and Rs 2,000.",
    # reviews
    "chk_reviews_rating": "Rating must be between 1 and 5 stars.",
}

DELETE_BLOCKED_MESSAGES = {
    "fk_shows_movie": "This movie has shows in the schedule, so it cannot be deleted. Remove its shows first.",
    "fk_bookings_show": "This show already has bookings, so it cannot be deleted.",
}

GENERIC_BY_SQLSTATE = {
    "23001": "This record is used by other records, so it cannot be deleted.",
    "23502": "A required value is missing.",
    "23505": "This value already exists.",
    "23503": "This refers to a record that does not exist (or is still in use).",
    "23514": "Some of the values are not allowed.",
    "23P01": "This conflicts with an existing record.",
}


class AppError(Exception):
    """An error we can show to the user. `db_message` keeps PostgreSQL's own text."""

    def __init__(self, message, db_message=None, constraint=None):
        super().__init__(message)
        self.message = message
        self.db_message = db_message
        self.constraint = constraint


DATA_ERROR_MESSAGES = {
    "22001": "One of the values is too long.",
    "22003": "One of the numbers is too large.",
    "22007": "Please enter a valid date / time.",
    "22008": "Please enter a valid date / time.",
    "22P02": "Please enter a valid number.",
}


def data_error(exc):
    """A value of the wrong type or size (PostgreSQL error class 22) -> AppError."""
    sqlstate = getattr(exc, "sqlstate", None)
    message = DATA_ERROR_MESSAGES.get(sqlstate, "Some of the values entered are not valid.")
    return AppError(message, db_message=str(exc).splitlines()[0])


def friendly_error(exc):
    """Convert a psycopg error into an AppError with a human message."""
    diag = getattr(exc, "diag", None)
    constraint = getattr(diag, "constraint_name", None)
    primary = getattr(diag, "message_primary", None) or str(exc)
    sqlstate = getattr(exc, "sqlstate", None)

    # 23503 = foreign_key_violation, 23001 = restrict_violation (ON DELETE RESTRICT)
    if sqlstate in ("23503", "23001") and primary.startswith("update or delete"):
        message = DELETE_BLOCKED_MESSAGES.get(
            constraint, "This record is used by other records, so it cannot be deleted."
        )
    else:
        message = FRIENDLY_MESSAGES.get(constraint) or GENERIC_BY_SQLSTATE.get(
            sqlstate, "The database rejected this request."
        )
    return AppError(message, db_message=primary, constraint=constraint)
