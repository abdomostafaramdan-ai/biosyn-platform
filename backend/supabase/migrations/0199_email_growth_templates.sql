-- Email growth, part 2: the template (Biosyn identity: navy #010232, lime #c6f84a, white, same as the earlier emails) and the copy of 6 campaign angles + 6 follow-ups.
-- Prices, course names and course counts are read live, so an email can never quote an old price.
-- «offer» exists only while a plan has sale_ends in the future; otherwise growth_mail refuses to build it.

create or replace function public.growth_copy(p_kind text)
returns jsonb language sql stable set search_path to 'public' as $$
  select case p_kind
  when 'courses' then jsonb_build_object('a', '{name}، {n} دورة علمية في اشتراك واحد', 'b', 'ما الدورة التي تناسب تخصصك؟', 'pre', 'اختر مجالك، وشاهد المحاضرة الأولى من أي دورة مجانًا.',
    'head', 'تعلّم المهارة التي تنقص دراستك', 'path', '/pricing.html', 'cta', 'اختر باقتك وابدأ', 'fields', true, 'list', true, 'plans', true,
    'p', jsonb_build_array('تمنحك الكلية الأساس النظري. أما تحليل البيانات الحيوية، وقراءة الأبحاث، وتصميم الدراسات، فهي مهارات تحتاج إلى شرح منظّم وتطبيق.',
      'في Biosyn Eg تجد {n} دورة مسجلة في هذه المجالات، يقدّمها محاضرون متخصصون، ويفتحها لك اشتراك واحد.'),
    'pts', jsonb_build_array(jsonb_build_array('تطبيق، لا مشاهدة فقط', 'دورات Python و R موجّهة إلى البيانات البيولوجية، ودورة في الالتحام الجزيئي وتصميم الأدوية.'),
      jsonb_build_array('شهادة لكل دورة تنهيها', 'تحمل رمز تحقق، ويمكنك إضافتها إلى سيرتك الذاتية وحسابك على LinkedIn.'),
      jsonb_build_array('اسأل المحاضر', 'اكتب سؤالك من صفحة الدورة، ويجيبك محاضرها.')))
  when 'career' then jsonb_build_object('a', '{name}، ماذا بعد البكالوريوس؟', 'b', 'مهارات يطلبها سوق العمل من خريج العلوم', 'pre', 'ابدأ بمهارة واحدة يمكنك إثباتها.',
    'head', 'شهادتك بداية، ومهارتك هي ما يميّزك', 'path', '/pricing.html', 'cta', 'ابدأ بناء مهاراتك', 'fields', true, 'list', true, 'plans', true,
    'p', jsonb_build_array('عند التقديم إلى معمل أو شركة أو فريق بحثي، تُسأل غالبًا عمّا تستطيع تنفيذه، لا عن المواد التي درستها فقط.',
      'اختر مهارة قريبة من تخصصك، وتعلّمها خطوة بخطوة، ثم أضفها إلى سيرتك الذاتية بشهادة يمكن التحقق منها.'),
    'pts', jsonb_build_array(jsonb_build_array('مهارات للعمل من المعمل', 'أساسيات معامل أطفال الأنابيب، والأحياء الدقيقة، والأحياء الجزيئية.'),
      jsonb_build_array('مهارات للعمل من الحاسوب', 'Python و R والمعلوماتية الحيوية، وهي مهارات يمكن استخدامها في العمل الحر أيضًا.'),
      jsonb_build_array('إثبات واضح', 'لكل شهادة رمز تحقق، فتستطيع أي جهة التأكد منها.')))
  when 'skills' then jsonb_build_object('a', 'من بيانات خام إلى نتيجة تفهمها', 'b', '{name}، ابدأ المعلوماتية الحيوية من الصفر', 'pre', 'Python و R والالتحام الجزيئي، من الأساسيات إلى التطبيق.',
    'head', 'حلّل بياناتك البيولوجية بنفسك', 'path', '/pricing.html', 'cta', 'ابدأ التطبيق الآن', 'list', true, 'plans', true, 'slugs', jsonb_build_array('python-in-bioinformatics', 'r-language-in-bioinformatics', 'structural-bioinformatics-molecular-docking-drug-design', 'computational-biology'),
    'p', jsonb_build_array('كثير من الأبحاث اليوم يعتمد على بيانات لا تُقرأ بالعين: تتابعات، وتعبير جيني، وبنى بروتينية.',
      'لا تحتاج إلى خلفية في البرمجة كي تبدأ. ابدأ بدورة Python أو R، ثم انتقل إلى الأحياء الحاسوبية والالتحام الجزيئي.'),
    'pts', jsonb_build_array(jsonb_build_array('ابدأ من حيث أنت', 'شاهد المحاضرة الأولى من كل دورة مجانًا، واختر المستوى المناسب لك.'),
      jsonb_build_array('تعلّم بسرعتك', 'المحاضرات مسجلة، وتقدّمك محفوظ، فتعود إلى أي جزء متى احتجت إليه.')))
  when 'cv' then jsonb_build_object('a', '{name}، ما السطر القادم في سيرتك الذاتية؟', 'b', 'سيرة علمية أقوى، بخطوات يمكن إثباتها', 'pre', 'شهادة برمز تحقق لكل دورة تنهيها.',
    'head', 'أضف إلى سيرتك ما يمكن إثباته', 'path', '/pricing.html', 'cta', 'اختر دورتك الأولى', 'list', true, 'plans', true,
    'p', jsonb_build_array('«أجيد البحث العلمي» جملة يكتبها كثيرون. أما «أنهيت دورة في تصميم الدراسات السريرية»، ومعها شهادة قابلة للتحقق، فهي معلومة محددة.',
      'أنهِ دورة واحدة، وأضف شهادتها إلى سيرتك وحسابك على LinkedIn، ثم انتقل إلى التالية بالاشتراك نفسه.'),
    'pts', jsonb_build_array(jsonb_build_array('شهادة لكل دورة', 'لا يوجد حد لعدد الدورات المسجلة التي تنهيها خلال اشتراكك.'),
      jsonb_build_array('رمز تحقق', 'يفتح صفحة على المنصة تؤكد صحة الشهادة.')))
  when 'research' then jsonb_build_object('a', 'كيف تقرأ ورقة بحثية دون أن تضيع بين سطورها؟', 'b', '{name}، أساسيات البحث التي ستحتاج إليها في الماجستير', 'pre', 'قراءة الأبحاث، ومنهجية البحث، وتصميم الدراسات.',
    'head', 'ابدأ طريقك في البحث العلمي', 'path', '/pricing.html', 'cta', 'ابدأ دورات البحث العلمي', 'list', true, 'plans', true, 'slugs', jsonb_build_array('how-to-read-a-research-paper', 'research-methodology-in-clinical-research', 'study-design-in-clinical-research', 'some-concepts-in-clinical-research'),
    'p', jsonb_build_array('سواء كنت تستعد لمشروع التخرج أو الماجستير أو أول ورقة علمية، فالبداية واحدة: أن تقرأ بحثًا وتفهم كيف صُمّم وماذا أثبت.',
      'جمعنا لك مسارًا قصيرًا يبدأ بقراءة الورقة البحثية، ثم منهجية البحث، ثم تصميم الدراسات.'),
    'pts', jsonb_build_array(jsonb_build_array('مسار مرتّب', 'أربع دورات يكمل بعضها بعضًا، بدلًا من مقاطع متفرقة.'),
      jsonb_build_array('محاضرون من المجال', 'ويمكنك إرسال أسئلتك إليهم من صفحة الدورة.')))
  when 'offer' then jsonb_build_object('a', '{name}، {offer_lead}{offer_months} بـ {offer_price} ج.م', 'b', 'ينتهي {offer_end}: كل الدورات بـ {offer_price} ج.م بدلًا من {offer_old}', 'pre', 'ينتهي العرض {offer_end}، الساعة {offer_time}، ثم تعود الأسعار إلى قيمتها الأصلية.',
    'head', '{offer_head}', 'path', '/pricing.html', 'cta', 'احصل على العرض', 'offer', true, 'list', true,
    'p', jsonb_build_array('ينتهي {offer_title} <b>{offer_end}، الساعة {offer_time}</b> بتوقيت القاهرة، ثم تعود الأسعار إلى قيمتها الأصلية. حتى ذلك الوقت، يمكنك فتح كل الدورات المسجلة على Biosyn Eg ({n} دورة) بسعر العرض.'),
    'pts', jsonb_build_array(jsonb_build_array('كل الدورات في اشتراك واحد', 'وتُضاف إليها كل دورة مسجلة جديدة خلال مدة اشتراكك.'), jsonb_build_array('شهادة لكل دورة تنهيها', 'تحمل رمز تحقق، ويمكنك إضافتها إلى سيرتك الذاتية وحسابك على LinkedIn.'),
      jsonb_build_array('ادفع بالطريقة الأسهل لك', 'إنستاباي، أو فودافون كاش، أو بطاقة بنكية، أو فوري. دفعة واحدة بلا تجديد تلقائي.')))
  -- follow-ups
  when 'noopen' then jsonb_build_object('a', 'محاضرة مجانية من كل دورة، {name}', 'b', 'اختر مجالك، ونقترح عليك الدورة المناسبة', 'pre', 'أخبرنا بتخصصك بضغطة واحدة.',
    'head', 'أي مجال يهمك؟', 'path', '/courses.html', 'cta', 'شاهد المحاضرات المجانية', 'fields', true,
    'p', jsonb_build_array('لا نريد أن نرسل إليك ما لا يهمك. اختر مجالك من الأزرار التالية، وسنقترح عليك الدورات الأقرب إليه.'))
  when 'noclick' then jsonb_build_object('a', '{name}، ثلاث مهارات يمكنك البدء بها اليوم', 'b', 'ماذا ستستطيع أن تفعل بعد أول دورة؟', 'pre', 'مهارات عملية، لا عناوين عامة.',
    'head', 'ماذا ستتعلّم فعليًا؟', 'path', '/courses.html', 'cta', 'شاهد أول محاضرة مجانًا',
    'p', jsonb_build_array('هذه أمثلة على ما تعمل عليه داخل الدورات المسجلة:'),
    'pts', jsonb_build_array(jsonb_build_array('تحليل بيانات بيولوجية', 'باستخدام Python و R، حتى لو لم تكتب سطرًا برمجيًا من قبل.'),
      jsonb_build_array('قراءة ورقة بحثية ونقدها', 'تعرف أين تجد الفكرة والمنهج والنتيجة، وكيف تحكم عليها.'),
      jsonb_build_array('الالتحام الجزيئي وتصميم الأدوية', 'من بنية البروتين إلى تفسير نتيجة الالتحام.')))
  when 'clicked' then jsonb_build_object('a', '{name}، أكمل إنشاء حسابك في دقيقة', 'b', 'محاضرتك المجانية تنتظر حسابك', 'pre', 'الحساب مجاني، ولا يتطلب بيانات دفع.',
    'head', 'خطوة واحدة وتشاهد أول محاضرة', 'path', '/login.html?mode=signup', 'cta', 'أنشئ حسابك المجاني',
    'p', jsonb_build_array('زرت Biosyn Eg مؤخرًا، ولم تُنشئ حسابًا بعد. الحساب مجاني، ويتيح لك مشاهدة المحاضرة الأولى من كل دورة مسجلة.'),
    'pts', jsonb_build_array(jsonb_build_array('1. أنشئ حسابك', 'بالبريد الإلكتروني أو بحساب Google.'), jsonb_build_array('2. اختر دورة', 'وشاهد محاضرتها الأولى مجانًا.'), jsonb_build_array('3. قرّر بعدها', 'اشترك فقط إذا ناسبك الشرح.')))
  when 'registered' then jsonb_build_object('a', '{name}، حسابك جاهز وينقصه اشتراك', 'b', 'افتح {n} دورة باشتراك واحد', 'pre', 'اختر المدة التي تناسبك، وادفع مرة واحدة.',
    'head', 'حسابك جاهز، فما الدورة الأولى؟', 'path', '/pricing.html', 'cta', 'اختر باقتك', 'list', true, 'plans', true, 'offer_opt', true,
    'p', jsonb_build_array('أنشأت حسابك على Biosyn Eg، ويمكنك الآن فتح الدورات المسجلة كلها باشتراك واحد. هذه دورات قد تناسبك:'))
  when 'pricing' then jsonb_build_object('a', '{name}، هل لديك سؤال عن الاشتراك؟', 'b', 'قبل أن تشترك: إجابات عن السعر والدفع', 'pre', 'السعر، وطريقة الدفع، والتجديد، في رسالة واحدة.',
    'head', 'أسئلة يطرحها الطلاب قبل الاشتراك', 'path', '/pricing.html', 'cta', 'قارن الباقات واختر', 'plans', true, 'offer_opt', true,
    'p', jsonb_build_array('اطّلعت على الباقات ولم تشترك بعد. إن كان لديك سؤال، فقد تجد إجابته هنا:'),
    'pts', jsonb_build_array(jsonb_build_array('هل السعر لدورة واحدة؟', 'لا. الاشتراك يفتح الدورات المسجلة كلها طوال المدة.'),
      jsonb_build_array('هل يتجدد تلقائيًا؟', 'لا. تدفع مرة واحدة، ونذكّرك قبل انتهاء المدة.'),
      jsonb_build_array('كيف أدفع؟', 'داخل مصر: إنستاباي، أو فودافون كاش، أو بطاقة بنكية، أو فوري. وخارجها بالبطاقة، ويظهر السعر بعملة بلدك.'),
      jsonb_build_array('ماذا لو لم يناسبني الشرح؟', 'باقات الاشتراك غير قابلة للاسترداد، لذلك شاهد المحاضرة الأولى من أي دورة مجانًا قبل أن تدفع.')))
  when 'subscribed' then jsonb_build_object('a', 'أهلًا بك، {name}. من هنا تبدأ', 'b', 'خطوتك الأولى في Biosyn Eg', 'pre', 'اشتراكك مفعّل، وهذه أفضل طريقة لتبدأ.',
    'head', 'اشتراكك مفعّل، فلنبدأ', 'path', '/account.html', 'cta', 'افتح دوراتي', 'fields', true,
    'p', jsonb_build_array('شكرًا لانضمامك. كل الدورات المسجلة مفتوحة الآن في حسابك. اختر مجالك لنقترح عليك البداية:'),
    'pts', jsonb_build_array(jsonb_build_array('1. ابدأ بدورة واحدة', 'إنهاء دورة واحدة أنفع من بدء خمس دورات.'), jsonb_build_array('2. حدّد موعدًا ثابتًا', 'محاضرتان أو ثلاث في الأسبوع تكفيان لتتقدّم بانتظام.'),
      jsonb_build_array('3. اسأل', 'اكتب سؤالك للمحاضر من صفحة الدورة.'), jsonb_build_array('4. استلم شهادتك', 'تصدر بعد إتمام الدورة، ومعها رمز تحقق.')))
  end;
$$;

create or replace function public.growth_mail(p_kind text, p_name text, p_email text, p_token uuid, p_variant text default 'A')
returns table(subject text, html text) language plpgsql stable security definer set search_path to 'public' as $$
declare
  c jsonb := growth_copy(p_kind); v_first text := legacy_first_name(p_name); v_field text; o record; x text; pt jsonb; v_n int; v_day text; v_end text; v_lead text := ''; v_ohead text; v_time text; v_left int; v_title text := coalesce((select data->>'offer_title' from site_content where key = 'email_growth'), 'عرض لفترة محدودة'); v_mon text;
  v_site text := rtrim(coalesce(nullif((select value from app_settings where key = 'site_url'), ''), 'https://biosyneg.com'), '/');
  b text := ''; v_cta text; v_btn text; v_courses text := ''; v_plans text := ''; v_fields text := ''; v_why text; v_unsub text; i int := 0; r record;
  c_ink constant text := '#010232'; c_text constant text := '#1d2050'; c_deep constant text := '#2a2fb8'; c_lime constant text := '#c6f84a'; c_pale constant text := '#f3f5fc';
  tb constant text := '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"';
begin
  if c is null then raise exception 'unknown growth email: %', p_kind; end if;
  select field into v_field from contact_prefs where email = lower(btrim(p_email));
  select count(*) into v_n from courses where kind::text = 'recorded' and status::text = 'published';
  select pl.price_egp, pl.old_price_egp, pl.duration_months m, pl.sale_ends  into o from plans pl
   where pl.active and pl.sale_ends > now() + interval '3 hours' and pl.old_price_egp > pl.price_egp order by (pl.duration_months = 6) desc, pl.price_egp limit 1;
  if (c->>'offer')::boolean and o.price_egp is null then raise exception 'no live offer: the «offer» email cannot be sent'; end if;
  if o.price_egp is not null then
    v_mon := (array['يناير','فبراير','مارس','أبريل','مايو','يونيو','يوليو','أغسطس','سبتمبر','أكتوبر','نوفمبر','ديسمبر'])[extract(month from o.sale_ends at time zone 'Africa/Cairo')::int];
    v_day := (array['الأحد','الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت'])[extract(dow from o.sale_ends at time zone 'Africa/Cairo')::int + 1] || ' ' || extract(day from o.sale_ends at time zone 'Africa/Cairo')::int || ' ' || v_mon;
    v_left := (o.sale_ends at time zone 'Africa/Cairo')::date - (now() at time zone 'Africa/Cairo')::date;   -- «غدًا / اليوم» follow the sending day; the date always stays beside them
    v_end := case v_left when 0 then 'اليوم، ' when 1 then 'غدًا، ' else 'يوم ' end || v_day;
    v_lead := case v_left when 0 then 'اليوم آخر يوم: ' when 1 then 'غدًا آخر يوم: ' else '' end;
    v_ohead := case v_left when 0 then 'اليوم ينتهي ' when 1 then 'غدًا ينتهي ' else '' end || v_title;
    v_time := to_char(o.sale_ends at time zone 'Africa/Cairo', 'FMHH12:MI') || case when extract(hour from o.sale_ends at time zone 'Africa/Cairo') < 12 then ' صباحًا' else ' مساءً' end;
  end if;

  v_cta := case when p_token is null then v_site || growth_path(p_kind) else email_track_url(p_token, 'cta') end;
  v_unsub := v_site || '/unsubscribe.html?t=' || coalesce(p_token::text, '');
  v_btn := tb || ' style="margin:22px 0 6px"><tr><td align="center" bgcolor="' || c_lime || '" style="background:' || c_lime || ';border-radius:12px"><a href="' || esc_html(v_cta) || '" target="_blank" style="display:block;padding:17px 22px;font-size:18px;line-height:26px;font-weight:700;color:' || c_ink || ';text-decoration:none">' || (c->>'cta') || '</a></td></tr></table>';

  -- text
  for x in select jsonb_array_elements_text(c->'p') loop b := b || '<p style="margin:0 0 14px;font-size:16px;line-height:30px;color:' || c_text || '">' || x || '</p>'; end loop;

  -- «what is your field» buttons: each is a tracked link that also remembers the answer
  if coalesce((c->>'fields')::boolean, false) and v_field is null then
    v_fields := tb || ' style="margin:8px 0 6px"><tr><td bgcolor="' || c_pale || '" style="background:' || c_pale || ';border-radius:14px;padding:18px 14px 14px"><p style="margin:0 0 10px;font-size:16px;line-height:26px;font-weight:700;color:' || c_ink || ';text-align:center">ما مجالك؟</p>' || tb || '>';
    for r in select * from (values ('science','العلوم'),('pharmacy','الصيدلة'),('medicine','الطب'),('agriculture','الزراعة'),('biotech','التكنولوجيا الحيوية'),('health_tech','العلوم الصحية')) t(k, l) loop
      if i % 2 = 0 then v_fields := v_fields || '<tr>'; end if;
      v_fields := v_fields || '<td width="50%" style="padding:4px"><a href="' || case when p_token is null then v_site || '/topic-' || r.k || '.html' else esc_html(email_track_url(p_token, 'f-' || r.k)) end
        || '" target="_blank" style="display:block;background:#ffffff;border:1px solid #c9cde6;border-radius:10px;padding:11px 4px;text-align:center;font-size:15px;line-height:24px;font-weight:700;color:' || c_deep || ';text-decoration:none">' || r.l || '</a></td>';
      if i % 2 = 1 then v_fields := v_fields || '</tr>'; end if; i := i + 1;
    end loop;
    v_fields := v_fields || '</table></td></tr></table>';
  end if;

  -- courses: chosen field > the angle's own list > a general default
  if coalesce((c->>'list')::boolean, false) then
    for r in
      select co.slug, co.title from courses co
       where co.kind::text = 'recorded' and co.status::text = 'published'
         and (case when c ? 'slugs' then c->'slugs' ? co.slug
                   when v_field is not null then exists (select 1 from course_faculties f where f.course_id = co.id and f.faculty = v_field)
                   else co.slug in ('python-in-bioinformatics', 'how-to-read-a-research-paper', 'structural-bioinformatics-molecular-docking-drug-design') end)
       order by (select min(q.i) from jsonb_array_elements_text(coalesce(c->'slugs', '[]')) with ordinality q(s, i) where q.s = co.slug) nulls last,
                exists (select 1 from course_faculties f where f.course_id = co.id and f.faculty = v_field and f.specialty <> '') desc, co.title limit case when c ? 'slugs' then 4 else 3 end loop
      v_courses := v_courses || '<tr><td style="padding:12px 0;border-bottom:1px solid #e5e7f2"><a href="' || case when p_token is null then v_site || '/course-' || r.slug || '.html' else esc_html(email_track_url(p_token, 'c-' || r.slug)) end
        || '" target="_blank" style="font-size:16px;line-height:26px;font-weight:700;color:' || c_deep || ';text-decoration:underline"><span dir="ltr" style="unicode-bidi:isolate">' || esc_html(r.title) || '</span></a></td></tr>';
    end loop;
    if v_courses <> '' then v_courses := '<h2 style="margin:26px 0 2px;font-size:19px;line-height:30px;color:' || c_ink || '">' || case when v_field is null then 'دورات تبدأ بها' else 'دورات قريبة من مجالك' end || '</h2>' || tb || ' style="text-align:right">' || v_courses || '</table><p style="margin:8px 0 0;font-size:14px;line-height:24px;color:#5d6088">المحاضرة الأولى من كل دورة مجانية.</p>'; end if;
  end if;

  -- points
  x := '';
  for pt in select jsonb_array_elements(coalesce(c->'pts', '[]')) loop
    x := x || '<tr><td style="padding:12px 0;border-bottom:1px solid #e5e7f2;font-size:15px;line-height:27px;color:#1d2050"><b style="font-size:16px;color:' || c_ink || '">' || (pt->>0) || '</b><br>' || (pt->>1) || '</td></tr>';
  end loop;
  if x <> '' then x := tb || ' style="margin-top:14px;text-align:right">' || x || '</table>'; end if;

  -- price: the live offer when there is one, otherwise the normal plans
  if o.price_egp is not null and coalesce((c->>'offer')::boolean, (c->>'plans')::boolean, false) then
    for r in select pl.duration_months m, pl.price_egp p, pl.old_price_egp op from plans pl where pl.active and pl.sale_ends > now() + interval '3 hours' and pl.old_price_egp > pl.price_egp and pl.duration_months <> o.m order by pl.duration_months loop
      v_plans := v_plans || '<tr><td style="padding:11px 0;border-bottom:1px solid #e0e3f2;font-size:16px;color:' || c_ink || '">' || growth_months(r.m) || '</td><td align="left" style="padding:11px 0;border-bottom:1px solid #e0e3f2;font-size:16px;color:' || c_ink || '"><s style="color:#5d6088;font-size:14px">' || to_char(r.op, 'FM999,999') || '</s>&nbsp; <b>' || to_char(r.p, 'FM999,999') || ' ج.م</b></td></tr>';
    end loop;
    v_plans := tb || ' style="margin-top:22px"><tr><td align="center" bgcolor="' || c_lime || '" style="background:' || c_lime || ';border-radius:14px;padding:18px 18px 20px"><p style="margin:0;font-size:16px;line-height:26px;font-weight:700;color:' || c_ink || '">{offer_title}: ' || growth_months(o.m) || ' لكل الدورات المسجلة</p><p style="margin:4px 0 0;font-size:15px;line-height:25px;color:#39420f"><s>' || to_char(o.old_price_egp, 'FM999,999') || ' ج.م</s></p><p style="margin:0;font-size:46px;line-height:58px;font-weight:800;color:' || c_ink || '">' || to_char(o.price_egp, 'FM999,999') || ' <span style="font-size:19px">ج.م</span></p>'
      || case when o.m > 1 then '<p style="margin:2px 0 0;font-size:15px;line-height:26px;color:' || c_ink || '">حوالي ' || round(o.price_egp / o.m) || ' ج.م في الشهر، تُدفع مرة واحدة</p>' else '' end || '</td></tr><tr><td align="center" bgcolor="' || c_ink || '" style="background:' || c_ink || ';border-radius:12px;padding:13px 14px;font-size:17px;line-height:27px;font-weight:700;color:' || c_lime || '">ينتهي العرض {offer_end}، الساعة {offer_time}</td></tr></table>'
      || case when v_plans <> '' then '<p style="margin:18px 0 0;font-size:16px;line-height:26px;font-weight:700;color:' || c_ink || '">تناسبك مدة أخرى؟</p>' || tb || ' style="text-align:right">' || v_plans || '</table>' else '' end
      || '<p style="margin:12px 0 0;font-size:14px;line-height:25px;color:#1d2050">يشمل الدورات المسجلة، ولا يشمل الدبلومات والدورات التفاعلية. ويظهر السعر خارج مصر بعملة بلدك.</p>';
  elsif coalesce((c->>'plans')::boolean, false) then
    for r in select pl.duration_months m, pl.price_egp p from plans pl where pl.active and pl.listed and pl.sale_ends is null order by pl.duration_months loop
      v_plans := v_plans || '<tr><td style="padding:11px 0;border-bottom:1px solid #e0e3f2;font-size:16px;color:' || c_ink || '">' || growth_months(r.m) || '</td><td align="left" style="padding:11px 0;border-bottom:1px solid #e0e3f2;font-size:16px;color:' || c_ink || '"><b>' || to_char(r.p, 'FM999,999') || ' ج.م</b>'
        || case when r.m > 1 then '<br><span style="font-size:13px;color:#5d6088">حوالي ' || round(r.p / r.m) || ' ج.م في الشهر</span>' else '' end || '</td></tr>';
    end loop;
    if v_plans <> '' then v_plans := tb || ' style="margin-top:24px"><tr><td bgcolor="' || c_pale || '" style="background:' || c_pale || ';border-radius:14px;padding:16px 18px 10px"><p style="margin:0 0 4px;font-size:17px;line-height:27px;font-weight:700;color:' || c_ink || '">كم يكلّف الاشتراك؟</p>' || tb || ' style="text-align:right">' || v_plans || '</table><p style="margin:10px 0 6px;font-size:13px;line-height:22px;color:#5d6088">تُدفع مرة واحدة بلا تجديد تلقائي. يشمل الاشتراك الدورات المسجلة، ولا يشمل الدبلومات والدورات التفاعلية. ويظهر السعر خارج مصر بعملة بلدك.</p></td></tr></table>'; end if;
  end if;

  v_why := case when p_kind = 'subscribed' then 'وصلتك هذه الرسالة لأنك اشتركت في منصة Biosyn Eg.' when exists (select 1 from auth.users u where lower(u.email::text) = lower(btrim(p_email))) then 'وصلتك هذه الرسالة لأن لديك حسابًا على منصة Biosyn Eg.'
                else 'وصلتك هذه الرسالة لأنك سجّلت سابقًا في Biosyn Egypt.' end;
  subject := case when p_variant = 'B' then c->>'b' else c->>'a' end;

  html := '<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="light only"><meta name="supported-color-schemes" content="light"><title>Biosyn Eg</title><style>@media (max-width:480px){.px{padding-left:20px!important;padding-right:20px!important}.h1{font-size:26px!important;line-height:38px!important}}</style></head><body style="margin:0;padding:0;background:#eef0f8">'
    || '<div style="display:none;max-height:0;overflow:hidden;opacity:0">' || (c->>'pre') || '</div>'
    || tb || ' bgcolor="#eef0f8" style="background:#eef0f8"><tr><td align="center" style="padding:24px 10px"><!--[if mso]><table role="presentation" width="600" cellpadding="0" cellspacing="0" border="0"><tr><td><![endif]-->'
    || tb || ' dir="rtl" style="max-width:600px;background:#ffffff;border-radius:18px;overflow:hidden;font-family:Tahoma,''Segoe UI'',Arial,sans-serif">'
    || '<tr><td align="center" bgcolor="' || c_ink || '" class="px" style="background:' || c_ink || ';padding:28px 36px 32px"><a href="' || v_site || '" target="_blank"><img src="' || v_site || '/img/email-logo.png" width="150" height="47" alt="BIOSYN" style="display:block;border:0;width:150px;height:auto;color:#ffffff;font-size:22px;font-weight:800"></a><h1 class="h1" style="margin:26px 0 0;font-size:31px;line-height:46px;font-weight:800;color:#ffffff">' || (c->>'head') || '</h1></td></tr>'
    || '<tr><td style="height:4px;line-height:4px;font-size:0;background:' || c_lime || '">&nbsp;</td></tr>'
    || '<tr><td class="px" style="padding:28px 36px 32px;text-align:right"><p style="margin:0 0 12px;font-size:17px;line-height:29px;font-weight:700;color:' || c_ink || '">مرحبًا' || coalesce(' ' || esc_html(v_first), '') || '،</p>'
    || b || case when (c->>'offer')::boolean then v_plans || v_btn || x || v_courses else v_fields || v_btn || x || v_courses || v_plans end
    || case when length(x || v_courses || v_plans) > 900 then v_btn else '' end
    || '<p style="margin:20px 0 0;font-size:15px;line-height:27px;color:#1d2050;text-align:center">لديك سؤال؟ ردّ على هذه الرسالة، أو <a href="https://wa.me/201069151456" target="_blank" style="color:' || c_deep || ';text-decoration:underline">راسلنا على واتساب</a>.</p></td></tr>'
    || '<tr><td class="px" bgcolor="#f7f8fd" style="background:#f7f8fd;padding:22px 36px 26px;text-align:right"><p style="margin:0 0 10px;font-size:14px;line-height:25px;font-weight:700;color:' || c_ink || '">هدفنا خلق فرص ودخل حقيقي من علمك.<br><span dir="ltr" style="unicode-bidi:isolate">Start, Learn, Practice.</span></p>'
    || '<p style="margin:0 0 8px;font-size:12px;line-height:21px;color:#5d6088">' || v_why || '<br><a href="' || v_site || '" style="color:#5d6088">biosyneg.com</a> · <a href="mailto:contact@biosyneg.com" style="color:#5d6088">contact@biosyneg.com</a></p><p style="margin:0;font-size:12px;line-height:21px"><a href="' || esc_html(v_unsub) || '" style="color:#5d6088;text-decoration:underline">إلغاء الاشتراك في الرسائل التسويقية</a></p></td></tr></table><!--[if mso]></td></tr></table><![endif]--></td></tr></table></body></html>';

  subject := replace(replace(replace(subject, '{n}', v_n::text), '{offer_months}', coalesce(growth_months(o.m), '')), '{offer_price}', coalesce(to_char(o.price_egp, 'FM999,999'), ''));
  subject := replace(replace(subject, '{offer_lead}', v_lead), '{offer_end}', coalesce(v_end, ''));
  subject := replace(subject, '{offer_old}', coalesce(to_char(o.old_price_egp, 'FM999,999'), ''));
  subject := btrim(regexp_replace(case when v_first is null then replace(replace(replace(subject, '{name}، ', ''), '، {name}', ''), '{name}', '') else replace(subject, '{name}', v_first) end, '\s+', ' ', 'g'));
  html := replace(replace(replace(replace(replace(html, '{n}', v_n::text), '{offer_head}', coalesce(v_ohead, '')), '{offer_title}', v_title), '{offer_end}', coalesce(v_end, '')), '{offer_time}', coalesce(v_time, ''));
  return next;
end $$;

-- while an offer is live, price links open its landing page (site_content email_growth: offer_title, offer_path); afterwards the plans page
create or replace function public.growth_path(p_kind text) returns text language sql stable security definer set search_path to 'public' as $$
  select case when coalesce((c->>'offer')::boolean, (c->>'plans')::boolean, false) and exists (select 1 from plans where active and sale_ends > now() and old_price_egp > price_egp)
              then coalesce((select data->>'offer_path' from site_content where key = 'email_growth'), c->>'path') else c->>'path' end from growth_copy(p_kind) c;
$$;
revoke all on function public.growth_path(text) from public, anon, authenticated;
grant execute on function public.growth_path(text) to service_role;
update public.site_content set data = '{"offer_title": "عرض رأس السنة", "offer_path": "/new-year.html"}'::jsonb || data where key = 'email_growth';

create or replace function public.growth_months(m int) returns text language sql immutable set search_path to 'public' as $$
  select case m when 1 then 'شهر واحد' when 2 then 'شهران' when 12 then 'سنة كاملة' when 24 then 'سنتان' else m || case when m <= 10 then ' أشهر' else ' شهرًا' end end;
$$;

-- admin preview of any email, for himself, without sending
create or replace function public.growth_preview(p_kind text, p_variant text default 'A') returns json language plpgsql stable security definer set search_path to 'public' as $$
declare m record; begin
  if not is_admin() then raise exception 'not allowed'; end if;
  select * into m from growth_mail(p_kind, 'عبده مصطفى', null, null, p_variant); return json_build_object('subject', m.subject, 'html', m.html);
end $$;
revoke all on function public.growth_mail(text, text, text, uuid, text) from public, anon, authenticated;
grant execute on function public.growth_mail(text, text, text, uuid, text) to service_role;
revoke all on function public.growth_preview(text, text) from public, anon;
grant execute on function public.growth_preview(text, text) to authenticated, service_role;
