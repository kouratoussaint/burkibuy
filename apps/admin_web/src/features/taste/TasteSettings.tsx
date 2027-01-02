import { SettingRow, Toggle, UnitInput } from '../../ui/SettingRow'
import { Group } from '../settings/NewSettings'
import { type Taste, tasteTotal } from '../settings/newSettings'
import type { ShopSettings } from '../settings/settingsApi'

/** Articles selon les goûts : marche ou arrêt, et le mélange sur dix articles. Même calcul pour l'application et le site. */
export function TasteSettings({ form, set }: { form: ShopSettings; set: (patch: Partial<ShopSettings>) => void }) {
  const t = form.taste
  if (!t) return null
  const put = (patch: Partial<Taste>) => set({ taste: { ...t, ...patch } })
  const total = tasteTotal(t)
  return (
    <Group title="Articles selon les goûts" right={<Toggle label="Articles selon les goûts" checked={t.on} onChange={(on) => put({ on })} />}>
      <SettingRow label="Ce que le client regarde" hint="Articles de ses catégories préférées">
        <UnitInput label="Ce que le client regarde" unit="sur 10" value={t.same} onChange={(same) => put({ same })} />
      </SettingRow>
      <SettingRow label="Même grande catégorie" hint="Articles proches de ses goûts">
        <UnitInput label="Même grande catégorie" unit="sur 10" value={t.near} onChange={(near) => put({ near })} />
      </SettingRow>
      <SettingRow label="Découverte" hint="Meilleures ventes, nouveautés et promos d’ailleurs">
        <UnitInput label="Découverte" unit="sur 10" value={t.other} onChange={(other) => put({ other })} />
      </SettingRow>
      <p className="set-note" role={total === 10 ? undefined : 'alert'}>
        {total === 10 ? 'Dans « Pour vous » et « Tous les articles », sur l’application et le site. Un filtre ou un tri choisi par le client ne change pas.' : `Le total doit faire 10 articles (${total} ici).`}
      </p>
    </Group>
  )
}
