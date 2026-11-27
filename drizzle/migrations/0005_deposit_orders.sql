CREATE TABLE public.deposit_orders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  amount_usd numeric(14,2) NOT NULL CHECK (amount_usd > 0),
  currency text NOT NULL CHECK (currency IN ('USD','MMK')),
  method text NOT NULL,
  amount_paid numeric(18,2) NOT NULL CHECK (amount_paid > 0),
  payer_name text NOT NULL CHECK (length(payer_name) BETWEEN 1 AND 100),
  payer_account text NOT NULL CHECK (length(payer_account) BETWEEN 1 AND 200),
  reference text NOT NULL CHECK (length(reference) BETWEEN 1 AND 200),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected')),
  admin_note text,
  reviewed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT deposit_method_matches CHECK (
    (currency='USD' AND method IN ('USDT-TRC20','USDT-ERC20','USDT-BEP20','BTC','ETH')) OR
    (currency='MMK' AND method IN ('KBZPay','KBZ Bank','AYA Pay','AYA Bank','CB Pay','CB Bank','Wave Money','A Bank','Yoma Bank','UAB Pay'))
  )
);
GRANT SELECT, INSERT ON public.deposit_orders TO authenticated;
GRANT ALL ON public.deposit_orders TO service_role;
ALTER TABLE public.deposit_orders ENABLE ROW LEVEL SECURITY;
CREATE POLICY "read own deposits" ON public.deposit_orders FOR SELECT TO authenticated USING (user_id = auth.uid());
CREATE POLICY "admin read deposits" ON public.deposit_orders FOR SELECT TO authenticated USING (public.has_role(auth.uid(),'admin'));
CREATE POLICY "submit own deposit" ON public.deposit_orders FOR INSERT TO authenticated WITH CHECK (user_id = auth.uid() AND status='pending' AND admin_note IS NULL AND reviewed_at IS NULL);
CREATE POLICY "admin read profiles" ON public.profiles FOR SELECT TO authenticated USING (public.has_role(auth.uid(),'admin'));
CREATE INDEX deposit_orders_status_idx ON public.deposit_orders(status, created_at DESC);
CREATE OR REPLACE FUNCTION public.review_deposit(_id uuid, _approve boolean, _note text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE o public.deposit_orders;
BEGIN
  IF NOT public.has_role(auth.uid(),'admin') THEN RAISE EXCEPTION 'Forbidden'; END IF;
  SELECT * INTO o FROM public.deposit_orders WHERE id=_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Order not found'; END IF;
  IF o.status <> 'pending' THEN RAISE EXCEPTION 'Order already reviewed'; END IF;
  UPDATE public.deposit_orders SET status = CASE WHEN _approve THEN 'approved' ELSE 'rejected' END, admin_note=_note, reviewed_at=now() WHERE id=_id;
  IF _approve THEN UPDATE public.profiles SET balance = balance + o.amount_usd WHERE id=o.user_id; END IF;
END $$;
REVOKE ALL ON FUNCTION public.review_deposit(uuid,boolean,text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.review_deposit(uuid,boolean,text) TO authenticated;