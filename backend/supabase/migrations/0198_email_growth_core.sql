-- Email growth, part 1: delivery events, click -> website journey, last-click attribution, contact stages, follow-up engine.
-- Additive only. Nothing here sends an email: the engine is off until site_content 'email_growth' says enabled = true
-- AND a cron job is created (see backend/email-growth/ACTIVATE.sql).

-- ---------- storage ----------
alter table public.email_outbox add column if not exists provider_id text;
create index if not exists email_outbox_provider_idx on public.email_outbox (provider_id) where provider_id is not null;
create index if not exists email_outbox_to_idx on public.email_outbox (lower(to_email), created_at);
create index if not exists campaign_recipients_email_idx on public.campaign_recipients (lower(email), sent_at);

create table if not exists public.email_delivery (          -- what Resend tells us after the API accepted the message
  event_id text primary key,                                -- svix-id: makes repeated webhooks harmless
  outbox_id uuid references public.email_outbox (id) on delete set null,
  provider_id text, email text,
  kind text not null check (kind in ('delivered', 'delayed', 'bounced', 'complained', 'failed', 'suppressed')),
  detail text, at timestamptz not null default now());
create index if not exists email_delivery_outbox_idx on public.email_delivery (outbox_id, kind);

create table if not exists public.growth_sends (            -- one row per follow-up email
  id uuid primary key default gen_random_uuid(), flow text not null, email text not null, name text, user_id uuid,
  token uuid not null unique default gen_random_uuid(), variant text not null default 'A', sent_at timestamptz not null default now());
create index if not exists growth_sends_email_idx on public.growth_sends (email, sent_at);
create index if not exists growth_sends_flow_idx on public.growth_sends (flow, sent_at);

create table if not exists public.growth_clicks (           -- cid travels in the link instead of the email or the unsubscribe token
  cid uuid primary key default gen_random_uuid(), source text not null, ref_id uuid not null, campaign_id uuid, flow text,
  email text not null, link text, at timestamptz not null default now(), vid text, landed_at timestamptz,
  auto boolean not null default false);                   -- opened by a mail security scanner, not by a person
create index if not exists growth_clicks_email_idx on public.growth_clicks (email, at);
create index if not exists growth_clicks_vid_idx on public.growth_clicks (vid) where vid is not null;
create index if not exists growth_clicks_ref_idx on public.growth_clicks (ref_id);

create table if not exists public.contact_prefs (           -- the field a reader picked himself inside an email
  email text primary key, field text not null, updated_at timestamptz not null default now());

do $$ declare t text; begin
  foreach t in array array['email_delivery', 'growth_sends', 'growth_clicks', 'contact_prefs'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);   -- read only through the admin functions below
  end loop;
end $$;

alter table public.email_events drop constraint if exists email_events_source_check;
alter table public.email_events add constraint email_events_source_check check (source in ('reactivation', 'campaign', 'flow'));

insert into public.site_content (key, data) values ('email_growth', jsonb_build_object(
  'enabled', false, 'since', null, 'gap_hours', 72, 'cap_7d', 2, 'daily_max', 150, 'cold_after', 6,
  'flows', jsonb_build_object('noopen', true, 'noclick', true, 'clicked', true, 'registered', true, 'pricing', true, 'subscribed', true)))
on conflict (key) do nothing;

-- ---------- who opened / clicked: a person or a machine? (raw events are never deleted, only labelled) ----------
-- University and company mail filters open every link within seconds of delivery from a Windows browser in a data centre.
-- Checked on 270 real click events (Nov-Dec 2026): 184 came within 2 minutes of sending, from 28 addresses, 12 of which «clicked» 9 campaigns each; no buyer was among them.
create or replace function public.email_click_auto(p_ua text, p_gap interval) returns boolean language sql immutable set search_path to 'public' as $$
  select coalesce(p_ua, '') = '' or p_ua ~* '(bot|crawl|spider|curl|python|headless|scanner|preview|barracuda|proofpoint|mimecast)'
      or (coalesce(p_gap < interval '2 minutes', false) and p_ua !~* '(Mobile|iPhone|iPad)');
$$;
-- Apple Mail downloads pictures for every message through its own proxy, whose user agent is exactly «Mozilla/5.0»
create or replace function public.email_open_auto(p_ua text, p_gap interval) returns boolean language sql immutable set search_path to 'public' as $$
  select coalesce(p_ua, '') in ('', 'Mozilla/5.0') or p_ua ~* '(bot|crawl|spider|curl|python|headless|scanner|barracuda|proofpoint|mimecast)'
      or (coalesce(p_gap < interval '1 minute', false) and p_ua !~* '(Mobile|iPhone|iPad|GoogleImageProxy|YahooMailProxy)');
$$;
create or replace view public.email_events_x as
  select e.id, e.source, e.ref_id, e.campaign_id, e.kind, e.link, e.at, lower(btrim(coalesce(r.email, g.email, l.email))) email, o.sent_at,
         case when e.kind = 'click' then email_click_auto(e.ua, e.at - o.sent_at) else email_open_auto(e.ua, e.at - o.sent_at) end auto
    from email_events e
    left join campaign_recipients r on e.source = 'campaign' and r.id = e.ref_id
    left join growth_sends g on e.source = 'flow' and g.id = e.ref_id
    left join legacy_users l on e.source = 'reactivation' and l.id = e.ref_id
    left join lateral (select max(x.sent_at) sent_at from email_outbox x where x.sent_at <= e.at + interval '10 seconds'
       and x.dedupe_key in (case e.source when 'campaign' then 'campaign:' when 'flow' then 'growth:' else 'reactivation:' end || e.ref_id, 'reactivation-blast-1:' || e.ref_id)) o on true;
revoke all on public.email_events_x from public, anon, authenticated; grant select on public.email_events_x to service_role;

-- ---------- delivery webhook ----------
create or replace function public.record_email_delivery(p_event text, p_provider text, p_email text, p_kind text, p_detail text, p_hard boolean, p_at timestamptz)
returns void language plpgsql security definer set search_path to 'public' as $$
declare v_out uuid; v_email text := lower(btrim(p_email));
begin
  select id into v_out from email_outbox where provider_id = p_provider;
  insert into email_delivery (event_id, outbox_id, provider_id, email, kind, detail, at)
  values (p_event, v_out, p_provider, v_email, p_kind, left(p_detail, 300), coalesce(p_at, now())) on conflict do nothing;
  -- a dead mailbox or a spam complaint stops every marketing email to that address (account and payment emails still go out)
  -- two different messages that bounced within 60 days (typically a full, abandoned mailbox) count as dead too
  if v_email is not null and ((p_kind = 'bounced' and p_hard) or p_kind in ('complained', 'suppressed')
     or (p_kind = 'bounced' and (select count(distinct provider_id) from email_delivery d where d.email = v_email and d.kind = 'bounced' and d.at > now() - interval '60 days') >= 2)) then
    insert into email_optouts (email, source) values (v_email, p_kind) on conflict do nothing;
    update campaign_recipients set status = 'skipped' where lower(email) = v_email and status = 'queued';
  end if;
end $$;

-- ---------- clicks ----------
create or replace function public.growth_click(p_token uuid, p_link text, p_ua text)
returns text language plpgsql security definer set search_path to 'public' as $$
declare
  v_site text := rtrim(coalesce(nullif((select value from app_settings where key = 'site_url'), ''), 'https://biosyneg.com'), '/');
  g growth_sends; r campaign_recipients; c email_campaigns; l legacy_users; v_kind text; v_to text; v_cid uuid;
  v_src text; v_ref uuid; v_camp uuid; v_email text; v_link text := case when p_link is null then null when p_link ~ '^[a-z0-9_-]{1,80}$' then p_link else 'cta' end;
begin
  select * into g from growth_sends where token = p_token;
  if g.id is null then
    select * into r from campaign_recipients where token = p_token;
    if r.id is not null then select * into c from email_campaigns where id = r.campaign_id; end if;
  end if;

  if g.id is not null or coalesce(c.template, '') like 'growth:%' then
    v_kind := coalesce(g.flow, split_part(c.template, ':', 2));
    v_src := case when g.id is not null then 'flow' else 'campaign' end;
    v_ref := coalesce(g.id, r.id); v_camp := c.id; v_email := lower(btrim(coalesce(g.email, r.email)));
    if v_link like 'f-%' and exists (select 1 from course_faculties where faculty = substr(v_link, 3)) then
      v_to := '/topic-' || substr(v_link, 3) || '.html';
      insert into contact_prefs (email, field) values (v_email, substr(v_link, 3)) on conflict (email) do update set field = excluded.field, updated_at = now();
    elsif v_link like 'c-%' and exists (select 1 from courses where slug = substr(v_link, 3) and status::text = 'published') then
      v_to := '/course-' || substr(v_link, 3) || '.html';
    else
      v_to := coalesce(case when g.id is null then nullif(btrim(c.cta_url), '') end, growth_path(v_kind), '/pricing.html');
      if v_link is not null then v_link := 'cta'; end if;
    end if;
    if v_to !~* '^https://' then v_to := v_site || '/' || ltrim(v_to, '/'); end if;
    if v_to !~ 'utm_source=' then
      v_to := v_to || case when strpos(v_to, '?') > 0 then '&' else '?' end || 'utm_source=email&utm_medium=' || v_src || '&utm_campaign=growth-' || v_kind || '&utm_content=' || coalesce(v_link, '');
    end if;
    if (select count(*) from email_events where ref_id = v_ref and at > now() - interval '1 hour') < 50 then
      insert into email_events (source, ref_id, campaign_id, kind, link, ua)
      values (v_src, v_ref, v_camp, case when v_link is null then 'open' else 'click' end, v_link, left(p_ua, 200));
    end if;
  else
    v_to := log_email_event(p_token, p_link, p_ua);        -- older emails keep working exactly as before
    if r.id is not null then v_src := 'campaign'; v_ref := r.id; v_camp := r.campaign_id; v_email := lower(btrim(r.email));
    else select * into l from legacy_users where token = p_token; v_src := 'reactivation'; v_ref := l.id; v_email := lower(btrim(l.email)); end if;
  end if;
  if v_link is null or v_ref is null then return v_to; end if;
  if (select count(*) from growth_clicks where ref_id = v_ref and at > now() - interval '1 hour') >= 50 then return v_to; end if;
  insert into growth_clicks (source, ref_id, campaign_id, flow, email, link, auto) values (v_src, v_ref, v_camp, g.flow, v_email, v_link,
    email_click_auto(p_ua, now() - (select max(x.sent_at) from email_outbox x where x.dedupe_key in (case v_src when 'campaign' then 'campaign:' when 'flow' then 'growth:' else 'reactivation:' end || v_ref, 'reactivation-blast-1:' || v_ref))))
  returning cid into v_cid;
  return v_to || case when strpos(v_to, '?') > 0 then '&' else '?' end || 'ec=' || v_cid;
end $$;

-- the site calls this once with the anonymous visitor id it already uses for traffic; a cid can be claimed once, within a day
create or replace function public.growth_land(p_ec uuid, p_vid text)
returns void language sql security definer set search_path to 'public' as $$
  update growth_clicks set vid = p_vid, landed_at = now()
   where cid = p_ec and vid is null and at > now() - interval '1 day' and p_vid ~ '^[A-Za-z0-9-]{8,40}$';
$$;

-- ---------- unsubscribe also understands follow-up tokens ----------
do $mig$ declare d text; n text; begin
  d := pg_get_functiondef('public.reactivation_unsubscribe(uuid)'::regprocedure);
  if d not like '%growth_sends%' then
    n := replace(d, $a$  if v_email is null then return false; end if;$a$, $b$  if v_email is null then select lower(btrim(email)) into v_email from growth_sends where token = p_token; end if;
  if v_email is null then return false; end if;$b$);
    if n = d then raise exception 'reactivation_unsubscribe anchor not found'; end if;
    d := replace(n, $a$  update campaign_recipients set status = 'skipped'$a$, $b$  update legacy_users set status = 'unsubscribed', note = 'unsubscribed ' || now()::date where lower(btrim(email)) = v_email and status in ('queued', 'sent', 'failed');
  update campaign_recipients set status = 'skipped'$b$);
    if n = d then raise exception 'reactivation_unsubscribe second anchor not found'; end if;
    execute d;
  end if;
end $mig$;

-- ---------- attribution: every payment and every new account is counted ONCE, for one email ----------
-- how = 'click'    : the last email this person really clicked in the 7 days before (the reliable number)
-- how = 'received' : no click, but a marketing email reached him in the 7 days before (only «possible», shown apart)
create or replace function public.mail_attribution()
returns table(kind text, obj_id uuid, user_id uuid, amount numeric, at timestamptz, how text, source text, ref_id uuid, campaign_id uuid)
language sql stable security definer set search_path to 'public' as $$
  with k as materialized (select e.source, e.ref_id, e.campaign_id, e.at, e.email from email_events_x e where e.kind = 'click' and not e.auto),
  usr as materialized (select u.id, lower(btrim(u.email::text)) email, u.created_at from auth.users u join profiles p on p.id = u.id where p.role::text not in ('admin', 'support')),
  who as materialized (
    select u.id uid, k.source, k.ref_id, k.campaign_id, k.at from k join usr u on u.email = k.email
    union
    select v.user_id, c.source, c.ref_id, c.campaign_id, c.at        -- clicked with one address, registered with another (same browser)
      from growth_clicks c join (select distinct vid, user_id from visits where user_id is not null) v on v.vid = c.vid where not c.auto),
  got as materialized (
    select u.id uid, 'campaign' source, r.id ref_id, r.campaign_id, o.sent_at at
      from usr u join campaign_recipients r on lower(r.email) = u.email join email_outbox o on o.dedupe_key = 'campaign:' || r.id and o.status = 'sent'
    union all
    select u.id, 'flow', g.id, null, o.sent_at from usr u join growth_sends g on g.email = u.email join email_outbox o on o.dedupe_key = 'growth:' || g.id and o.status = 'sent'
    union all
    select u.id, 'reactivation', l.id, null, o.sent_at from usr u join legacy_users l on lower(btrim(l.email)) = u.email
      join email_outbox o on o.dedupe_key in ('reactivation:' || l.id, 'reactivation-blast-1:' || l.id) and o.status = 'sent'),
  ev as materialized (
    select 'payment' kind, p.id, p.user_id, p.amount_egp amount, coalesce(p.paid_at, p.created_at) at from payments p join usr u on u.id = p.user_id where p.status::text = 'paid' and p.amount_egp > 0
    union all select 'signup', u.id, u.id, 0, u.created_at from usr u),
  c as (
    select ev.*, 'click' how, w.source, w.ref_id, w.campaign_id, w.at t, 1 pri from ev join who w on w.uid = ev.user_id and w.at < ev.at and w.at > ev.at - interval '7 days'
    union all
    select ev.*, 'received', g.source, g.ref_id, g.campaign_id, g.at, 2 from ev join got g on g.uid = ev.user_id and g.at < ev.at and g.at > ev.at - interval '7 days')
  select distinct on (c.kind, c.id) c.kind, c.id, c.user_id, c.amount, c.at, c.how, c.source, c.ref_id, c.campaign_id from c order by c.kind, c.id, c.pri, c.t desc;
$$;
create or replace function public.growth_attribution()
returns table(payment_id uuid, user_id uuid, amount numeric, paid_at timestamptz, source text, ref_id uuid, campaign_id uuid)
language sql stable security definer set search_path to 'public' as $$
  select m.obj_id, m.user_id, m.amount, m.at, m.source, m.ref_id, m.campaign_id from mail_attribution() m where m.kind = 'payment' and m.how = 'click';
$$;

-- ---------- contacts: one row per address with its stage (what they did) and field (what they told us) ----------
create or replace function public.growth_contacts()
returns table(email text, name text, user_id uuid, stage text, field text)
language sql stable security definer set search_path to 'public' as $$
  with cfg as (select coalesce((data->>'cold_after')::int, 6) cold from site_content where key = 'email_growth'),
  eng as materialized (
    select distinct e.email from email_events_x e where e.at > now() - interval '90 days' and not e.auto and e.email is not null),
  got as materialized (
    select lower(to_email) email, count(*) n from email_outbox
     where status = 'sent' and created_at > now() - interval '90 days' and dedupe_key ~ '^(campaign|growth|reactivation)' group by 1),
  vw as materialized (                                            -- one pass over the visits instead of one per person
    select user_id, bool_or(path ~ '^/(pricing|new-year)' and at > now() - interval '30 days') price, (array_agg(substring(path from '^/topic-([a-z_]+)') order by at desc) filter (where path like '/topic-%'))[1] topic
      from visits where user_id is not null group by 1),
  acc as (
    select lower(btrim(u.email::text)) email, p.full_name name, p.id user_id,
      case when p.role::text <> 'student' then 'team'
           when exists (select 1 from subscriptions s where s.user_id = p.id and s.ends_at > now()) then 'subscriber'
           when exists (select 1 from payments y where y.user_id = p.id and y.status::text = 'paid') then 'past_customer'
           when exists (select 1 from payments y where y.user_id = p.id and y.status::text in ('pending', 'failed')) then 'checkout_started'
           when vw.price then 'pricing_viewer'
           when u.last_sign_in_at > now() - interval '30 days' then 'registered_active' else 'registered_inactive' end stage,
      vw.topic
      from profiles p join auth.users u on u.id = p.id left join vw on vw.user_id = p.id where u.email is not null),
  lead as (
    select distinct on (lower(btrim(l.email))) lower(btrim(l.email)) email, l.full_name name,
      case when lower(btrim(l.email)) in (select e.email from eng e) then 'lead_engaged'
           when coalesce(got.n, 0) >= (select cold from cfg) then 'lead_cold' else 'lead_quiet' end stage
      from legacy_users l left join got on got.email = lower(btrim(l.email)) where l.status in ('queued', 'sent') and lower(btrim(l.email)) not in (select a.email from acc a)
     order by lower(btrim(l.email)))
  select a.email, a.name, a.user_id, a.stage, coalesce(cp.field, a.topic) from acc a left join contact_prefs cp on cp.email = a.email
  union all
  select l.email, l.name, null, l.stage, cp.field from lead l left join contact_prefs cp on cp.email = l.email;
$$;

-- campaign audiences «growth:<stage>» and «growth:field:<faculty>»; «growth:leads» = everyone worth mailing who is not a subscriber
create or replace function public.growth_audience(p_audience text)
returns table(email text, name text, user_id uuid) language sql stable security definer set search_path to 'public' as $$
  select c.email, c.name, c.user_id from growth_contacts() c
   where p_audience like 'growth:%' and c.stage not in ('team', 'subscriber') and not is_excluded_email(c.email)
     and (split_part(p_audience, ':', 2) = c.stage
          or (split_part(p_audience, ':', 2) = 'field' and c.field = split_part(p_audience, ':', 3))
          or (split_part(p_audience, ':', 2) = 'leads' and c.stage <> 'lead_cold'));
$$;
do $mig$ declare d text; n text; begin
  d := pg_get_functiondef('public.campaign_audience(text)'::regprocedure);
  if d not like '%growth_audience%' then
    n := replace(d, $a$where p_audience = 'newsletter')$a$, $b$where p_audience = 'newsletter'
    union all select g.email, g.name, g.user_id from growth_audience(p_audience) g)$b$);
    if n = d then raise exception 'campaign_audience anchor not found'; end if;
    execute n;
  end if;
end $mig$;

-- ---------- who may receive a marketing email right now ----------
create or replace function public.growth_can_mail(p_email text)
returns boolean language sql stable security definer set search_path to 'public' as $$
  with cfg as (select coalesce((select data from site_content where key = 'email_growth'), '{}') d), e as (select lower(btrim(p_email)) a)
  select valid_email((select a from e)) and not is_excluded_email((select a from e))
     and not exists (select 1 from email_optouts o, e where o.email = e.a)
     and not exists (select 1 from legacy_users l, e where lower(btrim(l.email)) = e.a and l.status = 'unsubscribed')
     and not exists (select 1 from email_outbox x, e, cfg where lower(x.to_email) = e.a and x.dedupe_key ~ '^(campaign:|growth:|reactivation|nurture:|abandon:|nyrem)'
                       and x.created_at > now() - make_interval(hours => coalesce((cfg.d->>'gap_hours')::int, 72)))
     and (select count(*) from email_outbox x, e where lower(x.to_email) = e.a and x.dedupe_key ~ '^(campaign:|growth:|reactivation|nurture:|abandon:|nyrem)'
             and x.created_at > now() - interval '7 days') < (select coalesce((d->>'cap_7d')::int, 2) from cfg);
$$;

-- ---------- follow-ups: who is due for which one (most valuable first; a person gets at most one) ----------
create or replace function public.growth_due()
returns table(flow text, email text, name text, user_id uuid)
language sql stable security definer set search_path to 'public' as $$
  with cfg as (select coalesce(data, '{}') d, coalesce((data->>'since')::timestamptz, 'infinity') since from site_content where key = 'email_growth'),
  st as materialized (select * from growth_contacts()),
  snt as materialized (                                            -- only campaigns that started after the engine was switched on
    select r.id, lower(r.email) email, r.sent_at, bool_or(e.kind = 'open') o, bool_or(e.kind = 'click') k, max(e.at) filter (where e.kind = 'click') k_at
      from campaign_recipients r left join email_events_x e on e.ref_id = r.id and not e.auto
     where r.status = 'sent' and r.sent_at >= (select since from cfg) and r.sent_at > now() - interval '14 days' group by r.id),
  c as (
    select 1 pri, 'subscribed' flow, u.email::text email, p.full_name name, s.user_id
      from subscriptions s join auth.users u on u.id = s.user_id join profiles p on p.id = s.user_id
     where s.payment_id is not null and s.ends_at > now() and s.created_at between now() - interval '4 days' and now() - interval '20 hours' and s.created_at >= (select since from cfg)
       and not exists (select 1 from subscriptions s0 where s0.user_id = s.user_id and s0.created_at < s.created_at)
    union all
    select 2, 'pricing', st.email, st.name, st.user_id from st
     where st.stage = 'pricing_viewer' and exists (select 1 from visits v where v.user_id = st.user_id and v.path ~ '^/(pricing|new-year)' and v.at >= (select since from cfg)
                                                     and v.at between now() - interval '10 days' and now() - interval '20 hours')
    union all
    select 3, 'clicked', st.email, st.name, null from snt join st on st.email = snt.email
     where st.user_id is null and snt.k and snt.k_at < now() - interval '20 hours'
       and not exists (select 1 from growth_clicks g join visits v on v.vid = g.vid and v.user_id is not null where g.email = st.email)
    union all
    select 4, 'registered', st.email, st.name, st.user_id from st join auth.users u on u.id = st.user_id
     where st.stage in ('registered_active', 'registered_inactive', 'pricing_viewer') and u.created_at between now() - interval '60 days' and now() - interval '8 days'
       and u.email_confirmed_at is not null and not exists (select 1 from nurture_state n where n.user_id = st.user_id and not n.done)
    union all
    select 5, 'noclick', st.email, st.name, st.user_id from snt join st on st.email = snt.email
     where snt.o and not coalesce(snt.k, false) and snt.sent_at < now() - interval '3 days' and st.stage not in ('subscriber', 'team', 'lead_cold')
    union all
    select 6, 'noopen', st.email, st.name, st.user_id from snt join st on st.email = snt.email
     where snt.o is null and snt.sent_at < now() - interval '3 days' and st.stage not in ('subscriber', 'team', 'lead_cold'))
  select distinct on (lower(c.email)) c.flow, lower(c.email), c.name, c.user_id from c, cfg
   where coalesce((cfg.d->'flows'->>c.flow)::boolean, false)
     and not exists (select 1 from growth_sends g where g.email = lower(c.email) and g.flow = c.flow and g.sent_at > now() - interval '60 days')
     and (c.flow = 'subscribed' or growth_can_mail(c.email))
     and not (c.flow = 'subscribed' and (is_excluded_email(c.email) or exists (select 1 from email_optouts o where o.email = lower(c.email))))
   order by lower(c.email), c.pri;
$$;

-- p_dry = true (default) only counts. Real sending needs enabled = true.
create or replace function public.growth_run(p_dry boolean default true)
returns json language plpgsql security definer set search_path to 'public' as $$
declare cfg jsonb := coalesce((select data from site_content where key = 'email_growth'), '{}'); r record; m record; g growth_sends; v_left int; n int := 0;
begin
  if (session_user = 'authenticator' or coalesce(auth.role(), '') in ('anon', 'authenticated')) and not is_admin() then raise exception 'not allowed'; end if;
  if p_dry then
    return json_build_object('dry', true, 'enabled', coalesce((cfg->>'enabled')::boolean, false),
      'due', (select coalesce(json_object_agg(flow, c), '{}') from (select flow, count(*) c from growth_due() group by 1) q));
  end if;
  if not coalesce((cfg->>'enabled')::boolean, false) then return json_build_object('sent', 0, 'skipped', 'disabled'); end if;
  if not pg_try_advisory_xact_lock(hashtext('growth_run')) then return json_build_object('sent', 0, 'skipped', 'already running'); end if;
  v_left := least(coalesce((cfg->>'daily_max')::int, 150) - (select count(*) from growth_sends where sent_at > now() - interval '20 hours')::int,
                  coalesce((select (data->>'total_daily_cap')::int from site_content where key = 'reactivation'), 95) - (select count(*) from email_outbox where created_at > now() - interval '24 hours')::int);
  if v_left <= 0 then return json_build_object('sent', 0, 'skipped', 'daily cap reached'); end if;
  for r in select * from growth_due() order by array_position(array['subscribed', 'pricing', 'clicked', 'registered', 'noclick', 'noopen'], flow) limit v_left loop
    insert into growth_sends (flow, email, name, user_id, variant)
    values (r.flow, r.email, r.name, r.user_id, case when hashtext(r.email || r.flow) % 2 = 0 then 'A' else 'B' end) returning * into g;
    select * into m from growth_mail(g.flow, g.name, g.email, g.token, g.variant);
    perform enqueue_email('growth:' || g.id, g.email, m.subject, replace(m.html, '</body>',
      '<img src="' || email_track_url(g.token) || '" width="1" height="1" alt="" style="display:block;border:0;width:1px;height:1px;opacity:0"></body>'));
    n := n + 1;
  end loop;
  return json_build_object('sent', n);
end $$;

-- ---------- existing campaign screen: templates «growth:<angle>» ----------
do $mig$ declare d text; n text; begin
  d := pg_get_functiondef('public.campaign_mail(public.email_campaigns,text,uuid)'::regprocedure);
  if d not like '%growth_mail%' then
    n := replace(d, $a$  if c.template = 'offer6' then$a$, $b$  if c.template like 'growth:%' then
    select g.html into html from growth_mail(split_part(c.template, ':', 2), p_name, (select r.email from campaign_recipients r where r.token = p_token), p_token, 'A') g;
  elsif c.template = 'offer6' then$b$);
    if n = d then raise exception 'campaign_mail anchor not found'; end if;
    execute n;
  end if;
  d := pg_get_functiondef('public.campaign_send_batch(integer)'::regprocedure);
  if d not like '%growth_can_mail%' then
    n := replace(d, $a$      if c.template = 'offer6' and exists$a$, $b$      if c.template like 'growth:%' and not growth_can_mail(r.email) then update campaign_recipients set status = 'skipped' where id = r.id; continue; end if;
      if (c.template = 'offer6' or c.template like 'growth:%') and exists$b$);
    if n = d then raise exception 'campaign_send_batch anchor not found'; end if;
    execute n;
  end if;
end $mig$;

-- ---------- dashboard ----------
create or replace function public.growth_dashboard(p_days int default 30, p_campaign uuid default null)
returns json language plpgsql stable security definer set search_path to 'public' as $$
declare v json; v_from timestamptz := now() - make_interval(days => least(greatest(coalesce(p_days, 30), 1), 365));
begin
  if not is_admin() then raise exception 'not allowed'; end if;
  with s as materialized (
    select r.id, 'campaign' source, r.campaign_id, c.name label, lower(r.email) email, x.sent_at, 'campaign:' || r.id k from campaign_recipients r join email_campaigns c on c.id = r.campaign_id
      join email_outbox x on x.dedupe_key = 'campaign:' || r.id and x.status = 'sent'         -- «sent» = accepted by Resend, with its real time
     where r.status = 'sent' and x.sent_at >= v_from and (p_campaign is null or r.campaign_id = p_campaign)
    union all
    select g.id, 'flow', null, 'flow:' || g.flow, g.email, x.sent_at, 'growth:' || g.id from growth_sends g join email_outbox x on x.dedupe_key = 'growth:' || g.id and x.status = 'sent' where x.sent_at >= v_from and p_campaign is null),
  ev as materialized (select e.ref_id, count(*) filter (where kind = 'open') o, count(*) filter (where kind = 'open' and not e.auto) os, count(*) filter (where kind = 'click' and not e.auto) k,
                         count(*) filter (where kind = 'click' and e.auto) ka, min(at) filter (where kind = 'click' and not e.auto) k_at from email_events_x e join s on s.id = e.ref_id group by 1),
  dl as materialized (select s.id, bool_or(d.kind = 'delivered') ok, bool_or(d.kind in ('bounced', 'suppressed', 'failed')) bad, bool_or(d.kind = 'complained') spam
                        from s join email_outbox x on x.dedupe_key = s.k join email_delivery d on d.outbox_id = x.id group by 1),
  jr as materialized (                                             -- everything the clicking visitor did in the next 7 days
    select c.ref_id, c.vid, v.path, v.user_id, v.at from growth_clicks c join s on s.id = c.ref_id and not c.auto join visits v on v.vid = c.vid and v.at between c.at - interval '1 minute' and c.at + interval '7 days'),
  ppl as materialized (
    select distinct s.id, u.id uid, u.created_at, ev.k_at from s join ev on ev.ref_id = s.id and ev.k > 0 join auth.users u on lower(u.email::text) = s.email
    union select s.id, u.id, u.created_at, ev.k_at from s join ev on ev.ref_id = s.id and ev.k > 0 join jr on jr.ref_id = s.id join auth.users u on u.id = jr.user_id),
  ma as materialized (select m.*, s.label from mail_attribution() m join s on s.id = m.ref_id),
  reg as materialized (select ref_id id, user_id uid from ma where kind = 'signup' and how = 'click'),
  att as materialized (select obj_id payment_id, user_id, amount, ref_id, label from ma where kind = 'payment' and how = 'click'),
  gc as materialized (select stage, field, count(*) n from growth_contacts() group by 1, 2),
  co as materialized (select distinct ppl.id, ppl.uid from ppl join payments y on y.user_id = ppl.uid and y.created_at between ppl.k_at and ppl.k_at + interval '7 days'),
  per as (
    select s.label, s.source, s.campaign_id, min(s.sent_at) at, count(*) sent, count(*) filter (where ev.o > 0) opened, count(*) filter (where ev.k > 0) clicked,
           count(*) filter (where dl.ok) delivered, count(*) filter (where dl.bad) bounced,
           (select count(distinct r.uid) from reg r join s s2 on s2.id = r.id where s2.label = s.label) signups,
           (select count(distinct a.user_id) from att a where a.label = s.label) buyers, (select coalesce(sum(a.amount), 0) from att a where a.label = s.label) revenue,
           count(*) filter (where op.created_at between s.sent_at and s.sent_at + interval '3 days') unsub,
           count(*) filter (where ev.os > 0) opened_sure, count(*) filter (where ev.ka > 0 and coalesce(ev.k, 0) = 0) clicked_auto,
           (select coalesce(sum(m.amount), 0) from ma m where m.label = s.label and m.kind = 'payment' and m.how = 'received') revenue_maybe
      from s left join ev on ev.ref_id = s.id left join dl on dl.id = s.id left join email_optouts op on op.email = s.email and op.source = 'unsubscribe link' group by 1, 2, 3)
  select json_build_object('from', v_from, 'at', now(), 'campaign', p_campaign,
    'delivery_since', (select min(at) from email_delivery), 'journey_since', (select min(landed_at) from growth_clicks),
    'k', json_build_object('sent', (select count(*) from s), 'people', (select count(distinct email) from s),
      'delivered', (select count(*) from dl where ok), 'bounced', (select count(*) from dl where bad), 'complained', (select count(*) from dl where spam),
      'opened', (select count(*) from ev where o > 0), 'opens', (select coalesce(sum(o), 0) from ev), 'opened_sure', (select count(*) from ev where os > 0), 'clicked_auto', (select count(*) from ev where ka > 0 and k = 0), 'clicked', (select count(*) from ev where k > 0),
      'buyers_maybe', (select count(distinct user_id) from ma where kind = 'payment' and how = 'received'), 'revenue_maybe', (select coalesce(sum(amount), 0) from ma where kind = 'payment' and how = 'received'), 'clicks', (select coalesce(sum(k), 0) from ev),
      'unsub', (select count(distinct s.email) from s join email_optouts o on o.email = s.email and o.source = 'unsubscribe link' and o.created_at >= s.sent_at),
      'landed', (select count(distinct ref_id) from jr), 'course_views', (select count(distinct ref_id) from jr where path like '/course-%'),
      'pricing_views', (select count(distinct ref_id) from jr where path ~ '^/(pricing|new-year)'), 'signup_tries', (select count(distinct ref_id) from jr where path like '/login%'),
      'signups', (select count(distinct uid) from reg), 'checkouts', (select count(distinct uid) from co),
      'buyers', (select count(distinct user_id) from att), 'revenue', (select coalesce(sum(amount), 0) from att)),
    'daily', (select coalesce(json_agg(q order by d), '[]') from (select (s.sent_at at time zone 'Africa/Cairo')::date d, count(*) sent, count(*) filter (where ev.o > 0) opened, count(*) filter (where ev.k > 0) clicked from s left join ev on ev.ref_id = s.id group by 1) q),
    'items', (select coalesce(json_agg(per order by at desc), '[]') from per),
    'links', (select coalesce(json_agg(q), '[]') from (select e.link, count(*) n from email_events_x e join s on s.id = e.ref_id where e.kind = 'click' and not e.auto group by 1 order by 2 desc limit 12) q),
    'pages', (select coalesce(json_agg(q), '[]') from (select path, count(distinct vid) n from jr group by 1 order by 2 desc limit 12) q),
    'courses', (select coalesce(json_agg(q), '[]') from (select c.title, count(distinct jr.vid) n from jr join courses c on jr.path = '/course-' || c.slug || '.html' group by 1 order by 2 desc limit 8) q),
    'stages', (select coalesce(json_object_agg(stage, n), '{}') from (select stage, sum(n) n from gc group by 1) q),
    'fields', (select coalesce(json_object_agg(field, n), '{}') from (select field, sum(n) n from gc where field is not null group by 1) q)) into v;
  return v;
end $$;

-- the path of one click: which pages, in order (admin only)
create or replace function public.growth_journey(p_limit int default 50)
returns table(email text, label text, clicked_at timestamptz, path text[], signed_up boolean, paid numeric)
language sql stable security definer set search_path to 'public' as $$
  with ma as materialized (select * from mail_attribution() where how = 'click' and is_admin())
  select c.email, coalesce(ec.name, 'flow:' || c.flow, c.source), c.at,
         (select array_agg(v.path order by v.at) from (select path, at from visits where vid = c.vid and at between c.at - interval '1 minute' and c.at + interval '7 days' order by at limit 30) v),
         exists (select 1 from ma where ma.ref_id = c.ref_id and ma.kind = 'signup'), (select sum(ma.amount) from ma where ma.ref_id = c.ref_id and ma.kind = 'payment')
    from growth_clicks c left join email_campaigns ec on ec.id = c.campaign_id where is_admin() and not c.auto order by c.at desc limit least(p_limit, 200);
$$;

-- ---------- permissions ----------
do $$ declare f text; begin
  foreach f in array array['record_email_delivery(text,text,text,text,text,boolean,timestamptz)', 'growth_click(uuid,text,text)', 'mail_attribution()', 'email_click_auto(text,interval)', 'email_open_auto(text,interval)', 'growth_attribution()', 'growth_contacts()',
                           'growth_audience(text)', 'growth_can_mail(text)', 'growth_due()'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated'; execute 'grant execute on function public.' || f || ' to service_role';
  end loop;
  foreach f in array array['growth_run(boolean)', 'growth_dashboard(int,uuid)', 'growth_journey(int)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon'; execute 'grant execute on function public.' || f || ' to authenticated, service_role';
  end loop;
end $$;
revoke all on function public.growth_land(uuid, text) from public;
grant execute on function public.growth_land(uuid, text) to anon, authenticated, service_role;
