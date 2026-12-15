import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { TestDataPage } from "./TestDataPage";

const permissions = new Set<string>();
vi.mock("../../app/session-context", () => ({
  useSession: () => ({
    permissions,
    session: null,
    loading: false,
    permissionsLoading: false,
    signOut: vi.fn(),
  }),
}));
const api = vi.hoisted(() => ({ getSummary: vi.fn(), purge: vi.fn() }));
vi.mock("./testDataApi", async (orig) => ({
  ...(await orig<typeof import("./testDataApi")>()),
  ...api,
}));

function renderPage() {
  const client = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  return render(
    <QueryClientProvider client={client}>
      <TestDataPage />
    </QueryClientProvider>,
  );
}

describe("Données de test", () => {
  beforeEach(() => {
    permissions.clear();
    vi.clearAllMocks();
    api.getSummary.mockResolvedValue({
      products: 20,
      photos: 154,
      categories: 4,
      orders: 2,
      reviews: 1,
    });
    api.purge.mockResolvedValue({
      orders: 2,
      reviews: 1,
      products: 20,
      categories: 4,
      kept_categories: 0,
      media_paths: [],
      photosLeft: 0,
    });
  });

  it("réservé à settings.manage", () => {
    renderPage();
    expect(screen.getByRole("status")).toHaveTextContent("paramètres");
    expect(api.getSummary).not.toHaveBeenCalled();
  });

  it("articles cochés : commandes cochées d’office ; confirmation avant effacement", async () => {
    permissions.add("settings.manage");
    renderPage();
    expect(
      await screen.findByText(/20 articles, 154 photos/),
    ).toBeInTheDocument();
    const erase = screen.getByRole("button", { name: "Effacer la sélection" });
    expect(erase).toBeDisabled();
    fireEvent.click(
      screen.getByRole("checkbox", { name: /Articles et photos/ }),
    );
    const orders = screen.getByRole("checkbox", {
      name: /Commandes/,
    }) as HTMLInputElement;
    expect(orders.checked).toBe(true);
    expect(orders.disabled).toBe(true);
    fireEvent.click(erase);
    expect(api.purge).not.toHaveBeenCalled();
    fireEvent.click(
      screen.getByRole("button", { name: "Confirmer l’effacement définitif" }),
    );
    await waitFor(() =>
      expect(api.purge).toHaveBeenCalledWith({
        orders: true,
        reviews: false,
        products: true,
        categories: false,
      }),
    );
    expect(
      await screen.findByText(/Effacé : 20 articles, 2 commandes/),
    ).toBeInTheDocument();
  });

  it("seulement les avis", async () => {
    permissions.add("settings.manage");
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: /Avis/ }));
    fireEvent.click(
      screen.getByRole("button", { name: "Effacer la sélection" }),
    );
    fireEvent.click(
      screen.getByRole("button", { name: "Confirmer l’effacement définitif" }),
    );
    await waitFor(() =>
      expect(api.purge).toHaveBeenCalledWith({
        orders: false,
        reviews: true,
        products: false,
        categories: false,
      }),
    );
  });
});
