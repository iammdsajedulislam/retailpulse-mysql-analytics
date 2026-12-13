<div align="center">

# 🛒 RetailPulse: MySQL E-Commerce Database & Analytics

**A production-style MySQL 8 project: normalized schema, 1,000-customer synthetic dataset, every major SQL command explained with real results, stored procedures, triggers, security, and a 20-test CI suite.**

![MySQL](https://img.shields.io/badge/MySQL-8.0.31%2B-4479A1?logo=mysql&logoColor=white)
![SQL](https://img.shields.io/badge/SQL-8%2C800%2B%20lines-orange)
![Tests](https://img.shields.io/badge/tests-20%20passing-brightgreen)
![Data](https://img.shields.io/badge/synthetic%20data-1%2C000%20customers%20%C2%B7%201%2C000%20orders-blueviolet)
![Docker](https://img.shields.io/badge/Docker-ready-2496ED?logo=docker&logoColor=white)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

[Quick start](#-quick-start) · [SQL command reference](#-sql-command-reference) · [Screenshots](#-results--screenshots) · [Business insights](#-business-insights) · [Schema](#-database-design)

</div>

---

## 📌 Project overview

**RetailPulse** is a fictional US online retailer. This repository holds its full relational database: the kind of schema, data, and SQL layer you would find in a real company, built the way a senior database engineer would build it.

It has two goals:

1. **Show production practice:** 3NF design, constraints, indexing strategy, transactional stored procedures, audit triggers, role-based security, automated data-quality tests, and CI.
2. **Teach SQL:** **128 commented SQL blocks**. Every command (INNER, LEFT, RIGHT, FULL OUTER, CROSS and SELF JOIN, GROUP BY, HAVING, subqueries, CTEs, window functions, UNION, INTERSECT, EXCEPT, DDL, DML, TCL, DCL…) has a plain-English **`SUMMARY`** and a **`BUSINESS`** question, and runs on real data.

| | |
|---|---|
| **Database** | MySQL 8.0.31+ (InnoDB, utf8mb4) |
| **Tables** | 14 (12 core, plus an audit log and a KPI summary table) |
| **Synthetic data** | 1,000 customers · 1,000 orders · 2,343 order lines · 1,176 payments · 204 returns · 120 products · 600 inventory rows |
| **Time span** | Jan 2024 to Nov 2026 (snapshot date 2026-12-01) |
| **Objects** | 5 views · 2 functions · 5 procedures · 7 triggers · 1 scheduled event · 4 roles |
| **Quality** | 20 automated tests run on every push (GitHub Actions) |

---

## 🚀 Quick start

### Option A: local MySQL (one command)
```bash
git clone https://github.com/iammdsajedulislam/retailpulse-mysql-analytics.git
cd retailpulse-mysql-analytics
./scripts/run_all.sh                                   # uses: mysql -u root
# or with credentials:
MYSQL="mysql -h 127.0.0.1 -u root -pYourPassword" ./scripts/run_all.sh
```

### Option B: Docker (no MySQL install needed)
```bash
docker compose up -d                                   # builds DB + runs tests on first start
docker compose exec db mysql -uroot -proot retailpulse
```

### Option C: MySQL Workbench
Open and run the files in this order: `sql/01_schema/01_tables.sql` → `sql/02_data/01_seed_data.sql` → `sql/01_schema/02_indexes.sql` → `sql/03_views` → `sql/04_programmability` → `sql/07_security`. Then open any file in `sql/05_sql_reference/` and run the examples one by one.

**Expected output**
```text
▶ Schema & data
  • sql/01_schema/01_tables.sql
  • sql/02_data/01_seed_data.sql
  • sql/01_schema/02_indexes.sql
▶ Views
  • sql/03_views/01_views.sql
▶ Functions, procedures, triggers
  ...
▶ Data-quality tests
+---------+--------+-------------------------------------------------+------------+
| test_id | result | test_name                                       | violations |
+---------+--------+-------------------------------------------------+------------+
| T01     | PASS   | customers table has exactly 1,000 rows          |          0 |
| ...     | ...    | ...                                             |        ... |
| T20     | PASS   | test side effects cleaned up (1,000 orders)     |          0 |
+---------+--------+-------------------------------------------------+------------+
| All 20 tests passed |
✅ RetailPulse is ready:  mysql -u root retailpulse
```

Useful `make` targets: `make build` · `make test` · `make analytics` · `make data` · `make docker`

---

## 📚 SQL command reference

Every file below runs on its own against the dataset. Each example follows the same pattern:

```sql
-- -----------------------------------------------------------------------------
-- 3.3 LEFT JOIN   (LEFT OUTER JOIN)
-- SUMMARY : Returns ALL rows from the LEFT table plus matches from the right.
--           No match → right-side columns are NULL.
-- BUSINESS: "Every customer and their order count — including zero."
-- -----------------------------------------------------------------------------
SELECT c.customer_id, CONCAT(c.first_name, ' ', c.last_name) AS customer_name,
       COUNT(o.order_id) AS order_count
FROM customers c
LEFT JOIN orders o ON o.customer_id = c.customer_id
GROUP BY c.customer_id
ORDER BY order_count DESC;
```

| # | Command / concept | What it does (summary) | File |
|---|---|---|---|
| 1 | `SELECT`, `FROM`, aliases `AS` | Pick columns, rename and calculate them | [01_basic_queries.sql](sql/05_sql_reference/01_basic_queries.sql) |
| 2 | `WHERE`, `AND` / `OR` / `NOT` | Filter rows | 01 |
| 3 | `IN`, `BETWEEN`, `LIKE`, `REGEXP` | List, range and pattern filters | 01 |
| 4 | `IS NULL` / `IS NOT NULL` | Find missing values | 01 |
| 5 | `ORDER BY`, `LIMIT` / `OFFSET` | Sort and paginate | 01 |
| 6 | `DISTINCT` | Remove duplicates | 01 |
| 7 | `CASE WHEN`, `IF()` | If / else logic | 01 |
| 8 | `COALESCE`, `IFNULL`, `NULLIF`, `CAST` | Handle NULLs, convert types | 01 |
| 9 | `COUNT` `SUM` `AVG` `MIN` `MAX` | Aggregate functions | [02_aggregation.sql](sql/05_sql_reference/02_aggregation.sql) |
| 10 | `GROUP BY`, `HAVING` | Group rows, filter groups | 02 |
| 11 | Conditional aggregation (pivot) | `SUM(CASE …)` turns rows into columns | 02 |
| 12 | `WITH ROLLUP`, `GROUPING()` | Subtotals and grand totals | 02 |
| 13 | CUBE / GROUPING SETS emulation | `UNION ALL` of several groupings | 02 |
| 14 | `GROUP_CONCAT` | Aggregate text into a list | 02 |
| 15 | Median and `STDDEV` | Statistics with window functions | 02 |
| 16 | **`INNER JOIN`** / `JOIN` | Only rows that match in both tables | [03_joins.sql](sql/05_sql_reference/03_joins.sql) |
| 17 | Multi-table `JOIN` | orders → items → products → categories | 03 |
| 18 | **`LEFT JOIN`** | Keep every left row | 03 |
| 19 | Anti-join (`LEFT JOIN … IS NULL`) | Rows with **no** match | 03 |
| 20 | LEFT JOIN filter pitfall | `ON` vs `WHERE` placement | 03 |
| 21 | **`RIGHT JOIN`** | Keep every right row | 03 |
| 22 | **`FULL OUTER JOIN`** | All rows from both sides (`LEFT ∪ RIGHT`) | 03 |
| 23 | **`CROSS JOIN`** | Cartesian product / scaffold matrix | 03 |
| 24 | **`SELF JOIN`** | Employee → manager, market-basket pairs | 03 |
| 25 | `JOIN … USING`, `NATURAL JOIN` | Shorthand joins | 03 |
| 26 | Non-equi join | Join on a range | 03 |
| 27 | `LATERAL` join | Top-N per row | 03 |
| 28 | `UPDATE … JOIN` | Multi-table update | 03 |
| 29 | Scalar / list / correlated subqueries | Queries inside queries | [04_subqueries_ctes_sets.sql](sql/05_sql_reference/04_subqueries_ctes_sets.sql) |
| 30 | `EXISTS` / `NOT EXISTS`, `ANY` / `ALL` | Existence and comparison tests | 04 |
| 31 | Derived tables | Subquery in `FROM` | 04 |
| 32 | **CTE** `WITH …` | Readable step-by-step queries | 04 |
| 33 | **Recursive CTE** | Org chart, calendar generation | 04 |
| 34 | `UNION` vs `UNION ALL` | Stack results | 04 |
| 35 | `INTERSECT`, `EXCEPT` | Set intersection / difference | 04 |
| 36 | `ROW_NUMBER`, `RANK`, `DENSE_RANK` | Ranking | [05_window_functions.sql](sql/05_sql_reference/05_window_functions.sql) |
| 37 | Top-N per group | Rank then filter | 05 |
| 38 | Running total, moving average | `SUM/AVG OVER (ROWS BETWEEN …)` | 05 |
| 39 | `LAG`, `LEAD` | MoM / YoY growth, gaps between orders | 05 |
| 40 | `FIRST_VALUE`, `LAST_VALUE`, `NTH_VALUE` | Pick a row from the window | 05 |
| 41 | `NTILE`, `PERCENT_RANK`, `CUME_DIST` | Quartiles and percentiles | 05 |
| 42 | **DDL**: `CREATE`, `ALTER`, `DROP`, `TRUNCATE`, `CREATE INDEX`, `CREATE VIEW` | Define structure | [06_ddl_dml_tcl_dcl.sql](sql/05_sql_reference/06_ddl_dml_tcl_dcl.sql) |
| 43 | **DML**: `INSERT`, `INSERT … SELECT`, `UPDATE`, `DELETE`, `REPLACE` | Change data | 06 |
| 44 | **UPSERT**: `ON DUPLICATE KEY UPDATE` | Insert or update | 06 |
| 45 | **TCL**: `START TRANSACTION`, `COMMIT`, `ROLLBACK`, `SAVEPOINT` | All-or-nothing changes | 06 |
| 46 | **DCL**: `GRANT`, `REVOKE`, roles | Permissions | 06 + [security](sql/07_security/01_roles_and_users.sql) |
| 47 | String, date, numeric and JSON functions | Built-in toolbox | 06 |
| 48 | `EXPLAIN`, `EXPLAIN ANALYZE` | Query performance tuning | 06 |
| 49 | Stored functions and procedures, cursors, `SIGNAL` | Business logic in the DB | [functions_procedures.sql](sql/04_programmability/01_functions_procedures.sql) |
| 50 | Triggers, `EVENT` scheduler | Automation and auditing | [triggers.sql](sql/04_programmability/02_triggers.sql) |

---

## 📸 Results & screenshots

All screenshots are generated from **real query output** against this database by [`scripts/make_screenshots.py`](scripts/make_screenshots.py).

### INNER JOIN: orders with customer names
![INNER JOIN](docs/images/01_inner_join.png)

### LEFT JOIN: keeps customers with zero orders
628 of 1,000 customers signed up but have never ordered. A LEFT JOIN keeps them, while an INNER JOIN would silently drop them.
![LEFT JOIN](docs/images/02_left_join.png)

### FULL OUTER JOIN (LEFT ∪ RIGHT): payment reconciliation
MySQL has no `FULL OUTER JOIN` keyword, so it is emulated with `LEFT JOIN UNION RIGHT JOIN`. 938 orders reconcile with **0 mismatches**.
![FULL OUTER JOIN](docs/images/03_right_full_outer_join.png)

### SELF JOIN + recursive CTE: org chart
![Recursive CTE](docs/images/04_self_join_recursive_cte.png)

### CROSS JOIN: region × department revenue matrix
![CROSS JOIN](docs/images/05_cross_join.png)

### Window functions: top 2 products per department
![Window functions](docs/images/06_window_functions.png)

### GROUP BY … WITH ROLLUP: subtotals and grand total
![ROLLUP](docs/images/07_rollup.png)

### Automated test suite: 20 / 20 passing
![Tests](docs/images/11_test_suite.png)

---

## 💡 Business insights

[`sql/06_analytics/01_business_analytics.sql`](sql/06_analytics/01_business_analytics.sql) answers 10 stakeholder questions. Highlights:

| # | Question (stakeholder) | Key finding |
|---|---|---|
| Q1 | Yearly KPIs (CEO/CFO) | Net revenue grew **+37.7% in 2025** and **+15.9% in 2026 YTD** (Jan–Nov). AOV rose from $229 to $240. Gross margin is about 35%. |
| Q2 | Monthly trend (E-commerce) | Clear **Q4 seasonality**: order volume peaks in November–December every year. |
| Q3 | RFM segmentation (CRM) | **54 "Champions" (15% of buyers) generate 37% of revenue**. The 74 "At Risk" customers hold 29% and are the top win-back target. |
| Q4 | Cohort retention (Growth) | 2025 cohorts: 13–50% of new buyers order again within 3 months. |
| Q5 | Pareto 80/20 (CFO) | **35% of buyers drive 80% of revenue.** |
| Q6 | ABC inventory (Supply chain) | 54 "A" products = 70% of revenue. 22 A-item stock alerts need reordering. |
| Q7 | Returns (Quality) | Beauty & Health has the highest return rate (**14.0%**). "Changed mind" is the top reason. |
| Q8 | Sales-rep ranking (VP Sales) | The Southeast top rep beats the regional average by $6.3K. |
| Q9 | Delivery SLA (Operations) | Median delivery is 5.7–6.2 days. **Only 28–40% meet a 5-day SLA**, so this is an improvement area. |
| Q10 | Churn watchlist (Retention) | Lists high-value repeat buyers who are now 2–16× past their normal purchase gap. |

<details>
<summary><b>📊 Q1: executive KPI scorecard</b> (click to expand)</summary>

![KPI](docs/images/08_kpi_scorecard.png)
</details>

<details>
<summary><b>📊 Q3: RFM segmentation</b></summary>

![RFM](docs/images/09_rfm_segmentation.png)
</details>

<details>
<summary><b>📊 Q7: returns analysis</b></summary>

![Returns](docs/images/10_returns_analysis.png)
</details>

---

## 🗄 Database design

```mermaid
erDiagram
    REGIONS ||--o{ CUSTOMERS : "home of"
    REGIONS ||--o{ WAREHOUSES : hosts
    EMPLOYEES ||--o{ EMPLOYEES : manages
    CATEGORIES ||--o{ CATEGORIES : "parent of"
    CATEGORIES ||--o{ PRODUCTS : classifies
    SUPPLIERS ||--o{ PRODUCTS : supplies
    WAREHOUSES ||--o{ INVENTORY : stores
    PRODUCTS ||--o{ INVENTORY : "stocked as"
    CUSTOMERS ||--o{ ORDERS : places
    EMPLOYEES |o--o{ ORDERS : sells
    WAREHOUSES ||--o{ ORDERS : fulfils
    ORDERS ||--|{ ORDER_ITEMS : contains
    PRODUCTS ||--o{ ORDER_ITEMS : "sold as"
    ORDERS ||--o{ PAYMENTS : "paid by"
    ORDER_ITEMS ||--o| RETURNS : "may be returned"
```

**Engineering highlights**
- **3NF with no stored totals.** Money is derived from order lines through `v_order_summary`, so the order header and its lines can never disagree.
- **Price and cost frozen on every order line**, so margin history stays correct when catalog prices change.
- **`GENERATED` column** for `line_total`, and **CHECK constraints** everywhere (prices, dates, discounts, email regex).
- **ACID stored procedure** `sp_place_order`: JSON input, `JSON_TABLE` + cursor, `SELECT … FOR UPDATE` row locks (prevents overselling), and full rollback on any error.
- **Triggers** enforce the order-status state machine (`pending → processing → shipped → delivered → returned`) and write a JSON audit trail.
- **Security:** least-privilege roles (`retail_readonly`, `retail_app`, `retail_admin`) plus a row-level-security pattern using a `SQL SECURITY DEFINER` view.
- **Indexing:** composite, covering and functional (`LOWER(email)`) indexes, verified with `EXPLAIN ANALYZE`.

Full details: [docs/ERD.md](docs/ERD.md) · [docs/DATA_DICTIONARY.md](docs/DATA_DICTIONARY.md)

---

## 🧪 Synthetic data

Generated by [`scripts/generate_data.py`](scripts/generate_data.py) (Python + Faker). The generator uses a **fixed seed**, so every run produces the same data, and CI checks that the committed data still matches it.

Built-in realism: a growth trend with Q4 seasonality · Pareto-style buying · orders always after signup · status driven by order age · historical prices · Black Friday discounts · returns with a 15% restocking fee.

```bash
pip install -r requirements.txt
python scripts/generate_data.py      # writes data/*.csv and sql/02_data/01_seed_data.sql
```

The CSVs in [`data/`](data) can also be loaded straight into Power BI, Tableau or Excel.

---

## 📁 Project structure

```text
retailpulse-mysql-analytics/
├── sql/
│   ├── 01_schema/            01_tables.sql · 02_indexes.sql
│   ├── 02_data/              01_seed_data.sql           (generated, 1,000 customers/orders)
│   ├── 03_views/             01_views.sql               (semantic layer)
│   ├── 04_programmability/   functions, procedures, triggers, event
│   ├── 05_sql_reference/     01–06: every SQL command, commented
│   ├── 06_analytics/         10 business questions
│   └── 07_security/          roles, grants, row-level security
├── tests/                    test_data_quality.sql      (20 tests)
├── scripts/                  run_all.sh · generate_data.py · make_screenshots.py
├── data/                     12 CSV files
├── docs/                     ERD · data dictionary · images/
├── docker/ + docker-compose.yml
├── .github/workflows/ci.yml  MySQL 8 CI pipeline
└── Makefile
```

---

## 🤝 Contributing

Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for the SQL style guide and the PR checklist.

## 📄 License

[MIT](LICENSE). Free to use for learning, interviews and portfolios.

<div align="center">

**If this project helped you learn SQL, please ⭐ star the repo!**

</div>
