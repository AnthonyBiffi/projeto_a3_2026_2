-- ============================================================================
-- 05_qualidade.sql
-- Relatório de qualidade dos dados e auditoria de rejeitos do ETL (Quadro 13)
-- ============================================================================

SELECT
  'Completude' AS dimensao,
  'Campos obrigatórios nulos em patients' AS regra_verificada,
  count(*) AS total_avaliado,
  count(*) FILTER (WHERE name IS NULL OR cpf IS NULL OR birth_date IS NULL OR email IS NULL OR phone IS NULL) AS falhas_ou_rejeitos,
  CASE WHEN count(*) FILTER (WHERE name IS NULL OR cpf IS NULL OR birth_date IS NULL OR email IS NULL OR phone IS NULL) = 0
       THEN 'APROVADO' ELSE 'FALHA' END AS situacao
FROM public.patients
UNION ALL
SELECT
  'Unicidade',
  'Unicidade de CPF e e-mail em patients',
  count(*),
  (count(*) - count(DISTINCT cpf)) + (count(*) - count(DISTINCT lower(email))),
  CASE WHEN count(*) = count(DISTINCT cpf) AND count(*) = count(DISTINCT lower(email))
       THEN 'APROVADO' ELSE 'FALHA' END
FROM public.patients
UNION ALL
SELECT
  'Validade',
  'CPF com 11 dígitos e telefone numérico com 10 a 13 dígitos',
  count(*),
  count(*) FILTER (WHERE cpf !~ '^\d{11}$' OR phone !~ '^\d{10,13}$'),
  CASE WHEN count(*) FILTER (WHERE cpf !~ '^\d{11}$' OR phone !~ '^\d{10,13}$') = 0
       THEN 'APROVADO' ELSE 'FALHA' END
FROM public.patients
UNION ALL
SELECT
  'Consistência',
  'Coerência de cancelamento (status = cancelada <=> cancelled_at preenchido)',
  count(*),
  count(*) FILTER (WHERE (status = 'cancelada') <> (cancelled_at IS NOT NULL)),
  CASE WHEN count(*) FILTER (WHERE (status = 'cancelada') <> (cancelled_at IS NOT NULL)) = 0
       THEN 'APROVADO' ELSE 'FALHA' END
FROM public.appointments
UNION ALL
SELECT
  'Atualidade / ETL',
  'Consultas passadas pendentes isoladas em analytics.etl_rejeitos (status_pendente)',
  (SELECT count(*) FROM public.appointments),
  (SELECT count(*) FROM analytics.etl_rejeitos WHERE regra = 'status_pendente'),
  'ISOLADO NO ETL'
UNION ALL
SELECT
  'Privacidade (LGPD)',
  'Pseudonimização SHA-256 ativa em analytics.fato_consulta (sem CPF/nome)',
  (SELECT count(*) FROM analytics.fato_consulta),
  (SELECT count(*) FROM analytics.fato_consulta WHERE length(paciente_hash) <> 64),
  CASE WHEN (SELECT count(*) FROM analytics.fato_consulta WHERE length(paciente_hash) <> 64) = 0
       THEN 'APROVADO' ELSE 'FALHA' END;