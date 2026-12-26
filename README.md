# Ticketing App

[![CI](https://github.com/zalfyputra/ticketing-app/actions/workflows/ci.yml/badge.svg)](https://github.com/zalfyputra/ticketing-app/actions/workflows/ci.yml)

A Rails API that sells concert and sports tickets without overselling. When 50 buyers race for the last 10 tickets, exactly 10 succeed, and a [concurrency spec](backend/spec/services/orders/reserve_concurrency_spec.rb) proves it.

It covers timed holds, Midtrans payments, e-tickets, organizer sales reports, and interactive API docs. Built with Ruby 3.4, Rails 8.1, PostgreSQL 17, Solid Queue, and RSpec.

- **[Backend](backend/README.md)**: how it works, how to try it, and its limitations
- **[Frontend](frontend/README.md)**: planned
