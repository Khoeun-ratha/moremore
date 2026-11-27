FROM python:3.12-slim

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY . .

RUN mkdir -p media/videos media/pdfs media/images

EXPOSE 8000

# $PORT is set by hosts like Render / Cloud Run; falls back to 8000 for docker-compose/local use.
# No migrations step: Firestore is schemaless.
CMD ["sh", "-c", "uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8000}"]
