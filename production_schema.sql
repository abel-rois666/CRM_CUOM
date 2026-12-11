-- ==============================================================================
-- 🚀 CRM UNIVERSITARIO - ESQUEMA DE PRODUCCIÓN COMPLETO (ALINEADO A BD REAL v2.1)
-- ==============================================================================
-- Esquema 100% fiel a la base de datos de producción actual para desplegar el
-- proyecto desde cero con todas las tablas, tipos exactos, restricciones UNIQUE,
-- políticas RLS reales, Storage Buckets, Realtime, Triggers de autoría y RPCs.
-- ==============================================================================

-- 1. EXTENSIONES
-- ==============================================================================
CREATE EXTENSION IF NOT EXISTS "pgcrypto";
CREATE EXTENSION IF NOT EXISTS "unaccent";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";

-- 2. FUNCIONES DE UTILERÍA Y SEGURIDAD (PRE-TABLAS)
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.is_role(required_role text) RETURNS boolean AS $$
DECLARE 
  current_user_role text;
BEGIN
  SELECT role INTO current_user_role FROM public.profiles WHERE id = auth.uid();
  RETURN current_user_role = required_role;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

CREATE OR REPLACE FUNCTION public.is_admin_or_mod() RETURNS boolean AS $$
DECLARE 
  current_user_role text;
BEGIN
  SELECT role INTO current_user_role FROM public.profiles WHERE id = auth.uid();
  RETURN current_user_role IN ('admin', 'moderator');
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

-- Garantiza que created_by nunca quede NULL cuando el frontend sufre un microcorte al cargar el perfil
CREATE OR REPLACE FUNCTION public.ensure_created_by_uid() RETURNS TRIGGER AS $$
BEGIN
  IF NEW.created_by IS NULL AND auth.uid() IS NOT NULL THEN
    NEW.created_by := auth.uid();
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

-- 3. CREACIÓN DE TABLAS (ALINEADAS CON ESQUEMA REAL DE PRODUCCIÓN)
-- ==============================================================================

-- 3.1 PROFILES
CREATE TABLE IF NOT EXISTS public.profiles (
  id UUID REFERENCES auth.users(id) ON DELETE CASCADE PRIMARY KEY,
  full_name TEXT,
  email TEXT,
  role TEXT NOT NULL CHECK (role IN ('admin', 'advisor', 'moderator')) DEFAULT 'advisor',
  preferences JSONB DEFAULT '{}'::jsonb
);

-- 3.2 CATÁLOGOS BASE
CREATE TABLE IF NOT EXISTS public.statuses (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  name TEXT NOT NULL UNIQUE,
  color TEXT NOT NULL,
  category TEXT CHECK (category IN ('active', 'won', 'lost')) DEFAULT 'active'
);

CREATE TABLE IF NOT EXISTS public.sources (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  name TEXT NOT NULL UNIQUE
);

CREATE TABLE IF NOT EXISTS public.licenciaturas (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  name TEXT NOT NULL UNIQUE
);

CREATE TABLE IF NOT EXISTS public.turnos (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  name TEXT NOT NULL UNIQUE,
  created_at TIMESTAMPTZ DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.status_categories (
  key TEXT PRIMARY KEY CHECK (key IN ('active', 'won', 'lost')),
  label TEXT NOT NULL,
  icon TEXT NOT NULL,
  color TEXT NOT NULL,
  order_index INT4 DEFAULT 0,
  updated_at TIMESTAMPTZ DEFAULT now()
);

-- 3.3 LEADS
CREATE TABLE IF NOT EXISTS public.leads (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  first_name TEXT NOT NULL,
  paternal_last_name TEXT NOT NULL,
  maternal_last_name TEXT,
  email TEXT,
  phone TEXT NOT NULL,
  program_id UUID NOT NULL REFERENCES public.licenciaturas(id) ON DELETE RESTRICT,
  status_id UUID NOT NULL REFERENCES public.statuses(id) ON DELETE RESTRICT,
  advisor_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  source_id UUID NOT NULL REFERENCES public.sources(id) ON DELETE RESTRICT,
  registration_date TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ DEFAULT now(),
  search_text TEXT,
  has_unread_messages BOOLEAN DEFAULT FALSE,
  turno_id UUID REFERENCES public.turnos(id) ON DELETE SET NULL,
  enrollment_status JSONB DEFAULT '{
    "pago": "Pendiente",
    "documentacion_inscripcion": "Pendiente",
    "acta_nacimiento": "Pendiente",
    "certificado_bachillerato": "Pendiente",
    "fotografias": "Pendiente"
  }'::jsonb,
  estado_transferencia TEXT,
  observaciones_transferencia TEXT
);

-- 3.4 ACTIVIDAD Y SEGUIMIENTO
CREATE TABLE IF NOT EXISTS public.follow_ups (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  date TIMESTAMPTZ NOT NULL,
  notes TEXT NOT NULL,
  lead_id UUID NOT NULL REFERENCES public.leads(id) ON DELETE CASCADE,
  created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL DEFAULT auth.uid(),
  created_at TIMESTAMPTZ DEFAULT now(),
  interaction_types TEXT[] DEFAULT '{}'
);

CREATE TABLE IF NOT EXISTS public.appointments (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  title TEXT NOT NULL,
  date TIMESTAMPTZ NOT NULL,
  duration INT4 NOT NULL DEFAULT 60,
  details TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL CHECK (status IN ('scheduled', 'completed', 'canceled')) DEFAULT 'scheduled',
  lead_id UUID NOT NULL REFERENCES public.leads(id) ON DELETE CASCADE,
  created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL DEFAULT auth.uid(),
  updated_at TIMESTAMPTZ DEFAULT now(),
  created_at TIMESTAMPTZ DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.status_history (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  date TIMESTAMPTZ NOT NULL DEFAULT now(),
  old_status_id UUID REFERENCES public.statuses(id) ON DELETE SET NULL,
  new_status_id UUID NOT NULL REFERENCES public.statuses(id) ON DELETE CASCADE,
  lead_id UUID NOT NULL REFERENCES public.leads(id) ON DELETE CASCADE,
  created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL DEFAULT auth.uid(),
  status_id UUID REFERENCES public.statuses(id) ON DELETE SET NULL,
  changed_at TIMESTAMPTZ DEFAULT now()
);

-- 3.5 PLANTILLAS, MULTIMEDIA Y MENSAJERÍA WHATSAPP
CREATE TABLE IF NOT EXISTS public.whatsapp_templates (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  name TEXT NOT NULL,
  content TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  category TEXT
);

CREATE TABLE IF NOT EXISTS public.email_templates (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  name TEXT NOT NULL,
  subject TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ DEFAULT now(),
  design_json JSONB DEFAULT NULL
);

CREATE TABLE IF NOT EXISTS public.whatsapp_messages (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  lead_id UUID REFERENCES public.leads(id) ON DELETE CASCADE,
  direction TEXT NOT NULL CHECK (direction IN ('inbound', 'outbound')),
  message_body TEXT NOT NULL,
  wa_message_id TEXT UNIQUE,
  wa_sender_phone TEXT,
  status TEXT,
  created_at TIMESTAMPTZ DEFAULT now(),
  media_url TEXT,
  media_type TEXT
);

CREATE TABLE IF NOT EXISTS public.media_catalog (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  name TEXT NOT NULL,
  file_url TEXT NOT NULL,
  file_type TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  type TEXT
);

-- 3.6 ORIENTACIÓN VOCACIONAL Y CONTROL ESCOLAR
CREATE TABLE IF NOT EXISTS public.vocational_tests (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  lead_id UUID NOT NULL REFERENCES public.leads(id) ON DELETE CASCADE,
  token UUID NOT NULL UNIQUE DEFAULT gen_random_uuid(),
  status TEXT CHECK (status IN ('pending', 'completed', 'expired')) DEFAULT 'pending',
  expires_at TIMESTAMPTZ DEFAULT (now() + interval '7 days'),
  completed_at TIMESTAMPTZ,
  raw_answers JSONB,
  calculated_interests JSONB,
  calculated_aptitudes JSONB,
  recommended_careers JSONB,
  created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL DEFAULT auth.uid(),
  created_at TIMESTAMPTZ DEFAULT now(),
  ai_analysis TEXT
);

CREATE TABLE IF NOT EXISTS public.homologacion_programas (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  crm_program_id UUID UNIQUE REFERENCES public.licenciaturas(id) ON DELETE CASCADE,
  escolar_carrera_id UUID NOT NULL,
  escolar_licenciatura_nombre TEXT NOT NULL
);

-- 3.7 SISTEMA, CONFIGURACIÓN Y AUDITORÍA
CREATE TABLE IF NOT EXISTS public.login_history (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  login_at TIMESTAMPTZ DEFAULT now(),
  user_agent TEXT
);

CREATE TABLE IF NOT EXISTS public.notifications (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  message TEXT,
  type TEXT CHECK (type IN ('info', 'warning', 'success', 'error')) DEFAULT 'info',
  is_read BOOLEAN DEFAULT FALSE,
  link TEXT,
  created_at TIMESTAMPTZ DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.organization_settings (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  company_name TEXT DEFAULT 'CUOM CRM',
  company_subtitle TEXT DEFAULT 'Administración',
  logo_url TEXT,
  updated_at TIMESTAMPTZ DEFAULT now(),
  updated_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  setup_completed BOOLEAN DEFAULT FALSE
);

CREATE TABLE IF NOT EXISTS public.system_settings (
  key TEXT PRIMARY KEY,
  value JSONB NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 4. TRIGGERS Y AUTOMATIZACIÓN
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.generate_search_text() RETURNS TRIGGER AS $$
BEGIN
  NEW.search_text := unaccent(lower(
    COALESCE(NEW.first_name, '') || ' ' || 
    COALESCE(NEW.paternal_last_name, '') || ' ' || 
    COALESCE(NEW.maternal_last_name, '') || ' ' || 
    COALESCE(NEW.email, '') || ' ' || 
    COALESCE(NEW.phone, '')
  ));
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SET search_path = public;

DROP TRIGGER IF EXISTS tr_leads_search_text ON public.leads;
CREATE TRIGGER tr_leads_search_text
BEFORE INSERT OR UPDATE ON public.leads
FOR EACH ROW EXECUTE FUNCTION public.generate_search_text();

CREATE OR REPLACE FUNCTION public.update_updated_at_column() RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SET search_path = public;

DROP TRIGGER IF EXISTS update_leads_updated_at ON public.leads;
CREATE TRIGGER update_leads_updated_at BEFORE UPDATE ON public.leads FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

DROP TRIGGER IF EXISTS update_appointments_updated_at ON public.appointments;
CREATE TRIGGER update_appointments_updated_at BEFORE UPDATE ON public.appointments FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- Sincronización automática de columnas heredadas en status_history (status_id / changed_at)
CREATE OR REPLACE FUNCTION public.sync_status_history_columns() RETURNS TRIGGER AS $$
BEGIN
  IF NEW.created_by IS NULL AND auth.uid() IS NOT NULL THEN
    NEW.created_by := auth.uid();
  END IF;
  IF NEW.status_id IS NULL THEN
    NEW.status_id := NEW.new_status_id;
  END IF;
  IF NEW.changed_at IS NULL THEN
    NEW.changed_at := COALESCE(NEW.date, now());
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

DROP TRIGGER IF EXISTS tr_follow_ups_ensure_author ON public.follow_ups;
CREATE TRIGGER tr_follow_ups_ensure_author
BEFORE INSERT ON public.follow_ups
FOR EACH ROW EXECUTE FUNCTION public.ensure_created_by_uid();

DROP TRIGGER IF EXISTS tr_appointments_ensure_author ON public.appointments;
CREATE TRIGGER tr_appointments_ensure_author
BEFORE INSERT ON public.appointments
FOR EACH ROW EXECUTE FUNCTION public.ensure_created_by_uid();

DROP TRIGGER IF EXISTS tr_vocational_tests_ensure_author ON public.vocational_tests;
CREATE TRIGGER tr_vocational_tests_ensure_author
BEFORE INSERT ON public.vocational_tests
FOR EACH ROW EXECUTE FUNCTION public.ensure_created_by_uid();

DROP TRIGGER IF EXISTS tr_status_history_sync ON public.status_history;
CREATE TRIGGER tr_status_history_sync
BEFORE INSERT ON public.status_history
FOR EACH ROW EXECUTE FUNCTION public.sync_status_history_columns();

-- 5. ÍNDICES DE RENDIMIENTO
-- ==============================================================================
CREATE INDEX IF NOT EXISTS idx_leads_search_text_gin ON public.leads USING GIN (search_text gin_trgm_ops);
CREATE INDEX IF NOT EXISTS idx_leads_advisor_id ON public.leads(advisor_id);
CREATE INDEX IF NOT EXISTS idx_leads_status_id ON public.leads(status_id);
CREATE INDEX IF NOT EXISTS idx_leads_source_id ON public.leads(source_id);
CREATE INDEX IF NOT EXISTS idx_leads_program_id ON public.leads(program_id);
CREATE INDEX IF NOT EXISTS idx_leads_pagination ON public.leads(registration_date DESC, id);

CREATE INDEX IF NOT EXISTS idx_appointments_date ON public.appointments(date);
CREATE INDEX IF NOT EXISTS idx_appointments_lead_id ON public.appointments(lead_id);
CREATE INDEX IF NOT EXISTS idx_appointments_created_by ON public.appointments(created_by);

CREATE INDEX IF NOT EXISTS idx_follow_ups_lead_id ON public.follow_ups(lead_id);
CREATE INDEX IF NOT EXISTS idx_follow_ups_created_by ON public.follow_ups(created_by);
CREATE INDEX IF NOT EXISTS idx_follow_ups_created_at ON public.follow_ups(created_at DESC);

CREATE INDEX IF NOT EXISTS idx_status_history_lead_id ON public.status_history(lead_id);
CREATE INDEX IF NOT EXISTS idx_whatsapp_messages_lead_id ON public.whatsapp_messages(lead_id, created_at);
CREATE INDEX IF NOT EXISTS idx_notifications_user_id ON public.notifications(user_id);
CREATE INDEX IF NOT EXISTS idx_vocational_tests_lead_id ON public.vocational_tests(lead_id);
CREATE INDEX IF NOT EXISTS idx_vocational_tests_token ON public.vocational_tests(token);
CREATE INDEX IF NOT EXISTS idx_login_history_user_id ON public.login_history(user_id);

-- 6. POLÍTICAS DE SEGURIDAD (RLS) - ALINEADAS CON PRODUCCIÓN REAL
-- ==============================================================================
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.leads ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.appointments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.follow_ups ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.status_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.whatsapp_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.email_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.login_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.statuses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sources ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.licenciaturas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.turnos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.organization_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.status_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.system_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.whatsapp_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vocational_tests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.media_catalog ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.homologacion_programas ENABLE ROW LEVEL SECURITY;

-- Profiles
CREATE POLICY "Staff can view all profiles" ON public.profiles FOR SELECT TO authenticated USING (true);
CREATE POLICY "Users can update own profile" ON public.profiles FOR UPDATE TO authenticated USING (((SELECT auth.uid() AS uid) = id));

-- Leads
CREATE POLICY "Staff full access leads" ON public.leads FOR ALL TO authenticated USING (true) WITH CHECK (true);

-- Follow-ups, Appointments, Status History
CREATE POLICY "Staff full access follow_ups" ON public.follow_ups FOR ALL TO authenticated USING (true) WITH CHECK (true);
CREATE POLICY "Staff full access appointments" ON public.appointments FOR ALL TO authenticated USING (true) WITH CHECK (true);
CREATE POLICY "Staff full access status_history" ON public.status_history FOR ALL TO authenticated USING (true) WITH CHECK (true);

-- Catálogos
CREATE POLICY "Staff full access statuses" ON public.statuses FOR ALL TO authenticated USING (true) WITH CHECK (true);
CREATE POLICY "Staff full access sources" ON public.sources FOR ALL TO authenticated USING (true) WITH CHECK (true);
CREATE POLICY "Staff full access licenciaturas" ON public.licenciaturas FOR ALL TO authenticated USING (true) WITH CHECK (true);
CREATE POLICY "Staff full access status_categories" ON public.status_categories FOR ALL TO authenticated USING (true) WITH CHECK (true);
CREATE POLICY "Lectura General Turnos" ON public.turnos FOR SELECT TO authenticated USING (true);
CREATE POLICY "Escritura Admin Turnos" ON public.turnos FOR ALL TO authenticated USING (EXISTS (SELECT 1 FROM public.profiles WHERE profiles.id = auth.uid() AND profiles.role = 'admin'));

-- Homologación Programas
CREATE POLICY "Todos pueden leer y escribir en homologacion_programas" ON public.homologacion_programas FOR ALL TO authenticated USING (true) WITH CHECK (true);

-- Media Catalog
CREATE POLICY "Advisors can read media catalog" ON public.media_catalog FOR SELECT TO authenticated USING (true);
CREATE POLICY "Admins can manage media catalog" ON public.media_catalog FOR ALL TO authenticated USING (EXISTS (SELECT 1 FROM public.profiles WHERE profiles.id = auth.uid() AND profiles.role = 'admin'));

-- Plantillas y Configuración
CREATE POLICY "Staff full access whatsapp_templates" ON public.whatsapp_templates FOR ALL TO authenticated USING (true) WITH CHECK (true);
CREATE POLICY "Staff full access email_templates" ON public.email_templates FOR ALL TO authenticated USING (true) WITH CHECK (true);
CREATE POLICY "Staff full access organization_settings" ON public.organization_settings FOR ALL TO authenticated USING (true) WITH CHECK (true);
CREATE POLICY "Staff full access system_settings" ON public.system_settings FOR ALL TO authenticated USING (true) WITH CHECK (true);

-- Mensajes WhatsApp (escritura gestionada por Edge Functions con Service Role)
CREATE POLICY "Admin/Mod: Ver todos los mensajes WA" ON public.whatsapp_messages FOR SELECT TO authenticated USING (public.is_admin_or_mod());
CREATE POLICY "Asesor: Ver mensajes WA de sus leads" ON public.whatsapp_messages FOR SELECT TO authenticated USING (EXISTS (SELECT 1 FROM public.leads WHERE leads.id = whatsapp_messages.lead_id AND leads.advisor_id = auth.uid()));

-- Notificaciones e Historial de Login
CREATE POLICY "Users access own notifications" ON public.notifications FOR ALL TO authenticated USING (((SELECT auth.uid() AS uid) = user_id)) WITH CHECK (((SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "Users view own history" ON public.login_history FOR SELECT TO authenticated USING (((SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "Users insert login_history" ON public.login_history FOR INSERT TO authenticated WITH CHECK (((SELECT auth.uid() AS uid) = user_id));

-- Tests Vocacionales CHASIDE
CREATE POLICY "Staff can read vocational_tests" ON public.vocational_tests FOR SELECT TO authenticated USING (true);
CREATE POLICY "Staff can insert vocational_tests" ON public.vocational_tests FOR INSERT TO authenticated WITH CHECK (true);
CREATE POLICY "Staff can update vocational_tests" ON public.vocational_tests FOR UPDATE TO authenticated USING (true);
CREATE POLICY "Staff can delete vocational_tests" ON public.vocational_tests FOR DELETE TO authenticated USING (true);
CREATE POLICY "Anon can read vocational_tests by token" ON public.vocational_tests FOR SELECT TO anon USING (true);
CREATE POLICY "Anon can complete pending vocational_test" ON public.vocational_tests FOR UPDATE TO anon USING (status = 'pending') WITH CHECK (status = 'completed');

-- 7. STORAGE BUCKETS
-- ==============================================================================
INSERT INTO storage.buckets (id, name, public)
VALUES 
  ('official_media', 'official_media', true),
  ('whatsapp_media', 'whatsapp_media', true),
  ('assets', 'assets', true),
  ('avatars', 'avatars', true)
ON CONFLICT (id) DO NOTHING;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects' AND policyname = 'Public read storage buckets') THEN
    CREATE POLICY "Public read storage buckets" ON storage.objects FOR SELECT TO public USING (bucket_id IN ('official_media', 'whatsapp_media', 'assets', 'avatars'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects' AND policyname = 'Authenticated upload storage buckets') THEN
    CREATE POLICY "Authenticated upload storage buckets" ON storage.objects FOR INSERT TO authenticated WITH CHECK (bucket_id IN ('official_media', 'whatsapp_media', 'assets', 'avatars'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects' AND policyname = 'Authenticated delete storage buckets') THEN
    CREATE POLICY "Authenticated delete storage buckets" ON storage.objects FOR DELETE TO authenticated USING (bucket_id IN ('official_media', 'whatsapp_media', 'assets', 'avatars'));
  END IF;
END $$;

-- 8. PUBLICACIÓN SUPABASE REALTIME
-- ==============================================================================
DO $$
DECLARE
  tbl TEXT;
BEGIN
  FOREACH tbl IN ARRAY ARRAY['leads', 'follow_ups', 'whatsapp_messages', 'notifications']
  LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = tbl
    ) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', tbl);
    END IF;
  END LOOP;
END $$;

-- 9. FUNCIONES RPC (API DEL FRONTEND)
-- ==============================================================================

-- 9.1 Métricas del Dashboard (Compatible con new_status_id/status_id y date/changed_at + filtrado por rol)
CREATE OR REPLACE FUNCTION public.get_dashboard_metrics()
RETURNS JSON AS $$
DECLARE
    result JSON;
    req_uid UUID := auth.uid();
    req_role TEXT;
    is_privileged BOOLEAN;
    today DATE := CURRENT_DATE;
    three_days_ago TIMESTAMPTZ := NOW() - INTERVAL '3 days';
    seven_days_ago TIMESTAMPTZ := NOW() - INTERVAL '7 days';

    total_leads INTEGER;
    new_leads_today INTEGER;
    appointments_today INTEGER;
    no_follow_up INTEGER;
    stale_follow_up INTEGER;
    enrolled_today INTEGER;

    status_stats JSON;
    advisor_stats JSON;
BEGIN
    SELECT role INTO req_role FROM public.profiles WHERE id = req_uid;
    is_privileged := req_role IN ('admin', 'moderator');

    SELECT COUNT(*) INTO total_leads
    FROM public.leads l
    WHERE is_privileged OR l.advisor_id = req_uid;

    SELECT COUNT(*) INTO new_leads_today
    FROM public.leads l
    WHERE DATE(l.registration_date) = today
      AND (is_privileged OR l.advisor_id = req_uid);

    SELECT COUNT(a.id) INTO appointments_today
    FROM public.appointments a
    JOIN public.leads l ON a.lead_id = l.id
    JOIN public.statuses s ON l.status_id = s.id
    WHERE a.status = 'scheduled'
      AND DATE(a.date) = today
      AND s.category = 'active'
      AND (is_privileged OR l.advisor_id = req_uid);

    SELECT COUNT(*) INTO enrolled_today
    FROM public.status_history h
    JOIN public.leads l ON h.lead_id = l.id
    JOIN public.statuses s ON COALESCE(h.new_status_id, h.status_id) = s.id
    WHERE s.category = 'won'
      AND DATE(COALESCE(h.date, h.changed_at)) = today
      AND (is_privileged OR l.advisor_id = req_uid);

    SELECT COUNT(*) INTO no_follow_up
    FROM public.leads l
    JOIN public.statuses s ON l.status_id = s.id
    WHERE s.category = 'active'
      AND l.registration_date < three_days_ago
      AND (is_privileged OR l.advisor_id = req_uid)
      AND NOT EXISTS (SELECT 1 FROM public.follow_ups f WHERE f.lead_id = l.id);

    SELECT COUNT(*) INTO stale_follow_up
    FROM public.leads l
    JOIN public.statuses s ON l.status_id = s.id
    WHERE s.category = 'active'
      AND (is_privileged OR l.advisor_id = req_uid)
      AND EXISTS (
          SELECT 1 FROM public.follow_ups f
          WHERE f.lead_id = l.id
          HAVING MAX(f.date) < seven_days_ago
      );

    SELECT json_agg(json_build_object('name', s.name, 'value', c.count, 'color', s.color)) INTO status_stats
    FROM (
      SELECT status_id, COUNT(*) AS count
      FROM public.leads l
      WHERE is_privileged OR l.advisor_id = req_uid
      GROUP BY status_id
    ) c
    JOIN public.statuses s ON c.status_id = s.id;

    SELECT json_agg(json_build_object('name', split_part(p.full_name, ' ', 1), 'fullName', p.full_name, 'value', c.count)) INTO advisor_stats
    FROM (
      SELECT advisor_id, COUNT(*) AS count
      FROM public.leads l
      WHERE is_privileged OR l.advisor_id = req_uid
      GROUP BY advisor_id
    ) c
    JOIN public.profiles p ON c.advisor_id = p.id;

    result := json_build_object(
        'totalLeads', COALESCE(total_leads, 0),
        'newLeadsToday', COALESCE(new_leads_today, 0),
        'enrolledToday', COALESCE(enrolled_today, 0),
        'appointmentsToday', COALESCE(appointments_today, 0),
        'noFollowUp', COALESCE(no_follow_up, 0),
        'staleFollowUp', COALESCE(stale_follow_up, 0),
        'statusCallback', COALESCE(status_stats, '[]'::json),
        'advisorStats', COALESCE(advisor_stats, '[]'::json)
    );

    RETURN result;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

-- 9.2 Alertas Diarias
CREATE OR REPLACE FUNCTION public.check_pending_alerts(requesting_user_id uuid)
RETURNS json AS $$
DECLARE
    user_role text;
    result json;
    appointments_count int;
    overdue_followups_count int;
    untouched_leads_count int;
    seven_days_ago timestamptz := NOW() - INTERVAL '7 days';
    three_days_ago timestamptz := NOW() - INTERVAL '3 days';
BEGIN
    SELECT role INTO user_role FROM public.profiles WHERE id = requesting_user_id;

    SELECT COUNT(*) INTO appointments_count
    FROM public.appointments a
    JOIN public.leads l ON a.lead_id = l.id
    WHERE DATE(a.date) = CURRENT_DATE AND a.status = 'scheduled'
      AND (user_role IN ('admin', 'moderator') OR l.advisor_id = requesting_user_id);

    SELECT COUNT(*) INTO overdue_followups_count
    FROM public.leads l
    JOIN public.statuses s ON l.status_id = s.id
    WHERE s.category = 'active'
      AND (user_role IN ('admin', 'moderator') OR l.advisor_id = requesting_user_id)
      AND EXISTS (SELECT 1 FROM public.follow_ups f WHERE f.lead_id = l.id HAVING MAX(f.date) < seven_days_ago);

    SELECT COUNT(*) INTO untouched_leads_count
    FROM public.leads l
    JOIN public.statuses s ON l.status_id = s.id
    WHERE s.category = 'active'
      AND l.registration_date < three_days_ago
      AND NOT EXISTS (SELECT 1 FROM public.follow_ups f WHERE f.lead_id = l.id)
      AND (user_role IN ('admin', 'moderator') OR l.advisor_id = requesting_user_id);

    result := json_build_object(
        'appointmentsCount', appointments_count,
        'overdueFollowupsCount', overdue_followups_count,
        'untouchedLeadsCount', untouched_leads_count,
        'hasAlerts', (appointments_count > 0 OR overdue_followups_count > 0 OR untouched_leads_count > 0)
    );
    RETURN result;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

-- 9.3 Transferencia de Leads
CREATE OR REPLACE FUNCTION public.transfer_lead(lead_id UUID, new_advisor_id UUID) RETURNS VOID AS $$
BEGIN
  UPDATE public.leads SET advisor_id = new_advisor_id, updated_at = now() WHERE id = lead_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

-- 9.4 Chequeo de Duplicados
CREATE OR REPLACE FUNCTION public.check_duplicate_lead(check_email TEXT, check_phone TEXT)
RETURNS TABLE (id UUID, advisor_name TEXT) AS $$
BEGIN
  RETURN QUERY 
  SELECT l.id, p.full_name AS advisor_name 
  FROM public.leads l 
  LEFT JOIN public.profiles p ON l.advisor_id = p.id
  WHERE (check_email IS NOT NULL AND check_email <> '' AND lower(l.email) = lower(check_email)) 
     OR (check_phone IS NOT NULL AND check_phone <> '' AND l.phone = check_phone) 
  LIMIT 1;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

-- 9.5 Manejo de Usuarios (CRUD Admin)
CREATE OR REPLACE FUNCTION public.create_user_profile(user_id UUID, full_name TEXT, user_email TEXT, user_role TEXT)
RETURNS VOID AS $$
BEGIN
  INSERT INTO public.profiles (id, full_name, email, role) 
  VALUES (user_id, full_name, user_email, user_role)
  ON CONFLICT (id) DO UPDATE SET full_name = EXCLUDED.full_name, role = EXCLUDED.role;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

CREATE OR REPLACE FUNCTION public.update_user_details(user_id_to_update UUID, new_full_name TEXT, new_role TEXT, new_password TEXT DEFAULT NULL)
RETURNS VOID AS $$
BEGIN
  UPDATE public.profiles SET full_name = new_full_name, role = new_role WHERE id = user_id_to_update;
  IF new_password IS NOT NULL AND new_password <> '' THEN
    UPDATE auth.users SET encrypted_password = crypt(new_password, gen_salt('bf')) WHERE id = user_id_to_update;
  END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

CREATE OR REPLACE FUNCTION public.delete_user_by_id(user_id_to_delete UUID)
RETURNS VOID AS $$
BEGIN
  DELETE FROM public.profiles WHERE id = user_id_to_delete;
  DELETE FROM auth.users WHERE id = user_id_to_delete;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

-- 9.6 Filtros Rápidos del Dashboard (Server-Side)
CREATE OR REPLACE FUNCTION public.get_quick_filter_leads(
    filter_type text,
    requesting_user_id uuid
)
RETURNS SETOF public.leads AS $$
DECLARE
    user_role text;
    today date := CURRENT_DATE;
    three_days_ago timestamptz := NOW() - INTERVAL '3 days';
    seven_days_ago timestamptz := NOW() - INTERVAL '7 days';
BEGIN
    SELECT role INTO user_role FROM public.profiles WHERE id = requesting_user_id;

    IF filter_type = 'appointments_today' THEN
        RETURN QUERY 
        SELECT l.* 
        FROM public.leads l
        JOIN public.appointments a ON l.id = a.lead_id
        JOIN public.statuses s ON l.status_id = s.id
        WHERE a.status = 'scheduled' 
          AND DATE(a.date) = today
          AND s.category = 'active'
          AND (user_role IN ('admin', 'moderator') OR l.advisor_id = requesting_user_id);

    ELSIF filter_type = 'no_followup' THEN
        RETURN QUERY 
        SELECT l.* 
        FROM public.leads l
        JOIN public.statuses s ON l.status_id = s.id
        WHERE l.registration_date < three_days_ago
          AND NOT EXISTS (SELECT 1 FROM public.follow_ups f WHERE f.lead_id = l.id)
          AND s.category = 'active'
          AND (user_role IN ('admin', 'moderator') OR l.advisor_id = requesting_user_id);

    ELSIF filter_type = 'stale_followup' THEN
        RETURN QUERY 
        SELECT l.* 
        FROM public.leads l
        JOIN public.statuses s ON l.status_id = s.id
        WHERE s.category = 'active'
          AND (user_role IN ('admin', 'moderator') OR l.advisor_id = requesting_user_id)
          AND EXISTS (
              SELECT 1 FROM public.follow_ups f 
              WHERE f.lead_id = l.id 
              HAVING MAX(f.date) < seven_days_ago
          );
    ELSE
        RETURN;
    END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

-- 10. DATOS SEMILLA
-- ==============================================================================
INSERT INTO public.status_categories (key, label, icon, color, order_index)
VALUES 
  ('active', 'En Proceso', '⚡', 'text-brand-primary dark:text-blue-300', 1),
  ('won', 'Inscritos', '🎓', 'text-green-600 dark:text-green-400', 2),
  ('lost', 'Bajas', '❌', 'text-red-600 dark:text-red-400', 3)
ON CONFLICT (key) DO NOTHING;

INSERT INTO public.turnos (name) VALUES 
  ('Matutino'),
  ('Vespertino'),
  ('Mixto'),
  ('Sin definir')
ON CONFLICT (name) DO NOTHING;

INSERT INTO public.licenciaturas (name) VALUES 
  ('Sin definir')
ON CONFLICT (name) DO NOTHING;

-- FIN DEL ESQUEMA v2.1
