-- Dr. Mostafa Shehata's contract (owner's request 2026-12-22): the instructor fills in the number of orientation
-- sessions himself (0, 1, 2, …). Template instructor_live_shehata v2 has a {{orientation}} blank; view/sign take
-- p_orientation; signing requires it (0 allowed) only when the contract's text has that blank.
-- Rollback: delete template instructor_live_shehata v2 (if unused); re-apply the functions from 0168/0170.

insert into public.contract_templates (kind, version, title, body, active)
select 'instructor_live_shehata', 2, t.title,
       replace(t.body,
         'في عدد {{sessions}} جلسات أساسية مباشرة عبر الإنترنت، بالإضافة إلى جلسة تعريفية (Orientation) واحدة، مدة كل منها {{hours}} ساعة',
         'في عدد {{sessions}} جلسات أساسية، وعدد {{orientation}} جلسة تعريفية (Orientation)، مباشرة عبر الإنترنت، مدة كل منها {{hours}} ساعة'),
       false
  from public.contract_templates t
 where t.kind = 'instructor_live_shehata' and t.version = 1
   and not exists (select 1 from public.contract_templates where kind = 'instructor_live_shehata' and version = 2);

do $$
declare d text;
begin
  -- render: fill {{orientation}}
  d := pg_get_functiondef('public.render_contract_invite(public.contract_invites,text,text,text,text,text,text)'::regprocedure);
  d := replace(d, '(''hours'', nullif(f->>''hours'', '''')),', '(''hours'', nullif(f->>''hours'', '''')),
      (''orientation'', nullif(f->>''orientation'', '''')),');
  execute d;

  -- view: accept p_orientation and return it
  d := pg_get_functiondef('public.contract_invite_view(uuid,text,text,text,text,text,text,text,text,text)'::regprocedure);
  d := replace(d, 'p_hours text DEFAULT NULL::text)', 'p_hours text DEFAULT NULL::text, p_orientation text DEFAULT NULL::text)');
  d := replace(d, '''hours'', nullif(left(btrim(p_hours), 10), '''')));', '''hours'', nullif(left(btrim(p_hours), 10), ''''), ''orientation'', nullif(left(btrim(p_orientation), 3), '''')));');
  d := replace(d, '''hours'', i.fields->>''hours'', ''founder_sig''', '''hours'', i.fields->>''hours'', ''orientation'', i.fields->>''orientation'', ''founder_sig''');
  drop function public.contract_invite_view(uuid, text, text, text, text, text, text, text, text, text);
  execute d;

  -- sign: accept p_orientation; required (0 allowed) when the text has the blank
  d := pg_get_functiondef('public.contract_invite_sign(uuid,text,text,text,text,text,text,text,text,text,text,text,text,text)'::regprocedure);
  d := replace(d, 'p_hours text DEFAULT NULL::text)', 'p_hours text DEFAULT NULL::text, p_orientation text DEFAULT NULL::text)');
  d := replace(d, '''hours'', nullif(left(btrim(p_hours), 10), '''')));', '''hours'', nullif(left(btrim(p_hours), 10), ''''), ''orientation'', nullif(left(btrim(p_orientation), 3), '''')));
  if position(''{{orientation}}'' in (select body from contract_templates where id = i.template_id)) > 0
     and coalesce(i.fields->>''orientation'', '''') !~ ''^[0-9]{1,2}$'' then raise exception ''orientation required''; end if;');
  drop function public.contract_invite_sign(uuid, text, text, text, text, text, text, text, text, text, text, text, text, text);
  execute d;
end $$;

revoke all on function public.contract_invite_view(uuid, text, text, text, text, text, text, text, text, text, text) from public;
grant execute on function public.contract_invite_view(uuid, text, text, text, text, text, text, text, text, text, text) to anon, authenticated;
revoke all on function public.contract_invite_sign(uuid, text, text, text, text, text, text, text, text, text, text, text, text, text, text) from public;
grant execute on function public.contract_invite_sign(uuid, text, text, text, text, text, text, text, text, text, text, text, text, text, text) to anon, authenticated;
