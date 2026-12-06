# CineBook – Movie Ticket Booking System

A movie-ticket booking web app built to show how a relational database is **designed, normalised, protected and used** by a real application.

* **Database:** PostgreSQL 18 – 14 tables in BCNF, 65 named constraints, 6 triggers, 3 views, 16 documented queries
* **Backend:** Python 3.12 + Flask, plain SQL through `psycopg` 3 (no ORM) with a connection pool
* **Frontend:** server-rendered HTML + CSS, a little JavaScript for the seat map

![Seat selection](DE/images/app_seat_map.png)

## What you can do in the app

**As a customer**
* choose a city and browse the movies playing there (filter by language / genre)
* see showtimes by date and cinema, with live "seats left"
* pick seats on a seat map (Regular / Premium / Recliner) and pay – one database transaction
* see *My bookings*, cancel a booking (refund policy 100 % / 50 %), rate and review movies you watched

**As the cinema admin** (no login in this demo)
* dashboard: revenue, occupancy, daily sales, top customers, top movies per city, and a live health check of the duplicated data
* add / edit / delete movies with their genres, schedule and delete shows

**For the DBMS evaluation**
* **SQL Lab** page – runs the 16 project queries straight from `DE/sql/03_queries.sql` (data-changing ones inside `BEGIN … ROLLBACK`), with an `EXPLAIN ANALYZE` button
* **SQL inspector** at the bottom of every page – shows the exact SQL the backend sent to PostgreSQL, including `BEGIN … COMMIT` of a booking
* every constraint violation shows a friendly message **and** PostgreSQL's own error text

## Run it

### Option A – Docker (recommended, nothing else to install)

```bash
git clone https://github.com/Ronxak/CineBook-Movie-Ticket-Booking-System.git
cd CineBook-Movie-Ticket-Booking-System
docker compose up -d --build
```

Open **http://localhost:8000**. On the first start PostgreSQL creates the schema and loads the sample data automatically (about 10 seconds).

```bash
./scripts/psql.sh                 # psql prompt on the database
./scripts/setup_db.sh             # reset: re-create tables + fresh sample data
docker compose down -v            # stop and delete everything
```

### Option B – your own PostgreSQL + Python

```bash
createdb cinebook                                   # or create it in pgAdmin
psql -d cinebook -f DE/sql/01_schema.sql
psql -d cinebook -f DE/sql/02_seed.sql
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
export DATABASE_URL="postgresql://<user>:<password>@localhost:5432/cinebook"
python run.py                                       # http://localhost:8000
```

**pgAdmin:** add a server with host `localhost`, port `5432`, database / user / password `cinebook` (Docker option). Right-click the database → *ERD For Database* to see the diagram from the live schema.

### Sample customers

Sign in with any of these emails (sign-in is email-only in this demo): `aarav.sharma@example.com`, `priya.nair@example.com`, `rohan.mehta@example.com`. Every generated customer follows the pattern `firstname.lastname@example.com`.

## Database highlights

| Topic | Where to look |
|---|---|
| Why PostgreSQL (and not MongoDB / MySQL) | [DE/01_database_selection.md](DE/01_database_selection.md) |
| ER diagram, 1:1 / 1:N / M:N relationships | [DE/02_er_diagram.md](DE/02_er_diagram.md) |
| 1NF → 2NF → 3NF → BCNF, functional dependencies, deliberate denormalisation | [DE/03_normalization.md](DE/03_normalization.md) |
| Every table, column and constraint | [DE/04_final_schema.md](DE/04_final_schema.md) |
| Sample data | [DE/05_sample_records.md](DE/05_sample_records.md) |
| 16 queries (JOINs, GROUP BY/HAVING, subqueries, window functions, upsert, writable CTEs) with outputs | [DE/06_queries.md](DE/06_queries.md) |
| How the backend talks to the database | [DE/07_backend_integration.md](DE/07_backend_integration.md) |
| Constraints, transactions, concurrency, indexing, scaling | [DE/08_architecture_and_decisions.md](DE/08_architecture_and_decisions.md) |

A few things worth trying:

```bash
./scripts/psql.sh < DE/sql/04_constraint_tests.sql      # 20 kinds of wrong data, all rejected
./scripts/psql.sh < DE/sql/05_transaction_demo.sql      # COMMIT vs ROLLBACK of a 3-table booking
./scripts/psql.sh < DE/sql/07_indexing_demo.sql         # EXPLAIN ANALYZE with and without indexes
docker compose exec web python scripts/concurrency_test.py   # 10 people, 1 seat, same moment -> 1 booking
```

## Project structure

```
cinebook/
├── app/
│   ├── __init__.py          Flask app factory, template filters, SQL inspector hooks
│   ├── db.py                connection pool, query helpers, transaction(), friendly errors
│   ├── services/            all SQL lives here
│   │   ├── catalog.py       movies, showtimes, seat map (reads)
│   │   ├── bookings.py      book_seats() and cancel_booking() transactions
│   │   ├── accounts.py      sign-up / sign-in, reviews (upsert)
│   │   ├── admin.py         dashboard, movie CRUD, show schedule
│   │   └── sql_lab.py       runs DE/sql/03_queries.sql
│   ├── views/               Flask routes (public, account, admin, lab)
│   ├── templates/           HTML pages
│   └── static/              style.css, seatmap.js
├── DE/                      database deliverables (docs, SQL, images)
├── scripts/                 psql.sh, setup_db.sh, concurrency_test.py
├── docker-compose.yml       PostgreSQL 18 + the web app
├── Dockerfile
├── requirements.txt
└── run.py
```
