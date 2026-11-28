import { useEffect, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useServerFn } from "@tanstack/react-start";
import { Check, X } from "lucide-react";
import { Button } from "@/components/ui/button";
import { getAdminTrades, setTradeOutcome } from "@/lib/trade.functions";
import { cn } from "@/lib/utils";

export function TradeAdmin() {
  const queryClient = useQueryClient();
  const list = useServerFn(getAdminTrades);
  const decide = useServerFn(setTradeOutcome);
  const [filter, setFilter] = useState("pending");
  const [now, setNow] = useState(0);
  useEffect(() => {
    setNow(Date.now());
    const timer = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(timer);
  }, []);
  const { data, isPending, error } = useQuery({ queryKey: ["admin-trades"], queryFn: () => list(), refetchInterval: 3000 });
  const mutation = useMutation({
    mutationFn: (input: { id: string; outcome: "win" | "loss" }) => decide({ data: input }),
    onSuccess: async () => { await Promise.all([queryClient.invalidateQueries({ queryKey: ["admin-trades"] }), queryClient.invalidateQueries({ queryKey: ["my-trades"] }), queryClient.invalidateQueries({ queryKey: ["my-account"] })]); },
  });
  const rows = (data ?? []).filter(t => filter === "all" || t.status === filter);
  return <div className="space-y-4">
    <p className="text-sm text-muted-foreground">Default result: Loss at expiry. Administrator corrections adjust the returned funds and are recorded.</p>
    <div className="flex flex-wrap gap-2">{["pending", "won", "lost", "all"].map(f => <Button key={f} size="sm" variant={filter === f ? "default" : "outline"} aria-pressed={filter === f} onClick={() => setFilter(f)} className="capitalize">{f}</Button>)}</div>
    {isPending && <p role="status" className="text-sm text-muted-foreground">Loading trades…</p>}
    {(error || mutation.error) && <p role="alert" className="text-sm text-destructive">{(error ?? mutation.error)?.message}</p>}
    {!isPending && rows.length === 0 && <p className="text-sm text-muted-foreground">No trades.</p>}
    <div className="grid gap-3 xl:grid-cols-2">{rows.map(t => {
      const remaining = Math.max(0, Math.ceil((new Date(t.expires_at).getTime() - now) / 1000));
      const profit = Math.round(Number(t.amount) * t.profit_rate) / 100;
      return <article key={t.id} className="rounded-lg border border-border bg-background p-4 text-sm">
        <div className="flex items-start justify-between gap-3"><div className="min-w-0"><p className="font-semibold">{t.symbol} · <span className="capitalize">{t.side}</span></p><p className="mt-1 break-all text-xs text-muted-foreground">{[t.first_name, t.last_name].filter(Boolean).join(" ")} · {t.email}</p></div><span className={cn("capitalize", t.status === "won" ? "text-market-up" : t.status === "lost" ? "text-market-down" : "text-muted-foreground")}>{t.status}</span></div>
        <dl className="mt-4 grid grid-cols-[auto_minmax(0,1fr)] gap-x-4 gap-y-2 text-xs"><dt className="text-muted-foreground">Stake</dt><dd className="text-right">{Number(t.amount).toFixed(2)} USD</dd><dt className="text-muted-foreground">Duration / return</dt><dd className="text-right">{t.duration}s / {t.profit_rate}%</dd><dt className="text-muted-foreground">Win profit</dt><dd className="text-right text-market-up">+{profit.toFixed(2)} USD</dd><dt className="text-muted-foreground">Loss</dt><dd className="text-right text-market-down">−{Number(t.amount).toFixed(2)} USD</dd><dt className="text-muted-foreground">Expires</dt><dd className="text-right">{new Date(t.expires_at).toLocaleString()}</dd><dt className="text-muted-foreground">Result</dt><dd className="text-right">{t.status === "pending" ? `${remaining > 0 ? `${remaining}s remaining` : "Expired"} · ${t.outcome ?? "Not selected"}` : `${t.status} · Returned ${Number(t.payout).toFixed(2)} USD`}</dd></dl>
        <div className="mt-4 flex gap-2">{(["win", "loss"] as const).map(outcome => <Button key={outcome} size="sm" variant={outcome === "win" ? "default" : "destructive"} className="flex-1" disabled={mutation.isPending || (t.status !== "pending" && t.outcome === outcome)} onClick={() => { if (window.confirm(`Set ${t.symbol} ${t.side} (${Number(t.amount).toFixed(2)} USD) to ${outcome}? ${remaining > 0 ? "Settles after expiry." : "This immediately adjusts the returned funds."}`)) mutation.mutate({ id: t.id, outcome }); }}>{outcome === "win" ? <Check /> : <X />}{outcome === "win" ? "Set Win" : "Set Loss"}</Button>)}</div>
      </article>;
    })}</div>
  </div>;
}