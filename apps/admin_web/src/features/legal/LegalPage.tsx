import { Fragment, type ReactNode } from 'react'
import { Link } from 'react-router'
import logoUrl from '../../assets/brand/logo.png'
import { LEGAL_DOCS, LEGAL_PATHS } from './legalDocs'

function rich(text: string): ReactNode {
  return text
    .split('**')
    .map((part, i) => (i % 2 ? <strong key={i}>{part}</strong> : <Fragment key={i}>{part}</Fragment>))
}

const date = (v: string) => v.split('-').reverse().join('/')

/** Pages publiques (sans connexion) : CGU, confidentialité, suppression de compte (lot 9.3, exigé par Google Play). */
export function LegalPage({ id }: { id: keyof typeof LEGAL_PATHS }) {
  const doc = LEGAL_DOCS[id]!
  return (
    <div className="mm-legal">
      <header className="mm-legal__header">
        <img src={logoUrl} alt="MON MOOD." height={48} />
        <nav aria-label="Informations légales">
          <Link to={LEGAL_PATHS.cgu}>Conditions</Link>
          <Link to={LEGAL_PATHS.confidentialite}>Confidentialité</Link>
          <Link to={LEGAL_PATHS['suppression-compte']}>Suppression de compte</Link>
        </nav>
      </header>
      <main className="mm-tile mm-legal__body">
        <h1>{doc.title}</h1>
        <p className="mm-muted">Version du {date(doc.version)}</p>
        {doc.blocks.map((b, i) => {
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
                      {b.header.map((h) => (
                        <th key={h}>{h}</th>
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
      </main>
      <footer className="mm-legal__footer mm-muted">FasoSoft · contact@fasosoft.com · WhatsApp +226 67 40 20 44</footer>
    </div>
  )
}
