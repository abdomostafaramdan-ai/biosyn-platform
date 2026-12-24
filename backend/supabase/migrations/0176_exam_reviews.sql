-- Hand-marked short answers and the result email for graded forms (first: Research School exam, owner's request 2026-12-24).
-- Marks are kept per submission; nothing is mailed to a student until mail_exam_result is called without p_test_to.
-- (Marks and feedback are data and are not kept in this public repository.)
-- Rollback: drop function mail_exam_result(uuid, text); drop table form_reviews.
create table if not exists public.form_reviews (
  submission_id uuid primary key references public.form_submissions(id) on delete cascade,
  display_name text not null,
  essay jsonb not null,             -- [{q, your, m, of, note, model}]
  strengths text, improve text[] not null default '{}',
  mailed_at timestamptz, created_at timestamptz not null default now()
);
alter table public.form_reviews enable row level security;
revoke all on public.form_reviews from anon;
drop policy if exists form_reviews_admin on public.form_reviews;
create policy form_reviews_admin on public.form_reviews for all using (is_admin()) with check (is_admin());

create or replace function public.mail_exam_result(p_sub uuid, p_test_to text default null) returns text
language plpgsql security definer set search_path to 'public' as $$
declare
  s form_submissions; r form_reviews; g jsonb; x jsonb; i text; v_to text; v_mcq numeric; v_mof numeric; v_es numeric; v_eof numeric; v_tot numeric; v_of numeric;
  l text[]; b text;
  h text := '<b style="display:block;font-size:17px;color:#010232;margin-top:10px">';
  box text := '<span style="display:block;padding:12px 14px;border-radius:10px;background:#f7f8fc;font-size:14px;line-height:24px">';
  en text := '<span dir="ltr" style="display:block;text-align:left">';
begin
  select * into s from form_submissions where id = p_sub; select * into r from form_reviews where submission_id = p_sub;
  if s.id is null or r.submission_id is null then raise exception 'no review'; end if;
  v_to := coalesce(p_test_to, lower(btrim(s.data->>'البريد الإلكتروني')));
  v_mcq := s.score::numeric; v_mof := s.max_score::numeric;
  select sum((e->>'m')::numeric), sum((e->>'of')::numeric) into v_es, v_eof from jsonb_array_elements(r.essay) e;
  v_tot := v_mcq + v_es; v_of := v_mof + v_eof;
  l := array['مرحبًا <b>' || esc_html(r.display_name) || '</b>،',
    'نشكرك على أداء امتحان أساسيات البحث العلمي ضمن Research School. فيما يلي نتيجتك، وتصحيح إجاباتك، والنقاط التي ننصح بالعمل عليها.',
    '<span style="display:block;padding:16px;border-radius:12px;background:#f3fbd9;border:1px solid #d8ef94;text-align:center"><b style="font-size:26px;color:#010232" dir="ltr">' || trim_scale(v_tot) || ' / ' || trim_scale(v_of) || '</b><br><b>' || round(v_tot / v_of * 100) || '% · ' || case when v_tot / v_of >= .7 then 'اجتياز بنجاح ✓' else 'لم يتحقق حد الاجتياز (70%)' end || '</b><br>الاختيار من متعدد: <b dir="ltr">' || trim_scale(v_mcq) || ' / ' || trim_scale(v_mof) || '</b> · الأسئلة المقالية: <b dir="ltr">' || trim_scale(v_es) || ' / ' || trim_scale(v_eof) || '</b></span>',
    h || 'أولًا: أسئلة الاختيار من متعدد</b>'];
  if exists (select 1 from jsonb_array_elements(s.graded::jsonb) q where not (q->>'ok')::boolean) then
    for g in select q from jsonb_array_elements(s.graded::jsonb) q where not (q->>'ok')::boolean loop
      l := l || (box || en || '<b>' || esc_html(g->>'label') || '</b></span>إجابتك: ' || en || '✗ ' || esc_html(coalesce(g->>'your', '—')) || '</span>الإجابة الصحيحة: ' || en || '✓ <b>' || esc_html(g->>'answer') || '</b></span></span>');
    end loop;
    l := l || 'بقية إجاباتك في هذا القسم صحيحة.'::text;
  else l := l || 'جميع إجاباتك في هذا القسم صحيحة. أحسنت!'::text; end if;
  l := l || (h || 'ثانيًا: الأسئلة المقالية</b>');
  for x in select e from jsonb_array_elements(r.essay) e loop
    b := box || en || '<b>' || esc_html(x->>'q') || '</b></span>إجابتك: ' || en || esc_html(x->>'your') || '</span>الدرجة: <b dir="ltr">' || (x->>'m') || ' / ' || (x->>'of') || '</b>';
    if (x->>'m')::numeric < (x->>'of')::numeric then b := b || '<br>الملاحظة: ' || esc_html(x->>'note') || '<br>إجابة نموذجية: ' || en || '<b>' || esc_html(x->>'model') || '</b></span>'; end if;
    l := l || (b || '</span>');
  end loop;
  l := l || (h || 'ثالثًا: نقاط القوة وما ننصح بالعمل عليه</b>') || ('<b>نقاط القوة:</b> ' || esc_html(r.strengths));
  b := '<b>ما ننصح بالعمل عليه:</b>'; foreach i in array r.improve loop b := b || '<br>• ' || esc_html(i); end loop;
  l := l || b || 'اجتياز الامتحان شرط للانضمام إلى المجموعة البحثية، وسنوافيك بالخطوة التالية عند تحديدها.'::text
         || 'إذا كان لديك استفسار عن التصحيح، فراسلنا على contact@biosyneg.com.'::text;
  perform enqueue_email('exam:' || p_sub || case when p_test_to is not null then ':test:' || extract(epoch from clock_timestamp())::bigint else '' end, v_to,
    case when p_test_to is not null then '[نموذج للمراجعة] ' else '' end || 'نتيجة امتحان أساسيات البحث العلمي | Research School', email_html('نتيجة امتحانك وتصحيح إجاباتك', l));
  if p_test_to is null then update form_reviews set mailed_at = now() where submission_id = p_sub; end if;
  return v_to || ' ' || trim_scale(v_tot);
end $$;
revoke all on function public.mail_exam_result(uuid, text) from public, anon, authenticated;
