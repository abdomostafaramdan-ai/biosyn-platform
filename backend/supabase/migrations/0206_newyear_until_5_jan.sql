-- The New Year offer runs until Tuesday 5 January 2027, 23:59 Cairo (was 1 January). Prices do not change.
-- Rollback: set sale_ends back to 2027-01-01 21:59:59+00 and newyear-off to '1 22 1 1 *'.
update public.plans set sale_ends = '2027-01-05 21:59:59+00' where code like 'newyear-%';
update public.site_content set data = jsonb_set(data, '{expires}', '"العرض متاح حتى 5 يناير 2027"') where key = 'promo_popup' and data->>'cta_url' like '%new-year%';
do $$
declare p record; d text;
begin
  for p in select oid from pg_proc where pronamespace = 'public'::regnamespace and proname in
    ('newyear_email_html', 'activate_email_html', 'lifecycle_email_html', 'offer6_email_html', 'lastday_email_html', 'offer_remind', 'offer_remind_send') loop
    d := pg_get_functiondef(p.oid);
    d := replace(replace(d, 'الجمعة 1 يناير', 'الثلاثاء 5 يناير'), '1 يناير', '5 يناير');
    d := replace(d, 'ينتهي العرض الليلة<br>الساعة 11:59', 'عرض رأس السنة متاح<br>حتى 5 يناير');
    d := replace(d, 'ينتهي العرض الليلة | Biosyn Eg', 'عرض رأس السنة | Biosyn Eg');
    d := replace(d, 'بعد 11:59 الليلة، يعود', 'بعد 5 يناير، يعود');
    execute d;
  end loop;
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    execute $c$ select cron.alter_job(jobid, schedule := '1 22 5 1 *') from cron.job where jobname = 'newyear-off' $c$;
  end if;
end $$;
-- the paused reminder must not tell the remaining people that the offer ends tonight
update public.email_campaigns set subject = '{name}، 6 أشهر بـ 499 جنيهًا حتى 5 يناير', heading = 'عرض رأس السنة متاح حتى 5 يناير' where template = 'lastday' and status in ('draft', 'paused');
