-- Admin → «الحسابات»: monthly P&L, growth, subscriptions, cash vs earned revenue, unit economics, and the inputs the
-- page needs to flag problems. Months are Cairo calendar months. Staff and excluded (test) accounts are left out.
-- Other operating expenses (ads, tools, salaries…) and monthly targets are entered by the admin on the page.

create table if not exists public.finance_expenses (
  id uuid primary key default gen_random_uuid(),
  month date not null check (month = date_trunc('month', month)::date),
  category text not null check (length(category) between 1 and 60),
  amount_egp numeric(12,2) not null check (amount_egp >= 0),
  note text not null default '' check (length(note) <= 200),
  recurring boolean not null default false,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists finance_expenses_month on public.finance_expenses (month);

create table if not exists public.finance_targets (
  month date primary key check (month = date_trunc('month', month)::date),
  revenue_egp numeric(12,2) check (revenue_egp >= 0),
  subs int check (subs >= 0),
  updated_at timestamptz not null default now()
);

alter table public.finance_expenses enable row level security;
alter table public.finance_targets enable row level security;
do $do$ begin
  if not exists (select 1 from pg_policies where tablename = 'finance_expenses' and policyname = 'finance_expenses_admin') then
    create policy finance_expenses_admin on public.finance_expenses for all to authenticated using (is_admin()) with check (is_admin());
  end if;
  if not exists (select 1 from pg_policies where tablename = 'finance_targets' and policyname = 'finance_targets_admin') then
    create policy finance_targets_admin on public.finance_targets for all to authenticated using (is_admin()) with check (is_admin());
  end if;
end $do$;
grant select, insert, update, delete on public.finance_expenses, public.finance_targets to authenticated;

create or replace function public.admin_finance(p_months int default 12)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  tz constant text := 'Africa/Cairo';
  v_now timestamp := now() at time zone tz;
  v_cur date := date_trunc('month', v_now)::date;
  v_first date; v_from date; v_pct numeric; r jsonb;
begin
  if not is_admin() then raise exception 'admin only'; end if;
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
  v_from := greatest(v_first, (v_cur - make_interval(months => greatest(least(coalesce(p_months, 12), 36), 2) - 1))::date);

  create temp table _m on commit drop as
    select g::date ms, (g + interval '1 month')::date me from generate_series(v_from, v_cur, interval '1 month') g;

  -- first paid subscription per user = new customer; later ones = renewals / upgrades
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
  -- straight-line revenue: a plan of N months is earned 1/N per month from the month it was paid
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
  -- open month without closed earnings: estimate the instructors' share like close_month does
  est as (
    select v_cur ms, round(coalesce((select sum(sub_cash) from pay where ms = v_cur), 0) * v_pct / 100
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
    -- daily cash for this month and the previous one (pace chart)
    'days', (select coalesce(jsonb_agg(jsonb_build_object('d', to_char(d, 'YYYY-MM-DD'), 'v', v, 'n', n, 's', s) order by d), '[]') from (
              select date_trunc('day', paid)::date d, sum(amt) v, count(*) n, count(*) filter (where purpose = 'subscription') s
                from _p where status in ('paid', 'refunded') and paid >= (v_cur - interval '1 month') group by 1) x),
    -- money already collected for months still to come (straight-line), i.e. what we still owe in service
    'deferred', (select round(coalesce(sum(p.amt - p.amt / p.dur * least(p.dur, (extract(year from age(v_cur, date_trunc('month', p.paid)::date)) * 12
                        + extract(month from age(v_cur, date_trunc('month', p.paid)::date)))::int + 1)), 0), 2)
                   from _p p where p.status = 'paid' and p.paid is not null and p.refunded is null),
    -- subscriptions ending in the next 30 days, and how many of those people already renewed
    'expiring', (select jsonb_build_object('n', count(*), 'v', coalesce(sum(coalesce(py.amount_egp, 0) / greatest(coalesce(pl.duration_months, 1), 1)), 0))
                   from subscriptions s join auth.users u on u.id = s.user_id left join plans pl on pl.id = s.plan_id left join payments py on py.id = s.payment_id
                  where s.ends_at between now() and now() + interval '30 days' and coalesce(s.status, 'active') = 'active' and not is_excluded_email(u.email)
                    and not exists (select 1 from subscriptions t where t.user_id = s.user_id and t.starts_at >= s.ends_at - interval '1 day')),
    'repeat', (select jsonb_build_object('customers', count(*), 'repeat', count(*) filter (where n > 1))
                 from (select user_id, count(*) n from _p where status = 'paid' and purpose = 'subscription' group by 1) x)
  );
end $$;
revoke all on function public.admin_finance(int) from public, anon;
grant execute on function public.admin_finance(int) to authenticated;
