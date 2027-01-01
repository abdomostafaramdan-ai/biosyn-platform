-- The source name is worked out once per distinct (source, referrer) pair instead of once per visit: same result, several times faster.
create or replace function public.visit_autos(p_from timestamptz, p_to timestamptz)
returns table(vid text) language sql stable security definer set search_path to 'public' as $$
  with m as materialized (select d.source, d.ref_host, visit_src(d.source, nullif(d.ref_host, '')) s from (select distinct source, coalesce(ref_host, '') ref_host from visits) d),
  seen as (select distinct v.vid from visits v where v.at >= p_from and v.at < p_to),
  b as (
    select v.vid, bool_or(v.user_id is not null) u, bool_or(v.act and coalesce(v.eng_ms, 0) >= 5000) eng, max(v.at) - min(v.at) span,
           bool_or(coalesce(v.country, '') in ('EG','SA','AE','JO','IQ','LY','SD','YE','SY','PS','LB','KW','QA','OM','BH','DZ','MA','TN','MR')) near,
           bool_and(coalesce(v.os, 'Other') = 'Other' and coalesce(v.browser, 'Other') = 'Other') nobrowser,
           bool_or(m.s in ('google','bing','yahoo','duckduckgo','linkedin','instagram','x','tiktok','youtube','whatsapp','telegram','reddit','chatgpt','perplexity','claude','gemini','copilot','deepseek')) organic
      from visits v join seen using (vid) join m on m.source = v.source and m.ref_host = coalesce(v.ref_host, '') group by v.vid)
  select b.vid from b where not u and not eng and not near and span < interval '60 seconds' and (nobrowser or not organic);
$$;

create or replace function public.visits_clean(p_from timestamptz, p_to timestamptz)
returns table(at timestamptz, vid text, ses text, src text, user_id uuid, path text, country text, device text, browser text, eng_ms int, auto boolean)
language sql stable security definer set search_path to 'public' as $$
  with m as materialized (select d.source, d.ref_host, visit_src(d.source, nullif(d.ref_host, '')) s from (select distinct source, coalesce(ref_host, '') ref_host from visits) d),
  a as materialized (select x.vid from visit_autos(p_from, p_to) x),
  r as (select v.*, m.s, lag(v.sid) over w psid, lag(v.at) over w pat from visits v join m on m.source = v.source and m.ref_host = coalesce(v.ref_host, '') where v.at >= p_from - interval '1 day' and v.at < p_to window w as (partition by v.vid order by v.at, v.id)),
  n as (select r.*, sum(case when r.psid is null or (r.sid <> r.psid and not (r.s = 'internal' and r.at - r.pat < interval '30 minutes')) then 1 else 0 end) over (partition by r.vid order by r.at, r.id) k from r),
  f as (select n.*, first_value(n.s) over (partition by n.vid, n.k order by n.at, n.id) s0 from n)
  select f.at, f.vid, f.vid || '#' || f.k, case when f.s0 = 'internal' then 'direct' else f.s0 end, f.user_id, f.path, f.country, f.device, f.browser, f.eng_ms, a.vid is not null
    from f left join a on a.vid = f.vid where f.at >= p_from;
$$;
