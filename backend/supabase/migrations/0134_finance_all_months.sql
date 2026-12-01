-- «الحسابات»: always return the last 12 months (months with no activity come back as zeros), not only months with payments.
do $do$
declare d text;
begin
  d := pg_get_functiondef('public.finance_data(int)'::regprocedure);
  d := replace(d, 'v_from := greatest(v_first, (v_cur - make_interval(months => greatest(least(coalesce(p_months, 12), 36), 2) - 1))::date);',
                  'v_from := (v_cur - make_interval(months => greatest(least(coalesce(p_months, 12), 36), 2) - 1))::date;');
  if position('v_from := (v_cur' in d) = 0 then raise exception 'finance_data: range line not found'; end if;
  execute d;
end $do$;
revoke all on function public.finance_data(int) from public, anon, authenticated;
select public.crm_finance();
