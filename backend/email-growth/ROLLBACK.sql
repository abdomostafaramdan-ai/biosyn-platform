-- Puts back the exact function bodies that were live on 1 Jan 2027, before 0198-0201. New tables and columns may stay: nothing old reads them.
set check_function_bodies = off;
drop function if exists public.campaign_analytics();
CREATE OR REPLACE FUNCTION public.campaign_analytics()
 RETURNS TABLE(id uuid, name text, status text, audience text, total integer, sent bigint, opened bigint, clicked bigint, new_accounts bigint, purchases bigint, revenue numeric, unsubscribed bigint, started_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with ev as materialized (
    select ref_id, bool_or(kind = 'open') o, bool_or(kind = 'click') k from email_events where source = 'campaign' and (select is_admin()) group by ref_id),
  us as materialized (select u.id uid, lower(u.email) em, u.created_at from auth.users u where u.email is not null and (select is_admin())),
  buy as materialized (
    select r.id rid, sum(p.amount_egp) amt
      from payments p join us on us.uid = p.user_id
      join campaign_recipients r on lower(r.email) = us.em and r.status = 'sent' and p.created_at >= r.sent_at
     where p.status::text = 'paid' group by r.id)
  select c.id, c.name, c.status, c.audience, c.total,
         count(r.id) filter (where r.status = 'sent'),
         count(r.id) filter (where r.status = 'sent' and ev.o),
         count(r.id) filter (where r.status = 'sent' and ev.k),
         count(r.id) filter (where r.status = 'sent' and us.created_at >= r.sent_at),
         count(buy.rid), coalesce(sum(buy.amt), 0),
         count(r.id) filter (where o.created_at >= coalesce(r.sent_at, c.started_at)),
         c.started_at
    from email_campaigns c
    left join campaign_recipients r on r.campaign_id = c.id
    left join ev on ev.ref_id = r.id
    left join us on us.em = lower(r.email)
    left join buy on buy.rid = r.id
    left join email_optouts o on o.email = lower(r.email)
   where (select is_admin())
   group by c.id
   order by c.created_at desc;
$function$
;
revoke all on function public.campaign_analytics() from public, anon; grant execute on function public.campaign_analytics() to authenticated, service_role;
CREATE OR REPLACE FUNCTION public.track_visit(p jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_vid text := left(coalesce(p->>'vid', ''), 40);
  v_sid text := left(coalesce(p->>'sid', ''), 40);
  v_path text := left(coalesce(p->>'path', '/'), 200);
  v_cc text := upper(coalesce(p->>'cc', ''));
  v_dev text := p->>'dev';
  v_cmp text := nullif(btrim(left(regexp_replace(coalesce(p->>'cmp', ''), '[\x00-\x1f<>]', '', 'g'), 80)), '');
  v_cnt text := nullif(btrim(left(regexp_replace(coalesce(p->>'cnt', ''), '[\x00-\x1f<>]', '', 'g'), 120)), '');
  v_med text := nullif(lower(btrim(left(regexp_replace(coalesce(p->>'med', ''), '[\x00-\x1f<>]', '', 'g'), 40))), '');
begin
  if v_vid !~ '^[A-Za-z0-9-]{8,40}$' or v_sid !~ '^[A-Za-z0-9-]{8,40}$' then return; end if;
  if v_path !~ '^/' then v_path := '/' || v_path; end if;
  if v_cc !~ '^[A-Z]{2}$' then v_cc := null; end if;
  if v_dev not in ('mobile', 'tablet', 'desktop') then v_dev := null; end if;
  if auth.uid() is not null and is_staff() then return; end if;
  if (select count(*) from visits where vid = v_vid and at > now() - interval '1 minute') >= 30 then return; end if;
  insert into visits (vid, sid, user_id, path, ref_host, source, country, device, browser, os, lang, is_new, utm_campaign, utm_content, utm_medium, fbclid)
  values (v_vid, v_sid, auth.uid(), v_path, nullif(left(p->>'ref', 100), ''), coalesce(nullif(left(lower(p->>'src'), 40), ''), 'direct'),
          v_cc, v_dev, left(p->>'br', 20), left(p->>'os', 20), left(p->>'lang', 10), coalesce((p->>'new')::boolean, false),
          v_cmp, v_cnt, v_med, coalesce(p->>'fb', '0') in ('1', 'true'));
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_traffic(p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  tz text := 'Africa/Cairo';
  t_now timestamp := now() at time zone tz;
  d0 timestamptz := date_trunc('day', t_now) at time zone tz;
  m0 timestamptz := date_trunc('month', t_now) at time zone tz;
  y0 timestamptz := date_trunc('year', t_now) at time zone tz;
  f timestamptz := coalesce(p_from, now() - interval '30 days');
  t timestamptz := coalesce(p_to, now());
  daily boolean;
begin
  if not is_staff() then raise exception 'not allowed'; end if;
  daily := t - f <= interval '93 days';
  return json_build_object(
    'kpi', json_build_object(
      'online',      (select count(distinct vid) from visits where at > now() - interval '5 minutes'),
      'today_v',     (select count(distinct vid) from visits where at >= d0),
      'today_pv',    (select count(*) from visits where at >= d0),
      'month_v',     (select count(distinct vid) from visits where at >= m0),
      'month_pv',    (select count(*) from visits where at >= m0),
      'year_v',      (select count(distinct vid) from visits where at >= y0),
      'year_pv',     (select count(*) from visits where at >= y0),
      'all_v',       (select count(distinct vid) from visits),
      'yesterday_v', (select count(distinct vid) from visits where at >= d0 - interval '1 day' and at < d0),
      'signups_today', (select count(*) from auth.users where created_at >= d0),
      'signups_month', (select count(*) from auth.users where created_at >= m0),
      'signups_year',  (select count(*) from auth.users where created_at >= y0)),
    'range', json_build_object(
      'visitors',  (select count(distinct vid) from visits where at >= f and at < t),
      'sessions',  (select count(distinct sid) from visits where at >= f and at < t),
      'pageviews', (select count(*) from visits where at >= f and at < t),
      'new_v',     (select count(distinct vid) from visits where at >= f and at < t and is_new),
      'signed_in', (select count(distinct user_id) from visits where at >= f and at < t and user_id is not null),
      'signups',   (select count(*) from auth.users where created_at >= f and created_at < t),
      'signups_by', (select coalesce(json_object_agg(k, n), '{}') from (select coalesce(raw_app_meta_data->>'provider', 'email') k, count(*) n from auth.users where created_at >= f and created_at < t group by 1) s),
      'paid',      (select count(*) from payments where status = 'paid' and paid_at >= f and paid_at < t)),
    'series', (select coalesce(json_agg(json_build_object('d', b, 'v', v, 'pv', pv) order by b), '[]') from (
        select to_char(date_trunc(case when daily then 'day' else 'month' end, at at time zone tz), case when daily then 'YYYY-MM-DD' else 'YYYY-MM' end) b,
               count(distinct vid) v, count(*) pv
          from visits where at >= f and at < t group by 1) s),
    'countries', (select coalesce(json_agg(json_build_object('k', k, 'v', v, 'pv', pv) order by v desc), '[]') from (
        select coalesce(country, '??') k, count(distinct vid) v, count(*) pv from visits where at >= f and at < t group by 1 order by 2 desc limit 30) s),
    'sources', (select coalesce(json_agg(json_build_object('k', k, 'v', v) order by v desc), '[]') from (
        select source k, count(distinct sid) v from visits where at >= f and at < t group by 1 order by 2 desc limit 15) s),
    'pages', (select coalesce(json_agg(json_build_object('k', k, 'v', v, 'pv', pv) order by pv desc), '[]') from (
        select path k, count(distinct vid) v, count(*) pv from visits where at >= f and at < t group by 1 order by 3 desc limit 20) s),
    'devices', (select coalesce(json_agg(json_build_object('k', k, 'v', v) order by v desc), '[]') from (
        select coalesce(device, 'unknown') k, count(distinct vid) v from visits where at >= f and at < t group by 1) s),
    'browsers', (select coalesce(json_agg(json_build_object('k', k, 'v', v) order by v desc), '[]') from (
        select coalesce(browser, 'Other') k, count(distinct vid) v from visits where at >= f and at < t group by 1 order by 2 desc limit 8) s),
    'hours', (select coalesce(json_agg(json_build_object('h', h, 'pv', pv) order by h), '[]') from (
        select extract(hour from at at time zone tz)::int h, count(*) pv from visits where at >= f and at < t group by 1) s),
    'daily', daily,
    'from', f, 'to', t);
end $function$
;

CREATE OR REPLACE FUNCTION public.admin_insights(p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  t1 timestamptz := coalesce(p_to, now());
  t0 timestamptz := coalesce(p_from, now() - interval '30 days');
  len interval := t1 - t0;
  q0 timestamptz := t0 - len;
  daily boolean := (t1 - t0) <= interval '120 days';
  r jsonb;
begin
  if not public.is_staff() then raise exception 'not allowed'; end if;
  with
  staff as (select id from profiles where role in ('admin','support')),
  pay as (select * from payments where status = 'paid' and user_id not in (select id from staff) and coalesce(paid_at, created_at) >= q0 and coalesce(paid_at, created_at) < t1),
  vis as (select * from visits where at >= q0 and at < t1),
  usr as (select id, created_at from profiles where id not in (select id from staff) and created_at >= q0 and created_at < t1),
  prog as (select * from lecture_progress where user_id not in (select id from staff) and updated_at >= q0 and updated_at < t1),
  buckets as (
    select generate_series(date_trunc(case when daily then 'day' else 'month' end, t0 at time zone 'Africa/Cairo'),
                           t1 at time zone 'Africa/Cairo', case when daily then interval '1 day' else interval '1 month' end) b),
  bk as (select case when daily then 'day' else 'month' end u)
  select jsonb_build_object(
    'range', jsonb_build_object('from', t0, 'to', t1, 'daily', daily),
    'kpi', jsonb_build_object(
      'revenue',      jsonb_build_array((select coalesce(sum(amount_egp),0) from pay where coalesce(paid_at,created_at) >= t0), (select coalesce(sum(amount_egp),0) from pay where coalesce(paid_at,created_at) < t0)),
      'fees',         (select coalesce(sum(fee_egp),0) from pay where coalesce(paid_at,created_at) >= t0),
      'discounts',    (select coalesce(sum(discount_egp),0) from pay where coalesce(paid_at,created_at) >= t0),
      'orders',       jsonb_build_array((select count(*) from pay where coalesce(paid_at,created_at) >= t0), (select count(*) from pay where coalesce(paid_at,created_at) < t0)),
      'pending_orders', (select count(*) from payments where status = 'pending' and created_at >= t0 and created_at < t1),
      'refunds',      (select coalesce(sum(amount_egp),0) from payments where refunded_at >= t0 and refunded_at < t1),
      'buyers',       (select count(distinct user_id) from pay where coalesce(paid_at,created_at) >= t0),
      'signups',      jsonb_build_array((select count(*) from usr where created_at >= t0), (select count(*) from usr where created_at < t0)),
      'users_total',  (select count(*) from profiles),
      'visitors',     jsonb_build_array((select count(distinct vid) from vis where at >= t0), (select count(distinct vid) from vis where at < t0)),
      'sessions',     (select count(distinct sid) from vis where at >= t0),
      'pageviews',    (select count(*) from vis where at >= t0),
      'online',       (select count(distinct vid) from visits where at > now() - interval '5 minutes'),
      'active_subs',  (select count(distinct user_id) from subscriptions where starts_at <= now() and ends_at > now()),
      'expiring_7d',  (select count(distinct user_id) from subscriptions s where ends_at > now() and ends_at <= now() + interval '7 days'
                         and not exists (select 1 from subscriptions s2 where s2.user_id = s.user_id and s2.ends_at > s.ends_at)),
      'learners',     jsonb_build_array((select count(distinct user_id) from prog where updated_at >= t0), (select count(distinct user_id) from prog where updated_at < t0)),
      'completions',  (select count(*) from prog where completed and updated_at >= t0),
      'certificates', jsonb_build_array((select count(*) from certificates where issued_at >= t0 and issued_at < t1), (select count(*) from certificates where issued_at >= q0 and issued_at < t0)),
      'open_tickets', (select count(*) from threads where status = 'open'),
      'new_requests', (select count(*) from requests where status in ('new','in_review')),
      'form_subs',    (select count(*) from form_submissions where created_at >= t0 and created_at < t1),
      'emails_sent',  (select count(*) from email_outbox where status = 'sent' and sent_at >= t0 and sent_at < t1),
      'emails_queued',(select count(*) from email_outbox where status = 'queued'),
      'emails_failed',(select count(*) from email_outbox where status = 'failed' and created_at >= t0 and created_at < t1 and coalesce(last_error,'') not like 'skipped:%')
    ),
    'series', (select coalesce(jsonb_agg(jsonb_build_object(
        'd', to_char(b, case when daily then 'YYYY-MM-DD' else 'YYYY-MM' end),
        'visitors', (select count(distinct vid) from vis where date_trunc((select u from bk), at at time zone 'Africa/Cairo') = b),
        'signups',  (select count(*) from usr where date_trunc((select u from bk), created_at at time zone 'Africa/Cairo') = b),
        'revenue',  (select coalesce(sum(amount_egp),0) from pay where date_trunc((select u from bk), coalesce(paid_at,created_at) at time zone 'Africa/Cairo') = b),
        'learners', (select count(distinct user_id) from prog where date_trunc((select u from bk), updated_at at time zone 'Africa/Cairo') = b)
      ) order by b), '[]'::jsonb) from buckets),
    'funnel', jsonb_build_object(
      'visitors', (select count(distinct vid) from vis where at >= t0),
      'course_viewers', (select count(distinct vid) from vis where at >= t0 and (path like '/course%' or path like '/courses%' or path like '/interactive%')),
      'pricing_viewers', (select count(distinct vid) from vis where at >= t0 and path like '/pricing%'),
      'signups', (select count(*) from usr where created_at >= t0),
      'checkout', (select count(distinct user_id) from payments where created_at >= t0 and created_at < t1),
      'paid', (select count(distinct user_id) from pay where coalesce(paid_at,created_at) >= t0),
      'learning', (select count(distinct p.user_id) from prog p where p.updated_at >= t0)
    ),
    'revenue_by', jsonb_build_object(
      'purpose', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select purpose::text k, sum(amount_egp) v, count(*) n from pay where coalesce(paid_at,created_at) >= t0 group by 1) x),
      'gateway', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select coalesce(nullif(manual_method,''), gateway::text) k, sum(amount_egp) v, count(*) n from pay where coalesce(paid_at,created_at) >= t0 group by 1) x),
      'plan', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select coalesce(pl.name, c.title, '—') k, sum(p.amount_egp) v, count(*) n from pay p left join plans pl on pl.id = p.plan_id left join courses c on c.id = p.course_id where coalesce(p.paid_at,p.created_at) >= t0 group by 1) x),
      'country', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select coalesce(nullif(country,''), 'EG') k, sum(amount_egp) v, count(*) n from pay where coalesce(paid_at,created_at) >= t0 group by 1) x)
    ),
    'subs_by_plan', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select coalesce(pl.name, s.source::text) k, count(distinct s.user_id) v from subscriptions s left join plans pl on pl.id = s.plan_id where s.starts_at <= now() and s.ends_at > now() group by 1) x),
    'courses', (select coalesce(jsonb_agg(x order by x.learners desc, x.title), '[]') from (
        select c.id, c.title, c.slug, c.kind::text kind, c.status::text status,
          (select count(*) from lectures l where l.course_id = c.id) lectures,
          (select count(distinct lp.user_id) from lecture_progress lp join lectures l on l.id = lp.lecture_id where l.course_id = c.id and lp.updated_at >= t0 and lp.updated_at < t1) learners,
          (select count(distinct lp.user_id) from lecture_progress lp join lectures l on l.id = lp.lecture_id where l.course_id = c.id) learners_all,
          (select count(*) from lecture_progress lp join lectures l on l.id = lp.lecture_id where l.course_id = c.id and lp.completed and lp.updated_at >= t0 and lp.updated_at < t1) completions,
          (select round(avg(lp.max_pct)) from lecture_progress lp join lectures l on l.id = lp.lecture_id where l.course_id = c.id) avg_pct,
          (select count(*) from certificates ct where ct.course_id = c.id) certs,
          (select count(*) from enrollments e where e.course_id = c.id) enrolled,
          (select count(distinct v.vid) from visits v where v.at >= t0 and v.at < t1 and (v.path = '/course-' || c.slug || '.html' or v.path like '/course.html?c=' || c.slug || '%')) page_visitors,
          (select coalesce(sum(p.amount_egp),0) from pay p where p.course_id = c.id and coalesce(p.paid_at,p.created_at) >= t0) revenue
        from courses c where c.status in ('published','review')) x),
    'sources', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select source k, count(distinct sid) v,
        count(distinct user_id) filter (where user_id is not null) users from vis where at >= t0 group by 1 order by 2 desc limit 12) x),
    'countries', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select coalesce(country,'??') k, count(distinct vid) v from vis where at >= t0 group by 1 order by 2 desc limit 12) x),
    'devices', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select coalesce(device,'unknown') k, count(distinct vid) v from vis where at >= t0 group by 1) x),
    'pages', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select path k, count(*) v, count(distinct vid) u from vis where at >= t0 group by 1 order by 2 desc limit 12) x),
    'hours', (select coalesce(jsonb_agg(x order by x.h), '[]') from (select extract(hour from at at time zone 'Africa/Cairo')::int h, count(*) v from vis where at >= t0 group by 1) x),
    'weekdays', (select coalesce(jsonb_agg(x order by x.w), '[]') from (select extract(dow from at at time zone 'Africa/Cairo')::int w, count(distinct vid) v from vis where at >= t0 group by 1) x),
    'signup_countries', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select coalesce(nullif(p.country,''),'—') k, count(*) v from profiles p where p.created_at >= t0 and p.created_at < t1 group by 1 order by 2 desc limit 10) x),
    'reactivation', (select jsonb_build_object('total', count(*), 'queued', count(*) filter (where status='queued'), 'sent', count(*) filter (where status='sent'),
        'activated', count(*) filter (where status='activated'), 'unsubscribed', count(*) filter (where status='unsubscribed'),
        'sent_period', count(*) filter (where sent_at >= t0 and sent_at < t1), 'activated_period', count(*) filter (where activated_at >= t0 and activated_at < t1)) from legacy_users),
    'campaigns', (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (select name, status, total, sent, created_at from email_campaigns order by created_at desc limit 6) x),
    'support', jsonb_build_object(
      'open_by_kind', (select coalesce(jsonb_object_agg(k, v), '{}') from (select kind::text k, count(*) v from threads where status='open' group by 1) x),
      'waiting', (select count(*) from threads where status='open' and last_sender = 'student'),
      'oldest_wait_h', (select round(extract(epoch from now() - min(last_message_at))/3600) from threads where status='open' and last_sender='student'),
      'new_period', (select count(*) from threads where created_at >= t0 and created_at < t1),
      'requests_by_type', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select type::text k, count(*) v, count(*) filter (where status in ('new','in_review')) open from requests where created_at >= t0 and created_at < t1 group by 1) x)
    ),
    'forms', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select f.title k, count(s.id) v, round(avg(case when s.max_score > 0 then 100.0 * s.score / s.max_score end)) avg_score
        from forms f join form_submissions s on s.form_id = f.id where s.created_at >= t0 and s.created_at < t1 group by f.title order by 2 desc limit 8) x),
    'coupons', (select coalesce(jsonb_agg(x order by x.n desc), '[]') from (select c.code k, count(p.id) n, coalesce(sum(p.discount_egp),0) discount, coalesce(sum(p.amount_egp),0) v
        from pay p join coupons c on c.id = p.coupon_id where coalesce(p.paid_at,p.created_at) >= t0 group by 1 order by 2 desc limit 8) x),
    'referrals', jsonb_build_object('qualified', (select count(*) from referral_qualified where qualified_at >= t0 and qualified_at < t1), 'grants', (select count(*) from referral_grants where granted_at >= t0 and granted_at < t1)),
    'instructors', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select coalesce(p.full_name, '—') k, sum(e.amount_egp) v, sum(e.instructor_views) views from earnings e left join profiles p on p.id = e.instructor_id
        where to_date(e.month::text, 'YYYY-MM') >= date_trunc('month', t0)::date group by 1 order by 2 desc nulls last limit 8) x),
    'recent', (select coalesce(jsonb_agg(x order by x.at desc), '[]') from (
        (select 'payment' t, coalesce(paid_at, created_at) at, amount_egp::text v, purpose::text d from payments where status='paid' order by coalesce(paid_at,created_at) desc limit 6)
        union all (select 'signup', created_at, coalesce(full_name,''), coalesce(country,'') from profiles order by created_at desc limit 6)
        union all (select 'certificate', issued_at, coalesce(holder_name,''), (select title from courses where id = course_id) from certificates order by issued_at desc limit 4)
        union all (select 'request', created_at, coalesce(name,''), type::text from requests order by created_at desc limit 4)
      ) x)
  ) into r;
  return r;
end $function$
;

CREATE OR REPLACE FUNCTION public.finance_data(p_months integer DEFAULT 12)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  tz constant text := 'Africa/Cairo';
  v_now timestamp := now() at time zone tz;
  v_cur date := date_trunc('month', v_now)::date;
  v_first date; v_from date; v_pct numeric; r jsonb;
begin
  
  select coalesce((select instructor_pct from month_pools order by month desc limit 1), 30) into v_pct;
  drop table if exists _p, _m, _first;

  create temp table _p on commit drop as
    select py.id, py.user_id, py.purpose::text purpose, py.status::text status, py.gateway::text gateway, py.plan_id, py.coupon_id,
           coalesce(py.amount_egp, 0) amt, py.fee_egp fee, coalesce(py.discount_egp, 0) disc,
           coalesce(py.list_price_egp, coalesce(py.amount_egp, 0) + coalesce(py.discount_egp, 0)) list,
           (py.created_at at time zone tz) created, (py.paid_at at time zone tz) paid, (py.refunded_at at time zone tz) refunded,
           greatest(coalesce(pl.duration_months, 1), 1) dur, coalesce(pl.name, case py.purpose::text when 'subscription' then 'باقة' when 'consultation' then 'استشارة' else 'دورة تفاعلية' end) item
      from payments py
      join auth.users u on u.id = py.user_id
      join profiles pr on pr.id = py.user_id
      left join plans pl on pl.id = py.plan_id
     where not is_excluded_email(u.email) and pr.role::text not in ('admin', 'support');

  select least(coalesce(min(date_trunc('month', coalesce(paid, created))::date), v_cur), v_cur) into v_first from _p;
  v_from := (v_cur - make_interval(months => greatest(least(coalesce(p_months, 12), 36), 2) - 1))::date;

  create temp table _m on commit drop as
    select g::date ms, (g + interval '1 month')::date me from generate_series(v_from, v_cur, interval '1 month') g;

  create temp table _first on commit drop as
    select distinct on (user_id) user_id, id from _p where status = 'paid' and purpose = 'subscription' order by user_id, paid, id;

  with
  pay as (
    select date_trunc('month', p.paid)::date ms,
           sum(p.amt) cash, sum(p.list) gross, sum(p.disc) disc, sum(p.fee) fees, count(p.fee) fee_n, count(*) orders,
           count(distinct p.user_id) payers,
           count(*) filter (where p.purpose = 'subscription') subs,
           count(*) filter (where p.purpose = 'subscription' and exists (select 1 from _first f where f.id = p.id)) subs_new,
           sum(p.amt) filter (where p.purpose = 'subscription') sub_cash,
           count(*) filter (where p.gateway = 'manual') manual_n, sum(p.amt) filter (where p.gateway = 'manual') manual_cash,
           count(*) filter (where p.coupon_id is not null) coupon_n
      from _p p where p.status in ('paid', 'refunded') and p.paid is not null group by 1),
  ref as (select date_trunc('month', refunded)::date ms, sum(amt) refunds, count(*) refund_n from _p where refunded is not null group by 1),
  earned as (
    select (date_trunc('month', p.paid) + make_interval(months => k))::date ms, sum(p.amt / p.dur) earned
      from _p p cross join lateral generate_series(0, p.dur - 1) k
     where p.status in ('paid', 'refunded') and p.paid is not null and p.refunded is null group by 1),
  att as (
    select date_trunc('month', created)::date ms, count(*) attempts, count(distinct user_id) attempt_users,
           count(*) filter (where status in ('pending', 'failed') and not exists (
             select 1 from _p q where q.user_id = a.user_id and q.status = 'paid' and q.created >= a.created)) abandoned,
           sum(amt) filter (where status in ('pending', 'failed') and not exists (
             select 1 from _p q where q.user_id = a.user_id and q.status = 'paid' and q.created >= a.created)) abandoned_val
      from _p a where purpose = 'subscription' group by 1),
  sig as (
    select date_trunc('month', pr.created_at at time zone tz)::date ms, count(*) signups
      from profiles pr join auth.users u on u.id = pr.id
     where pr.role::text in ('student', 'instructor') and not is_excluded_email(u.email) group by 1),
  vis as (select date_trunc('month', at at time zone tz)::date ms, count(distinct vid) visitors from visits where at >= v_from::timestamp at time zone tz group by 1),
  ern as (select month ms, sum(amount_egp) inst from earnings group by 1),
  exps as (select month ms, sum(amount_egp) other, jsonb_agg(jsonb_build_object('id', id, 'cat', category, 'v', amount_egp, 'note', note, 'rec', recurring) order by amount_egp desc) items
             from finance_expenses group by 1),
  plans_m as (
    select ms, jsonb_agg(jsonb_build_object('k', item, 'n', n, 'v', v, 'dur', dur) order by v desc) plans from (
      select date_trunc('month', paid)::date ms, item, dur, count(*) n, sum(amt) v from _p
       where status in ('paid', 'refunded') and paid is not null group by 1, 2, 3) x group by ms),
  gw_m as (
    select ms, jsonb_agg(jsonb_build_object('k', gateway, 'n', n, 'v', v) order by v desc) gws from (
      select date_trunc('month', paid)::date ms, gateway, count(*) n, sum(amt) v from _p
       where status in ('paid', 'refunded') and paid is not null group by 1, 2) x group by ms),
  cp_m as (
    select ms, jsonb_agg(jsonb_build_object('k', code, 'n', n, 'd', d, 'v', v) order by n desc) coupons from (
      select date_trunc('month', p.paid)::date ms, c.code, count(*) n, sum(p.disc) d, sum(p.amt) v from _p p join coupons c on c.id = p.coupon_id
       where p.status in ('paid', 'refunded') and p.paid is not null group by 1, 2) x group by ms),
  act as (
    select m.ms, count(distinct s.user_id) active_end
      from _m m join subscriptions s on s.starts_at <= least(m.me::timestamp, v_now) at time zone tz and s.ends_at > least(m.me::timestamp, v_now) at time zone tz
      join auth.users u on u.id = s.user_id join profiles pr on pr.id = s.user_id
     where not is_excluded_email(u.email) and pr.role::text not in ('admin', 'support') and coalesce(s.status, 'active') <> 'cancelled'
     group by 1),
  est as (
    select v_cur ms, round(coalesce(pool_income(v_cur), 0) * v_pct / 100
           * coalesce((select case when sum(cw.seconds) > 0 then sum(cw.seconds) filter (where c.instructor_id is not null) / sum(cw.seconds) end
                         from course_watch cw join courses c on c.id = cw.course_id where cw.month = v_cur and c.kind = 'recorded'), 1), 2) inst_est)
  select jsonb_agg(jsonb_build_object(
      'm', to_char(m.ms, 'YYYY-MM'),
      'cash', coalesce(pay.cash, 0), 'gross', coalesce(pay.gross, 0), 'disc', coalesce(pay.disc, 0),
      'fees', coalesce(pay.fees, 0), 'fee_n', coalesce(pay.fee_n, 0), 'orders', coalesce(pay.orders, 0), 'payers', coalesce(pay.payers, 0),
      'subs', coalesce(pay.subs, 0), 'subs_new', coalesce(pay.subs_new, 0), 'sub_cash', coalesce(pay.sub_cash, 0),
      'manual_n', coalesce(pay.manual_n, 0), 'manual_cash', coalesce(pay.manual_cash, 0), 'coupon_n', coalesce(pay.coupon_n, 0),
      'refunds', coalesce(ref.refunds, 0), 'refund_n', coalesce(ref.refund_n, 0),
      'earned', round(coalesce(earned.earned, 0), 2),
      'attempts', coalesce(att.attempts, 0), 'attempt_users', coalesce(att.attempt_users, 0),
      'abandoned', coalesce(att.abandoned, 0), 'abandoned_val', coalesce(att.abandoned_val, 0),
      'signups', coalesce(sig.signups, 0), 'visitors', coalesce(vis.visitors, 0),
      'inst', coalesce(ern.inst, case when m.ms = v_cur then est.inst_est end, 0), 'inst_est', ern.inst is null and m.ms = v_cur,
      'other', coalesce(exps.other, 0), 'expenses', coalesce(exps.items, '[]'),
      'plans', coalesce(plans_m.plans, '[]'), 'gateways', coalesce(gw_m.gws, '[]'), 'coupons', coalesce(cp_m.coupons, '[]'),
      'active_end', coalesce(act.active_end, 0),
      'target', (select jsonb_build_object('revenue', t.revenue_egp, 'subs', t.subs) from finance_targets t where t.month = m.ms)
    ) order by m.ms) into r
    from _m m left join pay using (ms) left join ref using (ms) left join earned using (ms) left join att using (ms) left join sig using (ms)
    left join vis using (ms) left join ern using (ms) left join exps using (ms) left join plans_m using (ms) left join gw_m using (ms)
    left join cp_m using (ms) left join act using (ms) left join est using (ms);

  return jsonb_build_object(
    'at', to_char(v_now, 'YYYY-MM-DD HH24:MI'), 'today', to_char(v_now, 'YYYY-MM-DD'), 'instructor_pct', v_pct,
    'months', coalesce(r, '[]'),
    'days', (select coalesce(jsonb_agg(jsonb_build_object('d', to_char(d, 'YYYY-MM-DD'), 'v', v, 'n', n, 's', s) order by d), '[]') from (
              select date_trunc('day', paid)::date d, sum(amt) v, count(*) n, count(*) filter (where purpose = 'subscription') s
                from _p where status in ('paid', 'refunded') and paid >= (v_cur - interval '1 month') group by 1) x),
    'inst_reserve', (select round(coalesce(sum(pool_income(g::date)), 0) * v_pct / 100, 2) from generate_series(v_cur + interval '1 month', v_cur + interval '36 months', interval '1 month') g),
    'deferred', (select round(coalesce(sum(p.amt - p.amt / p.dur * least(p.dur, (extract(year from age(v_cur, date_trunc('month', p.paid)::date)) * 12
                        + extract(month from age(v_cur, date_trunc('month', p.paid)::date)))::int + 1)), 0), 2)
                   from _p p where p.status = 'paid' and p.paid is not null and p.refunded is null),
    'expiring', (select jsonb_build_object('n', count(*), 'v', coalesce(sum(coalesce(py.amount_egp, 0) / greatest(coalesce(pl.duration_months, 1), 1)), 0))
                   from subscriptions s join auth.users u on u.id = s.user_id left join plans pl on pl.id = s.plan_id left join payments py on py.id = s.payment_id
                  where s.ends_at between now() and now() + interval '30 days' and coalesce(s.status, 'active') = 'active' and not is_excluded_email(u.email)
                    and not exists (select 1 from subscriptions t where t.user_id = s.user_id and t.starts_at >= s.ends_at - interval '1 day')),
    'repeat', (select jsonb_build_object('customers', count(*), 'repeat', count(*) filter (where n > 1))
                 from (select user_id, count(*) n from _p where status = 'paid' and purpose = 'subscription' group by 1) x)
  );
end $function$
;

CREATE OR REPLACE FUNCTION public.ad_campaign_report_core(p_id uuid, p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  c ad_campaigns%rowtype; tz text := 'Africa/Cairo'; f timestamptz; t timestamptz; v_plan uuid; out jsonb;
begin
  select * into c from ad_campaigns where id = p_id;
  if not found then return null; end if;
  f := greatest(coalesce(p_from, c.starts_at), c.starts_at);
  t := least(coalesce(p_to, now()), coalesce(c.ends_at + make_interval(days => c.attribution_days), now()), now());
  select id into v_plan from plans where code = c.plan_code;

  with cv as (
    select v.* from visits v
    where v.at >= f and v.at <= least(t, coalesce(c.ends_at, t))
      and ( (c.utm_campaign is not null and lower(v.utm_campaign) = lower(c.utm_campaign))
         or (c.source_fallback and v.utm_campaign is null and v.source = lower(c.utm_source)) )
  ),
  vids_all as (
    select vid, min(at) first_at,
           (array_agg(coalesce(nullif(utm_content, ''), '(بدون اسم إعلان)') order by at))[1] ad,
           (array_agg(coalesce(device, 'unknown') order by at))[1] dev,
           (array_agg(coalesce(country, '??') order by at))[1] cc,
           (array_agg(path order by at))[1] landing,
           count(*) pv, count(distinct sid) ses
    from cv group by vid
  ),
  vids as (select * from vids_all where c.target_countries is null or cardinality(c.target_countries) = 0 or cc = any(c.target_countries) or cc = '??'),
  vu as (
    select distinct on (v.vid) v.vid, v.user_id from visits v join vids using (vid)
    where v.user_id is not null order by v.vid, v.at
  ),
  usr as (
    select vu.user_id, min(vids.first_at) first_at, (array_agg(vids.ad order by vids.first_at))[1] ad,
           (array_agg(vids.dev order by vids.first_at))[1] dev
    from vu join vids using (vid) group by vu.user_id
  ),
  sig as (
    select u.* , au.created_at from usr u join auth.users au on au.id = u.user_id
    where au.created_at >= u.first_at - interval '15 minutes' and au.created_at <= t
  ),
  pay as (
    select p.id, p.status::text st, p.created_at, p.paid_at, p.amount_egp, p.plan_id, u.ad, u.dev
    from payments p join usr u on u.user_id = p.user_id
    where p.created_at >= u.first_at - interval '15 minutes'
      and p.created_at <= least(t, u.first_at + make_interval(days => c.attribution_days))
  ),
  sp as (select * from ad_spend where campaign_id = c.id and day >= (f at time zone tz)::date and day <= (t at time zone tz)::date),
  days as (select generate_series((f at time zone tz)::date, (t at time zone tz)::date, interval '1 day')::date d),
  k as (
    select
      (select count(*) from vids) visitors,
      (select coalesce(sum(ses), 0) from vids) sessions,
      (select coalesce(sum(pv), 0) from vids) pageviews,
      (select count(*) from vids_all) - (select count(*) from vids) outside_target,
      (select count(*) from vids where pv = 1) bounced,
      (select count(*) from vids where vid in (select vid from cv where path ~ '^/(new-year|pricing)')) offer_viewers,
      (select count(*) from usr) known_users,
      (select count(*) from sig) signups,
      (select count(*) from pay) checkouts,
      (select count(distinct id) from pay where st = 'paid') purchases,
      (select count(distinct id) from pay where st = 'paid' and (v_plan is null or plan_id = v_plan)) offer_purchases,
      (select coalesce(sum(amount_egp), 0) from pay where st = 'paid') revenue,
      (select count(*) from pay where st in ('pending', 'failed')) abandoned,
      (select coalesce(sum(spend), 0) from sp) spend,
      (select coalesce(sum(impressions), 0) from sp) impressions,
      (select coalesce(sum(clicks), 0) from sp) clicks,
      (select count(*) from sp) spend_days,
      (select count(*) from days) days
  )
  select jsonb_build_object(
    'campaign', to_jsonb(c),
    'range', jsonb_build_object('from', f, 'to', t),
    'kpi', (select to_jsonb(k) || jsonb_build_object(
        'cpa', case when k.purchases > 0 then round(k.spend / k.purchases, 2) end,
        'roas', case when k.spend > 0 then round(k.revenue / k.spend, 2) end,
        'cost_per_visitor', case when k.visitors > 0 and k.spend > 0 then round(k.spend / k.visitors, 2) end,
        'cost_per_signup', case when k.signups > 0 and k.spend > 0 then round(k.spend / k.signups, 2) end,
        'ctr', case when k.impressions > 0 then round(100.0 * k.clicks / k.impressions, 2) end,
        'click_to_visit', case when k.clicks > 0 then round(100.0 * k.visitors / k.clicks, 1) end,
        'visit_to_signup', case when k.visitors > 0 then round(100.0 * k.signups / k.visitors, 2) end,
        'visit_to_checkout', case when k.visitors > 0 then round(100.0 * k.checkouts / k.visitors, 2) end,
        'checkout_to_purchase', case when k.checkouts > 0 then round(100.0 * k.purchases / k.checkouts, 1) end,
        'visit_to_purchase', case when k.visitors > 0 then round(100.0 * k.purchases / k.visitors, 2) end,
        'bounce_rate', case when k.visitors > 0 then round(100.0 * k.bounced / k.visitors, 1) end,
        'pages_per_session', case when k.sessions > 0 then round(k.pageviews::numeric / k.sessions, 2) end,
        'avg_daily_spend', case when k.spend_days > 0 then round(k.spend / k.spend_days, 2) end)
      from k),
    'daily', (select coalesce(jsonb_agg(jsonb_build_object(
        'd', d,
        'visitors', (select count(*) from vids where (first_at at time zone tz)::date = d),
        'signups',  (select count(*) from sig where (created_at at time zone tz)::date = d),
        'checkouts',(select count(*) from pay where (created_at at time zone tz)::date = d),
        'purchases',(select count(*) from pay where st = 'paid' and (coalesce(paid_at, created_at) at time zone tz)::date = d),
        'revenue',  (select coalesce(sum(amount_egp), 0) from pay where st = 'paid' and (coalesce(paid_at, created_at) at time zone tz)::date = d),
        'spend',    (select coalesce(sum(spend), 0) from sp where day = d)) order by d), '[]') from days),
    'by_ad', (select coalesce(jsonb_agg(x order by x.visitors desc), '[]') from (
        select a.ad, count(*) visitors, sum(a.pv) pageviews, round(100.0 * count(*) filter (where a.pv = 1) / count(*), 1) bounce,
          (select count(*) from sig where sig.ad = a.ad) signups,
          (select count(*) from pay where pay.ad = a.ad) checkouts,
          (select count(*) from pay where pay.ad = a.ad and st = 'paid') purchases,
          (select coalesce(sum(amount_egp), 0) from pay where pay.ad = a.ad and st = 'paid') revenue
        from vids a group by a.ad) x),
    'by_device', (select coalesce(jsonb_agg(jsonb_build_object('k', dev, 'n', n) order by n desc), '[]') from (select dev, count(*) n from vids group by 1) z),
    'by_country', (select coalesce(jsonb_agg(jsonb_build_object('k', cc, 'n', n, 'in', inn) order by n desc), '[]') from (select cc, count(*) n, bool_or(vid in (select vid from vids)) inn from vids_all group by 1 order by 2 desc limit 10) z),
    'by_landing', (select coalesce(jsonb_agg(jsonb_build_object('k', landing, 'n', n) order by n desc), '[]') from (select landing, count(*) n from vids group by 1 order by 2 desc limit 8) z),
    'top_pages', (select coalesce(jsonb_agg(jsonb_build_object('k', path, 'n', n) order by n desc), '[]') from (select path, count(*) n from cv where vid in (select vid from vids) group by 1 order by 2 desc limit 10) z),
    'hours', (select coalesce(jsonb_agg(jsonb_build_object('h', h, 'n', n) order by h), '[]') from (select extract(hour from first_at at time zone tz)::int h, count(*) n from vids group by 1) z),
    'site', jsonb_build_object(
        'visitors', (select count(distinct vid) from visits where at >= f and at <= t),
        'purchases', (select count(*) from payments where status::text = 'paid' and coalesce(paid_at, created_at) >= f and coalesce(paid_at, created_at) <= t),
        'revenue', (select coalesce(sum(amount_egp), 0) from payments where status::text = 'paid' and coalesce(paid_at, created_at) >= f and coalesce(paid_at, created_at) <= t)),
    'offer', case when v_plan is not null then (select jsonb_build_object('code', code, 'name', name, 'price', price_egp, 'sale_ends', sale_ends) from plans where id = v_plan) end
  ) into out;
  return out;
end $function$
;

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
      if c.template = 'offer6' and exists (select 1 from subscriptions s join auth.users u on u.id = s.user_id where lower(u.email::text) = lower(r.email) and s.ends_at > now()) then update campaign_recipients set status = 'skipped' where id = r.id; continue; end if;
      select * into m from campaign_mail(c, r.name, r.token);
      perform enqueue_email('campaign:' || r.id, r.email, m.subject, m.html);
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

CREATE OR REPLACE FUNCTION public.campaign_mail(c email_campaigns, p_name text, p_token uuid)
 RETURNS TABLE(subject text, html text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_site text := rtrim(coalesce(nullif((select value from app_settings where key = 'site_url'), ''), 'https://biosyneg.com'), '/');
  v_first text := legacy_first_name(p_name);
  v_lines text[] := array[]::text[]; l text; v_href text; v_list text := ''; v_item text;
begin
  subject := btrim(replace(replace(replace(c.subject, '{name}، ', case when v_first is null then '' else v_first || '، ' end), ' يا {name}', case when v_first is null then '' else ' يا ' || v_first end), '{name}', coalesce(v_first, '')));
  foreach l in array regexp_split_to_array(c.body || E'\n', E'\\n') loop
    l := btrim(l);
    if l ~ '^(•|-)\s+' then
      v_item := regexp_replace(replace(esc_html(regexp_replace(l, '^(•|-)\s+', '')), '{name}', coalesce(esc_html(v_first), '')), '\*\*(.+?)\*\*', '<b>\1</b>', 'g');
      v_list := v_list || '<span style="display:block;padding:3px 0"><span style="color:#5b8f0a;font-weight:700">✓</span>&nbsp; <span dir="auto" style="unicode-bidi:isolate">' || v_item || '</span></span>';
      continue;
    end if;
    if v_list <> '' then v_lines := v_lines || v_list; v_list := ''; end if;
    if l <> '' then
      v_lines := v_lines || regexp_replace(replace(esc_html(l), '{name}', coalesce(esc_html(v_first), '')), '\*\*(.+?)\*\*', '<b>\1</b>', 'g');
    end if;
  end loop;
  if v_list <> '' then v_lines := v_lines || v_list; end if;
  if nullif(btrim(coalesce(c.cta_label, '')), '') is not null and nullif(btrim(coalesce(c.cta_url, '')), '') is not null then
    v_href := case when p_token is not null then email_track_url(p_token, 'cta')
                   when c.cta_url ~* '^https?://' then c.cta_url else v_site || '/' || ltrim(c.cta_url, '/') end;
    v_lines := v_lines || ('<a href="' || esc_html(v_href) || '" target="_blank" style="display:inline-block;margin:6px 0 4px;padding:14px 30px;background:#c6f84a;border-radius:12px;font-size:16px;font-weight:700;color:#010232;text-decoration:none">' || esc_html(c.cta_label) || '</a>');
  end if;
  if c.template = 'offer6' then
    declare v_uid uuid; v_done int;
    begin
      select r.user_id into v_uid from campaign_recipients r where r.token = p_token;
      if v_uid is not null and exists (select 1 from subscriptions s where s.user_id = v_uid) then
        select count(*) into v_done from lecture_progress lp where lp.user_id = v_uid and lp.completed;
      end if;
      if v_done >= 3 then subject := replace(subject, 'كل الدورات 6 أشهر', 'أكمل ما بدأته: 6 أشهر'); end if;
      html := offer6_email_html(v_first, v_done, coalesce(v_href, v_site || '/new-year'), v_site || '/unsubscribe.html?t=' || coalesce(p_token::text, ''));
      if c.audience in ('legacy_pending', 'legacy_all', 'fawaterk') then
        html := replace(html, 'أنشأت حسابك على Biosyn Eg، وبقيت خطوة واحدة لتفتح لك الدورات المسجلة كلها.', 'سبق أن سجّلت معنا في Biosyn Egypt، والآن نقدّم دوراتنا على منصتنا الجديدة biosyneg.com. اختر المدة المناسبة لك، وأنشئ حسابك بهذا البريد، ثم ابدأ التعلّم فور تأكيد الدفع.');
        html := replace(html, 'وصلتك هذه الرسالة لأن لديك حسابًا على منصة Biosyn Eg.', 'وصلتك هذه الرسالة لأنك سجّلت سابقًا في Biosyn Egypt.');
      end if;
    end;
  elsif c.template = 'activate' then
    html := activate_email_html(v_first, case when p_token is not null then email_track_url(p_token, 'teach') else v_site || '/login.html?mode=signup' end, coalesce(v_href, v_site || '/new-year'), v_site || '/unsubscribe.html?t=' || coalesce(p_token::text, ''));
  elsif c.template in ('newyear', 'newyear_legacy') then
    html := newyear_email_html(v_first, coalesce(v_href, v_site || '/new-year'), v_site || '/unsubscribe.html?t=' || coalesce(p_token::text, ''));
    if c.template = 'newyear_legacy' then html := replace(html, 'وصلتك هذه الرسالة لأن لديك حسابًا على منصة Biosyn Eg.', 'وصلتك هذه الرسالة لأنك كنت مسجلًا على منصتنا السابقة Biosyn Egypt.'); end if;
  else
  html := email_html(replace(c.heading, '{name}', coalesce(v_first, '')), v_lines, null, null, v_site || '/unsubscribe.html?t=' || coalesce(p_token::text, ''));
  end if;
  if p_token is not null then
    html := replace(html, '</body>', '<img src="' || email_track_url(p_token) || '" width="1" height="1" alt="" style="display:block;border:0;width:1px;height:1px;opacity:0"></body>');
  end if;
  return next;
end $function$
;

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
  v_today int; v_all int; v_n int; v_sent int := 0; v_bad int := 0; v_linked int; r legacy_users; m record; v_var text;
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
      v_var := case when abs(hashtext(lower(r.email))) % 2 = 0 then 'A' else 'B' end;
      select * into m from reactivation_mail(r, v_var);
      perform enqueue_email('reactivation:' || r.id, btrim(r.email), m.subject, m.html);
      update legacy_users set status = 'sent', sent_at = now(), variant = v_var where id = r.id;
      v_sent := v_sent + 1;
    end loop;
  end if;
  return json_build_object('sent', v_sent, 'invalid', v_bad, 'linked', v_linked, 'today', v_today + v_sent, 'day_limit', v_limit,
    'emails_24h', v_all + v_sent, 'queued', (select count(*) from legacy_users where status = 'queued'),
    'activated', (select count(*) from legacy_users where status = 'activated'),
    'days_left', ceil((select count(*) from legacy_users where status = 'queued')::numeric / greatest(v_limit, 1)));
end $function$
;

CREATE OR REPLACE FUNCTION public.legacy_link_existing()
 RETURNS integer
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with m as (
    update legacy_users l set status = 'activated', user_id = u.id, activated_at = coalesce(l.activated_at, now()),
           founding = now() <= coalesce(l.sent_at, now()) + make_interval(days => coalesce((select (data->>'founder_days')::int from site_content where key = 'reactivation'), 14))
      from auth.users u
     where lower(btrim(u.email)) = lower(btrim(l.email)) and l.status in ('queued', 'sent', 'failed', 'unsubscribed') returning 1)
  select count(*)::int from m;
$function$
;

CREATE OR REPLACE FUNCTION public.reactivation_analytics()
 RETURNS json
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with lu as (
    select l.*,
           exists (select 1 from email_events e where e.ref_id = l.id and e.kind = 'open') opened,
           exists (select 1 from email_events e where e.ref_id = l.id and e.kind = 'click' and e.link = 'cta') clicked,
           exists (select 1 from email_events e where e.ref_id = l.id and e.kind = 'click' and e.link = 'teach') teach,
           exists (select 1 from payments p where p.user_id = l.user_id and p.status::text = 'paid' and p.created_at >= coalesce(l.sent_at, l.activated_at)) paid
      from legacy_users l),
  days as (select generate_series((now() at time zone 'Africa/Cairo')::date - 13, (now() at time zone 'Africa/Cairo')::date, interval '1 day')::date d)
  select case when not is_admin() then null else json_build_object(
    'total', (select count(*) from lu),
    'queued', (select count(*) from lu where status = 'queued'),
    'sent', (select count(*) from lu where sent_at is not null),
    'opened', (select count(*) from lu where sent_at is not null and opened),
    'clicked', (select count(*) from lu where sent_at is not null and clicked),
    'teach_clicks', (select count(*) from lu where teach),
    'activated', (select count(*) from lu where status = 'activated'),
    'activated_after_email', (select count(*) from lu where status = 'activated' and sent_at is not null and activated_at >= sent_at),
    'paid', (select count(*) from lu where status = 'activated' and paid),
    'unsubscribed', (select count(*) from lu where status = 'unsubscribed'),
    'failed', (select count(*) from lu where status = 'failed'),
    'variants', (select json_agg(json_build_object('v', v, 'sent', s, 'opened', o, 'clicked', c, 'activated', a) order by v)
                   from (select coalesce(variant, '-') v, count(*) filter (where sent_at is not null) s, count(*) filter (where sent_at is not null and opened) o,
                                count(*) filter (where sent_at is not null and clicked) c, count(*) filter (where status = 'activated' and sent_at is not null) a
                           from lu where variant is not null group by 1) x),
    'daily', (select json_agg(json_build_object('d', d,
                 'sent', (select count(*) from legacy_users l where (l.sent_at at time zone 'Africa/Cairo')::date = d),
                 'opened', (select count(distinct e.ref_id) from email_events e where e.source = 'reactivation' and e.kind = 'open' and (e.at at time zone 'Africa/Cairo')::date = d),
                 'activated', (select count(*) from legacy_users l where l.status = 'activated' and (l.activated_at at time zone 'Africa/Cairo')::date = d)) order by d) from days)
  ) end;
$function$
;

CREATE OR REPLACE FUNCTION public.reactivation_unsubscribe(p_token uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_email text;
begin
  update legacy_users set status = case when status in ('queued', 'sent', 'failed') then 'unsubscribed' else status end, note = 'unsubscribed ' || now()::date
   where token = p_token returning lower(btrim(email)) into v_email;
  if v_email is null then select lower(btrim(email)) into v_email from campaign_recipients where token = p_token; end if;
  if v_email is null then select lower(btrim(u.email)) into v_email from profiles p join auth.users u on u.id = p.id where p.unsub_token = p_token; end if;
  if v_email is null then select lower(btrim(email)) into v_email from offer_reminders where token = p_token; end if;
  if v_email is null then return false; end if;
  delete from offer_reminders where lower(btrim(email)) = v_email;
  insert into email_optouts (email, source) values (v_email, 'unsubscribe link') on conflict do nothing;
  update campaign_recipients set status = 'skipped' where lower(email) = v_email and status = 'queued';
  return true;
end $function$
;

CREATE OR REPLACE FUNCTION public.claim_emails(p_n integer DEFAULT 20)
 RETURNS SETOF email_outbox
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  update email_outbox set status = 'pending'
   where status = 'sending' and coalesce(send_after, created_at) < now() - interval '15 minutes' and sent_at is null;
  return query
    update email_outbox e set status = 'sending', attempts = e.attempts + 1
     where e.id in (select id from email_outbox
                     where status = 'pending' and attempts < 5 and (send_after is null or send_after <= now())
                     order by coalesce(send_after, created_at) limit p_n for update skip locked)
    returning e.*;
end $function$;
CREATE OR REPLACE FUNCTION public.campaign_audience(p_audience text)
 RETURNS TABLE(email text, name text, user_id uuid)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with u as (
    select lower(btrim(au.email::text)) email, p.full_name name, p.id user_id, p.role::text role,
           exists (select 1 from subscriptions s where s.user_id = p.id and s.ends_at > now()) subbed
      from profiles p join auth.users au on au.id = p.id where au.email is not null),
  pick as (
    select email, name, user_id from u where p_audience = 'all_users'
    union all select email, name, user_id from u where p_audience = 'subscribers' and subbed
    union all select email, name, user_id from u where p_audience = 'non_subscribers' and not subbed and role = 'student'
    union all select u.email, u.name, u.user_id from u join auth.users x on x.id = u.user_id where p_audience = 'all_students' and u.role = 'student' and x.email_confirmed_at is not null and not is_excluded_email(u.email)
    union all select email, name, user_id from u where p_audience = 'instructors' and role = 'instructor'
    union all select lower(btrim(l.email)), l.full_name, l.user_id from legacy_users l where p_audience = 'legacy_all' and l.status <> 'skipped'
    union all select lower(btrim(l.email)), l.full_name, l.user_id from legacy_users l where p_audience = 'legacy_pending' and l.status in ('queued','sent')
    union all select lower(btrim(l.email)), l.full_name, l.user_id from legacy_users l where p_audience = 'fawaterk' and l.source = 'fawaterk' and l.status in ('queued','sent')
    union all select n.email, coalesce(p.full_name, ''), n.user_id from newsletter_subscribers n left join profiles p on p.id = n.user_id where p_audience = 'newsletter')
  select distinct on (pick.email) pick.email, pick.name, pick.user_id from pick
   where pick.email ~* '^[a-z0-9._%+''-]+@[a-z0-9.-]+\.[a-z]{2,}$'
     and not exists (select 1 from email_optouts o where o.email = pick.email)
     and not exists (select 1 from legacy_users l where lower(btrim(l.email)) = pick.email and l.status = 'unsubscribed');
$function$;
select cron.unschedule(jobname) from cron.job where jobname in ('campaign-tick', 'email-growth');
