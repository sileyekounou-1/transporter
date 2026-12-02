import "jsr:@supabase/functions-js/edge-runtime.d.ts"
import { createClient } from "npm:@supabase/supabase-js@2.45.0"

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, PUT, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Authorization, X-Client-Info, Apikey",
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 200, headers: corsHeaders })
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL") as string
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") as string
    const supabase = createClient(supabaseUrl, serviceKey)

    const { data: pending } = await supabase
      .from("notifications")
      .select("id, recipient, body, booking_id")
      .eq("status", "pending")
      .eq("subject", "rating_invite")
      .eq("channel", "email")
      .limit(50)

    let sent = 0
    const emailUrl = `${supabaseUrl}/functions/v1/send-email`

    for (const n of pending || []) {
      let reference = ""
      try {
        const parsed = JSON.parse(n.body || "{}")
        reference = parsed.reference || ""
      } catch {
        reference = ""
      }

      if (!reference || !n.recipient) {
        await supabase
          .from("notifications")
          .update({ status: "failed", error_message: "missing reference or recipient" })
          .eq("id", n.id)
        continue
      }

      const res = await fetch(emailUrl, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${serviceKey}`,
        },
        body: JSON.stringify({
          template: "rating_invite",
          booking_reference: reference,
          to: n.recipient,
        }),
      })

      if (res.ok) {
        await supabase
          .from("notifications")
          .update({ status: "sent", sent_at: new Date().toISOString() })
          .eq("id", n.id)
        sent++
      } else {
        const errBody = await res.text().catch(() => "unknown")
        await supabase
          .from("notifications")
          .update({ status: "failed", error_message: errBody.slice(0, 500) })
          .eq("id", n.id)
      }
    }

    await supabase.from("audit_logs").insert({
      action: "rating_invites.dispatch",
      resource: "notifications",
      metadata: { sent, total: pending?.length || 0 },
    })

    return new Response(
      JSON.stringify({ sent, total: pending?.length || 0 }),
      { headers: { ...corsHeaders, "Content-Type": "application/json" } }
    )
  } catch (_error) {
    return new Response(
      JSON.stringify({ error: "server error" }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    )
  }
})
