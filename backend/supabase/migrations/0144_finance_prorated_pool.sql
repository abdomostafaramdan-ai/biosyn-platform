-- Finance page follows the prorated instructor pool (0143): the open month's estimate uses pool_income(), and
-- 'inst_reserve' = instructors' share of money already collected for future months (keep it aside).
do $$ declare d text := pg_get_functiondef('public.finance_data'::regproc);
begin
  if position('pool_income(v_cur)' in d) = 0 then
    d := replace(d, '(select sum(sub_cash) from pay where ms = v_cur)', 'pool_income(v_cur)');
    if position('pool_income(v_cur)' in d) = 0 then raise exception 'finance_data: estimate expression not found'; end if;
  end if;
  if position('''inst_reserve''' in d) = 0 then
    d := replace(d, '''deferred'', (select round(',
      '''inst_reserve'', (select round(coalesce(sum(pool_income(g::date)), 0) * v_pct / 100, 2) from generate_series(v_cur + interval ''1 month'', v_cur + interval ''36 months'', interval ''1 month'') g),
    ''deferred'', (select round(');
    if position('''inst_reserve''' in d) = 0 then raise exception 'finance_data: deferred key not found'; end if;
  end if;
  execute d;
end $$;
