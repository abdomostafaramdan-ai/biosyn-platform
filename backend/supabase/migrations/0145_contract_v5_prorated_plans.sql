-- Contract v5: matches the prorated pool (0143). Only the definitions of the month's subscription income change.
do $$ declare t contract_templates; b text;
begin
  select * into t from contract_templates where kind = 'instructor_recorded' and active order by version desc limit 1;
  if t.id is null or t.version >= 5 then return; end if;
  b := t.body;
  b := replace(b, 'صافي دخل الاشتراكات المحصّل خلال الشهر مقسومًا', 'صافي دخل الاشتراكات المخصص للشهر مقسومًا');
  b := replace(b, 'ويدخل مبلغ الباقة كاملًا في دخل الشهر الذي دُفع فيه، أيًّا كانت مدتها (شهرية أو نصف سنوية أو سنوية)',
    'ويدخل مبلغ الباقة الشهرية كاملًا في دخل الشهر الذي دُفعت فيه، أما الباقات الأطول (نصف السنوية والسنوية وأي عرض لمدة أطول) فيُوزَّع مبلغها بالتساوي على شهور مدتها، فيدخل في دخل كل شهر جزء يساوي مبلغ الباقة مقسومًا على عدد شهورها، بدءًا من الشهر الذي يبدأ فيه الاشتراك. ويسري ذلك على المدفوعات من 1 ديسمبر 2026');
  if b = t.body or position('يُوزَّع مبلغها بالتساوي' in b) = 0 or position('المخصص للشهر' in b) = 0 then raise exception 'contract v5: clause text not found'; end if;
  insert into contract_templates (kind, version, title, body, active) values (t.kind, 5, t.title, b, true);
  update contract_templates set active = false where kind = t.kind and version < 5;
end $$;
