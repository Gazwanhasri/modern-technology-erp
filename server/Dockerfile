# Modern Technology ERP API — Dart/Shelf + SQLite (Drift)
# ملاحظة: حزمة sqlite3 تستخدم build hooks، لذا البناء بـ `dart build cli`
# (وليس `dart compile exe`) ليُضمَّن libsqlite3.so بجانب التنفيذي.
FROM dart:stable AS build
WORKDIR /app
COPY pubspec.* ./
RUN dart pub get
COPY . .
RUN dart build cli -o /app/bundle-out

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /data
COPY --from=build /app/bundle-out/bundle/ /opt/erp-api/
ENV DATABASE_PATH=/data/erp.db
EXPOSE 8080
CMD ["/opt/erp-api/bin/server"]
