# Arbitrages de la nuit du 16/12/2026 (jalon 10, lots 10.1c à 10.9)

Consigne : « si y a une décision à prendre prends la meilleure ; si nécessaire avance avec des données de test que tu rendras modifiables en console ».

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D31 | Package Android | `com.fasosoft.monmood` (demande). Ancien APK à désinstaller | — (définitif après publication) |
| D32 | Configuration Firebase | Valeurs publiques de `google-services.json` dans `firebase_options.dart`, faute de pouvoir créer un secret GitHub d'ici. Clé à restreindre au package dans Google Cloud | — |
| D33 | Envoi des notifications push | Fonction serveur `push-sender` (FCM HTTP v1) réveillée par la base. Inactive tant que le compte de service Firebase (secret) n'est pas fourni | docs/operations/NOTIFICATIONS_PUSH.md |
| D34 | Délais de livraison | 24 h Bobo-Dioulasso, 48 h ailleurs (fournis), par ville | Console, réglage `delivery.lead_hours` |
| D35 | Politique de retour (proposée) | 7 jours, non porté avec étiquettes, exclusions d'hygiène et articles personnalisés (sauf défaut), frais à la charge de la boutique si défaut, remboursement sous 7 jours, réponse sous 48 h ouvrées | CGU (texte), FAQ (console) |
| D36 | Durées de conservation | Captures de paiement et photos de retour : 12 mois ; journal des opérations : 3 ans ; journal des erreurs : 90 jours | Textes juridiques |
| D37 | Codes mobile money | Orange Money `*144*2#` (menu transfert, source publique de novembre 2026) ; Moov Money `*555#` (non confirmé) | Console « Paiement mobile » |
| D38 | Identité FasoSoft | Forme juridique et capital non fournis : absents des CGU plutôt qu'inventés | — |
| D39 | Recherche | Sur le catalogue gardé dans le téléphone (hors connexion, rapide), avec tolérance aux fautes ; pas d'extension serveur | — |
| D40 | Guide des tailles | Guide général d'exemple (S à XXL, mesures courantes) : à vérifier par la boutique | Console « Guides des tailles » |
| D41 | FAQ | 5 questions reprenant les décisions ci-dessus | Console « Questions fréquentes » |
| D42 | Suivi des plantages | Journal dans Supabase (`report_app_error`) au lieu de Crashlytics : sans son plugin Gradle, vérifiable seulement sur un téléphone, Crashlytics fait planter l'application au démarrage | — |
| D43 | Démarrage | Firebase démarre en parallèle de l'accueil | — |
| D44 | Hors périmètre de cette nuit | Photos dans les avis ; glisser-déposer des livraisons sur le Web ; mesures sur l'Itel (téléphone absent) | Lots ultérieurs |

## Corrections du 16/12/2026 (matin, demandées et validées)

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D45 | Codes mobile money | Syntaxes fournies : Orange `*144*2*1*{numero}*{montant}#`, Moov `*555*2*1*{numero}*{montant}#`. Numéro (8 chiffres) et montant de la commande remplacés dans l'application ; le client appuie et le téléphone compose. Remplace D37 | Console « Paiement mobile » |
| D46 | Tarification | Masquée avec la personnalisation (`features.personalization`) : sans personnalisation, les prix se règlent sur l'article. Code gardé | Réglage `features.personalization` |
| D47 | Variantes | Bouton « Créer les tailles S à XXXXL » (Android et Web), couleur commune facultative, tailles déjà présentes ignorées, SKU automatique | — |
| D48 | Rôles | Administrateur, Gérant(e), Vendeur(se) (nouveau : commandes, stock, clients, encaissement), Caissier(ère), Livreur. Designer et Production désactivés (gardés pour l'historique, plus attribuables) ; leurs titulaires passent Vendeur(se) | Console « Équipe et rôles » |
| D49 | Console v3 | Maquettes ADM3 validées et intégrées sur Android : fiche commande, commandes, articles et catégories en tuiles, paiements, clients, menu Plus en tuiles. La console Web garde sa présentation | — |
| D50 | Logos Orange Money et Moov Money | Fichiers officiels fournis le 16/12/2026 (4 Orange, 3 Moov), gardés tels quels dans `docs/brand/logos-paiement`. Application et console : copies réduites à 256 px, sans retouche. Icône seule pour les pastilles et listes (flèches Orange sur noir, carré Moov orange) ; logo avec le nom pour les cartes de paiement et les réglages (carré noir Orange Money, carré bleu Moov Money Burkina Faso) | Remplacer les fichiers de `assets/payments` et `public/payments` |

