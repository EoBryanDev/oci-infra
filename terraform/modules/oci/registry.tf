# OCIR: 3 repositorios privados (ADR 0014 do app repo).
# Imutabilidade nao e suportada pela API do OCIR hoje (400 no create: "Setting isImmutable
# is not currently supported"); a mutabilidade de tags e mitigada por deploy somente por
# digest (ADR 0014 / threat model SR-REG-1, a ser emendado pelo app repo).
# Sem usuarios/grupos/policies: a credencial do synit e reaproveitada (DEC-0014-A).
# Namespace reutiliza data.oci_objectstorage_namespace.this (backups.tf).
locals {
  ocir_repositories = toset([
    "portfolio-web",
    "portfolio-api",
    "portfolio-api-migrator",
  ])
}

resource "oci_artifacts_container_repository" "portfolio" {
  for_each = local.ocir_repositories

  compartment_id = var.compartment_id
  display_name   = each.key
  is_public      = false
}
