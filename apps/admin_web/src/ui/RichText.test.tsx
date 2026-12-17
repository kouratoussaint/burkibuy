import { fireEvent, render, screen } from '@testing-library/react'
import { useState } from 'react'
import { describe, expect, it } from 'vitest'
import { RichText, RichTextEditor } from './RichText'

function Harness() {
  const [v, setV] = useState('Coton peigné')
  return (
    <>
      <RichTextEditor label="Description" value={v} onChange={setV} />
      <output data-testid="value">{v}</output>
    </>
  )
}

describe('Texte enrichi (lot F3)', () => {
  it('rendu sans HTML interprété', () => {
    const { container } = render(<RichText source={'**Coton** <b>x</b>\n- un\n- deux'} />)
    expect(container.querySelector('strong')).toHaveTextContent('Coton')
    expect(container.querySelectorAll('li')).toHaveLength(2)
    expect(container.querySelector('b')).toBeNull()
  })

  it('Ctrl B met la sélection en gras ; aperçu', () => {
    render(<Harness />)
    const area = screen.getByLabelText('Description') as HTMLTextAreaElement
    area.setSelectionRange(6, 12)
    fireEvent.keyDown(area, { key: 'b', ctrlKey: true })
    expect(screen.getByTestId('value')).toHaveTextContent('Coton **peigné**')
    fireEvent.click(screen.getByRole('button', { name: 'Aperçu' }))
    expect(document.querySelector('.rt-editor__preview strong')).toHaveTextContent('peigné')
  })
})
