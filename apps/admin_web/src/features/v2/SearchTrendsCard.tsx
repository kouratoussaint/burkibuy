import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { dateTime } from '../../ui/format'
import { fetchSearchTrends, setSearchTermHidden } from './v2Api'

/**
 * Recherches tendance (lot S1, M3) : les mots que l'accueil peut proposer (3 appareils au moins sur 7 jours, seuls les
 * mots qui trouvent un article comptent), avec « Masquer ce mot ».
 */
export function SearchTrendsCard() {
  const queryClient = useQueryClient()
  const trends = useQuery({ queryKey: ['search-trends'], queryFn: fetchSearchTrends })
  const toggle = useMutation({
    mutationFn: (v: { term: string; hidden: boolean }) => setSearchTermHidden(v.term, v.hidden),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['search-trends'] }),
  })
  const error = trends.error ?? toggle.error
  return (
    <section className="mm-card mm-stack" aria-labelledby="trends-title">
      <h2 id="trends-title">Recherches tendance</h2>
      <p className="mm-muted">
        Mots cherchés ces 7 derniers jours. Un mot n’est compté que s’il trouve un article en ligne, une fois par appareil
        et par jour ; l’accueil le propose à partir de 3 appareils. Masquez un mot pour qu’il n’apparaisse plus.
      </p>
      {error && (
        <p className="mm-banner mm-banner--error" role="alert">
          {error.message}
        </p>
      )}
      {trends.data && trends.data.terms.length === 0 && <p className="mm-muted">Aucune recherche ces 7 derniers jours.</p>}
      {trends.data && trends.data.terms.length > 0 && (
        <ul className="st-list">
          {trends.data.terms.map((t) => (
            <li key={t.term}>
              <span className="st-term">{t.term}</span>
              <small className="mm-muted">
                {t.hits} appareil{t.hits > 1 ? 's' : ''}
                {t.shown ? ' · proposé sur l’accueil' : ''}
              </small>
              <button
                type="button"
                className="mm-button mm-button--secondary"
                disabled={toggle.isPending}
                onClick={() => toggle.mutate({ term: t.term, hidden: true })}
              >
                Masquer ce mot
              </button>
            </li>
          ))}
        </ul>
      )}
      {trends.data && trends.data.hidden.length > 0 && (
        <>
          <h3>Mots masqués</h3>
          <ul className="st-list">
            {trends.data.hidden.map((h) => (
              <li key={h.term}>
                <span className="st-term">{h.term}</span>
                <small className="mm-muted">
                  Masqué le {dateTime(h.hidden_at)}
                  {h.hidden_by && ` par ${h.hidden_by}`}
                </small>
                <button
                  type="button"
                  className="mm-button mm-button--secondary"
                  disabled={toggle.isPending}
                  onClick={() => toggle.mutate({ term: h.term, hidden: false })}
                >
                  Afficher à nouveau
                </button>
              </li>
            ))}
          </ul>
        </>
      )}
    </section>
  )
}
