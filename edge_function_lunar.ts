// 음력 → 양력 변환 Edge Function 'lunar' (verify_jwt=false, 계산만 함)
// POST {"items":[{"m":10,"d":19}], "from":2026, "to":2050}  →  [{"m":10,"d":19,"dates":{"2026":"2026-11-27",...}}]
import KoreanLunarCalendar from "npm:korean-lunar-calendar@0.4.0";
const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "*", "Access-Control-Allow-Methods": "POST, OPTIONS" };
const p2 = (n: number) => String(n).padStart(2, "0");
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors });
  try {
    const b = await req.json();
    const from = Math.max(1900, Math.min(2050, +b.from || new Date().getFullYear()));
    const to = Math.max(from, Math.min(2050, +b.to || from + 10));
    const items = (Array.isArray(b.items) ? b.items : []).slice(0, 50);
    const out = items.map((it: any) => {
      const m = +it.m, d = +it.d, dates: Record<string, string> = {};
      for (let y = from; y <= to; y++) {
        const c = new KoreanLunarCalendar();
        let ok = c.setLunarDate(y, m, d, false);
        if (!ok && d === 30) ok = c.setLunarDate(y, m, 29, false);
        if (!ok) continue;
        const s = c.getSolarCalendar();
        dates[String(y)] = `${s.year}-${p2(s.month)}-${p2(s.day)}`;
      }
      return { m, d, dates };
    });
    return new Response(JSON.stringify(out), { headers: { ...cors, "Content-Type": "application/json" } });
  } catch (e) {
    return new Response(JSON.stringify({ error: String(e) }), { status: 400, headers: { ...cors, "Content-Type": "application/json" } });
  }
});
