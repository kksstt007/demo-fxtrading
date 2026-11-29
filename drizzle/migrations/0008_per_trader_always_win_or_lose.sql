CREATE TABLE public.trader_trade_settings (
 user_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
 mode text NOT NULL DEFAULT 'always_lose' CHECK (mode IN ('always_win','always_lose')),
 updated_by uuid NOT NULL,
 updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.trader_trade_settings TO authenticated;
GRANT ALL ON public.trader_trade_settings TO service_role;
ALTER TABLE public.trader_trade_settings ENABLE ROW LEVEL SECURITY;
CREATE POLICY "admin read trader settings" ON public.trader_trade_settings FOR SELECT TO authenticated USING (public.has_role(auth.uid(),'admin'));
CREATE TABLE public.trader_trade_setting_audit (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
 admin_id uuid NOT NULL,
 previous_mode text NOT NULL CHECK (previous_mode IN ('always_win','always_lose')),
 new_mode text NOT NULL CHECK (new_mode IN ('always_win','always_lose')),
 created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.trader_trade_setting_audit TO authenticated;
GRANT ALL ON public.trader_trade_setting_audit TO service_role;
ALTER TABLE public.trader_trade_setting_audit ENABLE ROW LEVEL SECURITY;
CREATE POLICY "admin read trader setting audit" ON public.trader_trade_setting_audit FOR SELECT TO authenticated USING (public.has_role(auth.uid(),'admin'));
CREATE OR REPLACE FUNCTION public.apply_trader_trade_setting()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE s public.trader_trade_settings;
BEGIN
 SELECT * INTO s FROM public.trader_trade_settings WHERE user_id=NEW.user_id;
 NEW.outcome:=CASE WHEN s.mode='always_win' THEN 'win' ELSE 'loss' END;
 NEW.decided_by:=s.updated_by;
 NEW.decided_at:=s.updated_at;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.apply_trader_trade_setting() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER apply_trader_trade_setting BEFORE INSERT ON public.trade_orders FOR EACH ROW EXECUTE FUNCTION public.apply_trader_trade_setting();
UPDATE public.trade_orders SET outcome='loss',decided_by=NULL,decided_at=NULL WHERE status='pending' AND expires_at>clock_timestamp();
CREATE OR REPLACE FUNCTION public.settle_trade_internal(_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE o public.trade_orders; owner_id uuid; paid numeric;
BEGIN
 SELECT user_id INTO owner_id FROM public.trade_orders WHERE id=_id;
 IF owner_id IS NULL THEN RETURN; END IF;
 PERFORM 1 FROM public.profiles WHERE id=owner_id FOR UPDATE;
 SELECT * INTO o FROM public.trade_orders WHERE id=_id FOR UPDATE;
 IF NOT FOUND OR o.status<>'pending' OR o.outcome IS NULL OR o.expires_at>clock_timestamp() THEN RETURN; END IF;
 paid:=CASE WHEN o.outcome='win' THEN o.amount+round(o.amount*o.profit_rate/100,2) ELSE 0 END;
 IF paid>0 THEN UPDATE public.profiles SET balance=balance+paid WHERE id=o.user_id; END IF;
 UPDATE public.trade_orders SET status=CASE WHEN o.outcome='win' THEN 'won' ELSE 'lost' END,payout=paid,settled_at=clock_timestamp() WHERE id=o.id;
END $$;
REVOKE ALL ON FUNCTION public.settle_trade_internal(uuid) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.set_trader_trade_mode(_user_id uuid,_mode text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE old_mode text; t record;
BEGIN
 IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(),'admin') THEN RAISE EXCEPTION 'Forbidden'; END IF;
 IF _mode IS NULL OR _mode NOT IN ('always_win','always_lose') THEN RAISE EXCEPTION 'Invalid trader mode'; END IF;
 PERFORM 1 FROM public.profiles WHERE id=_user_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Trader not found'; END IF;
 FOR t IN SELECT id FROM public.trade_orders WHERE user_id=_user_id AND status='pending' AND expires_at<=clock_timestamp() ORDER BY id LOOP
  PERFORM public.settle_trade_internal(t.id);
 END LOOP;
 SELECT mode INTO old_mode FROM public.trader_trade_settings WHERE user_id=_user_id;
 old_mode:=coalesce(old_mode,'always_lose');
 IF old_mode=_mode THEN RETURN; END IF;
 INSERT INTO public.trader_trade_settings(user_id,mode,updated_by,updated_at) VALUES(_user_id,_mode,auth.uid(),clock_timestamp())
 ON CONFLICT(user_id) DO UPDATE SET mode=EXCLUDED.mode,updated_by=EXCLUDED.updated_by,updated_at=EXCLUDED.updated_at;
 UPDATE public.trade_orders SET outcome=CASE WHEN _mode='always_win' THEN 'win' ELSE 'loss' END,decided_by=auth.uid(),decided_at=clock_timestamp() WHERE user_id=_user_id AND status='pending';
 INSERT INTO public.trader_trade_setting_audit(user_id,admin_id,previous_mode,new_mode) VALUES(_user_id,auth.uid(),old_mode,_mode);
END $$;
REVOKE ALL ON FUNCTION public.set_trader_trade_mode(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.set_trader_trade_mode(uuid,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.get_my_trade_mode()
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
 RETURN coalesce((SELECT mode FROM public.trader_trade_settings WHERE user_id=auth.uid()),'always_lose');
END $$;
REVOKE ALL ON FUNCTION public.get_my_trade_mode() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_my_trade_mode() TO authenticated;
CREATE OR REPLACE FUNCTION public.get_admin_traders(_search text DEFAULT '',_offset integer DEFAULT 0)
RETURNS TABLE(user_id uuid,email text,first_name text,last_name text,mode text,pending_orders bigint,total_orders bigint,updated_at timestamptz,total_count bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(),'admin') THEN RAISE EXCEPTION 'Forbidden'; END IF;
 RETURN QUERY SELECT p.id,p.email::text,p.first_name::text,p.last_name::text,coalesce(s.mode,'always_lose'),
 (SELECT count(*) FROM public.trade_orders o WHERE o.user_id=p.id AND o.status='pending'),
 (SELECT count(*) FROM public.trade_orders o WHERE o.user_id=p.id),s.updated_at,count(*) OVER()
 FROM public.profiles p LEFT JOIN public.trader_trade_settings s ON s.user_id=p.id
 WHERE coalesce(p.email,'') ILIKE '%'||left(coalesce(_search,''),100)||'%' OR concat_ws(' ',p.first_name,p.last_name) ILIKE '%'||left(coalesce(_search,''),100)||'%' OR p.id::text=coalesce(_search,'')
 ORDER BY p.email,p.id LIMIT 50 OFFSET greatest(coalesce(_offset,0),0);
END $$;
REVOKE ALL ON FUNCTION public.get_admin_traders(text,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_admin_traders(text,integer) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.set_trade_outcome(uuid,text) FROM authenticated;
COMMENT ON FUNCTION public.set_trade_outcome(uuid,text) IS 'DEPRECATED: individual-order corrections replaced by set_trader_trade_mode; authenticated execution disabled.';
COMMENT ON TABLE public.trade_outcome_audit IS 'DEPRECATED: historical individual-order corrections only; new mode changes use trader_trade_setting_audit.';