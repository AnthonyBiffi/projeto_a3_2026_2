-- ============================================================================
-- 06_consultas_negocio.sql
-- Consultas C1 a C6 (executar uma de cada vez no SQL Editor para captura de tela)
-- ============================================================================

-- C1: Taxa de faltas por especialidade e dia da semana
SELECT
  e.nome AS especialidade,
  t.nome_dia,
  round(
    100.0 * count(*) FILTER (WHERE f.foi_falta)
    / nullif(count(*) FILTER (WHERE f.status_final IN ('realizada', 'nao_compareceu')), 0),
    1
  ) AS taxa_falta_pct
FROM analytics.fato_consulta f
JOIN analytics.dim_especialidade e USING (especialidade_key)
JOIN analytics.dim_tempo t USING (data_key)
GROUP BY e.nome, t.nome_dia
ORDER BY taxa_falta_pct DESC NULLS LAST;

-- C2: Ocupação da agenda por médico no mês
SELECT
  m.medico_id,
  t.ano,
  t.mes,
  round(100.0 * sum(o.minutos_ocupados) / nullif(sum(o.minutos_ofertados), 0), 1) AS ocupacao_pct,
  sum(o.minutos_ociosos) AS minutos_ociosos
FROM analytics.fato_ocupacao_diaria o
JOIN analytics.dim_medico m USING (medico_key)
JOIN analytics.dim_tempo t USING (data_key)
GROUP BY m.medico_id, t.ano, t.mes
ORDER BY ocupacao_pct;

-- C3: Antecedência do agendamento e taxa de faltas
SELECT
  CASE
    WHEN antecedencia_dias <= 2 THEN '0-2 dias'
    WHEN antecedencia_dias <= 7 THEN '3-7 dias'
    WHEN antecedencia_dias <= 30 THEN '8-30 dias'
    ELSE 'mais de 30 dias'
  END AS faixa_antecedencia,
  count(*) AS consultas,
  round(100.0 * avg(foi_falta::int), 1) AS taxa_falta_pct
FROM analytics.fato_consulta
WHERE status_final IN ('realizada', 'nao_compareceu')
GROUP BY 1
ORDER BY min(antecedencia_dias);

-- C4: Cancelamentos tardios por mês
SELECT
  t.ano,
  t.mes,
  count(*) FILTER (WHERE f.foi_cancelada) AS cancelamentos,
  count(*) FILTER (WHERE f.cancelamento_tardio) AS tardios,
  round(
    100.0 * count(*) FILTER (WHERE f.cancelamento_tardio)
    / nullif(count(*) FILTER (WHERE f.foi_cancelada), 0),
    1
  ) AS pct_tardio
FROM analytics.fato_consulta f
JOIN analytics.dim_tempo t USING (data_key)
GROUP BY t.ano, t.mes
ORDER BY t.ano, t.mes;

-- C5: Horários de pico
SELECT
  t.nome_dia,
  f.hora_inicio,
  count(*) AS consultas_agendadas
FROM analytics.fato_consulta f
JOIN analytics.dim_tempo t USING (data_key)
GROUP BY t.nome_dia, f.hora_inicio
ORDER BY consultas_agendadas DESC
LIMIT 10;

-- C6: Consultas futuras com maior risco de falta (índice de 0 a 100)
WITH historico AS (
  SELECT
    paciente_hash,
    avg(foi_falta::int) AS taxa_falta_paciente
  FROM analytics.fato_consulta
  WHERE status_final IN ('realizada', 'nao_compareceu')
  GROUP BY paciente_hash
)
SELECT
  c.id AS consulta,
  c.appointment_date,
  c.start_time,
  round(
    100 * (
      0.6 * coalesce(h.taxa_falta_paciente, 0.23)
      + 0.4 * least((c.appointment_date - c.created_at::date) / 30.0, 1)
    ),
    0
  ) AS indice_risco
FROM public.appointments c
LEFT JOIN historico h ON h.paciente_hash = analytics.hash_paciente(c.patient_id)
WHERE c.status = 'agendada'
  AND c.appointment_date >= CURRENT_DATE
ORDER BY indice_risco DESC
LIMIT 20;