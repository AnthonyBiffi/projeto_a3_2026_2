-- ============================================================================
-- 04_etl.sql
-- Carga ETL: qualidade, pseudonimização SHA-256, modelo estrela e ocupação
-- ============================================================================

BEGIN;

-- 1. Popular dim_tempo (2026-01-01 a 2027-03-31)
INSERT INTO analytics.dim_tempo (data_key, data, ano, mes, dia, dia_semana, nome_dia, feriado)
SELECT
  to_char(d, 'YYYYMMDD')::int AS data_key,
  d::date AS data,
  EXTRACT(YEAR FROM d)::smallint AS ano,
  EXTRACT(MONTH FROM d)::smallint AS mes,
  EXTRACT(DAY FROM d)::smallint AS dia,
  EXTRACT(DOW FROM d)::smallint AS dia_semana,
  CASE EXTRACT(DOW FROM d)::int
    WHEN 0 THEN 'Domingo'
    WHEN 1 THEN 'Segunda-feira'
    WHEN 2 THEN 'Terça-feira'
    WHEN 3 THEN 'Quarta-feira'
    WHEN 4 THEN 'Quinta-feira'
    WHEN 5 THEN 'Sexta-feira'
    ELSE 'Sábado'
  END AS nome_dia,
  (to_char(d, 'MM-DD') IN ('01-01', '04-21', '05-01', '09-07', '10-12', '11-02', '11-15', '11-20', '12-25')) AS feriado
FROM generate_series(DATE '2026-01-01', DATE '2027-03-31', INTERVAL '1 day') AS d
ON CONFLICT (data_key) DO NOTHING;

-- 2. Popular dim_especialidade e dim_medico
INSERT INTO analytics.dim_especialidade (nome)
SELECT DISTINCT trim(specialty)
FROM public.doctors
ON CONFLICT (nome) DO NOTHING;

INSERT INTO analytics.dim_medico (medico_id, especialidade_key, modalidade, ativo)
SELECT
  d.id,
  e.especialidade_key,
  d.appointment_type::text,
  d.active
FROM public.doctors d
JOIN analytics.dim_especialidade e ON e.nome = trim(d.specialty)
ON CONFLICT (medico_id) DO UPDATE SET
  especialidade_key = EXCLUDED.especialidade_key,
  modalidade = EXCLUDED.modalidade,
  ativo = EXCLUDED.ativo;

-- 3. Enviar consultas passadas ainda com status 'agendada' para etl_rejeitos (regra status_pendente)
DELETE FROM analytics.etl_rejeitos WHERE regra = 'status_pendente';

INSERT INTO analytics.etl_rejeitos (tabela, registro_id, regra, detalhe)
SELECT
  'public.appointments',
  a.id::text,
  'status_pendente',
  'Consulta em ' || a.appointment_date || ' às ' || a.start_time || ' permanece agendada após o horário'
FROM public.appointments a
WHERE a.appointment_date < CURRENT_DATE
  AND a.status = 'agendada';

-- 4. Carregar fato_consulta com higienização, cálculo de métricas e hash SHA-256
INSERT INTO analytics.fato_consulta (
  consulta_id, data_key, medico_key, especialidade_key, paciente_hash,
  faixa_etaria, hora_inicio, faixa_horaria, modalidade, duracao_min,
  status_final, foi_falta, foi_cancelada, cancelamento_tardio, antecedencia_dias, carregado_em
)
SELECT
  a.id AS consulta_id,
  to_char(a.appointment_date, 'YYYYMMDD')::int AS data_key,
  dm.medico_key,
  dm.especialidade_key,
  analytics.hash_paciente(a.patient_id) AS paciente_hash,
  CASE
    WHEN EXTRACT(YEAR FROM age(a.appointment_date, p.birth_date)) <= 17 THEN '0-17'
    WHEN EXTRACT(YEAR FROM age(a.appointment_date, p.birth_date)) BETWEEN 18 AND 29 THEN '18-29'
    WHEN EXTRACT(YEAR FROM age(a.appointment_date, p.birth_date)) BETWEEN 30 AND 44 THEN '30-44'
    WHEN EXTRACT(YEAR FROM age(a.appointment_date, p.birth_date)) BETWEEN 45 AND 59 THEN '45-59'
    ELSE '60+'
  END AS faixa_etaria,
  EXTRACT(HOUR FROM a.start_time)::smallint AS hora_inicio,
  CASE
    WHEN EXTRACT(HOUR FROM a.start_time) < 12 THEN 'manhã'
    WHEN EXTRACT(HOUR FROM a.start_time) < 18 THEN 'tarde'
    ELSE 'noite'
  END AS faixa_horaria,
  a.appointment_type::text AS modalidade,
  (EXTRACT(EPOCH FROM (a.end_time - a.start_time)) / 60)::int AS duracao_min,
  a.status::text AS status_final,
  (a.status = 'nao_compareceu') AS foi_falta,
  (a.status = 'cancelada') AS foi_cancelada,
  (
    a.status = 'cancelada'
    AND a.cancelled_at IS NOT NULL
    AND ((a.appointment_date + a.start_time) - a.cancelled_at) < INTERVAL '24 hours'
  ) AS cancelamento_tardio,
  GREATEST((a.appointment_date - a.created_at::date), 0)::int AS antecedencia_dias,
  now() AS carregado_em
FROM public.appointments a
JOIN public.patients p ON p.id = a.patient_id
JOIN analytics.dim_medico dm ON dm.medico_id = a.doctor_id
-- Exclui registros rejeitados pela regra status_pendente
WHERE NOT (a.appointment_date < CURRENT_DATE AND a.status = 'agendada')
ON CONFLICT (consulta_id) DO UPDATE SET
  status_final = EXCLUDED.status_final,
  foi_falta = EXCLUDED.foi_falta,
  foi_cancelada = EXCLUDED.foi_cancelada,
  cancelamento_tardio = EXCLUDED.cancelamento_tardio,
  carregado_em = now();

-- 5. Recalcular fato_ocupacao_diaria para os dias com grade ofertada no período histórico
TRUNCATE TABLE analytics.fato_ocupacao_diaria;

WITH oferta_diaria AS (
  SELECT
    dm.medico_key,
    dt.data_key,
    SUM((EXTRACT(EPOCH FROM (ds.end_time - ds.start_time)) / 60)::int) AS minutos_ofertados
  FROM public.doctor_schedules ds
  JOIN analytics.dim_medico dm ON dm.medico_id = ds.doctor_id
  JOIN analytics.dim_tempo dt ON dt.dia_semana = ds.weekday
  WHERE dt.data BETWEEN DATE '2026-06-01' AND DATE '2026-11-30'
    AND NOT dt.feriado
  GROUP BY dm.medico_key, dt.data_key
),
uso_diario AS (
  SELECT
    medico_key,
    data_key,
    COALESCE(SUM(duracao_min) FILTER (WHERE status_final = 'realizada'), 0)::int AS minutos_ocupados
  FROM analytics.fato_consulta
  GROUP BY medico_key, data_key
)
INSERT INTO analytics.fato_ocupacao_diaria (medico_key, data_key, minutos_ofertados, minutos_ocupados, minutos_ociosos)
SELECT
  o.medico_key,
  o.data_key,
  o.minutos_ofertados,
  COALESCE(u.minutos_ocupados, 0) AS minutos_ocupados,
  GREATEST(o.minutos_ofertados - COALESCE(u.minutos_ocupados, 0), 0) AS minutos_ociosos
FROM oferta_diaria o
LEFT JOIN uso_diario u ON u.medico_key = o.medico_key AND u.data_key = o.data_key;

COMMIT;

-- Contagem de linhas da amostra nas duas camadas (tirar print deste resultado)
SELECT 'public.doctors' AS tabela, count(*) AS total_linhas FROM public.doctors
UNION ALL SELECT 'public.doctor_schedules', count(*) FROM public.doctor_schedules
UNION ALL SELECT 'public.patients', count(*) FROM public.patients
UNION ALL SELECT 'public.appointments', count(*) FROM public.appointments
UNION ALL SELECT 'public.appointment_events', count(*) FROM public.appointment_events
UNION ALL SELECT 'analytics.dim_tempo', count(*) FROM analytics.dim_tempo
UNION ALL SELECT 'analytics.dim_especialidade', count(*) FROM analytics.dim_especialidade
UNION ALL SELECT 'analytics.dim_medico', count(*) FROM analytics.dim_medico
UNION ALL SELECT 'analytics.fato_consulta', count(*) FROM analytics.fato_consulta
UNION ALL SELECT 'analytics.fato_ocupacao_diaria', count(*) FROM analytics.fato_ocupacao_diaria
UNION ALL SELECT 'analytics.etl_rejeitos', count(*) FROM analytics.etl_rejeitos;