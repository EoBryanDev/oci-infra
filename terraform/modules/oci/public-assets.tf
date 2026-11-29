# Bucket publico de assets (ADR 0003 do app repo, D-221-6): UM bucket para todos os projetos
# pessoais do dono, cada projeto escreve so no seu prefixo. `ObjectReadWithoutList` torna TODO
# objeto legivel por qualquer um (listagem negada): so entram assets publicos por design,
# nunca backups, state ou arquivos privados. Namespace: data.oci_objectstorage_namespace.this
# (backups.tf). Always Free: Standard conta no pool de 20 GB compartilhado com pg-backups.
# Sem PAR, sem CORS, sem usuario/chave para apps (SR-BKT-1..3). Escrita so pela identidade
# pessoal do dono (SR-BKT-2); a policy de backup foi escopada antes (EOB-205, SEC-002).
resource "oci_objectstorage_bucket" "public_assets" {
  compartment_id = var.compartment_id
  name           = var.public_assets_bucket
  namespace      = data.oci_objectstorage_namespace.this.namespace
  access_type    = "ObjectReadWithoutList"
  storage_tier   = "Standard"
  auto_tiering   = "Disabled"
  versioning     = "Enabled"
}

# O servico Object Storage executa o lifecycle em nome do bucket: precisa desta policy
# (escopada ao bucket). Policy no tenancy (compartment_id e o root, como em iam.tf).
resource "oci_identity_policy" "public_assets_lifecycle" {
  compartment_id = var.compartment_id
  description    = "Permite ao servico Object Storage aplicar o lifecycle no bucket ${var.public_assets_bucket}"
  name           = "objectstorage-lifecycle-${var.public_assets_bucket}"
  statements = [
    "Allow service objectstorage-${var.region} to manage object-family in tenancy where target.bucket.name='${var.public_assets_bucket}'",
  ]
}

# Versoes anteriores (overwrite/delete) apagadas 30 dias depois de virarem anteriores.
resource "oci_objectstorage_object_lifecycle_policy" "public_assets" {
  namespace = data.oci_objectstorage_namespace.this.namespace
  bucket    = oci_objectstorage_bucket.public_assets.name

  rules {
    name        = "delete-previous-versions-30d"
    action      = "DELETE"
    is_enabled  = true
    target      = "previous-object-versions"
    time_amount = 30
    time_unit   = "DAYS"
  }

  depends_on = [oci_identity_policy.public_assets_lifecycle]
}
