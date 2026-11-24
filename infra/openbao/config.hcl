ui = true
disable_mlock = true

storage "raft" {
  path    = "/openbao/file"
  node_id = "homelab-1"
}

listener "tcp" {
  address     = "0.0.0.0:8200"
  tls_disable = 1
}

# Static auto-unseal key (decrypted into RAM at /run/openbao/unseal.key from TPM 2.0 on boot)
seal "static" {
  current_key_id = "homelab-v1"
  current_key    = "file:///openbao/unseal.key"
}

api_addr     = "http://127.0.0.1:8200"
cluster_addr = "http://127.0.0.1:8201"
