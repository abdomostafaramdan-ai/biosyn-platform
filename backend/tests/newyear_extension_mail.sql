-- who gets the "extended until 3 pm" mail. Run on a test database after 0211, inside a transaction.
insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data) select gen_random_uuid(), e, now(), '{"full_name":"سارة علي"}' from unnest(array['ok@x-test.com','buyer@x-test.com','out@x-test.com','dead@x-test.com']) e;
insert into public.legacy_users(email,full_name,status,source) values ('ok@x-test.com','سارة','sent','legacy'),('old@x-test.com','Mona Ali','sent','legacy');
insert into public.email_optouts(email,source) values ('out@x-test.com','t');
insert into public.email_delivery(event_id,email,kind,at) values ('t1','dead@x-test.com','bounced',now());
insert into public.payments(user_id,gateway,purpose,plan_id,amount_egp,status,paid_at) select u.id,'manual','subscription',(select id from public.plans where code='newyear-6m'),499,'paid',now() from auth.users u where email='buyer@x-test.com';
select public.newyear_ext_send('all_students') s, public.newyear_ext_send('legacy_pending') l, public.newyear_ext_send('all_students') again;
do $$ declare t text; h text; begin
  select string_agg(r.email, ',' order by r.email) into t from public.campaign_recipients r join public.email_campaigns c on c.id=r.campaign_id where c.name like 'تمديد عرض%' and r.email like '%x-test.com';
  if t is distinct from 'ok@x-test.com,old@x-test.com' then raise exception 'wrong people: %', t; end if;
  select body_html into h from public.email_outbox where to_email='ok@x-test.com' and subject like '%مدّدنا%' and subject like 'سارة%';
  if h is null or h !~ 'مدّدنا العرض<br>حتى 3:00 عصر اليوم' or h !~ 'أمس' or h ~ '11:59|الليلة' then raise exception 'wrong text'; end if;
  raise notice 'newyear_extension_mail OK';
end $$;
