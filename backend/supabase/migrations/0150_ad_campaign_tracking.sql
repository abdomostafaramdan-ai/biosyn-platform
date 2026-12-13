-- Conversion ad tracking (admin → «الحملات الإعلانية»).
-- 1) visits keep the campaign / ad / medium of the session (utm_campaign, utm_content = Meta ad name, utm_medium)
-- 2) ad_campaigns: one row per campaign we run, matched to visits by utm_campaign (or, for traffic tagged only with
--    a source before this existed, by source inside the campaign dates)
-- 3) ad_spend: daily spend per campaign (typed in, or pulled from the Meta Ads API by the ads-agent function)
-- 4) ad_campaign_report(): the whole funnel for one campaign: visitors -> sign-ups -> checkouts -> purchases,
--    revenue, CPA / ROAS, by day, by ad, by device / country / landing page. Attribution: a buyer counts for the
--    campaign when the same browser (vid) came from the campaign before they paid, within the attribution window.
-- 5) ad_agent_reports: the AI agent's written reports (ads-agent function, daily cron + "analyse now").

-- 1) visits
alter table public.visits add column if not exists utm_campaign text;
alter table public.visits add column if not exists utm_content  text;
alter table public.visits add column if not exists utm_medium   text;
alter table public.visits add column if not exists fbclid       boolean not null default false;
create index if not exists visits_cmp_at_idx on public.visits (lower(utm_campaign), at) where utm_campaign is not null;
create index if not exists visits_src_at_idx on public.visits (source, at);

create or replace function public.track_visit(p jsonb)
returns void language plpgsql security definer set search_path to 'public' as $function$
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
end $function$;

-- 2) campaigns
create table if not exists public.ad_campaigns (
  id               uuid primary key default gen_random_uuid(),
  name             text not null,
  platform         text not null default 'meta',            -- meta | google | tiktok | other
  utm_source       text not null default 'meta',            -- matches visits.source
  utm_campaign     text,                                    -- matches visits.utm_campaign (case-insensitive)
  source_fallback  boolean not null default false,          -- also count visits with this source but no utm_campaign
  plan_code        text,                                    -- the offer being sold (plans.code), optional
  objective        text not null default 'sales',           -- sales | leads | messages
  starts_at        timestamptz not null default now(),
  ends_at          timestamptz,
  daily_budget     numeric(12,2),
  target_cpa       numeric(12,2),
  break_even_cpa   numeric(12,2),
  attribution_days int not null default 7 check (attribution_days between 1 and 60),
  target_countries text[],                                  -- e.g. {EG}; visits from elsewhere (Meta's ad review servers) are counted apart
  meta_campaign_id text,                                    -- for the Meta Ads API spend pull
  status           text not null default 'active' check (status in ('draft','active','paused','ended')),
  notes            text,
  created_at       timestamptz not null default now()
);
alter table public.ad_campaigns enable row level security;
create policy adc_staff on public.ad_campaigns for all to authenticated using (is_staff()) with check (is_staff());

create table if not exists public.ad_spend (
  campaign_id  uuid not null references public.ad_campaigns(id) on delete cascade,
  day          date not null,
  spend        numeric(12,2) not null default 0 check (spend >= 0),
  impressions  int,
  clicks       int,
  source       text not null default 'manual',              -- manual | meta_api
  updated_at   timestamptz not null default now(),
  primary key (campaign_id, day)
);
alter table public.ad_spend enable row level security;
create policy ads_staff on public.ad_spend for all to authenticated using (is_staff()) with check (is_staff());

create table if not exists public.ad_agent_reports (
  id           uuid primary key default gen_random_uuid(),
  campaign_id  uuid references public.ad_campaigns(id) on delete cascade,
  created_at   timestamptz not null default now(),
  trigger      text not null default 'cron',                -- cron | manual
  metrics      jsonb,
  report       text,                                        -- markdown, Arabic
  model        text,
  error        text
);
create index if not exists ad_agent_reports_c_idx on public.ad_agent_reports (campaign_id, created_at desc);
alter table public.ad_agent_reports enable row level security;
create policy adr_staff_read on public.ad_agent_reports for select to authenticated using (is_staff());

-- 4) the report (no permission check: called by the staff wrapper below and by the agent with the service role)
create or replace function public.ad_campaign_report_core(p_id uuid, p_from timestamptz default null, p_to timestamptz default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  c ad_campaigns%rowtype; tz text := 'Africa/Cairo'; f timestamptz; t timestamptz; v_plan uuid; out jsonb;
begin
  select * into c from ad_campaigns where id = p_id;
  if not found then return null; end if;
  f := greatest(coalesce(p_from, c.starts_at), c.starts_at);
  t := least(coalesce(p_to, now()), coalesce(c.ends_at + make_interval(days => c.attribution_days), now()), now());
  select id into v_plan from plans where code = c.plan_code;

  with cv as (                     -- every page view that belongs to the campaign
    select v.* from visits v
    where v.at >= f and v.at <= least(t, coalesce(c.ends_at, t))
      and ( (c.utm_campaign is not null and lower(v.utm_campaign) = lower(c.utm_campaign))
         or (c.source_fallback and v.utm_campaign is null and v.source = lower(c.utm_source)) )
  ),
  vids_all as (                    -- one row per browser: first touch, the ad / device / country / landing of that touch
    select vid, min(at) first_at,
           (array_agg(coalesce(nullif(utm_content, ''), '(بدون اسم إعلان)') order by at))[1] ad,
           (array_agg(coalesce(device, 'unknown') order by at))[1] dev,
           (array_agg(coalesce(country, '??') order by at))[1] cc,
           (array_agg(path order by at))[1] landing,
           count(*) pv, count(distinct sid) ses
    from cv group by vid
  ),
  vids as (select * from vids_all where c.target_countries is null or cardinality(c.target_countries) = 0 or cc = any(c.target_countries) or cc = '??'),
  vu as (                          -- browser -> account (any signed-in visit of the same browser)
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
    'site', jsonb_build_object(            -- the whole site in the same period, for comparison
        'visitors', (select count(distinct vid) from visits where at >= f and at <= t),
        'purchases', (select count(*) from payments where status::text = 'paid' and coalesce(paid_at, created_at) >= f and coalesce(paid_at, created_at) <= t),
        'revenue', (select coalesce(sum(amount_egp), 0) from payments where status::text = 'paid' and coalesce(paid_at, created_at) >= f and coalesce(paid_at, created_at) <= t)),
    'offer', case when v_plan is not null then (select jsonb_build_object('code', code, 'name', name, 'price', price_egp, 'sale_ends', sale_ends) from plans where id = v_plan) end
  ) into out;
  return out;
end $$;
revoke all on function public.ad_campaign_report_core(uuid, timestamptz, timestamptz) from public, anon, authenticated;

create or replace function public.ad_campaign_report(p_id uuid, p_from timestamptz default null, p_to timestamptz default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not is_staff() then raise exception 'not allowed'; end if;
  return ad_campaign_report_core(p_id, p_from, p_to);
end $$;
revoke all on function public.ad_campaign_report(uuid, timestamptz, timestamptz) from public, anon;
grant execute on function public.ad_campaign_report(uuid, timestamptz, timestamptz) to authenticated;

-- campaign list with a one-line summary each
create or replace function public.ad_campaigns_overview()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not is_staff() then raise exception 'not allowed'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('c', to_jsonb(c), 'kpi', ad_campaign_report_core(c.id)->'kpi',
            'last_report', (select jsonb_build_object('at', created_at, 'error', error) from ad_agent_reports r where r.campaign_id = c.id order by created_at desc limit 1))
          order by (c.status = 'active') desc, c.starts_at desc), '[]') from ad_campaigns c);
end $$;
revoke all on function public.ad_campaigns_overview() from public, anon;
grant execute on function public.ad_campaigns_overview() to authenticated;
