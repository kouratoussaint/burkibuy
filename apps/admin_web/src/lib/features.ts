import { useQuery } from "@tanstack/react-query";
import { supabase } from "./supabase";

/**
 * Personnalisation (éditeur, modèles, zones, 3D) : en pause depuis la réorientation boutique (D20, 15/12/2026).
 * Réglage public `features.personalization` ; faux par défaut et en cas d'erreur, comme sur Android.
 */
export async function fetchPersonalizationEnabled(): Promise<boolean> {
  const { data, error } = await supabase
    .from("app_settings")
    .select("value")
    .eq("key", "features.personalization")
    .maybeSingle();
  if (error) return false;
  return data?.value === true;
}

export function usePersonalizationEnabled(): boolean {
  const q = useQuery({
    queryKey: ["features", "personalization"],
    queryFn: fetchPersonalizationEnabled,
    staleTime: 5 * 60_000,
  });
  return q.data ?? false;
}
