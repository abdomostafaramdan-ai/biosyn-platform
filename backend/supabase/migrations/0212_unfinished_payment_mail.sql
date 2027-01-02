-- One follow-up e-mail, 30 minutes after a card payment was opened and left. Off until app_settings.abandon_since holds a date:
-- only payments opened after that date count, so switching it on never mails old attempts.
create or replace function public.abandon_mail_html(p_first text, p_item text, p_foreign boolean, p_unsub text) returns text
 language sql stable set search_path to 'public' as $$
  select replace(email_html('هل ما زلت مهتمًا بالاشتراك؟', array[
    'مرحبًا ' || esc_html(coalesce(nullif(btrim(p_first), ''), 'بك')) || '،',
    'بدأت الاشتراك في <b>' || esc_html(p_item) || '</b>، ولم تكتمل عملية الدفع. إذا كنت ما زلت تفكّر، فهذه إجابات قد تفيدك قبل أن تقرر:',
    '<b>هل المحتوى مناسب لي؟</b><br>شاهد المحاضرة الأولى من أي دورة مسجلة مجانًا قبل أن تدفع، من <a href="https://biosyneg.com/courses.html?utm_source=email&amp;utm_medium=abandon" style="color:#2a2fb8">صفحة الدورات</a>.',
    '<b>هل يتجدد الاشتراك تلقائيًا؟</b><br>لا. تدفع مرة واحدة فقط، ولا يُخصم منك أي مبلغ بعد ذلك.',
    case when p_foreign then '<b>كيف أدفع من خارج مصر؟</b><br>بالبطاقة البنكية أو PayPal، ويظهر لك السعر بعملة بلدك.'
         else '<b>هل توجد طريقة أخرى للدفع؟</b><br>نعم. اختر «إنستاباي» أو «فودافون كاش» في شاشة الدفع، وارفع صورة التحويل، ونفعّل اشتراكك بعد مراجعتها.' end,
    'لديك سؤال آخر؟ <a href="https://wa.me/201069151456" style="color:#2a2fb8;font-weight:700">راسلنا على واتساب</a> وسنجيبك بأنفسنا.'],
    'أكمل اشتراكك', 'pricing.html?utm_source=email&utm_medium=abandon', p_unsub), '&utm_medium=abandon" target', '&amp;utm_medium=abandon" target')
$$;

create or replace function public.abandon_nudge() returns int
 language plpgsql security definer set search_path to 'public' as $$
declare r record; v_since timestamptz; n int := 0;
begin
  begin select nullif(value, '')::timestamptz into v_since from app_settings where key = 'abandon_since'; exception when others then v_since := null; end;
  if v_since is null then return 0; end if;
  for r in
    select distinct on (p.user_id) p.id, u.email::text email, pr.full_name, pr.unsub_token, pl.name item, coalesce(p.currency, 'EGP') <> 'EGP' abroad
      from payments p join auth.users u on u.id = p.user_id join profiles pr on pr.id = p.user_id join plans pl on pl.id = p.plan_id
     where p.gateway::text <> 'manual' and p.status::text in ('pending', 'failed') and p.purpose::text = 'subscription' and pr.role = 'student'
       and p.created_at > greatest(v_since, now() - interval '24 hours')
       and not exists (select 1 from payments z where z.user_id = p.user_id and z.created_at > now() - interval '30 minutes')
       and not exists (select 1 from payments z where z.user_id = p.user_id and z.created_at > p.created_at - interval '1 day' and (z.status::text in ('paid', 'refunded') or z.gateway::text = 'manual'))
       and not exists (select 1 from subscriptions s where s.user_id = p.user_id and s.status = 'active' and s.ends_at > now())
       and not exists (select 1 from email_outbox o where lower(o.to_email) = lower(u.email::text) and o.dedupe_key like 'abandon:%' and o.created_at > now() - interval '14 days')
       and not exists (select 1 from email_optouts o where lower(o.email) = lower(u.email::text)) and not is_excluded_email(u.email::text) and not mail_over_cap(u.email::text)
     order by p.user_id, p.created_at desc
  loop
    perform enqueue_email('abandon:' || r.id, r.email, 'هل ما زلت مهتمًا بالاشتراك في Biosyn Eg؟', abandon_mail_html(legacy_first_name(r.full_name), r.item, r.abroad, 'https://biosyneg.com/unsubscribe.html?t=' || r.unsub_token));
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.abandon_nudge() from public, anon, authenticated;
revoke all on function public.abandon_mail_html(text, text, boolean, text) from public, anon, authenticated;
do $$ begin if exists (select 1 from pg_extension where extname = 'pg_cron') then
  execute $c$ select cron.schedule('abandon-nudge', '*/10 * * * *', 'select public.abandon_nudge()') $c$; end if; end $$;
