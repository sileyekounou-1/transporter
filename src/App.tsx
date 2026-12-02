import { lazy, Suspense } from "react"
import { Route, Routes } from "react-router-dom"
import { BrandHeader } from "@/components/brand-header"
import { Loader as Loader2 } from "lucide-react"

const LandingPage = lazy(() => import("@/pages/landing"))
const ReservePage = lazy(() => import("@/pages/reserve"))
const PrivatisationPage = lazy(() => import("@/pages/privatisation"))
const ConfirmationPage = lazy(() => import("@/pages/confirmation"))
const StatusPage = lazy(() => import("@/pages/status"))
const AdminPage = lazy(() => import("@/pages/admin"))
const RatingPage = lazy(() => import("@/pages/rating"))
const DriverPortalPage = lazy(() => import("@/pages/driver"))
const ReviewsPage = lazy(() => import("@/pages/reviews"))
const AgentPortalPage = lazy(() => import("@/pages/agent"))
const PartnerPortalPage = lazy(() => import("@/pages/partner"))
const ContactPage = lazy(() => import("@/pages/info").then((m) => ({ default: m.ContactPage })))
const FaqPage = lazy(() => import("@/pages/info").then((m) => ({ default: m.FaqPage })))
const TermsPage = lazy(() => import("@/pages/info").then((m) => ({ default: m.TermsPage })))
const PrivacyPolicyPage = lazy(() => import("@/pages/info").then((m) => ({ default: m.PrivacyPolicyPage })))
const CookiePolicyPage = lazy(() => import("@/pages/info").then((m) => ({ default: m.CookiePolicyPage })))

function RouteFallback() {
  return (
    <div className="flex min-h-[50vh] items-center justify-center">
      <Loader2 className="size-6 animate-spin text-primary" />
    </div>
  )
}

export function App() {
  return (
    <div className="flex min-h-svh flex-col bg-background">
      <a
        href="#main"
        className="sr-only focus:not-sr-only focus:absolute focus:left-4 focus:top-4 focus:z-50 focus:rounded-md focus:bg-primary focus:px-4 focus:py-2 focus:text-primary-foreground focus:shadow-lg"
      >
        Skip to content
      </a>
      <BrandHeader />
      <main id="main" className="flex-1">
        <Suspense fallback={<RouteFallback />}>
          <Routes>
            <Route path="/" element={<LandingPage />} />
            <Route path="/reserver" element={<ReservePage />} />
            <Route path="/privatisation" element={<PrivatisationPage />} />
            <Route path="/confirmation/:reference" element={<ConfirmationPage />} />
            <Route path="/statut" element={<StatusPage />} />
            <Route path="/noter/:reference" element={<RatingPage />} />
            <Route path="/contact" element={<ContactPage />} />
            <Route path="/faq" element={<FaqPage />} />
            <Route path="/conditions" element={<TermsPage />} />
            <Route path="/confidentialite" element={<PrivacyPolicyPage />} />
            <Route path="/cookies" element={<CookiePolicyPage />} />
            <Route path="/admin" element={<AdminPage />} />
            <Route path="/chauffeur" element={<DriverPortalPage />} />
            <Route path="/chauffeur/:token" element={<DriverPortalPage />} />
            <Route path="/avis" element={<ReviewsPage />} />
            <Route path="/agent/:token" element={<AgentPortalPage />} />
            <Route path="/partenaire/:token" element={<PartnerPortalPage />} />
          </Routes>
        </Suspense>
      </main>
    </div>
  )
}

export default App
