#!/usr/bin/env bash
# Debian 13 amd64. Exécuter en root : bash install-enshrouded.sh
set -Eeuo pipefail
umask 077

base=/srv/enshrouded
manager=/usr/local/sbin/enshrouded-admin
action=${1:-install}
if (( EUID != 0 )); then echo "Lancer en root." >&2; exit 1; fi
case "$action" in install|pull|maintenance|debian|health) ;; *) echo "Usage : $0 {install|pull|maintenance|debian|health}" >&2; exit 2;; esac
exec 9>/run/enshrouded-admin.lock
flock -w 600 9 || { echo "Verrou Enshrouded occupé depuis 10 min." >&2; exit 1; }
# Une ligne par événement métier, y compris pendant une installation interactive.
log() { printf '%s [%s] %s\n' "$(date -Is)" "$action" "$*" | tee -a /var/log/enshrouded-admin.log; }
trap 'code=$?; if (( code )); then log "ÉCHEC (code $code)"; fi' EXIT
log "Début"
compose() { docker compose -p enshrouded -f "$base/compose.yaml" "$@"; }

query_game() {
    python3 - <<'PY'
import socket
import sys
request = b"\xff\xff\xff\xffTSource Engine Query\x00"
with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
    sock.settimeout(3)
    sock.connect(("127.0.0.1", 15637))
    try:
        sock.send(request)
        data = sock.recv(65507)
        if data.startswith(b"\xff\xff\xff\xffA") and len(data) == 9:
            sock.send(request + data[5:])
            data = sock.recv(65507)
    except OSError as exc:
        sys.exit(f"Sonde Steam UDP : {exc}")
    if not data.startswith(b"\xff\xff\xff\xffI") or len(data) < 12:
        sys.exit("Réponse Steam A2S_INFO invalide")
PY
}

wait_ready() {
    local deadline=$((SECONDS + $1))
    while (( SECONDS < deadline )); do
        if query_game 2>/dev/null; then log "Serveur joignable en UDP/15637 (A2S_INFO)"; return 0; fi
        sleep 10
    done
    log "Serveur injoignable après ${1}s. Diagnostic : docker logs --tail 100 enshrouded"
    return 1
}

audit_packages() {
    local pending
    pending=$(dpkg --audit)
    if [[ -n $pending ]]; then log "Anomalie dpkg : $pending"; return 1; fi
    apt-get -o DPkg::Lock::Timeout=180 check
}

maintain_debian() {
    export DEBIAN_FRONTEND=noninteractive
    # Les hooks dpkg et les paquets installés doivent hériter du masque système.
    umask 022
    local -a apt=(apt-get -o DPkg::Lock::Timeout=180)
    log "Contrôle dpkg et des dépendances"
    audit_packages
    log "Actualisation des index APT"
    "${apt[@]}" -o APT::Update::Error-Mode=any update
    log "Application des mises à jour Debian autorisées"
    unattended-upgrade --verbose
    audit_packages
    "${apt[@]}" autoclean
    if [[ -e /run/reboot-required ]]; then
        log "Debian demande un redémarrage de la VM"
        systemctl --no-block reboot
    else
        log "Maintenance Debian terminée, aucun redémarrage demandé"
    fi
}

host_health() {
    local failed usage filesystem percent unhealthy=0
    failed=$(systemctl list-units --failed --no-legend --plain --no-pager) || return 1
    if [[ -n $failed ]]; then log "Unités en échec : $failed"; unhealthy=1; fi
    usage=$(df --output=target,pcent / /boot "$base" /var/lib/docker) || return 1
    while read -r filesystem percent; do
        log "Occupation $filesystem : $percent"
        if (( ${percent%\%} >= 90 )); then unhealthy=1; fi
    done < <(printf '%s\n' "$usage" | tail -n +2 | sort -u)
    return "$unhealthy"
}

unit_pair() {
    local job=$1 time=$2 persistent=$3
    cat > "/etc/systemd/system/enshrouded-$job.service" <<UNIT
[Unit]
Description=Enshrouded - $job
After=docker.service network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=$manager $job
TimeoutStartSec=60min
UNIT
    cat > "/etc/systemd/system/enshrouded-$job.timer" <<UNIT
[Unit]
Description=Enshrouded - $job ($time Europe/Paris)

[Timer]
OnCalendar=*-*-* $time:00 Europe/Paris
AccuracySec=1s
RandomizedDelaySec=0
Persistent=$persistent

[Install]
WantedBy=timers.target
UNIT
}

install_server() {
    . /etc/os-release
    if [[ $ID != debian || $VERSION_ID != 13 || $(dpkg --print-architecture) != amd64 ]]; then
        log "Cette installation cible Debian 13 amd64."; return 1
    fi
    export DEBIAN_FRONTEND=noninteractive
    local -a packages=(docker.io docker-cli docker-compose python3 tzdata logrotate unattended-upgrades reboot-notifier)
    local pkg missing=no
    for pkg in "${packages[@]}"; do
        if [[ $(dpkg-query -W -f='${db:Status-Status}' "$pkg" 2>/dev/null || true) != installed ]]; then missing=yes; fi
    done
    if [[ $missing == yes ]]; then
        (umask 022; apt-get -o APT::Update::Error-Mode=any update)
        (umask 022; apt-get -o DPkg::Lock::Timeout=180 install -y "${packages[@]}")
    fi
    systemctl enable --now docker.service
    docker compose version
    install -d -m 0700 "$base"
    mkdir -p "$base/game"
    if [[ ! -e $base/server.env ]]; then
        local password
        password=$(od -An -N12 -tx1 /dev/urandom | tr -d ' \n')
        cat > "$base/server.env.new" <<ENV
SERVER_NAME=Enshrouded Homelab
SERVER_SLOT_COUNT=4
SERVER_ROLE_0_NAME=Friend
SERVER_ROLE_0_PASSWORD=$password
SERVER_ROLE_0_CAN_EDIT_WORLD=true
SERVER_ROLE_0_CAN_KICK_BAN=false
SERVER_ROLE_0_CAN_ACCESS_INVENTORIES=true
SERVER_ROLE_0_CAN_EDIT_BASE=true
SERVER_ROLE_0_CAN_EXTEND_BASE=true
ENV
        mv -T "$base/server.env.new" "$base/server.env"
    fi
    cat > "$base/compose.yaml.new" <<'YAML'
services:
  game:
    image: mornedhels/enshrouded-server:stable-proton
    container_name: enshrouded
    restart: unless-stopped
    stop_grace_period: 120s
    env_file: server.env
    environment:
      TZ: Europe/Paris
      UPDATE_CRON: "15 4 * * *"
      UPDATE_CHECK_PLAYERS: "true"
    ports:
      - "15637:15637/udp"
    volumes:
      - ./game:/opt/enshrouded
      - /usr/share/zoneinfo/Europe/Paris:/etc/localtime:ro
    logging:
      driver: local
      options:
        max-size: "10m"
        max-file: "5"
YAML
    # Lire les rôles après interprétation du fichier env par Compose (guillemets inclus).
    local role_indices guest_index admin_index admin_password
    role_indices=$(docker compose -p enshrouded -f "$base/compose.yaml.new" config --format json |
        python3 -c '
import json, re, sys
env = json.load(sys.stdin)["services"]["game"]["environment"]
used = set()
roles = {}
for key, value in env.items():
    match = re.fullmatch(r"SERVER_ROLE_([0-9]+)_(.+)", key)
    if match:
        index = int(match[1])
        used.add(index)
        if match[2] == "NAME":
            roles[value] = index

for name in ("Guest", "Admin"):
    if name not in roles:
        roles[name] = next(i for i in range(len(used) + 1) if i not in used)
        used.add(roles[name])
print(roles["Guest"], roles["Admin"])
')
    read -r guest_index admin_index <<< "$role_indices"
    if [[ ! -e $base/admin.password ]]; then
        od -An -N16 -tx1 /dev/urandom | tr -d ' \n' > "$base/admin.password.new"
        printf '\n' >> "$base/admin.password.new"
        mv -T "$base/admin.password.new" "$base/admin.password"
    fi
    chmod 0600 "$base/admin.password"
    admin_password=$(<"$base/admin.password")
    if [[ ! $admin_password =~ ^[[:xdigit:]]{32}$ ]]; then
        log "Format invalide dans $base/admin.password (32 caractères hexadécimaux attendus)"
        return 1
    fi
    cat > "$base/admin.env.new" <<ENV
SERVER_ROLE_${admin_index}_NAME=Admin
SERVER_ROLE_${admin_index}_PASSWORD=$admin_password
SERVER_ROLE_${admin_index}_CAN_EDIT_WORLD=true
SERVER_ROLE_${admin_index}_CAN_KICK_BAN=true
SERVER_ROLE_${admin_index}_CAN_ACCESS_INVENTORIES=true
SERVER_ROLE_${admin_index}_CAN_EDIT_BASE=true
SERVER_ROLE_${admin_index}_CAN_EXTEND_BASE=true
SERVER_ROLE_${admin_index}_RESERVED_SLOTS=0
ENV
    mv -T "$base/admin.env.new" "$base/admin.env"
    # Le second fichier env surcharge uniquement le rôle Guest géré par le script.
    cat > "$base/guest.env.new" <<ENV
SERVER_ROLE_${guest_index}_NAME=Guest
SERVER_ROLE_${guest_index}_PASSWORD=
SERVER_ROLE_${guest_index}_CAN_EDIT_WORLD=true
SERVER_ROLE_${guest_index}_CAN_KICK_BAN=false
SERVER_ROLE_${guest_index}_CAN_ACCESS_INVENTORIES=false
SERVER_ROLE_${guest_index}_CAN_EDIT_BASE=false
SERVER_ROLE_${guest_index}_CAN_EXTEND_BASE=false
SERVER_ROLE_${guest_index}_RESERVED_SLOTS=0
ENV
    mv -T "$base/guest.env.new" "$base/guest.env"
    sed -i 's/env_file: server.env/env_file: [server.env, guest.env, admin.env]/' "$base/compose.yaml.new"
    docker compose -p enshrouded -f "$base/compose.yaml.new" config --quiet
    mv -T "$base/compose.yaml.new" "$base/compose.yaml"
    if ! cmp -s "$0" "$manager"; then
        install -m 0755 "$0" "$manager.new"
        mv -T "$manager.new" "$manager"
    fi
    # La tâche système debian prend en charge l’actualisation et l’installation.
    cat > /etc/apt/apt.conf.d/52enshrouded-periodic <<'APT'
APT::Periodic::Enable "1";
APT::Periodic::Update-Package-Lists "0";
APT::Periodic::Unattended-Upgrade "0";
Unattended-Upgrade::Origins-Pattern {
    "origin=Debian,codename=trixie,label=Debian";
    "origin=Debian,codename=trixie-updates,label=Debian";
    "origin=Debian,codename=trixie-security,label=Debian-Security";
};
Unattended-Upgrade::Automatic-Reboot "false";
APT
    cat > /etc/logrotate.d/enshrouded-admin <<'ROTATE'
/var/log/enshrouded-admin.log {
    weekly
    rotate 8
    compress
    missingok
    notifempty
    create 0600 root root
}
ROTATE
    unit_pair pull 02:05 false
    unit_pair maintenance 02:34 false
    unit_pair debian 03:15 false
    unit_pair health 08:00 true
    systemctl daemon-reload
    systemctl enable --now apt-daily.timer apt-daily-upgrade.timer \
        enshrouded-{pull,maintenance,debian,health}.timer
    compose up -d game
    log "Conteneur démarré. Attente du serveur Steam (30 min maximum)."
    wait_ready 1800
}

case "$action" in
    install) install_server ;;
    pull)
        log "Vérification de l'image stable-proton"
        compose pull game
        log "Image locale : $(docker image inspect -f '{{.Id}}' mornedhels/enshrouded-server:stable-proton)"
        ;;
    maintenance)
        log "Redémarrage préventif du conteneur Enshrouded avec l'image locale"
        compose up -d --pull never --force-recreate game
        wait_ready 1800
        ;;
    debian) maintain_debian ;;
    health)
        result=0
        host_health || result=1
        compose ps game || result=1
        wait_ready 60 || result=1
        if (( result )); then log "Contrôle de santé en anomalie"; exit 1; fi
        ;;
esac
log "Terminé"
