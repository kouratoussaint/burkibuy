// Mise en page des e-mails à l'administrateur (ME2, maquettes ME-W-Modeles / ME-M-Email validées le 17/12/2026) et aux
// clients (D96, maquettes EC : bouton « Ouvrir l'application », mention automatique, lien de désabonnement).
// Fichier sans dépendance, partagé : l'expéditeur (Deno) l'utilise pour envoyer, la console Web pour l'aperçu, afin
// que l'aperçu soit exactement l'e-mail reçu.
// Mise en forme : la même grammaire que les textes de l'application (apps/admin_web/src/lib/richText.ts) :
//   **gras**  *italique*  ++souligné++  [texte](https://…)  ### intertitre  - puce  1. liste numérotée
// Les valeurs insérées par les balises arrivent encadrées par U+E000 … U+E001 : elles sont affichées telles quelles
// (un nom ou un avis client contenant ** ou [lien](…) ne met rien en forme et ne crée aucun lien).
// Un paragraphe « [[articles]] » (balise {{commande.articles}}) devient le tableau des articles.

export interface EmailArticle {
  article: string
  variante?: string | null
  quantite: number
  prix: string
}

export interface EmailContent {
  subject: string
  body: string
  link?: string | null
  articles?: EmailArticle[] | null
  footer?: string | null
  /** Adresse absolue du logo officiel (copie redimensionnée docs/brand/logo-email.png). */
  logo?: string | null
  /** Nom de la boutique : retiré du début de l'objet pour le titre de l'e-mail. */
  shop?: string | null
  /** Texte du bouton (par défaut « Ouvrir dans la console »). */
  button?: string | null
  /** Mention automatique sous le pied de page (« Vous recevez cet e-mail parce que… »). */
  notice?: string | null
  /** Lien « Ne plus recevoir ces e-mails » (e-mails Promotions). */
  unsubscribe?: string | null
}

const ARTICLES = '[[articles]]'
const ORANGE = '#FF7A00'
const INK = '#111827'
const MUTED = '#4B5563'
const LINE = '#E5E7EB'

const escape = (s: string) =>
  s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')

/** Texte sans les marques de valeur. */
export const unmark = (s: string) => s.replace(/[\uE000\uE001]/g, '')

type Block =
  { kind: 'paragraph' | 'heading' | 'bullet'; text: string } | { kind: 'numbered'; text: string; number: number }

const BULLET = /^\s*[-•*]\s+(.*)$/
const NUMBERED = /^\s*(\d{1,3})[.)]\s+(.*)$/
const HEADING = /^\s*#{1,3}\s+(.*)$/

function blocks(source: string): Block[] {
  const out: Block[] = []
  let para: string[] = []
  const flush = () => {
    if (para.length) out.push({ kind: 'paragraph', text: para.join('\n') })
    para = []
  }
  for (const line of source.replace(/\r\n/g, '\n').split('\n')) {
    let m: RegExpMatchArray | null
    if (!line.trim()) flush()
    else if (line.trim() === ARTICLES) {
      flush()
      out.push({ kind: 'paragraph', text: ARTICLES })
    } else if ((m = line.match(HEADING))) {
      flush()
      out.push({ kind: 'heading', text: (m[1] ?? '').trim() })
    } else if ((m = line.match(BULLET))) {
      flush()
      out.push({ kind: 'bullet', text: (m[1] ?? '').trim() })
    } else if ((m = line.match(NUMBERED))) {
      flush()
      out.push({ kind: 'numbered', text: (m[2] ?? '').trim(), number: Number(m[1]) })
    } else para.push(line.trimEnd())
  }
  flush()
  return out
}

const INLINE =
  /\*\*(.+?)\*\*|\+\+(.+?)\+\+|\[([^\]\n]+)\]\(([^)\s]+)\)|(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])|(?<![\w_])_(?!\s)(.+?)(?<!\s)_(?![\w_])/g

/** Remplace chaque valeur marquée par un repère sans caractère de mise en forme, rendu ensuite tel quel. */
function protect(text: string): { text: string; restore: (s: string) => string } {
  const values: string[] = []
  const masked = text.replace(/\uE000([^\uE000\uE001]*)\uE001/g, (_, v: string) => {
    values.push(v)
    return `\uE002${values.length - 1}\uE003`
  })
  const restore = (s: string) => s.replace(/\uE002(\d+)\uE003/g, (_, i: string) => values[Number(i)] ?? '')
  return { text: unmark(masked), restore }
}

function inline(text: string, restore: (s: string) => string): string {
  let html = ''
  let at = 0
  const plain = (s: string) => escape(restore(s)).replace(/\n/g, '<br>')
  for (const m of text.matchAll(INLINE)) {
    const start = m.index ?? 0
    html += plain(text.slice(at, start))
    if (m[1] !== undefined) html += `<strong>${inline(m[1], restore)}</strong>`
    else if (m[2] !== undefined) html += `<u>${inline(m[2], restore)}</u>`
    else if (m[3] !== undefined) {
      const url = restore(m[4] ?? '')
      html += /^https:\/\/\S+$/.test(url)
        ? `<a href="${escape(url)}" style="color:${INK};text-decoration:underline">${inline(m[3], restore)}</a>`
        : plain(m[0])
    } else html += `<em>${inline((m[5] ?? m[6]) as string, restore)}</em>`
    at = start + m[0].length
  }
  return html + plain(text.slice(at))
}

function articlesTable(articles: EmailArticle[]): string {
  const th = `font-size:12px;color:${MUTED};font-weight:400;padding:0 0 6px;border-bottom:1px solid ${LINE}`
  const td = `font-size:13px;padding:8px 0;border-bottom:1px solid ${LINE};vertical-align:middle`
  const rows = articles
    .map(
      (a) =>
        `<tr><td style="${td}">${escape(a.article)}${
          a.variante ? `<br><span style="font-size:11px;color:${MUTED}">${escape(a.variante)}</span>` : ''
        }</td><td style="${td};text-align:center">${a.quantite}</td><td style="${td};text-align:right;white-space:nowrap">${escape(a.prix)}</td></tr>`,
    )
    .join('')
  return `<table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="border-collapse:collapse;margin:4px 0 14px"><tr><th align="left" style="${th}">Article</th><th style="${th};text-align:center;width:48px">Qté</th><th style="${th};text-align:right;width:110px">Prix</th></tr>${rows}</table>`
}

/** Corps du texte en HTML (sans l'enveloppe), utilisé aussi par l'aperçu. */
export function bodyHtml(body: string, articles?: EmailArticle[] | null): string {
  const out: string[] = []
  let list: { tag: 'ul' | 'ol'; items: string[] } | null = null
  const close = () => {
    if (list) out.push(`<${list.tag} style="margin:0 0 12px;padding-left:20px">${list.items.join('')}</${list.tag}>`)
    list = null
  }
  for (const b of blocks(body)) {
    const { text, restore } = protect(b.text)
    if (b.kind === 'bullet' || b.kind === 'numbered') {
      const tag = b.kind === 'bullet' ? 'ul' : 'ol'
      if (!list || list.tag !== tag) {
        close()
        list = { tag, items: [] }
      }
      list.items.push(`<li style="margin:0 0 4px">${inline(text, restore)}</li>`)
      continue
    }
    close()
    if (b.kind === 'paragraph' && b.text === ARTICLES) {
      if (articles && articles.length) out.push(articlesTable(articles))
    } else if (b.kind === 'heading')
      out.push(`<h2 style="margin:16px 0 6px;font-size:15px">${inline(text, restore)}</h2>`)
    else out.push(`<p style="margin:0 0 12px">${inline(text, restore)}</p>`)
  }
  close()
  return out.join('')
}

/** Titre de l'e-mail : l'objet sans le nom de la boutique en tête. */
export function title(subject: string, shop?: string | null): string {
  const s = unmark(subject)
  const prefix = `${shop || 'MON MOOD.'} · `
  return s.startsWith(prefix) ? s.slice(prefix.length) : s
}

/** E-mail complet (maquette ME-M-Email) : logo officiel, titre, texte, articles, bouton, pied de page. */
export function emailHtml(e: EmailContent): string {
  const logo = e.logo
    ? `<img src="${escape(e.logo)}" width="72" height="48" alt="" style="display:inline-block;vertical-align:middle;border:0">`
    : ''
  const button = e.link
    ? `<p style="margin:20px 0 0"><a href="${escape(e.link)}" style="background:${ORANGE};color:${INK};text-decoration:none;font-weight:700;padding:10px 18px;border-radius:999px;display:inline-block">${escape(e.button || 'Ouvrir dans la console')}</a></p>`
    : ''
  const lines = [
    e.footer?.trim() ? escape(unmark(e.footer.trim())).replace(/\n/g, '<br>') : '',
    e.notice?.trim() ? escape(e.notice.trim()) : '',
    e.unsubscribe && /^https:\/\/\S+$/.test(e.unsubscribe)
      ? `<a href="${escape(e.unsubscribe)}" style="color:${INK};text-decoration:underline">Ne plus recevoir ces e-mails</a>`
      : '',
  ].filter(Boolean)
  const footer = lines.length
    ? `<div style="padding:12px 18px;border-top:1px solid ${LINE};font-size:12px;line-height:1.5;color:${MUTED}">${lines.join('<br>')}</div>`
    : ''
  return `<!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"></head><body style="margin:0;background:#F3F4F6;font-family:Arial,Helvetica,sans-serif;color:${INK}">
<div style="max-width:560px;margin:0 auto;padding:16px"><div style="background:#FFFFFF;border-radius:14px;overflow:hidden">
<div style="padding:12px 18px;border-bottom:3px solid ${ORANGE}">${logo}<span style="display:inline-block;vertical-align:middle;margin-left:${logo ? 14 : 0}px;font-weight:700;font-size:15px;color:${MUTED}">MON MOOD.</span></div>
<div style="padding:18px;font-size:14px;line-height:1.55"><h1 style="margin:0 0 12px;font-size:17px;line-height:1.35">${escape(title(e.subject, e.shop))}</h1>${bodyHtml(e.body, e.articles)}${button}</div>${footer}</div></div></body></html>`
}

/** Version texte (clients de messagerie sans HTML). */
export function emailText(e: EmailContent): string {
  const lines: string[] = []
  for (const b of blocks(e.body)) {
    if (b.kind === 'paragraph' && b.text === ARTICLES) {
      for (const a of e.articles ?? [])
        lines.push(`- ${a.article}${a.variante ? ` (${a.variante})` : ''} × ${a.quantite} : ${a.prix}`)
    } else {
      const t = unmark(b.text)
        .replace(/\*\*(.+?)\*\*|\+\+(.+?)\+\+/g, '$1$2')
        .replace(/\[([^\]\n]+)\]\(([^)\s]+)\)/g, '$1 ($2)')
      lines.push(b.kind === 'bullet' ? `• ${t}` : b.kind === 'numbered' ? `${b.number}. ${t}` : t)
    }
  }
  if (e.link) lines.push(`${e.button || 'Ouvrir dans la console'} : ${e.link}`)
  const foot = [
    e.footer?.trim() ? unmark(e.footer.trim()) : '',
    e.notice?.trim() ?? '',
    e.unsubscribe ? `Ne plus recevoir ces e-mails : ${e.unsubscribe}` : '',
  ].filter(Boolean)
  if (foot.length) lines.push(`--\n${foot.join('\n')}`)
  return lines.join('\n\n')
}
