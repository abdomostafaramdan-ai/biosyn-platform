-- Electronic signing of the interactive (live) course instructor contract by link (owner's request 2026-12-21).
-- The admin prepares a contract for one instructor (course, sessions, dates, fee) and the platform emails a private
-- link (sign.html?t=<token>). The instructor opens it without an account, fills in his identity details, draws his
-- signature and signs. The signed text, its SHA-256, time, IP and browser are kept with the invite.
-- Rollback: drop table contract_invites cascade; drop functions render_contract_invite, admin_create_contract_invite,
-- contract_invite_view, contract_invite_sign, admin_set_founder_signature; delete from contract_templates where kind = 'instructor_live';
-- delete from app_settings where key = 'founder_signature'.

create table if not exists public.contract_invites (
  id uuid primary key default gen_random_uuid(),
  token uuid not null unique default gen_random_uuid(),
  kind text not null default 'instructor_live',
  template_id uuid not null references public.contract_templates(id),
  email text not null,
  fields jsonb not null default '{}',
  status text not null default 'sent' check (status in ('sent', 'signed', 'void')),
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '30 days',
  viewed_at timestamptz,
  signer_name text, nationality text, id_type text check (id_type in ('national_id', 'passport')), id_number text,
  address text, phone text,
  body text, body_sha256 text, signature_png text, signed_at timestamptz, ip text, user_agent text
);
alter table public.contract_invites enable row level security;
drop policy if exists contract_invites_admin on public.contract_invites;
create policy contract_invites_admin on public.contract_invites for all using (is_admin()) with check (is_admin());

insert into public.contract_templates (kind, version, title, body, active)
select 'instructor_live', 1, 'عقد اتفاق تقديم دورة تدريبية تفاعلية', $body$
عقد اتفاق تقديم دورة تدريبية تفاعلية
تاريخ العقد: {{date}}
أولًا: شركة بايو ساين للوساطة الإلكترونية (Biosyn Eg)، شركة ذات مسؤولية محدودة، مقيدة بالسجل التجاري برقم 27878، ومقرها مركز الإبداع الرقمي بجامعة الزقازيق، مدينة الزقازيق، محافظة الشرقية، ويمثلها قانونًا السيد/ عبده مصطفى محمد بصفته المدير. (طرف أول)
ثانيًا: السيد/ة {{name}}، الجنسية: {{nationality}}، {{id_label}}: {{id_number}}، المقيم في {{address}}، هاتف/واتساب: {{phone}}، البريد الإلكتروني: {{email}}. (طرف ثانٍ)
تمهيد
يدير الطرف الأول منصة Biosyn Eg (biosyneg.com)، وهي منصة تعليمية إلكترونية في المجالين العلمي والطبي، تقدّم ضمن خدماتها برامج تفاعلية مباشرة خاصة بها، تتولى تصميمها وتسعيرها وتسويقها وبيعها للطلاب. ويمتلك الطرف الثاني الخبرة العلمية والعملية اللازمة لتدريس الدورة موضوع هذا العقد.
وقد رغب الطرف الأول في الاستفادة من الخدمات التي يقدمها الطرف الثاني، ولاقت تلك الرغبة قبولًا لدى الطرف الثاني. وبعد أن أقر الطرفان بأهليتهما القانونية الكاملة للتعاقد والتصرف، اتفقا وتراضيا على إبرام هذا العقد وفقًا للبنود والشروط الآتية:
البند الأول (التمهيد)
يُعتبر التمهيد السابق جزءًا لا يتجزأ من هذا العقد ومتممًا ومكملًا له.
البند الثاني (موضوع العقد)
يلتزم الطرف الثاني بتقديم دورة «{{course}}» لعملاء الطرف الأول، في عدد {{sessions}} جلسات مباشرة عبر الإنترنت، مدة كل منها {{hours}} ساعة، وفقًا للمواعيد والمنهج اللذين يتفق عليهما الطرفان كتابيًا، ويُعتبر المنهج ملحقًا بهذا العقد.
البند الثالث (مدة العقد)
1. يبدأ هذا العقد من {{start}} وينتهي في {{end}}، ويبدأ تسويق الدورة من تاريخ {{marketing}}.
2. ينتهي العقد بانتهاء مدته ولا يتجدد تلقائيًا. وإذا رغب الطرفان في الاستمرار، يكون ذلك بعقد جديد.
البند الرابع (المقابل المالي)
1. يستحق الطرف الثاني مقابلًا إجماليًا ثابتًا قدره {{fee}} جنيه مصري ({{fee_words}} فقط لا غير) عن الدورة كاملة، أيًّا كان عدد الطلاب المسجلين فيها.
2. يُدفع المقابل على دفعتين: الأولى {{half}} جنيه عند بداية الدورة، والثانية {{half}} جنيه بعد انتهائها بأسبوع.
3. يتم السداد بتحويل بنكي أو عبر محفظة إلكترونية (مثل فودافون كاش) يحددها الطرف الثاني كتابيًا، ويُعتبر إيصال التحويل مخالصة بالمبلغ المحوَّل.
4. يخضع المقابل للضرائب المقررة قانونًا، ويخصم الطرف الأول ما يلزمه القانون بخصمه منها ويسلّم الطرف الثاني ما يثبت ذلك.
5. لا يحق للطرف الثاني تحصيل أي مبالغ من الطلاب مباشرة مقابل الدورة أو أي جزء منها.
البند الخامس (التزامات الطرف الثاني)
1. يضمن الطرف الثاني حصوله على المؤهلات العلمية والخبرات اللازمة لتقديم الدورة.
2. يلتزم بتقديم الدورة بنفسه، ولا يجوز له الاستعانة بالغير دون موافقة كتابية من الطرف الأول.
3. يلتزم بمواعيد الجلسات، ويُخصم 3% من المقابل المالي عن كل جلسة يتأخر عنها أو يتغيب عنها دون عذر مقبول. فإذا كان التأخير أو الغياب لعذر قهري أو طارئ، تُعوَّض الجلسة في موعد لاحق يتفق عليه الطرفان دون أي خصم.
4. يلتزم بالرد على أسئلة الطلاب طوال مدة الدورة عبر القنوات التي يحددها الطرف الأول.
5. يلتزم بعدم التواصل مع طلاب الطرف الأول لبيع دورات أو خدمات خاصة به أو لجهة أخرى طوال مدة العقد.
6. يلتزم بالمحافظة على سمعة الطرف الأول، والامتناع عن أي تصرف من شأنه الإساءة إليه أو إلى عملائه.
البند السادس (التزامات الطرف الأول)
1. تسويق الدورة وتسجيل الطلاب وتحصيل الرسوم منهم.
2. توفير منصة البث وتسجيل الجلسات، وإنشاء مجموعة تواصل لطلاب الدورة.
3. إصدار الشهادات للطلاب الذين يتمون الدورة.
4. سداد المقابل المالي للطرف الثاني في مواعيده المحددة في البند الرابع.
البند السابع (الملكية الفكرية)
1. يحتفظ الطرف الثاني بحقوق الملكية الفكرية للمحتوى العلمي الذي يُعدّه، ويمنح الطرف الأول طوال مدة العقد حق استخدامه وعرضه وتسويق الدورة إلكترونيًا أو ميدانيًا، ووضع علامته التجارية عليه عند عرضه على منصته.
2. يحتفظ طلاب الدورة بحق الوصول إلى تسجيلات جلساتها مدى الحياة. ولا يحق للطرف الأول عرض هذه التسجيلات أو نشرها، أو أي شروح تخص الطرف الثاني، لغير طلاب الدورة إلا بموافقة كتابية منه أو بعقد جديد.
3. يخضع كل ما يتعلق بحقوق الملكية الفكرية ولم يرد عليه نص في هذا العقد لأحكام قانون حماية حقوق الملكية الفكرية رقم 82 لسنة 2002. ويتحمل الطرف المخالف المسؤولية القانونية كاملة مع التعويض الجابر للضرر.
البند الثامن (السرية وحماية البيانات)
يلتزم الطرف الثاني بالمحافظة على سرية المعلومات المالية وغير المالية الخاصة بالطرف الأول، ومضمون الدورة، وبيانات الطلاب، وعدم إفشائها أو استخدامها في غير أغراض هذا العقد، وذلك طوال مدة العقد وبعد انتهائه، مع الالتزام بأحكام قانون حماية البيانات الشخصية رقم 151 لسنة 2020.
البند التاسع (طبيعة العلاقة)
يؤدي الطرف الثاني الخدمات موضوع هذا العقد باستقلالية ودون تبعية للطرف الأول، ولا يُعد هذا العقد عقد عمل، ولا ينشئ بين الطرفين علاقة عمل أو شراكة أو وكالة.
البند العاشر (الفسخ والشرط الجزائي)
1. يُعتبر هذا العقد مفسوخًا من تلقاء نفسه، دون حاجة إلى تنبيه أو إنذار أو حكم قضائي، إذا أخل الطرف الثاني بأي من التزاماته الجوهرية الواردة في البنود الخامس والسابع والثامن، بعد إخطاره كتابيًا وعدم تداركه الإخلال خلال سبعة أيام.
2. يحق للطرف الأول فسخ العقد في حالة تكرار شكاوى الطلاب الموثقة ضد الطرف الثاني بسبب ضعف المحتوى أو الخدمة، بعد التحقيق فيها ومواجهة الطرفين والتأكد من أنها شكاوى غير كيدية.
3. يحق للطرف الثاني فسخ العقد إذا لم يلتزم الطرف الأول بسداد مستحقاته في مواعيدها، بعد إخطاره كتابيًا ومضي سبعة أيام دون سداد.
4. إذا فسخ الطرف الأول العقد دون سبب أو إخلال من الطرف الثاني، يستحق الطرف الثاني كامل المقابل المالي.
5. لا يجوز للطرف الثاني الانسحاب من الدورة أو إنهاء العقد قبل انتهاء مدته إلا بإخطار كتابي قبلها بشهر على الأقل وموافقة كتابية من الطرف الأول. فإن انسحب دون ذلك، سقط حقه في أي مستحقات لم تُصرف عن الجلسات المتبقية، والتزم بأن يؤدي للطرف الأول تعويضًا اتفاقيًا (شرطًا جزائيًا) قدره 10,000 جنيه مصري (عشرة آلاف جنيه مصري).
البند الحادي عشر (القوة القاهرة)
لا يُسأل أي من الطرفين عن التأخير أو عدم التنفيذ الناتج عن قوة قاهرة أو سبب أجنبي لا يد له فيه. ويلتزم الطرف المتأثر بإخطار الطرف الآخر فور حدوثها، ويتفق الطرفان على مواعيد بديلة للجلسات المتأثرة.
البند الثاني عشر (الإخطارات والتوقيع الإلكتروني)
تُعتبر المراسلات والإخطارات بين الطرفين صحيحة ومنتجة لآثارها إذا أُرسلت إلى البريد الإلكتروني أو رقم الواتساب المدوّن لكل منهما في صدر هذا العقد، ما لم يخطر أحدهما الآخر كتابيًا بتغييرها. ويُقر الطرفان بأن التوقيع الإلكتروني على هذا العقد عبر منصة الطرف الأول توقيع ملزم لهما، وله ذات حجية التوقيع الكتابي.
البند الثالث عشر (القانون الواجب التطبيق والاختصاص)
يخضع هذا العقد لأحكام القانون المصري، ويُطبَّق القانون المدني المصري فيما لم يرد بشأنه نص فيه. ويسعى الطرفان إلى حل أي خلاف وديًا، فإن تعذر ذلك تختص محكمة الزقازيق الابتدائية ودوائرها بنظر أي نزاع ينشأ عن هذا العقد أو يتعلق بتفسيره أو تنفيذه.
البند الرابع عشر (نسخ العقد)
حُرر هذا العقد إلكترونيًا، ويحصل كل طرف على نسخة منه للعمل بموجبها عند اللزوم. ولا يُعتد بأي تعديل عليه إلا إذا كان مكتوبًا وموقّعًا من الطرفين.
$body$, true
where not exists (select 1 from public.contract_templates where kind = 'instructor_live');

-- the founder's signature image (data URL), copied here by an admin's dashboard so the public signing page can show it
create or replace function public.admin_set_founder_signature(p_png text)
returns void language plpgsql security definer set search_path to 'public' as $function$
begin
  if not is_admin() then raise exception 'admin only'; end if;
  if p_png !~ '^data:image/(png|jpeg);base64,' or length(p_png) > 600000 then raise exception 'bad image'; end if;
  insert into app_settings (key, value) values ('founder_signature', p_png)
  on conflict (key) do update set value = excluded.value;
end $function$;
revoke all on function public.admin_set_founder_signature(text) from public, anon;
grant execute on function public.admin_set_founder_signature(text) to authenticated;

create or replace function public.render_contract_invite(i public.contract_invites, p_name text, p_nationality text, p_id_type text,
                                                         p_id_number text, p_address text, p_phone text)
returns json language plpgsql stable security definer set search_path to 'public', 'extensions' as $function$
declare t contract_templates; b text; f jsonb := i.fields; v text; k text;
        blank text := '.......................';
        fee numeric := coalesce(nullif(i.fields->>'fee', '')::numeric, 12000);
begin
  select * into t from contract_templates where id = i.template_id;
  b := btrim(t.body, E'\n');
  for k, v in select * from (values
      ('date', to_char(coalesce(i.signed_at, now()) at time zone 'Africa/Cairo', 'DD/MM/YYYY')),
      ('name', nullif(btrim(coalesce(p_name, f->>'name', '')), '')),
      ('nationality', nullif(btrim(coalesce(p_nationality, '')), '')),
      ('id_label', case when p_id_type = 'passport' then 'رقم جواز السفر' else 'الرقم القومي' end),
      ('id_number', nullif(btrim(coalesce(p_id_number, '')), '')),
      ('address', nullif(btrim(coalesce(p_address, '')), '')),
      ('phone', nullif(btrim(coalesce(p_phone, f->>'phone', '')), '')),
      ('email', i.email),
      ('course', nullif(f->>'course', '')),
      ('sessions', nullif(f->>'sessions', '')),
      ('hours', nullif(f->>'hours', '')),
      ('start', nullif(f->>'start', '')),
      ('end', nullif(f->>'end', '')),
      ('marketing', nullif(f->>'marketing', '')),
      ('fee', to_char(fee, 'FM999,999,999')),
      ('half', to_char(fee / 2, 'FM999,999,999')),
      ('fee_words', coalesce(nullif(f->>'fee_words', ''), case when fee = 12000 then 'اثنا عشر ألف جنيه مصري' else to_char(fee, 'FM999,999,999') || ' جنيه مصري' end))
    ) x(a, c) loop
    b := replace(b, '{{' || k || '}}', coalesce(v, blank));
  end loop;
  return json_build_object('title', t.title, 'version', t.version, 'body', b, 'sha256', encode(digest(b, 'sha256'), 'hex'));
end $function$;
revoke all on function public.render_contract_invite(public.contract_invites, text, text, text, text, text, text) from public, anon, authenticated;

-- admin: prepare a contract for one instructor and (optionally) email the signing link
create or replace function public.admin_create_contract_invite(p_email text, p_fields jsonb, p_send boolean default true)
returns json language plpgsql security definer set search_path to 'public' as $function$
declare v contract_invites; t uuid; v_email text := lower(btrim(coalesce(p_email, ''))); f jsonb;
begin
  if not is_admin() then raise exception 'admin only'; end if;
  if not valid_email(v_email) then raise exception 'bad email'; end if;
  select id into t from contract_templates where kind = 'instructor_live' and active order by version desc limit 1;
  if t is null then raise exception 'no template'; end if;
  f := jsonb_strip_nulls(jsonb_build_object(
    'name', left(btrim(p_fields->>'name'), 120), 'phone', left(btrim(p_fields->>'phone'), 30), 'course', left(btrim(p_fields->>'course'), 160),
    'sessions', left(btrim(p_fields->>'sessions'), 10), 'hours', left(btrim(p_fields->>'hours'), 10),
    'start', left(btrim(p_fields->>'start'), 20), 'end', left(btrim(p_fields->>'end'), 20), 'marketing', left(btrim(p_fields->>'marketing'), 20),
    'fee', nullif(regexp_replace(coalesce(p_fields->>'fee', ''), '[^0-9.]', '', 'g'), ''), 'fee_words', left(btrim(p_fields->>'fee_words'), 120)));
  if coalesce(f->>'course', '') = '' then raise exception 'course required'; end if;
  insert into contract_invites (template_id, email, fields, created_by) values (t, v_email, f, auth.uid()) returning * into v;
  if p_send then
    perform enqueue_email('cinvite:' || v.id, v_email, 'عقد دورة «' || (f->>'course') || '» للتوقيع الإلكتروني · Biosyn Eg',
      email_html('عقد الدورة جاهز للتوقيع', array[
        'مرحبًا' || coalesce(' ' || esc_html(split_part(f->>'name', ' ', 1)), '') || '،',
        'أعددنا لك عقد تقديم دورة <b>«' || esc_html(f->>'course') || '»</b> التفاعلية على منصة Biosyn Eg.',
        'افتح الرابط، واقرأ بنود العقد، ثم أكمل بياناتك ووقّع إلكترونيًا. لا يحتاج ذلك إلى إنشاء حساب، ويستغرق دقيقتين تقريبًا.',
        'الرابط خاص بك وصالح لمدة 30 يومًا. وبعد التوقيع تصلك نسخة من العقد على بريدك الإلكتروني.'],
        'مراجعة العقد وتوقيعه', 'sign.html?t=' || v.token));
  end if;
  return json_build_object('id', v.id, 'token', v.token, 'path', 'sign.html?t=' || v.token);
end $function$;
revoke all on function public.admin_create_contract_invite(text, jsonb, boolean) from public, anon;
grant execute on function public.admin_create_contract_invite(text, jsonb, boolean) to authenticated;

-- public: open an invite by its token (and preview the text with the details typed so far)
create or replace function public.contract_invite_view(p_token uuid, p_name text default null, p_nationality text default null,
  p_id_type text default 'national_id', p_id_number text default null, p_address text default null, p_phone text default null)
returns json language plpgsql security definer set search_path to 'public' as $function$
declare i contract_invites; r json; sig text;
begin
  select * into i from contract_invites where token = p_token;
  if i.id is null or i.status = 'void' then return json_build_object('state', 'invalid'); end if;
  sig := (select value from app_settings where key = 'founder_signature');
  if i.status = 'signed' then
    return json_build_object('state', 'signed', 'id', i.id, 'title', (select title from contract_templates where id = i.template_id),
      'version', (select version from contract_templates where id = i.template_id), 'body', i.body, 'body_sha256', i.body_sha256,
      'signer_name', i.signer_name, 'signer_email', i.email, 'signature_png', i.signature_png, 'signed_at', i.signed_at, 'ip', i.ip, 'founder_sig', sig);
  end if;
  if i.expires_at < now() then return json_build_object('state', 'expired'); end if;
  if i.viewed_at is null then update contract_invites set viewed_at = now() where id = i.id; end if;
  r := render_contract_invite(i, p_name, p_nationality, p_id_type, p_id_number, p_address, p_phone);
  return (r::jsonb || jsonb_build_object('state', 'open', 'id', i.id, 'email', i.email, 'name', i.fields->>'name', 'phone', i.fields->>'phone',
                                         'course', i.fields->>'course', 'founder_sig', sig))::json;
end $function$;
revoke all on function public.contract_invite_view(uuid, text, text, text, text, text, text) from public;
grant execute on function public.contract_invite_view(uuid, text, text, text, text, text, text) to anon, authenticated;

-- public: sign an invite
create or replace function public.contract_invite_sign(p_token uuid, p_sha256 text, p_name text, p_nationality text, p_id_type text,
  p_id_number text, p_address text, p_phone text, p_signature text)
returns json language plpgsql security definer set search_path to 'public' as $function$
declare i contract_invites; r json; h json; v_ip text; v_ua text; a record;
        v_name text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
        v_num text := upper(regexp_replace(coalesce(p_id_number, ''), '[^0-9A-Za-z]', '', 'g'));
begin
  select * into i from contract_invites where token = p_token for update;
  if i.id is null or i.status = 'void' then raise exception 'invalid link'; end if;
  if i.status = 'signed' then return json_build_object('id', i.id, 'already', true); end if;
  if i.expires_at < now() then raise exception 'link expired'; end if;
  if length(v_name) < 5 or array_length(string_to_array(v_name, ' '), 1) < 3 then raise exception 'type your full name'; end if;
  if coalesce(p_id_type, '') not in ('national_id', 'passport') then raise exception 'id type'; end if;
  if p_id_type = 'national_id' and not valid_egyptian_nid(v_num) then raise exception 'invalid national id'; end if;
  if p_id_type = 'passport' and v_num !~ '^[A-Z0-9]{6,15}$' then raise exception 'invalid passport number'; end if;
  if length(btrim(coalesce(p_address, ''))) < 5 then raise exception 'address required'; end if;
  if length(btrim(coalesce(p_nationality, ''))) < 2 then raise exception 'nationality required'; end if;
  if length(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g')) < 8 then raise exception 'phone required'; end if;
  if p_signature !~ '^data:image/png;base64,' or length(p_signature) < 1500 or length(p_signature) > 400000 then raise exception 'draw your signature'; end if;
  r := render_contract_invite(i, v_name, btrim(p_nationality), p_id_type, v_num, btrim(p_address), btrim(p_phone));
  if r->>'sha256' <> p_sha256 then raise exception 'contract changed, reload the page'; end if;
  begin h := current_setting('request.headers', true)::json; exception when others then h := null; end;
  v_ip := split_part(coalesce(h->>'cf-connecting-ip', h->>'x-forwarded-for', h->>'x-real-ip', ''), ',', 1);
  v_ua := left(coalesce(h->>'user-agent', ''), 300);
  update contract_invites set status = 'signed', signer_name = v_name, nationality = left(btrim(p_nationality), 40), id_type = p_id_type,
         id_number = v_num, address = left(btrim(p_address), 200), phone = left(btrim(p_phone), 30), body = r->>'body', body_sha256 = r->>'sha256',
         signature_png = p_signature, signed_at = now(), ip = nullif(v_ip, ''), user_agent = nullif(v_ua, '')
   where id = i.id;
  perform enqueue_email('csigned:' || i.id, i.email, 'نسخة من عقد الدورة الموقّع · Biosyn Eg',
    email_html('تم توقيع العقد ✓', array[
      'أهلاً ' || esc_html(split_part(v_name, ' ', 1)) || '، وقّعت إلكترونيًا على <b>' || esc_html(r->>'title') || '</b> الخاص بدورة <b>«' || esc_html(coalesce(i.fields->>'course', '')) || '»</b>.',
      'تاريخ التوقيع: <span dir="ltr">' || to_char(now() at time zone 'Africa/Cairo', 'YYYY-MM-DD HH24:MI') || '</span> (بتوقيت القاهرة) · رقم العقد: <span dir="ltr">' || upper(left(i.id::text, 8)) || '</span>',
      'يمكنك فتح العقد الموقّع وتحميله بصيغة PDF في أي وقت من الرابط نفسه.'], 'عرض العقد الموقّع', 'sign.html?t=' || i.token));
  for a in select id from profiles where role = 'admin' loop
    perform notify_user(a.id, 'n:csigned:' || i.id || ':' || a.id, 'success', '✍️ تم توقيع عقد دورة تفاعلية',
      v_name || ' وقّع عقد دورة «' || coalesce(i.fields->>'course', '') || '».', 'admin.html#contracts');
  end loop;
  return json_build_object('id', i.id);
end $function$;
revoke all on function public.contract_invite_sign(uuid, text, text, text, text, text, text, text, text) from public;
grant execute on function public.contract_invite_sign(uuid, text, text, text, text, text, text, text, text) to anon, authenticated;
