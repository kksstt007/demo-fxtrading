<!-- LOVABLE:BEGIN -->
> [!IMPORTANT]
> This project is connected to [Lovable](https://lovable.dev). Avoid rewriting
> published git history — force pushing, or rebasing/amending/squashing commits
> that are already pushed — as it rewrites history on Lovable's side and the
> user will likely lose their project history.
>
> Commits you push to the connected branch sync back to Lovable and show up in
> the editor, so keep the branch in a working state.
<!-- LOVABLE:END -->

## Account architecture
- Keep deposit presentation under the authenticated account layout and reuse account reads; never credit balances or present reference exchange rates as live payment quotes without a configured payment service.
- Metal charts use real Binance USDT perpetual candles when available and explicitly labeled Yahoo COMEX futures when the primary feed is blocked; optional ticker/depth/trade failures must not discard valid candles, and spot quotes must never be merged with a futures order book.
- Keep all existing and future application source, configuration, migrations, and app asset references in the project so Lovable Git sync includes them; uploaded/downloaded media use tracked `.asset.json` CDN pointers, while generated app images may be tracked directly. Never include private credentials, user-uploaded KYC documents, dependencies, or generated build output, because repository sync must remain portable and safe.
- Keep instrument metadata browser-safe and fetch actual Swissquote premium broker bid/ask through an authenticated server function with at most six concurrent requests; never synthesize prices, retain provider timestamps, and mark stale or closed quotes honestly. Public feed accessibility does not establish commercial redistribution rights.
- Store KYC documents in a private user-scoped storage bucket with immutable submitted files; read submission status through authenticated server functions and never equate submission with approval.
- Use the shared BrandLogo component for all brand marks so asset changes stay consistent without affecting surrounding layouts.
- Keep public login translations in a browser-safe dictionary so language selection cannot change authentication behavior or account-page presentation.
- Keep public account entry wallet-only through the `custom:app-oidc` Sign-In with Ethereum provider; automatic first sign-up and repeat sign-in stay in Lovable Cloud Auth so existing user IDs, profile triggers and RLS remain unchanged. Keep administrator email/password sign-in separate from the public wallet panel.
- Read private account data through authenticated server functions and TanStack Query loaders; keep browser auth operations on the generated client.
- Profile updates may change personal fields only, never balances, referral ownership or invite codes, to prevent user-controlled account data.
- Keep invitation validation in a shared browser-safe module with rule tests; the signup database trigger remains the authoritative validator.
- Keep desktop account navigation in a dedicated sidebar and switch it with mobile bottom navigation at the same breakpoint; the account data and actions stay shared to avoid divergent behavior.
- Admin access is decided by the user_roles table via has_role checked in a server function; never by client state or email in browser code.
- Trade deductions, default-loss expiry settlement and audited admin corrections run in locked database transactions; payout deltas prevent duplicate credits and admin-managed outcomes are disclosed, never portrayed as market-derived executions.

- Keep trade progress and results in TradeStatusDialog, reading server-confirmed settlements; quote references are informational and must not be presented as execution prices.
- Use protected per-trader mode RPCs for Trade Control; changes affect active and future orders, never completed results.

- Keep auth form pending indicators tied to their existing request state and disable the form fieldset while pending, so progress stays accurate and in-flight inputs cannot change.
