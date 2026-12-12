#!/usr/bin/env bash
# Hook de deploy do Nodra em host com Podman, chamado por .github/workflows/deploy.yml via SSH.
set -Eeuo pipefail

usage() {
  cat <<'EOF'
Hook de deploy do Nodra por digest (Podman)

Uso:
  nodra-deploy-hook.sh apply <release-manifest.json> <arquivo-token> <usuário-registro>
  nodra-deploy-hook.sh check <release-manifest.json> <versão-esperada>
  nodra-deploy-hook.sh --help

apply valida o manifesto, baixa as cinco imagens ghcr.io/altivy-it/nodra-* pelos
digests, cria o backup coordenado (dump PostgreSQL + vaults/ e bff-keys/ com
checksums), executa nodra-migrations, recria somente os serviços cuja imagem
mudou e aguarda o health check. É idempotente: sem mudança de imagem, nada é
parado, migrado ou recriado. check confirma versão, digests, estado dos
containers e a resposta pela borda.

Dependências: bash 4+, podman 4+, um provider Compose v2 (podman compose),
python3 e curl.

Configuração (NODRA_DEPLOY_CONFIG, padrão ~/.config/nodra-deploy/deploy.env),
lida como shell e mantida fora do repositório:
  COMPOSE_DIR=/srv/nodra                  # diretório do Compose; recebe compose-release.yaml
  COMPOSE_FILES="compose.yaml"            # arquivos base, separados por espaço
  ENV_FILE=/srv/nodra/nodra.env           # --env-file do Compose; vários separados por espaço
  PROJECT=nodra                           # nome do projeto Compose
  COMPOSE_COMMAND="podman compose"        # opcional
  SERVICES="nodra-api=api nodra-bff=bff nodra-worker=worker nodra-web=web"  # opcional
  WRITERS="bff api worker"                # opcional; parados durante o backup
  ORDER="web bff worker api"              # opcional; ordem de remoção dos containers antigos
  MIGRATIONS_NETWORK=identity-client      # rede que alcança o PostgreSQL
  MIGRATIONS_ENV_FILE=/srv/nodra/migrator.env  # contém ALTIVY_DESIGNTIME_CONNECTION_STRING
  POSTGRES_CONTAINER=altivy-identity-postgres-1
  POSTGRES_DATABASE=altivy                # opcional
  DATA_ROOT=/srv/nodra/data               # contém vaults/ e bff-keys/
  BACKUP_DIR=/srv/nodra/data/backups      # opcional; padrão DATA_ROOT/backups
  HELPER_IMAGE=docker.io/lzocateli/dotnet-aspnet:10.0.11-noble  # opcional
  HEALTH_URL=https://host/nodra/bff/session   # deve responder "authenticated":false
  HEALTH_CA_FILE=/srv/nodra/rootCA.pem    # opcional

Códigos de saída: 0 sucesso; 1 configuração; 2 uso; 3 manifesto rejeitado;
4 backup; 5 migrations; 6 registro, recriação ou health check; 7 verificação.
Nenhum secret ou token é impresso.

Exemplos:
  nodra-deploy-hook.sh apply /tmp/rel/release-manifest.json /tmp/rel/token deploy-bot
  nodra-deploy-hook.sh check /tmp/rel/release-manifest.json 0.2.0

Documentação: docs/runbooks/deploy-projeto.md
EOF
}

fail() { printf 'Erro: %s\n' "$2" >&2; exit "$1"; }

case "${1:-}" in
  -h | --help) usage; exit 0 ;;
  apply | check) ;;
  *) printf 'Uso inválido. Use --help.\n' >&2; exit 2 ;;
esac

mode=$1
manifest=${2:-}
[[ -f "$manifest" ]] || fail 2 "manifesto ausente: ${manifest:-<vazio>}. Use --help."

config=${NODRA_DEPLOY_CONFIG:-$HOME/.config/nodra-deploy/deploy.env}
[[ -f "$config" ]] || fail 1 "configuração ausente: $config. Use --help."
# shellcheck source=/dev/null
. "$config"
for required in COMPOSE_DIR COMPOSE_FILES ENV_FILE PROJECT HEALTH_URL; do
  [[ -n "${!required:-}" ]] || fail 1 "$required ausente em $config. Use --help."
done
COMPOSE_COMMAND=${COMPOSE_COMMAND:-podman compose}
SERVICES=${SERVICES:-nodra-api=api nodra-bff=bff nodra-worker=worker nodra-web=web}
WRITERS=${WRITERS:-bff api worker}
ORDER=${ORDER:-web bff worker api}
POSTGRES_DATABASE=${POSTGRES_DATABASE:-altivy}
HELPER_IMAGE=${HELPER_IMAGE:-docker.io/lzocateli/dotnet-aspnet:10.0.11-noble}
auth_file=

# Linhas "<nome> <referência>@<digest> <versão>". Recusa qualquer imagem fora de ghcr.io/altivy-it/nodra-*.
entries() {
  python3 - "$manifest" <<'PY'
import json, re, sys
expected = ["nodra-api", "nodra-bff", "nodra-worker", "nodra-web", "nodra-migrations"]
try:
    with open(sys.argv[1], encoding="utf-8") as stream:
        manifest = json.load(stream)
    if manifest.get("repository") != "altivy-it/nodra":
        sys.exit("repositório do manifesto não permitido")
    version = manifest.get("version", "")
    if not isinstance(version, str) or not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?", version):
        sys.exit("versão inválida")
    containers = [a for a in manifest["artifacts"] if a.get("kind") == "container"]
except (OSError, ValueError, KeyError, TypeError, AttributeError):
    sys.exit("manifesto ilegível")
names = [a.get("name") for a in containers]
if sorted(map(str, names)) != sorted(expected):
    sys.exit("o manifesto deve conter exatamente as imagens " + ", ".join(expected))
for artifact in containers:
    name = artifact["name"]
    if artifact.get("reference") != f"ghcr.io/altivy-it/{name}":
        sys.exit(f"referência não permitida para {name}")
    if not re.fullmatch(r"sha256:[0-9a-f]{64}", str(artifact.get("digest"))):
        sys.exit(f"digest inválido para {name}")
    print(name, f"{artifact['reference']}@{artifact['digest']}", version)
PY
}

# Lista materializada: numa substituição de processo o bash descartaria o código de saída da validação.
load_entries() {
  entry_list=$(entries) || fail 3 "manifesto rejeitado; nada aplicado."
}

reference_of() { awk -v name="$1" '$1 == name { print $2 }' <<< "$entry_list"; }
version_of() { awk 'NR == 1 { print $3 }' <<< "$entry_list"; }
service_of() { local pair; for pair in $SERVICES; do [[ ${pair%%=*} == "$1" ]] && { echo "${pair#*=}"; return; }; done; return 0; }
service_names() { local pair; for pair in $SERVICES; do echo "${pair#*=}"; done; }

compose() {
  local args=() file
  for file in $ENV_FILE; do args+=(--env-file "$file"); done
  args+=(-p "$PROJECT")
  for file in $COMPOSE_FILES; do args+=(-f "$file"); done
  args+=(-f compose-release.yaml)
  # shellcheck disable=SC2086
  (cd "$COMPOSE_DIR" && $COMPOSE_COMMAND "${args[@]}" "$@")
}

container_of() {
  podman ps -a --filter "label=com.docker.compose.project=$PROJECT" \
    --filter "label=com.docker.compose.service=$1" --format '{{.ID}}' | head -n 1
}
running_image() {
  local id; id=$(container_of "$1")
  if [[ -n "$id" ]]; then podman inspect -f '{{.Image}}' "$id" 2>/dev/null || true; fi
}
image_id() { podman image inspect -f '{{.Id}}' "$1" 2>/dev/null || true; }

edge_healthy() {
  local args=(--fail --silent --max-time 10) response
  if [[ -n "${HEALTH_CA_FILE:-}" ]]; then args+=(--cacert "$HEALTH_CA_FILE"); fi
  response=$(curl "${args[@]}" "$HEALTH_URL" 2>/dev/null) || return 1
  [[ "$response" == *'"authenticated":false'* ]]
}

service_state() {
  local id; id=$(container_of "$1")
  if [[ -z "$id" ]]; then echo ausente; return; fi
  podman inspect -f '{{if .State.Health}}{{if .State.Health.Status}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}{{else}}{{.State.Status}}{{end}}' "$id" 2>/dev/null || echo ausente
}

wait_healthy() {
  local service ready attempt
  for attempt in $(seq 1 60); do
    ready=true
    for service in $(service_names); do
      case "$(service_state "$service")" in healthy | running) ;; *) ready=false ;; esac
    done
    if [[ $ready == true ]] && edge_healthy; then return 0; fi
    if [[ $attempt -lt 60 ]]; then sleep 3; fi
  done
  return 1
}

# Mesmo formato de tools/scripts/start-self-hosted.ps1, consumido por test-self-hosted-recovery.ps1.
backup() {
  [[ -n "${POSTGRES_CONTAINER:-}" && -n "${DATA_ROOT:-}" ]] || fail 1 "POSTGRES_CONTAINER e DATA_ROOT são obrigatórios. Use --help."
  local backup_dir=${BACKUP_DIR:-$DATA_ROOT/backups} backup_id postgres_image
  backup_id="$(date -u +%Y%m%dT%H%M%S)-$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')"
  postgres_image=$(podman inspect -f '{{.Image}}' "$POSTGRES_CONTAINER") || return 1
  postgres_image="sha256:${postgres_image#sha256:}"
  (umask 077 && mkdir -p "$backup_dir") || return 1
  (umask 077 && podman exec -e PGDATABASE="$POSTGRES_DATABASE" "$POSTGRES_CONTAINER" \
    sh -c 'exec pg_dump -U "$POSTGRES_USER" -d "$PGDATABASE" --format=custom' > "$backup_dir/$backup_id.dump") || return 1
  (umask 077 && printf '{"backupId":"%s","createdAtUtc":"%s","projectName":"%s","postgresImageId":"%s"}' \
    "$backup_id" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$PROJECT" "$postgres_image" > "$backup_dir/$backup_id.metadata.json") || return 1
  # O tar roda como root no container porque vaults/ e bff-keys/ pertencem ao uid da aplicação.
  podman run --rm --network none --user 0:0 --volume "$DATA_ROOT:/data:ro" --volume "$backup_dir:/backups" \
    --entrypoint /bin/sh "$HELPER_IMAGE" -ec "umask 077; id=$backup_id; cd /data
      find vaults bff-keys -type f -print0 | sort -z | xargs -0 -r sha256sum > /backups/\$id.files.sha256
      tar -czf /backups/\$id.tar.gz -C /data vaults bff-keys
      cd /backups; sha256sum \$id.dump \$id.tar.gz \$id.metadata.json > \$id.sha256
      sha256sum --check --quiet \$id.sha256; chmod 0600 \$id.*" > /dev/null || return 1
  echo "Backup coordenado verificado (ID $backup_id)."
}

writers_stopped=false
restart_writers() {
  # shellcheck disable=SC2086
  if [[ $writers_stopped == true ]]; then compose start $WRITERS > /dev/null 2>&1 || true; fi
}

apply() {
  local token=$1 user=$2 name reference service id stale=()
  [[ -f "$token" ]] || fail 2 "arquivo do token ausente. Use --help."
  load_entries
  auth_file=$(mktemp "${TMPDIR:-/tmp}/nodra-deploy-auth.XXXXXX")
  trap 'rm -f "$auth_file" "$COMPOSE_DIR/compose-release.yaml.new" "$COMPOSE_DIR/compose-release.yaml.previous"' EXIT
  podman login ghcr.io --username "$user" --password-stdin --authfile "$auth_file" < "$token" > /dev/null 2>&1 ||
    fail 6 "login no registro falhou."
  while read -r name reference _; do
    podman pull --quiet --authfile "$auth_file" "$reference" > /dev/null || fail 6 "pull falhou para $name."
    service=$(service_of "$name")
    if [[ -n "$service" && "$(running_image "$service")" != "$(image_id "$reference")" ]]; then stale+=("$service"); fi
  done <<< "$entry_list"

  if [[ ${#stale[@]} -eq 0 ]]; then
    echo "Todos os serviços já rodam os digests da release $(version_of); nada recriado."
    return
  fi

  {
    echo "# Gerado por nodra-deploy-hook.sh: imagens da release $(version_of) por digest."
    echo "services:"
    while read -r name reference _; do
      service=$(service_of "$name")
      if [[ -n "$service" ]]; then printf '  %s:\n    image: %s\n    pull_policy: never\n' "$service" "$reference"; fi
    done <<< "$entry_list"
  } > "$COMPOSE_DIR/compose-release.yaml.new"
  # Na primeira execução, o override precisa existir para o compose parar os writers atuais.
  if [[ ! -f "$COMPOSE_DIR/compose-release.yaml" ]]; then cp "$COMPOSE_DIR/compose-release.yaml.new" "$COMPOSE_DIR/compose-release.yaml"; fi
  [[ -n "${MIGRATIONS_NETWORK:-}" && -f "${MIGRATIONS_ENV_FILE:-}" ]] || fail 1 "MIGRATIONS_NETWORK e MIGRATIONS_ENV_FILE são obrigatórios. Use --help."
  # Falha antes de parar qualquer serviço se a configuração não interpola com o novo override.
  cp "$COMPOSE_DIR/compose-release.yaml" "$COMPOSE_DIR/compose-release.yaml.previous"
  cp "$COMPOSE_DIR/compose-release.yaml.new" "$COMPOSE_DIR/compose-release.yaml"
  compose config --quiet > /dev/null 2>&1 || {
    mv "$COMPOSE_DIR/compose-release.yaml.previous" "$COMPOSE_DIR/compose-release.yaml"
    fail 1 "configuração Compose inválida (variáveis ou arquivos ausentes); nada aplicado."
  }
  mv "$COMPOSE_DIR/compose-release.yaml.previous" "$COMPOSE_DIR/compose-release.yaml"

  # Backup sem writers parados não é coordenado: falha fechada.
  writers_stopped=true
  # shellcheck disable=SC2086
  compose stop $WRITERS > /dev/null 2>&1 || { restart_writers; fail 4 "não foi possível parar $WRITERS para o backup; nada aplicado."; }
  backup || { restart_writers; fail 4 "backup falhou; versão anterior retomada, nada aplicado."; }

  podman run --rm --network "$MIGRATIONS_NETWORK" --read-only --tmpfs /tmp:rw,noexec,nosuid,size=16m \
    --env-file "$MIGRATIONS_ENV_FILE" "$(reference_of nodra-migrations)" > /dev/null 2>&1 ||
    { restart_writers; fail 5 "migrations falharam; versão anterior retomada. Restaure pelo backup se necessário."; }
  mv "$COMPOSE_DIR/compose-release.yaml.new" "$COMPOSE_DIR/compose-release.yaml"

  echo "Recriando: ${stale[*]}"
  for service in $ORDER; do
    if [[ " ${stale[*]} " == *" $service "* ]]; then
      id=$(container_of "$service")
      if [[ -n "$id" ]]; then podman rm -f "$id" > /dev/null; fi
    fi
  done
  # shellcheck disable=SC2046
  compose up -d --no-build --no-deps $(service_names) > /dev/null 2>&1 ||
    fail 6 "falha ao subir os serviços; consulte o runbook de rollback."
  wait_healthy || fail 6 "health check não aprovado; consulte o runbook de rollback."
  echo "Release $(version_of) aplicada e saudável."
}

check() {
  local expected=$1 name reference service image label state failed=0
  load_entries
  if [[ "$(version_of)" != "$expected" ]]; then echo "FALHA manifesto: versão $(version_of), esperada $expected"; failed=1; fi
  wait_healthy || true
  while read -r name reference _; do
    service=$(service_of "$name")
    [[ -n "$service" ]] || continue
    state=$(service_state "$service")
    image=$(running_image "$service")
    label=$(podman image inspect -f '{{index .Labels "org.opencontainers.image.version"}}' "$reference" 2>/dev/null || true)
    if [[ "$state" != healthy && "$state" != running ]] || [[ -z "$image" || "$image" != "$(image_id "$reference")" ]] || [[ "$label" != "$expected" ]]; then
      echo "FALHA $service: estado=$state imagem=${image:0:12} versão=${label:-?}"
      failed=1
    else
      echo "OK $service: $state, ${reference#*@}, versão $label"
    fi
  done <<< "$entry_list"
  if edge_healthy; then echo "OK borda: $HEALTH_URL"; else echo "FALHA borda: $HEALTH_URL"; failed=1; fi
  [[ $failed -eq 0 ]] || exit 7
}

case "$mode" in
  apply) apply "${3:?arquivo do token. Use --help.}" "${4:?usuário do registro. Use --help.}" ;;
  check) check "${3:?versão esperada. Use --help.}" ;;
esac
