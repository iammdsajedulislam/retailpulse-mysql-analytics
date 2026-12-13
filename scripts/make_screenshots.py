#!/usr/bin/env python3
"""
Render README screenshots from REAL query output.

Runs each query below against the live `retailpulse` MySQL database with the
mysql client, then draws the SQL + result table as a terminal-style PNG in
docs/images/. Re-run after changing data or queries:

    python scripts/make_screenshots.py            # uses: mysql -u root
    MYSQL="mysql -h 127.0.0.1 -uroot -proot" python scripts/make_screenshots.py
"""
from __future__ import annotations

import os
import shlex
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "docs" / "images"
MYSQL = shlex.split(os.environ.get("MYSQL", "mysql -u root"))
FONT_PATH = "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf"
FONT_BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf"

# palette (dark terminal)
BG, BAR, FG = (24, 26, 33), (40, 43, 54), (220, 223, 228)
DIM, KW, ACC, OK = (130, 137, 151), (97, 175, 239), (229, 192, 123), (152, 195, 121)
KEYWORDS = {"SELECT", "FROM", "WHERE", "JOIN", "INNER", "LEFT", "RIGHT", "CROSS", "ON", "GROUP", "BY",
            "ORDER", "HAVING", "LIMIT", "WITH", "RECURSIVE", "UNION", "ALL", "AS", "AND", "OR", "OVER",
            "PARTITION", "CASE", "WHEN", "THEN", "ELSE", "END", "IS", "NULL", "NOT", "IN", "DESC", "CALL",
            "ROLLUP", "INTERSECT", "EXCEPT", "DISTINCT", "COUNT", "SUM", "ROUND", "LAG", "ROW_NUMBER",
            "NTILE", "RANK", "COALESCE", "CONCAT", "USING", "SOURCE", "IF", "GROUPING", "YEAR"}

SHOTS = [
    ("01_inner_join", "INNER JOIN — orders with customer names", """
SELECT o.order_id, DATE(o.order_date) AS order_day,
       CONCAT(c.first_name, ' ', c.last_name) AS customer_name,
       c.segment, o.channel, o.status
FROM orders o
INNER JOIN customers c ON c.customer_id = o.customer_id
ORDER BY o.order_date DESC
LIMIT 8;"""),
    ("02_left_join", "LEFT JOIN — every segment incl. customers with 0 orders", """
SELECT c.segment,
       COUNT(DISTINCT c.customer_id)                       AS customers,
       COUNT(DISTINCT o.customer_id)                       AS buyers,
       COUNT(DISTINCT c.customer_id) - COUNT(DISTINCT o.customer_id) AS never_ordered,
       COUNT(o.order_id)                                   AS orders
FROM customers c
LEFT JOIN orders o ON o.customer_id = c.customer_id
GROUP BY c.segment
ORDER BY customers DESC;"""),
    ("03_right_full_outer_join", "FULL OUTER JOIN (LEFT ∪ RIGHT) — payment reconciliation", """
WITH order_totals AS (SELECT order_id, fn_order_total(order_id) AS order_total
                      FROM orders WHERE status NOT IN ('cancelled','pending')),
     captured AS (SELECT order_id, SUM(amount) AS captured_amount
                  FROM payments WHERE status = 'captured' GROUP BY order_id),
     full_outer AS (
       SELECT ot.order_id, ot.order_total, cp.captured_amount
       FROM order_totals ot LEFT JOIN captured cp ON cp.order_id = ot.order_id
       UNION
       SELECT cp.order_id, ot.order_total, cp.captured_amount
       FROM order_totals ot RIGHT JOIN captured cp ON cp.order_id = ot.order_id)
SELECT COUNT(*) AS orders_checked,
       SUM(order_total IS NULL)          AS payment_without_order,
       SUM(captured_amount IS NULL)      AS order_without_payment,
       SUM(order_total <> captured_amount) AS amount_mismatch
FROM full_outer;"""),
    ("04_self_join_recursive_cte", "SELF JOIN + RECURSIVE CTE — org chart", """
WITH RECURSIVE org AS (
  SELECT employee_id, CONCAT(first_name,' ',last_name) AS name, job_title, 1 AS lvl,
         CAST(employee_id AS CHAR(200)) AS path
  FROM employees WHERE manager_id IS NULL
  UNION ALL
  SELECT e.employee_id, CONCAT(e.first_name,' ',e.last_name), e.job_title, o.lvl + 1,
         CONCAT(o.path, '>', LPAD(e.employee_id, 3, '0'))
  FROM employees e INNER JOIN org o ON e.manager_id = o.employee_id)
SELECT CONCAT(REPEAT('   ', lvl - 1), name) AS org_tree, job_title, lvl
FROM org
WHERE lvl <= 3 OR employee_id IN (8, 13)
ORDER BY path;"""),
    ("05_cross_join", "CROSS JOIN — region × department revenue matrix", """
WITH sales AS (
  SELECT c.region_id, cat.parent_category_id AS dept_id, SUM(oi.line_total) AS revenue
  FROM orders o
  INNER JOIN customers c    ON c.customer_id = o.customer_id
  INNER JOIN order_items oi ON oi.order_id = o.order_id
  INNER JOIN products p     ON p.product_id = oi.product_id
  INNER JOIN categories cat ON cat.category_id = p.category_id
  WHERE o.status <> 'cancelled'
  GROUP BY c.region_id, cat.parent_category_id)
SELECT r.region_name,
       SUM(IF(d.category_name = 'Electronics',       COALESCE(s.revenue,0), 0)) AS electronics,
       SUM(IF(d.category_name = 'Fashion',           COALESCE(s.revenue,0), 0)) AS fashion,
       SUM(IF(d.category_name = 'Home & Kitchen',    COALESCE(s.revenue,0), 0)) AS home_kitchen,
       SUM(IF(d.category_name = 'Sports & Outdoors', COALESCE(s.revenue,0), 0)) AS sports,
       SUM(COALESCE(s.revenue, 0)) AS total
FROM regions r
CROSS JOIN categories d
LEFT JOIN sales s ON s.region_id = r.region_id AND s.dept_id = d.category_id
WHERE d.parent_category_id IS NULL
GROUP BY r.region_name
ORDER BY total DESC;"""),
    ("06_window_functions", "WINDOW FUNCTIONS — top 2 products per department", """
WITH ranked AS (
  SELECT department, product_name, units_sold, revenue,
         ROW_NUMBER() OVER (PARTITION BY department ORDER BY revenue DESC) AS rn,
         ROUND(100 * revenue / SUM(revenue) OVER (PARTITION BY department), 1) AS pct_of_dept
  FROM v_product_sales)
SELECT department, rn AS `rank`, product_name, units_sold, revenue, pct_of_dept
FROM ranked
WHERE rn <= 2
ORDER BY department, rn;"""),
    ("07_rollup", "GROUP BY … WITH ROLLUP — subtotals & grand total", """
SELECT IF(GROUPING(yr), 'ALL YEARS', yr)         AS order_year,
       IF(GROUPING(channel), '— subtotal —', channel) AS channel,
       COUNT(*)                                   AS orders,
       SUM(net_revenue)                           AS net_revenue
FROM (SELECT YEAR(order_date) AS yr, channel, net_revenue FROM v_order_summary
      WHERE YEAR(order_date) >= 2025) t
GROUP BY yr, channel WITH ROLLUP;"""),
    ("08_kpi_scorecard", "BUSINESS Q1 — executive KPI scorecard (LAG for YoY)", "SOURCE:Q1"),
    ("09_rfm_segmentation", "BUSINESS Q3 — RFM customer segmentation (NTILE)", "SOURCE:Q3"),
    ("10_returns_analysis", "BUSINESS Q7 — return rate & top reason by department", "SOURCE:Q7"),
    ("11_test_suite", "./scripts/run_all.sh — automated data-quality test suite", "SOURCE:TESTS"),
]


def analytics_block(q: str) -> str:
    """Extract one query (Q1, Q3 …) from the analytics file."""
    text = (ROOT / "sql/06_analytics/01_business_analytics.sql").read_text()
    start = text.index(f"-- {q}.")
    start = text.index("\n", text.index("-- ====", start + 5)) + 1     # skip header block
    end = text.index(";", start) + 1
    return text[start:end]


def run_sql(sql: str) -> str:
    res = subprocess.run(MYSQL + ["--table", "retailpulse"], input=sql, capture_output=True, text=True)
    if res.returncode != 0:
        raise SystemExit(f"Query failed:\n{sql}\n{res.stderr}")
    return res.stdout.rstrip("\n")


def render(name: str, title: str, sql: str, output: str, show_sql: bool = True) -> None:
    font = ImageFont.truetype(FONT_PATH, 15)
    bold = ImageFont.truetype(FONT_BOLD, 15)
    cw = font.getbbox("M")[2]
    lh = 21
    sql_lines = sql.strip().splitlines() if show_sql else []
    out_lines = output.splitlines()
    lines = len(sql_lines) + len(out_lines) + (2 if show_sql else 0)
    width = max([len(l) + 7 for l in sql_lines] + [len(l) for l in out_lines] + [len(title) + 8, 60]) + 3
    W, H = width * cw + 40, lines * lh + 70
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    # window chrome
    d.rounded_rectangle([0, 0, W - 1, 34], radius=0, fill=BAR)
    for i, col in enumerate([(255, 95, 86), (255, 189, 46), (39, 201, 63)]):
        d.ellipse([14 + i * 22, 11, 26 + i * 22, 23], fill=col)
    d.text((90, 8), title, font=bold, fill=FG)
    y = 48
    if show_sql:
        for i, line in enumerate(sql_lines):
            x = 20
            prompt = "mysql> " if i == 0 else "    -> "
            d.text((x, y), prompt, font=font, fill=OK)
            x += cw * len(prompt)
            in_str = False
            for tok in _tokens(line):
                starts_str = not in_str and tok.lstrip("(").startswith("'")
                colour = ACC if (in_str or starts_str) else (KW if tok.strip("(),;").upper() in KEYWORDS else FG)
                if tok.count("'") % 2 == 1:
                    in_str = not in_str
                d.text((x, y), tok, font=font, fill=colour)
                x += cw * len(tok)
            y += lh
        y += lh
    for line in out_lines:
        colour = DIM if line.startswith("+") else FG
        if "PASS" in line or "passed" in line:
            colour = OK
        d.text((20, y), line, font=font, fill=colour)
        y += lh
    img.save(OUT / f"{name}.png")
    print(f"  docs/images/{name}.png  ({W}x{H})")


def _tokens(line: str):
    """Split a line into words/spaces so keywords can be coloured."""
    buf, out = "", []
    for ch in line:
        if ch == " ":
            if buf:
                out.append(buf)
                buf = ""
            out.append(" ")
        else:
            buf += ch
    if buf:
        out.append(buf)
    return out


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for name, title, sql in SHOTS:
        if sql == "SOURCE:TESTS":
            res = subprocess.run(MYSQL + ["--table"], stdin=open(ROOT / "tests/test_data_quality.sql"),
                                 capture_output=True, text=True, check=True)
            render(name, title, "", res.stdout.rstrip("\n"), show_sql=False)
            continue
        if sql.startswith("SOURCE:"):
            sql = analytics_block(sql.split(":")[1])
        render(name, title, sql, run_sql(sql))
