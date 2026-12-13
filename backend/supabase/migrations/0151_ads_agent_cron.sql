-- Ads agent: one report per active campaign every morning (09:15 Cairo = 07:15 UTC), emailed to notify_email.
-- The function itself skips a campaign that already has a report from the last 20 hours.
select cron.schedule('ads-agent-daily', '15 7 * * *', $$
  select net.http_post(url := 'https://qdlvvwwlsofcngedoaya.supabase.co/functions/v1/ads-agent',
                       headers := '{"Content-Type":"application/json"}'::jsonb, body := '{}'::jsonb, timeout_milliseconds := 120000)
$$);
