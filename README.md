# GitOps Lab Infrastructure

A hands-on DevOps lab for building a Kubernetes platform and implementing a GitLab CI + Argo CD GitOps delivery workflow.

## Project goals

- Provision reproducible local infrastructure with Vagrant and VirtualBox.
- Bootstrap an upstream Kubernetes cluster with `kubeadm` and `containerd`.
- Provide Pod networking with Calico.
- Expose cluster services on the Host-only network with MetalLB and Traefik Ingress.
- Deploy Argo CD as the GitOps controller.
- Add GitLab Omnibus, GitLab Runner, Container Registry, Source Repository, and GitOps Repository in the next phase.

## Infrastructure overview

| Component | Host-only IP | Current role / status |
|---|---:|---|
| GitLab VM | `192.168.56.40` | VM provisioned; Omnibus configuration pending |
| Kubernetes Master | `192.168.56.41` | `kubeadm` control plane, Calico, Argo CD, MetalLB, Traefik |
| Kubernetes Worker | `192.168.56.42` | Kubernetes worker and Calico node |
| GitLab Runner VM | `192.168.56.43` | VM provisioned; Runner registration/configuration pending |
| MetalLB / Traefik IP | `192.168.56.60` | LoadBalancer IP for HTTP/HTTPS ingress traffic |

**Kubernetes:** `v1.37.2`

**Container runtime:** `containerd 2.4.2`

**CNI:** Calico `v3.33.1`

**GitOps controller:** Argo CD `v3.6.3`

**Load balancer:** MetalLB `0.16.2`

**Ingress controller:** Traefik (Helm chart `42.4.1`)

## Repository structure

```text
.
├── HANDOVER.md          # Detailed setup, architecture, commands, validation, and handover notes
├── README.md            # Project overview and current status
└── vagrant/
    ├── Vagrantfile      # Four local VM definitions
    ├── bootstrap.sh     # VM hosts-file and connectivity bootstrap
    ├── open-ssh-tabs.sh
    └── README.md        # Vagrant usage and VM details
```

## Quick start

Start the local VMs from the Vagrant directory:

```bash
cd vagrant
vagrant validate
vagrant up
vagrant status
```

Connect to the Kubernetes Master:

```bash
vagrant ssh k8s-master
```

Use the handover guide for the full OS preparation, Kubernetes installation, Calico bootstrap, worker join, Argo CD, MetalLB, Traefik, and validation commands.

## Documentation

- **[HANDOVER.md](HANDOVER.md)** — complete infrastructure handover, architecture diagram, reproducible commands, current verification results, security notes, cleanup, and remaining work.
- **[Vagrant README](vagrant/README.md)** — VM provisioning and bootstrap script details.

## Implementation choice: kubeadm instead of k3d

The assignment recommends `k3d`. This lab uses upstream Kubernetes installed with `kubeadm` on Ubuntu VMs. The deviation was discussed with and accepted by the evaluator. The intention is to practice node-level operations directly: container runtime configuration, Linux prerequisites, control-plane initialization, worker joining, CNI installation, and cluster networking. The current topology is one control-plane node plus one worker node; it is not the suggested one-server/two-agent `k3d` topology.

## Current status

**Completed:** Vagrant VM provisioning; two-node kubeadm cluster; Calico networking; successful cross-node Pod and DNS tests; Argo CD installation; MetalLB Layer 2 address pool; Traefik Ingress Controller and LoadBalancer IP allocation.

**Pending:** final validation of `argocd.lab` Ingress access; GitLab Omnibus and Runner configuration; Source/GitOps repositories; CI pipeline; sample application; Argo CD automated reconciliation and required acceptance scenarios.

See [HANDOVER.md](HANDOVER.md) for precise commands and verification details.
