-- campaign_analytics() took 8.2 s with 45,000 recipients, over the 8 s limit of the API role, so the page showed dashes.
-- Same numbers, one pass per table.
create or replace function public.campaign_analytics()
returns table(id uuid, name text, status text, audience text, total integer, sent bigint, opened bigint, clicked bigint, new_accounts bigint, purchases bigint, revenue numeric, unsubscribed bigint, started_at timestamptz)
language sql stable security definer set search_path = public as $function$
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
$function$;

-- «عملاء فواتيرك» as an audience of its own
do $m$ declare s text := pg_get_functiondef('public.campaign_audience(text)'::regprocedure); a text := '    union all select n.email, coalesce(p.full_name, '''')'; begin
  if s like '%''fawaterk''%' then return; end if;
  if position(a in s) = 0 then raise exception 'anchor missing'; end if;
  execute replace(s, a, '    union all select lower(btrim(l.email)), l.full_name, l.user_id from legacy_users l where p_audience = ''fawaterk'' and l.source = ''fawaterk'' and l.status in (''queued'',''sent'')' || E'\n' || a); end $m$;
