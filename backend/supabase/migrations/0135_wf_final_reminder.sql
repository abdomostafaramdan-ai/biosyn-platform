-- White Friday · final reminder (1 Dec, ends 23:59): everyone on the list except people who already used BIOSYN.
-- Same audience as bf_last_call. The email carries the promo code in a big box; the code and the button both open
-- pricing?code=BIOSYN&copy=1, which copies the code and applies it automatically at checkout.
insert into email_campaigns (name, subject, heading, body, cta_label, cta_url, audience, status)
select 'WF · تذكير نهائي (1 ديسمبر)',
  '{name}، تذكير أخير: خصم 70% بينتهي النهارده الساعة 11:59 م',
  'آخر تذكير: العرض بيخلص النهارده ⏳',
  E'خصم **70%** على باقات Biosyn بينتهي النهارده الساعة **11:59 مساءً**، وبعدها الأسعار بترجع لطبيعتها.\n%%CODEBOX%%\n• الباقة الشهرية: **105 جنيه** بدل 349\n• الباقة نصف السنوية: **450 جنيه** بدل 1,499\n• الباقة السنوية: **1,260 جنيه** بدل 4,199\n\nاضغط الزرار: هننسخلك الكود، وهيتطبق تلقائيًا لما تختار الباقة وتدفع.\n\nلو انت مشترك بالفعل، تقدر تستخدم نفس الكود وتمد اشتراكك أو تنقل للباقة السنوية.',
  'انسخ الكود وفعّل الخصم',
  'pricing.html?code=BIOSYN&copy=1&utm_source=campaign&utm_medium=email&utm_campaign=wf_final',
  'bf_everyone', 'draft'
where not exists (select 1 from email_campaigns where name = 'WF · تذكير نهائي (1 ديسمبر)');

create or replace function public.wf_final_mail(c email_campaigns, p_name text, p_token uuid)
returns table(subject text, html text) language plpgsql stable security definer set search_path = public as $$
declare
  v_site text := rtrim(coalesce(nullif((select value from app_settings where key = 'site_url'), ''), 'https://biosyneg.com'), '/');
  v_href text := case when p_token is not null then email_track_url(p_token, 'cta') else v_site || '/' || c.cta_url end;
  v_box text;
begin
  select m.subject, m.html into subject, html from campaign_mail(c, p_name, p_token) m;
  v_box := '<table role="presentation" align="center" cellpadding="0" cellspacing="0" border="0" style="margin:6px auto 16px"><tr>'
    || '<td align="center" style="border:2px dashed #5b8f0a;border-radius:14px;background:#f4fbe6;padding:14px 28px">'
    || '<div style="font-size:12px;line-height:18px;color:#5d6088;margin:0 0 4px">كود الخصم</div>'
    || '<a href="' || esc_html(v_href) || '" target="_blank" dir="ltr" style="font-family:''Courier New'',Courier,monospace;font-size:32px;line-height:40px;font-weight:800;letter-spacing:6px;color:#010232;text-decoration:none">BIOSYN</a>'
    || '<div style="font-size:12px;line-height:18px;color:#5d6088;margin:6px 0 0">اضغط مطوّلًا على الكود لنسخه، أو اضغط الزرار وهننسخه لك</div>'
    || '</td></tr></table>';
  html := regexp_replace(html, '<p[^>]*>%%CODEBOX%%</p>', v_box);
  html := replace(html, '%%CODEBOX%%', v_box);
  return next;
end $$;
revoke all on function public.wf_final_mail(email_campaigns, text, uuid) from public, anon, authenticated;

create or replace function public.wf_final_call(p_test text default null)
returns json language plpgsql security definer set search_path = public as $$
declare c email_campaigns; r record; m record; v_n int := 0; v_start timestamptz := now() + interval '30 seconds';
begin
  if (session_user = 'authenticator' or coalesce(auth.role(), '') in ('anon', 'authenticated')) and not is_admin() then raise exception 'not allowed'; end if;
  select * into c from email_campaigns where name = 'WF · تذكير نهائي (1 ديسمبر)' for update;
  if c.id is null then raise exception 'campaign missing'; end if;
  if p_test is not null then
    select * into m from wf_final_mail(c, 'عبده', null);
    perform enqueue_email('wf-final-test:' || now()::text, p_test, '[تجربة] ' || m.subject, m.html);
    return json_build_object('test', p_test);
  end if;
  if c.status <> 'draft' then return json_build_object('skipped', true); end if;

  insert into campaign_recipients (campaign_id, email, name, user_id)
  select distinct on (x.email) c.id, x.email, x.name, x.user_id from (
    select a.email, a.name, a.user_id from campaign_audience('all_users') a
    union all select a.email, a.name, a.user_id from campaign_audience('legacy_all') a
    union all select a.email, a.name, a.user_id from campaign_audience('newsletter') a
    union all select lower(btrim(f.email)), f.name, null::uuid from freelance_contacts f) x
  where not is_excluded_email(x.email) and valid_email(x.email)
    and not exists (select 1 from email_optouts o where o.email = lower(x.email))
    and not exists (select 1 from payments p join auth.users u on u.id = p.user_id join coupons cp on cp.id = p.coupon_id
                     where upper(cp.code) = 'BIOSYN' and p.status = 'paid' and lower(u.email) = x.email)
  order by x.email, x.user_id nulls last
  on conflict do nothing;

  -- most engaged first: recent sign-ups and people who opened/clicked earlier campaigns
  for r in
    select cr.*, row_number() over (order by
             case when exists (select 1 from auth.users u where lower(u.email) = cr.email and u.created_at > timestamptz '2026-11-24 00:00+02') then 0
                  when exists (select 1 from email_events e join campaign_recipients c2 on c2.id = e.ref_id
                                where e.source = 'campaign' and lower(c2.email) = cr.email) then 1
                  else 2 end, cr.email) - 1 as i
      from campaign_recipients cr where cr.campaign_id = c.id and cr.status = 'queued'
  loop
    select * into m from wf_final_mail(c, r.name, r.token);
    perform enqueue_email('campaign:' || r.id, r.email, m.subject, m.html);
    update email_outbox set send_after = v_start + r.i * interval '700 milliseconds' where dedupe_key = 'campaign:' || r.id;
    update campaign_recipients set status = 'sent', sent_at = now() where id = r.id;
    v_n := v_n + 1;
  end loop;
  update email_campaigns set status = 'done', total = v_n, sent = v_n, started_at = v_start, finished_at = now() where id = c.id;
  return json_build_object('recipients', v_n, 'starts', v_start);
end $$;
revoke all on function public.wf_final_call(text) from public, anon, authenticated;
