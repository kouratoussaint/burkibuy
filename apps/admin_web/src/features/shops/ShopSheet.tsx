import { useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { LoadError } from '../../ui/LoadError'
import { Icon, type IconName } from '../../ui/Icon'
import { Chip, Pill } from '../../ui/ui'
import { StatementList } from './statements'
import { historyLine } from './shopHistory'
import { fetchShopSheet, SHEET_PERIODS, type Shop, type SheetPeriod } from './shopsApi'

import type { Tone } from './shopHistory'
const money = (n: number) => `${new Intl.NumberFormat('fr-FR').format(n).replace(/\s/g, '\u202f')}\u202fF`
const day = (iso: string) => new Date(iso).toLocaleDateString('fr-FR', { timeZone: 'Africa/Ouagadougou' })
const plural = (n: number, one: string, many: string) => `${n} ${n > 1 ? many : one}`

function ToneIcon({ icon, tone, size = 30 }: { icon: IconName; tone: Tone; size?: number }) {
  return (
    <span className={`pm-ib pm-ib--${tone}`} style={{ width: size, height: size }}>
      <Icon name={icon} size={Math.round(size * 0.55)} />
    </span>
  )
}

function Section({ icon, tone, title, right, children }: { icon: IconName; tone: Tone; title: string; right?: React.ReactNode; children: React.ReactNode }) {
  return (
    <section className="ss-sec">
      <h3>
        <ToneIcon icon={icon} tone={tone} />
        <span className="v3-grow">{title}</span>
        {right}
      </h3>
      {children}
    </section>
  )
}

function Kpi({ icon, tone, label, value, sub }: { icon: IconName; tone: Tone; label: string; value: string; sub: string }) {
  return (
    <div className="ss-kpi">
      <span className="ss-kpi__label">
        <ToneIcon icon={icon} tone={tone} size={28} />
        {label}
      </span>
      <b>{value}</b>
      <small>{sub}</small>
    </div>
  )
}

/** Propriétaire : son nom, ou l'adresse et le téléphone du compte quand le nom manque (lot C3). */
function OwnerLine({ owner }: { owner: ShopSheetOwner }) {
  if (owner.incomplete) {
    return (
      <div className="ss-owner ss-owner--incomplete">
        <ToneIcon icon="user" tone="wait" size={36} />
        <span className="v3-grow">
          <b>Propriétaire : nom pas encore donné</b>
          <small>{[owner.email, owner.phone].filter(Boolean).join(' · ') || 'Aucun contact'}</small>
        </span>
        <Pill tone="warn" icon="warn">
          Profil incomplet
        </Pill>
      </div>
    )
  }
  return (
    <div className="ss-owner">
      <span className="v3-row">
        <Icon name="user" size={18} />
        <span>
          <b>Propriétaire :</b> {owner.name}
        </span>
      </span>
      {owner.phone && (
        <span className="v3-row">
          <Icon name="phone" size={18} />
          {owner.phone}
        </span>
      )}
    </div>
  )
}
type ShopSheetOwner = NonNullable<Awaited<ReturnType<typeof fetchShopSheet>>['owner']>

/** Fiche d'une boutique (lot C3, maquette C3-1-W-FicheBoutique) : chiffres, ruptures, relevés, historique. */
export function ShopSheet({ shop }: { shop: Shop }) {
  const [period, setPeriod] = useState<SheetPeriod>('30d')
  const [allHistory, setAllHistory] = useState(false)
  const q = useQuery({ queryKey: ['shops', 'sheet', shop.id, period], queryFn: () => fetchShopSheet(shop.id, period), 
    // Autre période de la même boutique : la fiche reste affichée pendant le chargement (jamais celle d'une autre boutique).
    placeholderData: (prev, prevQuery) => (prevQuery?.queryKey[2] === shop.id ? prev : undefined),
  })
  if (q.isError) return <LoadError what="la fiche de la boutique" error={q.error} retry={() => void q.refetch()} />
  const s = q.data
  if (!s) return <p className="mm-muted">Chargement de la fiche…</p>
  const f = s.figures
  const history = allHistory ? s.history : s.history.slice(0, 5)
  return (
    <div className="ss-sheet">
      {s.owner && <OwnerLine owner={s.owner} />}
      <Section icon="chart" tone="info" title="Chiffres">
        <div className="v3-toolbar" role="group" aria-label="Période">
          {(Object.keys(SHEET_PERIODS) as SheetPeriod[]).map((p) => (
            <Chip key={p} active={period === p} onClick={() => setPeriod(p)}>
              {SHEET_PERIODS[p]}
            </Chip>
          ))}
        </div>
        <div className="ss-kpis">
          <Kpi icon="bag" tone="ok" label="Ventes" value={money(f.sales_fcfa)} sub={plural(f.orders, 'commande livrée', 'commandes livrées')} />
          <Kpi
            icon="wallet"
            tone="ok"
            label="Commission"
            value={money(f.commission_fcfa)}
            sub={shop.own_rate == null ? 'Taux général' : `Taux propre ${String(shop.own_rate).replace('.', ',')} %`}
          />
          <Kpi icon="star" tone="wait" label="Note" value={f.rating == null ? '—' : `${String(f.rating).replace('.', ',')} / 5`} sub={plural(f.reviews, 'avis', 'avis')} />
          <Kpi icon="x" tone="bad" label="Annulées" value={String(f.cancelled)} sub={`Sur ${plural(f.orders_total, 'commande', 'commandes')}`} />
          <Kpi icon="ret" tone="mute" label="Retours" value={String(f.returns)} sub={f.returns ? 'Demandes sur la période' : 'Aucune demande'} />
        </div>
      </Section>
      <Section
        icon="stock"
        tone="bad"
        title="Ruptures de stock"
        right={s.stockouts.length > 0 && <Pill tone="bad">{String(s.stockouts.length)}</Pill>}
      >
        {s.stockouts.length === 0 ? (
          <p className="mm-muted">Aucun article en ligne à 0.</p>
        ) : (
          <ul className="ss-rows">
            {s.stockouts.map((p) => (
              <li key={p.id}>
                <ToneIcon icon="stock" tone="bad" />
                <b className="v3-grow">{p.name}</b>
                <Pill tone="bad">Stock 0</Pill>
              </li>
            ))}
          </ul>
        )}
        <small className="mm-muted">Articles en ligne qui ne peuvent plus être commandés. Le vendeur les voit dans « Stock bas » de Mes articles.</small>
      </Section>
      <Section icon="doc" tone="ok" title="Relevés mensuels">
        <StatementList
          months={s.statements}
          shopId={shop.id}
          renderButton={({ label, busy, onClick }) => (
            <button type="button" className="v3-btn v3-btn--sm" aria-label={label} disabled={busy} onClick={onClick}>
              <Icon name="download" size={14} />
              {busy ? 'Préparation…' : 'PDF'}
            </button>
          )}
          renderPending={() => (
            <Pill tone="warn" icon="hour">
              En cours
            </Pill>
          )}
        />
        <small className="mm-muted">Ventes, commission, retraits et sommes dues du mois. Le vendeur reçoit une notification le 1er du mois.</small>
      </Section>
      <Section icon="clock" tone="mute" title="Historique">
        <ul className="ss-rows">
          {history.map((h, i) => {
            const l = historyLine(h)
            return (
              <li key={`${h.at}-${i}`}>
                <ToneIcon icon={l.icon} tone={l.tone} />
                <span className="v3-grow">
                  <b>{l.title}</b>
                  {l.detail && <small>{l.detail}</small>}
                </span>
                <small>{day(h.at)}</small>
              </li>
            )
          })}
        </ul>
        {s.history.length > 5 && (
          <button type="button" className="v3-link sh-left" onClick={() => setAllHistory(!allHistory)}>
            {allHistory ? 'Moins d’historique' : 'Tout l’historique'}
          </button>
        )}
      </Section>
    </div>
  )
}
