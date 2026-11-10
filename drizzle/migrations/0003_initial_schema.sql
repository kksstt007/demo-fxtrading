CREATE TABLE IF NOT EXISTS public.profiles (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  email text,
  first_name text,
  middle_name text,
  last_name text,
  phone text,
  country text,
  invite_code text NOT NULL UNIQUE,
  referred_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  balance numeric NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.profiles TO authenticated;
GRANT UPDATE (first_name, middle_name, last_name, phone, country) ON public.profiles TO authenticated;
GRANT ALL ON public.profiles TO service_role;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "own profile read" ON public.profiles;
DROP POLICY IF EXISTS "own profile update" ON public.profiles;
CREATE POLICY "own profile read" ON public.profiles FOR SELECT TO authenticated USING (auth.uid() = id);
CREATE POLICY "own profile update" ON public.profiles FOR UPDATE TO authenticated USING (auth.uid() = id) WITH CHECK (auth.uid() = id);

CREATE OR REPLACE FUNCTION public.invite_code_exists(_code text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (SELECT 1 FROM public.profiles WHERE invite_code = _code)
$$;
GRANT EXECUTE ON FUNCTION public.invite_code_exists(text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.count_my_referrals()
RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT count(*)::int FROM public.profiles WHERE referred_by = auth.uid()
$$;
REVOKE EXECUTE ON FUNCTION public.count_my_referrals() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.count_my_referrals() TO authenticated;

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  _code text;
  _ref uuid;
  _given text := nullif(trim(NEW.raw_user_meta_data->>'invite_code'), '');
BEGIN
  IF _given IS NOT NULL THEN
    SELECT id INTO _ref FROM public.profiles WHERE invite_code = _given;
    IF _ref IS NULL THEN
      RAISE EXCEPTION 'Invalid invite code';
    END IF;
  END IF;
  LOOP
    _code := lpad((floor(random() * 1000000))::int::text, 6, '0');
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.profiles WHERE invite_code = _code);
  END LOOP;
  INSERT INTO public.profiles (id, email, first_name, middle_name, last_name, phone, country, invite_code, referred_by)
  VALUES (NEW.id, NEW.email,
    NEW.raw_user_meta_data->>'first_name', NEW.raw_user_meta_data->>'middle_name',
    NEW.raw_user_meta_data->>'last_name', NEW.raw_user_meta_data->>'phone',
    NEW.raw_user_meta_data->>'country', _code, _ref);
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created AFTER INSERT ON auth.users
FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

CREATE TABLE IF NOT EXISTS public.kyc_submissions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
 identity_path text NOT NULL,
 address_path text NOT NULL,
 status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected')),
 created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(user_id)
);
GRANT SELECT ON public.kyc_submissions TO authenticated;
GRANT INSERT(user_id,identity_path,address_path) ON public.kyc_submissions TO authenticated;
GRANT ALL ON public.kyc_submissions TO service_role;
ALTER TABLE public.kyc_submissions ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Read own KYC" ON public.kyc_submissions;
DROP POLICY IF EXISTS "Submit own KYC" ON public.kyc_submissions;
CREATE POLICY "Read own KYC" ON public.kyc_submissions FOR SELECT TO authenticated USING(user_id=auth.uid());
CREATE POLICY "Submit own KYC" ON public.kyc_submissions FOR INSERT TO authenticated WITH CHECK(user_id=auth.uid() AND status='pending');
CREATE OR REPLACE FUNCTION public.validate_kyc_submission() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE p text; obj record;
BEGIN
 IF NEW.identity_path=NEW.address_path THEN RAISE EXCEPTION 'Two different documents are required'; END IF;
 FOREACH p IN ARRAY ARRAY[NEW.identity_path,NEW.address_path] LOOP
  IF split_part(p,'/',1)<>NEW.user_id::text THEN RAISE EXCEPTION 'Invalid document owner'; END IF;
  SELECT metadata INTO obj FROM storage.objects WHERE bucket_id='kyc-documents' AND name=p;
  IF NOT FOUND THEN RAISE EXCEPTION 'Document not uploaded'; END IF;
  IF COALESCE((obj.metadata->>'size')::bigint,0)<=0 OR (obj.metadata->>'size')::bigint>10485760 OR COALESCE(obj.metadata->>'mimetype','') NOT IN ('image/jpeg','image/png','application/pdf') THEN RAISE EXCEPTION 'Invalid document format or size'; END IF;
 END LOOP;
 RETURN NEW;
END $$;
REVOKE EXECUTE ON FUNCTION public.validate_kyc_submission() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS validate_kyc_before_insert ON public.kyc_submissions;
CREATE TRIGGER validate_kyc_before_insert BEFORE INSERT ON public.kyc_submissions FOR EACH ROW EXECUTE FUNCTION public.validate_kyc_submission();
DROP POLICY IF EXISTS "Upload own KYC files" ON storage.objects;
DROP POLICY IF EXISTS "Read own KYC files" ON storage.objects;
DROP POLICY IF EXISTS "Remove unsubmitted own KYC files" ON storage.objects;
CREATE POLICY "Upload own KYC files" ON storage.objects FOR INSERT TO authenticated WITH CHECK(bucket_id='kyc-documents' AND (storage.foldername(name))[1]=auth.uid()::text AND lower(storage.extension(name)) IN ('jpg','jpeg','png','pdf') AND NOT EXISTS(SELECT 1 FROM public.kyc_submissions WHERE user_id=auth.uid()));
CREATE POLICY "Read own KYC files" ON storage.objects FOR SELECT TO authenticated USING(bucket_id='kyc-documents' AND (storage.foldername(name))[1]=auth.uid()::text);
CREATE POLICY "Remove unsubmitted own KYC files" ON storage.objects FOR DELETE TO authenticated USING(bucket_id='kyc-documents' AND (storage.foldername(name))[1]=auth.uid()::text AND NOT EXISTS(SELECT 1 FROM public.kyc_submissions WHERE user_id=auth.uid() AND (identity_path=name OR address_path=name)));