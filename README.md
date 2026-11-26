# GitOps Lab Infrastructure

A hands-on DevOps project focused on implementing a complete GitOps delivery workflow using Kubernetes, GitLab CI/CD and Argo CD.

## Project Objectives

- Provision local infrastructure using Vagrant and VirtualBox.
- Deploy GitLab Omnibus and GitLab Runner.
- Build a Kubernetes cluster using kubeadm.
- Implement Continuous Integration with GitLab CI.
- Implement GitOps-based Continuous Delivery with Argo CD.
- Automate application deployment through GitOps workflows.

## Infrastructure

The lab consists of four virtual machines:

| Component | IP Address |
|---|---|
| GitLab | 192.168.56.40 |
| Kubernetes Master | 192.168.56.41 |
| Kubernetes Worker | 192.168.56.42 |
| GitLab Runner | 192.168.56.43 |

## Technology Stack

- Ubuntu 24.04
- Vagrant
- VirtualBox
- Docker
- GitLab Omnibus
- GitLab Runner
- Kubernetes (kubeadm)
- containerd
- Calico
- Argo CD
- NGINX Ingress Controller

## Repository Structure

```text
.
├── vagrant/
├── kubernetes/
├── gitlab/
└── docs/
```

## Project Status

Initial infrastructure provisioning.

Further components will be implemented incrementally.