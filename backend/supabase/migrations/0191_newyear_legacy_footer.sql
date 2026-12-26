-- The New Year template for people of the previous platform: same mail, a footer that says why they receive it.
do $m$ declare s text := pg_get_functiondef('public.campaign_mail(email_campaigns,text,uuid)'::regprocedure); a text := '  if c.template = ''newyear'' then'; b text := 'coalesce(p_token::text, ''''));' || E'\n  else'; begin
  if s not like '%newyear_legacy%' then
    if position(a in s)=0 or position(b in s)=0 then raise exception 'anchor missing'; end if;
    s := replace(s, a, '  if c.template in (''newyear'', ''newyear_legacy'') then');
    s := replace(s, b, 'coalesce(p_token::text, ''''));' || E'\n    if c.template = ''newyear_legacy'' then html := replace(html, ''وصلتك هذه الرسالة لأن لديك حسابًا على منصة Biosyn Eg.'', ''وصلتك هذه الرسالة لأنك كنت مسجلًا على منصتنا السابقة Biosyn Egypt.''); end if;\n  else');
    execute s; end if; end $m$;
