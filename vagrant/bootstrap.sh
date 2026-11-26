#!/usr/bin/env bash

set -Eeuo pipefail

# ==========================================
# Configuration
# ==========================================

VMS=(
    gitlab
    gitlab-runner
    k8s-master
    k8s-worker
)

HOSTS=(
    gitlab
    gitlab-runner
    k8s-master
    k8s-worker
)

# ==========================================
# Colors
# ==========================================

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[0;33m'
NC='\033[0m'

# ==========================================
# Go to Vagrant directory
# ==========================================

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

cd "$SCRIPT_DIR"

# ==========================================
# Check Vagrant
# ==========================================

if ! command -v vagrant >/dev/null 2>&1; then
    echo -e "${RED}❌ Vagrant is not installed.${NC}"
    exit 1
fi

# ==========================================
# Check all VMs are running
# ==========================================

echo
echo "========== VM STATUS =========="

STATUS_OUTPUT="$(vagrant status --machine-readable)"

for vm in "${VMS[@]}"; do

    state="$(
        awk -F, -v name="$vm" \
        '$2 == name && $3 == "state" {print $4; exit}' \
        <<< "$STATUS_OUTPUT"
    )"

    if [[ "$state" == "running" ]]; then
        echo -e "${GREEN}✅ $vm is running${NC}"
    else
        echo -e "${RED}❌ $vm is not running (state: ${state:-unknown})${NC}"
        exit 1
    fi

done

# ==========================================
# Configure /etc/hosts
# ==========================================

echo
echo "========== CONFIGURING HOSTS =========="

REMOTE_HOSTS_CMD=$(cat <<'REMOTE'
set -e

sudo sed -i \
    '/^# BEGIN GITOPS LAB$/,/^# END GITOPS LAB$/d' \
    /etc/hosts

printf '%s\n' \
    '# BEGIN GITOPS LAB' \
    '192.168.56.40 gitlab gitlab.lab registry.gitlab.lab' \
    '192.168.56.41 k8s-master k8s-master.lab' \
    '192.168.56.42 k8s-worker k8s-worker.lab' \
    '192.168.56.43 gitlab-runner gitlab-runner.lab' \
    '# END GITOPS LAB' \
    | sudo tee -a /etc/hosts >/dev/null
REMOTE
)

for vm in "${VMS[@]}"; do

    echo
    echo "Configuring $vm ..."

    if vagrant ssh "$vm" -c "$REMOTE_HOSTS_CMD"; then
        echo -e "${GREEN}✅ Hosts configured on $vm${NC}"
    else
        echo -e "${RED}❌ Failed to configure $vm${NC}"
        exit 1
    fi

done

# ==========================================
# Network Connectivity Test
# ==========================================

echo
echo "========== NETWORK CONNECTIVITY =========="

REMOTE_PING_CMD=$(cat <<'REMOTE'
status=0

for host in gitlab gitlab-runner k8s-master k8s-worker; do

    output="$(LC_ALL=C ping -c 2 -W 2 "$host" 2>&1)" || true

    packet_loss="$(
        printf '%s\n' "$output" |
        sed -nE 's/.* ([0-9]+)% packet loss.*/\1/p' |
        tail -n 1
    )"

    if [ "$packet_loss" = "0" ]; then
        printf '  ✅ %-15s 0%% packet loss\n' "$host"
    else
        if [ -n "$packet_loss" ]; then
            printf '  ❌ %-15s %s%% packet loss\n' "$host" "$packet_loss"
        else
            printf '  ❌ %-15s No ping response\n' "$host"
        fi

        status=1
    fi

done

exit "$status"
REMOTE
)

FAILED=0

for vm in "${VMS[@]}"; do

    echo
    echo "---------- $vm ----------"

    if ! vagrant ssh "$vm" -c "$REMOTE_PING_CMD"; then
        FAILED=1
    fi

done

# ==========================================
# Final Result
# ==========================================

echo
echo "========== FINAL RESULT =========="

if [[ "$FAILED" -eq 0 ]]; then
    echo -e "${GREEN}✅ All 4 VMs are reachable!${NC}"
    echo -e "${GREEN}✅ All 16 ping tests passed!${NC}"
    echo -e "${GREEN}✅ Bootstrap completed successfully!${NC}"
else
    echo -e "${RED}❌ Bootstrap completed with network errors.${NC}"
    exit 1
fi