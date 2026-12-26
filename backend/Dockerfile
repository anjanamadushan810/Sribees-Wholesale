# Sribees Wholesale API
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /app

# Dependencies first, so a code-only change reuses this layer.
COPY pyproject.toml ./
RUN mkdir app && touch app/__init__.py \
    && pip install . \
    && pip uninstall -y sribees-wholesale \
    && rm -rf app build

COPY alembic.ini ./
COPY alembic ./alembic
COPY app ./app

# A fixed unprivileged user; it owns the photo folder, which is a volume.
RUN useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin wholesale \
    && install -d -o wholesale -g wholesale /media-files
# PYTHONPATH: the `alembic` command does not look for `app` in the working directory.
ENV MEDIA_ROOT=/media-files PYTHONPATH=/app
USER wholesale

EXPOSE 8000

HEALTHCHECK --interval=15s --timeout=5s --start-period=20s --retries=3 \
    CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=4)"

# One process: the login limiter counts in memory. Only Caddy reaches this port, and it
# replaces X-Forwarded-For, so the address in it is the caller's.
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000", "--proxy-headers", "--forwarded-allow-ips", "*"]
