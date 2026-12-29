"""Telemetria com OpenTelemetry (padrão aberto de observabilidade).

Envia traces e métricas via OTLP para qualquer backend compatível
(aqui: Grafana Cloud na nuvem e o container grafana/otel-lgtm no ambiente local).

O destino e a autenticação vêm de variáveis de ambiente padrão do OpenTelemetry:
  OTEL_EXPORTER_OTLP_ENDPOINT -> para onde enviar
  OTEL_EXPORTER_OTLP_HEADERS  -> cabeçalho de autenticação (fica no Secret Manager)
  OTEL_SERVICE_NAME           -> nome do serviço que aparece no Grafana
"""

import os
import uuid

from opentelemetry import metrics, trace
from opentelemetry.exporter.otlp.proto.http.metric_exporter import OTLPMetricExporter
from opentelemetry.exporter.otlp.proto.http.trace_exporter import OTLPSpanExporter
from opentelemetry.instrumentation.fastapi import FastAPIInstrumentor
from opentelemetry.instrumentation.sqlalchemy import SQLAlchemyInstrumentor
from opentelemetry.sdk.metrics import MeterProvider
from opentelemetry.sdk.metrics.export import PeriodicExportingMetricReader
from opentelemetry.sdk.resources import Resource
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import BatchSpanProcessor


def setup_telemetry(app, engine):
    # "Resource" = etiqueta que identifica quem envia os dados. Cada processo (worker do
    # gunicorn) sorteia um id próprio, para as métricas de um não se misturarem com as do outro.
    # Nome da máquina + PID não basta: no Cloud Run eles podem se repetir entre instâncias.
    resource = Resource.create(
        {
            "service.name": os.getenv("OTEL_SERVICE_NAME", "restaurant-app"),
            "service.instance.id": str(uuid.uuid4()),
        }
    )

    # Traces: o caminho de cada requisição (rota -> consulta no banco), enviados em lotes
    tracer_provider = TracerProvider(resource=resource)
    tracer_provider.add_span_processor(BatchSpanProcessor(OTLPSpanExporter()))
    trace.set_tracer_provider(tracer_provider)

    # Métricas: contadores e histogramas (requisições, latência), enviados a cada 15 segundos
    reader = PeriodicExportingMetricReader(OTLPMetricExporter(), export_interval_millis=15000)
    metrics.set_meter_provider(MeterProvider(resource=resource, metric_readers=[reader]))

    # Instrumentação automática: mede todas as rotas HTTP e consultas SQL sem alterar as rotas
    FastAPIInstrumentor.instrument_app(app, excluded_urls="mount/.*,favicon.ico")
    SQLAlchemyInstrumentor().instrument(engine=engine)
