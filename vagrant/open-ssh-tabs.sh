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

# ==========================================
# Resolve Vagrant directory
# ==========================================

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# ==========================================
# Check dependencies
# ==========================================

for command in vagrant gnome-terminal; do
    if ! command -v "$command" >/dev/null 2>&1; then
        echo "❌ Required command not found: $command" >&2
        exit 1
    fi
done

# ==========================================
# Check VM states
# ==========================================

echo "========== CHECKING VM STATUS =========="

if ! STATUS_OUTPUT="$(vagrant status --machine-readable)"; then
    echo "❌ Unable to read Vagrant machine status." >&2
    exit 1
fi

for vm in "${VMS[@]}"; do
    state="$(
        awk -F, -v name="$vm" \
            '$2 == name && $3 == "state" { print $4; exit }' \
            <<< "$STATUS_OUTPUT"
    )"

    if [[ "$state" == "running" ]]; then
        echo "✅ $vm is running"
    else
        echo "❌ $vm is not running (state: ${state:-unknown})" >&2
        echo "Start all machines first with: vagrant up" >&2
        exit 1
    fi
done

# ==========================================
# Prepare GNOME Terminal tabs
# ==========================================

ARGS=(--maximize)

for index in "${!VMS[@]}"; do
    vm="${VMS[$index]}"

    # Use Vagrant's SSH configuration and key management.
    # Open an interactive root login shell inside the VM.
    SSH_COMMAND="cd $(printf '%q' "$SCRIPT_DIR") && exec vagrant ssh $(printf '%q' "$vm") -c 'sudo -i'"

    printf -v TERMINAL_COMMAND '%q ' bash -lc "$SSH_COMMAND"

    if (( index == 0 )); then
        ARGS+=(--window)
    else
        ARGS+=(--tab)
    fi

    ARGS+=(
        --title="$vm"
        --command="$TERMINAL_COMMAND"
    )
done

# ==========================================
# Open terminal
# ==========================================

echo "✅ Opening SSH tabs for all four VMs..."
gnome-terminal "${ARGS[@]}"
