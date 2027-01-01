-- Run ONLY after the owner approves. Steps, in this order:
--   0) re-read the live bodies of every function in ROLLBACK.sql and stop if any differs from it (someone changed production meanwhile)
--   1) migrations 0198, 0199, 0200, 0201 (each in its own transaction)
--   2) deploy email-track, send-emails, email-unsub, resend-webhook (verify_jwt = false). Payment webhooks are NOT touched: they only queue emails
--   3) Resend > Webhooks: https://<project>.supabase.co/functions/v1/resend-webhook (delivered, delivery_delayed, bounced, complained, failed, suppressed); its signing secret is saved as RESEND_WEBHOOK_SECRET
--   4) publish docs/   5) this file. Follow-up emails stay off until they are switched on from «نتائج البريد والمتابعة»
select cron.schedule('campaign-tick', '*/5 * * * *', $$select public.campaign_tick()$$);   -- scheduled campaigns only
select cron.schedule('email-growth', '0 9 * * *', $$select public.growth_run(false)$$);   -- 11:00 Cairo (winter time), does nothing while disabled
-- To undo: ROLLBACK.sql
