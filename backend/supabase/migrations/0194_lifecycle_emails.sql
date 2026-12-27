-- Two lifecycle e-mails: help with an unfinished payment, and renewal with the New Year offer.
CREATE OR REPLACE FUNCTION public.lifecycle_email_html(p_kind text, p_first text, p_plan text, p_code text, p_day text, p_cta text, p_unsub text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public'
AS $function$
declare
  v_ab boolean := p_kind = 'abandoned'; v_head text; v_sub text; v_main text; v_pre text; v_why text; v_terms text := '';
  v_wa text; p_open text := '<p style="margin:0 0 14px;font-size:16px;line-height:30px;color:#1d2050">';
begin
  v_wa := 'https://wa.me/201069151456?text=' || (select string_agg('%' || upper(encode(substring(b from i for 1), 'hex')), '' order by i)
    from (select convert_to(case when v_ab then 'مرحبًا، واجهتني مشكلة في إتمام الدفع على Biosyn Eg' else 'مرحبًا، أريد تجديد اشتراكي في Biosyn Eg' end, 'UTF8') b) x, generate_series(1, length(x.b)) i);
  if v_ab then
    v_pre := 'لم تكتمل عملية الدفع. راسلنا على واتساب وسنساعدك على إتمامها.';
    v_head := 'نساعدك على إتمام اشتراكك'; v_sub := 'لم تكتمل عملية الدفع، ولذلك لم يُفعّل اشتراكك بعد.';
    v_why := 'وصلتك هذه الرسالة لأنك بدأت عملية دفع على منصة Biosyn Eg ولم تكتمل.';
    v_main := p_open || 'لاحظنا أنك بدأت الاشتراك في <b>' || esc_html(p_plan) || '</b> يوم ' || esc_html(p_day) || '، ولم تكتمل عملية الدفع.</p>'
      || p_open || 'إذا واجهتك أي مشكلة، فراسلنا على واتساب وسنحلها معك خطوة بخطوة.</p>'
      || '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td align="center" bgcolor="#010232" style="border-radius:12px"><a href="' || v_wa || '" target="_blank" style="display:block;padding:17px 24px;font-size:18px;line-height:26px;font-weight:700;color:#c6f84a;text-decoration:none">راسلنا على واتساب</a></td></tr></table>'
      || '<h2 style="margin:30px 0 4px;font-size:19px;line-height:30px;color:#010232;font-weight:800">حلول سريعة قد تفيدك</h2>'
      || '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="text-align:right">'
      || '<tr><td style="padding:14px 0;border-bottom:1px solid #e5e7f2;font-size:15px;line-height:27px;color:#1d2050"><b style="color:#010232;font-size:16px">رُفضت بطاقتك؟</b><br>جرّب المحفظة الإلكترونية أو فوري من صفحة الدفع نفسها.</td></tr>'
      || '<tr><td style="padding:14px 0;border-bottom:1px solid #e5e7f2;font-size:15px;line-height:27px;color:#1d2050"><b style="color:#010232;font-size:16px">تفضّل التحويل المباشر؟</b><br>يمكنك داخل مصر الدفع عبر إنستاباي أو فودافون كاش، ثم رفع صورة التحويل.</td></tr>'
      || '<tr><td style="padding:14px 0;font-size:15px;line-height:27px;color:#1d2050"><b style="color:#010232;font-size:16px">خُصم المبلغ ولم يُفعّل الاشتراك؟</b><br>أرسل إلينا صورة الإيصال على واتساب، وسنراجع العملية فورًا.</td></tr></table>'
      || case when p_code in ('annual', 'newyear-2y') then '<p style="margin:16px 0 0;font-size:15px;line-height:28px;color:#1d2050;background:#f3f9e2;border-radius:12px;padding:14px 18px">حتى الجمعة 1 يناير 2027، تحصل على <b>سنتين</b> بثمن الباقة السنوية.</p>' else '' end
      || '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="margin-top:22px"><tr><td align="center" bgcolor="#c6f84a" style="border-radius:12px"><a href="' || esc_html(p_cta) || '" target="_blank" style="display:block;padding:16px 24px;font-size:17px;line-height:26px;font-weight:700;color:#010232;text-decoration:none">أكمل اشتراكك</a></td></tr></table>'
      || '<p style="margin:16px 0 30px;font-size:14px;line-height:26px;color:#5d6088;text-align:center">إذا غيّرت رأيك، فلا يلزمك أي إجراء.</p>';
  else
    v_pre := 'تقدّمك في الدورات محفوظ. جدّد الآن، واحصل على سنتين بثمن سنة واحدة حتى 1 يناير 2027.';
    v_head := 'تابع التعلّم من حيث توقفت'; v_sub := 'انتهى اشتراكك، وتقدّمك في الدورات ما زال محفوظًا.';
    v_why := 'وصلتك هذه الرسالة لأن لديك حسابًا واشتراكًا سابقًا على منصة Biosyn Eg.';
    v_terms := '<p style="margin:0 0 8px;font-size:12px;line-height:21px;color:#5d6088">يشمل العرض الدورات المسجلة فقط، ولا يشمل الدبلومات والدورات التفاعلية. باقات الاشتراك غير قابلة للاسترداد، ولا يُجمع العرض مع أكواد الخصم. يظهر السعر خارج مصر بعملة بلدك.</p>';
    v_main := p_open || 'انتهى اشتراكك في <b>' || esc_html(p_plan) || '</b> يوم ' || esc_html(p_day) || '. بعد التجديد، تعود إليك الدورات المسجلة كلها، وتكمل من آخر محاضرة وصلت إليها.</p>'
      || p_open || 'وبمناسبة رأس السنة، يمكنك التجديد لمدة سنتين بثمن الباقة السنوية:</p>'
      || '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td align="center" bgcolor="#c6f84a" style="background:#c6f84a;border-radius:14px;padding:20px 18px 22px"><p style="margin:0;font-size:15px;line-height:25px;color:#39420f"><s>4,998 ج.م</s></p><p style="margin:0;font-size:42px;line-height:54px;color:#010232;font-weight:800">2,499 <span style="font-size:19px">ج.م</span></p><p style="margin:2px 0 0;font-size:15px;line-height:26px;color:#010232">تُدفع مرة واحدة لمدة 24 شهرًا، أي حوالي 104 ج.م في الشهر</p></td></tr></table>'
      || '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="margin-top:18px"><tr><td align="center" bgcolor="#010232" style="border-radius:12px"><a href="' || esc_html(p_cta) || '" target="_blank" style="display:block;padding:17px 24px;font-size:18px;line-height:26px;font-weight:700;color:#c6f84a;text-decoration:none">جدّد اشتراكك لمدة سنتين</a></td></tr></table>'
      || '<p style="margin:12px 0 0;font-size:14px;line-height:24px;color:#5d6088;text-align:center">ينتهي العرض يوم الجمعة 1 يناير 2027، الساعة 11:59 مساءً بتوقيت القاهرة</p>'
      || '<p style="margin:26px 0 0;font-size:15px;line-height:28px;color:#1d2050;background:#f3f5fc;border-radius:12px;padding:16px 18px"><b style="color:#010232">تفضّل مدة أقصر؟</b> يمكنك تجديد الباقة الشهرية بـ 349 ج.م، أو نصف السنوية بـ 1,499 ج.م. <a href="https://biosyneg.com/pricing.html?utm_source=campaign&amp;utm_medium=email&amp;utm_campaign=renewal" target="_blank" style="color:#2a2fb8;text-decoration:underline">اطّلع على الباقات</a>.</p>'
      || '<p style="margin:18px 0 30px;font-size:14px;line-height:26px;color:#5d6088;text-align:center">لا يتجدد الاشتراك تلقائيًا. وإذا احتجت إلى مساعدة، <a href="' || v_wa || '" target="_blank" style="color:#2a2fb8;text-decoration:underline">راسلنا على واتساب</a>.</p>';
  end if;
  return '<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="light only"><title>' || v_head || ' | Biosyn Eg</title><style>@media (max-width:480px){.px{padding-left:20px!important;padding-right:20px!important}.h1{font-size:25px!important;line-height:38px!important}}</style></head><body style="margin:0;padding:0;background:#eef0f8"><div style="display:none;max-height:0;overflow:hidden;opacity:0">' || v_pre || '</div>'
    || '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="#eef0f8" style="background:#eef0f8"><tr><td align="center" style="padding:28px 12px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" dir="rtl" style="max-width:600px;background:#ffffff;border-radius:18px;overflow:hidden;font-family:Tahoma,''Segoe UI'',Arial,sans-serif">'
    || '<tr><td align="center" bgcolor="#010232" class="px" style="background:#010232;padding:28px 36px 32px"><a href="https://biosyneg.com" target="_blank"><img src="https://biosyneg.com/img/email-logo.png" width="150" height="47" alt="BIOSYN" style="display:block;border:0;width:150px;height:auto;color:#ffffff;font-size:22px;font-weight:800"></a><h1 class="h1" style="margin:26px 0 10px;font-size:29px;line-height:44px;color:#ffffff;font-weight:800">' || v_head || '</h1><p style="margin:0;font-size:16px;line-height:28px;color:#d5d7f0">' || v_sub || '</p></td></tr>'
    || '<tr><td class="px" style="padding:30px 36px 0;text-align:right"><p style="margin:0 0 12px;font-size:17px;line-height:30px;color:#010232;font-weight:700">مرحبًا' || case when nullif(btrim(p_first), '') is null then '' else ' ' || esc_html(btrim(p_first)) end || '،</p>' || v_main || '</td></tr>'
    || '<tr><td class="px" bgcolor="#f7f8fd" style="background:#f7f8fd;padding:22px 36px 26px;text-align:right">' || v_terms || '<p style="margin:0 0 8px;font-size:12px;line-height:21px;color:#5d6088">' || v_why || '<br><a href="https://biosyneg.com" style="color:#5d6088">biosyneg.com</a> · <a href="mailto:contact@biosyneg.com" style="color:#5d6088">contact@biosyneg.com</a></p><p style="margin:0;font-size:12px;line-height:21px"><a href="' || esc_html(p_unsub) || '" style="color:#5d6088;text-decoration:underline">إلغاء الاشتراك في الرسائل التسويقية</a></p></td></tr></table></td></tr></table></body></html>';
end $function$;
revoke execute on function public.lifecycle_email_html(text, text, text, text, text, text, text) from public, anon, authenticated;

-- the second button of the payment-help mail goes to the plans page
do $m$ declare s text := pg_get_functiondef('public.log_email_event(uuid,text,text)'::regprocedure); a text := 'v_to := case when c.template = ''activate'' and p_link = ''teach'''; begin
  if s like '%''abandoned''%' then return; end if;
  if position(a in s) = 0 then raise exception 'anchor missing'; end if;
  execute replace(s, a, 'v_to := case when c.template = ''abandoned'' and p_link = ''teach'' then v_site || ''/pricing.html?utm_source=campaign&utm_medium=email&utm_campaign=payment_help''
                 when c.template = ''activate'' and p_link = ''teach''');
end $m$;
