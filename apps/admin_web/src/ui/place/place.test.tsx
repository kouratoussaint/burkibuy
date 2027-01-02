import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { useState } from 'react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { cityCenter, NO_PLACE, type Place, project, toPlace, unproject } from './place'
import { PlaceCard } from './PlaceCard'
import { PlaceFields } from './PlaceFields'

vi.mock('../../lib/supabase', () => ({ supabase: {}, isConfigured: true }))

function Form({ seen, ...p }: { seen: (p: Place) => void; position?: boolean; voice?: boolean }) {
  const [v, setV] = useState<Place>(NO_PLACE)
  return (
    <PlaceFields
      value={v}
      city="Bobo-Dioulasso"
      position={p.position ?? true}
      voice={p.voice ?? true}
      onChange={(x) => {
        seen(x)
        setV(x)
      }}
    />
  )
}

afterEach(() => vi.unstubAllGlobals())

describe('Position et repère vocal', () => {
  it('projette et retrouve la même position', () => {
    const [lat, lng] = cityCenter('Bobo-Dioulasso')
    const p = project(lat, lng, 17)
    const [a, b] = unproject(p.x, p.y, 17)
    expect(a).toBeCloseTo(lat, 6)
    expect(b).toBeCloseTo(lng, 6)
  })

  it('une adresse de commande : carte, voix, itinéraire ; rien sans position ni voix', () => {
    const { rerender, container } = render(<PlaceCard address={{ city: 'Ouagadougou', lat: 12.5, lng: -1.5, voice: 'u/1.m4a', voice_seconds: 12 }} />)
    expect(screen.getByRole('link', { name: 'Itinéraire' })).toHaveAttribute('href', expect.stringContaining('destination=12.5,-1.5'))
    expect(screen.getByText('0:12')).toBeVisible()
    rerender(<PlaceCard address={{ city: 'Ouagadougou' }} />)
    expect(container).toBeEmptyDOMElement()
    expect(toPlace({ lat: 12 }).lat).toBeNull()
  })

  it('« Utiliser ma position », puis retirer', async () => {
    const seen = vi.fn()
    vi.stubGlobal('navigator', { geolocation: { getCurrentPosition: (ok: (p: unknown) => void) => ok({ coords: { latitude: 12.37, longitude: -1.52 } }) } })
    render(<Form seen={seen} />)
    fireEvent.click(screen.getByRole('button', { name: 'Utiliser ma position' }))
    await waitFor(() => expect(seen).toHaveBeenLastCalledWith(expect.objectContaining({ lat: 12.37, lng: -1.52 })))
    fireEvent.click(screen.getByRole('button', { name: 'Retirer la position' }))
    expect(seen).toHaveBeenLastCalledWith(expect.objectContaining({ lat: null, lng: null }))
  })

  it('position refusée : le repère se place sur la carte, ouverte sur la ville saisie', async () => {
    const seen = vi.fn()
    vi.stubGlobal('navigator', { geolocation: { getCurrentPosition: (_: unknown, no: (e: unknown) => void) => no({ code: 1 }) } })
    render(<Form seen={seen} />)
    fireEvent.click(screen.getByRole('button', { name: 'Utiliser ma position' }))
    expect(await screen.findByRole('alert')).toHaveTextContent('Position refusée')
    fireEvent.click(screen.getByRole('button', { name: 'Placer sur la carte' }))
    fireEvent.click(screen.getByRole('button', { name: 'C’est ici' }))
    expect(seen).toHaveBeenLastCalledWith(expect.objectContaining({ lat: 11.1771, lng: -4.2979 }))
  })

  it('navigateur sans enregistreur : message clair ; réglages coupés : rien', () => {
    const { rerender, container } = render(<Form seen={vi.fn()} />)
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer ma voix' }))
    expect(screen.getByRole('alert')).toHaveTextContent('ne peut pas enregistrer')
    rerender(<Form seen={vi.fn()} position={false} voice={false} />)
    expect(container).toBeEmptyDOMElement()
  })
})
