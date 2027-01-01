-- LOCAL TEST DATABASE ONLY. Hand-made visitors, campaigns and payments with known answers; every number a dashboard shows is compared with them. Rolls back.
begin;
set local timezone = 'UTC';
delete from visits; delete from email_events; delete from campaign_recipients; delete from email_campaigns; delete from payments; delete from legacy_users; delete from email_optouts;
do $t$
declare a uuid; u1 uuid; u2 uuid; u3 uuid; st uuid; pl uuid; c1 uuid; c2 uuid; c3 uuid; r campaign_recipients; j json; i jsonb; x record; n int; v text; l1 uuid; d0 timestamptz := date_trunc('day', now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo';
begin
  select id into pl from plans where code = 'annual';
  insert into auth.users(email, created_at, email_confirmed_at) values ('admin@t.co', now() - interval '90 days', now()) returning id into a;
  insert into auth.users(email, created_at, email_confirmed_at) values ('one@t.co', now() - interval '20 hours', now()) returning id into u1;
  insert into auth.users(email, created_at, email_confirmed_at) values ('two@t.co', now() - interval '60 days', now()) returning id into u2;
  insert into auth.users(email, created_at, email_confirmed_at) values ('three@t.co', now() - interval '19 hours', now()) returning id into u3;
  insert into profiles(id, full_name, role, created_at) values (a, 'A', 'student', now() - interval '90 days'), (u1, '1', 'student', now() - interval '20 hours'), (u2, '2', 'student', now() - interval '60 days'), (u3, '3', 'student', now() - interval '19 hours')
    on conflict (id) do update set created_at = excluded.created_at;
  update profiles set role = 'admin' where id = a;
  delete from email_outbox;
  perform set_config('request.jwt.claim.sub', a::text, true); perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  assert is_admin(), 'test admin';

  -- ===== visits =====
  perform set_config('request.jwt.claim.sub', '', true); perform set_config('request.jwt.claims', '{}', true);
  perform track_visit('{"vid":"human-eg-01","sid":"sess-eg-01","path":"/","src":"com.linkedin.android","cc":"EG","dev":"mobile","br":"Chrome","os":"Android","new":true}');
  perform track_visit('{"vid":"human-eg-01","sid":"sess-eg-01","path":"/","src":"com.linkedin.android","cc":"EG","dev":"mobile","br":"Chrome","os":"Android"}');
  select count(*) into n from visits; assert n = 1, 'double load counted twice: ' || n;
  perform set_config('request.jwt.claim.sub', u2::text, true); perform track_visit('{"vid":"human-eg-01","sid":"sess-eg-01","path":"/","src":"direct","cc":"EG"}'); perform set_config('request.jwt.claim.sub', '', true);
  assert (select count(*) from visits) = 1 and (select user_id from visits) = u2, 'sign-in lost in a quick reload';
  perform track_visit('{"vid":"human-eg-01","sid":"sess-eg-01","path":"/pricing.html","src":"com.linkedin.android","cc":"EG","dev":"mobile","br":"Chrome","os":"Android"}');
  perform track_engage('{"vid":"human-eg-01","sid":"sess-eg-01","path":"/pricing.html","ms":42000,"act":"1"}');
  perform track_engage('{"vid":"human-eg-01","sid":"sess-eg-01","path":"/pricing.html","ms":30000,"act":"1"}');
  assert (select eng_ms from visits where path = '/pricing.html') = 42000, 'engagement lowered';
  perform track_engage('{"vid":"someone-else","sid":"sess-eg-01","path":"/pricing.html","ms":900000,"act":"1"}');
  perform track_engage('{"vid":"human-eg-01","sid":"sess-eg-01","path":"/pricing.html","ms":"x; drop table visits","act":"1"}');
  assert (select max(eng_ms) from visits) = 42000, 'foreign engagement accepted';
  perform set_config('request.headers', '{"user-agent":"Googlebot/2.1"}', true);
  perform track_visit('{"vid":"robot-ua-001","sid":"sess-rb-01","path":"/","src":"direct","cc":"US"}'); assert not exists (select 1 from visits where vid = 'robot-ua-001'), 'bot UA stored';
  perform set_config('request.headers', '', true);
  delete from visits;
  insert into visits(vid, sid, user_id, path, source, country, device, browser, os, at, is_new, eng_ms, act) values
    ('hum-egypt-1', 's-egypt-1a', null, '/', 'com.linkedin.android', 'EG', 'mobile', 'Chrome', 'Android', d0 + interval '1 minute', true, null, false),
    ('hum-egypt-1', 's-egypt-1a', null, '/pricing.html', 'com.linkedin.android', 'EG', 'mobile', 'Chrome', 'Android', d0 + interval '3 minutes', false, null, false),
    ('hum-egypt-1', 's-egypt-1b', null, '/courses.html', 'linkedin', 'EG', 'mobile', 'Chrome', 'Android', d0 - interval '1 minute', false, null, false),        -- 23:59 Cairo the day before
    ('hum-german1', 's-german-1', null, '/blog.html', 'google', 'DE', 'desktop', 'Chrome', 'Windows', d0 + interval '2 minutes', true, null, false),              -- abroad, came from a search: a person
    ('hum-abroad1', 's-abroad-1', u2, '/', 'direct', 'NL', 'desktop', 'Chrome', 'Windows', d0 + interval '2 minutes', true, null, false),                         -- abroad, signed in: a person
    ('hum-reader1', 's-reader-1', null, '/', 'direct', 'GB', 'desktop', 'Chrome', 'Windows', d0 + interval '2 minutes', true, 30000, true),                       -- abroad, really read the page: a person
    ('scan-nl-001', 's-scan-001', null, '/pricing.html', 'campaign', 'NL', 'desktop', 'Chrome', 'Windows', d0 + interval '1 minute', true, null, false),
    ('scan-nl-001', 's-scan-001', null, '/pricing.html', 'campaign', 'NL', 'desktop', 'Chrome', 'Windows', d0 + interval '1 minute 20 seconds', false, null, false),
    ('scan-us-002', 's-scan-002', null, '/login.html', 'direct', 'US', 'mobile', 'Chrome', 'Android', d0 + interval '1 minute', true, null, false),
    ('scan-gb-003', 's-scan-003', null, '/news.html', 'google', 'GB', 'desktop', 'Other', 'Other', d0 + interval '1 minute', true, null, false);
  insert into visits(vid, sid, path, source, ref_host, country, device, browser, os, at) values
    ('hum-egypt-1', 's-egypt-1c', '/login.html', 'google', 'accounts.google.com', 'EG', 'mobile', 'Chrome', 'Android', d0 + interval '4 minutes'),   -- back from «sign in with Google»: same session, still LinkedIn
    ('hum-egypt-1', 's-egypt-1d', '/new-year.html', 'site', null, 'EG', 'mobile', 'Chrome', 'Android', d0 + interval '5 minutes');                    -- our own banner: same session
  assert visit_src('google', 'com.google.android.gm') = 'email' and visit_src('google', 'google.com.eg') = 'google' and visit_src('google', 'com.google.android.googlequicksearchbox') = 'google' and visit_src('email', 'mail.google.com') = 'email', 'source names';
  perform set_config('request.jwt.claim.sub', a::text, true); perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);

  -- ===== campaigns: c1 then c2 to the same people =====
  insert into email_campaigns(name, subject, heading, body, audience, status, total, started_at, created_at) values ('C1', 's1', 'h', 'body body', 'all_users', 'done', 4, now() - interval '3 days', now() - interval '3 days') returning id into c1;
  insert into email_campaigns(name, subject, heading, body, audience, status, total, started_at, created_at) values ('C2', 's2', 'h', 'body body', 'all_users', 'done', 4, now() - interval '2 days', now() - interval '2 days') returning id into c2;
  insert into campaign_recipients(campaign_id, email, status, sent_at) select c, e, 'sent', now() - interval '4 days' from unnest(array[c1, c2]) c, unnest(array['one@t.co', 'two@t.co', 'three@t.co', 'bad@t.co']) e;
  insert into email_outbox(dedupe_key, to_email, subject, body_html, status, created_at, sent_at)
    select 'campaign:' || id, email, 's', '', case when email = 'bad@t.co' then 'failed' else 'sent' end, now() - interval '4 days', case when email <> 'bad@t.co' then now() - case when campaign_id = c1 then interval '3 days' else interval '2 days' end end from campaign_recipients;
  -- one@: scanner «clicks» both in 20 s; really clicks C1 from a phone a day later, registers, pays
  insert into email_events(source, ref_id, campaign_id, kind, link, ua, at) select 'campaign', id, campaign_id, 'click', 'cta', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/155.0.0.0 Safari/537.36', now() - case when campaign_id = c1 then interval '3 days' else interval '2 days' end + interval '20 seconds' from campaign_recipients where email = 'one@t.co';
  insert into email_events(source, ref_id, campaign_id, kind, link, ua, at) select 'campaign', id, campaign_id, 'click', 'cta', 'Mozilla/5.0 (Linux; Android 10; K) Chrome/157.0.0.0 Mobile Safari/537.36', now() - interval '21 hours' from campaign_recipients where email = 'one@t.co' and campaign_id = c1;
  insert into email_events(source, ref_id, campaign_id, kind, ua, at) select 'campaign', id, campaign_id, 'open', 'Mozilla/5.0', now() - interval '1 day' from campaign_recipients where email = 'two@t.co' and campaign_id = c1;       -- Apple proxy
  insert into email_events(source, ref_id, campaign_id, kind, ua, at) select 'campaign', id, campaign_id, 'open', 'Mozilla/5.0 (Windows NT 5.1; rv:11.0) Gecko Firefox/11.0 (via ggpht.com GoogleImageProxy)', now() - interval '1 day' from campaign_recipients where email = 'three@t.co' and campaign_id = c1;
  insert into payments(user_id, gateway, purpose, plan_id, amount_egp, fee_egp, status, paid_at, created_at) values
    (u1, 'manual', 'subscription', pl, 499, 0, 'paid', now() - interval '18 hours', now() - interval '18 hours'), (u1, 'manual', 'subscription', pl, 499, 0, 'pending', null, now() - interval '19 hours'),
    (u2, 'manual', 'subscription', pl, 1499, 0, 'paid', now() - interval '17 hours', now() - interval '17 hours'), (u3, 'manual', 'subscription', pl, 100, 0, 'failed', null, now() - interval '17 hours'),
    (a, 'manual', 'subscription', pl, 9999, 0, 'paid', now(), now());                                                                  -- staff test payment
  insert into email_optouts(email, source, created_at) values ('three@t.co', 'unsubscribe link', now() - interval '1 day');

  select * into x from campaign_analytics() where id = c1;
  assert (x.sent, x.failed, x.pending) = (3, 1, 0), 'c1 status'; assert (x.opened, x.opened_sure) = (2, 1), 'c1 opens'; assert (x.clicked, x.clicked_auto) = (1, 0), 'c1 clicks';
  assert (x.new_accounts, x.purchases, x.revenue) = (1, 1, 499::numeric), 'c1 money'; assert x.unsubscribed = 0 and x.delivered is null, 'c1 rest';
  select * into x from campaign_analytics() where id = c2;
  assert (x.clicked, x.clicked_auto) = (0, 1), 'c2 scanner'; assert (x.purchases, x.revenue, x.purchases_maybe, x.revenue_maybe) = (0, 0::numeric, 1, 1499::numeric), 'c2 money'; assert x.new_accounts_maybe = 1 and x.unsubscribed = 1, 'c2 rest';
  -- the rule that was broken: campaigns together can never earn more than the platform did
  assert (select sum(revenue + revenue_maybe) from campaign_analytics()) = (select sum(amount_egp) from payments where status = 'paid' and user_id <> a), 'revenue counted twice';
  assert (select count(*) from mail_attribution() where kind = 'payment') = (select count(distinct obj_id) from mail_attribution() where kind = 'payment');
  j := growth_dashboard(30); assert (j->'k'->>'revenue')::numeric = 499 and (j->'k'->>'buyers')::int = 1 and (j->'k'->>'clicked')::int = 1 and (j->'k'->>'clicked_auto')::int = 1 and (j->'k'->>'signups')::int = 1 and (j->'k'->>'sent')::int = 6, (j->'k')::text;

  j := campaign_people(c1, 'clicked'); assert (j->>'total')::int = 1 and j->'rows'->0->>'email' = 'one@t.co' and (j->'rows'->0->>'paid')::numeric = 499, j::text;
  assert (campaign_people(c1, 'failed')->>'total')::int = 1 and (campaign_people(c1, 'quiet')->>'total')::int = 0 and (campaign_people(c1, 'all', 'thr')->>'total')::int = 1 and (campaign_people(c2, 'quiet')->>'total')::int = 3, 'people filters';
  j := email_person(' ONE@t.co '); select count(*) into n from json_array_elements(j->'events'); assert n = 8, j::text;   -- 2 sent, 3 clicks, signup, 2 payments

  -- ===== traffic numbers =====
  j := admin_traffic(d0, now() + interval '1 second');
  assert (j->'kpi'->>'today_v')::int = 4 and (j->'kpi'->>'today_pv')::int = 7 and (j->'kpi'->>'auto_today')::int = 3 and (j->'kpi'->>'yesterday_v')::int = 1, (j->'kpi')::text;
  assert (j->'range'->>'visitors')::int = 4 and (j->'range'->>'sessions')::int = 4 and (j->'range'->>'bounced')::int = 3 and (j->'range'->>'auto_v')::int = 3 and (j->'range'->>'auto_pv')::int = 4 and (j->'range'->>'new_v')::int = 3, (j->'range')::text;
  assert (j->'range'->>'avg_sec')::int = 135, j->'range'->>'avg_sec';                    -- (240 s + 30 s) / 2 measurable sessions
  j := admin_traffic(d0 - interval '1 day', now() + interval '1 second');
  assert (select string_agg((e->>'k') || (e->>'v'), ',' order by e->>'k') from json_array_elements(j->'sources') e) = 'direct2,google1,linkedin2', (j->'sources')::text;
  assert json_array_length(j->'series') = 2 and (j->'series'->0->>'v')::int = 1 and (j->'series'->1->>'v')::int = 4, (j->'series')::text;
  i := admin_insights(d0 - interval '1 day', now() + interval '1 second');
  assert (i->'kpi'->'visitors'->>0)::int = (j->'range'->>'visitors')::int and (i->'kpi'->'signups'->>0) = (j->'range'->>'signups') and (i->'kpi'->'orders'->>0) = (j->'range'->>'paid') and (i->'kpi'->'revenue'->>0)::numeric = (j->'range'->>'revenue')::numeric, 'the two pages disagree: ' || (i->'kpi')::text || (j->'range')::text;
  assert (i->'kpi'->>'pending_orders')::int = 0, 'a pending order of someone who paid is not a lost order';
  insert into email_outbox(dedupe_key, to_email, subject, body_html, status) values ('zz:1', 'q@t.co', 's', 'b', 'pending');
  i := admin_insights(d0, now()); assert (i->'kpi'->>'emails_queued')::int = 1, 'queue counter';
  insert into ad_campaigns(name, platform, utm_source, utm_campaign, source_fallback, objective, starts_at, attribution_days, status) values ('AD', 'meta', 'meta', 'adx', true, 'sales', d0 - interval '1 day', 7, 'active') returning id into l1;
  insert into visits(vid, sid, path, source, utm_campaign, country, device, browser, os, at) values ('hum-advert1', 's-advert-1', '/new-year.html', 'meta', 'adx', 'EG', 'mobile', 'Chrome', 'Android', d0 + interval '1 minute'), ('scan-advert', 's-advert-2', '/new-year.html', 'meta', 'adx', 'US', 'desktop', 'Chrome', 'Windows', d0 + interval '1 minute');
  i := ad_campaign_report_core(l1); raise notice 'ad kpi %', left(i::text, 260); assert i::text ~ '"visitors": 1[,}]', 'ad-review robot counted as an ad visitor';
  perform ad_campaigns_overview();

  -- ===== queue =====
  delete from email_outbox where dedupe_key like 'zz:%';
  insert into email_outbox(dedupe_key, to_email, subject, body_html, created_at) select 'zz:' || g, 'q' || g || '@t.co', 's', 'b', now() - interval '2 hours' from generate_series(1, 4) g;
  select count(*) into n from claim_emails(2); assert n = 2; select count(*) into n from claim_emails(10); assert n = 2, 'a second worker took rows that are being sent: ' || n;
  update email_outbox set claimed_at = now() - interval '20 minutes' where dedupe_key = 'zz:1' or to_email = 'q1@t.co'; select count(*) into n from claim_emails(10); assert n = 1, 'stuck row not retried';

  -- ===== scheduling =====
  update email_outbox set sent_at = sent_at - interval '10 days', created_at = created_at - interval '10 days' where dedupe_key like 'campaign:%';   -- out of the weekly window
  insert into email_campaigns(name, subject, heading, body, audience) values ('S', 'scheduled', 'h', 'body body', 'all_students') returning id into c3;
  begin perform campaign_schedule(c3, now() - interval '1 hour'); assert false, 'past time accepted'; exception when others then assert sqlerrm like '%bad schedule%', sqlerrm; end;
  perform campaign_schedule(c3, now() + interval '1 hour'); assert (select status from email_campaigns where id = c3) = 'scheduled';
  begin perform campaign_tick(); assert true; end; assert (select status from email_campaigns where id = c3) = 'scheduled', 'started early';
  update email_campaigns set scheduled_at = now() - interval '1 minute' where id = c3; perform campaign_tick(); perform campaign_tick();
  assert (select status from email_campaigns where id = c3) = 'done', (select status from email_campaigns where id = c3);
  assert not exists (select 1 from campaign_recipients where campaign_id = c3 and email = 'three@t.co'), 'unsubscribed person in the audience';
  assert (select count(*) from email_outbox where dedupe_key in (select 'campaign:' || id from campaign_recipients where campaign_id = c3)) = (select count(*) from campaign_recipients where campaign_id = c3 and status = 'sent'), 'sent <> queued';
  assert (campaign_audience_info('all_students')->>'recent_72h')::int >= 2, campaign_audience_info('all_students')::text;

  -- ===== two marketing emails a week, for every campaign =====
  insert into email_outbox(dedupe_key, to_email, subject, body_html, status, sent_at) values ('campaign:cap1', 'two@t.co', 's', '', 'sent', now() - interval '6 days'), ('pay:cap', 'one@t.co', 's', '', 'sent', now()), ('welcome:cap', 'one@t.co', 's', '', 'sent', now());
  assert mail_over_cap('TWO@t.co') , 'three emails allowed'; delete from email_outbox where lower(to_email) = 'one@t.co' and dedupe_key like 'campaign:%'; assert not mail_over_cap('one@t.co'), 'payment and welcome emails must not count';
  insert into email_campaigns(name, subject, heading, body, audience) values ('CAP', 'cap test', 'h', 'body body', 'all_students') returning id into c3; perform campaign_start(c3); perform campaign_send_batch();
  assert (select status from campaign_recipients where campaign_id = c3 and email = 'two@t.co') = 'skipped' and (select status from campaign_recipients where campaign_id = c3 and email = 'one@t.co') = 'sent', 'weekly cap';
  assert (select status from email_campaigns where id = c3) = 'done';

  -- ===== reactivation =====
  update site_content set data = '{"enabled":true,"daily_limit":100,"total_daily_cap":8000,"subject_a":"a {name}","subject_b":"b"}' where key = 'reactivation';
  if not found then insert into site_content(key, data) values ('reactivation', '{"enabled":true,"daily_limit":100,"total_daily_cap":8000,"subject_a":"a {name}","subject_b":"b"}'); end if;
  insert into email_optouts(email, source) values ('left@old.co', 'unsubscribe link');
  insert into email_outbox(dedupe_key, to_email, subject, body_html, status, sent_at) values ('campaign:recent', 'recent@old.co', 's', 'b', 'sent', now());
  insert into auth.users(email, created_at, email_confirmed_at) values ('unconfirmed@old.co', now(), null), ('back@old.co', now() - interval '1 day', now() - interval '1 day'), ('self@old.co', now() - interval '9 days', now() - interval '9 days');
  delete from email_outbox where to_email like '%@old.co' and dedupe_key not like 'campaign:%';
  insert into legacy_users(email, full_name, status, sent_at, variant) values ('left@old.co', 'x', 'queued', null, null), ('recent@old.co', 'x', 'queued', null, null), ('new@old.co', 'x', 'queued', null, null), ('unconfirmed@old.co', 'x', 'queued', null, null), ('back@old.co', 'x', 'sent', now() - interval '3 days', 'A'), ('self@old.co', 'x', 'queued', null, null);
  select id into l1 from legacy_users where email = 'back@old.co';
  insert into email_outbox(dedupe_key, to_email, subject, body_html, status, created_at, sent_at) values ('reactivation:' || l1, 'back@old.co', 's', 'b', 'sent', now() - interval '3 days', now() - interval '3 days');
  j := reactivation_send_batch(); assert (j->>'sent')::int = 2 and (j->>'waiting')::int = 1, j::text;       -- new@ and unconfirmed@; recent@ waits
  assert (select status from legacy_users where email = 'left@old.co') = 'unsubscribed' and not exists (select 1 from email_outbox where to_email = 'left@old.co'), 'opted-out person mailed';
  assert (select status from legacy_users where email = 'unconfirmed@old.co') = 'sent' and (select status from legacy_users where email = 'back@old.co') = 'activated';
  update email_outbox set status = 'sent', sent_at = now() where dedupe_key like 'reactivation:%' and status = 'pending';
  insert into payments(user_id, gateway, purpose, plan_id, amount_egp, fee_egp, status, paid_at, created_at) select id, 'manual', 'subscription', pl, 200, 0, 'paid', now(), now() from auth.users where email in ('back@old.co', 'self@old.co');
  j := reactivation_analytics();
  assert (j->>'sent')::int = 3 and (j->>'activated')::int = 2 and (j->>'activated_after_email')::int = 1 and (j->>'activated_without_email')::int = 1 and (j->>'paid')::int = 1 and (j->>'revenue')::numeric = 200 and (j->>'paid_by_click')::int = 0, j::text;
  -- leaving through a CAMPAIGN link removes the person from the old-platform list too
  insert into campaign_recipients(campaign_id, email, status) values (c3, 'new@old.co', 'queued') returning * into r; perform reactivation_unsubscribe(r.token);
  assert (select status from legacy_users where email = 'new@old.co') = 'unsubscribed', 'still on the reactivation list';

  -- ===== permissions =====
  foreach v in array array['campaign_analytics()', 'campaign_people(uuid,text,text,int,int)', 'email_person(text)', 'campaign_schedule(uuid,timestamptz)', 'admin_traffic(timestamptz,timestamptz)', 'mail_attribution()', 'visit_autos(timestamptz,timestamptz)', 'visits_clean(timestamptz,timestamptz)', 'claim_emails(int)', 'campaign_tick()', 'mail_over_cap(text)'] loop
    assert not has_function_privilege('anon', v, 'execute') or v like 'admin_traffic%', 'anon can run ' || v; end loop;
  assert not has_table_privilege('authenticated', 'email_events_x', 'select') and not has_function_privilege('authenticated', 'campaign_tick()', 'execute');
  perform set_config('request.jwt.claim.sub', u1::text, true); perform set_config('request.jwt.claims', json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  begin perform email_person('two@t.co'); assert false; exception when others then assert sqlerrm like '%not allowed%', sqlerrm; end;
  begin perform campaign_people(c1); assert false; exception when others then assert sqlerrm like '%not allowed%', sqlerrm; end;
  begin perform admin_traffic(); assert false; exception when others then assert sqlerrm like '%not allowed%', sqlerrm; end;
  assert (select count(*) from campaign_analytics()) = 0 and reactivation_analytics() is null, 'student sees campaign results';
  raise notice 'analytics_accuracy: all checks passed';
end $t$;
rollback;
