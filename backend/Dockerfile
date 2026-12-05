# FitPulse AI · Imagen de la API
# Ruta: backend/Dockerfile
# Se construye desde docker-compose.yml (contexto: ./backend).

FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

WORKDIR /app

# Dependencias primero: se cachean mientras no cambie pyproject.toml.
COPY pyproject.toml ./
RUN mkdir -p app && touch app/__init__.py \
    && pip install . \
    && pip uninstall -y fitpulse-backend

# Código, scripts y fixtures (el modo AI_MODE=mock lee tests/fixtures/ai).
COPY app ./app
COPY scripts ./scripts
COPY tests ./tests

# Usuario sin privilegios.
RUN useradd --create-home --uid 1000 fitpulse
USER fitpulse

EXPOSE 8000
HEALTHCHECK --interval=10s --timeout=3s --start-period=10s --retries=5 \
    CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/api/v1/health')"

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
