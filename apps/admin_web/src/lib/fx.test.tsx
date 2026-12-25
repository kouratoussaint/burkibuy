import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { FxSettingsButton, FxToasts } from '../ui/FxLayer'
import { animationsOn, getFxPrefs, playSound, resetFxForTests, setFxPrefs, showFx } from './fx'

const played: string[] = []
class FakeAudio {
  src: string
  currentTime = 0
  volume = 1
  preload = ''
  constructor(src: string) {
    this.src = src
  }
  play() {
    played.push(this.src)
    return Promise.resolve()
  }
}

describe('Sons et animations de la console (lot R3)', () => {
  beforeEach(() => {
    localStorage.clear()
    played.length = 0
    vi.stubGlobal('Audio', FakeAudio)
    resetFxForTests()
  })
  afterEach(() => vi.unstubAllGlobals())

  it('activés par défaut, réglage mémorisé dans ce navigateur', () => {
    expect(getFxPrefs()).toEqual({ animations: true, sounds: true })
    setFxPrefs({ sounds: false })
    expect(JSON.parse(localStorage.getItem('mm.fx.v1') ?? '{}')).toEqual({ animations: true, sounds: false })
    resetFxForTests()
    expect(getFxPrefs().sounds).toBe(false)
  })

  it('sons coupés : rien ne joue', () => {
    playSound('cash')
    expect(played).toHaveLength(1)
    setFxPrefs({ sounds: false })
    playSound('cash')
    expect(played).toHaveLength(1)
  })

  it('animations coupées : classe mm-no-motion sur la page', () => {
    setFxPrefs({ animations: false })
    expect(animationsOn()).toBe(false)
    expect(document.documentElement.classList.contains('mm-no-motion')).toBe(true)
    setFxPrefs({ animations: true })
    expect(document.documentElement.classList.contains('mm-no-motion')).toBe(false)
  })

  it('bandeau : titre, lien, fermeture automatique, son joué', () => {
    vi.useFakeTimers()
    render(
      <MemoryRouter>
        <FxToasts />
      </MemoryRouter>,
    )
    act(() =>
      showFx({ kind: 'order', title: 'Nouvelle commande BB-000012', body: 'Zongo Awa', to: '/commandes/o1' }, 'order'),
    )
    expect(screen.getByText('Nouvelle commande BB-000012')).toBeTruthy()
    expect(screen.getByRole('link', { name: 'Ouvrir' }).getAttribute('href')).toBe('/commandes/o1')
    expect(played).toHaveLength(1)
    act(() => vi.advanceTimersByTime(9500))
    expect(screen.queryByText('Nouvelle commande BB-000012')).toBeNull()
    vi.useRealTimers()
  })

  it('réglage « Animations et sons » : deux interrupteurs et un essai', async () => {
    render(
      <QueryClientProvider client={new QueryClient()}>
        <MemoryRouter>
          <FxSettingsButton />
          <FxToasts />
        </MemoryRouter>
      </QueryClientProvider>,
    )
    fireEvent.click(screen.getByRole('button', { name: 'Animations et sons' }))
    fireEvent.click(screen.getByRole('checkbox', { name: /^Sons/ }))
    expect(getFxPrefs().sounds).toBe(false)
    fireEvent.click(screen.getAllByRole('checkbox')[0]!)
    expect(getFxPrefs().animations).toBe(false)
    fireEvent.click(screen.getByRole('button', { name: 'Essayer' }))
    await waitFor(() => expect(screen.getByText('Essai : nouvelle commande')).toBeTruthy())
    expect(played).toHaveLength(0)
  })
})
