-- ============================================================================
-- 03_seed_gerador.sql
-- Gerador da amostra fictícia: 12 médicos em 6 especialidades, 800 pacientes,
-- ~6 meses de consultas (com correlação antecedência x falta) e registros sujos
-- ============================================================================

BEGIN;

-- 1. Limpa agendas, consultas e eventos antigos
DELETE FROM public.appointment_events;
DELETE FROM public.appointments;
DELETE FROM public.doctor_schedules;

-- 2. 12 médicos distribuídos em 6 especialidades
INSERT INTO public.doctors (id, name, email, specialty, phone, crm, appointment_type, active)
VALUES
  ('10000000-0000-4000-8000-000000000001', 'Dra. Mariana Costa',       'mariana.costa@medclinic.test',       'Cardiologia',   '11981000001', 'CRM-SP 145821', 'ambas',      true),
  ('10000000-0000-4000-8000-000000000002', 'Dr. Eduardo Azevedo',      'eduardo.azevedo@medclinic.test',     'Cardiologia',   '11981000002', 'CRM-SP 152940', 'presencial', true),
  ('10000000-0000-4000-8000-000000000003', 'Dr. Rafael Almeida',       'rafael.almeida@medclinic.test',      'Ortopedia',     '11981000003', 'CRM-SP 178304', 'presencial', true),
  ('10000000-0000-4000-8000-000000000004', 'Dra. Beatriz Tavares',     'beatriz.tavares@medclinic.test',     'Ortopedia',     '11981000004', 'CRM-SP 184210', 'ambas',      true),
  ('10000000-0000-4000-8000-000000000005', 'Dra. Camila Nogueira',     'camila.nogueira@medclinic.test',     'Dermatologia',  '11981000005', 'CRM-SP 192415', 'ambas',      true),
  ('10000000-0000-4000-8000-000000000006', 'Dr. Lucas Pires',          'lucas.pires@medclinic.test',         'Dermatologia',  '11981000006', 'CRM-SP 198773', 'online',     true),
  ('10000000-0000-4000-8000-000000000007', 'Dr. Henrique Vasconcelos', 'henrique.vasconcelos@medclinic.test','Pediatria',     '11981000007', 'CRM-SP 204112', 'ambas',      true),
  ('10000000-0000-4000-8000-000000000008', 'Dra. Juliana Farias',      'juliana.farias@medclinic.test',      'Pediatria',     '11981000008', 'CRM-SP 209551', 'presencial', true),
  ('10000000-0000-4000-8000-000000000009', 'Dra. Fernanda Ribeiro',    'fernanda.ribeiro@medclinic.test',    'Ginecologia',   '11981000009', 'CRM-SP 214908', 'ambas',      true),
  ('10000000-0000-4000-8000-000000000010', 'Dra. Renata Campos',       'renata.campos@medclinic.test',       'Ginecologia',   '11981000010', 'CRM-SP 219334', 'online',     true),
  ('10000000-0000-4000-8000-000000000011', 'Dr. Gustavo Moreira',      'gustavo.moreira@medclinic.test',     'Clínica Geral', '11981000011', 'CRM-SP 224819', 'ambas',      true),
  ('10000000-0000-4000-8000-000000000012', 'Dra. Larissa Mendes',      'larissa.mendes@medclinic.test',      'Clínica Geral', '11981000012', 'CRM-SP 229740', 'ambas',      true)
ON CONFLICT (id) DO UPDATE SET
  name = EXCLUDED.name,
  email = EXCLUDED.email,
  specialty = EXCLUDED.specialty,
  phone = EXCLUDED.phone,
  crm = EXCLUDED.crm,
  appointment_type = EXCLUDED.appointment_type,
  active = EXCLUDED.active;

-- 3. 800 pacientes fictícios (com higienização de telefone e variação de caixa no e-mail)
INSERT INTO public.patients (id, name, cpf, birth_date, email, phone, created_at)
SELECT
  ('20000000-0000-4000-8000-' || lpad(i::text, 12, '0'))::uuid,
  'Paciente Ficticio ' || lpad(i::text, 4, '0'),
  lpad((10000000000 + i * 137)::text, 11, '0'),
  DATE '1952-01-01' + ((i * 29) % 24500),
  CASE WHEN i % 20 = 0
    THEN 'PACIENTE' || i || '@EXEMPLO.TEST'
    ELSE 'paciente' || i || '@exemplo.test'
  END,
  CASE WHEN i % 15 = 0
    THEN regexp_replace('(11) 9' || lpad((80000000 + i)::text, 8, '0'), '\D', '', 'g')
    ELSE '119' || lpad((80000000 + i)::text, 8, '0')
  END,
  TIMESTAMPTZ '2026-04-01 09:00:00+00' + (i || ' minutes')::interval
FROM generate_series(1, 800) AS s(i)
ON CONFLICT (id) DO UPDATE SET
  name = EXCLUDED.name,
  cpf = EXCLUDED.cpf,
  birth_date = EXCLUDED.birth_date,
  email = EXCLUDED.email,
  phone = EXCLUDED.phone;

-- 4. Reaponta perfis existentes para os novos médicos/pacientes (respeitando profiles_check)
WITH numbered_doctors AS (
  SELECT id, row_number() OVER (ORDER BY id) AS rn
  FROM public.profiles
  WHERE role = 'doctor'
)
UPDATE public.profiles p
SET doctor_id = ('10000000-0000-4000-8000-' || lpad((((nd.rn - 1) % 12) + 1)::text, 12, '0'))::uuid
FROM numbered_doctors nd
WHERE p.id = nd.id;

WITH numbered_patients AS (
  SELECT id, row_number() OVER (ORDER BY id) AS rn
  FROM public.profiles
  WHERE role = 'patient'
)
UPDATE public.profiles p
SET patient_id = ('20000000-0000-4000-8000-' || lpad((((np.rn - 1) % 800) + 1)::text, 12, '0'))::uuid
FROM numbered_patients np
WHERE p.id = np.id;

-- Remove apenas os registros antigos que não pertencem à amostra gerada
DELETE FROM public.doctors WHERE id::text NOT LIKE '10000000-%';
DELETE FROM public.patients WHERE id::text NOT LIKE '20000000-%';

-- 5. Grades semanais de atendimento (Segunda=1 a Sexta=5, 360 min/dia = 12 vagas de 30 min)
INSERT INTO public.doctor_schedules (doctor_id, weekday, start_time, end_time, appointment_duration, break_interval)
SELECT
  d.id,
  w.dia,
  '08:00'::time,
  '14:00'::time,
  30,
  0
FROM public.doctors d
CROSS JOIN (VALUES (1), (2), (3), (4), (5)) AS w(dia);

-- 6. Geração de ~9.800 consultas ao longo de 6 meses + consultas futuras em Dezembro/2026
WITH dias_uteis AS (
  SELECT d::date AS data_consulta,
         EXTRACT(DOW FROM d)::int AS dow,
         row_number() OVER (ORDER BY d) AS dia_seq
  FROM generate_series(DATE '2026-06-01', DATE '2026-12-22', INTERVAL '1 day') AS d
  WHERE EXTRACT(DOW FROM d) BETWEEN 1 AND 5
),
slots AS (
  SELECT idx AS slot_idx,
         (TIME '08:00' + ((idx - 1) * INTERVAL '30 minutes'))::time AS hora_ini,
         (TIME '08:30' + ((idx - 1) * INTERVAL '30 minutes'))::time AS hora_fim
  FROM generate_series(1, 12) AS idx
),
medicos_num AS (
  SELECT id AS doctor_id,
         appointment_type,
         row_number() OVER (ORDER BY id) AS med_idx
  FROM public.doctors
),
grade_base AS (
  SELECT
    m.doctor_id,
    m.appointment_type,
    m.med_idx,
    du.data_consulta,
    du.dow,
    du.dia_seq,
    sl.slot_idx,
    sl.hora_ini,
    sl.hora_fim,
    (((du.dia_seq * 37 + m.med_idx * 19 + sl.slot_idx * 13) % 800) + 1) AS pat_idx,
    CASE ((du.dia_seq + m.med_idx + sl.slot_idx) % 10)
      WHEN 0 THEN 1
      WHEN 1 THEN 2
      WHEN 2 THEN 4
      WHEN 3 THEN 6
      WHEN 4 THEN 10
      WHEN 5 THEN 15
      WHEN 6 THEN 22
      WHEN 7 THEN 32
      WHEN 8 THEN 38
      ELSE 45
    END AS antecedencia
  FROM dias_uteis du
  CROSS JOIN medicos_num m
  CROSS JOIN slots sl
  WHERE ((du.dia_seq * 7 + m.med_idx * 3 + sl.slot_idx * 5) % 11) < 6
)
INSERT INTO public.appointments (
  patient_id, doctor_id, appointment_date, start_time, end_time,
  appointment_type, symptoms, status, created_at, cancelled_at, cancelled_by, status_changed_at
)
SELECT
  ('20000000-0000-4000-8000-' || lpad(g.pat_idx::text, 12, '0'))::uuid AS patient_id,
  g.doctor_id,
  g.data_consulta,
  g.hora_ini,
  g.hora_fim,
  CASE g.appointment_type::text
    WHEN 'online' THEN 'online'::public.appt_type
    WHEN 'presencial' THEN 'presencial'::public.appt_type
    ELSE CASE WHEN (g.slot_idx + g.med_idx) % 2 = 0 THEN 'presencial'::public.appt_type ELSE 'online'::public.appt_type END
  END AS appointment_type,
  'Relato clínico fictício para avaliação médica ambulatorial #' || g.dia_seq || '-' || g.slot_idx AS symptoms,
  CASE
    WHEN g.data_consulta >= CURRENT_DATE THEN 'agendada'::public.appt_status
    WHEN g.dia_seq IN (10, 25, 40) AND g.slot_idx = 1 AND g.med_idx <= 6 THEN 'agendada'::public.appt_status
    WHEN ((g.dia_seq * 11 + g.pat_idx + g.slot_idx) % 100) < 12 THEN 'cancelada'::public.appt_status
    WHEN (
      (g.antecedencia > 30 AND ((g.dia_seq + g.pat_idx + g.slot_idx) % 100) < 38) OR
      (g.antecedencia BETWEEN 8 AND 30 AND ((g.dia_seq + g.pat_idx + g.slot_idx) % 100) < 24) OR
      (g.antecedencia <= 7 AND ((g.dia_seq + g.pat_idx + g.slot_idx) % 100) < 11) OR
      (g.pat_idx % 7 = 0 AND ((g.dia_seq + g.slot_idx) % 100) < 35)
    ) THEN 'nao_compareceu'::public.appt_status
    ELSE 'realizada'::public.appt_status
  END AS status,
  (g.data_consulta - g.antecedencia) + TIME '10:00',
  CASE
    WHEN g.data_consulta < CURRENT_DATE
         AND NOT (g.dia_seq IN (10, 25, 40) AND g.slot_idx = 1 AND g.med_idx <= 6)
         AND ((g.dia_seq * 11 + g.pat_idx + g.slot_idx) % 100) < 12
    THEN CASE
      WHEN (g.slot_idx % 2 = 0)
        THEN (g.data_consulta + g.hora_ini) - INTERVAL '6 hours'
      ELSE (g.data_consulta + g.hora_ini) - INTERVAL '72 hours'
    END
    ELSE NULL
  END AS cancelled_at,
  CASE
    WHEN g.data_consulta < CURRENT_DATE
         AND NOT (g.dia_seq IN (10, 25, 40) AND g.slot_idx = 1 AND g.med_idx <= 6)
         AND ((g.dia_seq * 11 + g.pat_idx + g.slot_idx) % 100) < 12
    THEN 'patient'::public.user_role
    ELSE NULL
  END AS cancelled_by,
  CASE
    WHEN g.data_consulta < CURRENT_DATE THEN (g.data_consulta + g.hora_fim)
    ELSE NULL
  END AS status_changed_at
FROM grade_base g;

-- 7. Demonstração de bloqueio de registros sujos pelas restrições do banco
DO $$
BEGIN
  BEGIN
    INSERT INTO public.patients (name, cpf, birth_date, email, phone)
    VALUES ('Teste Duplicado', '10000000137', '1990-01-01', 'dup@teste.com', '11999990000');
  EXCEPTION WHEN unique_violation THEN
    INSERT INTO analytics.etl_rejeitos (tabela, registro_id, regra, detalhe)
    VALUES ('public.patients', '10000000137', 'cpf_unico', 'Bloqueado na operação: CPF já cadastrado');
  END;

  BEGIN
    INSERT INTO public.patients (name, cpf, birth_date, email, phone)
    VALUES ('Teste Telefone Sujo', '99988877766', '1990-01-01', 'tel@teste.com', '(11) 99999-0000');
  EXCEPTION WHEN check_violation THEN
    INSERT INTO analytics.etl_rejeitos (tabela, registro_id, regra, detalhe)
    VALUES ('public.patients', '99988877766', 'formato_telefone', 'Bloqueado na operação: telefone fora do padrão numérico (10-13 dígitos)');
  END;
END $$;

COMMIT;