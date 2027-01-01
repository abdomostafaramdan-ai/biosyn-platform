-- No e-mail template or offer setting still carries the old end date. Read-only.
do $$
declare bad text;
begin
  select string_agg(proname, ', ') into bad from pg_proc where pronamespace = 'public'::regnamespace and prokind = 'f'
    and proname ~ '^(newyear|activate|lifecycle|offer6|lastday)_email_html$|^offer_remind' and pg_get_functiondef(oid) ~ '(^|[^0-9])1 يناير|الليلة';
  assert bad is null, 'old date in ' || bad;
  assert not exists (select 1 from plans where code like 'newyear-%' and sale_ends <> '2027-01-05 21:59:59+00'), 'sale_ends';
  assert lastday_email_html('عبده', 'u', 'u') like '%الثلاثاء 5 يناير 2027%' and newyear_email_html('ع', 'u', 'u') like '%5 يناير%', 'templates';
  raise notice 'offer date ok';
end $$;
