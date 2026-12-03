-- LabX (labx.biosyneg.com): usage log + admin dashboard data + AI search settings.
-- The LabX pages call labx_log() (anon) for visits, NCBI/PubMed searches, AI questions and docking runs.
-- Admin → «LabX» reads labx_admin_stats(); the labx-ai edge function reads the AI settings below.
create table if not exists public.labx_events (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  kind text not null check (kind in ('visit', 'search', 'ai', 'analysis', 'open')),
  db text not null default '',
  q text not null default '',
  n int,
  lang text not null default 'ar',
  page text not null default '',
  sid text not null default '',
  ref text not null default '',
  ms int
);
create index if not exists labx_events_at on public.labx_events (at desc);
create index if not exists labx_events_kind_at on public.labx_events (kind, at desc);
alter table public.labx_events enable row level security;
do $do$ begin
  if not exists (select 1 from pg_policies where tablename = 'labx_events' and policyname = 'labx_events_admin') then
    create policy labx_events_admin on public.labx_events for select to authenticated using (is_admin());
  end if;
end $do$;

insert into app_settings (key, value) values ('labx_ai_enabled', 'true'), ('labx_ai_daily_limit', '20'), ('labx_ai_global_limit', '600')
on conflict (key) do nothing;

create or replace function public.labx_log(p_kind text, p_db text default '', p_q text default '', p_n int default null,
  p_lang text default 'ar', p_page text default '', p_sid text default '', p_ref text default '', p_ms int default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_ip text := split_part(coalesce(current_setting('request.headers', true)::json->>'x-forwarded-for', 'na'), ',', 1);
begin
  if p_kind not in ('visit', 'search', 'open', 'analysis') then return; end if;   -- 'ai' is written by the edge function only
  if not chat_hit('lx:' || v_ip, 800) then return; end if;
  insert into labx_events (kind, db, q, n, lang, page, sid, ref, ms)
  values (p_kind, left(coalesce(p_db, ''), 24), left(btrim(coalesce(p_q, '')), 300), p_n,
          case when p_lang = 'en' then 'en' else 'ar' end, left(coalesce(p_page, ''), 60), left(coalesce(p_sid, ''), 40),
          left(lower(coalesce(p_ref, '')), 80), p_ms);
end $$;
revoke all on function public.labx_log(text, text, text, int, text, text, text, text, int) from public;
grant execute on function public.labx_log(text, text, text, int, text, text, text, text, int) to anon, authenticated;

create or replace function public.labx_admin_stats(p_days int default 30)
returns json language plpgsql stable security definer set search_path = public as $$
declare v_from timestamptz; v_prev timestamptz; v_days int := greatest(1, least(coalesce(p_days, 30), 365)); r json;
begin
  if not is_admin() then raise exception 'admin only'; end if;
  v_from := date_trunc('day', now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo' - (v_days - 1) * interval '1 day';
  v_prev := v_from - v_days * interval '1 day';
  select json_build_object(
    'days', v_days,
    'kpi', (select json_build_object(
        'visitors', count(distinct sid) filter (where kind = 'visit' and at >= v_from),
        'visitors_prev', count(distinct sid) filter (where kind = 'visit' and at >= v_prev and at < v_from),
        'views', count(*) filter (where kind = 'visit' and at >= v_from),
        'searches', count(*) filter (where kind = 'search' and at >= v_from),
        'searches_prev', count(*) filter (where kind = 'search' and at >= v_prev and at < v_from),
        'ai', count(*) filter (where kind = 'ai' and at >= v_from),
        'ai_prev', count(*) filter (where kind = 'ai' and at >= v_prev and at < v_from),
        'ai_failed', count(*) filter (where kind = 'ai' and at >= v_from and coalesce(n, 0) = 0),
        'analyses', count(*) filter (where kind = 'analysis' and at >= v_from),
        'analyses_prev', count(*) filter (where kind = 'analysis' and at >= v_prev and at < v_from),
        'opens', count(*) filter (where kind = 'open' and at >= v_from),
        'zero', count(*) filter (where kind = 'search' and at >= v_from and n = 0),
        'today_visitors', count(distinct sid) filter (where kind = 'visit' and at >= date_trunc('day', now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo'),
        'online', count(distinct sid) filter (where at > now() - interval '5 minutes'),
        'avg_ai_ms', round(avg(ms) filter (where kind = 'ai' and at >= v_from and n > 0)))
      from labx_events where at >= v_prev),
    'series', (select coalesce(json_agg(json_build_object('d', d::date, 'visitors', vi, 'searches', se, 'ai', ai, 'analyses', an) order by d), '[]')
      from (select g.d,
              (select count(distinct sid) from labx_events e where e.kind = 'visit' and (e.at at time zone 'Africa/Cairo')::date = g.d::date) vi,
              (select count(*) from labx_events e where e.kind = 'search' and (e.at at time zone 'Africa/Cairo')::date = g.d::date) se,
              (select count(*) from labx_events e where e.kind = 'ai' and (e.at at time zone 'Africa/Cairo')::date = g.d::date) ai,
              (select count(*) from labx_events e where e.kind = 'analysis' and (e.at at time zone 'Africa/Cairo')::date = g.d::date) an
            from generate_series((v_from at time zone 'Africa/Cairo')::date, (now() at time zone 'Africa/Cairo')::date, interval '1 day') g(d)) s),
    'top', (select coalesce(json_agg(t), '[]') from (
      select lower(q) q, count(*) c, round(avg(n)) avg_n, max(at) last from labx_events
      where kind = 'search' and at >= v_from and q <> '' group by lower(q) order by c desc, last desc limit 15) t),
    'zero_q', (select coalesce(json_agg(t), '[]') from (
      select lower(q) q, db, count(*) c from labx_events
      where kind = 'search' and at >= v_from and n = 0 and q <> '' group by lower(q), db order by c desc limit 10) t),
    'dbs', (select coalesce(json_agg(t), '[]') from (
      select db, count(*) c from labx_events where kind = 'search' and at >= v_from group by db order by c desc) t),
    'langs', (select coalesce(json_agg(t), '[]') from (
      select lang, count(distinct sid) c from labx_events where kind = 'visit' and at >= v_from group by lang order by c desc) t),
    'pages', (select coalesce(json_agg(t), '[]') from (
      select page, count(*) c from labx_events where kind = 'visit' and at >= v_from group by page order by c desc limit 8) t),
    'refs', (select coalesce(json_agg(t), '[]') from (
      select coalesce(nullif(ref, ''), 'direct') ref, count(distinct sid) c from labx_events
      where kind = 'visit' and at >= v_from group by 1 order by c desc limit 8) t),
    'ai_recent', (select coalesce(json_agg(t), '[]') from (
      select q, n, ms, lang, at from labx_events where kind = 'ai' and at >= v_from order by at desc limit 15) t),
    'pdbs', (select coalesce(json_agg(t), '[]') from (
      select upper(q) q, count(*) c, sum(coalesce(n, 0)) compounds from labx_events
      where kind = 'analysis' and at >= v_from and q <> '' group by upper(q) order by c desc limit 10) t),
    'recent', (select coalesce(json_agg(t), '[]') from (
      select kind, db, q, n, lang, at from labx_events where kind <> 'visit' order by at desc limit 25) t),
    'settings', json_build_object(
      'ai_enabled', coalesce((select value from app_settings where key = 'labx_ai_enabled'), 'true') = 'true',
      'ai_daily_limit', coalesce((select value from app_settings where key = 'labx_ai_daily_limit'), '20')::int,
      'ai_global_limit', coalesce((select value from app_settings where key = 'labx_ai_global_limit'), '600')::int,
      'ai_used_today', coalesce((select n from chat_usage where key = 'lxai:all' and day = current_date), 0))
  ) into r;
  return r;
end $$;
revoke all on function public.labx_admin_stats(int) from public, anon;
grant execute on function public.labx_admin_stats(int) to authenticated;

create or replace function public.labx_admin_settings(p_ai_enabled boolean, p_daily int, p_global int)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'admin only'; end if;
  insert into app_settings (key, value) values
    ('labx_ai_enabled', case when p_ai_enabled then 'true' else 'false' end),
    ('labx_ai_daily_limit', greatest(1, least(coalesce(p_daily, 20), 500))::text),
    ('labx_ai_global_limit', greatest(10, least(coalesce(p_global, 600), 20000))::text)
  on conflict (key) do update set value = excluded.value;
end $$;
revoke all on function public.labx_admin_settings(boolean, int, int) from public, anon;
grant execute on function public.labx_admin_settings(boolean, int, int) to authenticated;

-- edge function helper (service role): AI quota per visitor + global, and logging the AI question
create or replace function public.labx_ai_gate(p_key text)
returns text language plpgsql security definer set search_path = public as $$
declare v_on text; v_day int; v_all int;
begin
  select value into v_on from app_settings where key = 'labx_ai_enabled';
  if coalesce(v_on, 'true') <> 'true' then return 'off'; end if;
  v_day := coalesce((select value from app_settings where key = 'labx_ai_daily_limit'), '20')::int;
  v_all := coalesce((select value from app_settings where key = 'labx_ai_global_limit'), '600')::int;
  if not chat_hit('lxai:' || p_key, v_day) then return 'limit'; end if;
  if not chat_hit('lxai:all', v_all) then return 'global'; end if;
  return 'ok';
end $$;
revoke all on function public.labx_ai_gate(text) from public, anon, authenticated;

create or replace function public.labx_ai_log(p_q text, p_n int, p_lang text, p_ms int, p_sid text)
returns void language sql security definer set search_path = public as $$
  insert into labx_events (kind, q, n, lang, ms, sid, db) values ('ai', left(btrim(coalesce(p_q, '')), 300), p_n,
    case when p_lang = 'en' then 'en' else 'ar' end, p_ms, left(coalesce(p_sid, ''), 40), 'pubmed');
$$;
revoke all on function public.labx_ai_log(text, int, text, int, text) from public, anon, authenticated;
