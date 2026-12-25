-- Conditions des vendeurs, article 6 : phrase approuvée le 25/12/2026 à 21:48 (B45).
-- Ne touche pas un texte déjà modifié dans la console à cet endroit.
with maj as (
  update public.legal_documents set version = '2026-12-25.3', published_at = now(), body = replace(body,
    $t$- Vous répondez à une demande de retour dans les 48 heures. Sans réponse, BurkiBuy décide.$t$,
    $t$- Vous répondez à une demande de retour dans les 48 heures. Sans réponse, BurkiBuy décide.
- Si le client vous a payé en espèces, vous lui rendez vous-même l'argent d'un retour accepté.$t$)
  where id = 'vendeurs' and version = '2026-12-25.2' and strpos(body, $t$- Vous répondez à une demande de retour dans les 48 heures. Sans réponse, BurkiBuy décide.$t$) > 0
  returning id, version, title, body)
insert into public.legal_versions (document_id, version, title, body, note)
select id, version, title, body, 'Article 6 : le vendeur payé en espèces rend lui-même l''argent d''un retour' from maj;
