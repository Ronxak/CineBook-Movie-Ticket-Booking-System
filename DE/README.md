# DE – Database deliverables for CineBook

This folder contains everything about the database of **CineBook**, a movie-ticket booking system built on **PostgreSQL 18** with a Python (Flask) backend.

## The 8 mandatory deliverables

| # | Deliverable | Where |
|---|---|---|
| 1 | Database selection and justification | [01_database_selection.md](01_database_selection.md) |
| 2 | ER diagram | [02_er_diagram.md](02_er_diagram.md) · image [images/er_diagram.png](images/er_diagram.png) |
| 3 | Normalization (1NF, 2NF, 3NF, BCNF) with functional dependencies | [03_normalization.md](03_normalization.md) |
| 4 | Final database schema | [04_final_schema.md](04_final_schema.md) · DDL [sql/01_schema.sql](sql/01_schema.sql) |
| 5 | Sample records | [05_sample_records.md](05_sample_records.md) · data [sql/02_seed.sql](sql/02_seed.sql) |
| 6 | 16 project-specific queries with explanations and outputs | [06_queries.md](06_queries.md) · SQL [sql/03_queries.sql](sql/03_queries.sql) |
| 7 | Evidence of database–backend integration | [07_backend_integration.md](07_backend_integration.md) |
| 8 | Architecture, integrity and performance decisions | [08_architecture_and_decisions.md](08_architecture_and_decisions.md) |

## Guideline checklist – where each expectation is answered

| Part | Expectation from the guidelines | Where |
|---|---|---|
| A | Database chosen and justified from the project's requirements | [01 – Chosen database](01_database_selection.md#chosen-database-postgresql-18--a-relational-sql-database), [alternatives considered](01_database_selection.md#4-alternatives-we-considered) |
| A | Nature of the data and why PostgreSQL suits it | [01 – Nature of the data](01_database_selection.md#1-nature-of-the-data--structured-and-highly-connected) |
| B | Entities, attributes, primary keys and foreign keys | [2.1 Entities and their keys](02_er_diagram.md#21-entities-and-their-keys), [04 Final schema](04_final_schema.md) |
| B | One-to-one, one-to-many and many-to-many relationships | [2.2 Relationships](02_er_diagram.md#22-relationships) |
| B | ER diagram | [images/er_diagram.png](images/er_diagram.png) (Mermaid source in [2.3](02_er_diagram.md#23-mermaid-source)) |
| C | Data redundancy and anomalies | [3.0 Problems with this design](03_normalization.md#problems-with-this-design-anomalies) |
| C | Steps to 1NF, 2NF and 3NF | [3.1 1NF](03_normalization.md#31-first-normal-form-1nf), [3.3 2NF](03_normalization.md#33-second-normal-form-2nf), [3.4 3NF](03_normalization.md#34-third-normal-form-3nf) |
| C | Functional dependencies | [3.2](03_normalization.md#32-functional-dependencies-fds-of-the-1nf-relation), [3.5](03_normalization.md#35-final-normalized-schema-with-its-functional-dependencies) |
| C | Final normalized schema | [3.5](03_normalization.md#35-final-normalized-schema-with-its-functional-dependencies), [04 Final schema](04_final_schema.md) |
| D | Tables with primary keys, foreign keys and other constraints | [sql/01_schema.sql](sql/01_schema.sql), [04 Final schema](04_final_schema.md) |
| D | Sample data | [sql/02_seed.sql](sql/02_seed.sql), [05 Sample records](05_sample_records.md) |
| D | The database supports the app's features (every one of the 14 tables is used by the app) | [7.3 CRUD map](07_backend_integration.md#73-which-feature-uses-which-sql-crud-map) |
| E | At least 10 project-specific queries, with explanations and outputs | [06 Queries](06_queries.md) – 16 queries with real outputs |
| E | INSERT, UPDATE and DELETE | INSERT: [Q03](06_queries.md#q03), [Q04](06_queries.md#q04), [Q07](06_queries.md#q07) · UPDATE: [Q05](06_queries.md#q05), [Q06](06_queries.md#q06) · DELETE: [Q08](06_queries.md#q08) |
| E | SELECT with filtering and sorting | [Q01](06_queries.md#q01) (and most other queries) |
| E | Aggregate functions | [Q09](06_queries.md#q09), also Q02, Q13, Q15 |
| E | GROUP BY and HAVING | [Q10](06_queries.md#q10) (GROUP BY also in Q02, Q09, Q14, Q15) |
| E | JOINs | [Q01](06_queries.md#q01) (5-table INNER JOIN), [Q02](06_queries.md#q02) and [Q14](06_queries.md#q14) (LEFT JOIN) |
| E | Subqueries and other advanced queries | subqueries: [Q11](06_queries.md#q11), [Q14](06_queries.md#q14), [Q16](06_queries.md#q16) · window functions: [Q12](06_queries.md#q12), [Q13](06_queries.md#q13) · writable CTEs: [Q04](06_queries.md#q04), [Q05](06_queries.md#q05) · upsert: [Q07](06_queries.md#q07) |
| F | Database connected to the backend; how the backend talks to it | [7.1 Architecture](07_backend_integration.md#71-architecture), [7.2](07_backend_integration.md#72-how-the-backend-talks-to-the-database) |
| F | The app inserts, reads, updates and deletes data | [7.3 CRUD map](07_backend_integration.md#73-which-feature-uses-which-sql-crud-map) |
| F | How database operations support a feature | [7.4 Walk-through of a booking](07_backend_integration.md#74-walk-through-what-happens-when-a-customer-clicks-pay--book) |
| F | Data entered in the app is really in the database | [7.5 Evidence](07_backend_integration.md#75-evidence) |
| G | Constraints and validation | [8.2](08_architecture_and_decisions.md#82-constraints--what-the-database-enforces), [8.3](08_architecture_and_decisions.md#83-database-rules-vs-application-rules), [sql/04_constraint_tests.sql](sql/04_constraint_tests.sql) |
| G | Duplicate, missing and invalid data | [8.4](08_architecture_and_decisions.md#84-duplicate-missing-and-invalid-data) |
| G | Indexing | [8.7](08_architecture_and_decisions.md#87-indexing), [sql/07_indexing_demo.sql](sql/07_indexing_demo.sql) |
| G | More data and more users | [8.8](08_architecture_and_decisions.md#88-how-the-design-copes-with-more-data-and-more-users) |

## SQL files

| File | What it does | Changes data? |
|---|---|---|
| [sql/01_schema.sql](sql/01_schema.sql) | 14 tables, constraints, indexes, 6 triggers, 3 views (re-runnable) | creates everything |
| [sql/02_seed.sql](sql/02_seed.sql) | sample data: hand-written master data + generated customers, shows, bookings, reviews | loads data |
| [sql/03_queries.sql](sql/03_queries.sql) | the 16 project queries (also used by the app's SQL Lab and dashboard) | Q03–Q08 do |
| [sql/04_constraint_tests.sql](sql/04_constraint_tests.sql) | 20 statements with wrong data – each one is rejected | no |
| [sql/05_transaction_demo.sql](sql/05_transaction_demo.sql) | COMMIT of a 3-table booking, and ROLLBACK of one that fails half-way | adds 1 booking |
| [sql/06_concurrency_demo.sql](sql/06_concurrency_demo.sql) | step-by-step two-terminal demo: same seat at the same time; double cancel | yes (demo rows) |
| [sql/07_indexing_demo.sql](sql/07_indexing_demo.sql) | `EXPLAIN ANALYZE` before / after indexes, including a 2-million-row test | no |
| [sql/08_verify_denormalized_data.sql](sql/08_verify_denormalized_data.sql) | health check of the deliberately duplicated columns – every count must be 0 | no |

Run any of them with `./scripts/psql.sh < DE/sql/<file>` (Docker), or `psql -d cinebook -f DE/sql/<file>` with a local PostgreSQL. Inside psql you can also type `\i /sql/<file>`.

## The database at a glance

* **14 tables** in **BCNF**: `cities`, `cinemas`, `screens`, `seat_types`, `seats`, `movies`, `genres`, `movie_genres`, `shows`, `customers`, `bookings`, `tickets`, `payments`, `reviews`.
* **Relationships:** 1:N (city → cinemas → screens → seats, movie → shows, customer → bookings …), **1:1** (booking ↔ payment), **M:N** resolved by junction tables (`movie_genres`, `reviews`, `tickets`).
* **Integrity:** 14 primary keys, 16 foreign keys (one composite), 9 UNIQUE constraints + 2 unique indexes (one on `lower(email)`, one partial), 25 CHECK, 1 EXCLUDE (no overlapping shows), NOT NULL on 64 columns, 6 triggers.
* **Transactions:** booking (3 tables), cancellation (3 tables), movie + genres – all-or-nothing.
* **Concurrency:** READ COMMITTED + unique index for seats, `SELECT … FOR UPDATE` for cancellation, `FOR SHARE` on the show while booking; tested with 10 parallel bookings of one seat → exactly 1 succeeds.
* **Performance:** 10 extra B-tree indexes chosen from the real queries (plus the 2 special unique indexes and the GiST index behind the EXCLUDE constraint), measured with `EXPLAIN ANALYZE`.
