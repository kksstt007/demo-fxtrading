import { useState } from "react";
import { useNavigate } from "@tanstack/react-router";
import { Eye, EyeOff, LoaderCircle, Mail } from "lucide-react";
import { Button } from "@/components/ui/button";
import { supabase } from "@/integrations/supabase/client";
import { loginText, type LoginLanguage } from "@/lib/login-language";

export function EmailSignInForm({ language }: { language: LoginLanguage }) {
  const navigate = useNavigate();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [reset, setReset] = useState(false);
  const [show, setShow] = useState(false);
  const t = (text: string) => loginText(language, text);

  async function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = new FormData(event.currentTarget);
    setBusy(true);
    setError("");
    setNotice("");
    try {
      const email = String(form.get("email") || "").trim();
      if (reset) {
        const { error: resetError } = await supabase.auth.resetPasswordForEmail(email, {
          redirectTo: `${window.location.origin}/reset-password`,
        });
        if (resetError) throw resetError;
        setNotice("If an account exists, a password reset link has been sent. Please check your email.");
      } else {
        const { error: signInError } = await supabase.auth.signInWithPassword({
          email,
          password: String(form.get("password") || ""),
        });
        if (signInError) throw signInError;
        await navigate({ to: "/dashboard", replace: true });
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : "Unable to sign in. Please try again.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <>
      <h1 className="mt-4 text-center text-xl font-bold leading-snug text-foreground sm:text-2xl">
        {t(reset ? "Reset password" : "Administrator sign in")}
      </h1>
      <p className="mt-2 text-center text-sm text-muted-foreground sm:text-base">
        {t("Use your administrator email and password.")}
      </p>
      <form className="mt-5" aria-busy={busy} onSubmit={submit}>
        <fieldset disabled={busy} className="min-w-0 space-y-4">
          <div>
            <label htmlFor="admin-email" className="mb-2 block text-sm font-semibold text-foreground">{t("Email")}</label>
            <div className="flex h-12 items-center rounded-xl border border-border bg-background px-3 sm:h-14 sm:px-4">
              <input id="admin-email" name="email" required autoComplete="email" type="email" placeholder={t("Enter your email")} className="min-w-0 flex-1 bg-transparent text-base font-medium text-foreground outline-hidden placeholder:text-muted-foreground" />
              <Mail className="size-5 shrink-0 text-muted-foreground" />
            </div>
          </div>
          <div hidden={reset}>
            <label htmlFor="admin-password" className="mb-2 block text-sm font-semibold text-foreground">{t("Password")}</label>
            <div className="flex h-12 items-center rounded-xl border border-border bg-background px-3 sm:h-14 sm:px-4">
              <input id="admin-password" name="password" required={!reset} autoComplete="current-password" type={show ? "text" : "password"} placeholder={t("Enter your password")} className="min-w-0 flex-1 bg-transparent text-base font-medium text-foreground outline-hidden placeholder:text-muted-foreground" />
              <Button type="button" variant="ghost" size="icon" onClick={() => setShow(!show)} aria-label="Toggle password" className="shrink-0 text-muted-foreground">
                {show ? <EyeOff className="size-5" /> : <Eye className="size-5" />}
              </Button>
            </div>
          </div>
          <div className="flex justify-end">
            <Button type="button" variant="link" onClick={() => { setReset(!reset); setError(""); setNotice(""); }}>
              {t(reset ? "Back to Sign In" : "Reset password")}
            </Button>
          </div>
          {error && <p role="alert" className="break-words text-sm text-destructive">{error}</p>}
          {notice && <p role="status" className="break-words text-sm text-foreground">{notice}</p>}
          <Button type="submit" disabled={busy} aria-label={t(busy ? (reset ? "Sending…" : "Signing in…") : reset ? "Send reset link" : "Sign In")} className="min-h-12 w-full whitespace-normal rounded-full bg-primary px-4 py-3 text-base font-bold text-primary-foreground shadow-lg transition hover:opacity-90 sm:min-h-14">
            {busy && <LoaderCircle aria-hidden="true" className="size-5 shrink-0 animate-spin motion-reduce:animate-none" />}
            <span role={busy ? "status" : undefined}>{t(busy ? (reset ? "Sending…" : "Signing in…") : reset ? "Send reset link" : "Sign In")}</span>
          </Button>
        </fieldset>
      </form>
    </>
  );
}
