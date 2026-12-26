# Event Ticketing API

[![CI](https://github.com/zalfyputra/ticketing-app/actions/workflows/ci.yml/badge.svg)](https://github.com/zalfyputra/ticketing-app/actions/workflows/ci.yml)

A Rails API that sells concert and sports tickets without overselling: when 50 buyers race for 10 tickets, exactly 10 succeed. Customers have 10 minutes to pay through Midtrans, and unpaid tickets go back on sale 2 minutes later.

Ruby 3.4, Rails 8.1, PostgreSQL 17, Solid Queue, RSpec.

<!-- LIVE_DEMO: replace the next line with the deployed URL and its /api-docs link -->
Live demo: not deployed yet

API docs: run the app locally and open <http://localhost:3000/api-docs>.

## How overselling is prevented

[`Orders::Reserve`](app/services/orders/reserve.rb) checks and takes stock in one SQL statement:

```sql
UPDATE ticket_categories SET available_count = available_count - 2
WHERE id = 1 AND available_count >= 2
```

PostgreSQL locks the row for the update, so simultaneous buyers take turns and each one sees the current count. If no row changes, the answer is `409 sold_out`. A `CHECK (available_count >= 0)` constraint is the second line of defense.

```mermaid
sequenceDiagram
    actor C as Customer
    participant A as API
    participant D as PostgreSQL
    participant M as Midtrans
    participant J as Background job

    C->>A: Create order
    A->>D: Take stock and create pending order (one transaction)
    A->>M: Create payment page
    M-->>A: Payment URL
    A-->>C: 201 with payment URL

    alt Paid within 10 minutes
        C->>M: Pay
        M->>A: Signed notification
        A->>D: Lock order, mark paid, create tickets
    else Not paid
        J->>D: Mark expired and return stock (one transaction)
    end
```

The [concurrency spec](spec/services/orders/reserve_concurrency_spec.rb) runs 50 buyers in 50 threads against a real PostgreSQL database. To check that it catches the bug, the statement was temporarily replaced with a separate read and write: all 50 buyers got a reservation, for 10 tickets.

Other cases it handles:

- **Repeated requests:** the same `Idempotency-Key` returns the same order while that order is pending or paid.
- **Purchase limit:** a lock on the customer row keeps simultaneous orders within the limit per event (4 by default).
- **Payment against expiry:** both change the order only from `pending`, so only one wins. Tickets stay held for 2 minutes after the payment deadline, because the notice of a last-second payment arrives later. A notice that comes after that is flagged for a refund.
- **Forged or repeated notifications:** the [webhook](app/controllers/api/v1/webhooks/midtrans_controller.rb) checks the signature and the amount, and issues tickets only once.

## Try it in two minutes

Start the app ([local setup](#local-setup)), then paste this into a terminal. It needs `jq` and `uuidgen`.

```bash
API=http://localhost:3000/api/v1

# List events, then pick the first one and its first ticket category
curl -s $API/events | jq '.data[] | {id, title}'
EVENT=$(curl -s $API/events | jq '.data[0].id')
CATEGORY=$(curl -s $API/events/$EVENT | jq '.data.ticket_categories[0].id')

# Sign up with a new email and keep the token
TOKEN=$(curl -s $API/registrations -H 'Content-Type: application/json' \
  -d "{\"name\": \"Demo\", \"email\": \"demo-$(uuidgen)@example.com\", \"password\": \"password123\"}" | jq -r .data.token)

# Order 2 tickets
curl -s $API/events/$EVENT/orders -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -H "Idempotency-Key: $(uuidgen)" \
  -d "{\"ticket_category_id\": $CATEGORY, \"quantity\": 2}" | jq

# Read the latest order back
curl -s $API/orders -H "Authorization: Bearer $TOKEN" | jq '.data[0]'
```

Without a Midtrans key, creating the order answers `502`. The order is then `cancelled` and its tickets are back on sale:

```json
{ "error": { "code": "payment_provider_error", "message": "The payment provider is unavailable, try again later.", "details": {} } }
```

With a key, it answers `201` and `payment_url` opens the payment page.

Three demo customers also exist: `budi@example.com`, `siti@example.com` and `andi@example.com`, all with the password `password123`. Everyone who uses one shares its limit of 4 tickets per event. To log in as one:

```bash
TOKEN=$(curl -s $API/session -H 'Content-Type: application/json' \
  -d '{"email": "budi@example.com", "password": "password123"}' | jq -r .data.token)
```

Organizers create events and read sales. On a local server, log in as `organizer@example.com` with `password123` to try the organizer endpoints. The live organizer password is private, so here is a sales report, `GET /api/v1/organizer/events/{id}/sales`:

```json
{
  "data": {
    "ticket_categories": [
      { "id": 1, "name": "Festival", "quota": 500, "sold": 2, "held": 1, "available": 497, "revenue_idr": 5000000 },
      { "id": 2, "name": "CAT 1", "quota": 200, "sold": 1, "held": 0, "available": 199, "revenue_idr": 3500000 },
      { "id": 3, "name": "CAT 3", "quota": 1000, "sold": 0, "held": 0, "available": 1000, "revenue_idr": 0 }
    ]
  }
}
```

## Pay with a test card

Payments use the Midtrans sandbox, so no real money moves. Use CVV `123`, OTP `112233` and any future expiry date ([Midtrans docs](https://docs.midtrans.com/docs/testing-payment-on-sandbox)).

| Card number | Result |
|---|---|
| `4811 1111 1111 1114` | Accepted |
| `4911 1111 1111 1113` | Denied |

An order becomes `paid` when Midtrans notifies the API. In the Midtrans dashboard, open Settings > Configuration and set "Payment Notification URL" to `https://<your-host>/api/v1/webhooks/midtrans`. Midtrans cannot reach `localhost`, so a local server needs a public tunnel.

## Local setup

You need Ruby 3.4.13 and PostgreSQL 17. The app expects a local server where your OS user can create databases; otherwise set `PGHOST`, `PGUSER` and `PGPASSWORD`.

Do not put `DATABASE_URL` in `.env`. The test environment reads that file too, so the specs would run against that database and delete its rows.

```bash
git clone https://github.com/zalfyputra/ticketing-app.git
cd ticketing-app/backend
cp .env.example .env
bundle install
bin/rails db:prepare db:seed
bin/rails server
```

Run the checks with `bundle exec rspec`, `bin/rubocop` and `bundle exec brakeman -q`. Seeding again adds only missing records; it does not reset stock, orders or dates.

The demo events stop being on sale about 29 days after seeding. `bin/rails db:seed:replant` creates them again with fresh dates, but it first erases **all** data in the database. In production, Rails refuses to run it unless you also set `DISABLE_DATABASE_ENVIRONMENT_CHECK=1`.

| Variable | Purpose | Required |
|---|---|---|
| `DATABASE_URL` | PostgreSQL connection | In production |
| `RAILS_MASTER_KEY` | Decrypts the Rails credentials | In production |
| `SOLID_QUEUE_IN_PUMA` | Runs background jobs inside the web server | Yes, or unpaid orders do not expire (unless you run `bin/jobs`) |
| `MIDTRANS_SERVER_KEY` | Sandbox server key: opens payment pages and verifies notifications | To take payments |
| `ORGANIZER_PASSWORD` | Password of the seeded organizer, `organizer@example.com` | To seed production. Elsewhere it defaults to `password123` |
| `DEMO_PASSWORD` | Password of the three demo customers | No, defaults to `password123` |
| `SMTP_ADDRESS` and `MAIL_FROM` | Mail server and sender of e-ticket emails. Set both | No. Without `SMTP_ADDRESS`, production sends no email |
| `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD` | Mail server details | No, the port defaults to 587 |

[`render.yaml`](render.yaml) describes the Render deployment: one web service and one database.

## Tradeoffs and limitations

- **One service:** the API and the background jobs share one process group and one database. That is simple to run, but they cannot scale separately.
- **Rate limits are per process:** counts live in memory, so a second process would double the limits. A shared store would fix it.
- **One person can use many accounts:** the purchase limit is per account, and registrations are limited only by IP address. Someone with many accounts can still hold stock without paying.
- **Refunds are manual:** a payment that arrives after its order ended is flagged and logged. Someone must refund it in Midtrans.
- **No status check against Midtrans:** if every retry of a notification fails, the payment is missed.
- **Sandbox payments only:** the sandbox address is fixed in the code.
- **Render's free plan:** the service sleeps after 15 minutes without traffic, takes about a minute to wake, and expires no orders while asleep. The database expires after 30 days. SMTP ports are blocked, so e-ticket emails are not sent; tickets still appear in the order.
- **Organizers can edit published events:** buyers are not told about changes.
