# Tests

| Suite | What it covers | How to run |
|---|---|---|
| `backend/tests/lib.test.mjs` | payment signatures (Stripe, Paymob, Fawaterk), gateway fee gross-up, Bunny signed URLs | `cd backend && node --experimental-strip-types tests/lib.test.mjs` |
| `backend/tests/db_integration.sql` | prices, offer guard, discount codes, idempotent fulfilment, plan stacking, privilege escalation, admin RPC refusal, row-level security for students and visitors, manual-payment proof checks | paste into the Supabase SQL editor; it rolls itself back and prints one `RESULT … PASS/FAIL` line |
| `tests/e2e/run.mjs` | the real pages (desktop + phone) against a fake backend: smoke (no JS errors, no sideways scroll, no XSS from data), pricing, course page, login + redirect safety, New Year offer checkout incl. InstaPay upload success and failure | `npm i playwright && npx playwright install chromium && node tests/e2e/run.mjs` |
