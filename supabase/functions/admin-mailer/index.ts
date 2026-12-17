// Expéditeur des e-mails à l'administrateur (17/12/2026), par l'API Brevo.
// Vide la file private.admin_email_outbox (admin_email_claim / admin_email_done) : chaque e-mail part vers toutes
// les adresses réglées dans la console. Réveillée par la base à chaque mise en file (private.wake_admin_mailer).
// Secret requis : BREVO_API_KEY. Sans lui, ou sans adresse d'expédition réglée, la fonction répond
// « non configurée » et la file reste en attente.

type Item = { id: number; subject: string; body: string; link: string | null }
type Claim = { sender: string | null; recipients: string[]; items: Item[] }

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

const escape = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')

/** Corps HTML sobre : bandeau orange, texte, bouton vers la console. */
export function html(item: Item): string {
  const lines = escape(item.body).replace(/\n/g, '<br>')
  const button = item.link
    ? `<p style="margin:20px 0 0"><a href="${escape(item.link)}" style="background:#FF7A00;color:#111827;text-decoration:none;font-weight:700;padding:10px 18px;border-radius:999px;display:inline-block">Ouvrir dans la console</a></p>`
    : ''
  return `<!doctype html><html lang="fr"><body style="margin:0;background:#F3F4F6;font-family:Arial,sans-serif;color:#111827">
<div style="max-width:560px;margin:0 auto;padding:16px"><div style="background:#FFFFFF;border-radius:14px;overflow:hidden">
<div style="background:#FF7A00;padding:12px 18px;font-weight:700;font-size:16px">MON MOOD.</div>
<div style="padding:18px;font-size:14px;line-height:1.55"><h1 style="margin:0 0 12px;font-size:17px">${escape(item.subject.replace(/^MON MOOD\. · /, ''))}</h1>${lines}${button}</div></div>
<p style="font-size:12px;color:#4B5563;margin:10px 4px">E-mail automatique. Choisissez les actions et les adresses dans la console › Paramètres.</p></div></body></html>`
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
          textContent: item.body + (item.link ? `\n\nOuvrir dans la console : ${item.link}` : ''),
          htmlContent: html(item),
        }),
      })
      if (res.ok) {
        sent++
        results.push({ id: item.id, status: 'sent', error: null })
      } else {
        results.push({ id: item.id, status: 'failed', error: `Brevo ${res.status} : ${(await res.text()).slice(0, 300)}` })
      }
    }
    await rpc('admin_email_done', { p_results: results })
    if (results.every((r) => r.status === 'pending')) break
  }
  return json({ configured: true, sent })
})
