import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSearchParams } from 'react-router'
import { useSession } from '../../app/session-context'
import { listProductOptions, listVariants } from '../catalog/api'
import { slugify } from '../catalog/helpers'
import {
  cm,
  deleteDraftZone,
  ELEMENT_LABELS,
  FACE_LABELS,
  listTechniques,
  listZones,
  saveZone,
  setZoneStatus,
  ZONE_STATUS_LABELS,
  type ElementKind,
  type Face,
  type Zone,
  type ZoneStatus,
} from './zonesApi'
import { Model3dSection } from './Model3dSection'
import { ZonePositionField } from './ZonePositionField'
import { TemplatesSection } from './TemplatesSection'

/**
 * Personnalisation (jalon 4). Onglet Zones (lot 4.2, maquette ADM-06 : zones par produit,
 * dimensions, statut ; zones.manage) et onglet Modèles (lot 4.6 ; templates.manage).
 */
export function PersonalizationPage() {
  const { permissions } = useSession()
  const [params, setParams] = useSearchParams()
  const productId = params.get('produit') ?? ''
  const canZones = permissions.has('zones.manage')
  const canTemplates = permissions.has('templates.manage')
  const products = useQuery({ queryKey: ['catalog', 'product-options'], queryFn: listProductOptions, enabled: canZones })
  const [chosen, setTab] = useState<'zones' | 'modeles'>('zones')
  const tab = !canZones ? 'modeles' : !canTemplates ? 'zones' : chosen

  if (!canZones && !canTemplates) {
    return (
      <section className="mm-stack">
        <header className="mm-page-header">
          <h1>Personnalisation</h1>
        </header>
        <div className="mm-tile">
          <p>Les zones demandent la permission « Gérer les zones » ; les modèles, « Créer et modifier les modèles prédéfinis ».</p>
        </div>
      </section>
    )
  }

  const activeProducts = (products.data ?? []).filter((p) => p.status !== 'archived')

  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Personnalisation – {tab === 'zones' ? 'Zones' : 'Modèles'}</h1>
      </header>
      {canZones && canTemplates && (
        <nav className="mm-tabs" role="tablist" aria-label="Sections de la personnalisation">
          <button type="button" role="tab" aria-selected={tab === 'zones'} className={tab === 'zones' ? 'mm-tab mm-tab--active' : 'mm-tab'} onClick={() => setTab('zones')}>
            Zones
          </button>
          <button type="button" role="tab" aria-selected={tab === 'modeles'} className={tab === 'modeles' ? 'mm-tab mm-tab--active' : 'mm-tab'} onClick={() => setTab('modeles')}>
            Modèles
          </button>
        </nav>
      )}

      {tab === 'modeles' ? (
        <TemplatesSection />
      ) : (
        <>
          <div className="mm-tile mm-toolbar">
            <label className="mm-field">
              <span>Produit</span>
              <select
                className="mm-input"
                value={productId}
                onChange={(e) => setParams(e.target.value ? { produit: e.target.value } : {})}
              >
                <option value="">Choisir un produit…</option>
                {activeProducts.map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.name}
                  </option>
                ))}
              </select>
            </label>
            <p className="mm-muted">Dimensions réelles mesurées par l'atelier, en millimètres.</p>
          </div>
          {productId ? (
            <>
              <Model3dSection productId={productId} />
              <ZonesTable productId={productId} />
            </>
          ) : (
            <p className="mm-muted">Choisissez un produit pour voir et définir ses zones imprimables.</p>
          )}
        </>
      )}
    </section>
  )
}

function ZonesTable({ productId }: { productId: string }) {
  const queryClient = useQueryClient()
  const zones = useQuery({ queryKey: ['zones', productId], queryFn: () => listZones(productId) })
  const techniques = useQuery({ queryKey: ['techniques'], queryFn: listTechniques, staleTime: 10 * 60_000 })
  const [editing, setEditing] = useState<Zone | 'new' | null>(null)
  const invalidate = () => queryClient.invalidateQueries({ queryKey: ['zones', productId] })
  const status = useMutation({ mutationFn: ({ id, s }: { id: string; s: ZoneStatus }) => setZoneStatus(id, s), onSuccess: invalidate })
  const remove = useMutation({
    mutationFn: async (zone: Zone) => {
      if (!(await deleteDraftZone(zone.id))) throw new Error('Seuls les brouillons se suppriment. Archivez cette zone.')
    },
    onSuccess: invalidate,
  })
  const techName = (code: string) => techniques.data?.find((t) => t.code === code)?.name ?? code
  const error = zones.error ?? status.error ?? remove.error

  return (
    <>
      <div className="mm-row">
        <span className="mm-spacer" />
        <button type="button" className="mm-button" onClick={() => setEditing('new')}>
          + Ajouter une zone
        </button>
      </div>
      {error && (
        <p role="alert" className="mm-banner mm-banner--error">
          {error.message}
        </p>
      )}
      <div className="mm-table-wrap">
        <table className="mm-table">
          <thead>
            <tr>
              <th>Zone</th>
              <th>Face</th>
              <th>Dimensions (L × H)</th>
              <th className="mm-num">Marge</th>
              <th>Techniques</th>
              <th>Éléments</th>
              <th>Statut</th>
              <th aria-label="Actions" />
            </tr>
          </thead>
          <tbody>
            {zones.data?.length === 0 && (
              <tr>
                <td colSpan={8}>Aucune zone pour ce produit.</td>
              </tr>
            )}
            {zones.data?.map((zone) => (
              <tr key={zone.id}>
                <td>
                  <strong>{zone.name}</strong>
                  <span className="mm-muted mm-block">
                    {zone.code} · v{zone.version}
                    {zone.variant_id ? ' · variante précise' : ''}
                  </span>
                </td>
                <td>{FACE_LABELS[zone.face]}</td>
                <td>
                  {zone.width_mm} × {zone.height_mm} mm
                  <span className="mm-muted mm-block">
                    L : {cm(zone.width_mm)} · H : {cm(zone.height_mm)}
                  </span>
                </td>
                <td className="mm-num">{zone.safe_margin_mm} mm</td>
                <td>
                  {zone.zone_techniques.length === 0 ? (
                    <span className="mm-error-text">Aucune</span>
                  ) : (
                    zone.zone_techniques.map((t) => (
                      <span key={t.technique_code} className="mm-badge">
                        {techName(t.technique_code)}
                      </span>
                    ))
                  )}
                </td>
                <td>{zone.allowed_element_types.map((t) => ELEMENT_LABELS[t]).join(', ')}</td>
                <td>
                  <span className={`mm-badge mm-badge--zone-${zone.status}`}>{ZONE_STATUS_LABELS[zone.status]}</span>
                </td>
                <td className="mm-actions">
                  <button type="button" className="mm-button mm-button--secondary" onClick={() => setEditing(zone)}>
                    Modifier
                  </button>
                  {zone.status === 'draft' && (
                    <>
                      <button
                        type="button"
                        className="mm-button mm-button--ghost"
                        disabled={zone.zone_techniques.length === 0}
                        title={zone.zone_techniques.length === 0 ? 'Choisissez au moins une technique' : undefined}
                        onClick={() => status.mutate({ id: zone.id, s: 'active' })}
                      >
                        Activer
                      </button>
                      <button
                        type="button"
                        className="mm-button mm-button--ghost"
                        onClick={() => {
                          if (window.confirm(`Supprimer la zone « ${zone.name} » ?`)) remove.mutate(zone)
                        }}
                      >
                        Supprimer
                      </button>
                    </>
                  )}
                  {zone.status === 'active' && (
                    <button
                      type="button"
                      className="mm-button mm-button--ghost"
                      onClick={() => {
                        if (window.confirm(`Archiver « ${zone.name} » ? Elle ne sera plus proposée aux clients.`))
                          status.mutate({ id: zone.id, s: 'archived' })
                      }}
                    >
                      Archiver
                    </button>
                  )}
                  {zone.status === 'archived' && (
                    <button type="button" className="mm-button mm-button--ghost" onClick={() => status.mutate({ id: zone.id, s: 'draft' })}>
                      Restaurer
                    </button>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {editing && (
        <ZoneDialog
          productId={productId}
          zone={editing === 'new' ? null : editing}
          nextPosition={(zones.data?.length ?? 0) + 1}
          techniques={techniques.data ?? []}
          onClose={() => setEditing(null)}
        />
      )}
    </>
  )
}

function ZoneDialog(props: {
  productId: string
  zone: Zone | null
  nextPosition: number
  techniques: { code: string; name: string; active: boolean }[]
  onClose: () => void
}) {
  const { zone, onClose } = props
  const queryClient = useQueryClient()
  const variants = useQuery({ queryKey: ['catalog', 'variants', props.productId], queryFn: () => listVariants(props.productId) })
  const [name, setName] = useState(zone?.name ?? '')
  const [code, setCode] = useState(zone?.code ?? '')
  const [codeTouched, setCodeTouched] = useState(Boolean(zone))
  const [face, setFace] = useState<Face>(zone?.face ?? 'front')
  const [variantId, setVariantId] = useState(zone?.variant_id ?? '')
  const [width, setWidth] = useState(zone ? String(zone.width_mm) : '')
  const [height, setHeight] = useState(zone ? String(zone.height_mm) : '')
  const [margin, setMargin] = useState(zone ? String(zone.safe_margin_mm) : '0')
  const [elements, setElements] = useState<Set<ElementKind>>(new Set(zone?.allowed_element_types ?? ['text', 'image', 'shape']))
  const [techs, setTechs] = useState<Set<string>>(new Set(zone?.zone_techniques.map((t) => t.technique_code) ?? []))
  const [notes, setNotes] = useState(zone?.notes ?? '')
  const [previewBox, setPreviewBox] = useState(zone?.preview_box ?? null)
  const w = Number(width), h = Number(height), m = Number(margin)
  const dimsOk = w > 0 && h > 0 && w <= 5000 && h <= 5000 && m >= 0 && m * 2 < Math.min(w, h)
  const dimsChanged = zone !== null && (w !== zone.width_mm || h !== zone.height_mm || m !== zone.safe_margin_mm)

  const save = useMutation({
    mutationFn: () =>
      saveZone(
        {
          id: zone?.id,
          product_id: props.productId,
          variant_id: variantId || null,
          code,
          name: name.trim(),
          face,
          width_mm: w,
          height_mm: h,
          safe_margin_mm: m,
          allowed_element_types: [...elements],
          notes: notes.trim() || null,
          position: zone?.position ?? props.nextPosition,
          status: zone?.status ?? 'draft',
          preview_box: previewBox,
        },
        [...techs],
      ),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['zones', props.productId] })
      onClose()
    },
  })

  const toggle = <T,>(set: Set<T>, value: T, on: boolean) => {
    const next = new Set(set)
    if (on) next.add(value)
    else next.delete(value)
    return next
  }

  return (
    <div className="mm-dialog-backdrop" role="presentation" onClick={onClose}>
      <form
        className="mm-dialog mm-dialog--wide mm-stack"
        role="dialog"
        aria-modal="true"
        aria-labelledby="zone-title"
        onClick={(e) => e.stopPropagation()}
        onSubmit={(e) => {
          e.preventDefault()
          if (dimsOk && elements.size > 0) save.mutate()
        }}
      >
        <h2 id="zone-title">{zone ? `Modifier la zone (v${zone.version})` : 'Nouvelle zone'}</h2>
        <div className="mm-grid-2">
          <label className="mm-field">
            <span>Nom</span>
            <input
              required
              maxLength={60}
              placeholder="Ex. Poitrine (centrale)"
              value={name}
              onChange={(e) => {
                setName(e.target.value)
                if (!codeTouched) setCode(slugify(e.target.value).slice(0, 40))
              }}
            />
          </label>
          <label className="mm-field">
            <span>Code</span>
            <input
              required
              pattern="[a-z0-9]+(-[a-z0-9]+)*"
              maxLength={40}
              value={code}
              onChange={(e) => {
                setCodeTouched(true)
                setCode(slugify(e.target.value).slice(0, 40))
              }}
            />
          </label>
          <label className="mm-field">
            <span>Face du support</span>
            <select className="mm-input" value={face} onChange={(e) => setFace(e.target.value as Face)}>
              {Object.entries(FACE_LABELS).map(([k, label]) => (
                <option key={k} value={k}>
                  {label}
                </option>
              ))}
            </select>
          </label>
          <label className="mm-field">
            <span>Variante</span>
            <select className="mm-input" value={variantId} onChange={(e) => setVariantId(e.target.value)}>
              <option value="">Toutes les variantes</option>
              {variants.data?.map((v) => (
                <option key={v.id} value={v.id}>
                  {[v.size, v.color_name].filter(Boolean).join(' · ') || v.sku}
                </option>
              ))}
            </select>
          </label>
        </div>
        <fieldset className="mm-grid-3">
          <legend>Dimensions imprimables (mm)</legend>
          <label className="mm-field">
            <span>Largeur</span>
            <input type="number" required min={0.01} max={5000} step={0.01} value={width} onChange={(e) => setWidth(e.target.value)} />
            {w > 0 && <small className="mm-muted">{cm(w)}</small>}
          </label>
          <label className="mm-field">
            <span>Hauteur</span>
            <input type="number" required min={0.01} max={5000} step={0.01} value={height} onChange={(e) => setHeight(e.target.value)} />
            {h > 0 && <small className="mm-muted">{cm(h)}</small>}
          </label>
          <label className="mm-field">
            <span>Marge de sécurité</span>
            <input type="number" required min={0} step={0.5} value={margin} onChange={(e) => setMargin(e.target.value)} />
          </label>
        </fieldset>
        {!dimsOk && width && height && (
          <p className="mm-error-text" role="status">
            Dimensions invalides : la marge doit laisser une surface imprimable (2 × marge &lt; plus petit côté).
          </p>
        )}
        {dimsChanged && (
          <p className="mm-banner" role="status">
            Les dimensions changent : la zone passera en v{(zone?.version ?? 0) + 1}. Les créations existantes gardent leurs
            dimensions d'origine.
          </p>
        )}
        <fieldset>
          <legend>Position sur l'article</legend>
          <ZonePositionField productId={props.productId} face={face} widthMm={w} heightMm={h} value={previewBox} onChange={setPreviewBox} />
        </fieldset>
        <fieldset>
          <legend>Techniques possibles sur cette zone</legend>
          <div className="mm-row mm-wrap">
            {props.techniques
              .filter((t) => t.active)
              .map((t) => (
                <label key={t.code} className="mm-checkbox">
                  <input type="checkbox" checked={techs.has(t.code)} onChange={(e) => setTechs(toggle(techs, t.code, e.target.checked))} />
                  {t.name}
                </label>
              ))}
          </div>
        </fieldset>
        <fieldset>
          <legend>Éléments autorisés</legend>
          <div className="mm-row mm-wrap">
            {(Object.keys(ELEMENT_LABELS) as ElementKind[]).map((k) => (
              <label key={k} className="mm-checkbox">
                <input type="checkbox" checked={elements.has(k)} onChange={(e) => setElements(toggle(elements, k, e.target.checked))} />
                {ELEMENT_LABELS[k]}
              </label>
            ))}
          </div>
        </fieldset>
        <label className="mm-field">
          <span>Notes pour l'atelier (facultatif)</span>
          <textarea rows={2} maxLength={500} value={notes} onChange={(e) => setNotes(e.target.value)} />
        </label>
        {save.error && (
          <p role="alert" className="mm-banner mm-banner--error">
            {save.error.message}
          </p>
        )}
        <div className="mm-dialog__actions">
          <span className="mm-spacer" />
          <button type="button" className="mm-button mm-button--ghost" onClick={onClose}>
            Annuler
          </button>
          <button type="submit" className="mm-button" disabled={!dimsOk || elements.size === 0 || save.isPending}>
            {save.isPending ? 'Enregistrement…' : 'Enregistrer'}
          </button>
        </div>
      </form>
    </div>
  )
}
