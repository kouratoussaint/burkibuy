import { useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { fold } from '../../lib/fold'
import { supabase } from '../../lib/supabase'
import { siteError } from '../../site/api'
import { useSite, whatsappUrl } from '../../site/context'
import { Failed, Loading } from '../../site/parts'
import { SiteIcon } from '../../site/SiteIcon'
import { usePageTitle } from '../../site/usePageTitle'
import { RichText } from '../../ui/RichText'
import { KEY } from '../api'
import { useShop } from '../BoutiqueLayout'
import { Box, Head } from '../parts'

type Help = { kind?: 'guide' | 'faq'; q: string; a: string }
async function getHelp(): Promise<Help[]> {
  const { data, error } = await supabase.from('app_settings').select('value').eq('key', 'help.sellers').maybeSingle()
  if (error) throw siteError(error)
  return Array.isArray(data?.value) ? (data.value as Help[]) : []
}

/** Aide aux vendeurs, écrite par BurkiBuy dans ses paramètres (maquette L4-16). */
export function SellerHelpPage() {
  usePageTitle('Aide aux vendeurs')
  const shop = useShop()
  const { menu } = useSite()
  const [text, setText] = useState('')
  const q = useQuery({ queryKey: [KEY, 'help'], queryFn: getHelp, staleTime: 300_000 })
  const words = fold(text).split(/\s+/).filter(Boolean)
  const found = (q.data ?? []).filter((h) => words.every((w) => fold(`${h.q} ${h.a}`).includes(w)))
  const group = (title: string, list: Help[]) =>
    list.length > 0 && (
      <Box title={title}>
        <div className="b-help">
          {list.map((h) => (
            <details key={h.q} open={words.length > 0 || undefined}>
              <summary>
                {h.q}
                <SiteIcon name="down" size={18} />
              </summary>
              <RichText source={h.a} />
            </details>
          ))}
        </div>
      </Box>
    )
  return (
    <>
      <Head title="Aide aux vendeurs">
        <a className="s-btn" href={whatsappUrl(menu, `Bonjour BurkiBuy, je suis le vendeur de la boutique « ${shop.name} ». J’ai une question : `)} target="_blank" rel="noreferrer">
          <SiteIcon name="chat" size={19} />
          Écrire à BurkiBuy
        </a>
      </Head>
      <label className="b-search">
        <SiteIcon name="search" size={19} />
        <input type="search" placeholder="Votre question" aria-label="Votre question" value={text} onChange={(e) => setText(e.target.value)} />
      </label>
      {q.isError ? (
        <Failed error={q.error} retry={() => void q.refetch()} />
      ) : !q.data ? (
        <Loading cards={2} />
      ) : (
        <>
          {group('Bien démarrer', found.filter((h) => h.kind === 'guide'))}
          {group('Questions fréquentes', found.filter((h) => h.kind !== 'guide'))}
          {found.length === 0 && <p className="s-muted">Pas de réponse à cette question. Écrivez à BurkiBuy.</p>}
        </>
      )}
    </>
  )
}
