FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /srv/cinebook
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app ./app
COPY DE ./DE
COPY scripts ./scripts
COPY run.py .

ENV HOST=0.0.0.0 PORT=8000 FLASK_DEBUG=0
EXPOSE 8000
CMD ["python", "run.py"]
