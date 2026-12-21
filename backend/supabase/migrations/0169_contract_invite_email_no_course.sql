-- Fix: when the admin leaves the course name for the instructor, the invite email read «أعددنا لك عقد تقديم دورة «» …»
-- because esc_html(null) returns '' (not null), so the coalesce fallback never applied. Test on the null course itself.
do $$
declare d text;
begin
  d := pg_get_functiondef('public.admin_create_contract_invite(text,jsonb,boolean)'::regprocedure);
  d := replace(d, 'coalesce(''أعددنا لك عقد تقديم دورة <b>«'' || esc_html(f->>''course'') || ''»</b> التفاعلية على منصة Biosyn Eg.'',',
                  'coalesce(case when f->>''course'' is not null then ''أعددنا لك عقد تقديم دورة <b>«'' || esc_html(f->>''course'') || ''»</b> التفاعلية على منصة Biosyn Eg.'' end,');
  execute d;
end $$;
