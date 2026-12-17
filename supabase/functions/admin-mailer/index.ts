// Expéditeur des e-mails à l'administrateur (17/12/2026), par l'API Brevo. Mise en page : render.ts (ME2).
// Vide la file private.admin_email_outbox (admin_email_claim / admin_email_done) : chaque e-mail part vers toutes
// les adresses réglées dans la console. Réveillée par la base à chaque mise en file (private.wake_admin_mailer).
// Secret requis : BREVO_API_KEY. Sans lui, ou sans adresse d'expédition réglée, la fonction répond
// « non configurée » et la file reste en attente.

import { type EmailArticle, emailHtml, emailText } from './render.ts'

type Item = {
  id: number
  event: string
  subject: string
  body: string
  link: string | null
  articles: EmailArticle[] | null
  footer: string | null
}
type Claim = { sender: string | null; recipients: string[]; logo: string | null; shop: string | null; items: Item[] }

const supabaseUrl = Deno.env.get('SUPABASE_URL')!
const serverKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } })

async function rpc<T>(name: string, args: unknown): Promise<T> {
  const res = await fetch(`${supabaseUrl}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: { apikey: serverKey, Authorization: `Bearer ${serverKey}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(args),
  })
  if (!res.ok) throw new Error(`${name} : ${res.status} ${await res.text()}`)
  return (await res.json()) as T
}

Deno.serve(async () => {
  const key = Deno.env.get('BREVO_API_KEY')
  if (!key) return json({ configured: false, sent: 0 })
  let sent = 0
  for (let round = 0; round < 10; round++) {
    const claim = await rpc<Claim>('admin_email_claim', { p_limit: 50 })
    if (claim.items.length === 0) break
    const results = []
    for (const item of claim.items) {
      if (!claim.sender || claim.recipients.length === 0) {
        results.push({ id: item.id, status: 'pending', error: 'Adresse d’expédition ou destinataires non réglés.' })
        continue
      }
      const res = await fetch('https://api.brevo.com/v3/smtp/email', {
        method: 'POST',
        headers: { 'api-key': key, 'Content-Type': 'application/json', Accept: 'application/json' },
        body: JSON.stringify({
          sender: { name: 'MON MOOD.', email: claim.sender },
          to: claim.recipients.map((email) => ({ email })),
          subject: item.subject,
          textContent: emailText({ ...item, shop: claim.shop }),
          htmlContent: emailHtml({ ...item, logo: claim.logo, shop: claim.shop }),
        }),
      })
      if (res.ok) {
        sent++
        results.push({ id: item.id, status: 'sent', error: null })
      } else {
        results.push({
          id: item.id,
          status: 'failed',
          error: `Brevo ${res.status} : ${(await res.text()).slice(0, 300)}`,
        })
      }
    }
    await rpc('admin_email_done', { p_results: results })
    if (results.every((r) => r.status === 'pending')) break
  }
  return json({ configured: true, sent })
})
