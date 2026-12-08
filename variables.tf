variable "region" {
  type    = string
  default = "us-east1"
}

variable "zone" {
  type    = string
  default = "us-east1-b"
}

variable "project_id" {
  type    = string
  default = "free-tier-reddit-tip"
}

variable "env_content" {
  description = "Conteudo KEY=VALUE com DB_HOST, DB_NAME, DB_USER, DB_PASSWORD e REQUESTY_KEY; restrinja acesso ao tfvars e ao state."
  type        = string
  sensitive   = true

  validation {
    condition = alltrue([
      for key in ["SUPABASE_URL", "SUPABASE_ANON_KEY"] :
      can(regex("(?m)^${key}=.+$", var.env_content))
    ]) && !can(regex("(?m)^(SUPABASE_ANON_KEY)=CHANGE_ME.*$", var.env_content))
    error_message = "env_content deve conter SUPABASE_URL e SUPABASE_ANON_KEY; substitua os valores CHANGE_ME por valores novos."
  }
}

variable "ssl_cert" {
  description = "Conteudo do certificado SSL armazenado no tfvars."
  type        = string
  sensitive   = true
}

variable "ssl_key" {
  description = "Conteudo da chave privada SSL; restrinja acesso ao tfvars e ao state."
  type        = string
  sensitive   = true
}
