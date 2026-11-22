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

# Static auto-unseal key (32 random bytes generated once on the host at /etc/openbao/unseal.key)
seal "static" {
  current_key_id = "homelab-v1"
  current_key    = "file:///openbao/unseal.key"
}

api_addr     = "http://127.0.0.1:8200"
cluster_addr = "http://127.0.0.1:8201"
