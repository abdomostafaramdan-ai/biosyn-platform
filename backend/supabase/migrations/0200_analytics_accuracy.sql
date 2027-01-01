-- Analytics accuracy: one definition of a visitor, a session, a sign-up and a sale across every dashboard page.
-- Additive: raw visits and email events are kept as they are; machines are labelled when the numbers are read.
-- Needs 0198 (email_click_auto, mail_attribution).

-- ---------- visits: engagement + storage ----------
alter table public.visits add column if not exists eng_ms integer;                    -- visible time on the page (sent when the tab is hidden or closed)
alter table public.visits add column if not exists act boolean not null default false; -- a real gesture: scroll, tap or key
create index if not exists visits_sid_at_idx on public.visits (sid, at);

-- one name per source, so «linkedin» and «com.linkedin.android» are one row
-- The address the browser came from corrects two old mistakes: coming back from «sign in with Google» was stored as a Google search, and so was a link opened in Gmail.
-- Checked against Search Console for 3-30 Dec 2026: 294 clicks there; 772 «google» sessions here before this rule, 318 after it.
create or replace function public.visit_src(p text, p_ref text default null) returns text language sql immutable set search_path to 'public' as $$
  select case
    when p_ref ~ '^accounts\.google\.|(^|\.)(fawaterk|fawaterak|fawaterkstage|paymob|paymobsolutions|stripe|paypal)\.com$' and p not in ('email', 'campaign', 'reactivation', 'resend', 'meta', 'ig') then 'internal'
    when p = 'google' and p_ref ~ '^(com\.google\.android\.gm|mail\.google\.com)$' then 'email'
    when p ~ '^(outlook\.|mail\.yahoo|com\.microsoft\.office\.outlook)' then 'email'
    when p is null or p = '' then 'direct'
    when p ~ 'linkedin|lnkd\.in' then 'linkedin'
    when p in ('ig', 'instagram') or p ~ 'instagram' then 'instagram'
    when p in ('meta', 'an', 'msg') then 'meta'                                       -- paid Meta ads (utm_source of the ad links)
    when p in ('fb', 'facebook') or p ~ '(facebook|fb)\.' then 'facebook'
    when p in ('email', 'campaign', 'reactivation', 'resend') then 'email'
    when p in ('site', 'popup', 'course', 'bf_page') then 'internal'          -- links between our own pages that carried a utm_source
    when p ~ 'whatsapp|l\.wl\.co|^wa\.me' then 'whatsapp'
    when p ~ 'telegram|^t\.me' then 'telegram'
    when p ~ 'reddit' then 'reddit'
    when p ~ 'baidu' then 'baidu'
    when p ~ 'googlequicksearchbox|^google' then 'google'
    else p end;
$$;

-- Which visitors are (very probably) machines? An estimate, decided from everything that browser ever did:
--   never signed in, no real engagement, AND (no recognisable browser, OR outside the region we serve for under a minute, without a search / social / AI referral).
-- It is an estimate. Without the sign-in test the rule would catch 6 of 506 people who have an account (1.2%), and those 6 are among only 25 who visited from abroad: some real short visits from abroad are left out.
create or replace function public.visit_autos(p_from timestamptz, p_to timestamptz)
returns table(vid text) language sql stable security definer set search_path to 'public' as $$
  with seen as (select distinct v.vid from visits v where v.at >= p_from and v.at < p_to),
  b as (
    select v.vid, bool_or(v.user_id is not null) u, bool_or(v.act and coalesce(v.eng_ms, 0) >= 5000) eng, max(v.at) - min(v.at) span,
           bool_or(coalesce(v.country, '') in ('EG','SA','AE','JO','IQ','LY','SD','YE','SY','PS','LB','KW','QA','OM','BH','DZ','MA','TN','MR')) near,
           bool_and(coalesce(v.os, 'Other') = 'Other' and coalesce(v.browser, 'Other') = 'Other') nobrowser,
           bool_or(visit_src(v.source, v.ref_host) in ('google','bing','yahoo','duckduckgo','linkedin','instagram','x','tiktok','youtube','whatsapp','telegram','reddit','chatgpt','perplexity','claude','gemini','copilot','deepseek')) organic
      from visits v join seen using (vid) group by v.vid)
  select b.vid from b where not u and not eng and not near and span < interval '60 seconds' and (nobrowser or not organic);
$$;
revoke all on function public.visit_autos(timestamptz, timestamptz) from public, anon, authenticated;
grant execute on function public.visit_autos(timestamptz, timestamptz) to service_role;

-- The one place every report reads visits from. ses = the real session: a banner on our own page, or coming back from Google sign-in or a payment page
-- within 30 minutes, continues the session it happened in, and the session keeps the source that first brought the visitor.
create or replace function public.visits_clean(p_from timestamptz, p_to timestamptz)
returns table(at timestamptz, vid text, ses text, src text, user_id uuid, path text, country text, device text, browser text, eng_ms int, auto boolean)
language sql stable security definer set search_path to 'public' as $$
  with a as materialized (select x.vid from visit_autos(p_from, p_to) x),
  r as (select v.*, visit_src(v.source, v.ref_host) s, lag(v.sid) over w psid, lag(v.at) over w pat from visits v where v.at >= p_from - interval '1 day' and v.at < p_to window w as (partition by v.vid order by v.at, v.id)),
  n as (select r.*, sum(case when r.psid is null or (r.sid <> r.psid and not (r.s = 'internal' and r.at - r.pat < interval '30 minutes')) then 1 else 0 end) over (partition by r.vid order by r.at, r.id) k from r),
  f as (select n.*, first_value(n.s) over (partition by n.vid, n.k order by n.at, n.id) s0 from n)
  select f.at, f.vid, f.vid || '#' || f.k, case when f.s0 = 'internal' then 'direct' else f.s0 end, f.user_id, f.path, f.country, f.device, f.browser, f.eng_ms, a.vid is not null
    from f left join a on a.vid = f.vid where f.at >= p_from;
$$;
revoke all on function public.visits_clean(timestamptz, timestamptz) from public, anon, authenticated;
grant execute on function public.visits_clean(timestamptz, timestamptz) to service_role;


-- ---------- recording a page view ----------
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
  if coalesce(nullif(current_setting('request.headers', true), '')::json ->> 'user-agent', '') ~* 'bot|crawl|spider|headless|lighthouse|facebookexternalhit' then return; end if;
  perform pg_advisory_xact_lock(hashtext('visit' || v_vid));                           -- two tabs or a double load at the same instant
  if exists (select 1 from visits where vid = v_vid and path = v_path and at > now() - interval '2 seconds') then
    update visits set user_id = auth.uid() where auth.uid() is not null and user_id is null and vid = v_vid and path = v_path and at > now() - interval '2 seconds';   -- reloaded right after signing in
    return;
  end if;
  if (select count(*) from visits where vid = v_vid and at > now() - interval '1 minute') >= 30 then return; end if;
  insert into visits (vid, sid, user_id, path, ref_host, source, country, device, browser, os, lang, is_new, utm_campaign, utm_content, utm_medium, fbclid)
  values (v_vid, v_sid, auth.uid(), v_path, nullif(left(p->>'ref', 100), ''), coalesce(nullif(left(lower(p->>'src'), 40), ''), 'direct'),
          v_cc, v_dev, left(p->>'br', 20), left(p->>'os', 20), left(p->>'lang', 10), coalesce((p->>'new')::boolean, false),
          v_cmp, v_cnt, v_med, coalesce(p->>'fb', '0') in ('1', 'true'));
end $function$
;


-- time really spent on the page; only ever raises the value of this browser's own latest view of that page
create or replace function public.track_engage(p jsonb)
returns void language plpgsql security definer set search_path to 'public' as $$
declare v_ms int := case when p->>'ms' ~ '^\d{1,9}$' then least((p->>'ms')::int, 1800000) end;
begin
  if v_ms is null or coalesce(p->>'vid', '') !~ '^[A-Za-z0-9-]{8,40}$' or coalesce(p->>'sid', '') !~ '^[A-Za-z0-9-]{8,40}$' then return; end if;
  update visits set eng_ms = greatest(coalesce(eng_ms, 0), v_ms), act = act or coalesce(p->>'act', '0') = '1'
   where id = (select id from visits where sid = p->>'sid' and vid = p->>'vid' and path = left(p->>'path', 200) and at > now() - interval '6 hours' order by at desc limit 1);
end $$;
revoke all on function public.track_engage(jsonb) from public;
grant execute on function public.track_engage(jsonb) to anon, authenticated, service_role;

-- ---------- «زيارات المنصة» ----------
create or replace function public.admin_traffic(p_from timestamptz default null, p_to timestamptz default null)
returns json language plpgsql stable security definer set search_path to 'public' as $$
declare
  tz text := 'Africa/Cairo';
  t_now timestamp := now() at time zone tz;
  d0 timestamptz := date_trunc('day', t_now) at time zone tz;
  y1 timestamptz := (date_trunc('day', t_now) - interval '1 day') at time zone tz;
  m0 timestamptz := date_trunc('month', t_now) at time zone tz;
  y0 timestamptz := date_trunc('year', t_now) at time zone tz;
  f timestamptz := coalesce(p_from, now() - interval '30 days');
  t timestamptz := coalesce(p_to, now());
  q0 timestamptz := f - (t - f);
  lo timestamptz := least(f, y0, y1, q0);
  daily boolean := t - f <= interval '93 days';
  r json;
begin
  if not is_staff() then raise exception 'not allowed'; end if;
  with v0 as materialized (select * from visits_clean(lo, greatest(t, now()) + interval '1 second')),
  v as materialized (select * from v0 where not auto),
  w as materialized (select * from v where at >= f and at < t),
  s as materialized (select ses, count(*) pv, extract(epoch from max(at) - min(at)) + coalesce((array_agg(eng_ms order by at desc))[1], 0) / 1000.0 sec,
                            (array_agg(src order by at))[1] src from w group by ses),
  usr as (select p.id, p.created_at, coalesce(u.raw_app_meta_data->>'provider', 'email') prov from profiles p join auth.users u on u.id = p.id where p.role::text not in ('admin', 'support')),
  pay as (select y.amount_egp, coalesce(y.paid_at, y.created_at) at from payments y where y.status::text = 'paid' and y.user_id not in (select id from profiles where role::text in ('admin', 'support')))
  select json_build_object(
    'kpi', json_build_object(
      'online',      (select count(distinct vid) from v where at > now() - interval '5 minutes'),
      'today_v',     (select count(distinct vid) from v where at >= d0),
      'today_pv',    (select count(*) from v where at >= d0),
      'month_v',     (select count(distinct vid) from v where at >= m0),
      'month_pv',    (select count(*) from v where at >= m0),
      'year_v',      (select count(distinct vid) from v where at >= y0),
      'year_pv',     (select count(*) from v where at >= y0),
      'yesterday_v', (select count(distinct vid) from v where at >= y1 and at < d0),
      'yesterday_same', (select count(distinct vid) from v where at >= y1 and at < now() - interval '1 day'),   -- same hours, so a morning is not compared with a whole day
      'auto_today',  (select count(distinct vid) from v0 where auto and at >= d0),
      'signups_today', (select count(*) from usr where created_at >= d0),
      'signups_month', (select count(*) from usr where created_at >= m0),
      'signups_year',  (select count(*) from usr where created_at >= y0)),
    'range', json_build_object(
      'visitors',  (select count(distinct vid) from w),
      'visitors_prev', (select count(distinct vid) from v where at >= q0 and at < f),
      'sessions',  (select count(*) from s),
      'pageviews', (select count(*) from w),
      'new_v',     (select count(*) from (select vid from w group by vid having not exists (select 1 from visits o where o.vid = w.vid and o.at < f)) z),
      'bounced',   (select count(*) from s where pv = 1),
      'avg_sec',   (select round(avg(sec)) from s where sec > 0), 'timed', (select count(*) from s where sec > 0),
      'auto_v',    (select count(distinct vid) from v0 where auto and at >= f and at < t),
      'auto_pv',   (select count(*) from v0 where auto and at >= f and at < t),
      'signed_in', (select count(distinct user_id) from w where user_id is not null),
      'signups',   (select count(*) from usr where created_at >= f and created_at < t),
      'signups_by', (select coalesce(json_object_agg(prov, n), '{}') from (select prov, count(*) n from usr where created_at >= f and created_at < t group by 1) z),
      'paid',      (select count(*) from pay where at >= f and at < t),
      'revenue',   (select coalesce(sum(amount_egp), 0) from pay where at >= f and at < t)),
    'series', (select coalesce(json_agg(json_build_object('d', to_char(b, case when daily then 'YYYY-MM-DD' else 'YYYY-MM' end), 'v', coalesce(x.v, 0), 'pv', coalesce(x.pv, 0)) order by b), '[]')
        from generate_series(date_trunc(case when daily then 'day' else 'month' end, greatest(f, (select min(at) from visits)) at time zone tz), (t - interval '1 microsecond') at time zone tz, case when daily then interval '1 day' else interval '1 month' end) b
        left join (select date_trunc(case when daily then 'day' else 'month' end, at at time zone tz) d, count(distinct vid) v, count(*) pv from w group by 1) x on x.d = b),
    'countries', (select coalesce(json_agg(json_build_object('k', k, 'v', v, 'pv', pv) order by v desc), '[]') from (
        select cc k, count(*) v, sum(pv) pv from (select vid, coalesce((array_agg(country order by at desc) filter (where country is not null))[1], '??') cc, count(*) pv from w group by vid) z group by 1 order by 2 desc limit 30) s),
    'sources', (select coalesce(json_agg(json_build_object('k', k, 'v', v) order by v desc), '[]') from (select src k, count(*) v from s group by 1 order by 2 desc limit 15) s),
    'pages', (select coalesce(json_agg(json_build_object('k', k, 'v', v, 'pv', pv) order by pv desc), '[]') from (select path k, count(distinct vid) v, count(*) pv from w group by 1 order by 3 desc limit 20) s),
    'devices', (select coalesce(json_agg(json_build_object('k', k, 'v', v) order by v desc), '[]') from (select coalesce(device, 'unknown') k, count(distinct vid) v from w group by 1) s),
    'browsers', (select coalesce(json_agg(json_build_object('k', k, 'v', v) order by v desc), '[]') from (select coalesce(nullif(browser, ''), 'Other') k, count(distinct vid) v from w group by 1 order by 2 desc limit 8) s),
    'hours', (select coalesce(json_agg(json_build_object('h', h, 'pv', pv) order by h), '[]') from (select extract(hour from at at time zone tz)::int h, count(*) pv from w group by 1) s),
    'daily', daily, 'since', (select min(at) from visits), 'from', f, 'to', t) into r;
  return r;
end $$;


-- ---------- «مركز التحليلات»: same definitions, each series computed once instead of once per day ----------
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
  v0 as materialized (select * from visits_clean(q0, greatest(t1, now()) + interval '1 second')),
  staff as (select id from profiles where role in ('admin','support')),
  pay as (select * from payments where status = 'paid' and user_id not in (select id from staff) and coalesce(paid_at, created_at) >= q0 and coalesce(paid_at, created_at) < t1),
  vis as materialized (select v.*, date_trunc(case when daily then 'day' else 'month' end, v.at at time zone 'Africa/Cairo') b from v0 v where v.at < t1 and not v.auto),
  usr as (select id, created_at from profiles where id not in (select id from staff) and created_at >= q0 and created_at < t1),
  prog as (select * from lecture_progress where user_id not in (select id from staff) and updated_at >= q0 and updated_at < t1),
  buckets as (
    select generate_series(date_trunc(case when daily then 'day' else 'month' end, t0 at time zone 'Africa/Cairo'),
                           t1 at time zone 'Africa/Cairo', case when daily then interval '1 day' else interval '1 month' end) b),
  bk as (select case when daily then 'day' else 'month' end u),
  s_v as materialized (select b, count(distinct vid) n from vis group by 1),
  s_u as materialized (select date_trunc((select u from bk), created_at at time zone 'Africa/Cairo') b, count(*) n from usr group by 1),
  s_p as materialized (select date_trunc((select u from bk), coalesce(paid_at,created_at) at time zone 'Africa/Cairo') b, sum(amount_egp) n from pay group by 1),
  s_l as materialized (select date_trunc((select u from bk), updated_at at time zone 'Africa/Cairo') b, count(distinct user_id) n from prog group by 1),
  lst as materialized (select l.course_id, count(distinct lp.user_id) filter (where lp.updated_at >= t0 and lp.updated_at < t1) learners, count(distinct lp.user_id) learners_all,
                         count(*) filter (where lp.completed and lp.updated_at >= t0 and lp.updated_at < t1) completions, round(avg(lp.max_pct)) avg_pct
                         from lecture_progress lp join lectures l on l.id = lp.lecture_id where lp.user_id not in (select id from staff) group by 1),
  cpv as materialized (select substring(path from '^/course-(.+)\.html$') slug, vid from vis where at >= t0 and path like '/course-%' union select substring(path from '^/course\.html\?c=([^&]+)'), vid from vis where at >= t0 and path like '/course.html?c=%')
  select jsonb_build_object(
    'range', jsonb_build_object('from', t0, 'to', t1, 'daily', daily),
    'kpi', jsonb_build_object(
      'revenue',      jsonb_build_array((select coalesce(sum(amount_egp),0) from pay where coalesce(paid_at,created_at) >= t0), (select coalesce(sum(amount_egp),0) from pay where coalesce(paid_at,created_at) < t0)),
      'fees',         (select coalesce(sum(fee_egp),0) from pay where coalesce(paid_at,created_at) >= t0),
      'discounts',    (select coalesce(sum(discount_egp),0) from pay where coalesce(paid_at,created_at) >= t0),
      'orders',       jsonb_build_array((select count(*) from pay where coalesce(paid_at,created_at) >= t0), (select count(*) from pay where coalesce(paid_at,created_at) < t0)),
      'pending_orders', (select count(distinct p.user_id) from payments p where p.status = 'pending' and p.created_at >= t0 and p.created_at < t1 and p.user_id not in (select id from staff) and not exists (select 1 from payments q where q.user_id = p.user_id and q.status = 'paid' and q.created_at >= p.created_at)),
      'refunds',      (select coalesce(sum(amount_egp),0) from payments where refunded_at >= t0 and refunded_at < t1),
      'buyers',       (select count(distinct user_id) from pay where coalesce(paid_at,created_at) >= t0),
      'signups',      jsonb_build_array((select count(*) from usr where created_at >= t0), (select count(*) from usr where created_at < t0)),
      'users_total',  (select count(*) from profiles),
      'visitors',     jsonb_build_array((select count(distinct vid) from vis where at >= t0), (select count(distinct vid) from vis where at < t0)),
      'sessions',     (select count(distinct ses) from vis where at >= t0),
      'pageviews',    (select count(*) from vis where at >= t0),
      'visitors_auto', (select count(distinct v.vid) from v0 v where v.auto and v.at >= t0 and v.at < t1),
      'online',       (select count(distinct v.vid) from v0 v where v.at > now() - interval '5 minutes' and not v.auto),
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
      'emails_queued',(select count(*) from email_outbox where status in ('pending', 'sending') and (send_after is null or send_after <= now())),
      'emails_failed',(select count(*) from email_outbox where status = 'failed' and created_at >= t0 and created_at < t1 and coalesce(last_error,'') not like 'skipped:%')
    ),
    'series', (select coalesce(jsonb_agg(jsonb_build_object(
        'd', to_char(b, case when daily then 'YYYY-MM-DD' else 'YYYY-MM' end),
        'visitors', coalesce((select x.n from s_v x where x.b = buckets.b), 0),
        'signups',  coalesce((select x.n from s_u x where x.b = buckets.b), 0),
        'revenue',  coalesce((select x.n from s_p x where x.b = buckets.b), 0),
        'learners', coalesce((select x.n from s_l x where x.b = buckets.b), 0)
      ) order by b), '[]'::jsonb) from buckets),
    'funnel', jsonb_build_object(
      'visitors', (select count(distinct vid) from vis where at >= t0),
      'course_viewers', (select count(distinct vid) from vis where at >= t0 and (path like '/course%' or path like '/courses%' or path like '/interactive%')),
      'pricing_viewers', (select count(distinct vid) from vis where at >= t0 and path like '/pricing%'),
      'signups', (select count(*) from usr where created_at >= t0),
      'checkout', (select count(distinct user_id) from payments where created_at >= t0 and created_at < t1 and user_id not in (select id from staff)),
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
          coalesce(lst.learners, 0) learners,
          coalesce(lst.learners_all, 0) learners_all,
          coalesce(lst.completions, 0) completions,
          lst.avg_pct,
          (select count(*) from certificates ct where ct.course_id = c.id) certs,
          (select count(*) from enrollments e where e.course_id = c.id) enrolled,
          (select count(*) from cpv where cpv.slug = c.slug) page_visitors,
          (select coalesce(sum(p.amount_egp),0) from pay p where p.course_id = c.id and coalesce(p.paid_at,p.created_at) >= t0) revenue
        from courses c left join lst on lst.course_id = c.id where c.status in ('published','review')) x),
    'sources', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select src k, count(distinct ses) v,
        count(distinct user_id) filter (where user_id is not null) users from vis where at >= t0 group by 1 order by 2 desc limit 12) x),
    'countries', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select coalesce(country,'??') k, count(distinct vid) v from vis where at >= t0 group by 1 order by 2 desc limit 12) x),
    'devices', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select coalesce(device,'unknown') k, count(distinct vid) v from vis where at >= t0 group by 1) x),
    'pages', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select path k, count(*) v, count(distinct vid) u from vis where at >= t0 group by 1 order by 2 desc limit 12) x),
    'hours', (select coalesce(jsonb_agg(x order by x.h), '[]') from (select extract(hour from at at time zone 'Africa/Cairo')::int h, count(*) v from vis where at >= t0 group by 1) x),
    'weekdays', (select coalesce(jsonb_agg(x order by x.w), '[]') from (select extract(dow from at at time zone 'Africa/Cairo')::int w, count(distinct vid) v from vis where at >= t0 group by 1) x),
    'signup_countries', (select coalesce(jsonb_agg(x order by x.v desc), '[]') from (select coalesce(nullif(p.country,''),'—') k, count(*) v from profiles p where p.created_at >= t0 and p.created_at < t1 group by 1 order by 2 desc limit 10) x),
    'reactivation', (select jsonb_build_object('total', count(*), 'queued', count(*) filter (where status='queued'), 'sent', count(*) filter (where sent_at is not null),
        'activated', count(*) filter (where status='activated'), 'activated_after', count(*) filter (where status='activated' and sent_at is not null), 'unsubscribed', count(*) filter (where status='unsubscribed'),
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

-- ---------- finance_data: visitors without machines ----------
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
  vis as (select date_trunc('month', at at time zone tz)::date ms, count(distinct vid) visitors from visits v where at >= v_from::timestamp at time zone tz and not exists (select 1 from visit_autos(v_from::timestamp at time zone tz, now()) a where a.vid = v.vid) group by 1),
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

-- ---------- ad_campaign_report_core: visitors without machines ----------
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

  with au as materialized (select a.vid from visit_autos(f, greatest(t, now())) a),   -- ad-review robots are not ad visitors
  cv as (
    select v.* from visits v
    where not exists (select 1 from au where au.vid = v.vid) and v.at >= f and v.at <= least(t, coalesce(c.ends_at, t))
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
        'visitors', (select count(distinct v.vid) from visits v where v.at >= f and v.at <= t and not exists (select 1 from au where au.vid = v.vid)),
        'purchases', (select count(*) from payments where status::text = 'paid' and coalesce(paid_at, created_at) >= f and coalesce(paid_at, created_at) <= t),
        'revenue', (select coalesce(sum(amount_egp), 0) from payments where status::text = 'paid' and coalesce(paid_at, created_at) >= f and coalesce(paid_at, created_at) <= t)),
    'offer', case when v_plan is not null then (select jsonb_build_object('code', code, 'name', name, 'price', price_egp, 'sale_ends', sale_ends) from plans where id = v_plan) end
  ) into out;
  return out;
end $function$
;
