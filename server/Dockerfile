# Modern Technology ERP API — Dart/Shelf + SQLite (Drift) + private Gemini worker
# Dart's sqlite3 dependency uses build hooks; use `dart build cli`, not `dart compile exe`.
FROM dart:stable AS build
WORKDIR /app
COPY pubspec.* ./
RUN dart pub get
COPY . .
RUN dart build cli -o /app/bundle-out

# Python runtime is required only when GOOGLE_API_KEY is configured.
FROM python:3.12-slim-bookworm
ENV PYTHONUNBUFFERED=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PYTHON=python3
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates \
 && rm -rf /var/lib/apt/lists/*
COPY gemini/requirements.txt /tmp/gemini-requirements.txt
RUN python3 -m pip install --no-cache-dir -r /tmp/gemini-requirements.txt \
 && rm /tmp/gemini-requirements.txt
WORKDIR /data
COPY --from=build /app/bundle-out/bundle/ /opt/erp-api/
COPY gemini/worker.py /opt/erp-api/gemini/worker.py
ENV DATABASE_PATH=/data/erp.db
EXPOSE 8080
CMD ["/opt/erp-api/bin/server"]
