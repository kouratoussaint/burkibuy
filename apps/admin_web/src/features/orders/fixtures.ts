import { type OrderDetail } from './ordersApi'

/** Commande d'essai partagée par les tests de la console (tarifs fictifs). */
export const ID = '70000000-0000-4000-8000-000000000001'
export const detail: OrderDetail = {
  id: ID,
  number: 'MM-000001',
  status: 'human_review',
  fulfillment: 'pickup',
  address: null,
  contact_phone: '+22670000001',
  note: null,
  items_total_fcfa: 6312,
  delivery_fee_fcfa: 0,
  total_fcfa: 6312,
  is_sample_pricing: true,
  created_at: '2026-12-15T09:30:00Z',
  pickup_place: null,
  items: [
    {
      id: '71000000-0000-4000-8000-000000000001',
      title: 'Maillot BF',
      product_name: 'T-shirt',
      quantity: 1,
      total_fcfa: 6312,
      techniques: { poitrine: 'dtf' },
      creation_version_id: 'cv1',
      version_no: 1,
      lines: [{ size: 'M', color_name: 'Noir', quantity: 1 }],
    },
  ],
  events: [{ to_status: 'received', comment: 'Commande reçue', created_at: '2026-12-15T09:30:00Z' }],
  change_requests: [
    {
      id: '72000000-0000-4000-8000-000000000001',
      message: 'Sans impression.',
      status: 'pending',
      price_delta_fcfa: -3312,
      proposed_version_no: 2,
      decision_note: null,
      created_at: '2026-12-15T10:00:00Z',
    },
  ],
  customer: { name: 'Awa Zongo', whatsapp: '+22670000001', email: 'awa@test.bf' },
  notes: [],
  transitions: [
    { to_status: 'correction_requested', requires_comment: true, blocked_reason: null },
    {
      to_status: 'approved',
      requires_comment: false,
      blocked_reason: 'Validation après revue humaine (module de revue, jalon 7).',
    },
    { to_status: 'cancelled', requires_comment: true, blocked_reason: null },
  ],
  can_decide_changes: true,
  paid_fcfa: 0,
  balance_fcfa: 18000,
  payments: [],
  proofs: [
    {
      id: 'pf1',
      method: 'orange_money',
      amount_fcfa: 6312,
      image_path: null,
      status: 'pending',
      reject_reason: null,
      created_at: '2026-12-15T11:00:00Z',
    },
  ],
  can_review_proofs: true,
  quick_messages: ['Votre article part en impression.'],
  step_messages: [],
}
