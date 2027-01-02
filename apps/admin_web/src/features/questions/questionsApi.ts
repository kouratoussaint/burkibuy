import { rpc } from '../../site/api'

export interface Question {
  id: string
  question: string
  author: string
  created_at: string
  answer: string | null
  answered_at: string | null
  answer_by: string | null
}
export interface ProductQuestions {
  enabled: boolean
  count: number
  mine: Question[]
  items: Question[]
}
export interface InboxQuestion extends Question {
  product_id: string
  product: string
  thumb: string | null
  status: 'visible' | 'hidden'
  hidden_reason: string | null
  reported_at: string | null
  shop: string
}
export type QuestionFilter = 'todo' | 'answered' | 'reported' | 'hidden' | 'all'
export interface Inbox {
  enabled: boolean
  counts: Record<QuestionFilter, number>
  items: InboxQuestion[]
}
export const getQuestions = (id: string, limit = 3) => rpc<ProductQuestions | null>('product_questions_list', { p_product_id: id, p_limit: limit })
export const askQuestion = (id: string, text: string) => rpc('ask_question', { p_product_id: id, p_question: text })
export const deleteQuestion = (id: string) => rpc('delete_my_question', { p_id: id })
export const getInbox = (team: boolean, filter: QuestionFilter) => rpc<Inbox>(team ? 'admin_list_questions' : 'my_shop_questions', { p_filter: filter, p_limit: 100 })
/** Texte vide : la réponse est retirée. */
export const answerQuestion = (id: string, text: string) => rpc('answer_question', { p_id: id, p_answer: text })
export const reportQuestion = (id: string) => rpc('report_question', { p_id: id })
export const setQuestionVisible = (id: string, visible: boolean, reason?: string) => rpc('admin_set_question_visibility', { p_id: id, p_visible: visible, p_reason: reason ?? null })
