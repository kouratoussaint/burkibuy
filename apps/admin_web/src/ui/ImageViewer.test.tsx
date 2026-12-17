import { fireEvent, render, screen } from '@testing-library/react'
import { describe, expect, it, vi } from 'vitest'
import { ImageViewer } from './ImageViewer'

describe('Lecteur d’image interne', () => {
  it('zoom, rotation, fermeture par Échap ou par le fond', () => {
    const onClose = vi.fn()
    render(<ImageViewer src="blob:capture" alt="Capture de la transaction" onClose={onClose} />)
    const dialog = screen.getByRole('dialog', { name: 'Capture de la transaction' })
    const img = screen.getByRole('img', { name: 'Capture de la transaction' })
    expect(screen.getByText('100 %')).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: 'Zoom avant' }))
    expect(screen.getByText('125 %')).toBeTruthy()
    fireEvent.click(screen.getByRole('button', { name: 'Tourner' }))
    expect(img.getAttribute('style')).toContain('rotate(90deg)')
    fireEvent.click(img)
    expect(onClose).not.toHaveBeenCalled()
    fireEvent.keyDown(document, { key: 'Escape' })
    expect(onClose).toHaveBeenCalledTimes(1)
    fireEvent.click(dialog)
    expect(onClose).toHaveBeenCalledTimes(2)
  })
})
