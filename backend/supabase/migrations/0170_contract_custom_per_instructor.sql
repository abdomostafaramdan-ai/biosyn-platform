-- A contract can carry instructor-specific wording (owner's request 2026-12-22, Dr. Mostafa Shehata's contract):
--  * template 'instructor_live_shehata' v1 = the general v3 text with: clause 2 «5 basic sessions + 1 orientation
--    session», and clause 3 with fixed dates (Fri 25/12/2026 → Fri 29/1/2027) instead of «agreed over WhatsApp»;
--  * admin_create_contract_invite accepts fields.template_kind to use such a template;
--  * when the dates are already in the contract, the emails say so (no WhatsApp step) and signing makes the copy final.
-- Rollback: delete the template row (only if no invite uses it); re-apply admin_create/contract_invite_sign from 0166-0169.

insert into public.contract_templates (kind, version, title, body, active)
select 'instructor_live_shehata', 1, t.title,
       replace(replace(t.body,
         'في عدد {{sessions}} جلسات مباشرة عبر الإنترنت، مدة كل منها {{hours}} ساعة',
         'في عدد {{sessions}} جلسات أساسية مباشرة عبر الإنترنت، بالإضافة إلى جلسة تعريفية (Orientation) واحدة، مدة كل منها {{hours}} ساعة'),
         '1. يبدأ هذا العقد من {{start}} وينتهي في {{end}}. ويتفق الطرفان على تاريخ البدء وتاريخ الانتهاء عبر تطبيق واتساب على الرقم المدوّن لكل منهما في صدر هذا العقد، ثم يدوّنهما الطرف الأول في النسخة النهائية من العقد ويرسلها إلى البريد الإلكتروني للطرف الثاني، ويُعد ما يُتفق عليه عبر واتساب جزءًا مكملًا لهذا العقد.',
         '1. يبدأ هذا العقد من {{start}} وينتهي في {{end}}.'),
       false
  from public.contract_templates t
 where t.kind = 'instructor_live' and t.version = 3
   and not exists (select 1 from public.contract_templates where kind = 'instructor_live_shehata');

do $$
declare d text;
begin
  -- admin: optional template_kind; email wording when the dates are set
  d := pg_get_functiondef('public.admin_create_contract_invite(text,jsonb,boolean)'::regprocedure);
  d := replace(d, 'select id into t from contract_templates where kind = ''instructor_live'' and active order by version desc limit 1;',
    'if coalesce(p_fields->>''template_kind'', '''') like ''instructor\_live\_%'' then
    select id into t from contract_templates where kind = p_fields->>''template_kind'' order by version desc limit 1;
  else
    select id into t from contract_templates where kind = ''instructor_live'' and active order by version desc limit 1;
  end if;');
  d := replace(d, '''نتفق معك على تاريخ بدء العقد وتاريخ انتهائه عبر واتساب بعد توقيعك، ثم نرسل إليك <b>النسخة النهائية من العقد</b> متضمنةً هذين التاريخين على بريدك الإلكتروني.''',
    'case when f->>''start'' is not null and f->>''end'' is not null then ''مدة العقد: من <b>'' || esc_html(f->>''start'') || ''</b> إلى <b>'' || esc_html(f->>''end'') || ''</b>. وبعد توقيعك تصلك نسخة من العقد على بريدك الإلكتروني.''
          else ''نتفق معك على تاريخ بدء العقد وتاريخ انتهائه عبر واتساب بعد توقيعك، ثم نرسل إليك <b>النسخة النهائية من العقد</b> متضمنةً هذين التاريخين على بريدك الإلكتروني.'' end');
  execute d;

  -- sign: with the dates already in, the signed copy is the final one
  d := pg_get_functiondef('public.contract_invite_sign(uuid,text,text,text,text,text,text,text,text,text,text,text,text,text)'::regprocedure);
  d := replace(d, 'signature_png = p_signature, id_front_path = p_id_front,',
    'final_body = case when i.fields->>''start'' is not null and i.fields->>''end'' is not null then r->>''body'' end,
         final_sha256 = case when i.fields->>''start'' is not null and i.fields->>''end'' is not null then r->>''sha256'' end,
         completed_at = case when i.fields->>''start'' is not null and i.fields->>''end'' is not null then now() end,
         signature_png = p_signature, id_front_path = p_id_front,');
  d := replace(d, '''سيتواصل معك فريق Biosyn عبر واتساب للاتفاق على تاريخ بدء العقد وتاريخ انتهائه، ثم نرسل إليك النسخة النهائية من العقد على بريدك الإلكتروني.''',
    'case when i.fields->>''start'' is not null and i.fields->>''end'' is not null then ''هذه هي النسخة النهائية من العقد، ويمكنك فتحها وتحميلها بصيغة PDF من الرابط التالي في أي وقت.''
          else ''سيتواصل معك فريق Biosyn عبر واتساب للاتفاق على تاريخ بدء العقد وتاريخ انتهائه، ثم نرسل إليك النسخة النهائية من العقد على بريدك الإلكتروني.'' end');
  d := replace(d, '''». اتفق معاه على التواريخ على واتساب، وبعدها اضغط «إكمال العقد».''',
    '''».'' || case when i.fields->>''start'' is not null and i.fields->>''end'' is not null then '' العقد نهائي بتواريخه.'' else '' اتفق معاه على التواريخ على واتساب، وبعدها اضغط «إكمال العقد».'' end');
  execute d;
end $$;
