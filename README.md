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

**Presentation snapshot note:** the `gitlab/app-gitops/apps/staging/deployment.yaml` file in this exported tree still references the earlier image SHA `4ce344f1caedd414997e9432cd5a5be66e4677ca`. The live GitLab `app-gitops/main` repository was subsequently updated by Pipeline `3`, commit `66a84d0`, to image SHA `5857e68489d6931810ce03170db3480d67b0eda1`. The nested GitHub copy is therefore a review snapshot, not an exact mirror of the final live GitLab revision. See [`gitlab/app-gitops/README.md`](gitlab/app-gitops/README.md) for the distinction.

For a distributable source archive, omit the root `.git/` repository metadata and the Vagrant-generated `vagrant/.vagrant/` directory. The latter contains local VM state and SSH private-key files; it is not part of the source deliverable.

## Current verified status

- Four VMs are provisioned by Vagrant.
- Kubernetes Master and Worker are both `Ready`.
- Calico is healthy; cross-node Pod communication passed in both directions with zero packet loss.
- Argo CD is installed and its private GitOps repository connection reports `Successful`.
- MetalLB assigns `192.168.56.60` to Traefik.
- GitLab CE, Registry, and Group Runner are running.
- Runner smoke test passed with the Docker executor (`docker version`, `docker info`, and `docker run --rm hello-world`).
- The Source Repository pipeline completed all three jobs: `validate`, `build-and-push`, and `update-gitops`.
- Pipeline `3` built and pushed the image tagged with source commit `5857e68489d6931810ce03170db3480d67b0eda1`.
- The `update-gitops` job committed the new image reference to `app-gitops` (`66a84d0`, `chore(gitops): update image to 5857e684`).
- Argo CD detected the GitOps commit and completed the Kubernetes rollout automatically; no direct Kubernetes deployment command is used by CI.
- Argo CD Application `nginx-staging` is `Synced` and `Healthy` with automated sync, `selfHeal`, and `prune` enabled.
- Two NGINX replicas are running, observed across the Master and Worker nodes.
- `http://app.lab` returned `HTTP 200 OK` from NGINX `1.30.8` and displayed Application Version `1.0.3`, Pipeline ID `3`, and the source commit SHA.
- The `selfHeal`, `prune`, and invalid-image recovery acceptance scenarios were completed successfully. The terminal transcript for the self-heal check was cleared, but its successful result was confirmed during the lab run.

The main CI-to-GitOps-to-Argo CD delivery path and the three requested recovery/reconciliation scenarios are now implemented and verified. Remaining submission work is documentation/evidence packaging and the 10–15 minute walkthrough video.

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
