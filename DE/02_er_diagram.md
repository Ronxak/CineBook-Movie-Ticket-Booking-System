# 2. ER diagram and data model

![CineBook ER diagram](images/er_diagram.png)

*The same diagram as Mermaid code is below – GitHub draws it automatically. In pgAdmin you can also right-click the `cinebook` database → **ERD For Database** to get it straight from the live schema.*

## 2.1 Entities and their keys

| Entity (table) | Primary key | Foreign keys | Other keys (UNIQUE) | What one row means |
|---|---|---|---|---|
| `cities` | `city_id` | – | (`name`, `state`) | a city |
| `cinemas` | `cinema_id` | `city_id` → cities | (`city_id`, `name`) | a cinema building |
| `screens` | `screen_id` | `cinema_id` → cinemas | (`cinema_id`, `name`) | an auditorium in a cinema |
| `seat_types` | `seat_type` (natural key) | – | – | REGULAR / PREMIUM / RECLINER |
| `seats` | `seat_id` | `screen_id` → screens, `seat_type` → seat_types | (`screen_id`, `row_label`, `seat_number`) | one physical seat |
| `movies` | `movie_id` | – | (`title`, `language`) | a movie |
| `genres` | `genre_id` | – | (`name`) | a genre |
| `movie_genres` | (`movie_id`, `genre_id`) | both columns | – | "movie X has genre Y" |
| `shows` | `show_id` | `movie_id` → movies, `screen_id` → screens | EXCLUDE: no overlap per screen | one screening |
| `customers` | `customer_id` | `city_id` → cities (optional) | `lower(email)`, `phone` | a registered user |
| `bookings` | `booking_id` | `customer_id` → customers, `show_id` → shows | (`booking_id`, `show_id`) | one order |
| `tickets` | `ticket_id` | (`booking_id`, `show_id`) → bookings, `seat_id` → seats | (`show_id`, `seat_id`) **while BOOKED** | one seat sold in one booking |
| `payments` | `payment_id` | `booking_id` → bookings | (`booking_id`) | the payment of a booking |
| `reviews` | (`customer_id`, `movie_id`) | both columns | – | a customer's rating of a movie |

**Surrogate keys.** Most tables use an auto-generated `integer GENERATED ALWAYS AS IDENTITY` key: it never changes, is small (fast joins) and the database alone creates it. The natural business keys (for example *screen + row + seat number*) are still protected with `UNIQUE` constraints, so duplicates are impossible.
**Natural key.** `seat_types` uses its code (`'PREMIUM'`) as the key because it is short, never changes and makes the data readable.
**Composite keys.** The two pure junction tables (`movie_genres`, `reviews`) use the pair of foreign keys as the primary key, which also stops duplicates (a movie cannot get the same genre twice; a customer cannot review the same movie twice).

## 2.2 Relationships

| Relationship | Type | How it is implemented | Participation |
|---|---|---|---|
| city – cinemas | **1 : N** | `cinemas.city_id` FK | a cinema must have a city; a city may have none (Kolkata) |
| cinema – screens | **1 : N** | `screens.cinema_id` FK | |
| screen – seats | **1 : N** | `seats.screen_id` FK | |
| seat type – seats | **1 : N** | `seats.seat_type` FK | |
| movie – shows | **1 : N** | `shows.movie_id` FK | a movie may have no shows yet (*Galaxy Cricket League*) |
| screen – shows | **1 : N** | `shows.screen_id` FK + EXCLUDE (no overlap) | |
| city – customers | **1 : N** (optional) | `customers.city_id` FK, nullable | a customer may skip the city |
| customer – bookings | **1 : N** | `bookings.customer_id` FK | |
| show – bookings | **1 : N** | `bookings.show_id` FK | |
| booking – tickets | **1 : N** | `tickets.(booking_id, show_id)` composite FK | every booking has at least one ticket |
| booking – payment | **1 : 1** | `payments.booking_id` FK **+ UNIQUE** | |
| movies – genres | **M : N** | junction table `movie_genres` | |
| customers – movies (reviews) | **M : N** | junction table `reviews` (with `rating`, `comment`) | |
| bookings – seats (and shows – seats) | **M : N** | junction table `tickets` (with `price`, `status`) | |

### How the M:N relationships were resolved

A relational table cannot hold "a list of genres" in one column (that would break 1NF), so every many-to-many relationship gets its own **junction table** that holds one row per pair:

* **movies ↔ genres** → `movie_genres(movie_id, genre_id)`. One movie has many genres, one genre covers many movies. The pair is the primary key.
* **customers ↔ movies** → `reviews(customer_id, movie_id, rating, comment, created_at)`. The relationship has its own attributes (the rating), which live in the junction table. The pair is the primary key → one review per customer per movie.
* **bookings ↔ seats** → `tickets(ticket_id, booking_id, show_id, seat_id, price, status)`. One booking covers many seats; over time one seat is sold in many bookings (one per show). `tickets` has its own surrogate key because the pair (show, seat) can appear again after a cancellation – the rule "one *active* ticket per seat per show" is enforced by the partial unique index `uq_tickets_seat_per_show`.

### How the 1:1 relationship was made

`payments.booking_id` is a foreign key **and** `UNIQUE`. The foreign key says "a payment belongs to a booking"; the unique constraint says "a booking has at most one payment" – together that is 1:1. Payments are a separate table (not columns in `bookings`) because they have their own life cycle (paid → refunded), their own attributes, and in a real system they would be written by a payment gateway.

## 2.3 Mermaid source

```mermaid
erDiagram
    CITIES ||--o{ CINEMAS : "has"
    CINEMAS ||--|{ SCREENS : "has"
    SCREENS ||--|{ SEATS : "has"
    SEAT_TYPES ||--o{ SEATS : "classifies"
    MOVIES ||--o{ SHOWS : "is screened in"
    SCREENS ||--o{ SHOWS : "hosts"
    MOVIES ||--o{ MOVIE_GENRES : "has"
    GENRES ||--o{ MOVIE_GENRES : "tags"
    CITIES |o--o{ CUSTOMERS : "home city of"
    CUSTOMERS ||--o{ BOOKINGS : "makes"
    SHOWS ||--o{ BOOKINGS : "receives"
    BOOKINGS ||--|{ TICKETS : "contains"
    SEATS ||--o{ TICKETS : "sold as"
    BOOKINGS ||--|| PAYMENTS : "paid by"
    CUSTOMERS ||--o{ REVIEWS : "writes"
    MOVIES ||--o{ REVIEWS : "receives"

    CITIES {
        int city_id PK
        varchar name UK "with state"
        varchar state
    }
    CINEMAS {
        int cinema_id PK
        int city_id FK
        varchar name
        varchar address
    }
    SCREENS {
        int screen_id PK
        int cinema_id FK
        varchar name
        varchar screen_format "2D 3D IMAX 4DX"
    }
    SEAT_TYPES {
        varchar seat_type PK
        numeric price_multiplier
        varchar description
    }
    SEATS {
        int seat_id PK
        int screen_id FK
        char row_label
        smallint seat_number
        varchar seat_type FK
    }
    MOVIES {
        int movie_id PK
        varchar title
        varchar language
        smallint duration_min
        varchar certificate "U UA A S"
        date release_date
        text synopsis
        int rating_sum "denormalised"
        int rating_count "denormalised"
        numeric avg_rating "generated"
    }
    GENRES {
        smallint genre_id PK
        varchar name UK
    }
    MOVIE_GENRES {
        int movie_id PK, FK
        smallint genre_id PK, FK
    }
    SHOWS {
        int show_id PK
        int movie_id FK
        int screen_id FK
        timestamptz starts_at
        timestamptz ends_at "set by trigger"
        numeric base_price
    }
    CUSTOMERS {
        int customer_id PK
        varchar full_name
        varchar email UK
        varchar phone UK
        date date_of_birth
        int city_id FK "optional"
        timestamptz created_at
    }
    BOOKINGS {
        int booking_id PK
        int customer_id FK
        int show_id FK
        varchar status "CONFIRMED CANCELLED"
        timestamptz booked_at
        timestamptz cancelled_at
    }
    TICKETS {
        int ticket_id PK
        int booking_id FK
        int show_id FK "copy of booking show"
        int seat_id FK
        numeric price "price when sold"
        varchar status "BOOKED CANCELLED"
    }
    PAYMENTS {
        int payment_id PK
        int booking_id FK, UK
        numeric amount
        varchar method "UPI CARD NETBANKING WALLET"
        varchar status "SUCCESS REFUNDED"
        timestamptz paid_at
        numeric refund_amount
        timestamptz refunded_at
    }
    REVIEWS {
        int customer_id PK, FK
        int movie_id PK, FK
        smallint rating "1 to 5"
        varchar comment
        timestamptz created_at
    }
```

**Reading the crow's-foot symbols:** `||` exactly one · `|o` zero or one · `|{` one or more · `o{` zero or more.
