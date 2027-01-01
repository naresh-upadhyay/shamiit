FROM python:3.11-slim

WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends \
    curl \
    ca-certificates \
    && (curl -fsSL https://antigravity.google/cli/install.sh | bash || true) \
    && if [ -f /root/.local/bin/agy ]; then cp /root/.local/bin/agy /usr/local/bin/agy && chmod 755 /usr/local/bin/agy; fi \
    && if [ -f /root/.gemini/bin/agy ]; then cp /root/.gemini/bin/agy /usr/local/bin/agy && chmod 755 /usr/local/bin/agy; fi \
    && rm -rf /var/lib/apt/lists/*

COPY requirements.txt .
RUN pip install --no-cache-dir --default-timeout=180 -r requirements.txt

COPY . .

RUN addgroup --system --gid 1001 appgroup \
    && adduser --system --uid 1001 --ingroup appgroup --no-create-home appuser \
    && mkdir -p /app/volumes/uploads /app/volumes/antigravity_home /app/assets \
    && sed -i 's/\r$//' /app/entrypoint.sh \
    && chmod +x /app/entrypoint.sh \
    && chown -R appuser:appgroup /app

ENTRYPOINT ["/app/entrypoint.sh"]

HEALTHCHECK --interval=15s --timeout=5s --start-period=5s --retries=3 \
  CMD curl -fsS http://localhost:8000/health || exit 1

EXPOSE 8000

CMD ["sh", "-c", "exec gunicorn app.main:app --worker-class uvicorn.workers.UvicornWorker --bind 0.0.0.0:8000 --workers ${API_WORKERS:-2} --max-requests ${API_MAX_REQUESTS:-10000} --max-requests-jitter ${API_MAX_REQUESTS_JITTER:-1000} --graceful-timeout 30 --timeout ${API_TIMEOUT:-120} --keep-alive 75 --access-logfile -"]
