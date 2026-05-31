FROM python:3.11-slim

WORKDIR /app

RUN pip install --no-cache-dir prometheus-client minio

COPY backup-exporter.py /app/exporter.py

EXPOSE 9500

CMD ["python", "/app/exporter.py"]