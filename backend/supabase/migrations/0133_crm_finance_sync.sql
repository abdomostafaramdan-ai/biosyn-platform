-- CRM gets the same «الحسابات» analysis as the admin page:
--   * finance_data(): the body of admin_finance() without the admin check (service use only); admin_finance() wraps it.
--   * crm_finance(): pushes the snapshot to the CRM (event "finance") when it changes; cron every 10 minutes.
--   * operating expenses entered on the platform page become CRM expenses (pe-fx-<id>), deleted with them.
do $do$
declare d text;
begin
  d := pg_get_functiondef('public.admin_finance(int)'::regprocedure);
  d := replace(d, 'public.admin_finance(', 'public.finance_data(');
  d := replace(d, $x$if not is_admin() then raise exception 'admin only'; end if;$x$, '');
  execute d;
end $do$;
revoke all on function public.finance_data(int) from public, anon, authenticated;

create or replace function public.admin_finance(p_months int default 12)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'admin only'; end if;
  return finance_data(p_months);
end $$;
revoke all on function public.admin_finance(int) from public, anon;
grant execute on function public.admin_finance(int) to authenticated;

create or replace function public.crm_finance()
returns void language plpgsql security definer set search_path = public as $$
declare m jsonb := finance_data(12) - 'at';
begin
  insert into crm_outbox (dedupe_key, kind, payload)
  values ('finance:' || md5(m::text), 'order', jsonb_build_object('id', 'finance', 'biosyn_event', 'finance',
          'data', m || jsonb_build_object('at', to_char(now() at time zone 'Africa/Cairo', 'YYYY-MM-DD HH24:MI'))))
  on conflict (dedupe_key) do nothing;
end $$;
revoke all on function public.crm_finance() from public, anon, authenticated;

create or replace function public.trg_crm_fin_expense() returns trigger language plpgsql security definer set search_path = public as $$
declare r public.finance_expenses := coalesce(new, old);
begin
  perform crm_expense('pe-fx-' || r.id, case when tg_op = 'DELETE' then 0 else r.amount_egp end, r.month,
    r.category || case when r.note <> '' then ' · ' || r.note else '' end, 'paid', 'منصة · ' || to_char(r.month, 'YYYY-MM'),
    'مصروف تشغيل مسجّل في صفحة الحسابات على المنصة', tg_op = 'DELETE');
  -- crm_expense always files «رواتب ومحاضرين»; this one carries its own category
  update crm_outbox set payload = jsonb_set(payload, '{cat}', to_jsonb(left(r.category, 60)))
   where dedupe_key like 'exp:pe-fx-' || r.id || ':%' and payload->>'cat' is distinct from left(r.category, 60);
  perform crm_finance();
  return null;
end $$;
revoke all on function public.trg_crm_fin_expense() from public, anon, authenticated;
create or replace trigger crm_fin_expense after insert or update or delete on public.finance_expenses for each row execute function public.trg_crm_fin_expense();

select cron.schedule('crm-finance', '*/10 * * * *', 'select public.crm_finance()');
select public.crm_finance();
