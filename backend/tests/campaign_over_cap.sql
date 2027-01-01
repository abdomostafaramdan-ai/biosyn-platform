-- The weekly cap holds unless that one campaign is allowed past it; unsubscribed people are never mailed. Leaves nothing behind.
begin;
do $$
declare a uuid; b uuid; s text;
begin
  update email_campaigns set status = 'paused' where status = 'sending';
  insert into email_outbox (dedupe_key, to_email, subject, body_html, status, sent_at) select 'campaign:cap' || g, 'cap-test@example.com', 's', 'h', 'sent', now() from generate_series(1, 3) g;
  insert into email_campaigns (name, subject, heading, body, audience, status, started_at) values ('a', 's', 'h', 'b', 'all_students', 'sending', now()) returning id into a;
  insert into email_campaigns (name, subject, heading, body, audience, status, started_at, ignore_cap) values ('b', 's', 'h', 'b', 'all_students', 'sending', now(), true) returning id into b;
  insert into email_optouts (email) values ('cap-out@example.com');
  insert into campaign_recipients (campaign_id, email) values (a, 'cap-test@example.com'), (b, 'cap-test@example.com'), (b, 'cap-out@example.com');
  update site_content set data = data || '{"total_daily_cap":100000}' where key = 'reactivation';
  perform campaign_send_batch(50);
  select string_agg(c.name || ':' || split_part(r.email, '@', 1) || '=' || r.status, ' ' order by c.name, r.email) into s from campaign_recipients r join email_campaigns c on c.id = r.campaign_id where c.id in (a, b);
  assert s = 'a:cap-test=skipped b:cap-out=skipped b:cap-test=sent', s;
  raise notice 'cap ok';
end $$;
rollback;
