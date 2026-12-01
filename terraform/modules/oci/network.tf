resource "oci_core_vcn" "k3s_vcn" {
  compartment_id = var.compartment_id
  cidr_blocks    = ["10.0.0.0/16"]
  display_name   = "k3s-vcn"
}

resource "oci_core_internet_gateway" "igw" {
  compartment_id = var.compartment_id
  vcn_id         = oci_core_vcn.k3s_vcn.id
  enabled        = true
}

resource "oci_core_route_table" "public_rt" {
  compartment_id = var.compartment_id
  vcn_id         = oci_core_vcn.k3s_vcn.id
  route_rules {
    network_entity_id = oci_core_internet_gateway.igw.id
    destination       = "0.0.0.0/0"
  }
}

data "cloudflare_ip_ranges" "cf" {}

locals {
  cf_ports = [80, 443]
  cf_ingress_rules = [
    for p in setproduct(sort(data.cloudflare_ip_ranges.cf.ipv4_cidr_blocks), local.cf_ports) :
    { cidr = p[0], port = p[1] }
  ]
}

resource "oci_core_security_list" "k3s_sec_list" {
  compartment_id = var.compartment_id
  vcn_id         = oci_core_vcn.k3s_vcn.id

  lifecycle {
    precondition {
      condition     = length(data.cloudflare_ip_ranges.cf.ipv4_cidr_blocks) > 0
      error_message = "A lista de IPv4 da Cloudflare veio vazia: abortando para nao remover o acesso HTTP/HTTPS."
    }
    precondition {
      # 3 regras fixas (SSH, 10.0.0.0/16, 6443) + regras CF; limite OCI = 200 ingress por security list
      condition     = length(local.cf_ingress_rules) + 3 < 200
      error_message = "Security list excederia o limite de 200 regras de ingress da OCI: reduza as portas/CIDRs da Cloudflare."
    }
  }

  # Regra de saída (Egress) - Libera tudo
  egress_security_rules {
    destination = "0.0.0.0/0"
    protocol    = "all"
  }

  # Regra de entrada (Ingress) - SSH exclusivo do seu IP
  ingress_security_rules {
    source   = var.meu_ip
    protocol = "6" # TCP
    tcp_options {
      min = 22
      max = 22
    }
  }

  # HTTP/HTTPS somente dos IPv4 da Cloudflare (ADR 0011, opcao A): uma regra por CIDR e porta.
  dynamic "ingress_security_rules" {
    for_each = local.cf_ingress_rules
    content {
      source      = ingress_security_rules.value.cidr
      protocol    = "6"
      description = "Cloudflare edge porta ${ingress_security_rules.value.port}"
      tcp_options {
        min = ingress_security_rules.value.port
        max = ingress_security_rules.value.port
      }
    }
  }

  ingress_security_rules {
    source      = "10.0.0.0/16"
    protocol    = "all"
    description = "Comunicacao interna do cluster K3s"
  }

  ingress_security_rules {
    source   = var.meu_ip_adm
    protocol = "6" # TCP
    tcp_options {
      min = 6443
      max = 6443
    }
  }
}

resource "oci_core_subnet" "k3s_subnet" {
  compartment_id    = var.compartment_id
  vcn_id            = oci_core_vcn.k3s_vcn.id
  cidr_block        = "10.0.0.0/24"
  route_table_id    = oci_core_route_table.public_rt.id
  security_list_ids = [oci_core_security_list.k3s_sec_list.id]
}