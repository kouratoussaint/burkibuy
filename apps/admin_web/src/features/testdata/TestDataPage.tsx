import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useState } from "react";
import { useSession } from "../../app/session-context";
import {
  getSummary,
  purge,
  type PurgeChoice,
  type PurgeResult,
} from "./testDataApi";

const none: PurgeChoice = {
  orders: false,
  reviews: false,
  products: false,
  categories: false,
};

function plural(n: number, one: string, many: string) {
  return `${n} ${n > 1 ? many : one}`;
}

/** Administration → Données de test : choisir ce qu'on efface parmi les données de démonstration. */
export function TestDataPage() {
  const { permissions } = useSession();
  const queryClient = useQueryClient();
  const allowed = permissions.has("settings.manage");
  const summary = useQuery({
    queryKey: ["test-data"],
    queryFn: getSummary,
    enabled: allowed,
  });
  const [choice, setChoice] = useState<PurgeChoice>(none);
  const [confirming, setConfirming] = useState(false);
  const [result, setResult] = useState<PurgeResult | null>(null);
  const run = useMutation({
    mutationFn: () => purge(choice),
    onSuccess: (r) => {
      setResult(r);
      setChoice(none);
      setConfirming(false);
      return queryClient.invalidateQueries();
    },
  });

  if (!allowed) {
    return (
      <p className="mm-banner mm-banner--info" role="status">
        Cette page demande la permission « Modifier les paramètres de la
        plateforme ».
      </p>
    );
  }
  const s = summary.data;
  // Les articles commandés ne peuvent pas partir sans leurs commandes.
  const ordersLocked = choice.products && (s?.orders ?? 0) > 0;
  const toggle = (key: keyof PurgeChoice, on: boolean) => {
    setConfirming(false);
    setResult(null);
    setChoice((c) => ({
      ...c,
      [key]: on,
      ...(key === "products" && on && (s?.orders ?? 0) > 0
        ? { orders: true }
        : {}),
    }));
  };
  const any =
    choice.orders || choice.reviews || choice.products || choice.categories;
  const rows: {
    key: keyof PurgeChoice;
    label: string;
    detail: string;
    disabled?: boolean;
  }[] = s
    ? [
        {
          key: "orders",
          label: "Commandes",
          detail: `${plural(s.orders, "commande contenant", "commandes contenant")} des articles de test, avec leur suivi et leurs notifications`,
          disabled: ordersLocked,
        },
        {
          key: "reviews",
          label: "Avis",
          detail: `${plural(s.reviews, "avis", "avis")} sur des articles de test`,
        },
        {
          key: "products",
          label: "Articles et photos",
          detail: `${plural(s.products, "article", "articles")}, ${plural(s.photos, "photo", "photos")}, leurs variantes et leur stock`,
        },
        {
          key: "categories",
          label: "Catégories",
          detail: `${plural(s.categories, "catégorie", "catégories")} de test (gardées tant qu’elles contiennent des articles)`,
        },
      ]
    : [];

  return (
    <section className="mm-stack">
      <header className="mm-page-header">
        <h1>Données de test</h1>
      </header>
      <p className="mm-muted">
        Données de démonstration ajoutées pour essayer l’application. Les
        articles, commandes et catégories réels ne sont jamais effacés.
      </p>
      {summary.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {summary.error.message}
        </p>
      )}
      {result && (
        <p className="mm-banner mm-banner--success" role="status">
          Effacé : {plural(result.products, "article", "articles")},{" "}
          {plural(result.orders, "commande", "commandes")},{" "}
          {plural(result.reviews, "avis", "avis")},{" "}
          {plural(result.categories, "catégorie", "catégories")}.
          {result.kept_categories > 0 &&
            ` ${plural(result.kept_categories, "catégorie gardée", "catégories gardées")} (elles contiennent encore des articles).`}
          {result.photosLeft > 0 &&
            ` ${plural(result.photosLeft, "photo n’a", "photos n’ont")} pas pu être retirée(s) du stockage.`}
        </p>
      )}
      {run.isError && (
        <p className="mm-banner mm-banner--error" role="alert">
          {run.error.message}
        </p>
      )}
      <div className="mm-tile mm-stack">
        <h2>Choisir ce qu’on efface</h2>
        {s && s.products + s.categories + s.orders + s.reviews === 0 && (
          <p>Aucune donnée de test.</p>
        )}
        {rows.map((r) => (
          <label key={r.key} className="mm-checkbox">
            <input
              type="checkbox"
              checked={choice[r.key]}
              disabled={r.disabled || run.isPending}
              onChange={(e) => toggle(r.key, e.target.checked)}
            />
            <span>
              <strong>{r.label}</strong>{" "}
              <small className="mm-muted">— {r.detail}</small>
            </span>
          </label>
        ))}
        {ordersLocked && (
          <p className="mm-muted">
            Les commandes sont cochées d’office : des articles de test y
            figurent.
          </p>
        )}
        <div className="mm-row">
          {confirming ? (
            <>
              <button
                type="button"
                className="mm-button mm-button--danger"
                disabled={run.isPending}
                onClick={() => run.mutate()}
              >
                {run.isPending
                  ? "Effacement…"
                  : "Confirmer l’effacement définitif"}
              </button>
              <button
                type="button"
                className="mm-button mm-button--ghost"
                onClick={() => setConfirming(false)}
              >
                Retour
              </button>
            </>
          ) : (
            <button
              type="button"
              className="mm-button mm-button--danger"
              disabled={!any}
              onClick={() => setConfirming(true)}
            >
              Effacer la sélection
            </button>
          )}
        </div>
      </div>
    </section>
  );
}
