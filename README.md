# DBMS Restaurant Management

This project is a small restaurant management system built in Oracle SQL and PL/SQL.
It models the kind of data flow a restaurant deals with every day: customers, menu
items, orders, order details, and payments.

What makes this project more than just a basic table setup is that it also includes
business logic. Orders automatically create payment records, payment totals stay in
sync with order items through triggers, and reporting views make it easier to read
the final data in a meaningful way.

## What This Project Covers

- Table creation with keys, constraints, and relationships
- Sequences for customer, order, and payment IDs
- PL/SQL function for total calculation
- Triggers for automatic payment creation and amount updates
- Procedures for adding orders, adding order items, and marking payments as paid
- Views for reporting and summary output
- Sample data for testing and demonstration
- Transaction control using `COMMIT`, `SAVEPOINT`, and `ROLLBACK`

## Files

- `dbms_project.sql` - main Oracle SQL/PLSQL script

## Database Features Included

The script creates the following core entities:

- `customer`
- `menu`
- `orders`
- `order_details`
- `payment`

It also includes:

- `calculate_total()` function
- `trg_order_payment` trigger
- `trg_order_detail_amount_aiud` trigger
- `add_order` procedure
- `safe_add_order` procedure
- `add_order_item` procedure
- `mark_payment_paid` procedure
- `order_summary` view
- `order_item_summary` view

## How To Run

You can run this project in:

- Oracle Live SQL
- Oracle SQL Developer
- SQLcl
- APEX SQL Workshop

Steps:

1. Open any Oracle SQL environment.
2. Copy and paste the contents of `dbms_project.sql`.
3. Run the script.
4. Check the output and query results.

The script is designed to be rerun safely because it first drops the objects if they
already exist.

## Why This Project Is Useful

This project is a good example of how database concepts connect to a real-world
scenario. Instead of showing isolated SQL commands, it demonstrates how tables,
constraints, procedures, triggers, and transactions work together to support a
simple business workflow.

It can be used for:

- DBMS mini projects
- Oracle SQL and PL/SQL practice
- College submissions
- Viva preparation
- GitHub portfolio showcase

## Sample Flow

- A customer record is created
- Menu items are inserted
- Orders are added through a procedure
- Order items are inserted and payment amounts update automatically
- Selected orders are marked as paid
- Views and queries show summaries and totals

## Future Improvements

Some ideas for extending this project:

- Add employee and table management
- Add billing timestamps and invoice generation
- Add cancellation and refund workflows
- Add stock or inventory tracking
- Add reservation handling

## Author

GitHub: `f-kansal-06`
