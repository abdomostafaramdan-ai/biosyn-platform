-- Fawaterk sweep also checks attempts marked failed that still hold an invoice number (a retry used to supersede the
-- attempt that held the invoice the customer then paid). The edge function settles only what Fawaterk reports paid.
select cron.schedule('fawaterk-sweep', '*/5 * * * *', $$
  select net.http_post(url := 'https://qdlvvwwlsofcngedoaya.supabase.co/functions/v1/webhook-fawaterk',
                       headers := '{"Content-Type":"application/json"}'::jsonb, body := '{"sweep":true}'::jsonb, timeout_milliseconds := 60000)
   where exists (select 1 from public.payments where gateway::text = 'fawaterk' and status in ('pending', 'failed')
                 and gateway_ref is not null and created_at > now() - interval '3 days')
$$);
