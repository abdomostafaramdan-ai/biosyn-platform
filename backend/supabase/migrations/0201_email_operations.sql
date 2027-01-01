-- Email operations and reporting: real statuses, one payment counted once, scheduling, per-person history.
-- Needs 0198-0200. Sends nothing by itself.

-- ---------- queue: a row is only retried when ITS OWN claim is old ----------
-- before: any row older than 15 minutes that was being sent was handed to a second worker (Resend's idempotency key hid it, but attempts were burnt)
alter table public.email_outbox add column if not exists claimed_at timestamptz;

CREATE OR REPLACE FUNCTION public.claim_emails(p_n integer DEFAULT 20)
 RETURNS SETOF email_outbox
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  update email_outbox set status = 'pending'
   where status = 'sending' and coalesce(claimed_at, send_after, created_at) < now() - interval '15 minutes' and sent_at is null;
  return query
    update email_outbox e set status = 'sending', attempts = e.attempts + 1, claimed_at = now()
     where e.id in (select id from email_outbox
                     where status = 'pending' and attempts < 5 and (send_after is null or send_after <= now())
                     order by coalesce(send_after, created_at) limit p_n for update skip locked)
    returning e.*;
end $function$;


-- ---------- campaign results ----------
drop function if exists public.campaign_analytics();
create function public.campaign_analytics()
returns table(id uuid, name text, status text, audience text, total integer, sent bigint, pending bigint, failed bigint, delivered bigint, bounced bigint, complained bigint,
              opened bigint, opened_sure bigint, clicked bigint, clicked_auto bigint, new_accounts bigint, purchases bigint, revenue numeric,
              new_accounts_maybe bigint, purchases_maybe bigint, revenue_maybe numeric, unsubscribed bigint, started_at timestamptz, last_sent timestamptz)
language sql stable security definer set search_path to 'public' as $$
  with ok as (select is_admin() a),
  r as materialized (
    select r.id, r.campaign_id, lower(r.email) em, r.status rs, o.id oid, o.status os, o.sent_at, o.provider_id is not null tracked
      from campaign_recipients r left join email_outbox o on o.dedupe_key = 'campaign:' || r.id where (select a from ok)),
  ev as materialized (
    select ref_id, bool_or(kind = 'open') o, bool_or(kind = 'open' and not auto) os, bool_or(kind = 'click' and not auto) k, bool_or(kind = 'click' and auto) ka
      from email_events_x where source = 'campaign' and (select a from ok) group by ref_id),
  dl as materialized (select outbox_id, bool_or(kind = 'delivered') ok, bool_or(kind in ('bounced', 'suppressed', 'failed')) bad, bool_or(kind = 'complained') spam from email_delivery where outbox_id is not null and (select a from ok) group by 1),
  ma as materialized (select * from mail_attribution() where source = 'campaign' and (select a from ok)),
  mx as (select campaign_id, count(*) filter (where kind = 'signup' and how = 'click') s, count(*) filter (where kind = 'payment' and how = 'click') p, sum(amount) filter (where kind = 'payment' and how = 'click') v,
                count(*) filter (where kind = 'signup' and how = 'received') s2, count(*) filter (where kind = 'payment' and how = 'received') p2, sum(amount) filter (where kind = 'payment' and how = 'received') v2 from ma group by 1),
  un as (                                                          -- an unsubscribe belongs to the last email before it, not to every campaign ever sent
    select campaign_id, count(*) n from (select distinct on (o.email) r.campaign_id from email_optouts o join r on r.em = o.email and r.os = 'sent' and r.sent_at <= o.created_at
       where o.source = 'unsubscribe link' and r.sent_at > o.created_at - interval '30 days' order by o.email, r.sent_at desc) z group by 1),
  g as (
    select r.campaign_id cid, count(*) filter (where r.os = 'sent') sent, count(*) filter (where r.rs = 'queued' or r.os in ('pending', 'sending')) pending,
           count(*) filter (where r.os = 'failed' or (r.rs = 'sent' and r.os is null)) failed,
           case when bool_or(r.tracked) then count(*) filter (where dl.ok) end delivered, case when bool_or(r.tracked) then count(*) filter (where dl.bad) end bounced,
           case when bool_or(r.tracked) then count(*) filter (where dl.spam) end complained,
           count(*) filter (where r.os = 'sent' and ev.o) opened, count(*) filter (where r.os = 'sent' and ev.os) opened_sure,
           count(*) filter (where r.os = 'sent' and ev.k) clicked, count(*) filter (where r.os = 'sent' and ev.ka and not ev.k) clicked_auto, max(r.sent_at) last_sent
      from r left join ev on ev.ref_id = r.id left join dl on dl.outbox_id = r.oid group by 1)
  select c.id, c.name, c.status, c.audience, c.total, coalesce(g.sent, 0), coalesce(g.pending, 0), coalesce(g.failed, 0), g.delivered, g.bounced, g.complained,
         coalesce(g.opened, 0), coalesce(g.opened_sure, 0), coalesce(g.clicked, 0), coalesce(g.clicked_auto, 0), coalesce(mx.s, 0), coalesce(mx.p, 0), coalesce(mx.v, 0),
         coalesce(mx.s2, 0), coalesce(mx.p2, 0), coalesce(mx.v2, 0), coalesce(un.n, 0), c.started_at, g.last_sent
    from email_campaigns c left join g on g.cid = c.id left join mx on mx.campaign_id = c.id left join un on un.campaign_id = c.id
   where (select a from ok) order by c.created_at desc;
$$;

-- who exactly: one row per recipient of one campaign, with the time of every step. p_filter: all | sent | pending | failed | bounced | opened | clicked | bought | quiet
create or replace function public.campaign_people(p_campaign uuid, p_filter text default 'all', p_search text default null, p_limit int default 50, p_offset int default 0)
returns json language plpgsql stable security definer set search_path to 'public' as $$
declare v json;
begin
  if not is_admin() then raise exception 'not allowed'; end if;
  with a as materialized (
    select r.id, lower(r.email) email, r.name, coalesce(case when r.status = 'skipped' then 'skipped' when d.spam is not null then 'complained' when d.bad is not null then 'bounced' when d.ok is not null then 'delivered' end, o.status, r.status) status,
           o.created_at queued_at, o.sent_at, d.ok delivered_at, d.bad bounced_at, d.detail, o.last_error, e.o_at opened_at, coalesce(e.o_n, 0) opens, coalesce(e.o_auto, false) open_auto,
           e.k_at clicked_at, coalesce(e.k_n, 0) clicks, e.links, coalesce(e.k_auto, false) scanner, m.signup_at, m.paid
      from campaign_recipients r left join email_outbox o on o.dedupe_key = 'campaign:' || r.id
      left join lateral (select min(at) filter (where kind = 'delivered') ok, min(at) filter (where kind in ('bounced', 'suppressed', 'failed')) bad, min(at) filter (where kind = 'complained') spam,
                                max(detail) filter (where kind in ('bounced', 'suppressed', 'failed')) detail from email_delivery where outbox_id = o.id) d on true
      left join (select ref_id, min(at) filter (where kind = 'open') o_at, count(*) filter (where kind = 'open') o_n, bool_and(auto) filter (where kind = 'open') o_auto, min(at) filter (where kind = 'click' and not auto) k_at,
                        count(*) filter (where kind = 'click' and not auto) k_n, array_agg(distinct link) filter (where kind = 'click' and not auto) links, bool_or(auto) filter (where kind = 'click') k_auto from email_events_x where campaign_id = p_campaign group by 1) e on e.ref_id = r.id
      left join (select ref_id, min(at) filter (where kind = 'signup') signup_at, sum(amount) filter (where kind = 'payment') paid from mail_attribution() where how = 'click' and campaign_id = p_campaign group by 1) m on m.ref_id = r.id
     where r.campaign_id = p_campaign),
  f as (select * from a where (nullif(btrim(p_search), '') is null or email like '%' || lower(btrim(p_search)) || '%' or name ilike '%' || btrim(p_search) || '%')
     and case p_filter when 'sent' then sent_at is not null when 'pending' then status in ('queued', 'pending', 'sending') when 'failed' then status = 'failed' when 'bounced' then status in ('bounced', 'complained')
              when 'opened' then opens > 0 when 'clicked' then clicks > 0 when 'bought' then paid > 0 when 'quiet' then sent_at is not null and opens = 0 and clicks = 0 else true end)
  select json_build_object('total', (select count(*) from f), 'rows', (select coalesce(json_agg(z), '[]') from (select * from f order by paid desc nulls last, clicked_at desc nulls last, opened_at desc nulls last, sent_at desc nulls last, email
     limit least(greatest(p_limit, 1), 10000) offset greatest(p_offset, 0)) z)) into v;
  return v;
end $$;

-- one person: every email and what followed it, in order of time
create or replace function public.email_person(p_email text)
returns json language plpgsql stable security definer set search_path to 'public' as $$
declare v_e text := lower(btrim(p_email)); v_u uuid; v_other text; v json;
begin
  if not is_admin() then raise exception 'not allowed'; end if;
  select id into v_u from auth.users where lower(btrim(email::text)) = v_e;
  if v_u is null then                                              -- clicked our email, then registered in the same browser with another address
    select u.id, u.email into v_u, v_other from growth_clicks g join visits w on w.vid = g.vid and w.user_id is not null join auth.users u on u.id = w.user_id where g.email = v_e and not g.auto order by w.at desc limit 1;
  end if;
  with ref as materialized (
    select 'campaign' s, r.id, c.name label, 'campaign:' || r.id k from campaign_recipients r join email_campaigns c on c.id = r.campaign_id where lower(r.email) = v_e
    union all select 'flow', g.id, 'flow:' || g.flow, 'growth:' || g.id from growth_sends g where g.email = v_e
    union all select 'reactivation', l.id, 'reactivation', x from legacy_users l, unnest(array['reactivation:' || l.id, 'reactivation-blast-1:' || l.id]) x where lower(btrim(l.email)) = v_e),
  vids as (select distinct vid from visits where user_id = v_u union select vid from growth_clicks where email = v_e and vid is not null and not auto),
  t as (
    select o.sent_at at, 'sent' kind, coalesce((select label from ref where k = o.dedupe_key), 'account') label, o.subject detail, false auto from email_outbox o where lower(o.to_email) = v_e and o.sent_at is not null
    union all select o.created_at, o.status, coalesce((select label from ref where k = o.dedupe_key), 'account'), coalesce(o.last_error, o.subject), false from email_outbox o where lower(o.to_email) = v_e and o.sent_at is null
    union all select d.at, d.kind, coalesce((select label from ref where k = o.dedupe_key), 'account'), d.detail, false from email_delivery d left join email_outbox o on o.id = d.outbox_id where d.email = v_e
    union all select e.at, e.kind, (select label from ref where id = e.ref_id limit 1), e.link, e.auto from email_events_x e where e.ref_id in (select id from ref)
    union all select w.at, 'visit', visit_src(w.source, w.ref_host), w.path, false from (select * from visits where vid in (select vid from vids) order by at desc limit 200) w
    union all select u.created_at, 'signup', null, null, false from auth.users u where u.id = v_u
    union all select coalesce(y.paid_at, y.created_at), 'payment_' || y.status::text, pl.name, y.amount_egp::text, false from payments y left join plans pl on pl.id = y.plan_id where y.user_id = v_u
    union all select o.created_at, 'unsubscribed', null, o.source, false from email_optouts o where o.email = v_e)
  select json_build_object('email', v_e, 'user', v_u is not null, 'other_email', v_other, 'optout', exists (select 1 from email_optouts where email = v_e),
    'name', coalesce((select full_name from profiles where id = v_u), (select full_name from legacy_users where lower(btrim(email)) = v_e limit 1)),
    'events', (select coalesce(json_agg(z), '[]') from (select * from t order by at desc limit 400) z)) into v;
  return v;
end $$;

-- before sending: how many in this audience already got a marketing email very recently
create or replace function public.campaign_audience_info(p_audience text)
returns json language sql stable security definer set search_path to 'public' as $$
  with a as materialized (select lower(x.email) email from campaign_audience(p_audience) x where is_admin()),
  m as (select lower(to_email) email, count(*) n, max(created_at) last from email_outbox where created_at > now() - interval '7 days' and dedupe_key ~ '^(campaign:|growth:|reactivation|nurture:|abandon:|nyrem)' and is_admin() group by 1)
  select case when is_admin() then json_build_object('total', count(*), 'recent_72h', count(*) filter (where m.last > now() - interval '72 hours'), 'two_in_week', count(*) filter (where m.n >= 2)) end from a left join m using (email);
$$;

-- ---------- scheduling ----------
alter table public.email_campaigns add column if not exists scheduled_at timestamptz;
alter table public.email_campaigns drop constraint if exists email_campaigns_status_check;
alter table public.email_campaigns add constraint email_campaigns_status_check check (status in ('draft', 'scheduled', 'sending', 'paused', 'done'));
create or replace function public.campaign_schedule(p_id uuid, p_at timestamptz)   -- p_at null = back to draft
returns json language plpgsql security definer set search_path to 'public' as $$
declare c email_campaigns;
begin
  if not is_admin() then raise exception 'not allowed'; end if;
  select * into c from email_campaigns where id = p_id for update;
  if c.id is null or c.status not in ('draft', 'scheduled') then raise exception 'only a draft can be scheduled'; end if;
  if p_at is null then update email_campaigns set status = 'draft', scheduled_at = null where id = p_id; return json_build_object('status', 'draft'); end if;
  if p_at < now() + interval '4 minutes' or p_at > now() + interval '90 days' then raise exception 'bad schedule time'; end if;
  update email_campaigns set status = 'scheduled', scheduled_at = p_at where id = p_id;
  return json_build_object('status', 'scheduled', 'at', p_at);
end $$;
-- cron, every 5 minutes: starts what is due. Recipients are chosen at that moment, so anyone who left or was added meanwhile is handled.
create or replace function public.campaign_tick()
returns json language plpgsql security definer set search_path to 'public' as $$
declare c record; n int; k int := 0; b json;
begin
  if (session_user = 'authenticator' or coalesce(auth.role(), '') in ('anon', 'authenticated')) then raise exception 'not allowed'; end if;
  if not pg_try_advisory_xact_lock(hashtext('campaign_tick')) then return json_build_object('skipped', 'already running'); end if;
  for c in select * from email_campaigns where status = 'scheduled' and scheduled_at <= now() for update skip locked loop
    insert into campaign_recipients (campaign_id, email, name, user_id) select c.id, a.email, a.name, a.user_id from campaign_audience(c.audience) a on conflict do nothing;
    select count(*) into n from campaign_recipients where campaign_id = c.id;
    update email_campaigns set status = case when n = 0 then 'draft' else 'sending' end, total = n, started_at = case when n > 0 then now() end, scheduled_at = case when n > 0 then scheduled_at end where id = c.id;
    if n > 0 then k := k + 1; end if;
  end loop;
  if k > 0 then b := campaign_send_batch(); end if;
  return json_build_object('started', k, 'batch', b);
end $$;


-- ---------- at most N marketing emails per person in 7 days, for EVERY campaign (owner's decision, 1 Jan 2027; N = site_content email_growth.cap_7d, 2) ----------
create or replace function public.mail_over_cap(p_email text)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select (select count(*) from email_outbox x where lower(x.to_email) = lower(btrim(p_email)) and x.status <> 'failed' and x.dedupe_key ~ '^(campaign:|growth:|reactivation[:-]|nurture:|abandon:|nyrem)' and x.dedupe_key !~ '^reactivation-test'
            and coalesce(x.sent_at, x.created_at) > now() - interval '7 days') >= coalesce((select (data->>'cap_7d')::int from site_content where key = 'email_growth'), 2);
$$;
revoke all on function public.mail_over_cap(text) from public, anon, authenticated; grant execute on function public.mail_over_cap(text) to service_role;

-- ---------- campaign batch (body = live version + the change of 0198 + the «really queued?» check) ----------
CREATE OR REPLACE FUNCTION public.campaign_send_batch(p_max integer DEFAULT NULL::integer)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  cfg jsonb := coalesce((select data from site_content where key = 'reactivation'), '{}');
  v_all int; v_n int; v_sent int := 0; c email_campaigns; r campaign_recipients; m record;
begin
  if (session_user = 'authenticator' or coalesce(auth.role(), '') in ('anon', 'authenticated')) and not is_admin() then raise exception 'not allowed'; end if;
  select count(*) into v_all from email_outbox where created_at > now() - interval '24 hours';
  v_n := least(coalesce(p_max, 1000), coalesce((cfg->>'total_daily_cap')::int, 95) - v_all);
  for c in select * from email_campaigns where status = 'sending' order by started_at loop
    exit when v_n <= 0;
    for r in select * from campaign_recipients where campaign_id = c.id and status = 'queued' order by email limit v_n for update skip locked loop
      if exists (select 1 from email_optouts o where o.email = lower(r.email)) then update campaign_recipients set status = 'skipped' where id = r.id; continue; end if;
      if mail_over_cap(r.email) then update campaign_recipients set status = 'skipped' where id = r.id; continue; end if;
      if c.template like 'growth:%' and not growth_can_mail(r.email) then update campaign_recipients set status = 'skipped' where id = r.id; continue; end if;
      if (c.template = 'offer6' or c.template like 'growth:%') and exists (select 1 from subscriptions s join auth.users u on u.id = s.user_id where lower(u.email::text) = lower(r.email) and s.ends_at > now()) then update campaign_recipients set status = 'skipped' where id = r.id; continue; end if;
      select * into m from campaign_mail(c, r.name, r.token);
      perform enqueue_email('campaign:' || r.id, r.email, m.subject, m.html);
      -- enqueue_email silently refuses an invalid address or a switched-off type: that is not «sent»
      if not exists (select 1 from email_outbox where dedupe_key = 'campaign:' || r.id) then update campaign_recipients set status = 'skipped' where id = r.id; continue; end if;
      update campaign_recipients set status = 'sent', sent_at = now() where id = r.id;
      v_sent := v_sent + 1; v_n := v_n - 1;
    end loop;
    update email_campaigns set sent = (select count(*) from campaign_recipients where campaign_id = c.id and status = 'sent'),
      status = case when exists (select 1 from campaign_recipients where campaign_id = c.id and status = 'queued') then status else 'done' end,
      finished_at = case when exists (select 1 from campaign_recipients where campaign_id = c.id and status = 'queued') then null else now() end
     where id = c.id;
  end loop;
  return json_build_object('sent', v_sent, 'emails_24h', v_all + v_sent,
    'queued', (select count(*) from campaign_recipients cr join email_campaigns ec on ec.id = cr.campaign_id where ec.status = 'sending' and cr.status = 'queued'));
end $function$
;

-- ---------- reactivation: same rules as every other marketing email ----------
CREATE OR REPLACE FUNCTION public.reactivation_send_batch(p_max integer DEFAULT NULL::integer)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  cfg jsonb := coalesce((select data from site_content where key = 'reactivation'), '{}');
  v_day date := (now() at time zone 'Africa/Cairo')::date;
  v_limit int := reactivation_day_limit(cfg);
  v_today int; v_all int; v_n int; v_sent int := 0; v_bad int := 0; v_wait int := 0; v_linked int; r legacy_users; m record; v_var text;
begin
  if (session_user = 'authenticator' or coalesce(auth.role(), '') in ('anon', 'authenticated')) and not is_admin() then raise exception 'not allowed'; end if;
  v_linked := legacy_link_existing();
  if not coalesce((cfg->>'enabled')::boolean, false) then
    return json_build_object('skipped', 'disabled', 'linked', v_linked, 'queued', (select count(*) from legacy_users where status = 'queued'));
  end if;
  select count(*) into v_today from legacy_users where sent_at is not null and (sent_at at time zone 'Africa/Cairo')::date = v_day;
  select count(*) into v_all from email_outbox where created_at > now() - interval '24 hours';
  v_n := least(coalesce(p_max, 5000), v_limit - v_today, coalesce((cfg->>'total_daily_cap')::int, 95) - v_all);
  if v_n > 0 then
    for r in select * from legacy_users where status = 'queued'
              order by priority desc, coalesce(last_active_at, legacy_created_at) desc nulls last, created_at limit v_n for update skip locked loop
      if r.email !~* '^[a-z0-9._%+''-]+@[a-z0-9.-]+\.[a-z]{2,}$' then
        update legacy_users set status = 'skipped', note = 'invalid email' where id = r.id; v_bad := v_bad + 1; continue;
      end if;
      -- left the list through any link, or is on the team's exclusion list: never mail; mailed very recently: wait for a later batch
      if exists (select 1 from email_optouts o where o.email = lower(btrim(r.email))) then update legacy_users set status = 'unsubscribed', note = coalesce(note, 'opted out') where id = r.id; continue; end if;
      if is_excluded_email(r.email) then update legacy_users set status = 'skipped', note = 'excluded' where id = r.id; continue; end if;
      if not growth_can_mail(r.email) then v_wait := v_wait + 1; continue; end if;
      v_var := case when abs(hashtext(lower(r.email))) % 2 = 0 then 'A' else 'B' end;
      select * into m from reactivation_mail(r, v_var);
      perform enqueue_email('reactivation:' || r.id, btrim(r.email), m.subject, m.html);
      update legacy_users set status = 'sent', sent_at = now(), variant = v_var where id = r.id;
      v_sent := v_sent + 1;
    end loop;
  end if;
  return json_build_object('sent', v_sent, 'invalid', v_bad, 'waiting', v_wait, 'linked', v_linked, 'today', v_today + v_sent, 'day_limit', v_limit,
    'emails_24h', v_all + v_sent, 'queued', (select count(*) from legacy_users where status = 'queued'),
    'activated', (select count(*) from legacy_users where status = 'activated'),
    'days_left', ceil((select count(*) from legacy_users where status = 'queued')::numeric / greatest(v_limit, 1)));
end $function$
;

-- activated = confirmed account (the trigger already asked for it), dated by the account and not by the day we noticed
CREATE OR REPLACE FUNCTION public.legacy_link_existing()
 RETURNS integer
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with m as (
    update legacy_users l set status = 'activated', user_id = u.id, activated_at = coalesce(l.activated_at, greatest(u.email_confirmed_at, u.created_at)),
           founding = now() <= coalesce(l.sent_at, now()) + make_interval(days => coalesce((select (data->>'founder_days')::int from site_content where key = 'reactivation'), 14))
      from auth.users u
     where lower(btrim(u.email)) = lower(btrim(l.email)) and u.email_confirmed_at is not null and l.status in ('queued', 'sent', 'failed', 'unsubscribed') returning 1)
  select count(*)::int from m;
$function$
;


create or replace function public.reactivation_analytics()
returns json language sql stable security definer set search_path to 'public' as $$
  with ok as (select is_admin() a),
  snd as materialized (                                            -- first real send of each of the two rounds, from the mail log
    select l.id, min(o.sent_at) first_at, max(o.sent_at) last_at, count(*) n, bool_or(o.provider_id is not null) tracked, count(d.ok) ok_n, count(d.bad) bad_n
      from legacy_users l join email_outbox o on o.dedupe_key in ('reactivation:' || l.id, 'reactivation-blast-1:' || l.id) and o.status = 'sent'
      left join lateral (select max(1) filter (where kind = 'delivered') ok, max(1) filter (where kind in ('bounced', 'suppressed', 'failed')) bad from email_delivery where outbox_id = o.id) d on true
     where (select a from ok) group by 1),
  fl as materialized (select count(*) n from email_outbox where status = 'failed' and dedupe_key like 'reactivation%' and dedupe_key not like 'reactivation-test%' and (select a from ok)),
  ev as materialized (select ref_id, bool_or(kind = 'open') o, bool_or(kind = 'open' and not auto) os, bool_or(kind = 'click' and not auto and link = 'cta') k, bool_or(kind = 'click' and not auto and link = 'teach') t,
                             bool_or(kind = 'click' and auto) ka, bool_or(kind = 'click' and not auto) any_k from email_events_x where source = 'reactivation' and (select a from ok) group by 1),
  lu as materialized (
    select l.*, s.first_at, s.n sends, coalesce(ev.o, false) o, coalesce(ev.os, false) os, coalesce(ev.k, false) k, coalesce(ev.t, false) tk, coalesce(ev.ka and not ev.any_k, false) ka,
           l.status = 'activated' act, l.status = 'activated' and u.created_at > s.first_at after
      from legacy_users l left join snd s on s.id = l.id left join ev on ev.ref_id = l.id left join auth.users u on u.id = l.user_id where (select a from ok)),
  ma as materialized (select * from mail_attribution() where (select a from ok)),
  pay as materialized (select lu.id, lu.after, sum(p.amount_egp) v from lu join payments p on p.user_id = lu.user_id and p.status::text = 'paid' and p.amount_egp > 0 and p.created_at >= coalesce(lu.first_at, lu.activated_at) group by 1, 2),
  ds as materialized (select (x.sent_at at time zone 'Africa/Cairo')::date d, count(*) n from email_outbox x where x.status = 'sent' and x.sent_at > now() - interval '15 days' and x.dedupe_key like 'reactivation%' and x.dedupe_key not like 'reactivation-test%' and (select a from ok) group by 1),
  days as (select generate_series((now() at time zone 'Africa/Cairo')::date - 13, (now() at time zone 'Africa/Cairo')::date, interval '1 day')::date d)
  select case when not (select a from ok) then null else json_build_object(
    'total', (select count(*) from lu), 'queued', (select count(*) from lu where status = 'queued'),
    'sent', (select count(*) from lu where first_at is not null), 'emails', (select coalesce(sum(n), 0) from snd), 'twice', (select count(*) from snd where n > 1),
    'delivered', (select case when bool_or(tracked) then sum(ok_n) end from snd), 'bounced', (select case when bool_or(tracked) then sum(bad_n) end from snd), 'failed', (select n from fl),
    'opened', (select count(*) from lu where first_at is not null and o), 'opened_sure', (select count(*) from lu where first_at is not null and os),
    'clicked', (select count(*) from lu where k), 'teach_clicks', (select count(*) from lu where tk), 'clicked_auto', (select count(*) from lu where ka),
    'activated', (select count(*) from lu where act), 'activated_after_email', (select count(*) from lu where after), 'activated_without_email', (select count(*) from lu where act and not coalesce(after, false)),
    'activated_by_click', (select count(distinct m.user_id) from ma m join lu on lu.user_id = m.user_id where m.kind = 'signup' and m.how = 'click'),
    'paid', (select count(*) from pay where after), 'revenue', (select coalesce(sum(v), 0) from pay where after), 'paid_without_email', (select count(*) from pay where not coalesce(after, false)),
    'paid_by_click', (select count(distinct m.user_id) from ma m join lu on lu.user_id = m.user_id where m.kind = 'payment' and m.how = 'click'),
    'revenue_by_click', (select coalesce(sum(m.amount), 0) from ma m join lu on lu.user_id = m.user_id where m.kind = 'payment' and m.how = 'click'),
    'unsubscribed', (select count(*) from lu where status = 'unsubscribed' or exists (select 1 from email_optouts x where x.email = lower(btrim(lu.email)) and x.source = 'unsubscribe link')),
    'variants', (select json_agg(json_build_object('v', v, 'sent', s, 'opened', o, 'clicked', c, 'activated', a) order by v)
                   from (select variant v, count(*) filter (where first_at is not null) s, count(*) filter (where first_at is not null and lu.o) o, count(*) filter (where lu.k) c, count(*) filter (where after) a from lu where variant is not null group by 1) x),
    'daily', (select json_agg(json_build_object('d', d,
                 'sent', coalesce((select n from ds where ds.d = days.d), 0),
                 'opened', (select count(distinct e.ref_id) from email_events e where e.source = 'reactivation' and e.kind = 'open' and (e.at at time zone 'Africa/Cairo')::date = d),
                 'activated', (select count(*) from lu where act and (activated_at at time zone 'Africa/Cairo')::date = d)) order by d) from days)) end;
$$;

-- ---------- permissions ----------
do $$ declare f text; begin
  foreach f in array array['campaign_analytics()', 'campaign_people(uuid,text,text,int,int)', 'email_person(text)', 'campaign_audience_info(text)', 'campaign_schedule(uuid,timestamptz)', 'reactivation_analytics()'] loop
    execute 'revoke all on function public.' || f || ' from public, anon'; execute 'grant execute on function public.' || f || ' to authenticated, service_role';
  end loop;
  revoke all on function public.campaign_tick() from public, anon, authenticated; grant execute on function public.campaign_tick() to service_role;
  revoke all on function public.claim_emails(int) from public, anon, authenticated; grant execute on function public.claim_emails(int) to service_role;
end $$;

-- these reports read many small tables once: compiling them (JIT) takes longer than running them
do $$ declare f text; begin
  foreach f in array array['growth_dashboard(int,uuid)', 'campaign_analytics()', 'reactivation_analytics()', 'admin_traffic(timestamptz,timestamptz)', 'admin_insights(timestamptz,timestamptz)'] loop
    execute 'alter function public.' || f || ' set jit to off'; end loop;
end $$;
