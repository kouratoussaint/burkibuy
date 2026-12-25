import { useQuery } from '@tanstack/react-query'
import { Fragment, type ReactNode } from 'react'
import { Link } from 'react-router'
import logoUrl from '../../assets/brand/logo.png'
import { useShopContact } from '../../lib/shopContact'
import { getPublishedLegal } from './legalApi'
import { LEGAL_DOCS, LEGAL_PATHS } from './legalDocs'
import { legalDate, type LegalBlock } from './legalMarkdown'

function rich(text: string): ReactNode {
  return text
    .split('**')
    .map((part, i) => (i % 2 ? <strong key={i}>{part}</strong> : <Fragment key={i}>{part}</Fragment>))
}

/** Pages publiques (sans connexion) : CGU, confidentialité, suppression de compte (lot 9.3, exigé par Google Play).
 * Texte publié lu en base (P2-D) ; la copie intégrée s'affiche en attendant ou si la base ne répond pas. */
export function LegalPage({ id }: { id: keyof typeof LEGAL_PATHS }) {
  const q = useQuery({ queryKey: ['legal_public', id], queryFn: () => getPublishedLegal(id), staleTime: 300_000 })
  const doc = q.data ?? LEGAL_DOCS[id]!
  const contact = useShopContact()
  return (
    <div className="mm-legal">
      <header className="mm-legal__header">
        <img src={logoUrl} alt="BurkiBuy" height={48} />
        <nav aria-label="Informations légales">
          <Link to={LEGAL_PATHS.cgu}>Conditions</Link>
          <Link to={LEGAL_PATHS.confidentialite}>Confidentialité</Link>
          <Link to={LEGAL_PATHS['suppression-compte']}>Suppression de compte</Link>
          <Link to={LEGAL_PATHS.vendeurs}>Vendeurs</Link>
        </nav>
      </header>
      <main className="mm-tile mm-legal__body">
        <h1>{doc.title}</h1>
        <p className="mm-muted">Version du {legalDate(doc.version)}</p>
        <LegalBlocks blocks={doc.blocks} />
      </main>
      <footer className="mm-legal__footer mm-muted">
        {[contact.name, contact.place, contact.phone, contact.email].filter(Boolean).join(' · ')}
        <br />
        Développé par FasoSoft
      </footer>
    </div>
  )
}

/** Rendu d'un texte juridique (pages publiques, aperçu et historique de la console). */
export function LegalBlocks({ blocks }: { blocks: LegalBlock[] }) {
  return (
    <>
      {blocks.map((b, i) => {
        switch (b.type) {
          case 'h2':
            return <h2 key={i}>{b.text}</h2>
          case 'p':
            return <p key={i}>{rich(b.text)}</p>
          case 'ul':
          case 'ol': {
            const List = b.type === 'ul' ? 'ul' : 'ol'
            return (
              <List key={i}>
                {b.items.map((it, j) => (
                  <li key={j}>
                    {rich(it.text)}
                    {it.children && (
                      <ul>
                        {it.children.map((c, k) => (
                          <li key={k}>{rich(c)}</li>
                        ))}
                      </ul>
                    )}
                  </li>
                ))}
              </List>
            )
          }
          case 'table':
            return (
              <table key={i} className="mm-table">
                <thead>
                  <tr>
                    {b.header.map((h, k) => (
                      <th key={k}>{h}</th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {b.rows.map((r, j) => (
                    <tr key={j}>
                      {r.map((c, k) => (
                        <td key={k}>{rich(c)}</td>
                      ))}
                    </tr>
                  ))}
                </tbody>
              </table>
            )
        }
      })}
    </>
  )
}
