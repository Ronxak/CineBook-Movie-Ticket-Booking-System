"""
Concurrency test: N customers click "Pay & book" for the SAME seat at the
same moment. Exactly one booking must succeed; all others must be refused,
and no half-made booking may be left behind.

Usage (with the database running):
    docker compose exec web python scripts/concurrency_test.py     # inside Docker
    python scripts/concurrency_test.py                             # local Python, 10 customers
    python scripts/concurrency_test.py 8                           # 8 customers

It uses the same book_seats() function as the web app.
"""
import sys
import threading
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app import db                                   # noqa: E402
from app.db import AppError                          # noqa: E402
from app.services.bookings import book_seats         # noqa: E402

N = int(sys.argv[1]) if len(sys.argv) > 1 else 10
N = max(2, min(N, 10))                               # the pool has 10 connections

db.open_pool()
db.pool.wait()

# The last scheduled show of "Rocket Raja" and its first free seat.
target = db.query_one("""
    SELECT sh.show_id, s.seat_id, s.row_label || s.seat_number AS seat
      FROM shows sh
      JOIN movies m ON m.movie_id = sh.movie_id
      JOIN seats s  ON s.screen_id = sh.screen_id
     WHERE m.title = 'Rocket Raja'
       AND sh.starts_at > now()
       AND NOT EXISTS (SELECT 1 FROM tickets t
                        WHERE t.show_id = sh.show_id AND t.seat_id = s.seat_id
                          AND t.status = 'BOOKED')
     ORDER BY sh.starts_at DESC, s.seat_id
     LIMIT 1
""")
customers = [r["customer_id"] for r in db.query("""
    SELECT customer_id FROM customers
     WHERE date_of_birth <= CURRENT_DATE - interval '18 years'
     ORDER BY customer_id LIMIT %s
""", (N,))]
bookings_before = db.query_one("SELECT count(*) AS n FROM bookings")["n"]

print(f"Show #{target['show_id']}, seat {target['seat']}: {N} customers try to book it at the same moment...\n")

start_line = threading.Barrier(N)
results = {}


def attempt(customer_id):
    start_line.wait()                                # everybody clicks at the same time
    try:
        booking_id = book_seats(customer_id, target["show_id"], [target["seat_id"]], "UPI")
        results[customer_id] = f"SUCCESS  booking #{booking_id}"
    except AppError as err:
        results[customer_id] = f"REFUSED  {err.message}  [{err.db_message or 'app rule'}]"


threads = [threading.Thread(target=attempt, args=(c,)) for c in customers]
for t in threads:
    t.start()
for t in threads:
    t.join()

for customer_id in customers:
    print(f"customer {customer_id:>4}: {results[customer_id]}")

tickets = db.query_one("""
    SELECT count(*) AS n FROM tickets
     WHERE show_id = %s AND seat_id = %s AND status = 'BOOKED'
""", (target["show_id"], target["seat_id"]))["n"]
bookings_after = db.query_one("SELECT count(*) AS n FROM bookings")["n"]
wins = sum(r.startswith("SUCCESS") for r in results.values())

print(f"\nSuccessful bookings : {wins}")
print(f"Tickets for the seat: {tickets}")
print(f"New booking rows    : {bookings_after - bookings_before} (refused attempts left nothing behind)")
print("RESULT:", "PASS - no double booking" if wins == 1 and tickets == 1
      and bookings_after - bookings_before == 1 else "FAIL")
db.pool.close()
