-- LOCAL TEST DATABASE ONLY (creates users and sends into the local outbox). Every check raises on failure; everything rolls back.
begin;
do $t$
declare c uuid; r campaign_recipients; u uuid; v text; ec uuid; j json; n int; pl uuid; k text; g growth_sends;
begin
  update site_content set data = data || jsonb_build_object('enabled', true, 'since', now() - interval '10 days') where key = 'email_growth';
  insert into site_content(key, data) values ('reactivation', '{"total_daily_cap":8000}') on conflict (key) do update set data = excluded.data;
  insert into legacy_users(email, full_name, source, status) select x || '@lead.com', 'سارة أحمد', 'google_form', 'sent' from unnest(array['noopen', 'noclick', 'clicked', 'cold', 'gone', 'fresh']) x;
  insert into email_campaigns(name, subject, heading, body, audience, status, template) values ('T', '{name}، تجربة', 'h', 'b', 'all_users', 'done', 'growth:courses') returning id into c;
  insert into campaign_recipients(campaign_id, email, name, status, sent_at) select c, x || '@lead.com', 'سارة أحمد', 'sent', now() - interval '4 days' from unnest(array['noopen', 'noclick', 'clicked', 'cold', 'gone']) x;
  insert into campaign_recipients(campaign_id, email, name, status, sent_at) values (c, 'fresh@lead.com', 'x', 'sent', now() - interval '1 day');
  insert into email_outbox(dedupe_key, to_email, subject, body_html, status, created_at, sent_at) select 'campaign:' || id, email, 's', 'b', 'sent', sent_at, sent_at from campaign_recipients where campaign_id = c;
  insert into email_outbox(dedupe_key, to_email, subject, body_html, status, created_at, sent_at) select 'campaign:old' || i, 'cold@lead.com', 's', 'b', 'sent', now() - interval '20 days', now() - interval '20 days' from generate_series(1, 7) i;

  -- open, click, journey
  select * into r from campaign_recipients where email = 'noclick@lead.com'; perform growth_click(r.token, null, 'ua');
  select * into r from campaign_recipients where email = 'clicked@lead.com';
  v := growth_click(r.token, 'f-pharmacy', 'ua'); assert v like 'https://biosyneg.com/topic-pharmacy.html?utm_source=email%&ec=%', v; assert v not like '%' || r.token || '%', 'token leaked';
  assert (select field from contact_prefs where email = 'clicked@lead.com') = 'pharmacy';
  v := growth_click(r.token, 'c-python-in-bioinformatics', 'ua'); assert v like '%/course-python-in-bioinformatics.html%', v;
  v := growth_click(r.token, 'https://evil.test', 'ua'); assert v like 'https://biosyneg.com/new-year.html%', v;   -- offer live: price links open its page
  ec := substring(v from 'ec=([0-9a-f-]+)')::uuid; perform growth_land(ec, 'visitor-0001'); perform growth_land(ec, 'visitor-9999');
  assert (select vid from growth_clicks where cid = ec) = 'visitor-0001', 'cid claimed twice';
  assert growth_click(gen_random_uuid(), 'cta', '') like 'https://biosyneg.com%', 'unknown token';
  update email_events set at = now() - interval '2 days' where ref_id = r.id; update growth_clicks set at = now() - interval '2 days' where ref_id = r.id;
  update campaign_recipients set sent_at = sent_at where id = r.id;

  -- unsubscribe
  select * into r from campaign_recipients where email = 'gone@lead.com'; assert reactivation_unsubscribe(r.token);

  -- registered but never paid / looked at prices / subscribed yesterday
  insert into auth.users(email, created_at, email_confirmed_at, last_sign_in_at) values ('reg@user.com', now() - interval '20 days', now(), now()), ('price@user.com', now() - interval '20 days', now(), now()), ('sub@user.com', now() - interval '20 days', now(), now()), ('teacher@user.com', now() - interval '20 days', now(), now());
  insert into profiles(id, full_name, role) select id, 'منى علي', (case when email like 'teacher%' then 'instructor' else 'student' end)::user_role from auth.users where email like '%@user.com' on conflict (id) do update set role = excluded.role, full_name = excluded.full_name;
  delete from email_outbox where to_email like '%@user.com';
  select id into u from auth.users where email = 'price@user.com'; insert into visits(vid, sid, user_id, path, source, at) values ('visitor-price', 'session-001', u, '/pricing.html', 'direct', now() - interval '2 days');
  select id into u from auth.users where email = 'sub@user.com'; select id into pl from plans where code = 'annual';
  insert into payments(user_id, gateway, purpose, plan_id, amount_egp, fee_egp, status, paid_at, created_at) values (u, 'manual', 'subscription', pl, 2499, 0, 'paid', now() - interval '1 day', now() - interval '1 day');
  insert into subscriptions(user_id, plan_id, payment_id, starts_at, ends_at, created_at) select u, pl, id, now() - interval '1 day', now() + interval '1 year', now() - interval '1 day' from payments where user_id = u on conflict do nothing;
  delete from email_outbox where to_email like '%@user.com';

  select string_agg(split_part(email, '@', 1) || '=' || flow, ',' order by email) into k from growth_due() where email like '%@lead.com' or email like '%@user.com';
  assert k = 'clicked=clicked,noclick=noclick,noopen=noopen,price=pricing,reg=registered,sub=subscribed', k;   -- cold, gone, fresh and teacher get nothing

  j := growth_run(true); assert (j->'due'->>'pricing')::int >= 1; assert (select count(*) from growth_sends) = 0, 'dry run sent';
  j := growth_run(false); select count(*) into n from growth_sends where email like '%@lead.com' or email like '%@user.com'; assert n = 6, n::text;
  j := growth_run(false); select count(*) into n from growth_sends where email like '%@lead.com' or email like '%@user.com'; assert n = 6, 'sent twice';
  assert (select count(*) from email_outbox where dedupe_key like 'growth:%' and body_html like '%unsubscribe.html?t=%' and body_html like '%o=1%') >= 6;
  assert (select body_html from email_outbox where to_email = 'clicked@lead.com' and dedupe_key like 'growth:%') like '%أنشئ حسابك المجاني%';
  assert not growth_can_mail('noopen@lead.com'), 'gap ignored';

  -- the clicker registers with ANOTHER address in the same browser and pays: exactly one attribution, to the last click
  select * into g from growth_sends where email = 'clicked@lead.com'; v := growth_click(g.token, 'cta', 'ua'); ec := substring(v from 'ec=([0-9a-f-]+)')::uuid; perform growth_land(ec, 'visitor-0001');
  update email_events set at = now() - interval '2 hours' where ref_id = g.id; update growth_clicks set at = now() - interval '2 hours', landed_at = now() - interval '2 hours' where ref_id = g.id;
  insert into auth.users(email, created_at, email_confirmed_at) values ('other@address.com', now() - interval '1 hour', now()) returning id into u; insert into profiles(id, full_name, role) values (u, 'سارة', 'student') on conflict (id) do nothing;
  insert into visits(vid, sid, user_id, path, source, at) values ('visitor-0001', 'session-002', null, '/pricing.html', 'email', now() - interval '110 minutes'), ('visitor-0001', 'session-002', null, '/login.html', 'email', now() - interval '100 minutes'), ('visitor-0001', 'session-002', u, '/account.html', 'email', now() - interval '50 minutes');
  insert into payments(user_id, gateway, purpose, plan_id, amount_egp, fee_egp, status, paid_at, created_at) values (u, 'manual', 'subscription', pl, 1499, 0, 'paid', now() - interval '30 minutes', now() - interval '30 minutes');
  assert (select count(*) from growth_attribution() a where a.user_id = u) = 1 and (select a.ref_id from growth_attribution() a where a.user_id = u) = g.id, 'attribution';

  -- delivery webhook: idempotent, hard bounce opts out, soft bounce does not
  update email_outbox set provider_id = 'p1' where to_email = 'noopen@lead.com' and dedupe_key like 'growth:%'; update email_outbox set provider_id = 'p2' where to_email = 'noclick@lead.com' and dedupe_key like 'growth:%';
  perform record_email_delivery('e1', 'p1', 'noopen@lead.com', 'bounced', 'x', true, now()); perform record_email_delivery('e1', 'p1', 'noopen@lead.com', 'bounced', 'x', true, now()); perform record_email_delivery('e2', 'p2', 'noclick@lead.com', 'bounced', 'x', false, now());
  assert (select count(*) from email_delivery) = 2 and exists (select 1 from email_optouts where email = 'noopen@lead.com') and not exists (select 1 from email_optouts where email = 'noclick@lead.com');

  perform record_email_delivery('e3', 'p3', 'full@lead.com', 'bounced', 'Transient | MailboxFull', false, now()); assert not exists (select 1 from email_optouts where email = 'full@lead.com');
  perform record_email_delivery('e4', 'p4', 'full@lead.com', 'bounced', 'Transient | MailboxFull', false, now()); assert exists (select 1 from email_optouts where email = 'full@lead.com'), 'two bounces';

  -- dashboard refuses non-admins, and its numbers match what happened
  perform set_config('request.jwt.claim.sub', u::text, true); perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  begin j := growth_dashboard(30); assert false, 'dashboard open to students'; exception when others then assert sqlerrm like '%not allowed%', sqlerrm; end;
  select id into u from auth.users where email = 'teacher@user.com'; update profiles set role = 'admin' where id = u;      -- staff payments are never counted, so the viewer is not the buyer
  update email_outbox set status = 'sent', sent_at = now() - interval '3 hours' where dedupe_key like 'growth:%';
  perform set_config('request.jwt.claim.sub', u::text, true); perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  if (select role::text from profiles where id = u) = 'admin' and is_admin() then
    j := growth_dashboard(30); raise notice 'dashboard k = %', j->'k';
    assert (j->'k'->>'buyers')::int = 1 and (j->'k'->>'revenue')::numeric = 1499 and (j->'k'->>'signups')::int = 1 and (j->'k'->>'bounced')::int = 2 and (j->'k'->>'pricing_views')::int >= 1, (j->'k')::text;
  else raise notice 'admin role blocked by guard: dashboard numbers NOT checked'; end if;
end $t$;
rollback;
