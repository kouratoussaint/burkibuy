// Expéditeur des e-mails par l'API Brevo : e-mails à l'administrateur (17/12/2026, ME2) et aux clients (D96).
// Mise en page : render.ts. Réveillée par la base à chaque mise en file (private.wake_admin_mailer) et chaque jour.
// Quota du jour partagé (offre Brevo gratuite : 300 e-mails, réglable) : e-mails de commande des clients d'abord,
// puis e-mails à l'administrateur, puis promotions (reportées au lendemain si le quota est atteint).
// Secret requis : BREVO_API_KEY. Sans lui, ou sans adresse d'expédition réglée, la fonction répond
// « non configurée » et les files restent en attente.

import { jsPDF } from 'npm:jspdf@4.2.1'
import { autoTable } from 'npm:jspdf-autotable@5.0.9'
import { drawReceipt, type ReceiptData, type ReceiptLogo } from '../_shared/receipt.ts'
import { type EmailArticle, emailHtml, emailText } from './render.ts'

type AdminItem = {
  id: number
  event: string
  subject: string
  body: string
  link: string | null
  articles: EmailArticle[] | null
  footer: string | null
}
type AdminClaim = {
  sender: string | null
  recipients: string[]
  logo: string | null
  shop: string | null
  items: AdminItem[]
}
type ClientItem = {
  id: number
  event: string
  to: string[]
  subject: string
  body: string
  footer: string | null
  articles: EmailArticle[] | null
  link: string | null
  notice: string | null
  unsubscribe: string | null
  receipt: ReceiptData | null
}
type ClientClaim = {
  sender: string | null
  reply_to: string | null
  logo: string | null
  receipt_logo: string | null
  shop: string | null
  /** Texte du bouton des e-mails aux clients (B73). */
  button?: string | null
  items: ClientItem[]
}
type Result = { id: number; status: 'sent' | 'failed' | 'pending'; error: string | null }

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
  // Une fonction sans résultat (« …_done ») répond sans contenu.
  const text = await res.text()
  return (text ? JSON.parse(text) : null) as T
}

async function brevo(key: string, payload: unknown): Promise<string | null> {
  const res = await fetch('https://api.brevo.com/v3/smtp/email', {
    method: 'POST',
    headers: { 'api-key': key, 'Content-Type': 'application/json', Accept: 'application/json' },
    body: JSON.stringify(payload),
  })
  return res.ok ? null : `Brevo ${res.status} : ${(await res.text()).slice(0, 300)}`
}

function base64(bytes: Uint8Array): string {
  let s = ''
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000))
  return btoa(s)
}

/** Logo des reçus (copie de docs/brand/logo-fond-blanc.png publiée avec la console), lu une fois. */
let receiptLogo: Promise<ReceiptLogo | null> | null = null
function loadReceiptLogo(url: string | null): Promise<ReceiptLogo | null> {
  if (!url) return Promise.resolve(null)
  receiptLogo ??= fetch(url)
    .then(async (r) => {
      if (!r.ok) return null
      const data = new Uint8Array(await r.arrayBuffer())
      const props = new jsPDF().getImageProperties(data)
      return { data, w: props.width, h: props.height }
    })
    .catch(() => null)
  return receiptLogo
}

async function receiptAttachment(r: ReceiptData, logoUrl: string | null) {
  const doc = drawReceipt(jsPDF, autoTable, r, await loadReceiptLogo(logoUrl))
  return { name: `recu-${r.receipt_number}.pdf`, content: base64(new Uint8Array(doc.output('arraybuffer'))) }
}

async function sendClients(key: string, category: 'orders' | 'promotions', left: number): Promise<number> {
  for (let round = 0; round < 10 && left > 0; round++) {
    const claim = await rpc<ClientClaim>('client_email_claim', { p_category: category, p_limit: Math.min(50, left) })
    if (claim.items.length === 0) break
    const results: Result[] = []
    for (const item of claim.items) {
      if (!claim.sender) {
        results.push({ id: item.id, status: 'pending', error: 'Adresse d’expédition non réglée.' })
        continue
      }
      try {
        const content = { ...item, button: claim.button || 'Ouvrir l’application', logo: claim.logo, shop: claim.shop }
        const error = await brevo(key, {
          sender: { name: claim.shop || 'BurkiBuy', email: claim.sender },
          to: item.to.map((email) => ({ email })),
          ...(claim.reply_to ? { replyTo: { email: claim.reply_to } } : {}),
          subject: item.subject,
          textContent: emailText(content),
          htmlContent: emailHtml(content),
          ...(item.unsubscribe ? { headers: { 'List-Unsubscribe': `<${item.unsubscribe}>` } } : {}),
          ...(item.receipt ? { attachment: [await receiptAttachment(item.receipt, claim.receipt_logo)] } : {}),
        })
        if (!error) left--
        results.push({ id: item.id, status: error ? 'failed' : 'sent', error })
      } catch (e) {
        results.push({ id: item.id, status: 'failed', error: String(e).slice(0, 300) })
      }
    }
    await rpc('client_email_done', { p_results: results })
    if (results.every((r) => r.status === 'pending')) break
  }
  return left
}

async function sendTeam(key: string, left: number): Promise<number> {
  for (let round = 0; round < 10 && left > 0; round++) {
    const claim = await rpc<AdminClaim>('admin_email_claim', { p_limit: Math.min(50, left) })
    if (claim.items.length === 0) break
    const results: Result[] = []
    for (const item of claim.items) {
      if (!claim.sender || claim.recipients.length === 0) {
        results.push({ id: item.id, status: 'pending', error: 'Adresse d’expédition ou destinataires non réglés.' })
        continue
      }
      const error = await brevo(key, {
        sender: { name: 'BurkiBuy', email: claim.sender },
        to: claim.recipients.map((email) => ({ email })),
        subject: item.subject,
        textContent: emailText({ ...item, shop: claim.shop }),
        htmlContent: emailHtml({ ...item, logo: claim.logo, shop: claim.shop }),
      })
      if (!error) left--
      results.push({ id: item.id, status: error ? 'failed' : 'sent', error })
    }
    await rpc('admin_email_done', { p_results: results })
    if (results.every((r) => r.status === 'pending')) break
  }
  return left
}

// Lot S1 (M2) : seule la base (pg_net, en-tête x-mm-wake) peut réveiller la fonction ; tout autre appel est refusé.
async function wakeAllowed(req: Request): Promise<boolean> {
  const secret = req.headers.get('x-mm-wake')
  if (!secret || secret.length > 200) return false
  try {
    return await rpc<boolean>('wake_check', { p_secret: secret })
  } catch {
    return false
  }
}

Deno.serve(async (req) => {
  if (!(await wakeAllowed(req))) return json({ error: 'unauthorized' }, 401)
  const key = Deno.env.get('BREVO_API_KEY')
  if (!key) return json({ configured: false, sent: 0 })
  const quota = await rpc<{ left: number; sender: string | null }>('mail_quota', {})
  if (!quota.sender) return json({ configured: false, sent: 0 })
  const start = quota.left
  let left = await sendClients(key, 'orders', start)
  left = await sendTeam(key, left)
  left = await sendClients(key, 'promotions', left)
  return json({ configured: true, sent: start - left, left })
})
