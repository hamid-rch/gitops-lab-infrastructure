# Kubernetes Lab

This directory summarizes the Kubernetes part of the GitOps lab. The full installation commands, configuration fragments, and validation procedures are maintained centrally in [`../HANDOVER.md`](../HANDOVER.md), so the same commands do not drift across duplicated documents.

## Topology

| Node | Host-only IP | Role | Resources from Vagrant |
|---|---:|---|---:|
| `k8s-master` | `192.168.56.41` | Control plane | 2 vCPU / 3 GB RAM |
| `k8s-worker` | `192.168.56.42` | Worker | 1 vCPU / 2 GB RAM |

The nodes also have NAT interfaces for outbound connectivity. The Host-only interface is `eth1`; Kubernetes node addresses and API advertise address use the Host-only network, not the NAT address.

## Kubernetes stack

| Component | Version / configuration |
|---|---|
| Kubernetes | `v1.37.2`, installed with `kubeadm` |
| Runtime | `containerd 2.4.2` |
| CNI | Calico `v3.33.1`, Tigera Operator `v1.44.1` |
| Pod CIDR | `10.244.0.0/16` |
| Service CIDR | `10.96.0.0/12` |
| GitOps | Argo CD `v3.6.3` |
| Package manager | Helm `v4.3.0` |
| Load balancer | MetalLB `0.16.2`, Layer 2 |
| Ingress | Traefik, chart `42.4.1` |

MetalLB allocates from `192.168.56.60-192.168.56.69` and announces on `eth1`. Traefik currently owns `192.168.56.60` as a `LoadBalancer` Service.

## Current verified workload

- Namespace: `staging`
- Argo CD Application: `nginx-staging`
- Application health: `Healthy`
- Sync state: `Synced`
- Deployment: `nginx-demo`, 2/2 available replicas
- Service: `nginx-demo`, type `ClusterIP`
- Ingress: `app.lab` through IngressClass `traefik`
- PDB: `nginx-demo-pdb`, `minAvailable: 1`
- Registry image pull: private GitLab Registry image was successfully pulled on both nodes using `gitlab-registry-pull`.

The workstation maps `app.lab` to `192.168.56.60`. A request to `http://app.lab` returned `HTTP/1.1 200 OK` from `nginx/1.30.8` and showed the application build metadata.

## Useful verification commands

Run on `k8s-master` with `KUBECONFIG=/etc/kubernetes/admin.conf`:

```bash
kubectl get nodes -o wide
kubectl get pods -A -o wide
kubectl get tigerastatus
kubectl get applications -n argocd
kubectl get deployment,service,ingress,pdb -n staging
kubectl get ipaddresspool,l2advertisement -n metallb-system
kubectl get pods,svc -n traefik -o wide
```

For the detailed node preparation, kubeadm init/join, Calico, Argo CD, MetalLB, Traefik, CoreDNS, and private Registry setup commands, see [HANDOVER.md](../HANDOVER.md).

## Note on the requested k3d topology

The assignment's suggested `k3d` topology was not used. The evaluator was consulted and accepted the `kubeadm` approach. The actual topology is one control-plane node plus one worker on VMs; this is documented in the root handover and is not represented as the assignment's one-server/two-agent k3d layout.
