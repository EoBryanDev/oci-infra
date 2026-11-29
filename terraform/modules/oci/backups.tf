# Backups do Postgres (CNPG barman via S3-compatível). Tudo free (20GB OS).
# Credenciais S3 saem em outputs sensitive -> GH Secrets -> role Ansible.
# NUNCA commitar valores: só nomes passam pelo Git.
data "oci_objectstorage_namespace" "this" {
  compartment_id = var.compartment_id
}

resource "oci_objectstorage_bucket" "pg_backups" {
  compartment_id = var.compartment_id
  name           = var.pg_backup_bucket
  namespace      = data.oci_objectstorage_namespace.this.namespace
  versioning     = "Enabled"
}

resource "oci_identity_user" "backup_svc" {
  compartment_id = var.compartment_id
  description    = "Usuario de servico para backups do Postgres no Object Storage"
  name           = "pg-backup-svc-user"
  email          = "pg-backup-svc@dev.com"
}

resource "oci_identity_group" "backup_svc" {
  compartment_id = var.compartment_id
  description    = "Grupo de servico para backups do Postgres"
  name           = "pg-backup-svc-group"
}

resource "oci_identity_user_group_membership" "backup_svc" {
  group_id = oci_identity_group.backup_svc.id
  user_id  = oci_identity_user.backup_svc.id
}

# SEC-002 / EOB-205: escopo minimo, somente o bucket de backups.
# Doc de policies do Object Storage: target.bucket.name vale para buckets e objects, mas NAO
# para CreateBucket nem para operacoes multi-bucket (ListBuckets). Por isso `manage buckets`
# foi removido: o bucket e criado pelo Terraform (pipeline), nao pelo usuario de backup.
# - manage objects: CNPG/barman escreve, lista e apaga objetos (retencao) no bucket.
# - read buckets: HeadBucket/GetBucket/ListMultipartUploads do bucket (sem UPDATE/DELETE/PAR).
# Efeito colateral aceito: ListBuckets (sem bucket alvo) deixa de funcionar para este grupo.
resource "oci_identity_policy" "backup_svc" {
  compartment_id = var.compartment_id
  description    = "Permite ao backup gerenciar objetos somente do bucket ${var.pg_backup_bucket}"
  name           = "pg-backup-svc-policy"
  statements = [
    "Allow group ${oci_identity_group.backup_svc.name} to manage objects in tenancy where target.bucket.name='${var.pg_backup_bucket}'",
    "Allow group ${oci_identity_group.backup_svc.name} to read buckets in tenancy where target.bucket.name='${var.pg_backup_bucket}'",
  ]
}

resource "oci_identity_customer_secret_key" "backup_svc" {
  display_name = "pg-backup-s3"
  user_id      = oci_identity_user.backup_svc.id
}
