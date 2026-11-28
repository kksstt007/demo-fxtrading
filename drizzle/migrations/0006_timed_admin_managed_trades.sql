CREATE TABLE public.trade_orders (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
 request_id uuid NOT NULL,
 symbol text NOT NULL CHECK (symbol IN ('EURUSD','GBPUSD','USDJPY','USDCHF','AUDUSD','USDCAD','NZDUSD','XAUUSD','XAGUSD')),
 side text NOT NULL CHECK (side IN ('long','short')),
 amount numeric(14,2) NOT NULL CHECK (amount >= 1),
 duration integer NOT NULL CHECK (duration IN (60,120,180,300)),
 profit_rate integer NOT NULL,
 status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','won','lost')),
 outcome text CHECK (outcome IN ('win','loss')),
 payout numeric(14,2) NOT NULL DEFAULT 0,
 decided_by uuid,
 decided_at timestamptz,
 settled_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT now(),
 expires_at timestamptz NOT NULL,
 UNIQUE (user_id,request_id),
 CHECK (profit_rate = CASE duration WHEN 60 THEN 15 WHEN 120 THEN 20 WHEN 180 THEN 25 WHEN 300 THEN 30 END)
);
GRANT SELECT (id,user_id,symbol,side,amount,duration,profit_rate,status,payout,created_at,expires_at,settled_at) ON public.trade_orders TO authenticated;
GRANT ALL ON public.trade_orders TO service_role;
ALTER TABLE public.trade_orders ENABLE ROW LEVEL SECURITY;
CREATE POLICY "read own trade orders" ON public.trade_orders FOR SELECT TO authenticated USING (user_id=auth.uid());
CREATE INDEX trade_orders_pending_idx ON public.trade_orders(user_id,expires_at) WHERE status='pending';
CREATE OR REPLACE FUNCTION public.place_trade(_symbol text,_side text,_amount numeric,_duration integer,_request_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE b numeric; existing public.trade_orders; new_id uuid; r integer;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
 IF _symbol IS NULL OR _symbol NOT IN ('EURUSD','GBPUSD','USDJPY','USDCHF','AUDUSD','USDCAD','NZDUSD','XAUUSD','XAGUSD') OR _side IS NULL OR _side NOT IN ('long','short') THEN RAISE EXCEPTION 'Invalid trade'; END IF;
 IF _amount IS NULL OR _amount::text IN ('NaN','Infinity','-Infinity') OR _amount < 1 OR _amount > 999999999999.99 OR _amount <> round(_amount,2) OR _request_id IS NULL THEN RAISE EXCEPTION 'Invalid amount'; END IF;
 r := CASE _duration WHEN 60 THEN 15 WHEN 120 THEN 20 WHEN 180 THEN 25 WHEN 300 THEN 30 END;
 IF r IS NULL THEN RAISE EXCEPTION 'Invalid duration'; END IF;
 SELECT balance INTO b FROM public.profiles WHERE id=auth.uid() FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Account not found'; END IF;
 SELECT * INTO existing FROM public.trade_orders WHERE user_id=auth.uid() AND request_id=_request_id;
 IF FOUND THEN
  IF existing.symbol<>_symbol OR existing.side<>_side OR existing.amount<>_amount OR existing.duration<>_duration THEN RAISE EXCEPTION 'Request already used'; END IF;
  RETURN existing.id;
 END IF;
 IF b IS NULL OR b < _amount THEN RAISE EXCEPTION 'Insufficient balance'; END IF;
 UPDATE public.profiles SET balance=balance-_amount WHERE id=auth.uid();
 INSERT INTO public.trade_orders(user_id,request_id,symbol,side,amount,duration,profit_rate,expires_at)
 VALUES(auth.uid(),_request_id,_symbol,_side,_amount,_duration,r,clock_timestamp()+make_interval(secs=>_duration)) RETURNING id INTO new_id;
 RETURN new_id;
END $$;
REVOKE ALL ON FUNCTION public.place_trade(text,text,numeric,integer,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.place_trade(text,text,numeric,integer,uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.settle_trade_internal(_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE o public.trade_orders; paid numeric;
BEGIN
 SELECT * INTO o FROM public.trade_orders WHERE id=_id FOR UPDATE;
 IF NOT FOUND OR o.status<>'pending' OR o.outcome IS NULL OR o.expires_at>clock_timestamp() THEN RETURN; END IF;
 paid := CASE WHEN o.outcome='win' THEN o.amount+round(o.amount*o.profit_rate/100,2) ELSE 0 END;
 IF paid>0 THEN UPDATE public.profiles SET balance=balance+paid WHERE id=o.user_id; END IF;
 UPDATE public.trade_orders SET status=CASE WHEN o.outcome='win' THEN 'won' ELSE 'lost' END,payout=paid,settled_at=clock_timestamp() WHERE id=o.id;
END $$;
REVOKE ALL ON FUNCTION public.settle_trade_internal(uuid) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.settle_my_trades()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE t record;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
 FOR t IN SELECT id FROM public.trade_orders WHERE user_id=auth.uid() AND status='pending' AND outcome IS NOT NULL AND expires_at<=clock_timestamp() ORDER BY id LOOP
  PERFORM public.settle_trade_internal(t.id);
 END LOOP;
END $$;
REVOKE ALL ON FUNCTION public.settle_my_trades() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.settle_my_trades() TO authenticated;
CREATE OR REPLACE FUNCTION public.set_trade_outcome(_id uuid,_outcome text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE o public.trade_orders;
BEGIN
 IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(),'admin') THEN RAISE EXCEPTION 'Forbidden'; END IF;
 IF _outcome IS NULL OR _outcome NOT IN ('win','loss') THEN RAISE EXCEPTION 'Invalid outcome'; END IF;
 SELECT * INTO o FROM public.trade_orders WHERE id=_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Trade not found'; END IF;
 IF o.status<>'pending' THEN RAISE EXCEPTION 'Trade already settled'; END IF;
 UPDATE public.trade_orders SET outcome=_outcome,decided_by=auth.uid(),decided_at=clock_timestamp() WHERE id=_id;
 PERFORM public.settle_trade_internal(_id);
END $$;
REVOKE ALL ON FUNCTION public.set_trade_outcome(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.set_trade_outcome(uuid,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.get_admin_trades()
RETURNS TABLE(id uuid,user_id uuid,symbol text,side text,amount numeric,duration integer,profit_rate integer,status text,outcome text,payout numeric,created_at timestamptz,expires_at timestamptz,settled_at timestamptz,email text,first_name text,last_name text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE t record;
BEGIN
 IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(),'admin') THEN RAISE EXCEPTION 'Forbidden'; END IF;
 FOR t IN SELECT o.id FROM public.trade_orders o WHERE o.status='pending' AND o.outcome IS NOT NULL AND o.expires_at<=clock_timestamp() ORDER BY o.id LOOP
  PERFORM public.settle_trade_internal(t.id);
 END LOOP;
 RETURN QUERY SELECT o.id,o.user_id,o.symbol,o.side,o.amount,o.duration,o.profit_rate,o.status,o.outcome,o.payout,o.created_at,o.expires_at,o.settled_at,p.email::text,p.first_name::text,p.last_name::text FROM public.trade_orders o JOIN public.profiles p ON p.id=o.user_id ORDER BY o.created_at DESC LIMIT 200;
END $$;
REVOKE ALL ON FUNCTION public.get_admin_trades() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_admin_trades() TO authenticated;