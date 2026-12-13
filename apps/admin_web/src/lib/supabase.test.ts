import { describe, expect, it } from 'vitest'
import { projectOrigin } from './supabase'

describe('projectOrigin', () => {
  it('retire un chemin copié par erreur', () => {
    expect(projectOrigin('https://abc.supabase.co/rest/v1/')).toBe('https://abc.supabase.co')
    expect(projectOrigin(' https://abc.supabase.co ')).toBe('https://abc.supabase.co')
    expect(projectOrigin(undefined)).toBeUndefined()
  })
})
