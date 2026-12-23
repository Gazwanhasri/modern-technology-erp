# بناء نسخة الويب من التطبيق وتقديمها كملفات ثابتة على Railway
FROM debian:bookworm-slim AS build
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl git unzip xz-utils zip
RUN curl -fsSL -o /tmp/flutter.tar.xz https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.50.4-stable.tar.xz \
 && echo "42e2c5ae1fb14b1653570b17d5f7b30d11cc3fb412d03e695ef8150bb8abf468  /tmp/flutter.tar.xz" | sha256sum -c \
 && tar -xJf /tmp/flutter.tar.xz -C /opt && rm /tmp/flutter.tar.xz
ENV PATH=/opt/flutter/bin:$PATH
RUN git config --global --add safe.directory /opt/flutter && flutter config --no-analytics
WORKDIR /app
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get --enforce-lockfile
COPY . .
RUN flutter build web --release --no-web-resources-cdn --no-wasm-dry-run

FROM joseluisq/static-web-server:2-alpine
COPY --from=build /app/build/web /public
CMD ["sh", "-c", "exec static-web-server --host 0.0.0.0 --port ${PORT:-8080} --root /public --page-fallback /public/index.html"]
