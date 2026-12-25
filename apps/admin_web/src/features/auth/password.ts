/** Règle du mot de passe (D8), contrôlée aussi par le serveur pour la longueur. */
export const strongPassword = (p: string) => p.length >= 8 && /[a-z]/.test(p) && /[A-Z]/.test(p) && /\d/.test(p)
