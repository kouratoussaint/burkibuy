import cgu from '../../legal/cgu.json'
import confidentialite from '../../legal/confidentialite.json'
import suppression from '../../legal/suppression-compte.json'
import vendeurs from '../../legal/vendeurs.json'

/** Texte juridique généré depuis docs/legal/*.md (scripts/generate-legal.mjs). */
export interface LegalDoc {
  id: string
  title: string
  version: string
  blocks: (
    | { type: 'h2' | 'p'; text: string }
    | { type: 'ul' | 'ol'; items: { text: string; children?: string[] }[] }
    | { type: 'table'; header: string[]; rows: string[][] }
  )[]
}

export const LEGAL_DOCS: Record<string, LegalDoc> = {
  cgu: cgu as LegalDoc,
  confidentialite: confidentialite as LegalDoc,
  'suppression-compte': suppression as LegalDoc,
  vendeurs: vendeurs as LegalDoc,
}

export const LEGAL_PATHS = {
  cgu: '/cgu',
  confidentialite: '/confidentialite',
  'suppression-compte': '/suppression-compte',
  vendeurs: '/conditions-vendeurs',
}
