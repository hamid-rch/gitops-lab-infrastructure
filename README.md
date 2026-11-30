# GitOps Lab Infrastructure

A hands-on DevOps lab implementing a CI-to-GitOps delivery workflow with self-managed GitLab CE, GitLab Runner, Kubernetes, and Argo CD.

## Project overview

The lab uses four Vagrant/VirtualBox Ubuntu VMs. A two-node upstream Kubernetes cluster is bootstrapped with `kubeadm`, Calico provides Pod networking, MetalLB allocates a local LoadBalancer IP, and Traefik routes local HTTP/HTTPS traffic to Kubernetes Services.

GitLab CE Omnibus and a separate GitLab Runner provide CI and the integrated Container Registry. The application is a static NGINX page whose build metadata displays its version, commit SHA, Pipeline ID, and build time. Argo CD watches the separate GitOps project and reconciles the staging workload.

## Infrastructure inventory

| Component | Host-only IP / address | Role |
|---|---:|---|
| GitLab CE Omnibus | `192.168.56.40` | GitLab UI, Git SSH, Container Registry |
| Kubernetes Master | `192.168.56.41` | Control plane, Calico, Argo CD, MetalLB, Traefik |
| Kubernetes Worker | `192.168.56.42` | Kubernetes worker and Calico node |
| GitLab Runner | `192.168.56.43` | Group Runner using Docker Executor |
| Traefik LoadBalancer | `192.168.56.60` | Local Ingress entry point |

Local hostnames include `gitlab.lab`, `registry.gitlab.lab`, `gitlab-runner.lab`, `k8s-master.lab`, `k8s-worker.lab`, `argocd.lab`, and `app.lab`.

## Technology versions

| Component | Version |
|---|---|
| GitLab CE Omnibus | `19.6.2-ce.0` |
| GitLab Runner | `19.6.1` |
| Docker Engine on Runner VM | `29.10.1` |
| NGINX base image | `1.30.8` |
| Kubernetes | `v1.37.2` |
| containerd (Kubernetes nodes) | `2.4.2` |
| Calico | `v3.33.1` |
| Tigera Operator | `v1.44.1` |
| Argo CD | `v3.6.3` |
| Helm | `v4.3.0` |
| MetalLB | `0.16.2` |
| Traefik Helm chart | `42.4.1` |

## Repository layout

```text
.
├── README.md
├── HANDOVER.md
├── .gitignore
├── vagrant/
│   ├── Vagrantfile
│   ├── bootstrap.sh
│   ├── open-ssh-tabs.sh
│   └── README.md
├── kubernetes/
│   └── README.md
└── gitlab/
    ├── README.md
    ├── source-app/             # GitLab source-app project snapshot
    │   ├── .gitlab-ci.yml
    │   ├── .dockerignore
    │   ├── Dockerfile
    │   ├── README.md
    │   └── site/
    │       └── index.html.template
    └── app-gitops/             # GitLab app-gitops project snapshot
        ├── README.md
        ├── argocd/
        │   └── application.yaml
        └── apps/
            └── staging/
                ├── namespace.yaml
                ├── deployment.yaml
                ├── service.yaml
                ├── ingress.yaml
                ├── configmap.yaml
                ├── secret.yaml
                └── pdb.yaml
```

The `gitlab/source-app` and `gitlab/app-gitops` directories are presentation copies of the two separate projects hosted in the lab's self-managed GitLab instance. Their nested `.git` directories and commit databases are intentionally omitted; the project source files are included for review. The live projects remain separate repositories in GitLab.

## Current verified status

- Four VMs are provisioned by Vagrant.
- Kubernetes Master and Worker are both `Ready`.
- Calico is healthy; cross-node Pod communication passed in both directions with zero packet loss.
- Argo CD is installed and its private GitOps repository connection reports `Successful`.
- MetalLB assigns `192.168.56.60` to Traefik.
- GitLab CE, Registry, and Group Runner are running.
- Runner smoke test, source validation, image build, and Registry push passed.
- Both Kubernetes nodes successfully pulled and ran the private SHA-tagged application image.
- Argo CD Application `nginx-staging` is `Synced` and `Healthy`.
- Two NGINX replicas are running across the two nodes.
- `http://app.lab` returned `HTTP 200 OK` and served the expected build metadata.

The remaining CI/CD work is to automate the image-tag update commit from the Source Repository pipeline into the GitOps Repository, then demonstrate `selfHeal`, `prune`, and recovery from an invalid image tag.

## Quick start

On the workstation, with VirtualBox and Vagrant installed:

```bash
cd vagrant
vagrant validate
vagrant up
vagrant status
```

Open VM sessions with:

```bash
./open-ssh-tabs.sh
```

For the full, reproducible procedures and verified outcomes, read [HANDOVER.md](HANDOVER.md). The Kubernetes-specific guide is [kubernetes/README.md](kubernetes/README.md), and GitLab setup and delivery progress are recorded in [gitlab/README.md](gitlab/README.md).

## Kubernetes implementation choice: kubeadm instead of k3d

The assignment originally recommends `k3d`. The evaluator was consulted and accepted using `kubeadm` instead. The lab therefore runs upstream Kubernetes directly on Ubuntu VMs, with one control-plane node and one worker. This exposes node preparation, container runtime setup, control-plane initialization, worker joining, CNI installation, and cluster networking. This is a documented deviation from the proposed `k3d` topology, not a claim that the topology is identical.
