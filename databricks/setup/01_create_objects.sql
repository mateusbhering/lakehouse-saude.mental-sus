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

-- Código de município: 6 → 7 dígitos.
-- As bases do DATASUS (SIH, SIM, CNES) usam o código IBGE sem o dígito verificador; o IBGE
-- usa 7. A função calcula o dígito (pesos 1-2-1-2-1-2, soma dos algarismos de cada produto,
-- complemento para 10) e trata à parte os 9 municípios do país cujo código não segue a
-- regra (conferido com a API de localidades do IBGE, 5.571 municípios). Códigos inválidos
-- ou "ignorados" do DATASUS (terminados em 0000, como 310000) viram NULL.
CREATE OR REPLACE FUNCTION silver.municipio_ibge7(cod6 STRING)
  RETURNS STRING
  COMMENT 'Converte o código de município do DATASUS (6 dígitos) no código IBGE de 7 dígitos'
  RETURN CASE
    WHEN cod6 IS NULL OR NOT cod6 RLIKE '^[0-9]{6}$' OR cod6 LIKE '%0000' THEN NULL
    WHEN cod6 IN ('220191', '220198', '220225', '261153', '311783',
                  '315213', '430587', '520393', '520396')
      THEN element_at(map(
        '220191', '2201919',  -- Bom Princípio do Piauí (PI)
        '220198', '2201988',  -- Brejo do Piauí (PI)
        '220225', '2202251',  -- Canavieira (PI)
        '261153', '2611533',  -- Quixaba (PE)
        '311783', '3117836',  -- Cônego Marinho (MG)
        '315213', '3152131',  -- Ponto Chique (MG)
        '430587', '4305871',  -- Coronel Barros (RS)
        '520393', '5203939',  -- Buriti de Goiás (GO)
        '520396', '5203962'   -- Buritinópolis (GO)
      ), cod6)
    ELSE concat(cod6, CAST((10 - aggregate(
      sequence(1, 6), 0,
      (acc, i) -> acc
        + CAST(substr(cod6, i, 1) AS INT) * (2 - i % 2)
        - IF(CAST(substr(cod6, i, 1) AS INT) * (2 - i % 2) >= 10, 9, 0)
    ) % 10) % 10 AS STRING))
  END;

-- Conferência
SHOW SCHEMAS IN saude_mental;
SHOW VOLUMES IN saude_mental.landing;
