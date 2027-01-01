-- The owner reopened the New Year offer until Saturday 2 January 2027, 3:00 pm Cairo. Prices do not change; every page shows the new end.
update public.plans set active = true, sale_ends = '2027-01-02 12:59:59+00' where code like 'newyear-%';
update public.site_content set data = data || '{"on": true, "expires": "تم تمديد العرض حتى السبت 2 يناير، الساعة 3:00 عصرًا"}'::jsonb where key = 'promo_popup' and data->>'cta_url' like '%new-year%';
do $$
declare p record; d text;
begin
  for p in select oid from pg_proc where pronamespace = 'public'::regnamespace and proname in
    ('newyear_email_html', 'activate_email_html', 'lifecycle_email_html', 'offer6_email_html', 'lastday_email_html', 'offer_remind', 'offer_remind_send') loop
    d := pg_get_functiondef(p.oid);
    d := replace(d, 'ينتهي العرض الليلة<br>الساعة 11:59', 'ينتهي العرض اليوم<br>الساعة 3:00 عصرًا');
    d := replace(d, 'ينتهي العرض الليلة | Biosyn Eg', 'ينتهي العرض اليوم | Biosyn Eg');
    d := replace(d, 'بعد 11:59 الليلة، يعود', 'بعد الساعة 3:00 عصرًا، يعود');
    d := replace(replace(d, 'الجمعة 1 يناير', 'السبت 2 يناير'), '1 يناير', '2 يناير');
    d := replace(d, '11:59 مساءً', '3:00 عصرًا');
    execute d;
  end loop;
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    execute $c$ select cron.schedule('newyear-off', '0 13 2 1 *', $j$update public.plans set active = false where code like 'newyear-%' and sale_ends < now(); update public.site_content set data = jsonb_set(data, '{on}', 'false') where key = 'promo_popup' and data->>'cta_url' like '%new-year%'; select cron.unschedule('newyear-off');$j$) $c$;
  end if;
end $$;
