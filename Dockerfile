# Small, non-root image for the infra-platform service (standard library only).
FROM python:3.14-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PORT=8080

# Install Debian security fixes released since the base image was built, so the
# Trivy gate (fail on fixable HIGH/CRITICAL) passes between upstream rebuilds.
RUN apt-get update \
 && apt-get upgrade -y --no-install-recommends \
 && rm -rf /var/lib/apt/lists/*

# The service never uses pip, and pip brings its own copies of other packages, flaws included.
RUN pip uninstall --yes --root-user-action=ignore pip

# Numeric UID so Kubernetes can enforce runAsNonRoot.
RUN groupadd --system --gid 10001 app \
 && useradd --system --uid 10001 --gid app --no-create-home --shell /usr/sbin/nologin app

WORKDIR /app
COPY app/sample-app/main.py .

USER 10001
EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --start-interval=1s --retries=3 \
  CMD ["python", "-c", "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8080/health', timeout=2).status == 200 else 1)"]

CMD ["python", "main.py"]
