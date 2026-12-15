# Jalon 9 — Pilote et lancement : plan

Date : 15/12/2026 · Reprend le jalon 9 du rapport de phase 1, adapté à la boutique (D20) : l'audit atelier, l'ADR-005
et les exports sur machine réelle suivent la personnalisation, en pause.

Sortie du jalon : pilote réussi (de vraies commandes traitées de bout en bout en production) et validation du
lancement par l'utilisateur.

## Lots

| Lot | Contenu | Dépend de |
| --- | --- | --- |
| 9.1 | Audit de sécurité automatisé : invariants de la base vérifiés à chaque pull request (RLS partout, fonctions SECURITY DEFINER à chemin figé, ce qu'un visiteur peut appeler ou lire, fonctions sans contrôle de permission, buckets publics, journal d'audit), vulnérabilités connues des dépendances Web en CI | — |
| 9.2 | Suppression de compte depuis l'application (exigence Google Play) | Décision prise : « Anonymiser » |
| 9.3 | CGU et politique de confidentialité : écrans dans l'application, page web publique (adresse demandée par Google Play), nouvelle acceptation à chaque version | Textes validés par un juriste (J1), formalités auprès de l'autorité de protection des données (J2) |
| 9.4 | Performance et usage hors ligne sur appareil modeste (Itel, Android 12) : démarrage, défilement de la boutique, poids des photos, réseau lent | Mesures sur l'Itel |
| 9.5 | Publication Google Play : paquet AAB signé, fiche (textes, captures, icône), test fermé | Compte Google Play Console (T6), identifiant définitif de l'application (provisoire `bf.monmood.app`) |
| 9.6 | Production : projet Supabase de production (plan payant), migrations, SMTP Brevo (SPF, DKIM), admin Web chez FasoSoft (sous-domaine), canaux de notification, sauvegardes, pas de données de test | T2 (plan payant), T7 (sous-domaine), fichier Firebase, clés des fournisseurs |
| 9.7 | Pilote et lancement : premières commandes réelles accompagnées, corrections, validation du lancement | 9.2 à 9.6 |

## Règles du lot 9.1

- Le test `29_audit_securite` échoue dès qu'une nouvelle exposition apparaît. Il faut alors la revoir, puis l'ajouter explicitement à la liste correspondante du test, avec la raison dans la pull request. Les expositions concernées :
  - une fonction appelable sans compte ;
  - une table lisible sans compte ;
  - un bucket public ;
  - une fonction SECURITY DEFINER sans contrôle de permission ni de propriétaire.
- Expositions admises à la clôture du lot :
  - **sans compte** : notes et avis des articles, meilleures ventes ; lecture du catalogue publié, des réglages publics et des fichiers publics ; buckets publics `catalog-public` et `models-3d` ;
  - **sans contrôle de permission, pour un compte** : les mêmes lectures publiques, plus le calcul des frais de livraison.
- Le visiteur n'a aucun droit de lecture sur les comptes, adresses, commandes, paiements, avis et notifications. Le journal d'audit est inaccessible aux comptes.
- La CI `security` exécute gitleaks et `pnpm audit --prod --audit-level high` sur l'admin Web.

## Règles du lot 9.2 (choix « Anonymiser » du 15/12/2026)

- Compte → **Supprimer mon compte** : l'écran dit ce qui sera effacé, annulé et gardé ; confirmation en tapant SUPPRIMER. Un compte de l'équipe ne se supprime pas depuis l'application (retirer d'abord ses rôles).
- **Effacé** : le compte et le profil, les adresses, favoris, panier, avis, notifications, appareils, la photo de profil et les imports, les créations et devis qui ne servent à aucune commande.
- **Annulé** : les commandes en cours (pas encore livrées ou retirées), car la boutique ne peut plus joindre le client. Leur stock est libéré ou réintégré. L'historique indique « Annulée : compte supprimé par le client ».
- **Gardé pour la comptabilité** : les commandes terminées et tous les paiements, sans nom, téléphone, adresse détaillée (la ville reste) ni note. Ils apparaissent comme « Compte supprimé » dans le rapport et l'admin.
- **Journal d'audit** : les données personnelles du compte en sont retirées. La suppression y est inscrite, sans donnée personnelle. Le journal reste en ajout seul pour tout le reste.
- **Fichiers** : photo de profil et imports effacés du stockage par le workflow `erase-files`, chaque jour ou à la demande.
- **Contrôle au déploiement** : après les migrations, `deploy` vérifie sur la base distante que la fonction de suppression peut effacer un compte. Il vérifie aussi deux invariants de 9.1.
- **Reste à faire en 9.3** : une page web publique pour demander la suppression sans l'application. Google Play exige ce lien.

## Avancement

| Lot | État |
| --- | --- |
| 9.1 | Fait (15/12/2026) : test `29_audit_securite` (14 vérifications), audit des dépendances Web en CI |
| 9.2 | Fait (15/12/2026) : suppression de compte dans l'application (Android), anonymisation, effacement des fichiers (`erase-files`), contrôle au déploiement ; migration `20261215420000_suppression_compte.sql`, 24 tests pgTAP ; page web de demande à faire en 9.3 |
