-- The offer reminder carries no end date, so it stays true whatever the owner decides about the last day.
do $$
declare d text := pg_get_functiondef('public.lastday_email_html(text,text,text,boolean)'::regprocedure);
begin
  d := replace(d, '@@NAME@@عرض رأس السنة متاح<br>حتى 5 يناير', '@@NAME@@عرض رأس السنة<br>على Biosyn Eg');
  d := replace(d, 'بعد ذلك يعود السعر إلى', 'بعد العرض يعود السعر إلى');
  d := replace(d, 'بعد 5 يناير، يعود السعر', 'بعد العرض، يعود السعر');
  d := replace(d, 'ينتهي العرض يوم الثلاثاء 5 يناير 2027، الساعة 11:59 مساءً بتوقيت القاهرة.', 'العرض متاح لفترة محدودة.');
  execute d;
  if pg_get_functiondef('public.lastday_email_html(text,text,text,boolean)'::regprocedure) ~ 'يناير|11:59|الليلة' then raise exception 'a date is left'; end if;
end $$;
update public.email_campaigns set subject = '{name}، 15 دورة لمدة 6 أشهر بـ 499 جنيهًا', heading = 'عرض رأس السنة على Biosyn Eg' where template = 'lastday' and status <> 'done';
