# Vagrant Infrastructure

This directory contains the Vagrant configuration used to provision the local infrastructure for the GitOps lab.

## Virtual Machines

| VM Name | Hostname | IP Address | RAM | CPU |
|---|---|---|---:|---:|
| GitLab | gitlab | 192.168.56.40 | 4.5 GB | 2 |
| Kubernetes Master | k8s-master | 192.168.56.41 | 3 GB | 2 |
| Kubernetes Worker | k8s-worker | 192.168.56.42 | 2 GB | 1 |
| GitLab Runner | gitlab-runner | 192.168.56.43 | 2 GB | 1 |

## Requirements

- VirtualBox
- Vagrant
- Ubuntu 24.04 Base Box (`bento/ubuntu-24.04`)

## Provisioning

Navigate to the Vagrant directory:

```bash
cd vagrant
```

Start all virtual machines:

```bash
vagrant up
```

Check VM status:

```bash
vagrant status
```

## SSH Access

Connect to individual machines:

```bash
vagrant ssh gitlab
vagrant ssh gitlab-runner
vagrant ssh k8s-master
vagrant ssh k8s-worker
```

## VM Management

Stop all machines:

```bash
vagrant halt
```

Restart all machines:

```bash
vagrant reload
```

Destroy all machines:

```bash
vagrant destroy -f
```

## Network

All virtual machines communicate through the VirtualBox Host-Only Network.

Network subnet:

`192.168.56.0/24`

## Notes

- All virtual machines use Ubuntu 24.04.
- VM provisioning is managed through Vagrant.
- Kubernetes will be installed using kubeadm.
- Containerd will be used as the Kubernetes container runtime.
- GitLab and GitLab Runner will run on separate virtual machines.