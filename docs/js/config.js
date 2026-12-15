// Anti-clickjacking: the platform never runs inside another site's frame (GitHub Pages can't send frame-ancestors).
(function () { try { if (window.top !== window.self) { document.documentElement.style.display = 'none'; window.top.location = window.self.location.href; } } catch (e) { document.documentElement.style.display = 'none'; } })();
// Public values only (safe in the browser). Secrets live in Supabase Edge Function secrets.
window.BIOSYN = {
  SUPABASE_URL: 'https://qdlvvwwlsofcngedoaya.supabase.co',
  SUPABASE_KEY: 'sb_publishable_xqiQvcj_a-ZrH-E5a6ozng_Pa137wO5',
  TRACKING: { META_PIXEL_ID: '', GA4_ID: 'G-1E0M4FD2K8' }, // fill in to enable Meta Pixel / Google Analytics (leave empty to disable)
  SUPPORT_CHAT: false, // set true (the button also appears by itself once GEMINI_API_KEY is saved in the admin panel)
  GATEWAYS_FALLBACK: [], // payment methods now come from Admin → Integrations (keys saved there)
};

/* Faculties (الكليات) and their specialties — used by the home page, the course filters and the admin course form. */
window.FACULTIES = [
  { id: 'science', name: 'كلية العلوم', icon: '<circle cx="12" cy="12" r="1.2"/><path d="M20.2 20.2c2-2 0-7.4-4.5-11.9S5.8 1.8 3.8 3.8s0 7.4 4.5 11.9 9.9 6.5 11.9 4.5Z"/><path d="M15.7 15.7c4.5-4.5 6.5-9.9 4.5-11.9s-7.4 0-11.9 4.5-6.5 9.9-4.5 11.9 7.4 0 11.9-4.5Z"/>',
    specs: ['الأحياء الجزيئية', 'الوراثة', 'الكيمياء الحيوية', 'الأحياء الدقيقة', 'علم الحيوان', 'علم النبات', 'الكيمياء', 'الفيزياء الحيوية', 'مهارات البحث العلمي'] },
  { id: 'biotech', name: 'كلية بايوتكنولوجي', icon: '<path d="M7 2.5c0 4.5 10 5 10 9.5s-10 5-10 9.5"/><path d="M17 2.5c0 4.5-10 5-10 9.5s10 5 10 9.5"/><path d="M8 5h8M7.5 12h9M8 19h8"/>',
    specs: ['الهندسة الوراثية', 'المعلوماتية الحيوية', 'الأحياء التركيبية', 'التكنولوجيا الحيوية الطبية', 'التكنولوجيا الحيوية النباتية', 'التكنولوجيا الحيوية الصناعية', 'تقنيات النانو الحيوية'] },
  { id: 'pharmacy', name: 'كلية الصيدلة', icon: '<path d="m10.5 20.5 10-10a4.95 4.95 0 1 0-7-7l-10 10a4.95 4.95 0 1 0 7 7Z"/><path d="m8.5 8.5 7 7"/>',
    specs: ['علم الأدوية', 'الصيدلة الإكلينيكية', 'الكيمياء الصيدلية', 'الصيدلانيات', 'العقاقير', 'الميكروبيولوجيا الصيدلية'] },
  { id: 'agriculture', name: 'كلية الزراعة', icon: '<path d="M7 20h10"/><path d="M10 20c5.5-2.5.8-6.4 3-10"/><path d="M9.5 9.4c1.1.8 1.8 2.2 2.3 3.7-2 .4-3.5.4-4.8-.3-1.2-.6-2.3-1.9-3-4.2 2.8-.5 4.4 0 5.5.8Z"/><path d="M14.1 6a7 7 0 0 0-1.1 4c1.9-.1 3.3-.6 4.3-1.4 1-1 1.6-2.3 1.7-4.6-2.7.1-4 1-4.9 2Z"/>',
    specs: ['علوم الأراضي والمياه', 'وقاية النبات', 'تربية النبات', 'الإنتاج الحيواني', 'علوم وتكنولوجيا الأغذية', 'الهندسة الزراعية', 'التكنولوجيا الحيوية الزراعية'] },
  { id: 'medicine', name: 'كلية الطب', icon: '<path d="M11 2v2M5 2v2"/><path d="M5 3H4a2 2 0 0 0-2 2v4a6 6 0 0 0 12 0V5a2 2 0 0 0-2-2h-1"/><path d="M8 15a6 6 0 0 0 12 0v-3"/><circle cx="20" cy="10" r="2"/>',
    specs: ['التشريح', 'علم وظائف الأعضاء', 'الباثولوجي', 'المناعة', 'علوم الأعصاب', 'الطب التناسلي', 'البحث السريري', 'الأحياء الدقيقة الطبية'] },
  { id: 'veterinary', name: 'كلية الطب البيطري', icon: '<circle cx="11" cy="4" r="2"/><circle cx="18" cy="8" r="2"/><circle cx="20" cy="16" r="2"/><path d="M9 10a5 5 0 0 1 5 5v3.5a3.5 3.5 0 0 1-6.84 1.045Q6.52 17.48 4.46 16.84A3.5 3.5 0 0 1 5.5 10Z"/>',
    specs: ['التشريح البيطري', 'الطفيليات', 'الفيروسات البيطرية', 'الأمراض المعدية للحيوان', 'الأدوية البيطرية', 'الرقابة الصحية على الأغذية', 'الوراثة وتربية الحيوان', 'التناسل والتلقيح الاصطناعي'] },
  { id: 'dentistry', name: 'كلية طب الأسنان', icon: '<path d="M7 3C4.8 3 3 4.8 3 7.2c0 2.3 1 3.6 1.6 5.6.6 2 .9 4.4 1.6 6.6.4 1.3 1.1 2.6 2.1 2.6 1.6 0 1.4-3.2 2-5 .3-.9.9-1.5 1.7-1.5s1.4.6 1.7 1.5c.6 1.8.4 5 2 5 1 0 1.7-1.3 2.1-2.6.7-2.2 1-4.6 1.6-6.6.6-2 1.6-3.3 1.6-5.6C21 4.8 19.2 3 17 3c-2 0-3 1-5 1S9 3 7 3Z"/>',
    specs: ['علم أمراض الفم', 'تقويم الأسنان', 'علاج الجذور', 'جراحة الفم والوجه والفكين', 'المواد السنية', 'طب أسنان الأطفال'] },
  { id: 'health_tech', name: 'كلية تكنولوجيا العلوم الصحية التطبيقية', icon: '<path d="M6 18h8M3 22h18"/><path d="M14 22a7 7 0 1 0 0-14h-1"/><path d="M9 14h2"/><path d="M9 12a2 2 0 0 1-2-2V6h6v4a2 2 0 0 1-2 2Z"/><path d="M12 6V3a1 1 0 0 0-1-1H9a1 1 0 0 0-1 1v3"/>',
    specs: ['المختبرات الطبية', 'الأشعة والتصوير الطبي', 'العلاج التنفسي', 'تكنولوجيا الأجهزة الطبية', 'الإسعاف والطوارئ', 'البصريات'] },
  { id: 'nursing', name: 'كلية التمريض', icon: '<path d="M19 14c1.49-1.46 3-3.21 3-5.5A5.5 5.5 0 0 0 16.5 3c-1.76 0-3 .5-4.5 2-1.5-1.5-2.74-2-4.5-2A5.5 5.5 0 0 0 2 8.5c0 2.3 1.5 4.05 3 5.5l7 7Z"/><path d="M3.22 12H9.5l.5-1 2 4.5 2-7 1.5 3.5h5.27"/>',
    specs: ['التمريض الباطني والجراحي', 'تمريض الحالات الحرجة والطوارئ', 'تمريض الأطفال', 'تمريض النساء والتوليد', 'تمريض صحة المجتمع', 'التمريض النفسي والصحة النفسية', 'إدارة التمريض'] },
];
window.FAC_ALL = { id: 'all', name: 'لكل الكليات', icon: '<path d="M22 10 12 5 2 10l10 5 10-5Z"/><path d="M6 12v5c3 3 9 3 12 0v-5"/><path d="M22 10v6"/>', specs: [] };
window.facultiesOf = (c) => { const ids = new Set([window.facultyOf(c)].filter(Boolean)); (c.course_faculties || []).forEach((r) => ids.add(r.faculty)); return ids; };
window.facultyOf = (c) => c.faculty || ((window.FACULTIES.find((f) => f.specs.includes(c.specialty)) || {}).id) || '';
// phone country codes for the sign-up forms: Egypt first, then the other Arab countries, then every other country alphabetically.
// Arab names are fixed; the rest are named by the browser (Intl.DisplayNames) in the page language.
window.COUNTRIES = (function () {
  const ARAB = [
    ['EG', 'مصر', '20'], ['SA', 'السعودية', '966'], ['AE', 'الإمارات', '971'], ['KW', 'الكويت', '965'], ['QA', 'قطر', '974'],
    ['BH', 'البحرين', '973'], ['OM', 'عُمان', '968'], ['JO', 'الأردن', '962'], ['LB', 'لبنان', '961'], ['PS', 'فلسطين', '970'],
    ['SY', 'سوريا', '963'], ['IQ', 'العراق', '964'], ['YE', 'اليمن', '967'], ['LY', 'ليبيا', '218'], ['SD', 'السودان', '249'],
    ['TN', 'تونس', '216'], ['DZ', 'الجزائر', '213'], ['MA', 'المغرب', '212'], ['MR', 'موريتانيا', '222'], ['SO', 'الصومال', '252'],
    ['DJ', 'جيبوتي', '253'], ['KM', 'جزر القمر', '269'],
  ];
  const OTHER = ('AF93 AL355 AD376 AO244 AG1 AR54 AM374 AU61 AT43 AZ994 BS1 BD880 BB1 BY375 BE32 BZ501 BJ229 BT975 BO591 BA387 BW267 BR55 BN673 BG359 BF226 BI257 KH855 CM237 CA1 CV238 CF236 TD235 CL56 CN86 CO57 CG242 CD243 CR506 CI225 HR385 CU53 CY357 CZ420 DK45 DM1 DO1 EC593 SV503 GQ240 ER291 EE372 SZ268 ET251 FJ679 FI358 FR33 GA241 GM220 GE995 DE49 GH233 GR30 GD1 GT502 GN224 GW245 GY592 HT509 HN504 HK852 HU36 IS354 IN91 ID62 IR98 IE353 IT39 JM1 JP81 KZ7 KE254 KI686 XK383 KG996 LA856 LV371 LS266 LR231 LI423 LT370 LU352 MO853 MG261 MW265 MY60 MV960 ML223 MT356 MH692 MU230 MX52 FM691 MD373 MC377 MN976 ME382 MZ258 MM95 NA264 NR674 NP977 NL31 NZ64 NI505 NE227 NG234 KP850 MK389 NO47 PK92 PW680 PA507 PG675 PY595 PE51 PH63 PL48 PT351 PR1 RO40 RU7 RW250 KN1 LC1 VC1 WS685 SM378 ST239 SN221 RS381 SC248 SL232 SG65 SK421 SI386 SB677 ZA27 KR82 SS211 ES34 LK94 SR597 SE46 CH41 TW886 TJ992 TZ255 TH66 TL670 TG228 TO676 TT1 TR90 TM993 TV688 UG256 UA380 GB44 US1 UY598 UZ998 VU678 VA379 VE58 VN84 ZM260 ZW263').split(' ');
  let dn = null;
  try { dn = new Intl.DisplayNames([document.documentElement.lang || 'ar'], { type: 'region' }); } catch (e) {}
  const name = (c) => { try { return (dn && dn.of(c)) || c; } catch (e) { return c; } };
  const rest = OTHER.map((x) => [x.slice(0, 2), name(x.slice(0, 2)), x.slice(2)])
    .sort((a, b) => String(a[1]).localeCompare(String(b[1]), document.documentElement.lang || 'ar'));
  const en = (document.documentElement.lang || 'ar') !== 'ar';
  return ARAB.map((x) => (en ? [x[0], name(x[0]), x[2]] : x)).concat(rest);
})();
