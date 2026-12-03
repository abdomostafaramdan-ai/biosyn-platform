-- Admin → المدفوعات: change the status of one or many payments.
--   → paid      : fulfil_payment (subscription / enrollment / consultation activated, usual emails).
--   paid → pending / failed / refunded : access granted by that payment is removed (subscription, enrollment, referral credit).
-- Refunded here only records the status; money is returned from the gateway (or the «استرداد» button).
-- Every change is logged; the CRM ledger follows (refund / completed events).
create table if not exists public.payment_status_log (
  id bigint generated always as identity primary key,
  payment_id uuid not null,
  from_status text not null,
  to_status text not null,
  note text not null default '',
  changed_by uuid default auth.uid(),
  changed_at timestamptz not null default now()
);
alter table public.payment_status_log enable row level security;
do $do$ begin
  if not exists (select 1 from pg_policies where tablename = 'payment_status_log' and policyname = 'payment_status_log_admin') then
    create policy payment_status_log_admin on public.payment_status_log for select to authenticated using (is_admin());
  end if;
end $do$;

create or replace function public.crm_payment_event(p_id uuid, p_status text)
returns void language plpgsql security definer set search_path = public as $$
declare p payments; v_email text; v_name text; v_phone text; v_item text; v_cpn text; v_method text; v_cat text;
begin
  select * into p from payments where id = p_id;
  if p.id is null then return; end if;
  select email into v_email from auth.users where id = p.user_id;
  select full_name, coalesce(phone, whatsapp) into v_name, v_phone from profiles where id = p.user_id;
  select coalesce((select name from plans where id = p.plan_id), (select title from courses where id = p.course_id),
                  case when p.purpose::text = 'consultation' then 'استشارة' end, 'Biosyn') into v_item;
  select code into v_cpn from coupons where id = p.coupon_id;
  v_method := case p.gateway::text when 'manual' then case p.manual_method when 'instapay' then 'InstaPay' when 'paypal' then 'PayPal' else 'Vodafone Cash' end else p.gateway::text end;
  v_cat := case p.purpose::text when 'subscription' then 'باقة اشتراك' when 'interactive_course' then 'دورة تفاعلية' when 'consultation' then 'استشارة' end;
  insert into crm_outbox (dedupe_key, kind, payload) values (
    'pay:' || p.id || ':admin:' || p_status || ':' || extract(epoch from clock_timestamp())::text, 'order',
    jsonb_build_object('id', 'bp-' || p.id, 'status', p_status,
      'total', (coalesce(p.amount_egp,0) + coalesce(p.fee_egp,0))::text, 'currency', 'EGP',
      'biosyn_cat', v_cat, 'biosyn_method', v_method, 'biosyn_note', 'منصة Biosyn',
      'date_created', to_char(coalesce(p.paid_at, p.created_at) at time zone 'Africa/Cairo', 'YYYY-MM-DD"T"HH24:MI:SS'),
      'payment_method_title', v_method,
      'billing', jsonb_build_object('first_name', coalesce(v_name,''), 'last_name', '', 'email', coalesce(v_email,''), 'phone', coalesce(v_phone,'')),
      'line_items', jsonb_build_array(jsonb_build_object('name', v_item, 'quantity', 1)),
      'coupon_lines', case when v_cpn is not null then jsonb_build_array(jsonb_build_object('code', v_cpn)) else '[]'::jsonb end))
  on conflict (dedupe_key) do nothing;
end $$;
revoke all on function public.crm_payment_event(uuid, text) from public, anon, authenticated;

create or replace function public.admin_set_payment_status(p_payments uuid[], p_status text, p_note text default '')
returns json language plpgsql security definer set search_path = public as $$
declare p payments; v_done int := 0; v_skip jsonb := '[]'; v_from text; v_ref text;
begin
  if not is_admin() then raise exception 'admin only'; end if;
  if p_status not in ('paid', 'pending', 'failed', 'refunded') then raise exception 'bad status'; end if;
  if coalesce(array_length(p_payments, 1), 0) = 0 then raise exception 'nothing selected'; end if;
  if array_length(p_payments, 1) > 200 then raise exception 'too many'; end if;

  for p in select * from payments where id = any(p_payments) order by created_at for update loop
    v_from := p.status::text;
    if v_from = p_status then v_skip := v_skip || jsonb_build_object('id', p.id, 'why', 'same'); continue; end if;

    if v_from = 'paid' then
      -- taking a paid payment back: blocked where money was already shared out or used for a reward
      if p.purpose::text = 'subscription' and p.paid_at is not null
         and exists (select 1 from month_pools m where m.month = date_trunc('month', p.paid_at at time zone 'UTC')::date and m.closed_at is not null) then
        v_skip := v_skip || jsonb_build_object('id', p.id, 'why', 'month_closed'); continue;
      end if;
      if exists (select 1 from referral_grants g join subscriptions s on s.id = g.subscription_id where s.payment_id = p.id) then
        v_skip := v_skip || jsonb_build_object('id', p.id, 'why', 'reward_used'); continue;
      end if;
      delete from referral_qualified where payment_id = p.id;
      delete from subscriptions where payment_id = p.id;
      delete from enrollments where payment_id = p.id;
    end if;

    if p_status = 'paid' then
      v_ref := case when p.gateway::text = 'manual' then null else p.gateway_ref end;
      if v_from = 'refunded' then update payments set status = 'failed', refunded_at = null where id = p.id; end if;
      perform fulfil_payment(p.id, coalesce(v_ref, case when p.gateway::text = 'manual' then null else 'admin:' || p.id end));
      if v_from in ('refunded') or exists (select 1 from payment_status_log l where l.payment_id = p.id and l.from_status = 'paid') then
        perform crm_payment_event(p.id, 'completed');   -- the CRM already had this payment once: re-open it there
      end if;
    elsif p_status = 'refunded' then
      update payments set status = 'refunded', refunded_at = now(), paid_at = coalesce(paid_at, now()) where id = p.id;
    else
      update payments set status = p_status::pay_status, paid_at = null, refunded_at = null where id = p.id;
      if v_from = 'paid' then perform crm_payment_event(p.id, 'refunded'); end if;   -- drop it from the CRM income
    end if;

    insert into payment_status_log (payment_id, from_status, to_status, note) values (p.id, v_from, p_status, left(btrim(coalesce(p_note, '')), 300));
    v_done := v_done + 1;
  end loop;
  return json_build_object('changed', v_done, 'skipped', v_skip);
end $$;
revoke all on function public.admin_set_payment_status(uuid[], text, text) from public, anon;
grant execute on function public.admin_set_payment_status(uuid[], text, text) to authenticated;
