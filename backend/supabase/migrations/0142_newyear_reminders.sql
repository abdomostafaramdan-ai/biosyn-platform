-- New Year offer: "remind me before it ends" sign-ups from /new-year.
-- Visitors leave an email (and optionally WhatsApp). They get a confirmation now and two reminders
-- (3 days and 1 day before the end), skipped for anyone who already bought the offer or opted out.

create table if not exists public.offer_reminders (
  email      text primary key,
  phone      text,
  offer      text not null default 'newyear-2y',
  source     text,
  created_at timestamptz not null default now(),
  sent       text[] not null default '{}',
  token      uuid not null default gen_random_uuid()
);
alter table public.offer_reminders enable row level security;
create policy offer_reminders_admin on public.offer_reminders for select to authenticated using (is_admin());

create or replace function public.offer_remind(p_email text, p_phone text default null, p_source text default null)
returns text language plpgsql security definer set search_path to 'public' as $$
declare e text := lower(btrim(coalesce(p_email, ''))); tk uuid; ph text := nullif(regexp_replace(coalesce(p_phone, ''), '[^0-9+]', '', 'g'), ''); ip text;
begin
  if e !~* '^[a-z0-9._%+''-]+@[a-z0-9.-]+\.[a-z]{2,}$' or length(e) > 200 then raise exception 'invalid email'; end if;
  if ph is not null and (length(ph) < 8 or length(ph) > 16) then raise exception 'invalid phone'; end if;
  if now() > (select sale_ends from plans where code = 'newyear-2y') then raise exception 'offer ended'; end if;
  ip := split_part(coalesce(current_setting('request.headers', true)::json->>'x-forwarded-for', 'na'), ',', 1);
  if not chat_hit('rem:' || ip, 8) or not chat_hit('rem:all', 2000) then raise exception 'too many requests'; end if;
  insert into offer_reminders (email, phone, source) values (e, ph, left(p_source, 120))
  on conflict (email) do update set phone = coalesce(excluded.phone, offer_reminders.phone)
  returning token into tk;
  delete from email_optouts where email = e;   -- an explicit request is fresh consent
  perform enqueue_email('nyrem0:' || e, e, 'سنذكّرك قبل انتهاء عرض رأس السنة',
    email_html('تم، سنذكّرك قبل انتهاء العرض',
      array['سجّلنا طلبك، وسنرسل لك تذكيرًا قبل انتهاء <b>عرض رأس السنة</b> بثلاثة أيام، ثم قبل انتهائه بيوم.',
            'العرض: اشتراك سنتين في كل الدورات المسجلة بسعر سنة واحدة، ويشمل أي دورة جديدة تُضاف خلال المدة.',
            'ينتهي العرض يوم <b>1 يناير 2027</b> الساعة 11:59 مساءً بتوقيت القاهرة.'],
      'شاهد تفاصيل العرض', 'new-year.html?utm_source=email&utm_medium=reminder&utm_campaign=newyear',
      rtrim(coalesce(nullif((select value from app_settings where key = 'site_url'), ''), 'https://biosyneg.com'), '/') || '/unsubscribe.html?t=' || tk));
  return 'ok';
end $$;
revoke all on function public.offer_remind(text, text, text) from public;
grant execute on function public.offer_remind(text, text, text) to anon, authenticated;
update security_state set value = value || '["offer_remind"]'::jsonb where key = 'anon_fn_allow' and not value ? 'offer_remind';

-- send one reminder round (p_days = 3 or 1) to everyone who asked and has not bought yet
create or replace function public.offer_remind_send(p_days int)
returns int language plpgsql security definer set search_path to 'public' as $$
declare r record; n int := 0; tag text := 'd' || p_days;
begin
  for r in
    select o.email, o.token from offer_reminders o
     where o.offer = 'newyear-2y' and not (tag = any(o.sent))
       and not exists (select 1 from email_optouts x where x.email = o.email)
       and not exists (select 1 from payments p join plans pl on pl.id = p.plan_id join auth.users u on u.id = p.user_id
                        where pl.code = 'newyear-2y' and p.status = 'paid' and lower(u.email) = o.email)
  loop
    perform enqueue_email('nyrem' || p_days || ':' || r.email, r.email,
      case when p_days = 1 then 'غدًا آخر يوم في عرض رأس السنة' else 'تبقّت 3 أيام على انتهاء عرض رأس السنة' end,
      email_html(case when p_days = 1 then 'العرض ينتهي غدًا ⏰' else 'تبقّت 3 أيام على العرض' end,
        array[case when p_days = 1 then 'غدًا، <b>1 يناير 2027</b> الساعة 11:59 مساءً، ينتهي عرض رأس السنة ويعود السعر إلى الباقة السنوية العادية.'
                   else 'عرض رأس السنة ينتهي يوم <b>1 يناير 2027</b>. هذا التذكير الذي طلبته.' end,
              'ادفع ثمن سنة واحدة، وشاهد كل الدورات المسجلة لمدة <b>سنتين</b>، مع كل دورة جديدة تُضاف خلالهما.',
              'تستطيع مشاهدة المحاضرة الأولى من أي دورة مجانًا قبل أن تشترك.'],
        'احصل على العرض', 'new-year.html?utm_source=email&utm_medium=reminder&utm_campaign=newyear-d' || p_days,
        rtrim(coalesce(nullif((select value from app_settings where key = 'site_url'), ''), 'https://biosyneg.com'), '/') || '/unsubscribe.html?t=' || r.token));
    update offer_reminders set sent = sent || tag where email = r.email;
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.offer_remind_send(int) from public, anon, authenticated;

-- 29 Dec and 31 Dec 2026, 10:00 Cairo (08:00 UTC); the second run removes both jobs
select cron.schedule('newyear-remind-3', '0 8 29 12 *', $$select public.offer_remind_send(3)$$);
select cron.schedule('newyear-remind-1', '0 8 31 12 *',
  $$select public.offer_remind_send(1); select cron.unschedule('newyear-remind-3'); select cron.unschedule('newyear-remind-1');$$);

-- the existing unsubscribe page (unsubscribe.html?t=…) also stops these reminders
create or replace function public.reactivation_unsubscribe(p_token uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare e text; legacy boolean;
begin
  update legacy_users set status = 'unsubscribed', note = 'unsubscribed ' || now()::date
   where token = p_token and status in ('queued', 'sent', 'failed');
  legacy := exists (select 1 from legacy_users where token = p_token);
  delete from offer_reminders where token = p_token returning email into e;
  if e is not null then insert into email_optouts (email, source) values (e, 'offer-reminder') on conflict do nothing; end if;
  return legacy or e is not null;
end $$;
grant execute on function public.reactivation_unsubscribe(uuid) to anon, authenticated;
