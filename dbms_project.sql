-- ============================================================
-- Restaurant Management System
-- ============================================================

SET SERVEROUTPUT ON;

-------------------------------------------------------------------------------
-- safe to run more than once
-------------------------------------------------------------------------------
DECLARE
    PROCEDURE drop_object(p_sql IN VARCHAR2, p_missing_code IN NUMBER) IS
    BEGIN
        EXECUTE IMMEDIATE p_sql;
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE != p_missing_code THEN RAISE; END IF;
    END;
BEGIN
    drop_object('DROP VIEW  order_item_summary',          -942);
    drop_object('DROP VIEW  order_summary',               -942);
    drop_object('DROP TRIGGER trg_order_payment',         -4080);
    drop_object('DROP TRIGGER trg_order_detail_amount_aiud', -4080);
    drop_object('DROP PROCEDURE mark_payment_paid',       -4043);
    drop_object('DROP PROCEDURE safe_add_order',          -4043);
    drop_object('DROP PROCEDURE add_order_item',          -4043);
    drop_object('DROP PROCEDURE add_order',               -4043);
    drop_object('DROP FUNCTION  calculate_total',         -4043);
    drop_object('DROP SEQUENCE payment_seq',              -2289);
    drop_object('DROP SEQUENCE order_seq',                -2289);
    drop_object('DROP SEQUENCE customer_seq',             -2289);
END;
/

DECLARE
    PROCEDURE drop_table(p_table_name IN VARCHAR2) IS
    BEGIN
        EXECUTE IMMEDIATE
            'DROP TABLE ' || p_table_name || ' CASCADE CONSTRAINTS PURGE';
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE != -942 THEN RAISE; END IF;
    END;
BEGIN
    drop_table('ORDER_DETAILS');
    drop_table('PAYMENT');
    drop_table('ORDERS');
    drop_table('MENU');
    drop_table('CUSTOMER');
END;
/

-------------------------------------------------------------------------------
-- DDL: tables, keys, constraints
-------------------------------------------------------------------------------
CREATE TABLE customer (
    customer_id   NUMBER(10)   CONSTRAINT pk_customer PRIMARY KEY,
    customer_name VARCHAR2(50) CONSTRAINT nn_customer_name NOT NULL,
    phone         VARCHAR2(15) CONSTRAINT uq_customer_phone UNIQUE,
    email         VARCHAR2(50)
);

CREATE TABLE menu (
    item_id    NUMBER(10)   CONSTRAINT pk_menu PRIMARY KEY,
    item_name  VARCHAR2(50) CONSTRAINT nn_menu_name  NOT NULL,
    item_price NUMBER(8, 2) CONSTRAINT nn_menu_price NOT NULL,
    CONSTRAINT ck_menu_price CHECK (item_price > 0)
);

CREATE TABLE orders (
    order_id    NUMBER(10) CONSTRAINT pk_orders PRIMARY KEY,
    customer_id NUMBER(10) CONSTRAINT nn_orders_customer NOT NULL,
    order_date  DATE DEFAULT SYSDATE CONSTRAINT nn_orders_date NOT NULL,
    CONSTRAINT fk_orders_customer
        FOREIGN KEY (customer_id) REFERENCES customer(customer_id)
);

CREATE TABLE order_details (
    order_id NUMBER(10),
    item_id  NUMBER(10),
    quantity NUMBER(10) CONSTRAINT nn_order_details_qty NOT NULL,
    CONSTRAINT pk_order_details   PRIMARY KEY (order_id, item_id),
    CONSTRAINT fk_od_order
        FOREIGN KEY (order_id) REFERENCES orders(order_id) ON DELETE CASCADE,
    CONSTRAINT fk_od_menu
        FOREIGN KEY (item_id)  REFERENCES menu(item_id),
    CONSTRAINT ck_order_details_qty CHECK (quantity > 0)
);

CREATE TABLE payment (
    payment_id     NUMBER(10)    CONSTRAINT pk_payment PRIMARY KEY,
    order_id       NUMBER(10)    CONSTRAINT nn_payment_order  NOT NULL,
    amount         NUMBER(10, 2) DEFAULT 0 CONSTRAINT nn_payment_amount NOT NULL,
    payment_status VARCHAR2(20)  DEFAULT 'Pending' CONSTRAINT nn_payment_status NOT NULL,
    CONSTRAINT uq_payment_order  UNIQUE (order_id),
    CONSTRAINT fk_payment_order
        FOREIGN KEY (order_id) REFERENCES orders(order_id) ON DELETE CASCADE,
    CONSTRAINT ck_payment_amount CHECK (amount >= 0),
    CONSTRAINT ck_payment_status CHECK (
        payment_status IN ('Pending', 'Paid', 'Cancelled', 'Refunded')
    )
);

-------------------------------------------------------------------------------
-- Sequences
-------------------------------------------------------------------------------
CREATE SEQUENCE customer_seq
    START WITH 1
    INCREMENT BY 1
    NOCACHE NOCYCLE;

CREATE SEQUENCE order_seq
    START WITH 1001
    INCREMENT BY 1
    NOCACHE NOCYCLE;

CREATE SEQUENCE payment_seq
    START WITH 5001
    INCREMENT BY 1
    NOCACHE NOCYCLE;

-------------------------------------------------------------------------------
-- PL/SQL: function
-------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION calculate_total (
    p_order_id IN orders.order_id%TYPE
) RETURN NUMBER IS
    v_total NUMBER(10, 2);
BEGIN
    SELECT NVL(SUM(m.item_price * od.quantity), 0)
    INTO   v_total
    FROM   order_details od
    JOIN   menu m ON m.item_id = od.item_id
    WHERE  od.order_id = p_order_id;

    RETURN v_total;
END calculate_total;
/


CREATE OR REPLACE TRIGGER trg_order_payment
AFTER INSERT ON orders
FOR EACH ROW
BEGIN
    INSERT INTO payment (payment_id, order_id, amount, payment_status)
    VALUES (payment_seq.NEXTVAL, :NEW.order_id, 0, 'Pending');
END trg_order_payment;
/


CREATE OR REPLACE TRIGGER trg_order_detail_amount_aiud
AFTER INSERT OR UPDATE OR DELETE ON order_details
FOR EACH ROW
DECLARE
    v_old_amount  NUMBER(10, 2) := 0;
    v_new_amount  NUMBER(10, 2) := 0;
    v_cur_amount  NUMBER(10, 2);
BEGIN
    -- Calculate line amounts involved in this operation
    IF INSERTING OR UPDATING THEN
        SELECT item_price * :NEW.quantity
        INTO   v_new_amount
        FROM   menu
        WHERE  item_id = :NEW.item_id;
    END IF;

    IF UPDATING OR DELETING THEN
        SELECT item_price * :OLD.quantity
        INTO   v_old_amount
        FROM   menu
        WHERE  item_id = :OLD.item_id;
    END IF;

    IF INSERTING THEN
        UPDATE payment
        SET    amount = amount + v_new_amount
        WHERE  order_id = :NEW.order_id;

    ELSIF DELETING THEN
        SELECT amount
        INTO   v_cur_amount
        FROM   payment
        WHERE  order_id = :OLD.order_id;

        IF v_cur_amount - v_old_amount < 0 THEN
            RAISE_APPLICATION_ERROR(
                -20005,
                'Payment amount would go negative for order ' || :OLD.order_id ||
                '. Data integrity error.'
            );
        END IF;

        UPDATE payment
        SET    amount = amount - v_old_amount
        WHERE  order_id = :OLD.order_id;

    ELSE  -- UPDATING
        IF :OLD.order_id = :NEW.order_id THEN
            UPDATE payment
            SET    amount = amount - v_old_amount + v_new_amount
            WHERE  order_id = :NEW.order_id;
        ELSE
            UPDATE payment
            SET    amount = amount - v_old_amount
            WHERE  order_id = :OLD.order_id;

            UPDATE payment
            SET    amount = amount + v_new_amount
            WHERE  order_id = :NEW.order_id;
        END IF;
    END IF;
END trg_order_detail_amount_aiud;
/


CREATE OR REPLACE PROCEDURE add_order (
    p_order_id    IN orders.order_id%TYPE,
    p_customer_id IN customer.customer_id%TYPE,
    p_order_date  IN DATE DEFAULT SYSDATE
) AS
BEGIN
    INSERT INTO orders (order_id, customer_id, order_date)
    VALUES (p_order_id, p_customer_id, p_order_date);
END add_order;
/


CREATE OR REPLACE PROCEDURE safe_add_order (
    p_order_id    IN orders.order_id%TYPE,
    p_customer_id IN customer.customer_id%TYPE,
    p_order_date  IN DATE DEFAULT SYSDATE
) AS
BEGIN
    add_order(p_order_id, p_customer_id, p_order_date);
    COMMIT;
    DBMS_OUTPUT.PUT_LINE('Order ' || p_order_id || ' added successfully.');
EXCEPTION
    WHEN DUP_VAL_ON_INDEX THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('Order already exists: ' || p_order_id);
    WHEN OTHERS THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('Could not add order: ' || SQLERRM);
END safe_add_order;
/


CREATE OR REPLACE PROCEDURE add_order_item (
    p_order_id IN order_details.order_id%TYPE,
    p_item_id  IN order_details.item_id%TYPE,
    p_quantity IN order_details.quantity%TYPE
) AS
BEGIN
    IF p_quantity <= 0 THEN
        RAISE_APPLICATION_ERROR(-20002, 'Quantity must be greater than zero.');
    END IF;

    MERGE INTO order_details od
    USING (
        SELECT p_order_id AS order_id,
               p_item_id  AS item_id,
               p_quantity AS quantity
        FROM   dual
    ) src
    ON (od.order_id = src.order_id AND od.item_id = src.item_id)
    WHEN MATCHED THEN
        UPDATE SET od.quantity = od.quantity + src.quantity
    WHEN NOT MATCHED THEN
        INSERT (order_id, item_id, quantity)
        VALUES (src.order_id, src.item_id, src.quantity);
END add_order_item;
/

CREATE OR REPLACE PROCEDURE mark_payment_paid (
    p_order_id IN orders.order_id%TYPE
) AS
    v_amount NUMBER(10, 2);
BEGIN
    SELECT amount
    INTO   v_amount
    FROM   payment
    WHERE  order_id = p_order_id;

    IF v_amount <= 0 THEN
        RAISE_APPLICATION_ERROR(
            -20003,
            'Cannot mark a zero-value order as paid.'
        );
    END IF;

    UPDATE payment
    SET    payment_status = 'Paid'
    WHERE  order_id = p_order_id;

    IF SQL%ROWCOUNT = 0 THEN
        RAISE_APPLICATION_ERROR(-20004, 'Payment record not found.');
    END IF;
END mark_payment_paid;
/

-------------------------------------------------------------------------------
-- Views for simplified reporting
-------------------------------------------------------------------------------
CREATE OR REPLACE VIEW order_summary AS
SELECT
    o.order_id,
    c.customer_id,
    c.customer_name,
    o.order_date,
    p.payment_id,
    p.amount,
    p.payment_status
FROM   orders o
JOIN   customer c ON c.customer_id = o.customer_id
LEFT JOIN payment p ON p.order_id = o.order_id;

CREATE OR REPLACE VIEW order_item_summary AS
SELECT
    o.order_id,
    c.customer_name,
    m.item_name,
    od.quantity,
    m.item_price,
    od.quantity * m.item_price AS line_amount
FROM   orders o
JOIN   customer c  ON c.customer_id = o.customer_id
JOIN   order_details od ON od.order_id = o.order_id
JOIN   menu m ON m.item_id = od.item_id;

-------------------------------------------------------------------------------
-- DML: sample data
-------------------------------------------------------------------------------

INSERT INTO customer (customer_id, customer_name, phone, email)
VALUES (customer_seq.NEXTVAL, 'Rahul Sharma', '9876543210', 'rahul@example.com');

INSERT INTO customer (customer_id, customer_name, phone, email)
VALUES (customer_seq.NEXTVAL, 'Priya Mehta', '9876543211', 'priya@example.com');

INSERT INTO customer (customer_id, customer_name, phone, email)
VALUES (customer_seq.NEXTVAL, 'Amit Verma', '9876543212', 'amit@example.com');

INSERT INTO customer (customer_id, customer_name, phone, email)
VALUES (customer_seq.NEXTVAL, 'Neha Singh', '9876543213', 'neha@example.com');

INSERT INTO customer (customer_id, customer_name, phone, email)
VALUES (customer_seq.NEXTVAL, 'Simran Kaur', '9876543214', 'simran@example.com');

COMMIT;

INSERT INTO menu (item_id, item_name, item_price) VALUES (101, 'Pizza',   250.00);
INSERT INTO menu (item_id, item_name, item_price) VALUES (102, 'Burger',  120.00);
INSERT INTO menu (item_id, item_name, item_price) VALUES (103, 'Pasta',   180.00);
INSERT INTO menu (item_id, item_name, item_price) VALUES (104, 'Coffee',   80.00);
INSERT INTO menu (item_id, item_name, item_price) VALUES (105, 'Biryani', 300.00);

UPDATE menu SET item_price = 270.00 WHERE item_id = 101;  -- Pizza price update

COMMIT;

BEGIN
    safe_add_order(order_seq.NEXTVAL, 1, DATE '2026-02-10');  -- order 1001
    safe_add_order(order_seq.NEXTVAL, 2, DATE '2026-02-11');  -- order 1002
    safe_add_order(order_seq.NEXTVAL, 1, DATE '2026-02-12');  -- order 1003
END;
/

BEGIN
    add_order_item(1001, 101, 2);   -- 2x Pizza
    add_order_item(1001, 104, 2);   -- 2x Coffee
    add_order_item(1002, 102, 1);   -- 1x Burger
    add_order_item(1002, 103, 2);   -- 2x Pasta
    add_order_item(1003, 105, 2);   -- 2x Biryani
    add_order_item(1003, 104, 1);   -- 1x Coffee
END;
/

BEGIN
    mark_payment_paid(1001);
    mark_payment_paid(1003);
END;
/

COMMIT;   

-------------------------------------------------------------------------------
-- Savepoint / rollback demo 
-------------------------------------------------------------------------------
SAVEPOINT before_delete_demo;

DELETE FROM order_details
WHERE  order_id = 1002
  AND  item_id  = 102;

ROLLBACK TO before_delete_demo;

COMMIT;  

-------------------------------------------------------------------------------
-- SELECT queries: joins, subqueries, aggregates, grouping, views, cursor
-------------------------------------------------------------------------------

-- All orders with customer info
SELECT c.customer_name,
       o.order_id,
       TO_CHAR(o.order_date, 'YYYY-MM-DD') AS order_date
FROM   customer c
JOIN   orders o ON o.customer_id = c.customer_id
ORDER  BY o.order_id;

-- Customers who have placed at least one order
SELECT customer_name
FROM   customer
WHERE  customer_id IN (SELECT customer_id FROM orders);

-- Total revenue from paid orders
SELECT SUM(amount) AS total_revenue
FROM   payment
WHERE  payment_status = 'Paid';

-- Customers who have spent more than 500 in total
SELECT c.customer_name, SUM(p.amount) AS total_spent
FROM   customer c
JOIN   orders  o ON o.customer_id = c.customer_id
JOIN   payment p ON p.order_id    = o.order_id
GROUP  BY c.customer_name
HAVING SUM(p.amount) > 500
ORDER  BY total_spent DESC;

-- Full order summary via view
SELECT * FROM order_summary       ORDER BY order_id;

-- Line-item breakdown via view
SELECT * FROM order_item_summary  ORDER BY order_id, item_name;

-- Per-order totals via function (for verification / reporting)
SELECT order_id, calculate_total(order_id) AS calculated_total
FROM   orders
ORDER  BY order_id;

-- Cursor-style order report using implicit FOR loop
BEGIN
    DBMS_OUTPUT.PUT_LINE('=== Order Cursor Report ===');
    FOR rec IN (
        SELECT order_id, order_date
        FROM   orders
        ORDER  BY order_id
    ) LOOP
        DBMS_OUTPUT.PUT_LINE(
            'Order ID: ' || rec.order_id ||
            '  Date: '   || TO_CHAR(rec.order_date, 'YYYY-MM-DD')
        );
    END LOOP;
END;
/