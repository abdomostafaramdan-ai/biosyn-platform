-- Activation e-mail (activate the account, the plans, the New Year offer) for people imported from Fawaterk.
-- The rows themselves (names, e-mails, phones) are not in this public repository.
create or replace function public.activate_email_html(p_first text, p_activate text, p_cta text, p_unsub text) returns text
language plpgsql stable set search_path = public as $fn$
declare h text := $html$<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="light only"><meta name="supported-color-schemes" content="light only"><title>فعّل حسابك | Biosyn Eg</title>
<style>@media (max-width:480px){.px{padding-left:20px!important;padding-right:20px!important}.h1{font-size:26px!important;line-height:40px!important}}</style></head>
<body style="margin:0;padding:0;background:#eef0f8">
<div style="display:none;max-height:0;overflow:hidden;opacity:0">فعّل حسابك مجانًا، وشاهد المحاضرة الأولى من كل دورة مسجلة. وعرض رأس السنة متاح حتى 1 يناير 2027.</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="#eef0f8" style="background:#eef0f8"><tr><td align="center" style="padding:28px 12px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" dir="rtl" style="max-width:600px;background:#ffffff;border-radius:18px;overflow:hidden;font-family:Tahoma,'Segoe UI',Arial,sans-serif;">
<tr><td align="center" bgcolor="#010232" class="px" style="background:#010232;padding:28px 36px 34px"><a href="https://biosyneg.com" target="_blank"><img src="https://biosyneg.com/img/email-logo.png" width="150" height="47" alt="BIOSYN" style="display:block;border:0;width:150px;height:auto;color:#ffffff;font-size:22px;font-weight:800"></a>
<h1 class="h1" style="margin:28px 0 12px;font-size:30px;line-height:46px;color:#ffffff;font-weight:800">فعّل حسابك على منصة Biosyn Eg الجديدة</h1>
<p style="margin:0;font-size:16px;line-height:29px;color:#d5d7f0">سبق أن تعاملت معنا، ونسعد بعودتك إلى منصتنا الجديدة: دورات مسجلة في العلوم والمعلوماتية الحيوية والبحث، بشهادات يمكن التحقق منها.</p></td></tr>
<tr><td class="px" style="padding:30px 36px 0;text-align:right">
<p style="margin:0 0 12px;font-size:17px;line-height:30px;color:#010232;font-weight:700">{{greet}}</p>
<p style="margin:0 0 10px;font-size:16px;line-height:30px;color:#1d2050">تفعيل الحساب مجاني ولا يستغرق أكثر من دقيقة:</p>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="44" valign="top" style="padding:12px 0"><table role="presentation" cellpadding="0" cellspacing="0" border="0"><tr><td width="32" height="32" align="center" bgcolor="#010232" style="border-radius:16px;color:#c6f84a;font-size:15px;font-weight:700;line-height:32px">1</td></tr></table></td><td style="padding:12px 0;text-align:right;font-size:15px;line-height:26px;color:#1d2050"><b style="color:#010232;font-size:16px">أنشئ حسابك</b><br>استخدم هذا البريد الإلكتروني نفسه، ثم أكّده من الرسالة التي ستصلك.</td></tr>
<tr><td width="44" valign="top" style="padding:12px 0"><table role="presentation" cellpadding="0" cellspacing="0" border="0"><tr><td width="32" height="32" align="center" bgcolor="#010232" style="border-radius:16px;color:#c6f84a;font-size:15px;font-weight:700;line-height:32px">2</td></tr></table></td><td style="padding:12px 0;text-align:right;font-size:15px;line-height:26px;color:#1d2050"><b style="color:#010232;font-size:16px">شاهد المحاضرات المجانية</b><br>المحاضرة الأولى من كل دورة مسجلة متاحة لك دون اشتراك.</td></tr>
<tr><td width="44" valign="top" style="padding:12px 0"><table role="presentation" cellpadding="0" cellspacing="0" border="0"><tr><td width="32" height="32" align="center" bgcolor="#010232" style="border-radius:16px;color:#c6f84a;font-size:15px;font-weight:700;line-height:32px">3</td></tr></table></td><td style="padding:12px 0;text-align:right;font-size:15px;line-height:26px;color:#1d2050"><b style="color:#010232;font-size:16px">اختر الباقة المناسبة</b><br>باقة واحدة تفتح لك الدورات المسجلة كلها: 15 دورة و226 محاضرة.</td></tr>
</table>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="margin-top:14px"><tr><td align="center" bgcolor="#010232" style="border-radius:12px"><a href="{{activate}}" target="_blank" style="display:block;padding:17px 24px;font-size:18px;line-height:26px;font-weight:700;color:#c6f84a;text-decoration:none">فعّل حسابي مجانًا</a></td></tr></table>
</td></tr>
<tr><td class="px" style="padding:34px 36px 0;text-align:right">
<h2 style="margin:0 0 14px;font-size:20px;line-height:32px;color:#010232;font-weight:800">الباقات وعرض رأس السنة</h2>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td style="padding:0 0 10px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td bgcolor="#c6f84a" style="background:#c6f84a;border:1px solid #c6f84a;border-radius:12px;padding:14px 18px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td style="text-align:right;font-size:15px;line-height:25px;color:#1d2050"><b style="color:#010232;font-size:16px">عرض رأس السنة</b><br>سنتان كاملتان · حوالي 104 ج.م في الشهر</td><td width="118" style="text-align:left;white-space:nowrap;color:#010232;font-weight:800;font-size:21px;line-height:28px">2,499 <span style="font-size:13px">ج.م</span></td></tr></table></td></tr></table></td></tr>
<tr><td style="padding:0 0 10px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td bgcolor="#ffffff" style="background:#ffffff;border:1px solid #e1e4f1;border-radius:12px;padding:14px 18px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td style="text-align:right;font-size:15px;line-height:25px;color:#1d2050"><b style="color:#010232;font-size:16px">الباقة السنوية</b><br>12 شهرًا · حوالي 208 ج.م في الشهر</td><td width="118" style="text-align:left;white-space:nowrap;color:#010232;font-weight:800;font-size:21px;line-height:28px">2,499 <span style="font-size:13px">ج.م</span></td></tr></table></td></tr></table></td></tr>
<tr><td style="padding:0 0 10px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td bgcolor="#ffffff" style="background:#ffffff;border:1px solid #e1e4f1;border-radius:12px;padding:14px 18px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td style="text-align:right;font-size:15px;line-height:25px;color:#1d2050"><b style="color:#010232;font-size:16px">الباقة نصف السنوية</b><br>6 أشهر · حوالي 250 ج.م في الشهر</td><td width="118" style="text-align:left;white-space:nowrap;color:#010232;font-weight:800;font-size:21px;line-height:28px">1,499 <span style="font-size:13px">ج.م</span></td></tr></table></td></tr></table></td></tr>
<tr><td style="padding:0 0 10px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td bgcolor="#ffffff" style="background:#ffffff;border:1px solid #e1e4f1;border-radius:12px;padding:14px 18px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td style="text-align:right;font-size:15px;line-height:25px;color:#1d2050"><b style="color:#010232;font-size:16px">الباقة الشهرية</b><br>شهر واحد · تجربة قصيرة</td><td width="118" style="text-align:left;white-space:nowrap;color:#010232;font-weight:800;font-size:21px;line-height:28px">349 <span style="font-size:13px">ج.م</span></td></tr></table></td></tr></table></td></tr>
</table>
<p style="margin:4px 0 18px;font-size:15px;line-height:28px;color:#1d2050">عرض رأس السنة يمنحك سنتين بثمن الباقة السنوية، وينتهي يوم الجمعة 1 يناير 2027، الساعة 11:59 مساءً بتوقيت القاهرة.</p>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td align="center" bgcolor="#c6f84a" style="border-radius:12px"><a href="{{cta}}" target="_blank" style="display:block;padding:16px 24px;font-size:17px;line-height:26px;font-weight:700;color:#010232;text-decoration:none">اشترك سنتين بـ 2,499 ج.م</a></td></tr></table>
<p style="margin:14px 0 30px;font-size:14px;line-height:26px;color:#5d6088;text-align:center">لا يتجدد أي اشتراك تلقائيًا. وإذا واجهتك مشكلة في التفعيل أو الدفع، <a href="https://wa.me/201069151456" target="_blank" style="color:#2a2fb8;text-decoration:underline">راسلنا على واتساب</a>.</p>
</td></tr>
<tr><td class="px" bgcolor="#f7f8fd" style="background:#f7f8fd;padding:22px 36px 26px;text-align:right">
<p style="margin:0 0 8px;font-size:12px;line-height:21px;color:#5d6088">تشمل الباقات الدورات المسجلة فقط، ولا تشمل الدبلومات والدورات التفاعلية. باقات الاشتراك غير قابلة للاسترداد، ولا يُجمع العرض مع أكواد الخصم. يظهر السعر خارج مصر بعملة بلدك.</p>
<p style="margin:0 0 8px;font-size:12px;line-height:21px;color:#5d6088">وصلتك هذه الرسالة لأنك سبق أن سجّلت في إحدى فعاليات Biosyn أو دوراتها، أو بدأت الدفع مقابلها.<br><a href="https://biosyneg.com" style="color:#5d6088">biosyneg.com</a> · <a href="mailto:contact@biosyneg.com" style="color:#5d6088">contact@biosyneg.com</a></p>
<p style="margin:0;font-size:12px;line-height:21px"><a href="{{unsub}}" style="color:#5d6088;text-decoration:underline">إلغاء الاشتراك في الرسائل التسويقية</a></p>
</td></tr></table></td></tr></table></body></html>$html$;
begin
  return replace(replace(replace(replace(h, '{{greet}}', 'مرحبًا' || case when nullif(btrim(p_first), '') is null then '' else ' ' || esc_html(btrim(p_first)) end || '،'),
    '{{activate}}', esc_html(p_activate)), '{{cta}}', esc_html(p_cta)), '{{unsub}}', esc_html(p_unsub));
end $fn$;
revoke execute on function public.activate_email_html(text, text, text, text) from public, anon, authenticated;

do $m$ declare s text; a text; begin
  s := pg_get_functiondef('public.campaign_mail(email_campaigns,text,uuid)'::regprocedure); a := '  if c.template in (''newyear'', ''newyear_legacy'') then';
  if s not like '%activate_email_html%' then
    if position(a in s) = 0 then raise exception 'anchor 1'; end if;
    execute replace(s, a, '  if c.template = ''activate'' then
    html := activate_email_html(v_first, case when p_token is not null then email_track_url(p_token, ''teach'') else v_site || ''/login.html?mode=signup'' end, coalesce(v_href, v_site || ''/new-year''), v_site || ''/unsubscribe.html?t='' || coalesce(p_token::text, ''''));
  elsif c.template in (''newyear'', ''newyear_legacy'') then');
  end if;
  s := pg_get_functiondef('public.log_email_event(uuid,text,text)'::regprocedure); a := '    v_to := case when nullif(btrim(coalesce(c.cta_url, '''')), '''') is null then v_site';
  if s not like '%utm_campaign=activate%' then
    if position(a in s) = 0 then raise exception 'anchor 2'; end if;
    execute replace(s, a, '    v_to := case when c.template = ''activate'' and p_link = ''teach'' then v_site || ''/login.html?mode=signup&email='' || replace(replace(replace(replace(lower(btrim(cr.email)), ''%'', ''%25''), ''+'', ''%2B''), ''&'', ''%26''), ''#'', ''%23'') || ''&utm_source=campaign&utm_medium=email&utm_campaign=activate''
                 when nullif(btrim(coalesce(c.cta_url, '''')), '''') is null then v_site');
  end if;
end $m$;
