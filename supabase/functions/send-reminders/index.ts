import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, PUT, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Authorization, X-Client-Info, Apikey",
};

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 200, headers: corsHeaders });
  }

  try {
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    const tomorrow = new Date();
    tomorrow.setUTCHours(0, 0, 0, 0);
    tomorrow.setUTCDate(tomorrow.getUTCDate() + 1);
    const iso = tomorrow.toISOString().slice(0, 10);

    const { data: bookings } = await supabase
      .from("bookings")
      .select("reference, email")
      .eq("status", "confirmed")
      .eq("trip_date", iso)
      .is("reminder_sent_at", null)
      .not("email", "is", null)
      .neq("email", "");

    let sent = 0;
    const url = `${Deno.env.get("SUPABASE_URL")}/functions/v1/send-email`;
    for (const b of bookings || []) {
      const r = await fetch(url, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Authorization": `Bearer ${Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")}`,
        },
        body: JSON.stringify({ template: "reminder", booking_reference: b.reference }),
      });
      if (r.ok) sent++;
    }

    await supabase.from("audit_logs").insert({
      action: "reminders.dispatch",
      resource: "bookings",
      metadata: { date: iso, sent, total: bookings?.length || 0 },
    });

    return new Response(JSON.stringify({ sent, total: bookings?.length || 0 }), {
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (err) {
    return new Response(JSON.stringify({ error: String(err) }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});
