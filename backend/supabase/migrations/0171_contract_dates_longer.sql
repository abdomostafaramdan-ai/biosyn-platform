-- Fix: contract start/end were cut to 20 characters, so «يوم الجمعة الموافق 25/12/2026» became «يوم الجمعة الموافق 2».
-- Allow up to 60 characters in admin_create_contract_invite and admin_complete_contract_invite.
do $$
declare d text; f text;
begin
  foreach f in array array['public.admin_create_contract_invite(text,jsonb,boolean)', 'public.admin_complete_contract_invite(uuid,text,text)'] loop
    d := pg_get_functiondef(f::regprocedure);
    d := replace(d, '''start'', left(btrim(p_fields->>''start''), 20), ''end'', left(btrim(p_fields->>''end''), 20)',
                    '''start'', left(btrim(p_fields->>''start''), 60), ''end'', left(btrim(p_fields->>''end''), 60)');
    d := replace(d, '''start'', left(btrim(p_start), 20), ''end'', left(btrim(p_end), 20)',
                    '''start'', left(btrim(p_start), 60), ''end'', left(btrim(p_end), 60)');
    execute d;
  end loop;
end $$;
update public.contract_invites set status = 'void' where id = '5cf2f8d7-f5fb-492f-b0cc-fe61bf11ef85' and status = 'sent';
