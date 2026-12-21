-- Live-course contract (owner's request 2026-12-21): the contract start and end dates are agreed with the instructor
-- over WhatsApp; the platform then writes them into the final copy and emails it. Template v3 + wording in the emails.
-- Rollback: re-activate template instructor_live v2; re-apply the functions from 0165.

insert into public.contract_templates (kind, version, title, body, active)
select 'instructor_live', 3, t.title,
       replace(t.body, '1. يبدأ هذا العقد من {{start}} وينتهي في {{end}}. ويفوّض الطرف الثاني الطرف الأول في تحديد هذين التاريخين بعد التوقيع، على أن يرسل إليه النسخة النهائية من العقد متضمنةً لهما على بريده الإلكتروني.',
               '1. يبدأ هذا العقد من {{start}} وينتهي في {{end}}. ويتفق الطرفان على تاريخ البدء وتاريخ الانتهاء عبر تطبيق واتساب على الرقم المدوّن لكل منهما في صدر هذا العقد، ثم يدوّنهما الطرف الأول في النسخة النهائية من العقد ويرسلها إلى البريد الإلكتروني للطرف الثاني، ويُعد ما يُتفق عليه عبر واتساب جزءًا مكملًا لهذا العقد.'),
       true
  from public.contract_templates t
 where t.kind = 'instructor_live' and t.version = 2
   and not exists (select 1 from public.contract_templates where kind = 'instructor_live' and version = 3);
update public.contract_templates set active = false where kind = 'instructor_live' and version < 3;

-- reword the placeholder and the emails in place (the rest of each function stays as in 0165)
do $$
declare f text; d text;
begin
  foreach f in array array['public.render_contract_invite(public.contract_invites,text,text,text,text,text,text)',
                           'public.admin_create_contract_invite(text,jsonb,boolean)',
                           'public.contract_invite_sign(uuid,text,text,text,text,text,text,text,text,text,text)'] loop
    d := pg_get_functiondef(f::regprocedure);
    d := replace(d, '[يحدده الطرف الأول]', '[يُحدَّد بالاتفاق عبر واتساب]');
    d := replace(d, 'تواريخ بدء العقد وانتهائه يحددها فريق Biosyn بعد توقيعك، ثم نرسل إليك <b>النسخة النهائية من العقد</b> متضمنةً هذه التواريخ على بريدك الإلكتروني.',
                    'نتفق معك على تاريخ بدء العقد وتاريخ انتهائه عبر واتساب بعد توقيعك، ثم نرسل إليك <b>النسخة النهائية من العقد</b> متضمنةً هذين التاريخين على بريدك الإلكتروني.');
    d := replace(d, 'سيستكمل فريق Biosyn تواريخ بدء العقد وانتهائه، ثم نرسل إليك النسخة النهائية من العقد على بريدك الإلكتروني.',
                    'سيتواصل معك فريق Biosyn عبر واتساب للاتفاق على تاريخ بدء العقد وتاريخ انتهائه، ثم نرسل إليك النسخة النهائية من العقد على بريدك الإلكتروني.');
    d := replace(d, 'حدّد تواريخ العقد وابعتله النسخة النهائية.', 'اتفق معاه على التواريخ على واتساب، وبعدها اضغط «إكمال العقد».');
    execute d;
  end loop;
end $$;
