/**
 * Messages d'erreur présentés à l'utilisateur. Les RPC lèvent des messages métier
 * en français (codes 22023 et P0002) ; les contraintes de la base sont traduites ;
 * les autres erreurs restent génériques (aucun détail technique affiché).
 */
export function toFrench(error: { code?: string; message: string }): string {
  switch (error.code) {
    case '42501':
      return "Vous n'avez pas la permission d'effectuer cette action."
    case '22023':
    case 'P0002':
    case '40001':
      return error.message
    case '23505':
      return 'Cette valeur existe déjà (adresse web, SKU ou combinaison taille et couleur).'
    case '23514':
      return "Une valeur saisie n'est pas au bon format."
    case '23503':
      return 'Cet élément est lié à un autre et ne peut pas être modifié ainsi.'
    default:
      return 'Une erreur est survenue. Vérifiez votre connexion et réessayez.'
  }
}
