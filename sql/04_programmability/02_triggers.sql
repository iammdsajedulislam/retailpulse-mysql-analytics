/* =============================================================================
   File    : sql/04_programmability/02_triggers.sql
   Purpose : Data-integrity & auditing TRIGGERS
   SUMMARY : A trigger is code that runs automatically BEFORE or AFTER an
             INSERT / UPDATE / DELETE on a table. In MySQL each trigger handles
             ONE event, and NEW / OLD refer to the new / old row values.
   Note    : updated_at columns use "ON UPDATE CURRENT_TIMESTAMP" (see schema),
             so no trigger is needed for that.
   ============================================================================= */
USE retailpulse;

DROP TRIGGER IF EXISTS trg_orders_bu_status;
DROP TRIGGER IF EXISTS trg_orders_ai_audit;
DROP TRIGGER IF EXISTS trg_orders_au_audit;
DROP TRIGGER IF EXISTS trg_orders_ad_audit;
DROP TRIGGER IF EXISTS trg_products_au_audit;
DROP TRIGGER IF EXISTS trg_returns_bi_refund;
DROP TRIGGER IF EXISTS trg_employees_bu_manager;

DELIMITER $$

-- =============================================================================
-- 1. BEFORE UPDATE: enforce the order-status state machine
--      pending → processing → shipped → delivered → returned
--      pending / processing → cancelled
-- SUMMARY : SIGNAL raises an error that blocks the UPDATE. The trigger also
--           stamps shipped_date / delivered_date automatically.
-- =============================================================================
CREATE TRIGGER trg_orders_bu_status
BEFORE UPDATE ON orders
FOR EACH ROW
BEGIN
    IF NEW.status <> OLD.status THEN
        IF NOT (
            (OLD.status = 'pending'    AND NEW.status IN ('processing', 'cancelled')) OR
            (OLD.status = 'processing' AND NEW.status IN ('shipped', 'cancelled'))    OR
            (OLD.status = 'shipped'    AND NEW.status = 'delivered')                 OR
            (OLD.status = 'delivered'  AND NEW.status = 'returned')
        ) THEN
            SIGNAL SQLSTATE '45002'
                SET MESSAGE_TEXT = 'Invalid order status transition';
        END IF;

        IF NEW.status = 'shipped'   AND NEW.shipped_date   IS NULL THEN SET NEW.shipped_date   = NOW(); END IF;
        IF NEW.status = 'delivered' AND NEW.delivered_date IS NULL THEN SET NEW.delivered_date = NOW(); END IF;
    END IF;
END$$

-- =============================================================================
-- 2. AFTER INSERT / UPDATE / DELETE: audit trail for orders
-- SUMMARY : JSON_OBJECT builds a JSON snapshot of the row; stored in audit_log.
-- =============================================================================
CREATE TRIGGER trg_orders_ai_audit
AFTER INSERT ON orders
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, record_id, action, new_data)
    VALUES ('orders', NEW.order_id, 'INSERT',
            JSON_OBJECT('customer_id', NEW.customer_id, 'status', NEW.status,
                        'channel', NEW.channel, 'order_date', NEW.order_date));
END$$

CREATE TRIGGER trg_orders_au_audit
AFTER UPDATE ON orders
FOR EACH ROW
BEGIN
    IF NOT (NEW.status <=> OLD.status AND NEW.shipping_fee <=> OLD.shipping_fee
            AND NEW.shipped_date <=> OLD.shipped_date AND NEW.delivered_date <=> OLD.delivered_date) THEN
        INSERT INTO audit_log (table_name, record_id, action, old_data, new_data)
        VALUES ('orders', NEW.order_id, 'UPDATE',
                JSON_OBJECT('status', OLD.status, 'shipping_fee', OLD.shipping_fee,
                            'shipped_date', OLD.shipped_date, 'delivered_date', OLD.delivered_date),
                JSON_OBJECT('status', NEW.status, 'shipping_fee', NEW.shipping_fee,
                            'shipped_date', NEW.shipped_date, 'delivered_date', NEW.delivered_date));
    END IF;
END$$

CREATE TRIGGER trg_orders_ad_audit
AFTER DELETE ON orders
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, record_id, action, old_data)
    VALUES ('orders', OLD.order_id, 'DELETE',
            JSON_OBJECT('customer_id', OLD.customer_id, 'status', OLD.status, 'order_date', OLD.order_date));
END$$

-- =============================================================================
-- 3. AFTER UPDATE: price-change history for products
-- SUMMARY : Only logs when price or cost actually changed (<=> is NULL-safe =).
-- =============================================================================
CREATE TRIGGER trg_products_au_audit
AFTER UPDATE ON products
FOR EACH ROW
BEGIN
    IF NOT (NEW.unit_price <=> OLD.unit_price AND NEW.unit_cost <=> OLD.unit_cost) THEN
        INSERT INTO audit_log (table_name, record_id, action, old_data, new_data)
        VALUES ('products', NEW.product_id, 'UPDATE',
                JSON_OBJECT('unit_price', OLD.unit_price, 'unit_cost', OLD.unit_cost),
                JSON_OBJECT('unit_price', NEW.unit_price, 'unit_cost', NEW.unit_cost));
    END IF;
END$$

-- =============================================================================
-- 4. BEFORE INSERT: a refund may never exceed the value of the returned line
-- =============================================================================
CREATE TRIGGER trg_returns_bi_refund
BEFORE INSERT ON returns
FOR EACH ROW
BEGIN
    IF NEW.refund_amount > (SELECT line_total FROM order_items WHERE order_item_id = NEW.order_item_id) THEN
        SIGNAL SQLSTATE '45003' SET MESSAGE_TEXT = 'Refund exceeds order line value';
    END IF;
END$$

-- =============================================================================
-- 5. BEFORE UPDATE: an employee cannot be their own manager
-- =============================================================================
CREATE TRIGGER trg_employees_bu_manager
BEFORE UPDATE ON employees
FOR EACH ROW
BEGIN
    IF NEW.manager_id = NEW.employee_id THEN
        SIGNAL SQLSTATE '45004' SET MESSAGE_TEXT = 'Employee cannot be their own manager';
    END IF;
END$$

DELIMITER ;
