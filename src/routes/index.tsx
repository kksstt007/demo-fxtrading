import { createFileRoute, Link, useNavigate } from "@tanstack/react-router";
import { useEffect, useState } from "react";
import { Globe, LoaderCircle, ShieldCheck, Wallet } from "lucide-react";
import { Button } from "@/components/ui/button";
import { supabase } from "@/integrations/supabase/client";
import { BrandLogo } from "@/components/brand-logo";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { loginText, type LoginLanguage } from "@/lib/login-language";
import bg from "@/assets/login-bg.jpg";

export const Route = createFileRoute("/")({
  head: () => ({
    meta: [
      { title: "Wallet Sign In — VW Markets" },
      { name: "description", content: "Connect your wallet to open or create your VW Markets account." },
      { property: "og:title", content: "Wallet Sign In — VW Markets" },
      { property: "og:description", content: "Connect your wallet to open or create your VW Markets account." },
      { property: "og:type", content: "website" },
      { name: "twitter:card", content: "summary_large_image" },
    ],
  }),
  component: Index,
});

function Index() {
  const navigate = useNavigate();
  const [language, setLanguage] = useState<LoginLanguage>("en");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const t = (text: string) => loginText(language, text);

  useEffect(() => {
    const saved = window.localStorage.getItem("vw-login-language");
    if (saved === "en" || saved === "my") setLanguage(saved);
  }, []);

  useEffect(() => {
    let active = true;
    void supabase.auth.getUser().then(({ data }) => {
      if (active && data.user) void navigate({ to: "/dashboard", replace: true });
    });
    return () => { active = false; };
  }, [navigate]);

  function changeLanguage(value: string) {
    if (value !== "en" && value !== "my") return;
    setLanguage(value);
    window.localStorage.setItem("vw-login-language", value);
  }

  async function connectWallet() {
    setBusy(true);
    setError("");
    try {
      const { error: signInError } = await supabase.auth.signInWithOAuth({
        provider: "custom:app-oidc",
        options: { redirectTo: window.location.origin, scopes: "openid profile" },
      });
      if (signInError) throw signInError;
    } catch (err) {
      setError(err instanceof Error ? err.message : t("Unable to connect your wallet. Please try again."));
      setBusy(false);
    }
  }

  return (
    <div className="relative min-h-dvh w-full bg-background">
      <img src={bg} alt="" fetchPriority="high" width={1920} height={1088} className="fixed inset-0 h-full w-full object-cover" />
      <div className="relative flex min-h-dvh flex-col" lang={language}>
        <header className="mx-auto grid w-full max-w-[1640px] grid-cols-[minmax(0,1fr)_auto] items-center gap-2 px-4 py-3 text-login-foreground sm:px-10 lg:px-[7%]">
          <div className="flex min-w-0 items-center gap-2">
            <BrandLogo className="h-9 w-14 shrink-0 sm:h-10 sm:w-16" />
            <span className="text-base font-bold leading-tight sm:text-lg">VW<span className="block text-xs font-normal">Markets</span></span>
          </div>
          <Select value={language} onValueChange={changeLanguage}>
            <SelectTrigger aria-label="Language" className="w-auto shrink-0 gap-2 border-none text-login-foreground shadow-none"><Globe className="size-4" /><SelectValue /></SelectTrigger>
            <SelectContent align="end"><SelectItem value="en">English</SelectItem><SelectItem value="my">မြန်မာ</SelectItem></SelectContent>
          </Select>
        </header>

        <main className="flex flex-1 items-center justify-center px-3 pb-6 pt-2 sm:px-10 sm:py-8 lg:justify-end lg:px-0 lg:pr-[16%]">
          <div className="w-full min-w-0 max-w-[480px] rounded-2xl bg-card px-4 py-6 shadow-2xl sm:rounded-3xl sm:px-8 sm:py-9">
            <div className="mx-auto grid size-16 place-items-center rounded-full bg-primary/10 text-primary sm:size-20">
              <Wallet className="size-8 sm:size-10" aria-hidden="true" />
            </div>
            <h1 className="mt-5 text-center text-2xl font-bold leading-snug text-foreground sm:text-3xl">{t("Welcome to VW Markets")}</h1>
            <p className="mx-auto mt-3 max-w-sm break-words text-center text-sm leading-6 text-muted-foreground sm:text-base">
              {t("Connect your wallet. A new account is created automatically on your first visit.")}
            </p>

            <div className="mt-6 rounded-xl border border-border bg-background p-4">
              <div className="flex items-start gap-3">
                <ShieldCheck className="mt-0.5 size-5 shrink-0 text-primary" aria-hidden="true" />
                <p className="min-w-0 break-words text-sm leading-6 text-foreground">
                  {t("Your wallet is your account. Returning with the same wallet opens the same account.")}
                </p>
              </div>
            </div>

            {error && <p role="alert" className="mt-4 break-words text-sm text-destructive">{error}</p>}

            <Button
              type="button"
              onClick={connectWallet}
              disabled={busy}
              aria-label={t(busy ? "Connecting wallet…" : "Connect Wallet")}
              className="mt-6 min-h-13 w-full whitespace-normal rounded-full bg-primary px-4 py-3 text-base font-bold text-primary-foreground shadow-lg transition hover:opacity-90 sm:min-h-14"
            >
              {busy ? <LoaderCircle className="size-5 shrink-0 animate-spin motion-reduce:animate-none" aria-hidden="true" /> : <Wallet className="size-5 shrink-0" aria-hidden="true" />}
              <span role={busy ? "status" : undefined}>{t(busy ? "Connecting wallet…" : "Connect Wallet")}</span>
            </Button>

            <p className="mt-5 text-center text-xs leading-5 text-muted-foreground">
              {t("Wallet confirmation is required. Never share your recovery phrase or private key.")}
            </p>
            <div className="mt-5 border-t border-border pt-4 text-center">
              <Link to="/admin-sign-in" className="inline-flex min-h-11 items-center text-xs font-medium text-muted-foreground underline-offset-4 hover:underline">
                {t("Admin access")}
              </Link>
            </div>
          </div>
        </main>
      </div>
    </div>
  );
}
