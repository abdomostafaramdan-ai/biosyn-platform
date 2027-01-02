-- Saturday 2 January 2027, 10:00 Cairo: one e-mail to everybody saying the New Year offer was extended until 3:00 pm.
do $$
declare d text := pg_get_functiondef('public.lastday_email_html'::regproc); a text;
begin
  foreach a in array array['@@NAME@@ينتهي العرض اليوم<br>الساعة 3:00 عصرًا', 'كل الدورات المسجلة على Biosyn Eg لمدة 6 أشهر</p>', 'ينتهي العرض اليوم | Biosyn Eg', '15 دورة مسجلة لمدة 6 أشهر بـ 499 ج.م. بعد ذلك يعود', 'ينتهي العرض يوم السبت 2 يناير'] loop
    if position(a in d) = 0 then raise exception 'text not found: %', a; end if;
  end loop;
  d := replace(d, '@@NAME@@ينتهي العرض اليوم<br>الساعة 3:00 عصرًا', '@@NAME@@مدّدنا العرض<br>حتى 3:00 عصر اليوم');
  d := replace(d, 'كل الدورات المسجلة على Biosyn Eg لمدة 6 أشهر</p>', 'كان موعد انتهاء عرض رأس السنة أمس، ومدّدناه ساعات إضافية لمن فاته الاشتراك.</p><p style="margin:10px 0 0;font-size:17px;line-height:30px;color:#ffffff;font-weight:700">كل الدورات المسجلة لمدة 6 أشهر</p>');
  d := replace(d, 'ينتهي العرض اليوم | Biosyn Eg', 'مدّدنا عرض رأس السنة | Biosyn Eg');
  d := replace(d, '15 دورة مسجلة لمدة 6 أشهر بـ 499 ج.م. بعد ذلك يعود', 'تم تمديد عرض رأس السنة حتى 3:00 عصر اليوم: 15 دورة لمدة 6 أشهر بـ 499 ج.م. بعد ذلك يعود');
  d := replace(d, 'ينتهي العرض يوم السبت 2 يناير', 'تم تمديد العرض حتى يوم السبت 2 يناير');
  execute d;
end $$;

insert into public.email_campaigns (name, subject, heading, body, cta_label, cta_url, audience, template, status, ignore_cap)
select 'تمديد عرض رأس السنة حتى 3 عصرًا (2 يناير 2027)' || x.n, '{name}، مدّدنا العرض: 6 أشهر بـ 499 جنيهًا حتى 3 عصر اليوم', 'مدّدنا العرض حتى 3:00 عصر اليوم',
  E'كان موعد انتهاء عرض رأس السنة أمس، ومدّدناه حتى اليوم، السبت 2 يناير، الساعة 3:00 عصرًا بتوقيت القاهرة.\nاشتراك 6 أشهر في كل الدورات المسجلة بـ **499 جنيهًا** بدلًا من 1,499 جنيهًا.',
  'اشترك الآن بـ 499 ج.م', 'https://biosyneg.com/new-year.html?utm_source=email&utm_medium=reminder&utm_campaign=' || x.u, x.a, 'lastday', 'draft', true
from (values (' · المنصة', 'newyear-extended', 'all_students'), (' · المنصة القديمة وعملاء فواتيرك', 'newyear-extended-legacy', 'legacy_pending')) x(n, u, a)
where not exists (select 1 from public.email_campaigns c where c.name = 'تمديد عرض رأس السنة حتى 3 عصرًا (2 يناير 2027)' || x.n);

-- sends one of the two; leaves out buyers of the offer, dead addresses and anybody the other one already covers
create or replace function public.newyear_ext_send(p_audience text) returns json
 language plpgsql security definer set search_path to 'public' as $$
declare c email_campaigns; r campaign_recipients; m record; n int := 0;
begin
  perform cron.unschedule(jobname) from cron.job where jobname = case p_audience when 'all_students' then 'newyear-ext-1' else 'newyear-ext-2' end;
  if now() > '2027-01-02 11:00+00' or not exists (select 1 from plans where code = 'newyear-6m' and active and sale_ends > now()) then return json_build_object('skipped', 'offer is over'); end if;
  select * into c from email_campaigns where template = 'lastday' and audience = p_audience and name like 'تمديد عرض رأس السنة%' and status = 'draft' for update;
  if c.id is null then return json_build_object('skipped', 'nothing to send'); end if;
  insert into campaign_recipients (campaign_id, email, name, user_id)
  select c.id, a.email, a.name, a.user_id from campaign_audience(p_audience) a
   where not is_excluded_email(a.email)
     and not exists (select 1 from email_delivery d where lower(d.email) = a.email and d.kind in ('bounced', 'suppressed', 'complained'))
     and not exists (select 1 from payments p join auth.users u on u.id = p.user_id join plans pl on pl.id = p.plan_id where lower(u.email::text) = a.email and p.status = 'paid' and pl.code like 'newyear-%')
     and (p_audience = 'all_students' or not exists (select 1 from auth.users u join profiles p on p.id = u.id where lower(u.email::text) = a.email))
  on conflict do nothing;
  for r in select * from campaign_recipients where campaign_id = c.id and status = 'queued' loop
    select * into m from campaign_mail(c, r.name, r.token);
    perform enqueue_email('campaign:' || r.id, r.email, m.subject, m.html);
    if exists (select 1 from email_outbox where dedupe_key = 'campaign:' || r.id) then update campaign_recipients set status = 'sent', sent_at = now() where id = r.id; n := n + 1;
    else update campaign_recipients set status = 'skipped' where id = r.id; end if;
  end loop;
  update email_campaigns set status = 'done', total = n, sent = n, started_at = now(), finished_at = now() where id = c.id;
  return json_build_object('sent', n);
end $$;
revoke all on function public.newyear_ext_send(text) from public, anon, authenticated;

do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    execute $c$ select cron.schedule('newyear-ext-1', '0 8 2 1 *', $j$select public.newyear_ext_send('all_students')$j$) $c$;
    execute $c$ select cron.schedule('newyear-ext-2', '2 8 2 1 *', $j$select public.newyear_ext_send('legacy_pending')$j$) $c$;
    -- nothing may leave in the last half hour
    execute $c$ select cron.schedule('newyear-ext-stop', '30 12 2 1 *', $j$update public.email_outbox o set status = 'failed', last_error = 'offer ended' from public.campaign_recipients r join public.email_campaigns e on e.id = r.campaign_id where o.dedupe_key = 'campaign:' || r.id and e.name like 'تمديد عرض رأس السنة%' and o.status = 'pending'; select cron.unschedule('newyear-ext-stop');$j$) $c$;
  end if;
end $$;
