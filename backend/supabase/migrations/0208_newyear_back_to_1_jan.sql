-- The owner cancelled the extension: the New Year offer ends Friday 1 January 2027, 23:59 Cairo, as first announced. Undoes 0206 and 0207.
update public.plans set sale_ends = '2027-01-01 21:59:59+00' where code like 'newyear-%';
update public.site_content set data = jsonb_set(data, '{expires}', '"العرض متاح حتى 1 يناير 2027"') where key = 'promo_popup' and data->>'cta_url' like '%new-year%';
do $$
declare p record; d text;
begin
  for p in select oid, proname from pg_proc where pronamespace = 'public'::regnamespace and proname in
    ('newyear_email_html', 'activate_email_html', 'lifecycle_email_html', 'offer6_email_html', 'lastday_email_html', 'offer_remind', 'offer_remind_send') loop
    d := pg_get_functiondef(p.oid);
    d := replace(replace(d, 'الثلاثاء 5 يناير', 'الجمعة 1 يناير'), '5 يناير', '1 يناير');
    if p.proname = 'lastday_email_html' then
      d := replace(d, '@@NAME@@عرض رأس السنة<br>على Biosyn Eg', '@@NAME@@ينتهي العرض الليلة<br>الساعة 11:59');
      d := replace(d, '<title>عرض رأس السنة | Biosyn Eg</title>', '<title>ينتهي العرض الليلة | Biosyn Eg</title>');
      d := replace(d, 'بعد العرض يعود السعر إلى', 'بعد ذلك يعود السعر إلى');
      d := replace(d, 'بعد العرض، يعود السعر', 'بعد 11:59 الليلة، يعود السعر');
      d := replace(d, 'العرض متاح لفترة محدودة.', 'ينتهي العرض يوم الجمعة 1 يناير 2027، الساعة 11:59 مساءً بتوقيت القاهرة.');
    end if;
    execute d;
  end loop;
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    execute $c$ select cron.alter_job(jobid, schedule := '1 22 1 1 *') from cron.job where jobname = 'newyear-off' $c$;
  end if;
end $$;
update public.email_campaigns set subject = '{name}، ينتهي العرض الليلة الساعة 11:59', heading = 'بقيت ساعات على نهاية العرض' where template = 'lastday' and status <> 'done';
