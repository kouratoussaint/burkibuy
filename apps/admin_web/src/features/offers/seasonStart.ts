/** Début d'une promotion de saison : celui de la vente, ou tout de suite si elle a commencé. */
export const seasonStart = (starts: string) => (new Date(starts) > new Date() ? starts.slice(0, 16) : '')
