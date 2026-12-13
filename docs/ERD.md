# Entity-Relationship Diagram

GitHub renders this Mermaid diagram automatically.

```mermaid
erDiagram
    REGIONS     ||--o{ CUSTOMERS   : "home of"
    REGIONS     ||--o{ WAREHOUSES  : "hosts"
    REGIONS     ||--o{ EMPLOYEES   : "covers"
    EMPLOYEES   ||--o{ EMPLOYEES   : "manages (self-join)"
    CATEGORIES  ||--o{ CATEGORIES  : "parent of (self-join)"
    CATEGORIES  ||--o{ PRODUCTS    : "classifies"
    SUPPLIERS   ||--o{ PRODUCTS    : "supplies"
    WAREHOUSES  ||--o{ INVENTORY   : "stores"
    PRODUCTS    ||--o{ INVENTORY   : "stocked as"
    CUSTOMERS   ||--o{ ORDERS      : "places"
    EMPLOYEES   |o--o{ ORDERS      : "sells (B2B / store)"
    WAREHOUSES  ||--o{ ORDERS      : "fulfils"
    ORDERS      ||--|{ ORDER_ITEMS : "contains"
    PRODUCTS    ||--o{ ORDER_ITEMS : "sold as"
    ORDERS      ||--o{ PAYMENTS    : "paid by"
    ORDER_ITEMS ||--o| RETURNS     : "may be returned"

    CUSTOMERS {
        int customer_id PK
        varchar email UK
        smallint region_id FK
        enum segment
        date signup_date
    }
    ORDERS {
        int order_id PK
        int customer_id FK
        int employee_id FK "nullable"
        smallint warehouse_id FK
        datetime order_date
        enum status
        enum channel
        numeric shipping_fee
    }
    ORDER_ITEMS {
        int order_item_id PK
        int order_id FK
        int product_id FK
        smallint quantity
        numeric unit_price "frozen at sale"
        numeric unit_cost "frozen at sale"
        numeric discount_pct
        numeric line_total "GENERATED"
    }
    PRODUCTS {
        int product_id PK
        varchar sku UK
        smallint category_id FK
        int supplier_id FK
        numeric unit_price
        numeric unit_cost
    }
    INVENTORY {
        smallint warehouse_id PK,FK
        int product_id PK,FK
        int qty_on_hand
        int reorder_level
    }
    PAYMENTS {
        int payment_id PK
        int order_id FK
        enum method
        enum status
        numeric amount
    }
    RETURNS {
        int return_id PK
        int order_item_id FK,UK
        varchar reason
        numeric refund_amount
    }
    EMPLOYEES {
        int employee_id PK
        int manager_id FK
        varchar job_title
    }
    CATEGORIES {
        smallint category_id PK
        smallint parent_category_id FK
    }
```

## Design decisions

| Decision | Why |
|---|---|
| **3NF, no stored order totals** | Totals come from `order_items` through `v_order_summary`, so the header and the lines can never disagree. |
| **Price and cost frozen on `order_items`** | Catalog price changes don't rewrite history, so margin reporting stays correct. |
| **`line_total` as a `GENERATED` column** | The database computes it once, consistently, and nobody can write a wrong value. |
| **ENUM types for status, channel and payment** | They document themselves, are compact (1–2 bytes), and reject invalid values. |
| **Workload-driven indexes** | InnoDB indexes every foreign key automatically. Extra composite, covering and functional indexes target the reporting workload. |
| **Covering and functional indexes** | `ix_order_items_cover` answers revenue queries from the index alone ("Using index"). `LOWER(email)` makes email lookups case-insensitive. |
| **Self-referencing hierarchies** | `employees.manager_id` and `categories.parent_category_id` show recursive CTEs and self joins in action. |
| **Audit as JSON** | Triggers store before and after images with `JSON_OBJECT`, so the audit trail can be queried with JSON functions. |
