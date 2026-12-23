# Modern Technology ERP API — Dart/Shelf + SQLite (Drift)
FROM dart:stable AS build
WORKDIR /app
COPY pubspec.* ./
RUN dart pub get
COPY . .
RUN dart compile exe bin/server.dart -o /app/server

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates libsqlite3-0 \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /data
COPY --from=build /app/server /usr/local/bin/server
ENV DATABASE_PATH=/data/erp.db
EXPOSE 8080
CMD ["/usr/local/bin/server"]
