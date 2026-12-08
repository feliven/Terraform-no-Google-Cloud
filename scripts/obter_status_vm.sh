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

echo "Consultando $INSTANCE_NAME ($ZONE, projeto $PROJECT_ID)..."
REMOTE_COMMAND=$(cat <<'EOF'
  CLOUD_INIT_STATUS=$(cloud-init status 2>&1) || true
  if POSTGRES_STATUS=$(sudo systemctl status postgresql --no-pager 2>&1); then
    POSTGRES_OK=true
  else
    POSTGRES_OK=false
  fi
  if SPRING_STATUS=$(sudo systemctl status springbootapp --no-pager 2>&1); then
    SPRING_OK=true
  else
    SPRING_OK=false
  fi
  if NGINX_STATUS=$(sudo systemctl status nginx --no-pager 2>&1); then
    NGINX_OK=true
  else
    NGINX_OK=false
  fi

  if [ "$POSTGRES_OK" = false ] || [ "$SPRING_OK" = false ] || [ "$NGINX_OK" = false ]; then
    echo ""
    echo "=== ultimas linhas do startup-script no syslog ==="
    STARTUP_LOGS=$(sudo grep -F "google_metadata_script_runner" /var/log/syslog | tail -n 5)
    if [ -n "$STARTUP_LOGS" ]; then
      printf '%s\n' "$STARTUP_LOGS"
    else
      echo "Nenhuma linha do google_metadata_script_runner encontrada em /var/log/syslog."
    fi
  fi

  printf '\n'
  printf '=== cloud-init ===\n%s\n\n' "$CLOUD_INIT_STATUS"
  printf '=== postgresql.service ===\n%s\n\n' "$POSTGRES_STATUS"
  printf '=== springbootapp.service ===\n%s\n\n' "$SPRING_STATUS"
  printf '=== nginx.service ===\n%s\n' "$NGINX_STATUS"
EOF
)

gcloud compute ssh "ubuntu@$INSTANCE_NAME" \
  --project="$PROJECT_ID" \
  --zone="$ZONE" \
  --command="$REMOTE_COMMAND"
