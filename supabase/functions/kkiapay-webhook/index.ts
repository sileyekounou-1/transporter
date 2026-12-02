import "jsr:@supabase/functions-js/edge-runtime.d.ts"
import { createClient } from "npm:@supabase/supabase-js@2.45.0"

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, PUT, DELETE, OPTIONS",
  "Access-Control-Allow-Headers":
    "Content-Type, Authorization, X-Client-Info, Apikey, X-Webhook-Secret",
}

// Constant-time comparison so an attacker cannot recover the secret by timing.
function safeEqual(a: string, b: string): boolean {
  const enc = new TextEncoder()
  const ba = enc.encode(a)
  const bb = enc.encode(b)
  if (ba.length !== bb.length) return false
  let diff = 0
  for (let i = 0; i < ba.length; i++) diff |= ba[i] ^ bb[i]
  return diff === 0
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 200, headers: corsHeaders })
  }

  try {
    // SECURITY: this endpoint confirms bookings and therefore must only ever be
    // reachable by the payment provider. It is authenticated by a shared secret
    // sent as a header. If no secret is configured the endpoint refuses every
    // request (fail closed) rather than trusting anonymous callers.
    const expectedSecret = Deno.env.get("KKIAPAY_WEBHOOK_SECRET") || ""
    const presented =
      req.headers.get("x-webhook-secret") ||
      req.headers.get("x-kkiapay-secret") ||
      ""

    if (!expectedSecret || !presented || !safeEqual(presented, expectedSecret)) {
      return new Response(JSON.stringify({ ok: false, error: "unauthorized" }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      })
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL") as string
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") as string
    const supabase = createClient(supabaseUrl, serviceKey)

    const body = await req.json().catch(() => ({} as Record<string, unknown>))

    const reference =
      (body.partnerId as string) ||
      (body.client_reference as string) ||
      (body.reference as string) ||
      ""
    const kkiapayRef =
      (body.transactionId as string) || (body.id as string) || ""
    const status = ((body.status as string) || "").toLowerCase()
    const amount = Number(body.amount || 0)

    if (!reference) {
      return new Response(
        JSON.stringify({ ok: false, error: "missing reference" }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      )
    }

    const { data: booking } = await supabase
      .from("bookings")
      .select("id, amount, reference, email")
      .eq("reference", reference)
      .maybeSingle()

    if (!booking) {
      return new Response(
        JSON.stringify({ ok: false, error: "booking not found" }),
        { status: 404, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      )
    }

    const reportedSuccess =
      status === "success" || status === "successful" || status === "paid"

    // SECURITY: never confirm a booking for less money than it costs. A partial
    // payment is recorded but leaves the booking unconfirmed for staff review.
    const paidInFull = amount >= Number(booking.amount || 0)
    const isSuccess = reportedSuccess && paidInFull

    // Confirmation runs in one database transaction that re-checks the seat and
    // ignores replays of the same transaction id; late payments become disputes.
    let result = "failed"
    if (isSuccess) {
      const { data: rpc, error: rpcErr } = await supabase.rpc("confirm_booking_payment", {
        p_booking_id: booking.id,
        p_amount: amount,
        p_reference: kkiapayRef || reference,
      })
      if (rpcErr) throw rpcErr
      result = (rpc as { result?: string } | null)?.result || "error"
    } else {
      await supabase.from("payments").insert({
        booking_id: booking.id,
        method: "kkiapay",
        amount: amount,
        reference: kkiapayRef || reference,
        status: "failed",
      })
    }

    if (result === "confirmed" && booking.email) {
      await fetch(`${supabaseUrl}/functions/v1/send-email`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Authorization": `Bearer ${serviceKey}`,
        },
        body: JSON.stringify({ template: "confirmation", booking_reference: booking.reference }),
      }).catch(() => null)
    }

    await supabase.from("audit_logs").insert({
      action: `payment.${result}`,
      resource: "bookings",
      resource_id: booking.id,
      metadata: { reference, kkiapayRef, amount, status, paidInFull, result },
      success: result === "confirmed" || result === "duplicate" || result === "already_confirmed",
    })

    return new Response(JSON.stringify({ ok: true }), {
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    })
  } catch (_error) {
    // Never echo internal error detail to an unauthenticated caller.
    return new Response(JSON.stringify({ ok: false, error: "server error" }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    })
  }
})
