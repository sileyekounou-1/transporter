import { useState, type FormEvent } from "react"
import { Link, useNavigate } from "react-router-dom"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { FormField } from "@/components/ui/form-field"
import { ArrowLeft, Search } from "lucide-react"
import { useI18n } from "@/lib/i18n"

export default function StatusPage() {
  const [reference, setReference] = useState("")
  const nav = useNavigate()
  const { t } = useI18n()

  function submit(e: FormEvent) {
    e.preventDefault()
    const ref = reference.trim()
    if (ref) nav(`/confirmation/${encodeURIComponent(ref)}`)
  }

  return (
    <div className="mx-auto max-w-md px-4 py-10 sm:px-6 sm:py-16">
      <Button asChild variant="ghost" size="sm" className="mb-4 -ml-2 text-muted-foreground">
        <Link to="/">
          <ArrowLeft className="size-4" /> {t("status.backHome")}
        </Link>
      </Button>
      <Card>
        <CardHeader>
          <CardTitle>{t("status.title")}</CardTitle>
          <CardDescription>{t("status.subtitle")}</CardDescription>
        </CardHeader>
        <CardContent>
          <form onSubmit={submit} className="grid gap-4">
            <FormField>
              <Label htmlFor="status-reference">{t("common.reference")}</Label>
              <Input
                id="status-reference"
                placeholder="TVIP-XXXXXXXX"
                autoComplete="off"
                value={reference}
                onChange={(e) => setReference(e.target.value.toUpperCase())}
              />
            </FormField>
            <Button type="submit" disabled={!reference.trim()}>
              <Search className="mr-2 size-4" /> {t("status.check")}
            </Button>
          </form>
        </CardContent>
      </Card>
    </div>
  )
}
