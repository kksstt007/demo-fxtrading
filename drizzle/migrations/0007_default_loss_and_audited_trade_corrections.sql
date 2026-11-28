ALTER TABLE public.trade_orders ALTER COLUMN outcome SET DEFAULT 'loss';
UPDATE public.trade_orders SET outcome='loss' WHERE outcome IS NULL;
CREATE TABLE public.trade_outcome_audit (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 trade_id uuid NOT NULL REFERENCES public.trade_orders(id) ON DELETE CASCADE,
 admin_id uuid NOT NULL,
 previous_outcome text,
 new_outcome text NOT NULL CHECK (new_outcome IN ('win','loss')),
 previous_payout numeric(14,2) NOT NULL,
 new_payout numeric(14,2) NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.trade_outcome_audit TO authenticated;
GRANT ALL ON public.trade_outcome_audit TO service_role;
ALTER TABLE public.trade_outcome_audit ENABLE ROW LEVEL SECURITY;
CREATE POLICY "admin read trade corrections" ON public.trade_outcome_audit FOR SELECT TO authenticated USING (public.has_role(auth.uid(),'admin'));
CREATE OR REPLACE FUNCTION public.set_trade_outcome(_id uuid,_outcome text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE o public.trade_orders; paid numeric; delta numeric; b numeric;
BEGIN
 IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(),'admin') THEN RAISE EXCEPTION 'Forbidden'; END IF;
 IF _outcome IS NULL OR _outcome NOT IN ('win','loss') THEN RAISE EXCEPTION 'Invalid outcome'; END IF;
 SELECT * INTO o FROM public.trade_orders WHERE id=_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Trade not found'; END IF;
 IF o.outcome=_outcome THEN
  PERFORM public.settle_trade_internal(_id);
  RETURN;
 END IF;
 paid := CASE WHEN _outcome='win' THEN o.amount+round(o.amount*o.profit_rate/100,2) ELSE 0 END;
 IF o.status<>'pending' THEN
  delta := paid-o.payout;
  SELECT balance INTO b FROM public.profiles WHERE id=o.user_id FOR UPDATE;
  IF NOT FOUND OR b IS NULL OR b+delta<0 THEN RAISE EXCEPTION 'Insufficient balance to reverse payout'; END IF;
  UPDATE public.profiles SET balance=balance+delta WHERE id=o.user_id;
  UPDATE public.trade_orders SET outcome=_outcome,status=CASE WHEN _outcome='win' THEN 'won' ELSE 'lost' END,payout=paid,decided_by=auth.uid(),decided_at=clock_timestamp(),settled_at=clock_timestamp() WHERE id=_id;
 ELSE
  UPDATE public.trade_orders SET outcome=_outcome,decided_by=auth.uid(),decided_at=clock_timestamp() WHERE id=_id;
  PERFORM public.settle_trade_internal(_id);
 END IF;
 INSERT INTO public.trade_outcome_audit(trade_id,admin_id,previous_outcome,new_outcome,previous_payout,new_payout)
 SELECT _id,auth.uid(),o.outcome,_outcome,o.payout,t.payout FROM public.trade_orders t WHERE t.id=_id;
END $$;
REVOKE ALL ON FUNCTION public.set_trade_outcome(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.set_trade_outcome(uuid,text) TO authenticated;