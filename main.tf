terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
  zone    = var.zone
}

resource "google_compute_firewall" "allow_http" {
  name          = "allow-http"
  network       = "default"
  direction     = "INGRESS"
  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["http-server"]

  allow {
    protocol = "tcp"
    ports    = ["80"]
  }
}

resource "google_compute_firewall" "allow_https" {
  name          = "allow-https"
  network       = "default"
  direction     = "INGRESS"
  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["https-server"]

  allow {
    protocol = "tcp"
    ports    = ["443"]
  }
}

resource "google_compute_instance" "free-tier-vm" {
  name         = "free-tier-vm"
  machine_type = "e2-micro"
  zone         = var.zone

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-minimal-2604-lts-amd64"
      size  = 20
    }
  }

  scheduling {
    provisioning_model = "STANDARD"
    preemptible        = false
  }

  network_interface {
    network = "default"

    access_config {
      // Ephemeral public IP
      network_tier = "STANDARD"
    }
  }

  tags = ["http-server", "https-server"]

  # Envia apenas o script de inicializacao; os segredos sao transferidos via gcloud.
  metadata_startup_script = file("scripts/startup.sh")

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      set -euo pipefail
      umask 077
      temp_dir="$(mktemp -d)"
      trap 'rm -rf "$temp_dir"' EXIT

      printf '%s' "$ENV_CONTENT" > "$temp_dir/springbootapp.env.upload"
      printf '%s' "$SSL_CERT" > "$temp_dir/top.pem.upload"
      printf '%s' "$SSL_KEY" > "$temp_dir/top.key.upload"
      unset ENV_CONTENT SSL_CERT SSL_KEY

      gcloud compute ssh "ubuntu@${self.name}" \
        --project="${var.project_id}" \
        --zone="${var.zone}" \
        --command="mkdir -p /home/ubuntu/.startup-secrets && chmod 700 /home/ubuntu/.startup-secrets"

      gcloud compute scp \
        --project="${var.project_id}" \
        --zone="${var.zone}" \
        "$temp_dir/springbootapp.env.upload" \
        "$temp_dir/top.pem.upload" \
        "$temp_dir/top.key.upload" \
        "ubuntu@${self.name}:/home/ubuntu/.startup-secrets/"

      gcloud compute ssh "ubuntu@${self.name}" \
        --project="${var.project_id}" \
        --zone="${var.zone}" \
        --command="touch /home/ubuntu/.startup-secrets/.ready"
    EOT

    environment = {
      ENV_CONTENT = var.env_content
      SSL_CERT    = var.ssl_cert
      SSL_KEY     = var.ssl_key
    }
  }
}

output "public_ip" {
  value = google_compute_instance.free-tier-vm.network_interface[0].access_config[0].nat_ip
}

output "instance_name" {
  value = google_compute_instance.free-tier-vm.name
}

output "project_id" {
  value = var.project_id
}

output "zone" {
  value = var.zone
}
