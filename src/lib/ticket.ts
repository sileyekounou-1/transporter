import jsPDF from "jspdf"
import QRCode from "qrcode"

export type TicketData = {
  reference: string
  firstName: string
  lastName: string
  direction: string
  tripDate: string
  departureTime: string
  formula: string
  locationName?: string
  amount: number
  lang: "fr" | "en"
  validFrom?: string
  validUntil?: string
}

const L = {
  fr: {
    title: "BILLET DE VOYAGE VIP",
    brand: "Le Transporteur VIP",
    tagline: "Chaque trajet merite un confort VIP.",
    ref: "Reference",
    name: "Voyageur",
    trip: "Trajet",
    date: "Date",
    time: "Depart",
    formula: "Formule",
    pickup: "Point d'embarquement",
    amount: "Montant",
    validFrom: "Valide a partir de",
    validUntil: "Expire le",
    scan: "Scannez a l'embarquement",
    note: "Presentez ce billet et une piece d'identite au chauffeur.",
    footer: "contact@letransporteurvip.com | +229 66 25 61 18",
    perks: ["Vehicule climatise", "Rafraichissements offerts", "Assistance frontieres", "Chauffeur professionnel"],
    enjoy: "Bon voyage !",
  },
  en: {
    title: "VIP TRAVEL TICKET",
    brand: "Le Transporteur VIP",
    tagline: "Every trip deserves VIP comfort.",
    ref: "Reference",
    name: "Traveller",
    trip: "Trip",
    date: "Date",
    time: "Departure",
    formula: "Formula",
    pickup: "Pick-up point",
    amount: "Amount",
    validFrom: "Valid from",
    validUntil: "Expires on",
    scan: "Scan at boarding",
    note: "Show this ticket and a valid ID to the driver.",
    footer: "contact@letransporteurvip.com | +229 66 25 61 18",
    perks: ["Air-conditioned vehicle", "Complimentary refreshments", "Border assistance", "Professional driver"],
    enjoy: "Enjoy your trip!",
  },
}

function safe(s: string | undefined | null): string {
  if (!s) return ""
  return s
    .normalize("NFKC")
    .replace(/[\u00A0\u202F\u2007\u2009\u200A\u200B]/g, " ")
    .replace(/\u2192/g, "->")
    .replace(/\u2190/g, "<-")
    .replace(/[\u2013\u2014]/g, "-")
    .replace(/[\u2018\u2019\u201A\u201B]/g, "'")
    .replace(/[\u201C\u201D\u201E\u201F]/g, '"')
    .replace(/\u2026/g, "...")
}

function formatAmount(n: number): string {
  const str = Math.round(n).toString()
  const withSpaces = str.replace(/\B(?=(\d{3})+(?!\d))/g, " ")
  return `${withSpaces} FCFA`
}

async function loadLogoAsBase64(): Promise<string | null> {
  try {
    const response = await fetch("/LOGO_TRVIP_BLANC.png")
    const blob = await response.blob()
    return new Promise((resolve) => {
      const reader = new FileReader()
      reader.onloadend = () => resolve(reader.result as string)
      reader.onerror = () => resolve(null)
      reader.readAsDataURL(blob)
    })
  } catch {
    return null
  }
}

export async function generateTicketPDF(d: TicketData): Promise<Blob> {
  const l = L[d.lang]
  const doc = new jsPDF({ unit: "mm", format: "a4" })
  const pageWidth = doc.internal.pageSize.getWidth()
  const pageHeight = doc.internal.pageSize.getHeight()

  // --- Background ---
  doc.setFillColor(255, 255, 255)
  doc.rect(0, 0, pageWidth, pageHeight, "F")

  // --- Top header band (dark) ---
  const headerH = 52
  doc.setFillColor(12, 12, 14)
  doc.rect(0, 0, pageWidth, headerH, "F")

  // Red accent line at bottom of header
  doc.setFillColor(225, 29, 72)
  doc.rect(0, headerH, pageWidth, 1.5, "F")

  // Logo
  const logoData = await loadLogoAsBase64()
  if (logoData) {
    doc.addImage(logoData, "PNG", 15, 8, 42, 14)
  } else {
    doc.setTextColor(255, 255, 255)
    doc.setFont("helvetica", "bold")
    doc.setFontSize(16)
    doc.text(safe(l.brand), 15, 18)
  }

  // Tagline
  doc.setTextColor(225, 29, 72)
  doc.setFont("helvetica", "normal")
  doc.setFontSize(8)
  doc.text(safe(l.tagline.toUpperCase()), 15, 28)

  // Title
  doc.setTextColor(255, 255, 255)
  doc.setFont("helvetica", "bold")
  doc.setFontSize(20)
  doc.text(safe(l.title), 15, 42)

  // Reference in header right
  doc.setTextColor(200, 200, 200)
  doc.setFont("helvetica", "normal")
  doc.setFontSize(9)
  doc.text(safe(l.ref), pageWidth - 15, 14, { align: "right" })
  doc.setTextColor(255, 255, 255)
  doc.setFont("helvetica", "bold")
  doc.setFontSize(14)
  doc.text(safe(d.reference), pageWidth - 15, 22, { align: "right" })

  // --- QR Code section ---
  const qrPayload = JSON.stringify({ ref: d.reference, t: "tvip" })
  const qrDataUrl = await QRCode.toDataURL(qrPayload, { width: 800, margin: 1, color: { dark: "#0c0c0e", light: "#ffffff" } })
  const qrSize = 44
  const qrX = pageWidth - 15 - qrSize
  const qrY = headerH + 12
  
  // QR background box
  doc.setFillColor(248, 248, 250)
  doc.setDrawColor(230, 230, 230)
  doc.roundedRect(qrX - 4, qrY - 4, qrSize + 8, qrSize + 16, 3, 3, "FD")
  doc.addImage(qrDataUrl, "PNG", qrX, qrY, qrSize, qrSize)
  
  // Scan text under QR
  doc.setTextColor(100, 100, 100)
  doc.setFont("helvetica", "normal")
  doc.setFontSize(7)
  doc.text(safe(l.scan), qrX + qrSize / 2, qrY + qrSize + 6, { align: "center" })

  // --- Trip details section ---
  let y = headerH + 18
  const labelX = 15
  const valueX = 52

  const drawRow = (label: string, value: string, highlight = false) => {
    doc.setFont("helvetica", "normal")
    doc.setFontSize(9)
    doc.setTextColor(120, 120, 120)
    doc.text(safe(label), labelX, y)
    doc.setFont("helvetica", "bold")
    doc.setFontSize(highlight ? 11 : 10)
    doc.setTextColor(highlight ? 225 : 20, highlight ? 29 : 20, highlight ? 72 : 20)
    doc.text(safe(value), valueX, y)
    y += 9
  }

  drawRow(l.name, `${d.firstName} ${d.lastName}`)
  drawRow(l.trip, d.direction)
  drawRow(l.date, d.tripDate)
  drawRow(l.time, d.departureTime)
  drawRow(l.formula, d.formula)
  if (d.locationName) drawRow(l.pickup, d.locationName)
  y += 2
  drawRow(l.amount, formatAmount(d.amount), true)
  if (d.validFrom) drawRow(l.validFrom, d.validFrom)
  if (d.validUntil) drawRow(l.validUntil, d.validUntil)

  // --- Dashed separator (tear line) ---
  y = Math.max(y + 8, qrY + qrSize + 20)
  doc.setDrawColor(200, 200, 200)
  doc.setLineDashPattern([2, 2], 0)
  doc.line(15, y, pageWidth - 15, y)
  doc.setLineDashPattern([], 0)

  // --- Perks section ---
  y += 12
  doc.setFillColor(248, 248, 250)
  doc.roundedRect(15, y - 5, pageWidth - 30, 32, 3, 3, "F")
  
  doc.setTextColor(225, 29, 72)
  doc.setFont("helvetica", "bold")
  doc.setFontSize(9)
  doc.text(safe(d.lang === "fr" ? "SERVICES INCLUS" : "INCLUDED SERVICES"), 22, y + 2)

  doc.setTextColor(60, 60, 60)
  doc.setFont("helvetica", "normal")
  doc.setFontSize(9)
  let perkY = y + 10
  l.perks.forEach((perk) => {
    doc.text(`> ${safe(perk)}`, 22, perkY)
    perkY += 6
  })

  // --- Enjoy message ---
  y = perkY + 10
  doc.setTextColor(225, 29, 72)
  doc.setFont("helvetica", "bold")
  doc.setFontSize(14)
  doc.text(safe(l.enjoy), pageWidth / 2, y, { align: "center" })

  // --- Note ---
  y += 10
  doc.setTextColor(100, 100, 100)
  doc.setFont("helvetica", "normal")
  doc.setFontSize(8)
  doc.text(safe(l.note), pageWidth / 2, y, { align: "center" })

  // --- Footer ---
  doc.setFillColor(12, 12, 14)
  doc.rect(0, pageHeight - 14, pageWidth, 14, "F")
  doc.setTextColor(160, 160, 160)
  doc.setFont("helvetica", "normal")
  doc.setFontSize(8)
  doc.text(safe(l.footer), pageWidth / 2, pageHeight - 5, { align: "center" })

  // Decorative red corner accents
  doc.setFillColor(225, 29, 72)
  doc.rect(0, pageHeight - 14, 3, 14, "F")
  doc.rect(pageWidth - 3, pageHeight - 14, 3, 14, "F")

  return doc.output("blob")
}

export async function downloadTicketPDF(d: TicketData) {
  const blob = await generateTicketPDF(d)
  const url = URL.createObjectURL(blob)
  const a = document.createElement("a")
  a.href = url
  a.download = `TVIP-${d.reference}.pdf`
  document.body.appendChild(a)
  a.click()
  document.body.removeChild(a)
  URL.revokeObjectURL(url)
}
