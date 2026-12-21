-- Live-course contract (owner's request 2026-12-21): the instructor can type the course name, the number of sessions
-- and the hours per session into clause 2 himself (the admin may pre-fill them or leave them blank).
-- contract_invite_view / contract_invite_sign gain p_course, p_sessions, p_hours; what the instructor signs is saved
-- into the invite's fields. The new versions are built from the current definitions so nothing else changes.
-- Rollback: drop the two new signatures and re-apply the functions from 0165/0166 (and the anon grants of 0164).

do $$
declare d text;
begin
  -- view: accept the three values and show them in the rendered text
  d := pg_get_functiondef('public.contract_invite_view(uuid,text,text,text,text,text,text)'::regprocedure);
  d := replace(d, 'p_phone text DEFAULT NULL::text)', 'p_phone text DEFAULT NULL::text, p_course text DEFAULT NULL::text, p_sessions text DEFAULT NULL::text, p_hours text DEFAULT NULL::text)');
  d := replace(d, '  r := render_contract_invite(i, p_name,',
    '  i.fields := i.fields || jsonb_strip_nulls(jsonb_build_object(''course'', nullif(left(btrim(p_course), 160), ''''),
    ''sessions'', nullif(left(btrim(p_sessions), 10), ''''), ''hours'', nullif(left(btrim(p_hours), 10), '''')));
  r := render_contract_invite(i, p_name,');
  d := replace(d, '''course'', i.fields->>''course'', ''founder_sig''', '''course'', i.fields->>''course'', ''sessions'', i.fields->>''sessions'', ''hours'', i.fields->>''hours'', ''founder_sig''');
  drop function public.contract_invite_view(uuid, text, text, text, text, text, text);
  execute d;

  -- sign: require them and keep them with the signed contract
  d := pg_get_functiondef('public.contract_invite_sign(uuid,text,text,text,text,text,text,text,text,text,text)'::regprocedure);
  d := replace(d, 'p_id_front text, p_id_back text)', 'p_id_front text, p_id_back text, p_course text DEFAULT NULL::text, p_sessions text DEFAULT NULL::text, p_hours text DEFAULT NULL::text)');
  d := replace(d, '  r := render_contract_invite(i, v_name,',
    '  i.fields := i.fields || jsonb_strip_nulls(jsonb_build_object(''course'', nullif(left(btrim(p_course), 160), ''''),
    ''sessions'', nullif(left(btrim(p_sessions), 10), ''''), ''hours'', nullif(left(btrim(p_hours), 10), '''')));
  if length(btrim(coalesce(i.fields->>''course'', ''''))) < 2 then raise exception ''course required''; end if;
  if coalesce(i.fields->>''sessions'', '''') !~ ''^[0-9]{1,3}$'' or (i.fields->>''sessions'')::int < 1 then raise exception ''sessions required''; end if;
  if coalesce(i.fields->>''hours'', '''') !~ ''^[0-9]{1,2}([.][0-9]{1,2})?$'' or (i.fields->>''hours'')::numeric <= 0 then raise exception ''hours required''; end if;
  r := render_contract_invite(i, v_name,');
  d := replace(d, 'update contract_invites set status = ''signed'', signer_name = v_name,', 'update contract_invites set status = ''signed'', fields = i.fields, signer_name = v_name,');
  drop function public.contract_invite_sign(uuid, text, text, text, text, text, text, text, text, text, text);
  execute d;

  -- admin: the course name may be left for the instructor
  d := pg_get_functiondef('public.admin_create_contract_invite(text,jsonb,boolean)'::regprocedure);
  d := replace(d, '  if coalesce(f->>''course'', '''') = '''' then raise exception ''course required''; end if;' || chr(10), '');
  d := replace(d, '''عقد دورة «'' || (f->>''course'') || ''» للتوقيع الإلكتروني · Biosyn Eg''',
                  'coalesce(''عقد دورة «'' || (f->>''course'') || ''»'', ''عقد دورة تفاعلية'') || '' للتوقيع الإلكتروني · Biosyn Eg''');
  d := replace(d, '''أعددنا لك عقد تقديم دورة <b>«'' || esc_html(f->>''course'') || ''»</b> التفاعلية على منصة Biosyn Eg.''',
                  'coalesce(''أعددنا لك عقد تقديم دورة <b>«'' || esc_html(f->>''course'') || ''»</b> التفاعلية على منصة Biosyn Eg.'', ''أعددنا لك عقد تقديم دورة تفاعلية على منصة Biosyn Eg. اكتب في العقد اسم الدورة وعدد الجلسات ومدة كل جلسة.'')');
  execute d;
end $$;

revoke all on function public.contract_invite_view(uuid, text, text, text, text, text, text, text, text, text) from public;
grant execute on function public.contract_invite_view(uuid, text, text, text, text, text, text, text, text, text) to anon, authenticated;
revoke all on function public.contract_invite_sign(uuid, text, text, text, text, text, text, text, text, text, text, text, text, text) from public;
grant execute on function public.contract_invite_sign(uuid, text, text, text, text, text, text, text, text, text, text, text, text, text) to anon, authenticated;
