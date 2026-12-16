/**
 * Logos officiels Orange Money et Moov Money (fournis par la boutique le 16/12/2026), servis depuis public/payments.
 * Marques des opérateurs : images seulement réduites, jamais redessinées. Rien pour les autres moyens.
 */
const LOGOS: Record<string, { src: string; name: string }> = {
  orange_money: { src: `${import.meta.env.BASE_URL}payments/orange_money_icone.png`, name: 'Orange Money' },
  moov_money: { src: `${import.meta.env.BASE_URL}payments/moov_money_icone.png`, name: 'Moov Money' },
}

export function PaymentLogo({ method, size = 24 }: { method: string; size?: number }) {
  const logo = LOGOS[method]
  if (!logo) return null
  return (
    <img
      src={logo.src}
      alt={logo.name}
      width={size}
      height={size}
      style={{ borderRadius: size * 0.22, verticalAlign: 'middle', marginRight: 6 }}
    />
  )
}
