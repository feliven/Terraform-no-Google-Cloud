resource "google_storage_bucket" "tf-bucket-alura-gcp-ace" {
  name                        = "tf-bucket-alura-gcp-ace"
  location                    = "US"
  force_destroy               = true
  uniform_bucket_level_access = true
}
