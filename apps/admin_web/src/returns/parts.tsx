import { useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { dateTime } from '../site/format'
import { SiteIcon } from '../site/SiteIcon'
import { ImageViewer } from '../ui/ImageViewer'
import { type ReturnMessage, returnPhotoUrl, type Step } from './api'
import './returns.css'

const AUTHORS = { client: 'Client', shop: 'Vendeur', team: 'BurkiBuy' } as const

/** Ce que chacun a écrit, avec ses photos. */
export function Thread({ items, names }: { items: ReturnMessage[]; names?: Partial<Record<ReturnMessage['author'], string>> }) {
  return (
    <ul className="rt-thread" aria-label="Échanges">
      {items.map((m, i) => (
        <li key={i} className={`rt-msg rt-msg--${m.author}`}>
          <span className="rt-msg__who">
            <SiteIcon name={m.author === 'client' ? 'user' : m.author === 'shop' ? 'shop' : 'shield'} size={18} />
            <b>{names?.[m.author] ?? AUTHORS[m.author]}</b>
            <small>{dateTime(m.at)}</small>
          </span>
          {m.body && <span className="rt-msg__body">«&nbsp;{m.body}&nbsp;»</span>}
          {m.photo && <ReturnPhoto path={m.photo} />}
        </li>
      ))}
    </ul>
  )
}
function ReturnPhoto({ path }: { path: string }) {
  const url = useQuery({ queryKey: ['return-photo', path], queryFn: () => returnPhotoUrl(path), staleTime: 3_000_000, retry: false })
  const [full, setFull] = useState(false)
  return (
    <>
      <button type="button" className="rt-photo" disabled={!url.data} aria-label="Agrandir la photo" onClick={() => setFull(true)}>
        {url.data ? <img src={url.data} alt="" /> : <SiteIcon name="img" size={24} />}
        {!url.data && <span>{url.isError ? 'Photo indisponible' : 'Photo'}</span>}
      </button>
      {full && url.data && <ImageViewer src={url.data} alt="Photo du retour" onClose={() => setFull(false)} />}
    </>
  )
}
export function StepList({ steps }: { steps: Step[] }) {
  return (
    <ol className="rt-steps">
      {steps.map((s) => (
        <li key={s.title} className={`is-${s.state}`} aria-current={s.state === 'now' ? 'step' : undefined}>
          <i>{s.state === 'done' && <SiteIcon name="check" size={14} stroke={2.8} />}</i>
          <span>
            <b>{s.title}</b>
            {s.text && <small>{s.text}</small>}
          </span>
        </li>
      ))}
    </ol>
  )
}
