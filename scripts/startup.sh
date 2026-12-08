#!/bin/bash
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

APP_USER="ubuntu"
APP_HOME="/home/ubuntu"
ENV_FILE="/etc/springbootapp.env"
API_REPO_URL="https://github.com/feliven/Java-criando-API-conectando-ao-front-end.git"
API_REPO_DIR="$APP_HOME/Java-criando-API-conectando-ao-front-end"
JPA_REPO_URL="https://github.com/feliven/Java-persistencia-dados-consultas-Spring-Data-JPA.git"
JPA_REPO_DIR="$APP_HOME/Spring-Data-JPA-persistencia-dados-consultas"
DOMAIN="java.felipeventura.top"

# Configura swap de 4 GB (necessario para builds em VM com 1 GB de RAM)
swapoff -a || true
rm -f /swapfile
fallocate -l 4G /swapfile
chmod 600 /swapfile
mkswap /swapfile
swapon /swapfile
sed -i '/swapfile/d' /etc/fstab
echo '/swapfile none swap sw 0 0' >> /etc/fstab
sysctl -w vm.swappiness=10
mkdir -p /etc/sysctl.d
echo 'vm.swappiness=10' > /etc/sysctl.d/99-swappiness.conf

# Atualiza pacotes e instala dependencias
apt-get update
apt-get upgrade -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold"
apt-get install -y \
  curl \
  git \
  postgresql \
  postgresql-contrib \
  openjdk-21-jdk \
  maven \
  nginx

# Aguarda a transferencia dos arquivos de configuracao via gcloud compute scp
SECRETS_DIR="$APP_HOME/.startup-secrets"
SECRETS_READY_FILE="$SECRETS_DIR/.ready"
for attempt in $(seq 1 300); do
  if [ -f "$SECRETS_READY_FILE" ]; then
    break
  fi
  sleep 2
done
if [ ! -f "$SECRETS_READY_FILE" ]; then
  echo "Erro: arquivos de configuracao nao foram transferidos via gcloud compute scp" >&2
  exit 1
fi

install -o root -g "$APP_USER" -m 0640 "$SECRETS_DIR/springbootapp.env.upload" "$ENV_FILE"
mkdir -p /etc/ssl/cloudflare
install -o root -g root -m 0400 "$SECRETS_DIR/top.pem.upload" /etc/ssl/cloudflare/top.pem
install -o root -g root -m 0600 "$SECRETS_DIR/top.key.upload" /etc/ssl/cloudflare/top.key
rm -f \
  "$SECRETS_DIR/springbootapp.env.upload" \
  "$SECRETS_DIR/top.pem.upload" \
  "$SECRETS_DIR/top.key.upload" \
  "$SECRETS_READY_FILE"
rmdir "$SECRETS_DIR"

chown "root:$APP_USER" "$ENV_FILE"
chmod 640 "$ENV_FILE"
set -a
. "$ENV_FILE"
set +a
: "${DB_HOST:?DB_HOST ausente no arquivo de ambiente}"
: "${DB_NAME:?DB_NAME ausente no arquivo de ambiente}"
: "${DB_USER:?DB_USER ausente no arquivo de ambiente}"
: "${DB_PASSWORD:?DB_PASSWORD ausente no arquivo de ambiente}"
: "${REQUESTY_KEY:?REQUESTY_KEY ausente no arquivo de ambiente}"

# Garante o PostgreSQL ativo e configura usuarios, banco e acesso
systemctl enable --now postgresql

sudo -u postgres psql \
  -v db_user="$DB_USER" \
  -v db_password="$DB_PASSWORD" \
  -v db_name="$DB_NAME" <<'EOF'
SELECT format('CREATE ROLE %I LOGIN', :'db_user')
WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = :'db_user') \gexec
ALTER ROLE :"db_user" WITH LOGIN PASSWORD :'db_password';
SELECT format('CREATE DATABASE %I OWNER %I', :'db_name', :'db_user')
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = :'db_name') \gexec
GRANT ALL PRIVILEGES ON DATABASE :"db_name" TO :"db_user";
EOF

sudo -u postgres psql -d "$DB_NAME" -v db_user="$DB_USER" <<'EOF'
GRANT ALL ON SCHEMA public TO :"db_user";
GRANT CREATE ON SCHEMA public TO :"db_user";
EOF

PG_CONF_DIR=$(find /etc/postgresql -maxdepth 2 -type d -name "main" | sort -V | tail -n 1)
if [ -z "$PG_CONF_DIR" ]; then
  echo "Erro: diretorio de configuracao do PostgreSQL nao encontrado em /etc/postgresql" >&2
  exit 1
fi

if grep -qE '^[#[:space:]]*listen_addresses[[:space:]]*=' "$PG_CONF_DIR/postgresql.conf"; then
  sed -i "s/^[#[:space:]]*listen_addresses[[:space:]]*=.*/listen_addresses = 'localhost'/" "$PG_CONF_DIR/postgresql.conf"
else
  echo "listen_addresses = 'localhost'" >> "$PG_CONF_DIR/postgresql.conf"
fi

PG_HBA_TMP=$(mktemp)
awk -v db_name="$DB_NAME" -v db_user="$DB_USER" \
  '$1 == "host" && $2 == db_name && $3 == db_user { next } { print }' \
  "$PG_CONF_DIR/pg_hba.conf" > "$PG_HBA_TMP"
cat >> "$PG_HBA_TMP" <<EOF
host    $DB_NAME    $DB_USER    127.0.0.1/32    scram-sha-256
host    $DB_NAME    $DB_USER    ::1/128         scram-sha-256
EOF
chown --reference="$PG_CONF_DIR/pg_hba.conf" "$PG_HBA_TMP"
chmod --reference="$PG_CONF_DIR/pg_hba.conf" "$PG_HBA_TMP"
mv "$PG_HBA_TMP" "$PG_CONF_DIR/pg_hba.conf"

systemctl restart postgresql

# Clona e compila a API Spring Boot
if [ ! -d "$API_REPO_DIR" ]; then
  git clone "$API_REPO_URL" "$API_REPO_DIR"
fi
chown -R "$APP_USER:$APP_USER" "$API_REPO_DIR"
sudo -u "$APP_USER" -H bash -lc "cd '$API_REPO_DIR' && mvn clean package -Dmaven.test.skip=true"

# Cria e inicia o servico systemd da API Spring Boot
cat <<EOF > /etc/systemd/system/springbootapp.service
[Unit]
Description=Spring Web Application
After=syslog.target network.target postgresql.service
Requires=postgresql.service

[Service]
User=$APP_USER
ExecStart=/usr/bin/java -jar $API_REPO_DIR/target/screenmatch-0.0.1-SNAPSHOT.jar
SuccessExitStatus=143
Restart=always
RestartSec=10

EnvironmentFile=$ENV_FILE

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now springbootapp.service

# Exporta variaveis de ambiente no .bashrc do usuario ubuntu
BASHRC_FILE="$APP_HOME/.bashrc"
touch "$BASHRC_FILE"
sed -i '/^# BEGIN ALURA_SERIES ENV$/,/^# END ALURA_SERIES ENV$/d' "$BASHRC_FILE"
cat <<EOF >> "$BASHRC_FILE"
# BEGIN ALURA_SERIES ENV
if [ -r "$ENV_FILE" ]; then
  set -a
  . "$ENV_FILE"
  set +a
fi
# END ALURA_SERIES ENV
EOF
chown "$APP_USER:$APP_USER" "$BASHRC_FILE"

# Clona e compila o projeto CLI Spring Data JPA (pronto para execucao interativa via SSH)
if [ ! -d "$JPA_REPO_DIR" ]; then
  TMP_JPA_DIR="$APP_HOME/Java-persistencia-dados-consultas-Spring-Data-JPA"
  rm -rf "$TMP_JPA_DIR"
  git clone "$JPA_REPO_URL" "$TMP_JPA_DIR"
  mv "$TMP_JPA_DIR" "$JPA_REPO_DIR"
fi
chown -R "$APP_USER:$APP_USER" "$JPA_REPO_DIR"
sudo -u "$APP_USER" -H bash -lc "cd '$JPA_REPO_DIR' && mvn clean package -Dmaven.test.skip=true"

# Descobre o IP publico da VM para server_name do Nginx
PUBLIC_IP=$(curl -fsS --retry 5 --retry-delay 2 https://api.ipify.org || curl -fsS --retry 5 --retry-delay 2 https://ifconfig.me || true)
if [ -n "$PUBLIC_IP" ]; then
  NGINX_SERVER_NAMES="$PUBLIC_IP $DOMAIN"
else
  NGINX_SERVER_NAMES="$DOMAIN"
fi

# Configura Nginx (redirect HTTP -> HTTPS, frontend estatico e proxy reverso para /api/)
cat <<EOF > "/etc/nginx/sites-available/$DOMAIN"
# Redirect HTTP (Port 80) to HTTPS (Port 443)
server {
    listen 80 default_server;
    server_name $NGINX_SERVER_NAMES;
    return 301 https://\$host\$request_uri;
}

# Serve Frontend & Proxy Java API over HTTPS (Port 443)
server {
    listen 443 ssl default_server;
    server_name $NGINX_SERVER_NAMES;

    ssl_certificate /etc/ssl/cloudflare/top.pem;
    ssl_certificate_key /etc/ssl/cloudflare/top.key;

    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;

    # Path to your static frontend files
    root $API_REPO_DIR/frontend;
    index index.html index.htm;

    location / {
        # Tries to serve file directly, falls back to index.html (useful for Single Page Apps)
        try_files \$uri \$uri/ /index.html;
    }

    # Proxy requests sent to /api/ directly to Java running on port 8080
    location /api/ {
        proxy_pass http://127.0.0.1:8080/;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF

rm -f /etc/nginx/sites-enabled/default
ln -sf "/etc/nginx/sites-available/$DOMAIN" "/etc/nginx/sites-enabled/$DOMAIN"
chmod 755 "$APP_HOME" "$API_REPO_DIR" "$API_REPO_DIR/frontend"
chmod -R a+rX "$API_REPO_DIR/frontend"
nginx -t
systemctl enable --now nginx
systemctl restart nginx
