#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

if ! command -v gcloud >/dev/null 2>&1; then
  echo "gcloud CLI nao encontrado; instale e autentique-se antes de continuar." >&2
  exit 1
fi

if ! INSTANCE_NAME=$(terraform output -raw instance_name) || [ -z "$INSTANCE_NAME" ]; then
  echo "Output 'instance_name' nao encontrado. Execute 'terraform apply' antes." >&2
  exit 1
fi

if ! PROJECT_ID=$(terraform output -raw project_id) || [ -z "$PROJECT_ID" ]; then
  echo "Output 'project_id' nao encontrado. Execute 'terraform apply' antes." >&2
  exit 1
fi

if ! ZONE=$(terraform output -raw zone) || [ -z "$ZONE" ]; then
  echo "Output 'zone' nao encontrado. Execute 'terraform apply' antes." >&2
  exit 1
fi

echo "Conectando ao CLI Java em $INSTANCE_NAME ($ZONE, projeto $PROJECT_ID)..."
REMOTE_COMMAND='
set -e
set -a
. /etc/springbootapp.env
set +a
cd /home/ubuntu/Spring-Data-JPA-persistencia-dados-consultas
if [ ! -f target/screenmatch-0.0.1-SNAPSHOT.jar ]; then
  echo "JAR do CLI nao encontrado; verifique se a inicializacao da VM terminou." >&2
  exit 1
fi
exec java -jar target/screenmatch-0.0.1-SNAPSHOT.jar
'

gcloud compute ssh "ubuntu@$INSTANCE_NAME" \
  --project="$PROJECT_ID" \
  --zone="$ZONE" \
  --command="$REMOTE_COMMAND" \
  -- -t
