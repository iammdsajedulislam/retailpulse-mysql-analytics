# Contributing to RetailPulse

Thanks for your interest! Bug fixes, new SQL examples, extra analytics questions and documentation improvements are all welcome.

## Getting started
1. Fork the repo and create a branch: `git checkout -b feature/my-change`
2. Build the database locally: `./scripts/run_all.sh` (needs MySQL 8.0.31+, or run `docker compose up -d`)
3. Make your change, then run `make test`. All 20 tests must pass.
4. Open a pull request using the PR template.

## SQL style guide
- **Keywords in UPPERCASE**, identifiers in `snake_case`.
- Write join types explicitly: `INNER JOIN`, `LEFT JOIN` (not bare `JOIN` in production files).
- Use short, meaningful table aliases (`o` for orders, `oi` for order_items, `c` for customers).
- Use typed date literals: `DATE '2026-01-01'`.
- Every new example **must** have a header block:
  ```sql
  -- -----------------------------------------------------------------------------
  -- 3.14 <Command name>
  -- SUMMARY : <what the command does, in plain English>
  -- BUSINESS: "<the business question it answers>"
  -- -----------------------------------------------------------------------------
  ```
- Examples that change data must be wrapped in `START TRANSACTION … ROLLBACK`, so the seed data stays intact.

## Changing the dataset
Never edit `sql/02_data/01_seed_data.sql` or `data/*.csv` by hand. Change `scripts/generate_data.py`, then run `make data`. CI checks that the committed data matches the generator.

## Screenshots
If you change a query that appears in the README, regenerate the images with `python scripts/make_screenshots.py`.
