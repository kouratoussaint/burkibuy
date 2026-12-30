/** Adresse de retour du lien « Mot de passe oublié » : cette page, en mode « nouveau mot de passe ». */
export function recoveryRedirect(): string {
  return `${window.location.origin}${import.meta.env.BASE_URL}connexion?nouveau-mot-de-passe=1`
}
