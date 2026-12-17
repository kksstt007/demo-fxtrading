import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import type { ReactNode } from "react";

const auth = vi.hoisted(() => ({
  getUser: vi.fn(),
  signInWithOAuth: vi.fn(),
  navigate: vi.fn(),
}));

vi.mock("@/integrations/supabase/client", () => ({ supabase: { auth } }));
vi.mock("@tanstack/react-router", async importOriginal => {
  const actual = await importOriginal<typeof import("@tanstack/react-router")>();
  return {
    ...actual,
    useNavigate: () => auth.navigate,
    Link: ({ children }: { children: ReactNode }) => <span>{children}</span>,
  };
});

import { Route } from "@/routes/index";

describe("Wallet account entry", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    window.localStorage.clear();
    auth.getUser.mockResolvedValue({ data: { user: null } });
  });

  it("requires the configured wallet provider and prevents duplicate connections while pending", async () => {
    let finish!: (value: { error: Error }) => void;
    auth.signInWithOAuth.mockImplementation(() => new Promise(resolve => { finish = resolve; }));
    const Page = Route.options.component;
    if (!Page) throw new Error("Wallet entry page is missing");
    render(<Page />);
    fireEvent.click(screen.getByRole("button", { name: "Connect Wallet" }));
    expect(screen.getByRole("button", { name: "Connecting wallet…" })).toBeDisabled();
    expect(screen.getByRole("status")).toHaveTextContent("Connecting wallet…");
    expect(auth.signInWithOAuth).toHaveBeenCalledWith({
      provider: "custom:app-oidc",
      options: { redirectTo: window.location.origin, scopes: "openid profile" },
    });
    fireEvent.click(screen.getByRole("button", { name: "Connecting wallet…" }));
    expect(auth.signInWithOAuth).toHaveBeenCalledTimes(1);
    finish({ error: new Error("Wallet confirmation cancelled") });
    await waitFor(() => expect(screen.getByRole("button", { name: "Connect Wallet" })).toBeEnabled());
    expect(screen.getByRole("alert")).toHaveTextContent("Wallet confirmation cancelled");
    expect(auth.navigate).not.toHaveBeenCalled();
  });
});