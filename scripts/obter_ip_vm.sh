#!/bin/bash
set -euo pipefail

# Garante execucao na pasta do projeto Terraform
cd "$(dirname "$0")/.."

# Requer que o state ja contenha o output "public_ip"
# (apos "terraform apply" ou "terraform refresh")
if ! PUBLIC_IP=$(terraform output -raw public_ip 2>/dev/null) || [ -z "$PUBLIC_IP" ]; then
  echo "Output 'public_ip' nao encontrado. Você rodou 'terraform apply' (ou 'terraform refresh') antes?" >&2
  exit 1
fi

echo "$PUBLIC_IP"
