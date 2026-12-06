"""
Booking and cancellation - the two operations that change several tables
at once, so each one runs inside a single transaction.
"""
from decimal import Decimal

import psycopg

from app.db import AppError, friendly_error, query, query_one, transaction

# Business rules kept in application code (they are policies that may change,
# not facts about the data - see DE/08_architecture_and_decisions.md).
MAX_SEATS_PER_BOOKING = 10
CANCEL_CUTOFF_HOURS = 2       # no cancellation in the last 2 hours
FULL_REFUND_HOURS = 24        # 100 % refund if cancelled 24 h before, else 50 %
PAYMENT_METHODS = ("UPI", "CARD", "NETBANKING", "WALLET")


def book_seats(customer_id, show_id, seat_ids, method):
    """
    Book `seat_ids` for `show_id` and record the payment.

    Three tables change together: bookings (1 row), tickets (1 row per seat)
    and payments (1 row). They are written inside ONE transaction:
    if anything fails - a seat was taken a moment ago, the show has started,
    a rule is broken - PostgreSQL rolls everything back and no half-made
    booking is left behind.
    """
    # -- quick checks in Python, before we touch the database --------------
    try:
        seat_ids = sorted({int(s) for s in seat_ids})
    except (TypeError, ValueError):
        raise AppError("Invalid seat selection. Please pick your seats again.")
    if not seat_ids:
        raise AppError("Please select at least one seat.")
    if len(seat_ids) > MAX_SEATS_PER_BOOKING:
        raise AppError(f"You can book at most {MAX_SEATS_PER_BOOKING} seats in one booking.")
    if method not in PAYMENT_METHODS:
        raise AppError("Please choose a payment method.")

    try:
        with transaction() as conn:                                   # BEGIN
            # 1. Read the show and lock it in SHARE mode, so nobody can
            #    reschedule or delete it while we are booking. Many bookings
            #    can hold a SHARE lock on the same show at the same time.
            show = conn.execute("""
                SELECT sh.show_id, m.title, m.certificate,
                       sh.starts_at > now() AS is_open
                  FROM shows sh
                  JOIN movies m ON m.movie_id = sh.movie_id
                 WHERE sh.show_id = %s
                   FOR SHARE OF sh
            """, (show_id,)).fetchone()
            if show is None:
                raise AppError("This show does not exist.")
            if not show["is_open"]:
                raise AppError("Bookings for this show are closed because it has already started.")

            # 2. Rule handled by the app: 'A' certified movies are for adults only.
            if show["certificate"] == "A":
                customer = conn.execute("""
                    SELECT date_of_birth <= CURRENT_DATE - interval '18 years' AS is_adult
                      FROM customers
                     WHERE customer_id = %s
                """, (customer_id,)).fetchone()
                if not customer or not customer["is_adult"]:
                    raise AppError(f"'{show['title']}' is rated A (adults only). "
                                   "You must be 18 or older to book it.")

            # 3. The booking itself (the "order header").
            booking = conn.execute("""
                INSERT INTO bookings (customer_id, show_id)
                VALUES (%s, %s)
                RETURNING booking_id
            """, (customer_id, show_id)).fetchone()

            # 4. One ticket per seat. The price is calculated by the database
            #    (show price x seat-type multiplier) - never taken from the
            #    browser. The JOIN keeps only seats of this show's screen.
            #    If a seat is already sold, the unique index
            #    uq_tickets_seat_per_show raises an error here.
            tickets = conn.execute("""
                INSERT INTO tickets (booking_id, show_id, seat_id, price)
                SELECT %(booking)s, sh.show_id, s.seat_id,
                       round(sh.base_price * st.price_multiplier)
                  FROM shows sh
                  JOIN seats s       ON s.screen_id  = sh.screen_id
                  JOIN seat_types st ON st.seat_type = s.seat_type
                 WHERE sh.show_id = %(show)s
                   AND s.seat_id  = ANY(%(seats)s)
                RETURNING ticket_id
            """, {"booking": booking["booking_id"], "show": show_id, "seats": seat_ids}).fetchall()
            if len(tickets) != len(seat_ids):
                raise AppError("Some of the selected seats are not part of this screen.")

            # 5. The payment, for exactly the total of the tickets just created.
            conn.execute("""
                INSERT INTO payments (booking_id, amount, method)
                SELECT %(booking)s, sum(price), %(method)s
                  FROM tickets
                 WHERE booking_id = %(booking)s
            """, {"booking": booking["booking_id"], "method": method})
                                                                      # COMMIT
        return booking["booking_id"]

    except psycopg.errors.IntegrityError as exc:
        # e.g. UniqueViolation on uq_tickets_seat_per_show: another customer
        # bought one of these seats a moment before us. Already rolled back.
        raise friendly_error(exc) from exc


def cancel_booking(customer_id, booking_id):
    """
    Cancel a booking and refund the payment - again several rows, one transaction.

    SELECT ... FOR UPDATE locks the booking row. If the same booking is
    cancelled twice at the same moment (double click, two tabs), the second
    request waits here; when it continues it sees status = 'CANCELLED' and
    stops, so the customer is never refunded twice.
    """
    try:
        with transaction() as conn:                                   # BEGIN
            booking = conn.execute("""
                SELECT b.booking_id, b.status, p.amount,
                       extract(epoch FROM sh.starts_at - now()) / 3600 AS hours_left
                  FROM bookings b
                  JOIN shows    sh ON sh.show_id   = b.show_id
                  JOIN payments p  ON p.booking_id = b.booking_id
                 WHERE b.booking_id  = %s
                   AND b.customer_id = %s
                   FOR UPDATE OF b
            """, (booking_id, customer_id)).fetchone()

            if booking is None:
                raise AppError("Booking not found.")
            if booking["status"] == "CANCELLED":
                raise AppError("This booking is already cancelled.")
            hours_left = float(booking["hours_left"])
            if hours_left < CANCEL_CUTOFF_HOURS:
                raise AppError(f"Bookings can only be cancelled up to {CANCEL_CUTOFF_HOURS} hours before the show.")

            refund = booking["amount"] if hours_left >= FULL_REFUND_HOURS \
                else (booking["amount"] * Decimal("0.5")).quantize(Decimal("0.01"))

            # Trigger trg_bookings_cancel_tickets also marks the tickets as
            # CANCELLED, which frees the seats for other customers.
            conn.execute("""
                UPDATE bookings
                   SET status = 'CANCELLED', cancelled_at = now()
                 WHERE booking_id = %s
            """, (booking_id,))

            conn.execute("""
                UPDATE payments
                   SET status = 'REFUNDED', refund_amount = %s, refunded_at = now()
                 WHERE booking_id = %s
            """, (refund, booking_id))
                                                                      # COMMIT
        return refund

    except psycopg.errors.IntegrityError as exc:
        raise friendly_error(exc) from exc


def my_bookings(customer_id):
    return query("""
        SELECT v.*,
               v.starts_at > now()                                             AS is_upcoming,
               v.status = 'CONFIRMED' AND v.starts_at > now() + make_interval(hours => %(cut)s) AS can_cancel,
               v.starts_at > now() + make_interval(hours => %(full)s)          AS full_refund,
               CASE WHEN v.starts_at > now() + make_interval(hours => %(full)s)
                    THEN v.amount ELSE round(v.amount * 0.5, 2) END            AS refund_if_cancelled
          FROM v_booking_summary v
         WHERE v.customer_id = %(customer)s
         ORDER BY v.starts_at DESC
    """, {"customer": customer_id, "cut": CANCEL_CUTOFF_HOURS, "full": FULL_REFUND_HOURS})


def get_booking(booking_id, customer_id):
    return query_one("""
        SELECT v.*, sc.screen_format, p.paid_at, p.refunded_at
          FROM v_booking_summary v
          JOIN shows    sh ON sh.show_id   = v.show_id
          JOIN screens  sc ON sc.screen_id = sh.screen_id
          LEFT JOIN payments p ON p.booking_id = v.booking_id
         WHERE v.booking_id  = %s
           AND v.customer_id = %s
    """, (booking_id, customer_id))
