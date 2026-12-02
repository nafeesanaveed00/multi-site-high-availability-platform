# Container image for the Aegis multi-site demo application.
# Build context is the repository root:
#   docker build -f docker/Dockerfile -t localhost/aegis-web:1.0.1 .
#
# The base image tag is pinned to an exact Python patch + Alpine release.
FROM python:3.13.13-alpine3.23

ARG APP_VERSION=1.0.1
LABEL org.opencontainers.image.title="aegis-web" \
      org.opencontainers.image.description="Multi-site HA demo web application" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.licenses="MIT"

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    APP_VERSION=${APP_VERSION} \
    LISTEN_PORT=8080

# Unprivileged runtime user with a fixed UID/GID (matches the Kubernetes securityContext).
RUN addgroup -S -g 10001 app && adduser -S -D -H -u 10001 -G app app

WORKDIR /app
# Files are owned by root and only readable by the app user: the process cannot modify its own code.
# (Permissions are set with an explicit RUN: `COPY --chmod=0644` would also apply 0644 to the
#  created /app/static directory, removing its execute bit and making the stylesheet unreadable.)
COPY application/app.py /app/app.py
COPY application/static/style.css /app/static/style.css
RUN chown -R root:root /app \
 && chmod 0755 /app /app/static \
 && chmod 0644 /app/app.py /app/static/style.css

USER 10001:10001
EXPOSE 8080

# Docker-level health check (Kubernetes uses its own probes defined in the manifests).
HEALTHCHECK --interval=10s --timeout=3s --retries=3 \
  CMD python3 -c "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8080/health', timeout=2).status == 200 else 1)"

ENTRYPOINT ["python3", "/app/app.py"]
