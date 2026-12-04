# NORTAGO ORDER — Service Operations & Payment Collection

## Scope

This module extends the existing Product & Service catalog. It adds operational tracking for each SERVICE order line and a verified collection ledger. It does not change the existing order fulfillment lifecycle. A service job is a work record; an order remains the customer transaction; payment entries are collection evidence.

## Service work lifecycle

One service job is created automatically for every SERVICE order item inserted during checkout. PRODUCT order items do not create service jobs.

Allowed transitions:

- REQUESTED → ACCEPTED or CANCELLED
- ACCEPTED → IN_PROGRESS or CANCELLED
- IN_PROGRESS → WAITING_CUSTOMER, COMPLETED, or CANCELLED
- WAITING_CUSTOMER → IN_PROGRESS, COMPLETED, or CANCELLED
- COMPLETED → DELIVERED

Every initial creation and transition is recorded in `nortago_service_job_audit`. The lifecycle RPC checks authenticated business membership, validates any assigned user is a member of the same business, and does not modify order or payment status. Current membership scope is business-level, not outlet-assignment-level.

The service record snapshots the service name and quantity from the order line and copies the order's scheduled time. Staff may progress work. A terminal DELIVERED/CANCELLED job cannot be reopened through the current transition graph.

## Payment collection

A staff member may submit a payment collection entry with amount, method (CASH, BANK_TRANSFER, QRIS, OTHER), and optional reference. A submission is always PENDING and is not recognized as received money.

Only OWNER, PROGRAM_MANAGER, or PARTNER can verify or reject a pending entry. Only VERIFIED entries contribute to the order's verified collection total. The order payment_status becomes PAID only when the sum of verified entries reaches the order total; partial DP collection remains PENDING. Fulfillment status is not changed by payment verification.

The database rejects a new submission when pending plus verified entries would exceed the order total. Verification also rechecks the verified sum against the order total under an order lock. Rejected entries do not count toward collection.

This is a manual verification workflow. It does not call a payment provider, verify bank statements, process refunds, or deliver webhooks. QRIS is only a recorded method label until a provider integration is separately approved and implemented. A staff-entered reference is not proof of settlement.

## Security boundaries

- New tables have RLS enabled; authenticated reads are business-membership scoped.
- Direct table writes are revoked from PUBLIC, anon, and authenticated.
- Mutations use authenticated SECURITY DEFINER RPCs with fixed search_path.
- Service audit and payment entry writes are performed by server-side functions only.
- Owner/Manager/Partner verification is separated from Staff submission.
- No service job/payment record can be used to cross business boundaries.
- Existing role model does not isolate staff by outlet assignment.

## CI and staging

The migration is applied and replayed in the disposable PostgreSQL CI workflow, followed by `nortago_order_service_operations_payment_ledger_smoke.sql`.

CI coverage checks:
- automatic service job creation on SERVICE checkout;
- service work transitions and audit event count;
- staff work progression and assignment membership;
- staff cannot verify payments;
- submitted payments remain PENDING;
- partial DP remains PENDING;
- only fully verified collection marks an order PAID;
- payment workflow does not mutate fulfillment status;
- terminal service work cannot be reopened.

CI is not proof of Supabase staging or browser UAT. Apply this migration to the confirmed empty staging project only after the migration stack is reviewed, the exact branch candidate is integrated, and separate owner approval is recorded.

## UI work still required

The database RPCs and tests do not by themselves provide the seller interface. Before release, the active root application must expose:
- Service Jobs inbox with status filters and order/customer/service context;
- assignment, schedule and due-date fields;
- allowed status actions and audit timeline;
- payment entries with PENDING / VERIFIED / REJECTED states;
- Owner/Manager/Partner verify/reject controls;
- remaining balance and verified collection total;
- receipt/customer display that distinguishes amount due, verified received, and remaining balance.

Do not claim the service module is commercially complete until the UI is implemented and browser-tested against the exact candidate SHA.


## Payment ledger concurrency hardening — 4 Dec 2026

Payment submission already locks the parent order before inserting a payment entry. The original verification RPC locked the payment entry first and then the order, creating an order/entry lock inversion under concurrent submission and verification.

The additive migration `20261204_nortago_order_payment_lock_order_first_v1.sql` corrects this by:
- reading the payment entry's parent order ID without taking a row lock;
- locking the parent order first;
- locking and revalidating the payment entry second;
- aggregating verified entries and updating payment status while the order lock is held.

This preserves the same order-first lock discipline across payment mutations. The CI workflow applies and replays the migration after the original ledger migration. The existing payment-ledger smoke test remains the functional regression check. This fix has not yet been applied to staging and is not evidence of a concurrency stress test.
