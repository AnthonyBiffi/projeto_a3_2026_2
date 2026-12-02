-- ============================================================================
-- 02_schema_analytics.sql
-- Esquema analítico em modelo estrela (analytics) + pseudonimização (LGPD)
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

DROP SCHEMA IF EXISTS analytics CASCADE;
CREATE SCHEMA analytics;

-- Função de pseudonimização irreversível sem a chave secreta (SHA-256)
CREATE OR REPLACE FUNCTION analytics.hash_paciente(p_patient_id uuid)
RETURNS text
LANGUAGE sql
IMMUTABLE
STRICT
SET search_path = public, extensions
AS $$
  SELECT encode(
    digest(p_patient_id::text || ':medclinic_lgpd_secret_2026', 'sha256'),
    'hex'
  );
$$;

-- Dimensão Tempo
CREATE TABLE analytics.dim_tempo (
  data_key    int PRIMARY KEY,
  data        date NOT NULL UNIQUE,
  ano         smallint NOT NULL,
  mes         smallint NOT NULL,
  dia         smallint NOT NULL,
  dia_semana  smallint NOT NULL,
  nome_dia    text NOT NULL,
  feriado     boolean NOT NULL DEFAULT false
);

-- Dimensão Especialidade
CREATE TABLE analytics.dim_especialidade (
  especialidade_key int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  nome              text NOT NULL UNIQUE
);

-- Dimensão Médico
CREATE TABLE analytics.dim_medico (
  medico_key        int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  medico_id         uuid NOT NULL UNIQUE,
  especialidade_key int NOT NULL REFERENCES analytics.dim_especialidade(especialidade_key),
  modalidade        text NOT NULL,
  ativo             boolean NOT NULL
);

-- Tabela Fato de Consultas (desnormalizada para consultas analíticas)
CREATE TABLE analytics.fato_consulta (
  consulta_id         uuid PRIMARY KEY,
  data_key            int NOT NULL REFERENCES analytics.dim_tempo(data_key),
  medico_key          int NOT NULL REFERENCES analytics.dim_medico(medico_key),
  especialidade_key   int NOT NULL REFERENCES analytics.dim_especialidade(especialidade_key),
  paciente_hash       text NOT NULL,
  faixa_etaria        text NOT NULL,
  hora_inicio         smallint NOT NULL CHECK (hora_inicio BETWEEN 0 AND 23),
  faixa_horaria       text NOT NULL,
  modalidade          text NOT NULL,
  duracao_min         int NOT NULL,
  status_final        text NOT NULL,
  foi_falta           boolean NOT NULL,
  foi_cancelada       boolean NOT NULL,
  cancelamento_tardio boolean NOT NULL,
  antecedencia_dias   int NOT NULL CHECK (antecedencia_dias >= 0),
  carregado_em        timestamptz NOT NULL DEFAULT now()
);

-- Tabela Fato de Ocupação Diária da Agenda
CREATE TABLE analytics.fato_ocupacao_diaria (
  medico_key        int NOT NULL REFERENCES analytics.dim_medico(medico_key),
  data_key          int NOT NULL REFERENCES analytics.dim_tempo(data_key),
  minutos_ofertados int NOT NULL,
  minutos_ocupados  int NOT NULL,
  minutos_ociosos   int NOT NULL,
  PRIMARY KEY (medico_key, data_key)
);

-- Tabela de Rejeitos e Auditoria de Qualidade do ETL
CREATE TABLE analytics.etl_rejeitos (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tabela       text NOT NULL,
  registro_id  text,
  regra        text NOT NULL,
  detalhe      text,
  rejeitado_em timestamptz NOT NULL DEFAULT now()
);

-- Índices analíticos (Quadro 12)
CREATE INDEX fato_data_idx ON analytics.fato_consulta (data_key);
CREATE INDEX fato_medico_data_idx ON analytics.fato_consulta (medico_key, data_key);
CREATE INDEX fato_paciente_idx ON analytics.fato_consulta (paciente_hash);

-- Conferência dos esquemas e tabelas criados (tirar print deste resultado)
SELECT table_schema, table_name
FROM information_schema.tables
WHERE table_schema IN ('public', 'analytics')
  AND table_type = 'BASE TABLE'
  AND table_name NOT LIKE 'appointment_events_%'
ORDER BY table_schema, table_name;