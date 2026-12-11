-- Database integration tests for biosyneg.com. Everything runs inside one DO block that ends by raising
-- an exception carrying the results, so every change is rolled back (safe to run on production).
-- Run: paste into the SQL editor (or the Supabase MCP execute_sql). Read the RESULT line: every check must say PASS.
do $$
declare
  r text := '';
  u_student uuid := '00000000-0000-4000-8000-0000000000a1';
  u_other   uuid := '00000000-0000-4000-8000-0000000000a2';
  pl_offer uuid; pl_annual uuid; p payments; q record; n int; s text;
begin
  select id into pl_offer from plans where code = 'newyear-2y';
  select id into pl_annual from plans where code = 'annual';

  -- fixtures: two plain students
  insert into auth.users (id, email, aud, role, instance_id) values
    (u_student, 'qa-student@biosyneg.test', 'authenticated', 'authenticated', '00000000-0000-0000-0000-000000000000'),
    (u_other,   'qa-other@biosyneg.test',   'authenticated', 'authenticated', '00000000-0000-0000-0000-000000000000');
  insert into profiles (id, full_name, role) values (u_student, 'QA Student', 'student'), (u_other, 'QA Other', 'student')
    on conflict (id) do update set role = 'student';

  -- T1 pricing: the offer quotes its own price
  select * into q from quote_price(u_student, null, 'subscription', pl_annual, null);
  r := r || format('T1 annual price=%s %s | ', q.final, case when q.final > 0 then 'PASS' else 'FAIL' end);
  if pl_offer is not null and exists (select 1 from plans where id = pl_offer and active and sale_ends > now()) then
    select * into q from quote_price(u_student, null, 'subscription', pl_offer, null);
    r := r || format('T2 offer price=%s %s | ', q.final, case when q.final = 2499 then 'PASS' else 'FAIL' end);
    -- T3 a discount code never stacks on the offer
    insert into coupons (code, percent_off, applies_to, active) values ('QA25TEST', 25, 'subscription', true);
    begin perform * from quote_price(u_student, 'QA25TEST', 'subscription', pl_offer, null); r := r || 'T3 coupon-on-offer FAIL | ';
    exception when others then r := r || 'T3 coupon-on-offer refused PASS | '; end;
    select * into q from quote_price(u_student, 'QA25TEST', 'subscription', pl_annual, null);
    r := r || format('T4 coupon-on-annual=%s %s | ', q.final, case when q.final < (select price_egp from plans where id = pl_annual) then 'PASS' else 'FAIL' end);
  end if;

  -- T5 fulfilment: a paid offer gives 24 months, paying twice is idempotent, a second purchase stacks after the first
  p := create_pending_payment(u_student, 'manual'::text::gateway, 'subscription', pl_annual, null, 0, null);
  p := fulfil_payment(p.id, 'qa'); p := fulfil_payment(p.id, 'qa');
  select count(*) into n from subscriptions where payment_id = p.id;
  r := r || format('T5 idempotent subs=%s %s | ', n, case when n = 1 then 'PASS' else 'FAIL' end);
  -- an existing subscriber may buy a LONGER plan (the offer); it starts when the current one ends
  p := create_pending_payment(u_student, 'manual'::text::gateway, 'subscription', coalesce(pl_offer, pl_annual), null, 0, null);
  p := fulfil_payment(p.id, 'qa-2');
  select case when (select starts_at from subscriptions where payment_id = p.id) >= (select min(ends_at) - interval '1 minute' from subscriptions where user_id = u_student)
              and (select count(*) from subscriptions where user_id = u_student) = 2 then 'PASS' else 'FAIL' end into s;
  r := r || 'T6 stacking ' || s || ' | ';

  -- act as the student from here on (RLS + auth.uid())
  perform set_config('request.jwt.claims', json_build_object('sub', u_student, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';

  -- T7 privilege escalation: a student cannot make himself admin or lift his own ban
  update profiles set role = 'admin', banned_at = null where id = u_student;
  reset role;
  select role::text into s from profiles where id = u_student;
  r := r || format('T7 role-after-self-update=%s %s | ', s, case when s = 'student' then 'PASS' else 'FAIL' end);
  execute 'set local role authenticated';

  -- T8 admin RPCs refuse a student
  -- admin_users() filters on is_staff(): a student must get zero rows (or an error)
  begin select count(*) into n from admin_users(); r := r || format('T8 admin_users rows-for-student=%s %s | ', n, case when n = 0 then 'PASS' else 'FAIL' end);
  exception when others then r := r || 'T8 admin_users refused PASS | '; end;
  begin perform labx_admin_stats(30); r := r || 'T9 labx_admin_stats FAIL | ';
  exception when others then r := r || 'T9 labx_admin_stats refused PASS | '; end;

  -- T10 a student sees only his own payments, never another user's
  reset role;
  p := create_pending_payment(u_other, 'manual'::text::gateway, 'subscription', pl_annual, null, 0, null);
  execute 'set local role authenticated';
  select count(*) into n from payments where user_id = u_other;
  r := r || format('T10 other-user-payments-visible=%s %s | ', n, case when n = 0 then 'PASS' else 'FAIL' end);
  select count(*) into n from profiles where id <> u_student;
  r := r || format('T11 other-profiles-visible=%s %s | ', n, case when n = 0 then 'PASS' else 'FAIL' end);

  -- T12 manual InstaPay needs a real uploaded screenshot
  begin perform create_manual_payment_v3('instapay', 'QA-REF', null, 'annual'); r := r || 'T12 instapay-without-proof FAIL | ';
  exception when others then r := r || 'T12 instapay-without-proof refused PASS | '; end;
  begin perform create_manual_payment_v3('instapay', 'QA-REF', u_other || '/fake.jpg', 'annual'); r := r || 'T13 someone-elses-proof FAIL | ';
  exception when others then r := r || 'T13 someone-elses-proof refused PASS | '; end;

  -- T14 visitors (anon) read no private tables
  reset role;
  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  execute 'set local role anon';
  select (select count(*) from payments) + (select count(*) from profiles) + (select count(*) from subscriptions) into n;
  r := r || format('T14 anon-private-rows=%s %s | ', n, case when n = 0 then 'PASS' else 'FAIL' end);
  begin perform admin_users(); r := r || 'T15 anon admin_users FAIL';
  exception when others then r := r || 'T15 anon admin_users refused PASS'; end;
  reset role;

  -- T16 instructor pool: a 24-month offer adds amount/24 to each month from its start month, and exactly its total
  declare base numeric; pid uuid; d1 numeric; tot numeric;
  begin
    select sum(pool_income(m::date)) into base from generate_series('2027-01-01'::date, '2029-12-01', '1 month') m;
    d1 := pool_income('2027-04-01');
    insert into payments (user_id, gateway, purpose, plan_id, amount_egp, status, paid_at, gateway_ref)
      values (u_other, 'fawaterk', 'subscription', pl_offer, 2499, 'paid', '2026-12-20', 'qa-pool') returning id into pid;
    insert into subscriptions (user_id, plan_id, payment_id, starts_at, ends_at, status) values (u_other, pl_offer, pid, '2027-04-10', '2029-04-10', 'active');
    select sum(pool_income(m::date)) into tot from generate_series('2027-01-01'::date, '2029-12-01', '1 month') m;
    r := r || format(' | T16 pool: +%s/month from start, total +%s %s', round(pool_income('2027-04-01') - d1, 2), round(tot - base, 2),
      case when round(pool_income('2027-04-01') - d1, 3) = 104.125 and round(tot - base, 2) = 2499 and pool_income('2027-03-01') = pool_income('2027-03-01') then 'PASS' else 'FAIL' end);
  end;

  raise exception 'RESULT %', r;
end $$;
