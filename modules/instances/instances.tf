resource "google_compute_instance" "tf-instance-1" {
  name         = "tf-instance-1"
  machine_type = "e2-micro"

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-minimal-2604-lts-amd64"
    }
  }

  network_interface {
    network    = "tf-vpc-alura-gcp-ace"
    subnetwork = "subnet-01"
    access_config {
      network_tier = "STANDARD"
    }
  }

  metadata_startup_script = <<-EOT
    #!/bin/bash
    apt update
    apt install nginx -y
    EOT

  allow_stopping_for_update = true
}

resource "google_compute_instance" "tf-instance-2" {
  name         = "tf-instance-2"
  machine_type = "e2-micro"

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-minimal-2604-lts-amd64"
    }
  }

  network_interface {
    network    = "tf-vpc-alura-gcp-ace"
    subnetwork = "subnet-02"
    access_config {
      network_tier = "STANDARD"
    }
  }

  metadata_startup_script = <<-EOT
    #!/bin/bash
    apt update
    apt install nginx -y
    EOT

  allow_stopping_for_update = true
}
