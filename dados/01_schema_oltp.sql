-- ============================================================================
-- 01_schema_oltp.sql
-- Evolução do esquema transacional (public - 3FN) para a startup MedClinic
-- ============================================================================

-- 1. Tipos enumerados necessários
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'user_role') THEN
    CREATE TYPE public.user_role AS ENUM ('patient', 'doctor', 'admin');
  END IF;
END $$;

ALTER TYPE public.appt_status ADD VALUE IF NOT EXISTS 'nao_compareceu';

-- 2. Colunas e restrições de rastreio de cancelamento e status em appointments
ALTER TABLE public.appointments
  ADD COLUMN IF NOT EXISTS cancelled_at timestamptz,
  ADD COLUMN IF NOT EXISTS cancelled_by public.user_role,
  ADD COLUMN IF NOT EXISTS status_changed_at timestamptz;

UPDATE public.appointments
SET cancelled_at = COALESCE(cancelled_at, created_at, now()),
    cancelled_by = COALESCE(cancelled_by, 'patient')
WHERE status = 'cancelada'
  AND cancelled_at IS NULL;

ALTER TABLE public.appointments
  DROP CONSTRAINT IF EXISTS cancel_coerente;

ALTER TABLE public.appointments
  ADD CONSTRAINT cancel_coerente CHECK (
    (status = 'cancelada') = (cancelled_at IS NOT NULL)
  );

-- 3. Tabela de eventos da consulta particionada por mês (occurred_at)
DROP TABLE IF EXISTS public.appointment_events CASCADE;

CREATE TABLE public.appointment_events (
  id             bigint GENERATED ALWAYS AS IDENTITY,
  appointment_id uuid NOT NULL REFERENCES public.appointments(id) ON DELETE CASCADE,
  event_type     text NOT NULL CHECK (event_type IN ('criada', 'cancelada', 'realizada', 'nao_compareceu')),
  old_status     public.appt_status,
  new_status     public.appt_status NOT NULL,
  actor_role     public.user_role,
  occurred_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (id, occurred_at)
) PARTITION BY RANGE (occurred_at);

-- Partições mensais (2026 e 1º trimestre de 2027) + partição padrão
CREATE TABLE public.appointment_events_2026_05 PARTITION OF public.appointment_events
  FOR VALUES FROM ('2026-05-01 00:00:00+00') TO ('2026-06-01 00:00:00+00');
CREATE TABLE public.appointment_events_2026_06 PARTITION OF public.appointment_events
  FOR VALUES FROM ('2026-06-01 00:00:00+00') TO ('2026-07-01 00:00:00+00');
CREATE TABLE public.appointment_events_2026_07 PARTITION OF public.appointment_events
  FOR VALUES FROM ('2026-07-01 00:00:00+00') TO ('2026-08-01 00:00:00+00');
CREATE TABLE public.appointment_events_2026_08 PARTITION OF public.appointment_events
  FOR VALUES FROM ('2026-08-01 00:00:00+00') TO ('2026-09-01 00:00:00+00');
CREATE TABLE public.appointment_events_2026_09 PARTITION OF public.appointment_events
  FOR VALUES FROM ('2026-09-01 00:00:00+00') TO ('2026-10-01 00:00:00+00');
CREATE TABLE public.appointment_events_2026_10 PARTITION OF public.appointment_events
  FOR VALUES FROM ('2026-10-01 00:00:00+00') TO ('2026-11-01 00:00:00+00');
CREATE TABLE public.appointment_events_2026_11 PARTITION OF public.appointment_events
  FOR VALUES FROM ('2026-11-01 00:00:00+00') TO ('2026-12-01 00:00:00+00');
CREATE TABLE public.appointment_events_2026_12 PARTITION OF public.appointment_events
  FOR VALUES FROM ('2026-12-01 00:00:00+00') TO ('2027-01-01 00:00:00+00');
CREATE TABLE public.appointment_events_2027_01 PARTITION OF public.appointment_events
  FOR VALUES FROM ('2027-01-01 00:00:00+00') TO ('2027-02-01 00:00:00+00');
CREATE TABLE public.appointment_events_default PARTITION OF public.appointment_events DEFAULT;

CREATE INDEX IF NOT EXISTS events_appt_idx ON public.appointment_events (appointment_id);

-- 4. Função controlada para alteração de status e trigger de auditoria de eventos
CREATE OR REPLACE FUNCTION public.set_appointment_status(
  p_appointment_id uuid,
  p_new_status public.appt_status,
  p_actor_role public.user_role DEFAULT 'admin',
  p_occurred_at timestamptz DEFAULT now()
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
  PERFORM set_config('app.actor_role', p_actor_role::text, true);
  PERFORM set_config('app.occurred_at', p_occurred_at::text, true);

  UPDATE public.appointments
  SET status = p_new_status,
      cancelled_at = CASE WHEN p_new_status = 'cancelada' THEN p_occurred_at ELSE NULL END,
      cancelled_by = CASE WHEN p_new_status = 'cancelada' THEN p_actor_role ELSE NULL END,
      status_changed_at = p_occurred_at
  WHERE id = p_appointment_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.trg_log_appointment_event()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  v_actor public.user_role;
  v_when  timestamptz;
  v_event text;
BEGIN
  v_actor := COALESCE(NULLIF(current_setting('app.actor_role', true), '')::public.user_role, 'patient');
  v_when  := COALESCE(NULLIF(current_setting('app.occurred_at', true), '')::timestamptz, now());

  IF TG_OP = 'INSERT' THEN
    INSERT INTO public.appointment_events (appointment_id, event_type, old_status, new_status, actor_role, occurred_at)
    VALUES (NEW.id, 'criada', NULL, NEW.status, v_actor, COALESCE(NEW.created_at, v_when));
  ELSIF TG_OP = 'UPDATE' AND OLD.status IS DISTINCT FROM NEW.status THEN
    v_event := CASE NEW.status::text
      WHEN 'cancelada' THEN 'cancelada'
      WHEN 'realizada' THEN 'realizada'
      WHEN 'nao_compareceu' THEN 'nao_compareceu'
      ELSE 'criada'
    END;
    INSERT INTO public.appointment_events (appointment_id, event_type, old_status, new_status, actor_role, occurred_at)
    VALUES (NEW.id, v_event, OLD.status, NEW.status, COALESCE(NEW.cancelled_by, v_actor), COALESCE(NEW.status_changed_at, v_when));
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS appointments_event_audit ON public.appointments;
CREATE TRIGGER appointments_event_audit
  AFTER INSERT OR UPDATE OF status ON public.appointments
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_log_appointment_event();