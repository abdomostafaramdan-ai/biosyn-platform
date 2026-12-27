-- Template 'offer6' for campaigns: account holders get their own progress, people without an account get an old-platform wording.
-- The sender also skips anyone who subscribed after the list was built.
do $mig$
declare d text; n text;
begin
  d := pg_get_functiondef('public.campaign_mail(public.email_campaigns,text,uuid)'::regprocedure);
  if d not like '%''offer6''%' then
    n := replace(d, $a$  if c.template = 'activate' then$a$, $b$  if c.template = 'offer6' then
    declare v_uid uuid; v_done int;
    begin
      select r.user_id into v_uid from campaign_recipients r where r.token = p_token;
      if v_uid is not null and exists (select 1 from subscriptions s where s.user_id = v_uid) then
        select count(*) into v_done from lecture_progress lp where lp.user_id = v_uid and lp.completed;
      end if;
      if v_done >= 3 then subject := replace(subject, 'كل الدورات 6 أشهر', 'أكمل ما بدأته: 6 أشهر'); end if;
      html := offer6_email_html(v_first, v_done, coalesce(v_href, v_site || '/new-year'), v_site || '/unsubscribe.html?t=' || coalesce(p_token::text, ''));
      if c.audience in ('legacy_pending', 'legacy_all', 'fawaterk') then
        html := replace(html, 'أنشأت حسابك على Biosyn Eg، وبقيت خطوة واحدة لتفتح لك الدورات المسجلة كلها.', 'سبق أن سجّلت معنا في Biosyn Egypt، والآن نقدّم دوراتنا على منصتنا الجديدة biosyneg.com. اختر المدة المناسبة لك، وأنشئ حسابك بهذا البريد، ثم ابدأ التعلّم فور تأكيد الدفع.');
        html := replace(html, 'وصلتك هذه الرسالة لأن لديك حسابًا على منصة Biosyn Eg.', 'وصلتك هذه الرسالة لأنك سجّلت سابقًا في Biosyn Egypt.');
      end if;
    end;
  elsif c.template = 'activate' then$b$);
    if n = d then raise exception 'campaign_mail anchor not found'; end if;
    execute n;
  end if;
  d := pg_get_functiondef('public.campaign_send_batch(integer)'::regprocedure);
  if d not like '%''offer6''%' then
    n := replace(d, $a$      select * into m from campaign_mail(c, r.name, r.token);$a$, $b$      if c.template = 'offer6' and exists (select 1 from subscriptions s join auth.users u on u.id = s.user_id where lower(u.email::text) = lower(r.email) and s.ends_at > now()) then update campaign_recipients set status = 'skipped' where id = r.id; continue; end if;
      select * into m from campaign_mail(c, r.name, r.token);$b$);
    if n = d then raise exception 'campaign_send_batch anchor not found'; end if;
    execute n;
  end if;
end $mig$;
