# syntax=docker/dockerfile:1

# ---------- Estágio 1: build (tem compilador, não vai para produção) ----------
FROM python:3.12-slim AS builder

# psycopg2 é compilado em C: precisa do gcc e dos headers do libpq
RUN apt-get update \
    && apt-get install -y --no-install-recommends build-essential libpq-dev \
    && rm -rf /var/lib/apt/lists/*

# Ambiente virtual isolado, fácil de copiar para o estágio final
RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"

WORKDIR /code

# Bibliotecas primeiro: esta camada só é refeita quando o requirements.txt muda
COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt

# Depois o código, instalado em modo editável. O pip sai no fim: não é usado em produção
COPY src/ ./src/
RUN pip install --no-cache-dir -e src && pip uninstall -y pip

# ---------- Estágio 2: runtime (imagem final, enxuta) ----------
FROM python:3.12-slim

# Só a biblioteca cliente do Postgres (sem compilador), sem pip e com usuário sem privilégios
RUN apt-get update \
    && apt-get install -y --no-install-recommends libpq5 \
    && rm -rf /var/lib/apt/lists/* \
    && pip uninstall -y pip \
    && useradd --create-home --uid 10001 appuser

ENV PATH="/opt/venv/bin:$PATH" \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1

WORKDIR /code
COPY --from=builder /opt/venv /opt/venv
COPY --from=builder /code/src ./src

USER appuser
EXPOSE 8000

# 1) Cria as tabelas que ainda não existem (pode rodar várias vezes). A telemetria fica
#    desligada só neste passo, para um problema no Grafana não atrasar a subida.
# 2) Sobe o servidor. "--workers 2" sobrescreve o cálculo "CPUs*2+1" do gunicorn.conf.py,
#    para controlar o consumo de memória e o número de conexões no banco.
CMD ["sh", "-c", "OTEL_EXPORTER_OTLP_ENDPOINT= python src/fastapi_app/seed_data.py && exec gunicorn fastapi_app:app -c src/gunicorn.conf.py --workers 2"]
