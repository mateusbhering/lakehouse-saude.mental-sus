-- =====================================================================
-- 01_create_objects.sql
-- Cria o catálogo, os schemas da arquitetura medallion e o volume de landing.
-- Rode no SQL Editor do Databricks (ou numa célula %sql de um notebook).
-- =====================================================================

-- ATENÇÃO (Free Edition):
-- Na Databricks Free Edition você pode não ter permissão para criar catálogos
-- (o metastore já vem com o catálogo `workspace`). Se o CREATE CATALOG falhar,
-- troque `saude_mental` por `workspace` em todo este arquivo e nos notebooks
-- (o caminho do volume vira /Volumes/workspace/landing/datasus/...).

CREATE CATALOG IF NOT EXISTS saude_mental
  COMMENT 'Lakehouse de saúde mental com dados do SUS (MG)';

USE CATALOG saude_mental;

-- Camadas da arquitetura medallion
CREATE SCHEMA IF NOT EXISTS landing
  COMMENT 'Arquivos brutos (Parquet) como chegam da ingestão local';
CREATE SCHEMA IF NOT EXISTS bronze
  COMMENT 'Tabelas Delta cruas, 1 por fonte, com metadados de ingestão';
CREATE SCHEMA IF NOT EXISTS silver
  COMMENT 'Dados limpos e padronizados (CID-10, município IBGE, dedup)';
CREATE SCHEMA IF NOT EXISTS gold
  COMMENT 'Indicadores analíticos (taxas, sazonalidade, cobertura de CAPS)';

-- Volume gerenciado: é a "pasta de arquivos" do Unity Catalog.
-- Faz o papel do bucket S3 por enquanto.
CREATE VOLUME IF NOT EXISTS landing.datasus
  COMMENT 'Arquivos do DATASUS (SIH, SIM, CNES) em Parquet';

CREATE VOLUME IF NOT EXISTS landing.ibge
  COMMENT 'Referências do IBGE (municípios, população) em Parquet';

-- Volume para os checkpoints do Auto Loader (onde ele anota o que já leu).
CREATE VOLUME IF NOT EXISTS bronze.checkpoints
  COMMENT 'Checkpoints e schemas inferidos do Auto Loader';

-- Conferência
SHOW SCHEMAS IN saude_mental;
SHOW VOLUMES IN saude_mental.landing;
