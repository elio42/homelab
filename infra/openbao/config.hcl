ui = true
disable_mlock = true

storage "file" {
  path = "/openbao/file"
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
