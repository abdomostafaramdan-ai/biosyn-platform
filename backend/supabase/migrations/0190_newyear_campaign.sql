-- New Year e-mail template, an "all students" audience, and the unsubscribe link working again for campaign and nurture tokens
-- (0142 had replaced reactivation_unsubscribe with a version that only knew legacy and reminder tokens).
alter table public.email_campaigns add column if not exists template text;

create or replace function public.reactivation_unsubscribe(p_token uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare v_email text;
begin
  update legacy_users set status = case when status in ('queued', 'sent', 'failed') then 'unsubscribed' else status end, note = 'unsubscribed ' || now()::date
   where token = p_token returning lower(btrim(email)) into v_email;
  if v_email is null then select lower(btrim(email)) into v_email from campaign_recipients where token = p_token; end if;
  if v_email is null then select lower(btrim(u.email)) into v_email from profiles p join auth.users u on u.id = p.id where p.unsub_token = p_token; end if;
  if v_email is null then select lower(btrim(email)) into v_email from offer_reminders where token = p_token; end if;
  if v_email is null then return false; end if;
  delete from offer_reminders where lower(btrim(email)) = v_email;
  insert into email_optouts (email, source) values (v_email, 'unsubscribe link') on conflict do nothing;
  update campaign_recipients set status = 'skipped' where lower(email) = v_email and status = 'queued';
  return true;
end $$;

create or replace function public.newyear_email_html(p_first text, p_cta text, p_unsub text) returns text
language plpgsql immutable set search_path = public as $fn$
declare h text := $html$<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="light only"><meta name="supported-color-schemes" content="light only"><title>عرض رأس السنة | Biosyn Eg</title>
<style>@media (max-width:480px){.px{padding-left:22px!important;padding-right:22px!important}.h1{font-size:27px!important;line-height:40px!important}.price{font-size:44px!important}}</style></head>
<body style="margin:0;padding:0;background:#eef0f8">
<div style="display:none;max-height:0;overflow:hidden;opacity:0">ادفع 2,499 ج.م مرة واحدة، وشاهد كل الدورات المسجلة لمدة سنتين. العرض متاح حتى 1 يناير 2027.</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="#eef0f8" style="background:#eef0f8"><tr><td align="center" style="padding:28px 12px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" dir="rtl" style="max-width:600px;background:#ffffff;border-radius:18px;overflow:hidden;font-family:Tahoma,'Segoe UI',Arial,sans-serif">
<tr><td align="center" bgcolor="#010232" class="px" style="background:#010232;padding:28px 36px 0"><a href="https://biosyneg.com" target="_blank"><img src="https://biosyneg.com/img/email-logo.png" width="150" height="47" alt="BIOSYN" style="display:block;border:0;width:150px;height:auto;color:#ffffff;font-size:22px;font-weight:800"></a></td></tr>
<tr><td align="center" bgcolor="#010232" class="px" style="background:#010232;padding:30px 36px 34px">
<p style="margin:0 0 10px;font-size:15px;line-height:24px;color:#c6f84a;font-weight:700">عرض رأس السنة</p>
<h1 class="h1" style="margin:0 0 12px;font-size:32px;line-height:48px;color:#ffffff;font-weight:800">اشترك سنة، واحصل على سنة هدية</h1>
<p style="margin:0;font-size:16px;line-height:29px;color:#d5d7f0">كل الدورات المسجلة على Biosyn Eg لمدة سنتين كاملتين، بثمن الباقة السنوية وحدها.</p>
</td></tr>
<tr><td align="center" bgcolor="#c6f84a" class="px" style="background:#c6f84a;padding:24px 36px 26px">
<p style="margin:0;font-size:16px;line-height:26px;color:#39420f"><s>4,998 ج.م</s></p>
<p class="price" style="margin:0;font-size:52px;line-height:66px;color:#010232;font-weight:800">2,499 <span style="font-size:22px">ج.م</span></p>
<p style="margin:2px 0 0;font-size:15px;line-height:26px;color:#010232">تُدفع مرة واحدة لمدة 24 شهرًا، أي حوالي 104 ج.م في الشهر</p>
</td></tr>
<tr><td class="px" style="padding:32px 36px 4px;text-align:right">
<p style="margin:0 0 14px;font-size:17px;line-height:30px;color:#010232;font-weight:700">{{greet}}</p>
<p style="margin:0 0 24px;font-size:16px;line-height:30px;color:#1d2050">إذا كانت لديك دورة تؤجلها منذ فترة، فهذا وقت مناسب للبدء. ادفع ثمن سنة واحدة، وتعلّم على مدار سنتين بالسرعة التي تناسبك.</p>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td align="center" bgcolor="#010232" style="border-radius:12px"><a href="{{cta}}" target="_blank" style="display:block;padding:17px 24px;font-size:18px;line-height:26px;font-weight:700;color:#c6f84a;text-decoration:none">احصل على العرض</a></td></tr></table>
<p style="margin:12px 0 0;font-size:14px;line-height:24px;color:#5d6088;text-align:center">ينتهي العرض يوم الجمعة 1 يناير 2027، الساعة 11:59 مساءً بتوقيت القاهرة</p>
</td></tr>
<tr><td class="px" style="padding:30px 36px 0;text-align:right">
<h2 style="margin:0 0 6px;font-size:20px;line-height:32px;color:#010232;font-weight:800">ماذا يشمل اشتراكك؟</h2>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="text-align:right">
<tr><td style="padding:14px 0;border-bottom:1px solid #e5e7f2;font-size:15px;line-height:27px;color:#1d2050"><b style="color:#010232;font-size:16px">15 دورة و226 محاضرة</b><br>في المعلوماتية الحيوية، والبيولوجيا الجزيئية، والوراثة، والمناعة، والبحث السريري، والبرمجة.</td></tr>
<tr><td style="padding:14px 0;border-bottom:1px solid #e5e7f2;font-size:15px;line-height:27px;color:#1d2050"><b style="color:#010232;font-size:16px">كل دورة مسجلة جديدة</b><br>تُفتح لك تلقائيًا طوال السنتين، دون أي رسوم إضافية.</td></tr>
<tr><td style="padding:14px 0;border-bottom:1px solid #e5e7f2;font-size:15px;line-height:27px;color:#1d2050"><b style="color:#010232;font-size:16px">شهادة لكل دورة تنهيها</b><br>برمز تحقق، ويمكنك إضافتها إلى سيرتك الذاتية وحسابك على LinkedIn.</td></tr>
<tr><td style="padding:14px 0;font-size:15px;line-height:27px;color:#1d2050"><b style="color:#010232;font-size:16px">دون تجديد تلقائي</b><br>تدفع مرة واحدة، ولا يُخصم منك أي مبلغ عند انتهاء المدة.</td></tr>
</table></td></tr>
<tr><td class="px" style="padding:18px 36px 0"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td bgcolor="#f3f5fc" style="background:#f3f5fc;border-radius:14px;padding:20px 22px;text-align:right;font-size:15px;line-height:28px;color:#1d2050">
<b style="color:#010232">لديك اشتراك سارٍ؟</b> تُضاف السنتان بعد انتهاء اشتراكك الحالي، فلا تخسر أي يوم منه.<br>
<b style="color:#010232">لم تشترك بعد؟</b> المحاضرة الأولى من كل دورة مسجلة مجانية، <a href="https://biosyneg.com/courses" target="_blank" style="color:#2a2fb8;text-decoration:underline">شاهدها قبل أن تقرر</a>.<br>
<b style="color:#010232">خارج مصر؟</b> يظهر لك السعر بعملة بلدك.</td></tr></table></td></tr>
<tr><td class="px" style="padding:26px 36px 30px;text-align:right">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td align="center" bgcolor="#c6f84a" style="border-radius:12px"><a href="{{cta}}" target="_blank" style="display:block;padding:16px 24px;font-size:17px;line-height:26px;font-weight:700;color:#010232;text-decoration:none">اشترك سنتين بـ 2,499 ج.م</a></td></tr></table>
<p style="margin:14px 0 0;font-size:14px;line-height:26px;color:#5d6088;text-align:center">إذا واجهتك أي مشكلة في الدفع، <a href="https://wa.me/201069151456" target="_blank" style="color:#2a2fb8;text-decoration:underline">راسلنا على واتساب</a> وسنساعدك.</p>
</td></tr>
<tr><td class="px" bgcolor="#f7f8fd" style="background:#f7f8fd;padding:22px 36px 26px;text-align:right">
<p style="margin:0 0 8px;font-size:12px;line-height:21px;color:#5d6088">يشمل العرض الدورات المسجلة فقط، ولا يشمل الدبلومات والدورات التفاعلية. باقات الاشتراك غير قابلة للاسترداد، ولا يُجمع العرض مع أكواد الخصم.</p>
<p style="margin:0 0 8px;font-size:12px;line-height:21px;color:#5d6088">وصلتك هذه الرسالة لأن لديك حسابًا على منصة Biosyn Eg.<br><a href="https://biosyneg.com" style="color:#5d6088">biosyneg.com</a> · <a href="mailto:contact@biosyneg.com" style="color:#5d6088">contact@biosyneg.com</a></p>
<p style="margin:0;font-size:12px;line-height:21px"><a href="{{unsub}}" style="color:#5d6088;text-decoration:underline">إلغاء الاشتراك في الرسائل التسويقية</a></p>
</td></tr></table></td></tr></table></body></html>$html$;
begin
  return replace(replace(replace(h, '{{greet}}', 'مرحبًا' || case when nullif(btrim(p_first), '') is null then '' else ' ' || esc_html(btrim(p_first)) end || '،'), '{{cta}}', esc_html(p_cta)), '{{unsub}}', esc_html(p_unsub));
end $fn$;
revoke execute on function public.newyear_email_html(text, text, text) from public, anon, authenticated;

do $m$ declare s text := pg_get_functiondef('public.campaign_mail(email_campaigns,text,uuid)'::regprocedure); a text := '  html := email_html(replace(c.heading'; begin
  if s like '%newyear_email_html%' then return; end if;
  if position(a in s) = 0 then raise exception 'anchor missing'; end if;
  s := replace(s, a, E'  if c.template = \'newyear\' then\n    html := newyear_email_html(v_first, coalesce(v_href, v_site || \'/new-year\'), v_site || \'/unsubscribe.html?t=\' || coalesce(p_token::text, \'\'));\n  else\n' || a);
  s := replace(s, E'  if p_token is not null then\n    html := replace(html, \'</body>\'', E'  end if;\n  if p_token is not null then\n    html := replace(html, \'</body>\'');
  execute s; end $m$;

do $m$ declare s text := pg_get_functiondef('public.campaign_audience(text)'::regprocedure); a text := '    union all select email, name, user_id from u where p_audience = ''instructors'''; begin
  if s like '%all_students%' then return; end if;
  if position(a in s) = 0 then raise exception 'anchor missing'; end if;
  s := replace(s, a, E'    union all select u.email, u.name, u.user_id from u join auth.users x on x.id = u.user_id where p_audience = \'all_students\' and u.role = \'student\' and x.email_confirmed_at is not null and not is_excluded_email(u.email)\n' || a);
  execute s; end $m$;
