import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, PUT, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Authorization, X-Client-Info, Apikey",
};

type Template = "confirmation" | "reminder" | "rating_invite" | "custom";

interface SendRequest {
  template: Template;
  booking_reference?: string;
  to?: string;
  subject?: string;
  html?: string;
  lang?: "fr" | "en";
}

const BRAND = "Le Transporteur VIP";
// Sender address. Override with EMAIL_FROM once the domain is verified in Resend
// (e.g. "Le Transporteur VIP <reservations@letransporteurvip.com>").
const FROM = Deno.env.get("EMAIL_FROM") || "Le Transporteur VIP <onboarding@resend.dev>";

// Transport: "resend" (default, production) or "mailpit" (local dev: mails are
// captured by Mailpit and never delivered). See docker-compose.yml.
const TRANSPORT = (Deno.env.get("EMAIL_TRANSPORT") || "resend").toLowerCase();
const MAILPIT_URL = Deno.env.get("MAILPIT_URL") || "http://host.docker.internal:8025";

function parseAddress(addr: string): { Email: string; Name?: string } {
  const m = addr.match(/^\s*(.*?)\s*<([^>]+)>\s*$/);
  return m ? { Name: m[1] || undefined, Email: m[2] } : { Email: addr.trim() };
}

async function deliver(to: string, subject: string, html: string): Promise<{ ok: boolean; result: unknown }> {
  if (TRANSPORT === "mailpit") {
    const res = await fetch(`${MAILPIT_URL.replace(/\/$/, "")}/api/v1/send`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ From: parseAddress(FROM), To: [{ Email: to }], Subject: subject, HTML: html }),
    });
    const text = await res.text();
    let result: unknown = text;
    try { result = JSON.parse(text); } catch { /* keep raw text */ }
    return { ok: res.ok, result };
  }

  const apiKey = Deno.env.get("RESEND_API_KEY");
  const res = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: { "Authorization": `Bearer ${apiKey}`, "Content-Type": "application/json" },
    body: JSON.stringify({ from: FROM, to: [to], subject, html }),
  });
  return { ok: res.ok, result: await res.json() };
}
const WHATSAPP = "+229 66 25 61 18";
const APP_URL = "https://letransporteurvip.com";

function logoUrl() {
  return `${APP_URL}/LOGO_TRVIP_BLANC.png`;
}

function fmtDate(d: string, lang: "fr" | "en") {
  try {
    return new Date(d).toLocaleDateString(lang === "en" ? "en-GB" : "fr-FR", {
      weekday: "long", day: "numeric", month: "long", year: "numeric",
    });
  } catch { return d; }
}

function dirLabel(dir: string, lang: "fr" | "en") {
  if (dir === "cotonou_to_lome") return lang === "en" ? "Cotonou → Lomé" : "Cotonou → Lomé";
  return lang === "en" ? "Lomé → Cotonou" : "Lomé → Cotonou";
}

function layout(title: string, inner: string) {
  return `<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${title}</title></head>
<body style="margin:0;padding:0;background:#050505;font-family:'Segoe UI',system-ui,-apple-system,sans-serif;color:#fafafa;-webkit-font-smoothing:antialiased">
  <div style="max-width:600px;margin:0 auto;padding:40px 24px">
    <!-- Logo & Brand -->
    <div style="text-align:center;margin-bottom:32px">
      <img src="${logoUrl()}" alt="${BRAND}" width="180" height="auto" style="display:inline-block;margin-bottom:12px" />
      <div style="font-size:11px;text-transform:uppercase;letter-spacing:0.2em;color:#e11d48;font-weight:700">Transport Premium Inter-Frontières</div>
    </div>

    <!-- Main Card -->
    <div style="background:linear-gradient(145deg,#141414 0%,#1a1a1a 100%);border:1px solid #2a2a2a;border-radius:20px;padding:36px 28px;box-shadow:0 20px 60px rgba(0,0,0,0.5)">
      ${inner}
    </div>

    <!-- Footer -->
    <div style="text-align:center;margin-top:28px;padding-top:20px;border-top:1px solid #1a1a1a">
      <div style="font-size:12px;color:#71717a;margin-bottom:8px">
        WhatsApp <a href="https://wa.me/22966256118" style="color:#22c55e;text-decoration:none;font-weight:600">${WHATSAPP}</a>
      </div>
      <div style="font-size:11px;color:#52525b">
        <a href="${APP_URL}" style="color:#a1a1aa;text-decoration:none">${BRAND}</a> · Bénin & Togo
      </div>
      <div style="margin-top:12px;font-size:10px;color:#3f3f46">
        Confort · Sécurité · Ponctualité
      </div>
    </div>
  </div>
</body></html>`;
}

function confirmationEmail(b: any, lang: "fr" | "en") {
  const t = lang === "en" ? {
    subject: `✨ Your VIP seat is confirmed — ${b.reference}`,
    hello: `Hello ${b.first_name}! 🎉`,
    body: "Great news — your premium seat is booked and waiting for you. Get ready for a comfortable, stress-free journey across borders.",
    highlights_title: "What awaits you",
    h1: "Air-conditioned luxury vehicle",
    h2: "Complimentary refreshments on board",
    h3: "Priority border crossing assistance",
    h4: "Professional & courteous driver",
    trip: "Trip", date: "Date", time: "Departure", formula: "Formula",
    ref: "Booking ref.", amount: "Total",
    cta: "View my booking details",
    outro: "Our team will reach out 24h before departure to confirm pick-up. Sit back, we handle the rest!",
    ps: "Need to change something? Just reply to this email or message us on WhatsApp.",
  } : {
    subject: `✨ Votre place VIP est confirmée — ${b.reference}`,
    hello: `Bonjour ${b.first_name} ! 🎉`,
    body: "Excellente nouvelle — votre place premium est réservée et vous attend. Préparez-vous pour un voyage confortable et sans stress entre les deux pays.",
    highlights_title: "Ce qui vous attend",
    h1: "Véhicule de luxe climatisé",
    h2: "Rafraîchissements offerts à bord",
    h3: "Assistance prioritaire aux frontières",
    h4: "Chauffeur professionnel & courtois",
    trip: "Trajet", date: "Date", time: "Départ", formula: "Formule",
    ref: "Réf. réservation", amount: "Total",
    cta: "Voir ma réservation",
    outro: "Notre équipe vous contactera 24h avant le départ pour confirmer votre prise en charge. Détendez-vous, on s'occupe de tout !",
    ps: "Besoin de modifier quelque chose ? Répondez à cet email ou écrivez-nous sur WhatsApp.",
  };
  const url = `${APP_URL}/confirmation/${b.reference}`;
  const inner = `
    <h1 style="margin:0 0 6px;font-size:26px;color:#ffffff;font-weight:800">${t.hello}</h1>
    <p style="margin:0 0 24px;color:#d4d4d8;line-height:1.7;font-size:15px">${t.body}</p>

    <!-- Highlights -->
    <div style="background:#0a0a0a;border:1px solid #262626;border-radius:12px;padding:20px;margin:0 0 24px">
      <div style="font-size:12px;text-transform:uppercase;letter-spacing:0.15em;color:#e11d48;font-weight:700;margin-bottom:14px">${t.highlights_title}</div>
      <table style="width:100%;border-collapse:collapse">
        <tr><td style="padding:6px 0;font-size:14px;color:#e5e5e5">✓ ${t.h1}</td></tr>
        <tr><td style="padding:6px 0;font-size:14px;color:#e5e5e5">✓ ${t.h2}</td></tr>
        <tr><td style="padding:6px 0;font-size:14px;color:#e5e5e5">✓ ${t.h3}</td></tr>
        <tr><td style="padding:6px 0;font-size:14px;color:#e5e5e5">✓ ${t.h4}</td></tr>
      </table>
    </div>

    <!-- Trip Details -->
    <div style="background:#0a0a0a;border:1px solid #262626;border-radius:12px;padding:20px;margin:0 0 24px">
      <table style="width:100%;border-collapse:collapse;font-size:14px">
        <tr><td style="padding:8px 0;color:#a1a1aa;width:40%">${t.ref}</td><td style="padding:8px 0;text-align:right;font-weight:700;color:#ffffff;font-family:monospace;font-size:15px">${b.reference}</td></tr>
        <tr><td style="padding:8px 0;color:#a1a1aa;border-top:1px solid #1f1f1f">${t.trip}</td><td style="padding:8px 0;text-align:right;color:#ffffff;border-top:1px solid #1f1f1f;font-weight:600">${dirLabel(b.direction, lang)}</td></tr>
        <tr><td style="padding:8px 0;color:#a1a1aa;border-top:1px solid #1f1f1f">${t.date}</td><td style="padding:8px 0;text-align:right;color:#ffffff;border-top:1px solid #1f1f1f">${fmtDate(b.trip_date, lang)}</td></tr>
        <tr><td style="padding:8px 0;color:#a1a1aa;border-top:1px solid #1f1f1f">${t.time}</td><td style="padding:8px 0;text-align:right;color:#ffffff;border-top:1px solid #1f1f1f;font-weight:600">${b.departure_time}</td></tr>
        <tr><td style="padding:8px 0;color:#a1a1aa;border-top:1px solid #1f1f1f">${t.formula}</td><td style="padding:8px 0;text-align:right;color:#ffffff;border-top:1px solid #1f1f1f">${b.formula === "covoiturage" ? "Covoiturage VIP" : "Privatisation VIP"}</td></tr>
        <tr><td style="padding:10px 0;color:#a1a1aa;border-top:1px solid #1f1f1f">${t.amount}</td><td style="padding:10px 0;text-align:right;border-top:1px solid #1f1f1f;font-size:20px;font-weight:800;color:#e11d48">${Number(b.amount).toLocaleString(lang === "en" ? "en-GB" : "fr-FR")} FCFA</td></tr>
      </table>
    </div>

    <!-- CTA -->
    <div style="text-align:center;margin:28px 0 24px">
      <a href="${url}" style="display:inline-block;background:linear-gradient(135deg,#e11d48 0%,#be123c 100%);color:#ffffff;text-decoration:none;padding:16px 36px;border-radius:12px;font-weight:700;font-size:15px;box-shadow:0 4px 20px rgba(225,29,72,0.4);letter-spacing:0.02em">${t.cta}</a>
    </div>

    <p style="margin:0 0 12px;color:#a1a1aa;font-size:14px;line-height:1.6">${t.outro}</p>
    <p style="margin:0;color:#71717a;font-size:12px;font-style:italic">${t.ps}</p>
  `;
  return { subject: t.subject, html: layout(t.subject, inner) };
}

function reminderEmail(b: any, lang: "fr" | "en") {
  const t = lang === "en" ? {
    subject: `🚗 Tomorrow is the big day! — ${b.reference}`,
    title: "Your trip is tomorrow!",
    body: "Everything is set for your VIP journey. Your driver is ready, the vehicle is prepared — all you need to do is show up 15 minutes early at the pick-up point.",
    tips_title: "Quick checklist",
    t1: "Valid ID / passport ready",
    t2: "Be at pick-up point 15 min early",
    t3: "Light luggage for maximum comfort",
    t4: "Charged phone for coordination",
    cta: "View my trip details",
    outro: "See you tomorrow! Bon voyage 🌟",
  } : {
    subject: `🚗 C'est demain le grand jour ! — ${b.reference}`,
    title: "Votre voyage, c'est demain !",
    body: "Tout est prêt pour votre trajet VIP. Votre chauffeur est confirmé, le véhicule préparé — il ne vous reste qu'à vous présenter 15 minutes avant au point d'embarquement.",
    tips_title: "Petit mémo",
    t1: "Pièce d'identité / passeport à portée",
    t2: "Être au point 15 min avant le départ",
    t3: "Bagages légers pour plus de confort",
    t4: "Téléphone chargé pour la coordination",
    cta: "Voir les détails de mon trajet",
    outro: "À demain ! Bon voyage 🌟",
  };
  const url = `${APP_URL}/confirmation/${b.reference}`;
  const inner = `
    <div style="text-align:center;margin-bottom:20px">
      <div style="display:inline-block;background:#e11d48;color:#ffffff;font-size:12px;font-weight:700;padding:6px 14px;border-radius:20px;text-transform:uppercase;letter-spacing:0.1em">J-1</div>
    </div>
    <h1 style="margin:0 0 8px;font-size:24px;color:#ffffff;font-weight:800;text-align:center">${t.title}</h1>
    <p style="margin:0 0 24px;color:#d4d4d8;line-height:1.7;font-size:15px;text-align:center">${t.body}</p>

    <!-- Trip summary -->
    <div style="background:#0a0a0a;border:1px solid #262626;border-radius:12px;padding:20px;margin:0 0 20px;text-align:center">
      <div style="font-size:22px;font-weight:800;color:#ffffff;margin-bottom:4px">${dirLabel(b.direction, lang)}</div>
      <div style="font-size:16px;color:#e11d48;font-weight:700">${fmtDate(b.trip_date, lang)}</div>
      <div style="font-size:14px;color:#a1a1aa;margin-top:4px">Départ ${b.departure_time}</div>
    </div>

    <!-- Tips -->
    <div style="background:#0a0a0a;border:1px solid #262626;border-radius:12px;padding:20px;margin:0 0 24px">
      <div style="font-size:12px;text-transform:uppercase;letter-spacing:0.15em;color:#e11d48;font-weight:700;margin-bottom:12px">${t.tips_title}</div>
      <table style="width:100%;border-collapse:collapse">
        <tr><td style="padding:5px 0;font-size:13px;color:#d4d4d8">☑ ${t.t1}</td></tr>
        <tr><td style="padding:5px 0;font-size:13px;color:#d4d4d8">☑ ${t.t2}</td></tr>
        <tr><td style="padding:5px 0;font-size:13px;color:#d4d4d8">☑ ${t.t3}</td></tr>
        <tr><td style="padding:5px 0;font-size:13px;color:#d4d4d8">☑ ${t.t4}</td></tr>
      </table>
    </div>

    <div style="text-align:center;margin-bottom:20px">
      <a href="${url}" style="display:inline-block;background:linear-gradient(135deg,#e11d48 0%,#be123c 100%);color:#ffffff;text-decoration:none;padding:14px 32px;border-radius:12px;font-weight:700;font-size:14px;box-shadow:0 4px 20px rgba(225,29,72,0.4)">${t.cta}</a>
    </div>
    <p style="margin:0;text-align:center;color:#a1a1aa;font-size:14px">${t.outro}</p>
  `;
  return { subject: t.subject, html: layout(t.subject, inner) };
}

function ratingInviteEmail(b: any, lang: "fr" | "en") {
  const t = lang === "en" ? {
    subject: "⭐ How was your VIP experience?",
    title: "We hope you enjoyed the ride!",
    body: "Your comfort and satisfaction mean everything to us. Share your experience in less than a minute — it helps us keep raising the bar.",
    cta: "Rate my trip",
    stars: "★★★★★",
    outro: "Thank you for choosing Le Transporteur VIP. See you on the next trip!",
  } : {
    subject: "⭐ Comment s'est passé votre voyage VIP ?",
    title: "On espère que le trajet était à la hauteur !",
    body: "Votre confort et satisfaction comptent énormément pour nous. Partagez votre expérience en moins d'une minute — ça nous aide à toujours faire mieux.",
    cta: "Noter mon voyage",
    stars: "★★★★★",
    outro: "Merci d'avoir choisi Le Transporteur VIP. À très vite pour un prochain voyage !",
  };
  const url = `${APP_URL}/noter/${b.reference}`;
  const inner = `
    <div style="text-align:center">
      <div style="font-size:42px;margin-bottom:16px">${t.stars}</div>
      <h1 style="margin:0 0 8px;font-size:24px;color:#ffffff;font-weight:800">${t.title}</h1>
      <p style="margin:0 0 28px;color:#d4d4d8;line-height:1.7;font-size:15px;max-width:400px;display:inline-block">${t.body}</p>
      <div style="margin-bottom:24px">
        <a href="${url}" style="display:inline-block;background:linear-gradient(135deg,#e11d48 0%,#be123c 100%);color:#ffffff;text-decoration:none;padding:14px 32px;border-radius:12px;font-weight:700;font-size:14px;box-shadow:0 4px 20px rgba(225,29,72,0.4)">${t.cta}</a>
      </div>
      <p style="margin:0;color:#71717a;font-size:13px">${t.outro}</p>
    </div>
  `;
  return { subject: t.subject, html: layout(t.subject, inner) };
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 200, headers: corsHeaders });
  }

  try {
    if (TRANSPORT !== "mailpit" && !Deno.env.get("RESEND_API_KEY")) {
      return new Response(JSON.stringify({ error: "RESEND_API_KEY not configured" }), {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const supabase = createClient(Deno.env.get("SUPABASE_URL")!, serviceKey);

    // SECURITY: this function sends mail from the company domain with an
    // arbitrary subject and body. Without a caller check, anyone holding the
    // public API key (which ships in the browser bundle) could send phishing
    // mail as the company. Only internal server jobs (service role) and signed
    // in staff may call it.
    const presented = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "").trim();
    let authorized = presented.length > 0 && presented === serviceKey;
    if (!authorized && presented) {
      const { data: userRes } = await supabase.auth.getUser(presented);
      const uid = userRes?.user?.id;
      if (uid) {
        const { data: admin } = await supabase
          .from("admin_users")
          .select("user_id")
          .eq("user_id", uid)
          .maybeSingle();
        authorized = !!admin;
      }
    }
    if (!authorized) {
      return new Response(JSON.stringify({ error: "unauthorized" }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const body = (await req.json()) as SendRequest;
    const lang = body.lang || "fr";

    let to = body.to || "";
    let subject = body.subject || "";
    let html = body.html || "";
    let bookingId: string | null = null;

    if (body.booking_reference && body.template !== "custom") {
      const { data: booking } = await supabase
        .from("bookings")
        .select("id, reference, first_name, last_name, email, direction, trip_date, departure_time, formula, amount")
        .eq("reference", body.booking_reference)
        .maybeSingle();

      if (!booking) {
        return new Response(JSON.stringify({ error: "Booking not found" }), {
          status: 404,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      }

      bookingId = booking.id;
      to = to || booking.email || "";
      if (!to) {
        return new Response(JSON.stringify({ error: "No email on booking" }), {
          status: 400,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      }

      const tpl =
        body.template === "confirmation" ? confirmationEmail(booking, lang) :
        body.template === "reminder" ? reminderEmail(booking, lang) :
        ratingInviteEmail(booking, lang);
      subject = tpl.subject;
      html = tpl.html;
    }

    if (!to || !subject || !html) {
      return new Response(JSON.stringify({ error: "Missing to/subject/html" }), {
        status: 400,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const { ok, result: resendBody } = await deliver(to, subject, html);

    await supabase.from("notifications").insert({
      channel: "email",
      recipient: to,
      subject,
      body: html.slice(0, 2000),
      booking_id: bookingId,
      status: ok ? "sent" : "failed",
      error_message: ok ? "" : JSON.stringify(resendBody).slice(0, 500),
      sent_at: ok ? new Date().toISOString() : null,
    });

    if (ok && bookingId && body.template === "confirmation") {
      await supabase.from("bookings").update({ email_sent_at: new Date().toISOString() }).eq("id", bookingId);
    }
    if (ok && bookingId && body.template === "reminder") {
      await supabase.from("bookings").update({ reminder_sent_at: new Date().toISOString() }).eq("id", bookingId);
    }

    return new Response(JSON.stringify({ success: ok, result: resendBody }), {
      status: ok ? 200 : 502,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (_err) {
    // Never echo internal error detail back to the caller.
    return new Response(JSON.stringify({ error: "server error" }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});
