import { useEffect } from 'react'

/** Titre de l'onglet : « Panier · BurkiBuy ». */
export function usePageTitle(title: string | undefined) {
  useEffect(() => {
    document.title = title ? `${title} · BurkiBuy` : 'BurkiBuy, achetez et vendez en toute sérénité'
    return () => {
      document.title = 'BurkiBuy'
    }
  }, [title])
}
