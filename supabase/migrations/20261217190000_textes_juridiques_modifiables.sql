-- Lot P2-D (C12, décision D104) : textes juridiques modifiables depuis la console.
--   Les textes publiés (CGU, confidentialité, suppression de compte) sont en base, lisibles de tous (pages publiques,
--   application) ; les fichiers docs/legal/*.md restent la copie de départ et le repli hors connexion de l'application.
--   Brouillon puis publication (permission « Paramètres », Administrateur) : nouvelle version datée, ou correction
--   mineure sans nouvelle acceptation. Une nouvelle version des CGU ou de la politique de confidentialité change
--   legal.terms_version : chaque compte l'accepte à sa prochaine ouverture de l'application.
--   Historique des versions gardé ; chaque publication va au journal des opérations.
-- Nouvelle version de la politique de confidentialité au 17/12/2026 (réponse du 17/12/2026, 18:11 : « Oui publie une
-- nouvelle version de la politique ») : e-mail facultatif, promotions par e-mail avec accord, historique des e-mails.

create table public.legal_documents (
  id                  text primary key check (id in ('cgu', 'confidentialite', 'suppression-compte')),
  title               text not null check (char_length(btrim(title)) between 3 and 120),
  body                text not null check (char_length(btrim(body)) between 1 and 100000),
  version             text not null check (version ~ '^\d{4}-\d{2}-\d{2}(\.\d+)?$'),
  requires_acceptance boolean not null,
  published_at        timestamptz not null default now(),
  published_by        uuid references auth.users (id) on delete set null
);
comment on table public.legal_documents is 'Texte juridique publié (P2-D) : lu par les pages publiques et l''application.';
alter table public.legal_documents enable row level security;
create policy "legal_documents: lecture publique" on public.legal_documents for select to anon, authenticated using (true);
grant select on public.legal_documents to anon, authenticated;

create table public.legal_versions (
  id           uuid primary key default gen_random_uuid(),
  document_id  text not null references public.legal_documents (id) on delete cascade,
  version      text not null,
  title        text not null,
  body         text not null,
  minor        boolean not null default false,
  note         text check (note is null or char_length(note) <= 300),
  published_at timestamptz not null default now(),
  published_by uuid references auth.users (id) on delete set null
);
create index legal_versions_doc_idx on public.legal_versions (document_id, published_at desc);
comment on table public.legal_versions is 'Historique des publications d''un texte juridique (versions et corrections mineures).';
alter table public.legal_versions enable row level security;
create policy "legal_versions: paramètres" on public.legal_versions for select to authenticated
  using ((select private.has_permission('settings.manage')));
grant select on public.legal_versions to authenticated;

create table public.legal_drafts (
  document_id text primary key references public.legal_documents (id) on delete cascade,
  title       text not null check (char_length(btrim(title)) between 3 and 120),
  body        text not null check (char_length(body) <= 100000),
  updated_at  timestamptz not null default now(),
  updated_by  uuid default auth.uid() references auth.users (id) on delete set null
);
comment on table public.legal_drafts is 'Brouillon en cours d''un texte juridique (un par texte), jamais visible des clients.';
alter table public.legal_drafts enable row level security;
create policy "legal_drafts: paramètres" on public.legal_drafts for select to authenticated
  using ((select private.has_permission('settings.manage')));
grant select on public.legal_drafts to authenticated;

-- Textes de départ : docs/legal/*.md (version du fichier).
insert into public.legal_documents (id, title, body, version, requires_acceptance) values
  ('cgu', 'Conditions générales d''utilisation et de vente', $legal$Bienvenue sur MON MOOD. Ces conditions encadrent l'utilisation de l'application et de la boutique MON MOOD., ainsi que les commandes que vous y passez. En créant un compte ou en passant commande, vous les acceptez. Lisez-les attentivement.

## 1. Qui sommes-nous

L'application et la boutique MON MOOD. sont éditées et exploitées par FasoSoft.

- RCCM : BFBBD2018A1313 · IFU : 00110118X
- Siège : Belle-ville, Bobo-Dioulasso, Burkina Faso
- Adresse postale : 01 BP 1462 Bobo-Dioulasso 01
- E-mail : contact@fasosoft.com
- Téléphone et WhatsApp : +226 67 40 20 44
- Site web : www.fasosoft.com

Dans ces conditions, « nous », « la boutique » ou « MON MOOD. » désignent FasoSoft ; « vous » désigne la personne qui utilise l'application.

## 2. Ce que propose MON MOOD.

MON MOOD. est une boutique en ligne de vêtements et d'accessoires. MON MOOD. est le seul vendeur des articles proposés. L'application permet de consulter le catalogue, de commander, de choisir la livraison ou le retrait, de suivre ses commandes, de payer à la réception et de donner son avis sur les articles reçus.

Les fonctions de création personnalisée, lorsqu'elles seront proposées, feront l'objet de conditions complémentaires.

## 3. Votre compte

- Pour commander, vous créez un compte avec une adresse e-mail valide et un mot de passe. Vous complétez ensuite votre profil : nom, prénom et numéro WhatsApp.
- Vous devez avoir au moins 18 ans, ou l'accord d'un parent ou d'un représentant légal.
- Les informations fournies doivent être exactes et à jour. Vous êtes responsable de la confidentialité de votre mot de passe et de l'usage de votre compte.
- Prévenez-nous sans délai en cas d'utilisation non autorisée de votre compte.
- Vous pouvez supprimer votre compte à tout moment depuis l'application (Compte → Supprimer mon compte) ou en nous écrivant. Les effets de la suppression sont décrits dans la politique de confidentialité.

## 4. Articles et prix

- Les articles sont décrits et photographiés avec le plus grand soin. De légères différences de couleur peuvent exister selon l'écran utilisé.
- Les prix sont indiqués en francs CFA (FCFA). Le prix d'un article peut varier selon sa taille ou sa couleur.
- Un prix barré indique le prix habituel de l'article pendant une promotion. Une promotion datée prend fin à la date affichée.
- Les frais de livraison dépendent de votre ville. Ils s'affichent avant la confirmation de la commande.
- Le prix applicable est celui affiché au moment où vous confirmez la commande.

## 5. Commande

1. Vous ajoutez des articles au panier, puis vous choisissez la livraison ou le retrait.
2. Avant de confirmer, vous vérifiez le récapitulatif : articles, tailles, couleurs, quantités, prix, frais de livraison et total.
3. En touchant « Confirmer la commande », vous passez une commande ferme. Vous recevez un numéro de commande et vous pouvez la suivre dans l'onglet Commandes.
4. La boutique confirme ensuite votre commande. Si un article n'est plus disponible, nous vous prévenons et nous vous proposons une solution : délai supplémentaire, article de remplacement ou annulation de l'article concerné.

Nous pouvons refuser ou annuler une commande en cas de motif légitime, par exemple une adresse incomplète, un client injoignable, une erreur manifeste de prix ou une suspicion de fraude. Vous en êtes informé.

## 6. Annulation par le client

Vous pouvez annuler une commande depuis l'application tant que son statut le permet ; le bouton « Annuler » n'est proposé que dans ce cas. Au-delà, contactez-nous par WhatsApp ou par e-mail : nous ferons notre possible si la commande n'est pas encore partie.

## 7. Livraison et retrait

- **Livraison** : dans les villes proposées par l'application, à l'adresse que vous indiquez. Délais indicatifs à compter de la confirmation de la commande : 24 heures à Bobo-Dioulasso, 48 heures dans les autres villes. La date estimée s'affiche sur la fiche de l'article et dans le suivi. Pendant la livraison, le prénom du livreur et un bouton pour l'appeler ou lui écrire sur WhatsApp s'affichent dans le suivi.
- **Retrait** : au lieu indiqué dans l'application, quand la commande est « Prête au retrait ».
- Les délais sont indicatifs. En cas d'absence ou si vous êtes injoignable, la livraison peut être reprogrammée. Après plusieurs tentatives sans succès, la commande peut être annulée.
- Vérifiez vos articles à la réception et signalez immédiatement tout problème visible au livreur ou à la boutique.

## 8. Paiement

- Vous pouvez payer à la réception (livraison ou retrait) en espèces, par Orange Money, par Moov Money ou par un autre moyen accepté par la boutique.
- Vous pouvez aussi payer à l'avance par Orange Money ou Moov Money, aux numéros marchands affichés dans l'application, puis envoyer la capture de la transaction (photo ou image). La boutique vérifie la capture : le paiement est enregistré et un reçu vous est remis, ou la capture est refusée avec un motif. N'envoyez jamais votre code secret : la boutique ne vous le demandera jamais.
- Un paiement peut se faire en plusieurs fois, jusqu'au total de la commande. Chaque paiement donne lieu à un reçu numéroté, visible dans le suivi de la commande.
- La commande est soldée et clôturée lorsque le total est payé.

## 9. Retours, échanges et réclamations

- **Délai** : vous disposez de 7 jours à compter de la réception pour demander un retour ou un échange, depuis l'application (Commandes → la commande → « Retourner un article ») ou par WhatsApp.
- **Motifs acceptés** : article défectueux, article non conforme à la commande (modèle, couleur, taille), taille qui ne convient pas.
- **État de l'article** : non porté, non lavé, avec ses étiquettes et, le cas échéant, son emballage.
- **Exclusions** : pour des raisons d'hygiène, les sous-vêtements, maillots de bain et articles portés près du corps dont l'emballage a été ouvert ne sont ni repris ni échangés, sauf défaut. Les articles personnalisés ne sont repris qu'en cas de défaut.
- **Article défectueux ou non conforme** : échange ou remboursement au choix, frais de retour et de nouvel envoi à la charge de la boutique.
- **Échange de taille** : gratuit si l'article est rapporté à la boutique ; en cas de livraison, les frais du nouvel envoi sont à votre charge.
- **Remboursement** : par le moyen de paiement utilisé (espèces, Orange Money ou Moov Money), dans les 7 jours suivant la réception et le contrôle de l'article retourné.
- **Réclamation** : la boutique répond à toute demande dans les 48 heures ouvrées. Contact : WhatsApp au +226 67 40 20 44 ou contact@fasosoft.com, avec votre numéro de commande.

## 10. Avis clients

- Vous pouvez noter et commenter un article une fois la commande livrée ou retirée, et modifier ou retirer votre avis.
- Un avis doit porter sur l'article et rester courtois. Sont interdits les propos injurieux, discriminatoires ou diffamatoires, les données personnelles d'autrui, la publicité et les liens.
- La boutique peut masquer un avis qui ne respecte pas ces règles. Le motif vous est communiqué dans le suivi de votre commande.
- Votre avis s'affiche avec votre prénom et l'initiale de votre nom.

## 11. Bon usage de l'application

Il est interdit :
- d'utiliser l'application à des fins frauduleuses ou contraires à la loi ;
- de passer de fausses commandes ;
- de tenter d'accéder aux données d'autres utilisateurs ou aux fonctions réservées à l'équipe ;
- de perturber le fonctionnement du service.

En cas de manquement, nous pouvons suspendre votre compte. Un compte suspendu ne peut plus passer de commande ni publier d'avis. Ses commandes en cours sont menées à leur terme.

## 12. Propriété intellectuelle

La marque et le logo MON MOOD., les photos, les textes et l'application elle-même sont protégés. Toute reproduction sans autorisation écrite est interdite.

## 13. Responsabilité

Nous faisons notre possible pour que l'application fonctionne sans interruption et que les informations soient exactes. Nous ne pouvons être tenus responsables :
- d'une indisponibilité due à une maintenance, au réseau ou à un cas de force majeure ;
- d'un dommage causé par une mauvaise utilisation de l'application ou de votre compte.

## 14. Données personnelles

Le traitement de vos données est décrit dans la politique de confidentialité, accessible dans l'application et sur notre page web.

## 15. Modification des conditions

Nous pouvons faire évoluer ces conditions. La nouvelle version vous est présentée dans l'application, et vous l'acceptez pour continuer à l'utiliser. Une commande reste soumise aux conditions en vigueur au moment où elle a été passée.

## 16. Droit applicable et litiges

Ces conditions sont soumises au droit burkinabè, notamment à la loi n° 045-2009/AN portant réglementation des services et des transactions électroniques au Burkina Faso. En cas de différend, contactez-nous d'abord : nous chercherons une solution amiable. À défaut, les tribunaux compétents du Burkina Faso seront saisis.$legal$, '2026-12-16', true);
insert into public.legal_documents (id, title, body, version, requires_acceptance) values
  ('confidentialite', 'Politique de confidentialité', $legal$Cette politique explique quelles données personnelles MON MOOD. collecte, pourquoi, avec qui elles sont partagées, combien de temps elles sont conservées et comment exercer vos droits. Elle s'applique à l'application MON MOOD. et à ses pages web.

## 1. Responsable du traitement

FasoSoft, qui édite et exploite MON MOOD. :

- RCCM : BFBBD2018A1313 · IFU : 00110118X
- Siège : Belle-ville, Bobo-Dioulasso, Burkina Faso
- Adresse postale : 01 BP 1462 Bobo-Dioulasso 01
- E-mail : contact@fasosoft.com
- Téléphone et WhatsApp : +226 67 40 20 44
- Site web : www.fasosoft.com

Le traitement est soumis à la loi n° 037-2026/ALP portant protection des personnes à l'égard du traitement des données à caractère personnel. Le contrôle en est assuré par l'Autorité de régulation de la communication et du traitement des données à caractère personnel (ARCOD).

## 2. Données collectées

- **Compte** : adresse e-mail et mot de passe. Le mot de passe est stocké sous forme chiffrée et nous ne le connaissons pas.
- **E-mail facultatif** : si vous commandez sans compte, ou si vous commandez auprès de la boutique, l'adresse e-mail que vous choisissez de donner pour recevoir le suivi de vos commandes.
- **Profil** : nom, prénom, numéro WhatsApp et, si vous l'ajoutez, une photo.
- **Adresses** : ville, quartier, secteur, repère et téléphone de contact.
- **Commandes** : articles, tailles, couleurs, quantités, prix, mode de remise, adresse et contact de livraison, note éventuelle, historique des étapes.
- **Paiements** : montant, moyen de paiement, référence de transaction éventuelle, reçu et, si vous payez à l'avance par Orange Money ou Moov Money, la capture de la transaction que vous envoyez. Nous ne collectons aucune donnée de carte bancaire ni code secret de paiement.
- **Retours** : motif, description et photos éventuelles de l'article à retourner.
- **Avis** : note et commentaire sur les articles reçus.
- **Utilisation** : favoris, alertes de baisse de prix ou de retour en stock, panier, notifications reçues, préférences de notification et un identifiant technique de l'appareil pour les notifications sur le téléphone.
- **Données techniques** : journaux de connexion et d'erreurs (date, heure, adresse IP), conservés par notre hébergeur pour la sécurité du service.

Nous ne collectons pas de données sensibles. Nous n'utilisons ni publicité ciblée ni outil de pistage publicitaire.

## 3. Pourquoi nous les utilisons

| Finalité | Base légale |
| --- | --- |
| Créer et gérer votre compte | Exécution du contrat |
| Traiter, livrer et suivre vos commandes, vous contacter à leur sujet | Exécution du contrat |
| Enregistrer les paiements et émettre les reçus, tenir la comptabilité | Obligation légale |
| Publier et modérer les avis | Exécution du contrat |
| Vous envoyer les notifications et e-mails liés à vos commandes, avec le reçu de vos paiements | Exécution du contrat |
| Vous envoyer des e-mails de promotions (points de fidélité, retours en stock, baisses de prix, offres), seulement si vous les avez acceptés | Consentement, retirable à tout moment (lien « Ne plus recevoir ces e-mails » ou Profil › Notifications) |
| Sécuriser le service, prévenir la fraude, tracer les opérations sensibles | Intérêt légitime |
| Établir des statistiques internes (ventes, commandes) | Intérêt légitime ; elles ne permettent pas de vous identifier |

Nous ne vendons ni ne louons vos données.

## 4. Qui y a accès

- **L'équipe MON MOOD.**, selon son rôle et uniquement pour ses missions : la personne chargée des commandes, le livreur qui vous remet votre commande, le caissier, la personne chargée du stock. Chaque accès est contrôlé par des permissions, et les opérations sensibles sont journalisées.
- **Nos prestataires techniques**, qui agissent sur nos instructions :
  - Supabase, pour l'hébergement de la base de données, des fichiers et de l'authentification ;
  - Brevo, pour l'envoi des e-mails ;
  - Google (Firebase Cloud Messaging), pour les notifications sur le téléphone. Le texte affiché sur l'écran verrouillé ne contient aucune donnée personnelle ;
  - Google Play, pour la distribution de l'application.
- **WhatsApp**, lorsque vous nous écrivez ou que nous vous écrivons par ce moyen.
- **Les autorités**, sur demande légale.

Certains prestataires hébergent les données hors du Burkina Faso. Ces transferts se font avec les garanties prévues par la loi n° 037-2026/ALP.

## 5. Durée de conservation

| Données | Durée |
| --- | --- |
| Compte, profil, adresses, favoris, panier, notifications | Jusqu'à la suppression du compte |
| Avis | Jusqu'à leur retrait ou la suppression du compte |
| Commandes et paiements | 10 ans, durée de conservation des pièces comptables (droit comptable OHADA), sans données personnelles après la suppression du compte |
| Captures de paiement | 12 mois après leur vérification ; le reçu reste la pièce comptable |
| Demandes de retour et leurs photos | 12 mois après leur clôture |
| Journal des opérations sensibles | 3 ans, sans données personnelles d'un compte supprimé |
| Historique des e-mails envoyés (date, objet, état) | 12 mois |
| Journaux techniques de l'hébergeur | Durée limitée fixée par l'hébergeur |

## 6. Suppression de votre compte

Vous pouvez supprimer votre compte à tout moment, depuis l'application (Compte → Supprimer mon compte) ou en nous écrivant (voir la page « Suppression de compte »).

- **Sont effacés** : le compte, le profil, les adresses, les avis, les favoris et alertes, le panier, les notifications, les identifiants d'appareil, la photo de profil et les fichiers déposés (captures de paiement et photos de retour comprises).
- **Commandes en cours** : elles sont menées à leur terme. La boutique garde votre téléphone et votre adresse le temps de vous les remettre, puis les efface automatiquement.
- **Commandes terminées et paiements** : conservés pour la comptabilité, sans votre nom, votre téléphone, votre adresse détaillée ni vos notes. Seule la ville reste, pour les statistiques.
- **Journal des opérations** : vos données personnelles en sont retirées.

## 7. Vos droits

Conformément à la loi n° 037-2026/ALP, vous disposez des droits suivants sur vos données :
- accès ;
- rectification ;
- effacement ;
- opposition ;
- limitation, dans les cas prévus par la loi.

Vous pouvez aussi retirer votre consentement lorsqu'un traitement repose sur lui.

- Vous pouvez consulter et corriger la plupart de vos données directement dans l'application : Compte → Mes informations, Mes adresses.
- Pour toute autre demande, écrivez à contact@fasosoft.com ou sur WhatsApp au +226 67 40 20 44. Nous pourrons vous demander de justifier de votre identité. Nous répondons au plus tard dans un délai d'un mois.
- Vous pouvez introduire une réclamation auprès de l'ARCOD.

## 8. Sécurité

Nous protégeons vos données par plusieurs mesures :
- des échanges chiffrés (HTTPS) ;
- des contrôles d'accès appliqués par le serveur à chaque donnée ;
- des permissions par rôle pour l'équipe ;
- la journalisation des opérations sensibles ;
- des vérifications de sécurité automatiques à chaque évolution de l'application.

En cas de violation de données susceptible de présenter un risque, nous informons l'ARCOD et, si nécessaire, les personnes concernées, comme la loi le prévoit.

## 9. Mineurs

MON MOOD. s'adresse aux personnes d'au moins 18 ans, ou aux mineurs avec l'accord d'un parent ou d'un représentant légal. Si vous pensez qu'un mineur nous a transmis des données sans cet accord, contactez-nous : nous les supprimerons.

## 10. Stockage sur l'appareil

L'application garde sur votre téléphone votre session de connexion, quelques préférences, comme l'écran de présentation déjà vu, vos recherches récentes et les articles vus récemment. Vous pouvez effacer les recherches récentes depuis l'écran de recherche. Elle n'utilise pas de traceur publicitaire. Les pages web de MON MOOD. n'utilisent que le stockage nécessaire à la connexion.

## 11. Modification de la politique

Nous pouvons mettre à jour cette politique. La date de version figure en tête du document. En cas de changement important, la nouvelle version vous est présentée dans l'application.$legal$, '2026-12-17', true);
insert into public.legal_documents (id, title, body, version, requires_acceptance) values
  ('suppression-compte', 'Suppression de compte', $legal$Vous pouvez supprimer votre compte MON MOOD. et les données qui y sont liées à tout moment.

## Depuis l'application

1. Ouvrez l'application MON MOOD. et connectez-vous.
2. Allez dans **Compte**, puis touchez **Supprimer mon compte**, en bas de l'écran.
3. Lisez ce qui sera effacé et ce qui est gardé, tapez **SUPPRIMER**, puis confirmez.

La suppression est immédiate et définitive.

## Sans l'application

Écrivez-nous depuis l'adresse e-mail ou le numéro WhatsApp de votre compte, avec pour objet « Suppression de compte » :

- E-mail : contact@fasosoft.com
- WhatsApp : +226 67 40 20 44

Nous pourrons vous demander de confirmer votre identité. La suppression est faite au plus tard dans un délai d'un mois, et nous vous le confirmons.

## Ce qui est effacé

Le compte et le profil (nom, prénom, e-mail, WhatsApp, photo), les adresses, les avis, les favoris, le panier, les notifications et les fichiers déposés. Vos données personnelles sont aussi retirées du journal des opérations.

## Ce qui est gardé

- **Commandes en cours** : elles sont menées à leur terme. Votre téléphone et votre adresse sont gardés le temps de vous les remettre, puis effacés automatiquement.
- **Commandes terminées et paiements** : conservés 10 ans pour la comptabilité (droit comptable OHADA), sans votre nom, votre téléphone, votre adresse détaillée ni vos notes. Seule la ville reste.

Les fichiers sont effacés de nos serveurs dans les 24 heures.$legal$, '2026-12-16', false);

insert into public.legal_versions (document_id, version, title, body, note, published_at)
select id, version, title, body, 'Version de départ (docs/legal)', published_at from public.legal_documents
where id <> 'confidentialite';
-- Politique de confidentialité : version du 16/12 dans l'historique, puis la nouvelle version du 17/12.
insert into public.legal_versions (document_id, version, title, body, note, published_at)
select id, '2026-12-16', title, body, 'Version de départ (docs/legal)', now() - interval '1 second'
from public.legal_documents where id = 'confidentialite';
insert into public.legal_versions (document_id, version, title, body, note)
select id, version, title, body, 'Nouvelle version : e-mail facultatif, promotions par e-mail avec accord, historique des e-mails'
from public.legal_documents where id = 'confidentialite';
update public.app_settings set value = '"2026-12-17"'::jsonb where key = 'legal.terms_version';

-- -----------------------------------------------------------------------------
-- Console : liste, lecture, brouillon, publication
-- -----------------------------------------------------------------------------
create or replace function public.admin_legal_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission « Paramètres » requise.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', d.id, 'title', d.title, 'version', d.version, 'requires_acceptance', d.requires_acceptance,
      'published_at', d.published_at, 'published_by', private.person_name(d.published_by),
      'draft_at', dr.updated_at, 'draft_by', private.person_name(dr.updated_by),
      'versions', (select count(*) from public.legal_versions v where v.document_id = d.id))
      order by array_position(array['cgu', 'confidentialite', 'suppression-compte'], d.id))
    from public.legal_documents d left join public.legal_drafts dr on dr.document_id = d.id), '[]'::jsonb);
end;
$$;

create or replace function public.admin_legal_get(p_id text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v jsonb;
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission « Paramètres » requise.' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'id', d.id, 'title', d.title, 'body', d.body, 'version', d.version,
    'requires_acceptance', d.requires_acceptance, 'published_at', d.published_at,
    'published_by', private.person_name(d.published_by),
    'draft', (select jsonb_build_object('title', dr.title, 'body', dr.body, 'updated_at', dr.updated_at,
                                        'updated_by', private.person_name(dr.updated_by))
              from public.legal_drafts dr where dr.document_id = d.id),
    'versions', coalesce((select jsonb_agg(jsonb_build_object(
        'id', lv.id, 'version', lv.version, 'title', lv.title, 'minor', lv.minor, 'note', lv.note,
        'published_at', lv.published_at, 'published_by', private.person_name(lv.published_by))
        order by lv.published_at desc) from public.legal_versions lv where lv.document_id = d.id), '[]'::jsonb))
  into v from public.legal_documents d where d.id = p_id;
  if v is null then
    raise exception 'Texte introuvable.' using errcode = '22023';
  end if;
  return v;
end;
$$;

-- Texte d'une version passée (historique).
create or replace function public.admin_legal_version(p_version_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission « Paramètres » requise.' using errcode = '42501';
  end if;
  return (select jsonb_build_object('id', id, 'document_id', document_id, 'version', version, 'title', title,
                                    'body', body, 'minor', minor, 'note', note, 'published_at', published_at)
          from public.legal_versions where id = p_version_id);
end;
$$;

create or replace function public.admin_legal_save_draft(p_id text, p_title text, p_body text)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_at timestamptz;
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission « Paramètres » requise.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.legal_documents where id = p_id) then
    raise exception 'Texte introuvable.' using errcode = '22023';
  end if;
  if char_length(btrim(coalesce(p_title, ''))) not between 3 and 120 then
    raise exception 'Titre : 3 à 120 caractères.' using errcode = '22023';
  end if;
  if char_length(coalesce(p_body, '')) > 100000 then
    raise exception 'Texte trop long (100 000 caractères au plus).' using errcode = '22023';
  end if;
  insert into public.legal_drafts (document_id, title, body, updated_at, updated_by)
  values (p_id, btrim(p_title), coalesce(p_body, ''), now(), auth.uid())
  on conflict (document_id) do update
    set title = excluded.title, body = excluded.body, updated_at = now(), updated_by = auth.uid()
  returning updated_at into v_at;
  return v_at;
end;
$$;

create or replace function public.admin_legal_discard_draft(p_id text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission « Paramètres » requise.' using errcode = '42501';
  end if;
  delete from public.legal_drafts where document_id = p_id;
end;
$$;

-- Publie le brouillon. p_minor : correction mineure (même version, aucune nouvelle acceptation) ; sinon nouvelle
-- version datée du jour (« 2026-12-17 », puis « 2026-12-17.2 » le même jour), unique pour tous les textes afin
-- qu'une nouvelle version d'un texte à accepter change toujours legal.terms_version.
create or replace function public.admin_legal_publish(p_id text, p_minor boolean default false, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_doc public.legal_documents;
  v_draft public.legal_drafts;
  v_version text;
  v_day text := to_char(now() at time zone 'Africa/Ouagadougou', 'YYYY-MM-DD');
  v_n int := 1;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if not private.has_permission('settings.manage') then
    raise exception 'Permission « Paramètres » requise.' using errcode = '42501';
  end if;
  select * into v_doc from public.legal_documents where id = p_id for update;
  if not found then
    raise exception 'Texte introuvable.' using errcode = '22023';
  end if;
  select * into v_draft from public.legal_drafts where document_id = p_id;
  if not found or (v_draft.title = v_doc.title and v_draft.body = v_doc.body) then
    raise exception 'Aucun changement à publier.' using errcode = '22023';
  end if;
  if char_length(btrim(v_draft.body)) = 0 then
    raise exception 'Le texte est vide.' using errcode = '22023';
  end if;
  if char_length(coalesce(v_note, '')) > 300 then
    raise exception 'Note : 300 caractères au plus.' using errcode = '22023';
  end if;
  if coalesce(p_minor, false) then
    v_version := v_doc.version;
  else
    v_version := v_day;
    while exists (select 1 from public.legal_versions where version = v_version)
       or exists (select 1 from public.legal_documents where version = v_version) loop
      v_n := v_n + 1;
      v_version := v_day || '.' || v_n;
    end loop;
  end if;
  update public.legal_documents
    set title = v_draft.title, body = v_draft.body, version = v_version, published_at = now(), published_by = auth.uid()
    where id = p_id;
  insert into public.legal_versions (document_id, version, title, body, minor, note, published_by)
  values (p_id, v_version, v_draft.title, v_draft.body, coalesce(p_minor, false), v_note, auth.uid());
  delete from public.legal_drafts where document_id = p_id;
  if not coalesce(p_minor, false) and v_doc.requires_acceptance then
    update public.app_settings set value = to_jsonb(v_version) where key = 'legal.terms_version';
  end if;
  -- Journal : résumé de la publication (le texte entier reste dans l'historique des versions).
  insert into private.audit_logs (actor_id, action, entity, entity_id, before, after)
  values (auth.uid(), 'update', 'public.legal_documents', p_id,
          jsonb_build_object('version', v_doc.version, 'title', v_doc.title),
          jsonb_build_object('version', v_version, 'title', v_draft.title,
                             'publication', case when coalesce(p_minor, false) then 'Correction mineure'
                                                 else 'Nouvelle version' end,
                             'note', v_note));
  return jsonb_build_object('version', v_version, 'minor', coalesce(p_minor, false),
                            'acceptance', not coalesce(p_minor, false) and v_doc.requires_acceptance);
end;
$$;

revoke all on function public.admin_legal_list(), public.admin_legal_get(text), public.admin_legal_version(uuid),
  public.admin_legal_save_draft(text, text, text), public.admin_legal_discard_draft(text),
  public.admin_legal_publish(text, boolean, text) from public, anon;
grant execute on function public.admin_legal_list(), public.admin_legal_get(text), public.admin_legal_version(uuid),
  public.admin_legal_save_draft(text, text, text), public.admin_legal_discard_draft(text),
  public.admin_legal_publish(text, boolean, text) to authenticated;

create or replace function private.audit_entity_label(p_entity text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case p_entity
    when 'public.orders' then 'Commandes'
    when 'public.payments' then 'Paiements'
    when 'public.payment_proofs' then 'Captures de paiement'
    when 'public.cash_handovers' then 'Remises de caisse'
    when 'public.products' then 'Articles'
    when 'public.product_variants' then 'Couleurs et tailles'
    when 'public.product_media' then 'Photos'
    when 'public.product_stock' then 'Stock'
    when 'public.stock_levels' then 'Stock'
    when 'public.categories' then 'Catégories'
    when 'public.promotions' then 'Promotions'
    when 'public.promo_codes' then 'Codes promo'
    when 'public.announcements' then 'Annonces'
    when 'public.home_banners' then 'Bannières'
    when 'public.size_guides' then 'Guides des tailles'
    when 'public.product_reviews' then 'Avis'
    when 'public.return_requests' then 'Retours'
    when 'public.change_requests' then 'Demandes de modification'
    when 'public.app_settings' then 'Paramètres'
    when 'public.notification_templates' then 'Modèles de notification'
    when 'public.profiles' then 'Comptes'
    when 'public.user_roles' then 'Rôles des membres'
    when 'public.roles' then 'Rôles'
    when 'public.role_permissions' then 'Permissions des rôles'
    when 'public.loyalty_ledger' then 'Points de fidélité'
    when 'public.admin_email_templates' then 'Modèles d''e-mails'
    when 'public.client_email_templates' then 'Modèles d''e-mails clients'
    when 'public.customer_notes' then 'Notes sur les clients'
    when 'public.product_costs' then 'Prix d''achat'
    when 'public.product_size_costs' then 'Prix d''achat par taille'
    when 'public.suppliers' then 'Fournisseurs'
    when 'public.stock_receipts' then 'Réceptions'
    when 'public.expenses' then 'Dépenses'
    when 'public.expense_categories' then 'Catégories de dépenses'
    when 'public.legal_documents' then 'Textes juridiques'
    else replace(p_entity, 'public.', '')
  end;
$$;
