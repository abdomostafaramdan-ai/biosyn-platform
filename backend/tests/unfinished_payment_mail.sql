-- who gets the unfinished-payment mail. Test database only, inside a transaction, after 0212.
insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data) select gen_random_uuid(), e||'@ab-test.com', now(), '{"full_name":"سارة علي"}' from unnest(array['go','fresh','old','paid','manual','sub','out','again']) e;
insert into public.email_optouts(email,source) values ('out@ab-test.com','t');
insert into public.payments(user_id,gateway,purpose,plan_id,amount_egp,status,created_at)
 select u.id, g::gateway, 'subscription'::pay_purpose, (select id from public.plans where code='monthly'), 349, s::pay_status, now()-a::interval from (values
 ('go','fawaterk','pending','50 minutes'),('go','fawaterk','pending','40 minutes'),('fresh','fawaterk','pending','10 minutes'),('old','fawaterk','pending','3 days'),('paid','fawaterk','pending','50 minutes'),('paid','fawaterk','paid','45 minutes'),
 ('manual','fawaterk','pending','50 minutes'),('manual','manual','pending','40 minutes'),('sub','fawaterk','pending','50 minutes'),('out','fawaterk','pending','50 minutes'),('again','fawaterk','pending','50 minutes')) v(e,g,s,a) join auth.users u on u.email=v.e||'@ab-test.com';
insert into public.subscriptions(user_id,plan_id,starts_at,ends_at) select id,(select id from public.plans where code='monthly'),now(),now()+interval '9 days' from auth.users where email='sub@ab-test.com';
insert into public.email_outbox(dedupe_key,to_email,subject,body_html,status,created_at) values('abandon:x','again@ab-test.com','s','','sent',now()-interval '3 days');
do $$ declare t text; begin
  delete from public.app_settings where key='abandon_since';
  if public.abandon_nudge() <> 0 then raise exception 'sent while off'; end if;
  insert into public.app_settings(key,value) values('abandon_since',(now()-interval '2 hours')::text);
  if public.abandon_nudge() <> 1 or public.abandon_nudge() <> 0 then raise exception 'wrong count'; end if;
  select string_agg(to_email,',') into t from public.email_outbox where dedupe_key like 'abandon:%' and dedupe_key<>'abandon:x' and to_email like '%ab-test.com';
  if t <> 'go@ab-test.com' then raise exception 'wrong people %', t; end if;
  raise notice 'unfinished_payment_mail OK';
end $$;
