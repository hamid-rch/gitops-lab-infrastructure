# Vagrant Infrastructure

This directory contains the Vagrant configuration used to provision and initialize the local infrastructure for the GitOps lab.

## Virtual Machines

| VM Name | Hostname | IP Address | RAM | CPU |
|---|---|---|---:|---:|
| GitLab | gitlab | 192.168.56.40 | 4.5 GB | 2 |
| Kubernetes Master | k8s-master | 192.168.56.41 | 3 GB | 2 |
| Kubernetes Worker | k8s-worker | 192.168.56.42 | 2 GB | 1 |
| GitLab Runner | gitlab-runner | 192.168.56.43 | 2 GB | 1 |

## Requirements

- VirtualBox
- Vagrant (2.4.9 or compatible version)
- Ubuntu 24.04 Base Box (`bento/ubuntu-24.04`)

Vagrant's built-in Trigger functionality is used to execute the bootstrap script automatically after the `vagrant up` command completes.

No additional Vagrant plugins are required.

## Project Structure

```text
vagrant/
├── Vagrantfile
├── bootstrap.sh
├── open-ssh-tabs.sh
└── README.md
```

## Provisioning

Navigate to the Vagrant directory:

```bash
cd vagrant
```

Make the scripts executable:

```bash
chmod +x bootstrap.sh open-ssh-tabs.sh
```

Validate the Vagrant configuration:

```bash
vagrant validate
```

Start all virtual machines:

```bash
vagrant up
```

Vagrant automatically executes `bootstrap.sh` after the `vagrant up` command completes.

## Bootstrap

The `bootstrap.sh` script automates the initial configuration and connectivity checks across all virtual machines.

The script performs the following tasks:

1. Checks that all four virtual machines are running.
2. Configures the GitOps Lab host mappings in `/etc/hosts` on each VM.
3. Runs two ICMP ping probes from each VM to each of the four VM hostnames.
4. Reports successful and failed connectivity checks.
5. Returns a non-zero exit code if a VM is stopped or any ping test fails.

### Hosts Configuration

The following host mappings are configured automatically:

| IP Address | Hostnames |
|---|---|
| 192.168.56.40 | gitlab, gitlab.lab, registry.gitlab.lab |
| 192.168.56.41 | k8s-master, k8s-master.lab |
| 192.168.56.42 | k8s-worker, k8s-worker.lab |
| 192.168.56.43 | gitlab-runner, gitlab-runner.lab |

### Manual Bootstrap Execution

The bootstrap script can also be executed manually after all virtual machines are running:

```bash
./bootstrap.sh
```

The script is designed to be safely executed multiple times.

**Note:** The bootstrap script runs on the host machine and uses Vagrant SSH to configure and test the virtual machines.

## SSH Access

### Open SSH Sessions in GNOME Terminal

Run the helper to open four interactive SSH sessions:

```bash
./open-ssh-tabs.sh
```

The helper opens one tab for each VM and requires `gnome-terminal` on the host. To open a single VM session instead, use Vagrant directly, for example:

```bash
vagrant ssh k8s-master
```
