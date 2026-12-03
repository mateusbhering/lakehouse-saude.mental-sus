"""Baixa a referência de municípios de MG do IBGE (nome, região, população) em Parquet.

Uso:
    python ingestion/download_ibge.py               # população estimada de 2025
    python ingestion/download_ibge.py --ano 2024

Saída: data/ibge/municipios_mg_{ano}.parquet, 1 linha por município (853 em MG).

Fontes (APIs públicas do IBGE, sem cadastro):
- Localidades: nomes e regiões geográficas
  https://servicodados.ibge.gov.br/api/v1/localidades/estados/31/municipios
- SIDRA, tabela 6579 (Estimativas de população), variável 9324
  https://apisidra.ibge.gov.br/values/t/6579/n6/in%20n3%2031/v/9324/p/{ano}

Por que juntar tudo num arquivo só? É uma tabela pequena e estável (853 linhas), usada
como referência. Não precisa de Auto Loader nem de bronze separada.

Código do município: o IBGE usa 7 dígitos (o último é verificador); o SIH usa 6.
Guardamos os dois para fazer a ligação.
"""

import argparse
import json
import sys
import urllib.request
from pathlib import Path

import pandas as pd

RAIZ = Path(__file__).resolve().parent.parent
SAIDA = RAIZ / "data" / "ibge"

URL_MUNICIPIOS = "https://servicodados.ibge.gov.br/api/v1/localidades/estados/31/municipios"
URL_POPULACAO = "https://apisidra.ibge.gov.br/values/t/6579/n6/in%20n3%2031/v/9324/p/{ano}"


def baixar_json(url: str):
    with urllib.request.urlopen(url, timeout=60) as resp:
        return json.load(resp)


def municipios() -> pd.DataFrame:
    dados = baixar_json(URL_MUNICIPIOS)
    return pd.DataFrame(
        {
            "cod_ibge7": str(m["id"]),
            "municipio": m["nome"],
            "regiao_imediata": m["regiao-imediata"]["nome"],
            "regiao_intermediaria": m["regiao-imediata"]["regiao-intermediaria"]["nome"],
        }
        for m in dados
    )


def populacao(ano: int) -> pd.DataFrame:
    dados = baixar_json(URL_POPULACAO.format(ano=ano))
    # A 1ª linha do SIDRA é o cabeçalho (descrição das colunas); os dados vêm depois.
    linhas = dados[1:]
    if not linhas:
        raise SystemExit(f"SIDRA não tem estimativa de população para {ano}")
    return pd.DataFrame(
        {"cod_ibge7": r["D1C"], "populacao": int(r["V"])} for r in linhas
    )


def main() -> int:
    parser = argparse.ArgumentParser(description="Referência de municípios de MG (IBGE)")
    parser.add_argument("--ano", type=int, default=2025, help="Ano da estimativa de população")
    args = parser.parse_args()

    destino = SAIDA / f"municipios_mg_{args.ano}.parquet"
    if destino.exists():
        print(f"[pula]   {destino.name} já existe")
        return 0

    df = municipios().merge(populacao(args.ano), on="cod_ibge7", how="left", validate="1:1")
    df.insert(1, "cod_ibge6", df["cod_ibge7"].str[:6])  # formato usado pelo SIH
    df["ano_populacao"] = args.ano

    sem_pop = df["populacao"].isna().sum()
    if sem_pop:
        print(f"[aviso]  {sem_pop} municípios sem população")

    SAIDA.mkdir(parents=True, exist_ok=True)
    df.to_parquet(destino, index=False)
    print(f"[ok]     {destino} ({len(df)} municípios, população total {df['populacao'].sum():,.0f})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
