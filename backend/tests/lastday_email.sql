-- The last-day sales email: name, links, legacy note, no leftovers; other templates unchanged. Runs in a transaction and leaves nothing.
begin;
do $$
declare c email_campaigns; m record; h text; tok uuid := gen_random_uuid();
begin
  h := lastday_email_html('<b>x', 'https://a.b/?x=1&y=2', 'https://a.b/u', true);
  assert h !~ '@@' and h not like '%<b>x،%' and h like '%&lt;b&gt;x، ينتهي%' and h like '%سجّلت سابقًا%', 'render';
  assert (select count(*) from regexp_matches(h, 'https://a\.b/\?x=1&amp;y=2', 'g')) = 8, 'two buttons and six covers';
  assert lastday_email_html(null, 'u', 'u') like '%font-weight:700">ينتهي العرض الليلة%', 'no name';
  insert into email_campaigns (name, subject, heading, body, cta_label, cta_url, audience, template)
    values ('t', '{name}، ينتهي العرض', 'h', 'b', 'اشترك', 'https://biosyneg.com/new-year.html?utm_source=email', 'all_students', 'lastday') returning * into c;
  select * into m from campaign_mail(c, 'عبده مصطفى', tok);
  assert m.subject = 'عبده، ينتهي العرض' and m.html like '%لديك حسابًا%' and m.html like '%unsubscribe.html?t=' || tok || '%', 'campaign_mail';
  assert m.html like '%width="1" height="1"%' and m.html not like '%href="https://biosyneg.com/new-year.html%', 'opens and clicks are tracked';
  c.template := null; select * into m from campaign_mail(c, 'عبده', null);
  assert m.html not like '%img/email/docking.jpg%', 'plain campaigns unchanged';
  assert not has_function_privilege('anon', 'lastday_email_html(text,text,text,boolean)', 'execute'), 'private';
  raise notice 'lastday email ok';
end $$;
rollback;
