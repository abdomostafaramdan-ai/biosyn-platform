import { createClient } from 'npm:@supabase/supabase-js@2';

// LabX AI search (labx.biosyneg.com). POST { q, lang: 'ar'|'en', sid } -> { answer, query, sources[] }
// 1) Gemini turns the question into PubMed queries, 2) PubMed returns the most relevant papers (E-utilities),
// 3) Gemini answers ONLY from those abstracts and cites them as [1], [2]...
// Needs GEMINI_API_KEY (env or integration_secrets, same key as support-chat). NCBI_API_KEY is optional (raises NCBI's rate limit).
// Quotas (per visitor per day, and for everyone per day) and an on/off switch live in app_settings (Admin → LabX).
const MODELS = [Deno.env.get('LABX_MODEL'), 'gemini-3.5-flash-lite', 'gemini-3.1-flash-lite', 'gemini-3.6-flash'].filter(Boolean) as string[];
const ORIGINS = ['https://labx.biosyneg.com', 'https://biosyneg.com', 'https://www.biosyneg.com'];
const EU = 'https://eutils.ncbi.nlm.nih.gov/entrez/eutils/';

const sb = () => createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });
const hdr = (req: Request) => {
  const o = req.headers.get('origin') ?? '';
  const h: Record<string, string> = { 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS', 'Vary': 'Origin', 'Content-Type': 'application/json' };
  if (ORIGINS.includes(o)) h['Access-Control-Allow-Origin'] = o;
  return h;
};
const sha = async (s: string) => [...new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s)))].map((b) => b.toString(16).padStart(2, '0')).join('').slice(0, 32);

async function geminiKey(c: ReturnType<typeof sb>) {
  const env = Deno.env.get('GEMINI_API_KEY');
  if (env) return env;
  const { data } = await c.from('integration_secrets').select('value').eq('key', 'GEMINI_API_KEY').maybeSingle();
  return (data as any)?.value ?? '';
}

async function gemini(key: string, system: string, user: string, jsonOut: boolean, maxTokens: number) {
  for (const model of MODELS) {
    const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`, {
      method: 'POST',
      headers: { 'x-goog-api-key': key, 'content-type': 'application/json' },
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: system }] },
        contents: [{ role: 'user', parts: [{ text: user }] }],
        generationConfig: { maxOutputTokens: maxTokens, temperature: 0.2, ...(jsonOut ? { responseMimeType: 'application/json' } : {}) },
      }),
    });
    if (r.status === 404 || r.status === 429 || r.status >= 500) { console.error('gemini', model, r.status); continue; }
    if (!r.ok) { console.error('gemini', model, r.status, (await r.text()).slice(0, 300)); return null; }
    const d = await r.json();
    return (d.candidates?.[0]?.content?.parts ?? []).filter((p: any) => typeof p.text === 'string' && !p.thought).map((p: any) => p.text).join('').trim();
  }
  return null;
}

// NCBI rate-limits shared cloud IPs (429) without an API key: retry with a short backoff instead of returning "no papers".
const ncbi = async (path: string): Promise<Response> => {
  const k = Deno.env.get('NCBI_API_KEY');
  const url = EU + path + '&tool=labx_biosyneg&email=contact@biosyneg.com' + (k ? '&api_key=' + k : '');
  let r: Response | null = null;
  for (let i = 0; i < 4; i++) {
    try { r = await fetch(url); } catch { r = null; }
    if (r && r.ok) {
      if (!path.startsWith('esearch')) return r;
      const t = await r.text();                          // esearch can answer 200 with an error body when throttled
      if (!/"ERROR"|API rate limit/i.test(t)) return new Response(t, { status: 200 });
    }
    await new Promise((res) => setTimeout(res, 600 * (i + 1)));
  }
  return r ?? new Response('', { status: 503 });
};
async function pmSearch(term: string, n = 8): Promise<string[]> {
  if (!term) return [];
  const r = await ncbi('esearch.fcgi?db=pubmed&retmode=json&sort=relevance&retmax=' + n + '&term=' + encodeURIComponent(term));
  if (!r.ok) return [];
  const d = await r.json().catch(() => null);
  return d?.esearchresult?.idlist ?? [];
}

const unx = (s: string) => s.replace(/<[^>]+>/g, '').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&#x([0-9a-f]+);/gi, (_, h) => String.fromCodePoint(parseInt(h, 16))).replace(/&#(\d+);/g, (_, d) => String.fromCodePoint(+d)).replace(/&amp;/g, '&').replace(/\s+/g, ' ').trim();
const pick = (x: string, re: RegExp) => { const m = x.match(re); return m ? unx(m[1]) : ''; };

async function pmFetch(ids: string[]) {
  if (!ids.length) return [];
  const r = await ncbi('efetch.fcgi?db=pubmed&retmode=xml&id=' + ids.join(','));
  if (!r.ok) return [];
  const xml = await r.text();
  const arts = xml.split(/<PubmedArticle>/).slice(1);
  const out = arts.map((a) => {
    const pmid = pick(a, /<PMID[^>]*>(\d+)<\/PMID>/);
    const title = pick(a, /<ArticleTitle[^>]*>([\s\S]*?)<\/ArticleTitle>/);
    const abs = [...a.matchAll(/<AbstractText([^>]*)>([\s\S]*?)<\/AbstractText>/g)].map((m) => {
      const lab = (m[1].match(/Label="([^"]+)"/) || [])[1];
      return (lab ? lab + ': ' : '') + unx(m[2]);
    }).join(' ');
    const journal = pick(a, /<ISOAbbreviation>([\s\S]*?)<\/ISOAbbreviation>/) || pick(a, /<Title>([\s\S]*?)<\/Title>/);
    const year = pick(a, /<PubDate>[\s\S]*?<Year>(\d{4})<\/Year>/) || pick(a, /<PubDate>[\s\S]*?<MedlineDate>(\d{4})/);
    const authors = [...a.matchAll(/<Author(?:\s[^>]*)?>([\s\S]*?)<\/Author>/g)].map((m) => {
      const ln = pick(m[1], /<LastName>([\s\S]*?)<\/LastName>/) || pick(m[1], /<CollectiveName>([\s\S]*?)<\/CollectiveName>/);
      const ini = pick(m[1], /<Initials>([\s\S]*?)<\/Initials>/);
      return ln + (ini ? ' ' + ini : '');
    }).filter(Boolean);
    const doi = pick(a, /<ArticleId IdType="doi">([\s\S]*?)<\/ArticleId>/);
    const pmc = pick(a, /<ArticleId IdType="pmc">([\s\S]*?)<\/ArticleId>/);
    const types = [...a.matchAll(/<PublicationType[^>]*>([\s\S]*?)<\/PublicationType>/g)].map((m) => unx(m[1])).filter((t) => t !== 'Journal Article');
    return { pmid, title, abstract: abs.slice(0, 1800), journal, year, authors: authors.slice(0, 3).join(', ') + (authors.length > 3 ? ' et al.' : ''), doi, pmc, types: types.slice(0, 2) };
  }).filter((x) => x.pmid && x.title);
  // keep PubMed's relevance order
  return ids.map((id) => out.find((x) => x.pmid === id)).filter(Boolean) as typeof out;
}

Deno.serve(async (req) => {
  const h = hdr(req);
  if (req.method === 'OPTIONS') return new Response('ok', { headers: h });
  const res = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: h });
  if (req.method !== 'POST') return res({ error: 'method' }, 405);
  const t0 = Date.now();
  const body = await req.json().catch(() => null);
  const q = String(body?.q ?? '').replace(/\s+/g, ' ').trim().slice(0, 400);
  const lang = body?.lang === 'en' ? 'en' : 'ar';
  const sid = String(body?.sid ?? '').slice(0, 40);
  if (q.length < 3) return res({ error: 'short' }, 400);

  const c = sb();
  const ip = (req.headers.get('x-forwarded-for') ?? '').split(',')[0].trim() || 'unknown';
  const { data: gate } = await c.rpc('labx_ai_gate', { p_key: await sha(ip + '|labx') });
  if (gate !== 'ok') return res({ error: gate || 'limit' }, gate === 'off' ? 503 : 429);
  const key = await geminiKey(c);
  if (!key) return res({ error: 'not configured' }, 503);

  // 1) question -> PubMed queries
  const planRaw = await gemini(key,
    `You convert a biomedical research question (Arabic or English) into PubMed search queries.
Return JSON: {"precise": "...", "broad": "...", "english_question": "..."}.
- precise: a PubMed query in English using the key concepts joined with AND, synonyms with OR in parentheses, MeSH terms with [MeSH Terms] when you are sure they exist, and field tags like [tiab]. No date limits.
- broad: 2-4 plain English keywords that will surely return results.
- english_question: the question translated to clear English.
Translate Arabic scientific terms correctly (e.g. "إرساء جزيئي" = molecular docking, "مقاومة المضادات الحيوية" = antimicrobial resistance).`,
    q, true, 400);
  let plan: any = {};
  try { plan = JSON.parse(planRaw ?? '{}'); } catch { plan = {}; }
  const precise = String(plan.precise ?? '').slice(0, 400), broad = String(plan.broad ?? '').slice(0, 200);

  let used = precise, ids = await pmSearch(precise);
  if (ids.length < 3 && broad) { const more = await pmSearch(broad); used = ids.length ? precise + ' | ' + broad : broad; ids = [...new Set([...ids, ...more])].slice(0, 8); }
  if (!ids.length && !precise && !broad) { used = q; ids = await pmSearch(q); }
  const papers = await pmFetch(ids);

  if (!papers.length) {
    await c.rpc('labx_ai_log', { p_q: q, p_n: 0, p_lang: lang, p_ms: Date.now() - t0, p_sid: sid });
    return res({ answer: '', query: used, sources: [], empty: true });
  }

  // 2) answer from the abstracts only
  const ctx = papers.map((p, i) => `[${i + 1}] ${p.title} (${p.journal}, ${p.year}). PMID ${p.pmid}.\nAbstract: ${p.abstract || '(no abstract available)'}`).join('\n\n');
  const sys = lang === 'ar'
    ? `أنت مساعد بحث علمي داخل LabX من Biosyn Eg. أجب عن سؤال الباحث بالعربية الفصحى المبسطة، واترك المصطلحات العلمية وأسماء الجينات والبروتينات والأدوية بالإنجليزية.
اعتمد فقط على ملخصات الأبحاث المرفقة، واذكر رقم المصدر بين قوسين مربعين بعد كل معلومة مثل [1] أو [2][4]. لا تخترع نتائج أو أرقامًا أو مراجع غير موجودة في الملخصات.
الشكل: فقرة إجابة مباشرة (2-4 أسطر)، ثم «أهم ما تقوله الأبحاث:» في 3-6 نقاط تبدأ بـ "- "، ثم «حدود الأدلة:» في سطر أو اثنين (نوع الدراسات، دراسات على حيوانات أو خلايا، عينات صغيرة...). يمكنك استخدام **للتغميق**.
لو الملخصات لا تجيب عن السؤال قل ذلك بوضوح واقترح كيف يعدّل الباحث سؤاله. لو السؤال طبي علاجي لشخص بعينه، ذكّر بأن هذا ملخص أبحاث وليس استشارة طبية.`
    : `You are the research assistant inside LabX by Biosyn Eg. Answer the researcher's question in clear English.
Use ONLY the attached abstracts and cite the source number in square brackets after each claim, e.g. [1] or [2][4]. Never invent findings, numbers or references that are not in the abstracts.
Format: a direct answer paragraph (2-4 lines), then "What the studies show:" as 3-6 bullet points starting with "- ", then "Limits of the evidence:" in one or two lines (study types, animal or cell studies, small samples...). You may use **bold**.
If the abstracts do not answer the question, say so plainly and suggest how to refine it. If the question asks for treatment advice for a specific person, note that this is a research summary, not medical advice.`;
  const answer = await gemini(key, sys, `Question: ${q}\n\nAbstracts:\n${ctx}`, false, 1400);
  const ms = Date.now() - t0;
  await c.rpc('labx_ai_log', { p_q: q, p_n: answer ? papers.length : 0, p_lang: lang, p_ms: ms, p_sid: sid });
  if (!answer) return res({ error: 'ai unavailable', query: used, sources: papers.map(({ abstract, ...p }) => p) }, 502);
  return res({ answer, query: used, question_en: plan.english_question ?? '', sources: papers.map(({ abstract, ...p }) => p), ms });
});
