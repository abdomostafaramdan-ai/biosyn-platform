-- Instructor pool: multi-month plans are spread over their months (like Udemy: "a prorated portion of each
-- subscriber's annual total is added to the instructor revenue pool each month").
--   * monthly plan: whole amount in the month it was paid (unchanged)
--   * N-month plan paid on/after 2026-12-01: amount / N added to each of the N calendar months starting with
--     the month the subscription starts (stacked purchases start after the current period ends)
--   * payments before 2026-12-01 keep the old rule (whole amount in the paid month): those months are already
--     closed and paid, so nothing is counted twice.

create or replace function public.pool_income(p_month date)
returns numeric language sql stable security definer set search_path to 'public' as $$
  with pay as (
    select p.amount_egp, p.paid_at, greatest(coalesce(pl.duration_months, 1), 1) as dm,
           date_trunc('month', coalesce((select min(s.starts_at) from subscriptions s where s.payment_id = p.id), p.paid_at))::date as sm
      from payments p left join plans pl on pl.id = p.plan_id
     where p.purpose = 'subscription' and p.status = 'paid')
  select coalesce(sum(
           case when paid_at < '2026-12-01' or dm = 1
                  then case when date_trunc('month', paid_at)::date = p_month then amount_egp else 0 end
                when p_month >= sm and p_month < (sm + make_interval(months => dm))::date
                  then amount_egp / dm
                else 0 end), 0)
    from pay;
$$;
revoke all on function public.pool_income(date) from public, anon;
grant execute on function public.pool_income(date) to authenticated;

-- money already received that belongs to future months, and the instructors' share of it (for the finance page)
create or replace function public.admin_pool_reserve()
returns json language plpgsql stable security definer set search_path to 'public' as $$
declare cur date := date_trunc('month', now())::date; pct numeric; out json;
begin
  if not (is_admin() or is_staff()) then raise exception 'admin only'; end if;
  pct := coalesce((select instructor_pct from month_pools order by month desc limit 1), 30);
  select json_build_object(
    'pct', pct,
    'this_month', round(pool_income(cur), 2),
    'future', round(coalesce(sum(v), 0), 2),
    'reserve', round(coalesce(sum(v), 0) * pct / 100, 2),
    'months', coalesce(json_agg(json_build_object('month', m, 'income', round(v, 2)) order by m) filter (where v > 0), '[]'))
    into out
    from (select m::date as m, pool_income(m::date) as v
            from generate_series(cur + interval '1 month', cur + interval '36 months', interval '1 month') m) x;
  return out;
end $$;
revoke all on function public.admin_pool_reserve() from public, anon;
grant execute on function public.admin_pool_reserve() to authenticated;

create or replace function public.close_month(p_month date)
 returns void language plpgsql security definer set search_path to 'public' as $function$
declare v_income numeric; v_total bigint; v_secs numeric; v_pct numeric; v_rate numeric;
begin
  if auth.uid() is not null and not is_admin() then raise exception 'admin only'; end if;
  v_income := pool_income(p_month);
  select count(*) into v_total from course_views cv join courses c on c.id = cv.course_id
    where cv.month = p_month and c.kind = 'recorded';
  select coalesce((select instructor_pct from month_pools order by month desc limit 1), 30) into v_pct;

  if not payout_by_minutes(p_month) then
    insert into month_pools (month, subscription_income, total_views, instructor_pct)
    values (p_month, v_income, v_total, v_pct) on conflict (month) do nothing;
    v_rate := case when v_total > 0 then v_income / v_total else 0 end;
    insert into earnings (instructor_id, month, instructor_views, amount_egp, promo_egp, promo_count)
    select x.iid, p_month, count(*),
           round(v_rate * sum(x.pct) / 100, 2),
           round(v_rate * sum(greatest(x.pct - v_pct, 0)) / 100, 2),
           count(*) filter (where x.pct > v_pct)::int
      from (select c.instructor_id iid, coalesce(promo_view_pct(cv.user_id, c.instructor_id, p_month), v_pct) pct
              from course_views cv join courses c on c.id = cv.course_id
             where cv.month = p_month and c.kind = 'recorded' and c.instructor_id is not null) x
     group by x.iid
    on conflict (instructor_id, month) do nothing;
    return;
  end if;

  select coalesce(sum(cw.seconds), 0) into v_secs from course_watch cw join courses c on c.id = cw.course_id
   where cw.month = p_month and c.kind = 'recorded';
  insert into month_pools (month, subscription_income, total_views, instructor_pct, total_seconds)
  values (p_month, v_income, v_total, v_pct, v_secs) on conflict (month) do nothing;
  v_rate := case when v_secs > 0 then v_income / v_secs else 0 end;
  insert into earnings (instructor_id, month, instructor_views, watch_seconds, amount_egp, promo_egp, promo_count)
  select x.iid, p_month,
         (select count(*) from course_views cv join courses c2 on c2.id = cv.course_id
           where cv.month = p_month and c2.kind = 'recorded' and c2.instructor_id = x.iid),
         round(sum(x.secs), 2),
         round(v_rate * sum(x.secs * x.pct) / 100, 2),
         round(v_rate * sum(x.secs * greatest(x.pct - v_pct, 0)) / 100, 2),
         count(distinct x.uid) filter (where x.pct > v_pct)::int
    from (select c.instructor_id iid, cw.user_id uid, cw.seconds secs,
                 coalesce(promo_view_pct(cw.user_id, c.instructor_id, p_month), v_pct) pct
            from course_watch cw join courses c on c.id = cw.course_id
           where cw.month = p_month and c.kind = 'recorded' and c.instructor_id is not null) x
   group by x.iid
  on conflict (instructor_id, month) do nothing;
end $function$;

-- the admin's live "expected this month" figure uses the same income rule
do $$ declare d text := pg_get_functiondef('public.course_stats'::regproc);
begin
  d := regexp_replace(d, '\(select coalesce\(sum\(p\.amount_egp\), 0\) from payments p, m\s+where p\.purpose = ''subscription'' and p\.status = ''paid'' and date_trunc\(''month'', p\.paid_at\)::date = m\.month\) as income',
                      '(select pool_income(m.month) from m) as income');
  if position('pool_income' in d) = 0 then raise exception 'course_stats: income expression not found'; end if;
  execute d;
end $$;
