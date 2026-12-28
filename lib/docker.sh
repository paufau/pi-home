#!/usr/bin/env bash
# What a container has now, read with `docker container inspect`. Everything prints nothing when
# there is no such container. Mounts are lines of "<host path> <container path>".

has_container() { docker container inspect "$1" >/dev/null 2>&1; }

is_container_running() { [[ "$(docker container inspect -f '{{.State.Running}}' "$1" 2>/dev/null)" == true ]]; }

get_container_mounts() {
  docker container inspect -f '{{range .Mounts}}{{.Source}} {{.Destination}}{{"\n"}}{{end}}' "$1" 2>/dev/null || true
}

# has_mount <mounts> <host path> <container path>
has_mount() { grep -qxF "$2 $3" <<<"$1"; }

# get_mount_source <mounts> <container path>: the host path mounted there; empty if nothing is.
get_mount_source() { awk -v target="$2" '$2 == target { print $1 }' <<<"$1"; }

# get_container_env <container> <NAME>
get_container_env() {
  local env
  env="$(docker container inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$1" 2>/dev/null || true)"
  sed -n "s/^$2=//p" <<<"$env"
}

# get_published_port <container> <container port>: the host port it is published on; empty if it is not.
get_published_port() {
  local ports
  ports="$(docker container port "$1" "$2/tcp" 2>/dev/null || true)"
  sed -n '1s/.*://p' <<<"$ports"
}

assert_docker() {
  if ! has_command docker; then
    die "docker not found: run the casaos module first"
  fi
}
