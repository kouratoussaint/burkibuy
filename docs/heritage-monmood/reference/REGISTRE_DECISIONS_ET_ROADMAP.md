# Plan de pilotage et registre des décisions

## Statuts des décisions
**Validé :** Android prioritaire, Flutter, React/TypeScript/Vite pour Web admin, Supabase/PostgreSQL, thème B, logo et signature, e-mail/mot de passe, numéro WhatsApp complété après inscription, techniques sublimation/DTF/sérigraphie/flex, logique tarifaire mixte, paiement à réception/livraison MVP, administration Android + Web, contrôle humain avant production.

**À prototyper :** moteur 3D, performances sur appareils d'entrée de gamme, formats et flux d'export.

**À confirmer atelier :** machines, logiciel, supports, profils couleur, formats, DPI/seuils et prix réels.

**À décider ultérieurement :** inventaire physique, prestataires de paiement, politique détaillée de livraison, éventuel système de remises avancées.

## Décisions d'architecture à consigner (ADR)
- ADR-001 : architecture Flutter / React / Supabase.
- ADR-002 : modèle d'identité, rôles et permissions.
- ADR-003 : représentation JSON versionnée des créations.
- ADR-004 : choix du moteur 3D après prototype comparatif.
- ADR-005 : formats et pipeline de production après audit atelier.
- ADR-006 : stratégie de cache et synchronisation hors ligne.
- ADR-007 : intégration future des paiements en ligne.

## Definition of Done
Une fonctionnalité est terminée uniquement si : code relu, tests passants, autorisations vérifiées, états d'erreur traités, logs non sensibles, documentation mise à jour, responsive/accessible, testée sur Android modeste si mobile et validée sur staging.

## Jalons
1. Architecture et modèle de données validés.
2. Fondations et authentification.
3. Catalogue.
4. Personnalisation 2D.
5. Prototype 3D validé.
6. Tarification et commandes.
7. Administration.
8. Production/livraison/encaissement.
9. Pilote atelier, corrections et lancement.
