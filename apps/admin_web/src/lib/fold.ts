/** Texte sans accents ni majuscules, pour chercher. */
export const fold = (t: string) => t.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase()
