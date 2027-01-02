import { fireEvent, render, screen } from '@testing-library/react'
import { useState } from 'react'
import { describe, expect, it } from 'vitest'
import { newSettingsValues, parseNewSettings } from '../settings/newSettings'
import type { ShopSettings } from '../settings/settingsApi'
import { TasteSettings } from './TasteSettings'

const raw = { 'reco.taste': { on: true, same: 5, near: 3, other: 2 } }

describe('Articles selon les goûts', () => {
  it('lus et renvoyés en nombres ; le total doit faire dix ; rien sans réponse du serveur', () => {
    const s = parseNewSettings(raw)
    expect(newSettingsValues(s)).toMatchObject(raw)
    s.taste!.same = '6'
    expect(() => newSettingsValues(s)).toThrow('11 ici')
    expect(newSettingsValues(parseNewSettings({}))).not.toHaveProperty('reco.taste')
  })
  it('le total s’affiche pendant la saisie', () => {
    function Page() {
      const [form, setForm] = useState(parseNewSettings(raw) as unknown as ShopSettings)
      return <TasteSettings form={form} set={(p) => setForm({ ...form, ...p })} />
    }
    render(<Page />)
    fireEvent.change(screen.getByLabelText('Découverte'), { target: { value: '4' } })
    expect(screen.getByRole('alert')).toHaveTextContent('12 ici')
  })
})
