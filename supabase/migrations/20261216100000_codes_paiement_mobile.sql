-- Codes de paiement mobile (16/12/2026, fournis par la boutique) : le client touche le code, qui compose
-- directement le transfert. {numero} = numéro marchand (8 chiffres), {montant} = montant à payer.
update public.app_settings
set value = jsonb_set(jsonb_set(value,
  '{orange_money,ussd}', '"*144*2*1*{numero}*{montant}#"'),
  '{moov_money,ussd}', '"*555*2*1*{numero}*{montant}#"')
where key = 'payments.mobile_money';
