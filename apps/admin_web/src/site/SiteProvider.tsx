import { useMutation, useQueryClient } from '@tanstack/react-query'
import { type ReactNode, useCallback, useMemo, useRef, useState } from 'react'
import { useNavigate } from 'react-router'
import { useSession } from '../app/session-context'
import { addToCart, type Card, setFavorite } from './api'
import { cities, EMPTY_MENU, readLocal, SiteContext, type SiteState, useCart, useFavorites, useMenu, usePreferences, writeLocal } from './context'
import { Dialog } from './parts'

const CITY = 'bb.ville'

/** État commun du site : menu, ville de livraison, panier, favoris, messages. */
export function SiteProvider({ children }: { children: ReactNode }) {
  const { session, permissions } = useSession()
  const queryClient = useQueryClient()
  const navigate = useNavigate()
  const userId = session?.user.id
  const member = Boolean(session && !session.user.is_anonymous)
  const menu = useMenu().data ?? EMPTY_MENU
  const [chosen, setChosen] = useState(() => readLocal(CITY))
  const list = cities(menu)
  // Ville choisie sur cet appareil, sinon celle de « Mes préférences ».
  const preferred = usePreferences(userId, member).data?.city
  const city = [chosen, preferred].find((c) => c && list.includes(c)) ?? list[0] ?? 'Ouagadougou'
  const cart = useCart(userId).data
  const favoriteIds = useFavorites(userId, member).data
  const favorites = useMemo(() => new Set(favoriteIds ?? []), [favoriteIds])
  const [toast, setToast] = useState<{ text: string; link?: { to: string; label: string }; n: number } | null>(null)
  const [reason, setReason] = useState<string | null>(null)
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined)

  const notify = useCallback((text: string, link?: { to: string; label: string }) => {
    clearTimeout(timer.current)
    setToast((t) => ({ text, link, n: (t?.n ?? 0) + 1 }))
    timer.current = setTimeout(() => setToast(null), 5000)
  }, [])
  const needAccount = useCallback(
    (why: string) => {
      if (!member) setReason(why)
      return member
    },
    [member],
  )

  const favorite = useMutation({
    mutationFn: ({ id, on }: { id: string; on: boolean }) => setFavorite(id, on),
    onMutate: ({ id, on }) =>
      queryClient.setQueryData<string[]>(['site', 'favorites', userId], (l = []) => (on ? [id, ...l] : l.filter((x) => x !== id))),
    onError: (e) => {
      notify(e.message)
      void queryClient.invalidateQueries({ queryKey: ['site', 'favorites'] })
    },
  })
  const add = useMutation({
    mutationFn: (card: Card) => addToCart(card.id, card.variant_id!, 1, cart),
    onSuccess: async (_, card) => {
      await queryClient.invalidateQueries({ queryKey: ['site', 'cart'] })
      notify(`${card.name} est dans votre panier.`, { to: '/panier', label: 'Voir le panier' })
    },
    onError: (e) => notify(e.message),
  })

  const value: SiteState = {
    menu,
    city,
    setCity: (c) => {
      writeLocal(CITY, c)
      setChosen(c)
    },
    session,
    member,
    staff: permissions.size > 0,
    admin: permissions.has('users.manage'),
    favorites,
    toggleFavorite: (card) => {
      if (needAccount('Gardez vos articles préférés')) favorite.mutate({ id: card.id, on: !favorites.has(card.id) })
    },
    cart,
    cartCount: cart?.items.reduce((n, i) => n + i.lines.reduce((a, l) => a + l.quantity, 0), 0) ?? 0,
    quickAdd: (card) => {
      if (card.variant_id && card.in_stock) add.mutate(card)
      else void navigate(`/article/${card.slug}`)
    },
    adding: add.isPending ? add.variables.id : null,
    notify,
    needAccount,
  }

  return (
    <SiteContext.Provider value={value}>
      {children}
      <div className="s-toasts" role="status" aria-live="polite">
        {toast && (
          <div className="s-toast" key={toast.n}>
            <span>{toast.text}</span>
            {toast.link && (
              <button
                type="button"
                onClick={() => {
                  void navigate(toast.link!.to)
                  setToast(null)
                }}
              >
                {toast.link.label}
              </button>
            )}
          </div>
        )}
      </div>
      {reason && (
        <Dialog title={reason} onClose={() => setReason(null)}>
          <p>Un compte se crée en une étape. Vos commandes passées sans compte y sont gardées.</p>
          <div className="s-actions">
            {(
              [
                ['Créer un compte', '&creer=1', 's-btn'],
                ['Se connecter', '', 's-btn s-btn--line'],
              ] as const
            ).map(([label, extra, cls]) => (
              <button
                key={label}
                type="button"
                className={cls}
                onClick={() => {
                  setReason(null)
                  void navigate(`/connexion?suite=${encodeURIComponent(location.pathname.slice(import.meta.env.BASE_URL.length - 1) + location.search)}${extra}`)
                }}
              >
                {label}
              </button>
            ))}
          </div>
        </Dialog>
      )}
    </SiteContext.Provider>
  )
}
