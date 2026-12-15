import { Navigate } from "react-router";
import { usePersonalizationEnabled } from "../lib/features";
import { visibleNavItems } from "./navigation";
import { useSession } from "./session-context";

/** Page d'accueil de l'admin : le premier module disponible pour ce compte (le tableau de bord arrive plus tard). */
export function HomeRedirect() {
  const { permissions } = useSession();
  const first = visibleNavItems(permissions, {
    personalization: usePersonalizationEnabled(),
  })[0];
  if (!first)
    return (
      <p className="mm-banner mm-banner--info">
        Aucun module n’est encore disponible pour ce compte.
      </p>
    );
  return <Navigate to={first.path} replace />;
}
