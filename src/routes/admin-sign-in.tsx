import { createFileRoute, Link } from "@tanstack/react-router";
import { useEffect, useState } from "react";
import { ArrowLeft, Globe } from "lucide-react";
import { BrandLogo } from "@/components/brand-logo";
import { EmailSignInForm } from "@/components/email-sign-in-form";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { loginText, type LoginLanguage } from "@/lib/login-language";
import bg from "@/assets/login-bg.jpg";

export const Route = createFileRoute("/admin-sign-in")({
  head: () => ({
    meta: [
      { title: "Admin Sign In — VW Markets" },
      { name: "description", content: "Administrator access for VW Markets." },
      { property: "og:title", content: "Admin Sign In — VW Markets" },
      { property: "og:description", content: "Administrator access for VW Markets." },
      { property: "og:type", content: "website" },
      { name: "twitter:card", content: "summary" },
    ],
  }),
  component: AdminSignIn,
});

function AdminSignIn() {
  const [language, setLanguage] = useState<LoginLanguage>("en");

  useEffect(() => {
    const saved = window.localStorage.getItem("vw-login-language");
    if (saved === "en" || saved === "my") setLanguage(saved);
  }, []);

  function changeLanguage(value: string) {
    if (value !== "en" && value !== "my") return;
    setLanguage(value);
    window.localStorage.setItem("vw-login-language", value);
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
        <main className="flex flex-1 items-center justify-center px-3 pb-6 pt-2 sm:px-10 sm:py-8">
          <div className="w-full min-w-0 max-w-[520px]">
            <Link to="/" className="mb-3 inline-flex min-h-11 items-center gap-2 text-sm font-medium text-login-foreground hover:underline">
              <ArrowLeft className="size-4" /> {loginText(language, "Wallet sign in")}
            </Link>
            <div className="w-full rounded-2xl bg-card px-4 py-5 shadow-2xl sm:rounded-3xl sm:px-8 sm:py-8">
              <div className="mx-auto grid size-14 place-items-center rounded-full bg-background shadow-sm sm:size-20">
                <BrandLogo className="h-9 w-11 sm:h-12 sm:w-16" />
              </div>
              <EmailSignInForm language={language} />
            </div>
          </div>
        </main>
      </div>
    </div>
  );
}
