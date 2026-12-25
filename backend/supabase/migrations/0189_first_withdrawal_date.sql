-- First withdrawal opens three months after subscriptions started (6 Nov 2026), i.e. on 6 Feb 2027 Cairo time.
-- After that the existing rule stands: one request every three months.
create or replace function public.request_payout(p_method text)
 returns uuid
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare v_amount numeric; v_last timestamptz; v_id uuid; v_first timestamptz := timestamptz '2027-02-06 00:00 Africa/Cairo';
begin
  if auth.uid() is null then raise exception 'not allowed'; end if;
  perform pg_advisory_xact_lock(hashtext('payout:' || auth.uid()::text));
  select max(requested_at) into v_last from payouts where instructor_id = auth.uid() and status <> 'rejected';
  if now() < v_first and (v_last is null or v_last + interval '3 months' < v_first) then
    raise exception 'next withdrawal available on %', (v_first at time zone 'Africa/Cairo')::date;
  end if;
  if v_last is not null and now() < v_last + interval '3 months' then
    raise exception 'next withdrawal available on %', (v_last + interval '3 months')::date;
  end if;
  if not exists (select 1 from earnings where instructor_id = auth.uid() and payout_id is null and amount_egp > 0) then raise exception 'no available balance'; end if;
  insert into payouts (instructor_id, amount_egp, method) values (auth.uid(), 0.01, left(p_method, 40)) returning id into v_id;
  with c as (update earnings set payout_id = v_id where instructor_id = auth.uid() and payout_id is null returning amount_egp)
    select coalesce(sum(amount_egp), 0) into v_amount from c;
  if v_amount <= 0 then raise exception 'no available balance'; end if;
  update payouts set amount_egp = v_amount where id = v_id;
  return v_id;
end $function$;
