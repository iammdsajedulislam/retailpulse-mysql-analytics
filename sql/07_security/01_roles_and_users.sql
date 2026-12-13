/* =============================================================================
   File    : sql/07_security/01_roles_and_users.sql
   Purpose : Least-privilege security model (DCL: GRANT / REVOKE) — MySQL 8 roles

   Role               Can do
   ─────────────────  ─────────────────────────────────────────────────────────
   retail_readonly    SELECT everything except the audit trail (BI / analysts)
   retail_app         read + write transactional tables, EXECUTE procedures
   retail_admin       full control of the retailpulse database (DBA)
   west_region_mgr    sees ONLY West-region customers (row-level security)
   ============================================================================= */
USE retailpulse;

-- -----------------------------------------------------------------------------
-- SUMMARY: CREATE ROLE — a role is a named bundle of privileges.
-- -----------------------------------------------------------------------------
CREATE ROLE IF NOT EXISTS 'retail_readonly', 'retail_app', 'retail_admin', 'west_region_mgr';

-- -----------------------------------------------------------------------------
-- SUMMARY: GRANT — give privileges to a role.
-- -----------------------------------------------------------------------------
-- Analysts: read-only on all tables/views, but NOT the audit trail
GRANT SELECT ON retailpulse.regions        TO 'retail_readonly';
GRANT SELECT ON retailpulse.categories     TO 'retail_readonly';
GRANT SELECT ON retailpulse.suppliers      TO 'retail_readonly';
GRANT SELECT ON retailpulse.warehouses     TO 'retail_readonly';
GRANT SELECT ON retailpulse.employees      TO 'retail_readonly';
GRANT SELECT ON retailpulse.customers      TO 'retail_readonly';
GRANT SELECT ON retailpulse.products       TO 'retail_readonly';
GRANT SELECT ON retailpulse.inventory      TO 'retail_readonly';
GRANT SELECT ON retailpulse.orders         TO 'retail_readonly';
GRANT SELECT ON retailpulse.order_items    TO 'retail_readonly';
GRANT SELECT ON retailpulse.payments       TO 'retail_readonly';
GRANT SELECT ON retailpulse.returns        TO 'retail_readonly';
GRANT SELECT ON retailpulse.monthly_kpis   TO 'retail_readonly';
GRANT SELECT ON retailpulse.v_order_summary    TO 'retail_readonly';
GRANT SELECT ON retailpulse.v_customer_360     TO 'retail_readonly';
GRANT SELECT ON retailpulse.v_product_sales    TO 'retail_readonly';
GRANT SELECT ON retailpulse.v_inventory_status TO 'retail_readonly';

-- Application: read everything, write transactional tables, run procedures
GRANT SELECT, INSERT, UPDATE ON retailpulse.* TO 'retail_app';
GRANT EXECUTE                ON retailpulse.* TO 'retail_app';

-- Admin: everything on this database only (not the whole server)
GRANT ALL PRIVILEGES ON retailpulse.* TO 'retail_admin';

-- -----------------------------------------------------------------------------
-- SUMMARY: REVOKE — take a privilege away.
--          Customers are deactivated (is_active = FALSE), never deleted, and
--          the app must not rewrite the audit trail.
-- -----------------------------------------------------------------------------
REVOKE UPDATE ON retailpulse.* FROM 'retail_app';
GRANT  UPDATE ON retailpulse.orders      TO 'retail_app';
GRANT  UPDATE ON retailpulse.inventory   TO 'retail_app';
GRANT  UPDATE ON retailpulse.customers   TO 'retail_app';
GRANT  UPDATE ON retailpulse.payments    TO 'retail_app';

-- -----------------------------------------------------------------------------
-- ROW-LEVEL SECURITY (MySQL pattern)
-- SUMMARY: MySQL has no RLS policies, so expose a filtered VIEW with
--          SQL SECURITY DEFINER and grant access to the VIEW only — the role
--          can never read the base table.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_customers_west AS
SELECT c.customer_id, c.first_name, c.last_name, c.email, c.city, c.segment, c.signup_date
FROM customers c
INNER JOIN regions r ON r.region_id = c.region_id
WHERE r.region_name = 'West'
WITH CHECK OPTION;

GRANT SELECT ON retailpulse.v_customers_west TO 'west_region_mgr';

-- -----------------------------------------------------------------------------
-- SUMMARY: Create login users and assign roles (example — change passwords!)
-- -----------------------------------------------------------------------------
CREATE USER IF NOT EXISTS 'analyst_jane'@'%' IDENTIFIED BY 'Change_Me_2026!' PASSWORD EXPIRE;
GRANT 'retail_readonly' TO 'analyst_jane'@'%';
SET DEFAULT ROLE 'retail_readonly' TO 'analyst_jane'@'%';

-- Verify
SHOW GRANTS FOR 'retail_readonly';
SHOW GRANTS FOR 'west_region_mgr';
