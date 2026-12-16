-- Session invitée (16/12/2026, après essai) : elle ne naît qu'au premier panier et n'est jamais rattachée à un
-- compte à la connexion. Une commande passée sans compte reste une commande d'invité, retrouvable par numéro +
-- WhatsApp ; un compte n'est créé que si la personne le demande. Fin de la reprise automatique.
drop function if exists public.claim_guest(text);
drop function if exists public.guest_handoff();
drop table if exists private.guest_handoffs;
