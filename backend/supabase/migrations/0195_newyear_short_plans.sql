-- New Year offer: two shorter lengths beside the two-year plan (nobody bought the 2,499 entry price). Unlisted, end with the offer.
insert into public.plans (code, name, duration_months, price_egp, old_price_egp, active, intl_price, listed, sale_ends) values
 ('newyear-6m', 'عرض رأس السنة: 6 أشهر', 6, 499, 1499, true, 35, false, '2027-01-01T21:59:59Z'),
 ('newyear-1m', 'عرض رأس السنة: شهر واحد', 1, 149, 349, true, 9, false, '2027-01-01T21:59:59Z')
on conflict (code) do nothing;
do $m$ declare s text := pg_get_functiondef('public.offer_remind_send(integer)'::regprocedure); begin
  if s like '%499%' then return; end if;
  s := replace(s, 'pl.code = ''newyear-2y''', 'pl.code like ''newyear-%''');
  s := replace(s, '''تستطيع مشاهدة المحاضرة الأولى من أي دورة مجانًا قبل أن تشترك.''', '''وأضفنا إلى العرض مدة أقصر: <b>6 أشهر بـ 499 ج.م</b> بدلًا من 1,499 ج.م.'', ''تستطيع مشاهدة المحاضرة الأولى من أي دورة مجانًا قبل أن تشترك.''');
  execute s;
end $m$;
select cron.schedule('newyear-off', '1 22 1 1 *', $c$update public.plans set active = false where code like 'newyear-%' and sale_ends < now(); update public.site_content set data = jsonb_set(data, '{on}', 'false') where key = 'promo_popup' and data->>'cta_url' like '%new-year%'; select cron.unschedule('newyear-off');$c$);
update public.site_content set data = data || '{"discount": "6 أشهر بـ 499 ج.م بدلًا من 1,499", "subtitle": "كل الدورات المسجلة وشهاداتها لمدة 6 أشهر، وخيار شهر واحد بـ 149 ج.م. شاهد المحاضرة الأولى مجانًا قبل أن تشترك."}'::jsonb where key = 'promo_popup';
