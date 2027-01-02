// Lot 10.2 — Expéditeur des notifications push (Firebase Cloud Messaging, API HTTP v1).
// Vide la file public.notification_outbox (canal push) : chaque notification part vers tous les téléphones du
// destinataire. Les jetons refusés par FCM (application désinstallée) sont retirés. Réveillée par la base à chaque
// mise en file (private.wake_push_sender) ; un appel sans travail ne fait rien.
// Secret requis : FIREBASE_SERVICE_ACCOUNT (JSON du compte de service Firebase). Sans lui, la fonction répond
// « non configurée » et la file reste en attente.

type Item = { id: number; title: string; body: string; data: Record<string, unknown>; tokens: string[] }
type ServiceAccount = { client_email: string; private_key: string; project_id: string }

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

const b64url = (data: ArrayBuffer | string) =>
  btoa(typeof data === 'string' ? data : String.fromCharCode(...new Uint8Array(data)))
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=+$/, '')

async function accessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000)
  const header = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))
  const claims = b64url(
    JSON.stringify({
      iss: sa.client_email,
      scope: 'https://www.googleapis.com/auth/firebase.messaging',
      aud: 'https://oauth2.googleapis.com/token',
      iat: now,
      exp: now + 3600,
    }),
  )
  const pem = sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '')
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0))
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, [
    'sign',
  ])
  const signature = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(`${header}.${claims}`))
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${header}.${claims}.${b64url(signature)}`,
    }),
  })
  if (!res.ok) throw new Error(`Jeton Google refusé : ${res.status}`)
  return (await res.json()).access_token as string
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
  const raw = Deno.env.get('FIREBASE_SERVICE_ACCOUNT')
  if (!raw) return json({ configured: false, sent: 0 })
  const sa = JSON.parse(raw) as ServiceAccount
  const token = await accessToken(sa)
  let sent = 0
  for (let round = 0; round < 10; round++) {
    const items = await rpc<Item[]>('push_claim', { p_limit: 100 })
    if (items.length === 0) break
    const results = []
    for (const item of items) {
      if (item.tokens.length === 0) {
        results.push({ id: item.id, status: 'skipped', error: 'Aucun téléphone enregistré.', dead_tokens: [] })
        continue
      }
      const data = Object.fromEntries(Object.entries(item.data ?? {}).map(([k, v]) => [k, String(v)]))
      // Photo de l'article (rendez-vous du jour), prise dans le catalogue public.
      const image = data.image ? `${supabaseUrl}/storage/v1/object/public/catalog-public/${data.image.split('/').map(encodeURIComponent).join('/')}` : null
      const dead: string[] = []
      let ok = 0
      let lastError = ''
      for (const t of item.tokens) {
        const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
          method: 'POST',
          headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
          body: JSON.stringify({
            message: {
              token: t,
              notification: { title: item.title, body: item.body },
              data,
              android: {
                priority: 'high',
                notification: { color: '#306E35', sound: 'default', channel_id: 'burkibuy', ...(image ? { image } : {}) },
              },
            },
          }),
        })
        if (res.ok) {
          ok++
          continue
        }
        const text = await res.text()
        lastError = `${res.status} ${text.slice(0, 200)}`
        if (res.status === 404 || text.includes('UNREGISTERED') || text.includes('INVALID_ARGUMENT')) dead.push(t)
      }
      sent += ok
      results.push({ id: item.id, status: ok > 0 ? 'sent' : 'failed', error: ok > 0 ? null : lastError, dead_tokens: dead })
    }
    await rpc('push_done', { p_results: results })
  }
  return json({ configured: true, sent })
})
