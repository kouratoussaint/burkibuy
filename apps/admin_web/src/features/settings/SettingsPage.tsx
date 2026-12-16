import { Link } from 'react-router'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useSession } from '../../app/session-context'
import { type CancelRule, exampleNumber, getSettings, saveSettings, type ShopSettings } from './settingsApi'

const CANCEL_LABELS: Record<CancelRule, string> = {
  none: 'Jamais (le client contacte la boutique)',
  received: 'Tant que la commande est « Reçue »',
  approved: 'Jusqu’à « Confirmée » (avant la préparation)',
}

/** Paramètres de la boutique (lot 8.1). */
export function SettingsPage() {
  const { permissions } = useSession()
  const queryClient = useQueryClient()
  const allowed = permissions.has('settings.manage')
  const query = useQuery({
    queryKey: ['settings'],
    queryFn: getSettings,
    enabled: allowed,
  })
  // Brouillon modifié ; sinon les valeurs enregistrées.
  const [draft, setDraft] = useState<ShopSettings | null>(null)
  const form = draft ?? query.data ?? null
  const [saved, setSaved] = useState(false)
  const save = useMutation({
    mutationFn: () => saveSettings(form!),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['settings'] })
      setDraft(null)
      setSaved(true)
    },
  })

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Modifier les paramètres de la plateforme ».
      </p>
    )
  }
  if (query.isError) {
    return (
      <p className="mm-banner mm-banner--error" role="alert">
        {query.error.message}
      </p>
    )
  }
  if (!form) return <p>Chargement…</p>
  const set = (patch: Partial<ShopSettings>) => {
    setSaved(false)
    setDraft({ ...form, ...patch })
  }
  const used = new Set(form.cityFees.map((f) => f.city))

  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Paramètres</h1>
        {/* Données de test : rangées dans Paramètres (console Web v3). */}
        <Link to="/donnees-test" className="mm-button mm-button--secondary v3-btn-link">
          Données de test
        </Link>
      </header>
      {saved && (
        <p className="mm-banner mm-banner--success" role="status">
          Paramètres enregistrés.
        </p>
      )}
      {save.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {save.error.message}
        </p>
      )}

      <div className="mm-tile mm-stack">
        <h2>Remise des commandes</h2>
        <label className="mm-checkbox">
          <input
            type="checkbox"
            checked={form.deliveryEnabled}
            onChange={(e) => set({ deliveryEnabled: e.target.checked })}
          />
          <span>Livraison proposée</span>
        </label>
        <label className="mm-checkbox">
          <input
            type="checkbox"
            checked={form.pickupEnabled}
            onChange={(e) => set({ pickupEnabled: e.target.checked })}
          />
          <span>Retrait à la boutique proposé</span>
        </label>
        <label className="mm-field">
          <span>Lieu de retrait (montré au client)</span>
          <input
            className="mm-input"
            value={form.pickupPlace}
            maxLength={200}
            placeholder="Ex. Boutique MON MOOD., Gounghin, près du marché"
            onChange={(e) => set({ pickupPlace: e.target.value })}
          />
        </label>
      </div>

      <div className="mm-tile mm-stack">
        <h2>Frais de livraison</h2>
        <p className="mm-muted">
          Une ville listée prend ses frais ; les autres villes prennent les frais par défaut. Sans frais par défaut, la
          livraison n’est proposée que dans les villes listées.
        </p>
        <label className="mm-field">
          <span>Frais par défaut (FCFA, vide = pas de livraison hors des villes listées)</span>
          <input
            className="mm-input"
            inputMode="numeric"
            value={form.defaultFee}
            onChange={(e) => set({ defaultFee: e.target.value })}
          />
        </label>
        {form.cityFees.map((f, i) => (
          <div key={i} className="mm-row">
            <label className="mm-field">
              <span>Ville</span>
              <select
                className="mm-input"
                value={f.city}
                onChange={(e) =>
                  set({
                    cityFees: form.cityFees.map((x, j) => (j === i ? { ...x, city: e.target.value } : x)),
                  })
                }
              >
                <option value="">Choisir…</option>
                {form.cities
                  .filter((c) => c === f.city || !used.has(c))
                  .map((c) => (
                    <option key={c} value={c}>
                      {c}
                    </option>
                  ))}
              </select>
            </label>
            <label className="mm-field">
              <span>Frais (FCFA)</span>
              <input
                className="mm-input"
                inputMode="numeric"
                value={f.fee}
                onChange={(e) =>
                  set({
                    cityFees: form.cityFees.map((x, j) => (j === i ? { ...x, fee: e.target.value } : x)),
                  })
                }
              />
            </label>
            <button
              type="button"
              className="mm-button mm-button--ghost"
              aria-label={`Retirer ${f.city || 'cette ville'}`}
              onClick={() => set({ cityFees: form.cityFees.filter((_, j) => j !== i) })}
            >
              Retirer
            </button>
          </div>
        ))}
        <div>
          <button
            type="button"
            className="mm-button mm-button--secondary"
            onClick={() => set({ cityFees: [...form.cityFees, { city: '', fee: '' }] })}
          >
            + Ajouter une ville
          </button>
        </div>
      </div>

      <div className="mm-tile mm-stack">
        <h2>Contact</h2>
        <label className="mm-field">
          <span>Numéro WhatsApp de la boutique (bouton « Contacter la boutique »)</span>
          <input
            className="mm-input"
            value={form.whatsapp}
            placeholder="+22670000000"
            onChange={(e) => set({ whatsapp: e.target.value })}
          />
        </label>
      </div>

      <div className="mm-tile mm-stack">
        <h2>Annulation par le client</h2>
        {(Object.keys(CANCEL_LABELS) as CancelRule[]).map((k) => (
          <label key={k} className="mm-checkbox">
            <input type="radio" name="cancel" checked={form.cancel === k} onChange={() => set({ cancel: k })} />
            <span>{CANCEL_LABELS[k]}</span>
          </label>
        ))}
      </div>

      <div className="mm-tile mm-stack">
        <h2>Numéro de commande</h2>
        <div className="mm-row">
          <label className="mm-field">
            <span>Préfixe</span>
            <input
              className="mm-input"
              value={form.prefix}
              maxLength={8}
              onChange={(e) => set({ prefix: e.target.value.toUpperCase() })}
            />
          </label>
          <label className="mm-field">
            <span>Chiffres</span>
            <input
              className="mm-input"
              type="number"
              min={4}
              max={10}
              value={form.digits}
              onChange={(e) => set({ digits: Number(e.target.value) })}
            />
          </label>
        </div>
        <p className="mm-muted">
          Exemple : {exampleNumber(form.prefix, form.digits)} (les numéros déjà attribués ne changent pas).
        </p>
      </div>

      <div>
        <button type="button" className="mm-button" disabled={save.isPending} onClick={() => save.mutate()}>
          {save.isPending ? 'Enregistrement…' : 'Enregistrer les paramètres'}
        </button>
      </div>
    </section>
  )
}
