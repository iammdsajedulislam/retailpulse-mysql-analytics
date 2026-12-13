#!/usr/bin/env python3
"""
RetailPulse synthetic data generator
====================================
Produces a realistic, referentially-consistent dataset for the RetailPulse MySQL schema:

    * 1,000 customers   * 1,000 orders   * ~2,500 order lines
    * 120 products, 25 suppliers, 20 categories, 5 warehouses, 30 employees
    * payments, returns and inventory derived from the order history

Realism built in:
    * Growth trend + Q4 seasonality in order volume
    * Pareto-style customer purchasing (a few heavy buyers, many one-timers)
    * Orders always placed after the customer's signup date
    * Status lifecycle driven by order age (recent orders still open)
    * Historical prices (price/cost frozen on the order line)

Deterministic: fixed RNG seed → identical output on every run.

Outputs
    data/*.csv                      – one CSV per table (for BI tools / \\copy)
    sql/02_data/01_seed_data.sql    – portable INSERT script

Usage
    pip install faker
    python scripts/generate_data.py
"""
from __future__ import annotations

import csv
import math
import random
from datetime import date, datetime, timedelta
from decimal import ROUND_HALF_UP, Decimal
from pathlib import Path

from faker import Faker

SEED = 20261213
N_CUSTOMERS = 1000
N_ORDERS = 1000
N_PRODUCTS = 120
SNAPSHOT = date(2026, 12, 1)           # "today" for the dataset
ORDER_START = date(2024, 1, 1)
ORDER_END = date(2026, 11, 30)

random.seed(SEED)
fake = Faker("en_US")
Faker.seed(SEED)

ROOT = Path(__file__).resolve().parents[1]
DATA_DIR = ROOT / "data"
SQL_FILE = ROOT / "sql" / "02_data" / "01_seed_data.sql"

# --------------------------------------------------------------------------- #
# Reference data
# --------------------------------------------------------------------------- #
REGIONS = ["Northeast", "Southeast", "Midwest", "Southwest", "West"]
CITIES = {
    1: ["New York", "Boston", "Philadelphia", "Pittsburgh", "Hartford"],
    2: ["Atlanta", "Miami", "Charlotte", "Nashville", "Orlando"],
    3: ["Chicago", "Detroit", "Minneapolis", "Columbus", "St. Louis"],
    4: ["Dallas", "Houston", "Phoenix", "Austin", "Albuquerque"],
    5: ["Los Angeles", "San Francisco", "Seattle", "Denver", "Portland"],
}
REGION_WEIGHTS = [0.24, 0.21, 0.18, 0.17, 0.20]

# parent -> (children, price range, cost ratio range)
CATALOG = {
    "Electronics":       (["Smartphones & Accessories", "Computers & Tablets", "Audio"], (25, 1400), (0.62, 0.80)),
    "Home & Kitchen":    (["Cookware", "Home Decor"], (12, 350), (0.45, 0.65)),
    "Fashion":           (["Men's Apparel", "Women's Apparel", "Footwear"], (15, 220), (0.30, 0.50)),
    "Sports & Outdoors": (["Fitness Equipment", "Camping & Hiking"], (10, 600), (0.45, 0.65)),
    "Beauty & Health":   (["Skincare", "Personal Care"], (6, 120), (0.30, 0.50)),
    "Books & Media":     (["Books", "Video Games"], (8, 70), (0.50, 0.70)),
}
NOUNS = {
    "Smartphones & Accessories": ["Phone Case", "USB-C Charger", "Power Bank", "Screen Protector", "Smartphone"],
    "Computers & Tablets": ["Laptop", "Tablet", "Wireless Mouse", "Mechanical Keyboard", "27in Monitor"],
    "Audio": ["Wireless Earbuds", "Bluetooth Speaker", "Over-Ear Headphones", "Soundbar"],
    "Cookware": ["Non-Stick Pan", "Chef Knife", "Dutch Oven", "Air Fryer", "Cutting Board"],
    "Home Decor": ["Table Lamp", "Throw Pillow", "Wall Clock", "Area Rug", "Scented Candle"],
    "Men's Apparel": ["Oxford Shirt", "Chino Pants", "Hoodie", "Denim Jacket"],
    "Women's Apparel": ["Midi Dress", "Cardigan", "Yoga Leggings", "Blouse"],
    "Footwear": ["Running Shoes", "Leather Boots", "Sneakers", "Sandals"],
    "Fitness Equipment": ["Yoga Mat", "Dumbbell Set", "Resistance Bands", "Exercise Bike"],
    "Camping & Hiking": ["2-Person Tent", "Sleeping Bag", "Hiking Backpack", "Headlamp"],
    "Skincare": ["Vitamin C Serum", "Moisturizer", "Sunscreen SPF50", "Face Cleanser"],
    "Personal Care": ["Electric Toothbrush", "Hair Dryer", "Beard Trimmer", "Body Wash"],
    "Books": ["SQL Handbook", "Mystery Novel", "Cookbook", "Business Strategy Book"],
    "Video Games": ["Racing Game", "RPG Adventure", "Puzzle Game", "Sports Game"],
}
ADJ = ["Pro", "Ultra", "Classic", "Essential", "Premium", "Eco", "Max", "Lite", "Smart", "Signature"]

CHANNELS = (["web", "mobile_app", "marketplace", "store"], [0.42, 0.33, 0.15, 0.10])
PAY_METHODS = (["credit_card", "debit_card", "paypal", "bank_transfer", "cash_on_delivery", "wallet"],
               [0.40, 0.18, 0.17, 0.08, 0.05, 0.12])
RETURN_REASONS = (["damaged", "wrong_item", "not_as_described", "changed_mind", "late_delivery", "defective"],
                  [0.18, 0.12, 0.20, 0.25, 0.10, 0.15])


def wchoice(options_weights):
    opts, w = options_weights
    return random.choices(opts, weights=w, k=1)[0]


def money(x) -> float:
    """Round half-up to cents, exactly like MySQL DECIMAL ROUND()."""
    return float(Decimal(str(x)).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP))


def rand_date(start: date, end: date) -> date:
    return start + timedelta(days=random.randint(0, (end - start).days))


def ts(d: date, hour_lo=7, hour_hi=23) -> datetime:
    return datetime(d.year, d.month, d.day, random.randint(hour_lo, hour_hi),
                    random.randint(0, 59), random.randint(0, 59))


def dt(x: datetime | None) -> str | None:
    """MySQL DATETIME literal."""
    return x.strftime("%Y-%m-%d %H:%M:%S") if x else None


# --------------------------------------------------------------------------- #
# Build tables
# --------------------------------------------------------------------------- #
tables: dict[str, tuple[list[str], list[list]]] = {}

# regions
tables["regions"] = (["region_id", "region_name", "country"],
                     [[i + 1, r, "United States"] for i, r in enumerate(REGIONS)])

# categories (parents first, then children)
cat_rows, child_meta = [], {}   # child_id -> (name, price range, cost ratio)
cid = 0
parent_ids = {}
for parent in CATALOG:
    cid += 1
    parent_ids[parent] = cid
    cat_rows.append([cid, parent, None])
for parent, (children, pr, cr) in CATALOG.items():
    for child in children:
        cid += 1
        cat_rows.append([cid, child, parent_ids[parent]])
        child_meta[cid] = (child, pr, cr)
tables["categories"] = (["category_id", "category_name", "parent_category_id"], cat_rows)

# suppliers
sup_rows, used = [], set()
countries = ["United States"] * 10 + ["China"] * 5 + ["Germany", "Vietnam", "Mexico", "India", "Japan", "Canada", "South Korea"]
while len(sup_rows) < 25:
    name = fake.company()
    if name in used:
        continue
    used.add(name)
    slug = "".join(ch for ch in name.lower() if ch.isalnum())[:18]
    sup_rows.append([len(sup_rows) + 1, name, random.choice(countries), f"sales@{slug}.com",
                     random.randint(3, 45), round(random.uniform(2.8, 5.0), 1)])
tables["suppliers"] = (["supplier_id", "supplier_name", "country", "contact_email", "lead_time_days", "rating"], sup_rows)

# warehouses: one per region
wh_rows = [[i, f"{REGIONS[i-1]} Fulfillment Center", CITIES[i][0], i, random.choice([40000, 60000, 80000])]
           for i in range(1, 6)]
tables["warehouses"] = (["warehouse_id", "warehouse_name", "city", "region_id", "capacity_units"], wh_rows)

# employees: CEO -> 2 VPs -> 5 regional managers -> 22 reps
emp_rows, emails = [], set()


def new_emp(title, manager, region, hire_lo, hire_hi, sal_lo, sal_hi):
    while True:
        fn, ln = fake.first_name(), fake.last_name()
        em = f"{fn}.{ln}@retailpulse.com".lower()
        if em not in emails:
            emails.add(em)
            break
    eid = len(emp_rows) + 1
    emp_rows.append([eid, fn, ln, em, title, manager, region,
                     rand_date(hire_lo, hire_hi), round(random.uniform(sal_lo, sal_hi), -2), True])
    return eid


ceo = new_emp("Chief Executive Officer", None, None, date(2015, 1, 1), date(2015, 6, 1), 280000, 320000)
vp_sales = new_emp("VP of Sales", ceo, None, date(2016, 1, 1), date(2018, 1, 1), 190000, 220000)
vp_ops = new_emp("VP of Operations", ceo, None, date(2016, 1, 1), date(2018, 1, 1), 180000, 210000)
managers = {r: new_emp("Regional Sales Manager", vp_sales, r, date(2018, 1, 1), date(2021, 12, 31), 110000, 140000)
            for r in range(1, 6)}
reps_by_region: dict[int, list[int]] = {r: [] for r in range(1, 6)}
for i in range(22):
    r = (i % 5) + 1
    reps_by_region[r].append(new_emp("Sales Representative", managers[r], r, date(2019, 1, 1), date(2024, 6, 30), 52000, 78000))
emp_rows[-1][9] = False      # one inactive rep (tests is_active filters)
tables["employees"] = (["employee_id", "first_name", "last_name", "email", "job_title", "manager_id", "region_id",
                        "hire_date", "salary", "is_active"], emp_rows)

# customers
cust_rows, cust_emails = [], set()
signup_start, signup_end = date(2023, 6, 1), date(2026, 11, 15)
span = (signup_end - signup_start).days
domains = ["gmail.com", "yahoo.com", "outlook.com", "icloud.com", "hotmail.com", "proton.me"]
for cid in range(1, N_CUSTOMERS + 1):
    g = random.choices(["M", "F", "O"], weights=[0.48, 0.49, 0.03])[0]
    fn = fake.first_name_male() if g == "M" else fake.first_name_female() if g == "F" else fake.first_name()
    ln = fake.last_name()
    base = f"{fn}.{ln}".lower().replace("'", "")
    em, k = f"{base}@{random.choice(domains)}", 1
    while em in cust_emails:
        k += 1
        em = f"{base}{k}@{random.choice(domains)}"
    cust_emails.add(em)
    # sqrt skew → more recent signups (business growth)
    signup = signup_start + timedelta(days=int(span * math.sqrt(random.random())))
    region = random.choices(range(1, 6), weights=REGION_WEIGHTS)[0]
    seg = random.choices(["consumer", "small_business", "corporate"], weights=[0.80, 0.14, 0.06])[0]
    birth = fake.date_of_birth(minimum_age=19, maximum_age=75) if random.random() > 0.04 else None
    phone = f"+1-{random.randint(201, 989)}-{random.randint(200, 999)}-{random.randint(1000, 9999)}" \
        if random.random() > 0.08 else None
    created = ts(signup)
    cust_rows.append([cid, fn, ln, em, phone, g, birth, random.choice(CITIES[region]), region, seg,
                      signup, random.random() > 0.05, dt(created), dt(created)])
tables["customers"] = (["customer_id", "first_name", "last_name", "email", "phone", "gender", "birth_date", "city",
                        "region_id", "segment", "signup_date", "is_active", "created_at", "updated_at"], cust_rows)

# products
prod_rows, prod_names = [], set()
child_ids = list(child_meta)
for pid in range(1, N_PRODUCTS + 1):
    cat = child_ids[(pid - 1) % len(child_ids)] if pid <= len(child_ids) * 2 else random.choice(child_ids)
    cname, (plo, phi), (clo, chi) = child_meta[cat]
    while True:
        name = f"{random.choice(ADJ)} {random.choice(NOUNS[cname])}"
        if name not in prod_names:
            prod_names.add(name)
            break
    price = round(math.exp(random.uniform(math.log(plo), math.log(phi))), 0) - 0.01
    cost = round(price * random.uniform(clo, chi), 2)
    prod_rows.append([pid, f"RP-{cat:02d}-{pid:04d}", name, cat, random.randint(1, 25), price, cost,
                      round(random.uniform(0.1, 12), 2), random.random() > 0.04, rand_date(date(2022, 1, 1), date(2024, 6, 1))])
tables["products"] = (["product_id", "sku", "product_name", "category_id", "supplier_id", "unit_price", "unit_cost",
                       "weight_kg", "is_active", "launched_on"], prod_rows)
products = {p[0]: p for p in prod_rows}
# popularity weights: cheaper items sell more often
pop_weight = {p[0]: 1 / math.sqrt(p[5]) for p in prod_rows}

# inventory
inv_rows = []
for w in range(1, 6):
    for p in prod_rows:
        reorder = random.choice([10, 15, 20, 25, 30])
        qty = 0 if random.random() < 0.03 else random.randint(0, 400)
        inv_rows.append([w, p[0], qty, reorder, rand_date(date(2026, 8, 1), date(2026, 11, 28))])
tables["inventory"] = (["warehouse_id", "product_id", "qty_on_hand", "reorder_level", "last_restocked"], inv_rows)

# --------------------------------------------------------------------------- #
# Orders, items, payments, returns
# --------------------------------------------------------------------------- #
# order dates: linear growth + Q4 seasonality, sampled via rejection
SEASON = {1: 0.80, 2: 0.75, 3: 0.90, 4: 0.90, 5: 0.95, 6: 0.95, 7: 1.00, 8: 1.00, 9: 0.95, 10: 1.05, 11: 1.45, 12: 1.60}
total_days = (ORDER_END - ORDER_START).days


def sample_order_date() -> date:
    while True:
        d = ORDER_START + timedelta(days=random.randint(0, total_days))
        w = (0.55 + 0.9 * (d - ORDER_START).days / total_days) * SEASON[d.month]
        if random.random() < w / 2.2:
            return d


order_dates = sorted(sample_order_date() for _ in range(N_ORDERS))
# customer propensity (log-normal → Pareto-like); ~25% of customers never order
propensity = {c[0]: (random.lognormvariate(0, 0.75) if random.random() > 0.25 else 0.0) for c in cust_rows}
cust_by_id = {c[0]: c for c in cust_rows}

ord_rows, item_rows, pay_rows, ret_rows = [], [], [], []
item_id = pay_id = ret_id = 0
for oid, od in enumerate(order_dates, start=1):
    eligible = [c for c in cust_rows if c[10] <= od and propensity[c[0]] > 0]
    if not eligible:   # very early dates: allow any customer already signed up
        eligible = [c for c in cust_rows if c[10] <= od] or [min(cust_rows, key=lambda c: c[10])]
    cust = random.choices(eligible, weights=[propensity[c[0]] or 0.05 for c in eligible])[0]
    cust_id, region, segment = cust[0], cust[8], cust[9]
    order_ts = ts(od)
    if order_ts.date() < cust[10]:
        order_ts = ts(cust[10])

    channel = wchoice(CHANNELS)
    employee = random.choice(reps_by_region[region]) if (segment != "consumer" or channel == "store") else None
    warehouse = region if random.random() < 0.85 else random.randint(1, 5)

    age = (SNAPSHOT - order_ts.date()).days
    if age <= 2:
        status = random.choice(["pending", "processing"])
    elif age <= 6:
        status = random.choice(["processing", "shipped", "shipped"])
    else:
        status = random.choices(["delivered", "cancelled", "returned"], weights=[0.90, 0.06, 0.04])[0]

    shipped = delivered = None
    if status in ("shipped", "delivered", "returned"):
        shipped = order_ts + timedelta(hours=random.randint(6, 72))
    if status in ("delivered", "returned"):
        delivered = shipped + timedelta(days=random.randint(1, 7), hours=random.randint(0, 12))

    # lines
    n_lines = random.choices([1, 2, 3, 4, 5], weights=[0.30, 0.30, 0.20, 0.12, 0.08])[0]
    chosen = set()
    while len(chosen) < n_lines:
        chosen.add(random.choices(list(pop_weight), weights=list(pop_weight.values()))[0])
    year_factor = {2024: 0.94, 2025: 0.97, 2026: 1.00}[od.year]
    subtotal = 0.0
    lines = []
    for pid in sorted(chosen):
        p = products[pid]
        qmax = 10 if segment != "consumer" else 3
        qty = random.choices(range(1, qmax + 1), weights=[1 / (i ** 1.6) for i in range(1, qmax + 1)])[0]
        price = round(p[5] * year_factor, 2)
        cost = round(p[6] * year_factor, 2)
        disc = random.choices([0, 0.05, 0.10, 0.15, 0.20, 0.30], weights=[0.62, 0.12, 0.12, 0.07, 0.05, 0.02])[0]
        if od.month == 11 and od.day >= 24 and disc < 0.15:   # Black Friday week
            disc = 0.20
        item_id += 1
        line_total = money(Decimal(str(qty)) * Decimal(str(price)) * (1 - Decimal(str(disc))))
        subtotal += line_total
        item_rows.append([item_id, oid, pid, qty, price, cost, disc])
        lines.append((item_id, line_total))

    shipping = 0.0 if subtotal >= 75 or channel == "store" else random.choice([5.99, 7.99, 12.99])
    ord_rows.append([oid, cust_id, employee, warehouse, dt(order_ts), status, channel, shipping,
                     dt(shipped), dt(delivered), dt(order_ts), dt(delivered or shipped or order_ts)])

    # payments
    method = wchoice(PAY_METHODS)
    amount = money(Decimal(str(round(subtotal, 2))) + Decimal(str(shipping)))
    pay_ts = order_ts + timedelta(minutes=random.randint(0, 30))
    if status == "cancelled":
        if random.random() < 0.5:
            pay_id += 1
            pay_rows.append([pay_id, oid, method, "failed", amount, dt(pay_ts)])
    elif status == "pending":
        pay_id += 1
        pay_rows.append([pay_id, oid, method, "authorized", amount, dt(pay_ts)])
    else:
        pay_id += 1
        pay_rows.append([pay_id, oid, method, "captured", amount, dt(pay_ts)])

    # returns: whole order for 'returned', ~5% of lines for 'delivered'
    if status in ("returned", "delivered"):
        for li, lt in lines:
            if status == "returned" or random.random() < 0.05:
                rdate = (delivered + timedelta(days=random.randint(2, 25))).date()
                if rdate > SNAPSHOT:
                    if status == "delivered":
                        continue
                    rdate = SNAPSHOT
                reason = wchoice(RETURN_REASONS)
                refund = money(Decimal(str(lt)) * Decimal("0.85" if reason == "changed_mind" else "1"))   # 15% restocking fee
                ret_id += 1
                ret_rows.append([ret_id, li, rdate, reason, refund])
                pay_id += 1
                pay_rows.append([pay_id, oid, method, "refunded", refund,
                                 dt(datetime(rdate.year, rdate.month, rdate.day, 12))])

tables["orders"] = (["order_id", "customer_id", "employee_id", "warehouse_id", "order_date", "status", "channel",
                     "shipping_fee", "shipped_date", "delivered_date", "created_at", "updated_at"], ord_rows)
tables["order_items"] = (["order_item_id", "order_id", "product_id", "quantity", "unit_price", "unit_cost",
                          "discount_pct"], item_rows)
tables["payments"] = (["payment_id", "order_id", "method", "status", "amount", "paid_at"], pay_rows)
tables["returns"] = (["return_id", "order_item_id", "return_date", "reason", "refund_amount"], ret_rows)

# --------------------------------------------------------------------------- #
# Writers
# --------------------------------------------------------------------------- #
LOAD_ORDER = ["regions", "categories", "suppliers", "warehouses", "employees", "customers", "products",
              "inventory", "orders", "order_items", "payments", "returns"]


def sql_lit(v) -> str:
    if v is None:
        return "NULL"
    if isinstance(v, bool):
        return "TRUE" if v else "FALSE"
    if isinstance(v, (int, float)):
        return repr(v)
    return "'" + str(v).replace("'", "''") + "'"


def write_csvs():
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    for t in LOAD_ORDER:
        cols, rows = tables[t]
        with open(DATA_DIR / f"{t}.csv", "w", newline="", encoding="utf-8") as f:
            w = csv.writer(f)
            w.writerow(cols)
            w.writerows([["" if v is None else v for v in r] for r in rows])


def write_sql():
    SQL_FILE.parent.mkdir(parents=True, exist_ok=True)
    with open(SQL_FILE, "w", encoding="utf-8") as f:
        f.write("/* =============================================================================\n"
                "   File   : sql/02_data/01_seed_data.sql\n"
                "   Purpose: Synthetic seed data (AUTO-GENERATED by scripts/generate_data.py)\n"
                f"   Seed   : {SEED}   Snapshot date: {SNAPSHOT}\n"
                "   DO NOT EDIT BY HAND - re-run the generator instead.\n"
                "   ============================================================================= */\n"
                "USE retailpulse;\n\n"
                "-- SUMMARY: Load all tables inside ONE transaction (all-or-nothing).\n"
                "START TRANSACTION;\n\n")
        for t in LOAD_ORDER:
            cols, rows = tables[t]
            f.write(f"-- {t}: {len(rows)} rows\n")
            for i in range(0, len(rows), 500):
                chunk = rows[i:i + 500]
                f.write(f"INSERT INTO {t} ({', '.join(cols)}) VALUES\n")
                f.write(",\n".join("(" + ", ".join(sql_lit(v) for v in r) + ")" for r in chunk))
                f.write(";\n")
            f.write("\n")
        f.write("COMMIT;\n")


if __name__ == "__main__":
    write_csvs()
    write_sql()
    print("Generated rows:")
    for t in LOAD_ORDER:
        print(f"  {t:<12} {len(tables[t][1]):>6,}")
