# HANDOVER — GitOps Lab Infrastructure

> **Status:** The Kubernetes platform, GitLab CI pipeline, private Registry integration, Argo CD GitOps reconciliation, staging workload, and required acceptance scenarios are implemented and verified. The remaining submission item is the 10–15 minute walkthrough video.
> **Last verified:** 2026-11-30
> **Repository:** `gitops-lab-infrastructure`

This handover records the lab topology, VM provisioning, Kubernetes bootstrap, networking, GitLab CI, private Registry access, Argo CD, and the currently deployed staging workload. The exact GitLab setup steps and CI configuration are also documented in [`gitlab/README.md`](gitlab/README.md). Kubernetes-specific overview is in [`kubernetes/README.md`](kubernetes/README.md).

## 1. Scope and implementation decision

The practical assignment recommends a local Kubernetes cluster created with `k3d`, with one server and two agents. This lab uses **upstream Kubernetes bootstrapped with `kubeadm` on Ubuntu VMs** instead.

This deviation was discussed with the evaluator and accepted. The decision was made to gain direct, hands-on experience with node-level Kubernetes operations, including:

- Linux prerequisites such as swap, kernel modules, sysctl, cgroups, and host networking.
- The container runtime (`containerd`) and Kubernetes node services (`kubelet`, `kubeadm`, and `kubectl`).
- Initializing a control plane and joining a separate worker node.
- Installing and troubleshooting a CNI plugin, then validating cross-node Pod networking.
- Exposing cluster services through MetalLB and an Ingress Controller.

`k3d` runs lightweight `k3s` clusters in Docker containers. The chosen `kubeadm` approach runs standard Kubernetes components directly on Ubuntu VMs and exposes more of the underlying node setup. It is heavier and requires more manual operations, but provides a deeper view of Kubernetes bootstrap and networking.

**Topology difference:** the current cluster has one control-plane node and one worker node. It does not implement the suggested one-server/two-agent `k3d` topology. This is a documented, accepted deviation, not an accidental claim of exact compliance with the suggested topology.

## 1.1 GitLab account and source presentation decision

A GitLab.com account could not be created for this exercise. The CI/CD implementation was therefore carried out on the self-managed GitLab CE Omnibus instance running inside the lab. Following a discussion with the evaluator, permission was given to place the source contents of both GitLab projects on GitHub for presentation and review.

The two projects remain separate repositories on the self-managed GitLab instance:

- `devops-gitops-challenge/source-app`
- `devops-gitops-challenge/app-gitops`

For the GitHub presentation repository, source snapshots are included under `gitlab/source-app/` and `gitlab/app-gitops/`. These are presentation copies inside this infrastructure repository; they are not being described as two independent GitHub repositories. Their nested `.git` metadata is intentionally excluded. The live GitLab instance and its Registry remain on the private Host-only lab network.

## 2. Lab inventory

### 2.1 Host and VirtualBox networking

| Item | Value |
|---|---|
| Host-only adapter | `vboxnet0` |
| Host-only network | `192.168.56.0/24` |
| Host address | `192.168.56.1` |
| VirtualBox DHCP range | `192.168.56.101–192.168.56.254` |
| Kubernetes Pod CIDR | `10.244.0.0/16` |
| Kubernetes Service CIDR | `10.96.0.0/12` (kubeadm default) |
| MetalLB address pool | `192.168.56.60–192.168.56.69` |
| MetalLB L2 interface | `eth1` (Host-only network) |

Each VM has a NAT interface for outbound connectivity and a Host-only interface (`eth1`) for stable lab-to-lab communication. Kubernetes node addresses are assigned from the Host-only network; the NAT address must not be used as the Kubernetes node address or API advertise address.

### 2.2 Virtual machines

The VM definitions are maintained in [`vagrant/Vagrantfile`](vagrant/Vagrantfile).

| VM | Hostname | Host-only IP | vCPU | RAM | Role / status |
|---|---|---:|---:|---:|---|
| GitLab | `gitlab` | `192.168.56.40` | 2 | 4.5 GB | GitLab CE Omnibus 19.6.2 and Registry running |
| Kubernetes Master | `k8s-master` | `192.168.56.41` | 2 | 3 GB | Kubernetes control plane, Calico, Argo CD, MetalLB, Traefik |
| Kubernetes Worker | `k8s-worker` | `192.168.56.42` | 1 | 2 GB | Kubernetes worker and Calico node |
| GitLab Runner | `gitlab-runner` | `192.168.56.43` | 1 | 2 GB | GitLab Runner 19.6.1, Group Runner Online |

Base operating system on the Kubernetes nodes:

- Ubuntu `24.04.5 LTS`
- Kernel `6.8.0-86-generic`
- `containerd` `2.4.2`
- Kubernetes `v1.37.2`

## 3. Architecture

The diagram represents the completed delivery path. Dashed arrows represent logical/request flow. GitLab CI builds and pushes the immutable image, commits the updated image reference to the GitOps repository, and Argo CD reconciles that desired state into Kubernetes.

```mermaid
flowchart TB
    HOST[Developer workstation<br/>192.168.56.1]

    subgraph VBOX[VirtualBox Host-only network 192.168.56.0/24]
        GITLAB[GitLab CE Omnibus<br/>192.168.56.40<br/>19.6.2-ce.0]
        RUNNER[GitLab Runner<br/>192.168.56.43<br/>19.6.1 / Docker Executor]
        MASTER[Kubernetes Master<br/>192.168.56.41<br/>v1.37.2]
        WORKER[Kubernetes Worker<br/>192.168.56.42<br/>v1.37.2]
    end

    subgraph GIT[GitLab projects and Registry]
        SOURCE[(source-app)]
        REGISTRY[(Container Registry<br/>registry.gitlab.lab:5050)]
        GITOPS[(app-gitops)]
    end

    subgraph K8S[Kubernetes cluster]
        COREDNS[CoreDNS<br/>gitlab.lab host records]
        CALICO[Calico CNI<br/>10.244.0.0/16]
        ARGO[Argo CD<br/>nginx-staging: Synced / Healthy]
        SECRET[imagePullSecret<br/>gitlab-registry-pull]
        METALLB[MetalLB Layer 2<br/>192.168.56.60-69 / eth1]
        TRAEFIK[Traefik Ingress<br/>192.168.56.60]
        INGRESS[app.lab Ingress]
        SVC[nginx-demo ClusterIP Service]
        PODS[NGINX Deployment<br/>2 replicas / 2 nodes]
    end

    HOST -.->|SSH / browser| GITLAB
    GITLAB -.->|Schedules CI jobs| RUNNER
    SOURCE -.->|Push / pipeline| RUNNER
    RUNNER -.->|Build and push SHA-tagged image| REGISTRY
    RUNNER -.->|Commit updated image tag| GITOPS
    GITOPS -.->|Read-only repository credential| ARGO
    ARGO -.->|Reconcile desired state| PODS
    REGISTRY -.->|Authenticated image pull| SECRET
    SECRET -.-> PODS
    MASTER -.-> CALICO
    WORKER -.-> CALICO
    COREDNS -.->|Resolve GitLab hostnames| ARGO
    HOST -.->|app.lab resolves to .60| METALLB
    METALLB -.-> TRAEFIK
    TRAEFIK -.-> INGRESS
    INGRESS -.-> SVC
    SVC -.-> PODS
```

### 3.1 Request path for cluster services

1. The workstation resolves a local hostname such as `argocd.lab` to `192.168.56.60`.
2. MetalLB announces the assigned LoadBalancer IP on the Host-only network through `eth1`.
3. Traefik receives the HTTP/HTTPS request on port `80` or `443`.
4. A Kubernetes `Ingress` rule selects the backend Service using the requested hostname.
5. The Service forwards traffic to the selected Pod endpoints.

`ClusterIP` is an internal Service address. `LoadBalancer` is the Service type exposed by MetalLB in this bare-metal lab. `Ingress` is an HTTP routing resource; Traefik is the controller that watches and implements those routing rules.

## 4. Provision the virtual machines

Prerequisites on the host:

- VirtualBox
- Vagrant `2.4.x` or compatible
- The `bento/ubuntu-24.04` Vagrant box

From the repository root:

```bash
cd vagrant
chmod +x bootstrap.sh open-ssh-tabs.sh
vagrant validate
vagrant up
```

The Vagrant trigger runs `bootstrap.sh` after `vagrant up`. The bootstrap script checks that the four VMs are running, configures VM `/etc/hosts` entries, and tests VM-to-VM connectivity.

Useful commands:

```bash
vagrant status
vagrant ssh k8s-master
vagrant ssh k8s-worker
vagrant ssh gitlab
vagrant ssh gitlab-runner
```

The script configures VM host mappings for the four infrastructure names. The workstation itself also needs local name mappings only when using the corresponding local services from a browser.

## 5. Prepare both Kubernetes nodes

Run the OS-level preparation on **both** `k8s-master` and `k8s-worker` as root (or prefix commands with `sudo`).

### 5.1 Disable swap

```bash
swapoff -a
sed -i '/\sswap\s/s/^/#/' /etc/fstab
swapon --show
```

`swapon --show` should return no active swap entries.

### 5.2 Load kernel modules

```bash
cat >/etc/modules-load.d/k8s.conf <<'MODULES'
overlay
br_netfilter
MODULES

modprobe overlay
modprobe br_netfilter
lsmod | grep -E '^(overlay|br_netfilter)'
```

### 5.3 Configure required sysctl values

```bash
cat >/etc/sysctl.d/99-kubernetes-cri.conf <<'SYSCTL'
net.ipv4.ip_forward = 1
net.bridge.bridge-nf-call-iptables = 1
net.bridge.bridge-nf-call-ip6tables = 1
SYSCTL

sysctl --system
sysctl net.ipv4.ip_forward
sysctl net.bridge.bridge-nf-call-iptables
sysctl net.bridge.bridge-nf-call-ip6tables
```

Expected value for each setting: `1`.

### 5.4 Container runtime

Both nodes use `containerd` `2.4.2`. The CRI plugin must be enabled and the runc runtime must use the systemd cgroup driver (`SystemdCgroup = true`). The setting belongs in the runc runtime options in `/etc/containerd/config.toml`; the exact plugin table name depends on the generated containerd major-version configuration.

After verifying the configuration:

```bash
systemctl enable --now containerd
systemctl restart containerd
systemctl --no-pager --full status containerd
containerd --version
```

The Kubernetes node interface must be the Host-only address:

- Master: `192.168.56.41` on `eth1`
- Worker: `192.168.56.42` on `eth1`

Useful network checks:

```bash
ip -br addr
ip route
```

## 6. Install Kubernetes packages and pre-pull images

The nodes use the Kubernetes `v1.37` APT repository. The exact package revision can be checked before installation:

```bash
apt-get update
apt-get install -y ca-certificates curl gpg
install -m 0755 -d /etc/apt/keyrings

curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.37/deb/Release.key \
  | gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
chmod 0644 /etc/apt/keyrings/kubernetes-apt-keyring.gpg

echo 'deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.37/deb/ /' \
  >/etc/apt/sources.list.d/kubernetes.list

apt-get update
apt-cache madison kubelet | grep '1.37.2'
```

Install the matching `1.37.2` package revision for all three packages, then hold them to prevent an unintended version change:

```bash
apt-get install -y kubelet kubeadm kubectl
apt-mark hold kubelet kubeadm kubectl
systemctl enable --now kubelet
```

Verify on both nodes:

```bash
kubelet --version
kubeadm version
kubectl version --client
```

The installed Kubernetes version in this lab is `v1.37.2`.

### 6.1 Kubernetes image pre-pull

On each Kubernetes node, the kubeadm command lists and pulls the images required for the selected Kubernetes version from the upstream Kubernetes registry:

```bash
kubeadm config images list --kubernetes-version v1.37.2
kubeadm config images pull --kubernetes-version v1.37.2
```

The image set for this cluster includes:

```text
registry.k8s.io/kube-apiserver:v1.37.2
registry.k8s.io/kube-controller-manager:v1.37.2
registry.k8s.io/kube-scheduler:v1.37.2
registry.k8s.io/kube-proxy:v1.37.2
registry.k8s.io/coredns/coredns:v1.14.6
registry.k8s.io/pause:3.10.2
registry.k8s.io/etcd:3.7.0-0
```

Inspect images stored in containerd's Kubernetes namespace:

```bash
ctr -n k8s.io images list
```

### 6.2 Calico image pre-pull (upstream registries)

The Calico release used is `v3.33.1`, with Tigera Operator `v1.44.1`. When pre-pulling is required, use the upstream image references and execute the relevant pulls on the nodes that will run Calico workloads. The operator image is required on the control-plane node; node/CNI images are required on Kubernetes nodes.

```bash
ctr -n k8s.io images pull quay.io/tigera/operator:v1.44.1
ctr -n k8s.io images pull quay.io/calico/node:v3.33.1
ctr -n k8s.io images pull quay.io/calico/calico:v3.33.1
ctr -n k8s.io images pull quay.io/calico/third-party-cni-plugins:v3.33.1
```

The Tigera Operator may also deploy additional component images based on selected Calico installation features. Active image references can be inspected from running Pods:

```bash
kubectl get pods -n calico-system \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{range .spec.containers[*]}{.image}{" "}{end}{"\n"}{end}'
```

### 6.3 Images pulled when workloads are installed

Not every image needs a separate manual `ctr pull`. When a Pod is created, kubelet asks containerd to make the referenced image available according to the Pod's `imagePullPolicy`. This was the path used for the Argo CD, MetalLB, and Traefik workloads after their manifests or Helm releases were applied.

The temporary cross-node networking test also used `busybox:1.36`; the image was pulled when the two test Pods were scheduled:

```bash
kubectl run net-test-master --image=busybox:1.36 --restart=Never -- sleep 3600
kubectl run net-test-worker --image=busybox:1.36 --restart=Never -- sleep 3600
```

Inspect the exact image names and tags used by all currently running workloads with:

```bash
kubectl get pods -A \
  -o jsonpath='{range .items[*]}{.metadata.namespace}{"/"}{.metadata.name}{"\t"}{range .spec.containers[*]}{.image}{" "}{end}{"\n"}{end}'

ctr -n k8s.io images list
```

The workload image inventory should be captured from the running cluster rather than guessed from chart names, because chart versions and values determine the actual component images.

## 7. Initialize the Kubernetes control plane

Run this only on `k8s-master`:

```bash
kubeadm init \
  --kubernetes-version v1.37.2 \
  --apiserver-advertise-address=192.168.56.41 \
  --pod-network-cidr=10.244.0.0/16
```

The API server advertises the Master Host-only IP. The Pod CIDR must match the Calico IP pool configured later.

Configure `kubectl` for the root shell on the Master:

```bash
export KUBECONFIG=/etc/kubernetes/admin.conf
echo 'export KUBECONFIG=/etc/kubernetes/admin.conf' >>/root/.bashrc
```

Check the control plane:

```bash
kubectl get nodes -o wide
kubectl get pods -n kube-system -o wide
```

Before the CNI is installed, the control-plane node and CoreDNS Pods may remain `NotReady`/`Pending`. That is expected at this point.

## 8. Install Calico with Tigera Operator

The selected CNI is Calico `v3.33.1`, installed using Tigera Operator `v1.44.1`.

On the Master:

```bash
mkdir -p /opt/calico-install
cd /opt/calico-install

curl -fLO https://raw.githubusercontent.com/projectcalico/calico/v3.33.1/manifests/v3_projectcalico_org.yaml
curl -fLO https://raw.githubusercontent.com/projectcalico/calico/v3.33.1/manifests/tigera-operator.yaml
curl -fLO https://raw.githubusercontent.com/projectcalico/calico/v3.33.1/manifests/custom-resources.yaml
```

Change the default Calico IP pool from `192.168.0.0/16` to the same Pod CIDR used by kubeadm (`10.244.0.0/16`):

```bash
sed -i 's|192.168.0.0/16|10.244.0.0/16|' custom-resources.yaml
grep -n 'cidr:' custom-resources.yaml
```

The chosen pool uses `VXLANCrossSubnet`, `natOutgoing: Enabled`, and `blockSize: 26`.

Apply the CRDs, the operator, and then the custom resources:

```bash
kubectl apply -f v3_projectcalico_org.yaml
kubectl apply -f tigera-operator.yaml
kubectl get pods -n tigera-operator -w

kubectl apply -f custom-resources.yaml
```

Wait for Calico components and cluster status:

```bash
kubectl get pods -A -o wide
kubectl get tigerastatus
kubectl get nodes -o wide
```

Expected result after Calico is ready: `calico` status is Available and the Master node becomes `Ready`; CoreDNS Pods should also become `Running`.

## 9. Join the worker node

On the Master, generate a fresh join command:

```bash
kubeadm token create --print-join-command
```

Run the generated command on `k8s-worker` as root. Do not store the generated token in this repository or in documentation.

After the join completes, verify from the Master:

```bash
kubectl get nodes -o wide
kubectl get pods -A -o wide
```

Expected nodes:

```text
k8s-master   Ready   control-plane   ...   v1.37.2   192.168.56.41
k8s-worker   Ready   <none>          ...   v1.37.2   192.168.56.42
```

## 10. Validate cross-node Pod networking and DNS

Two temporary BusyBox Pods were scheduled explicitly on different nodes:

```bash
kubectl run net-test-master \
  --image=busybox:1.36 \
  --restart=Never \
  --overrides='{"spec":{"nodeName":"k8s-master","containers":[{"name":"net-test","image":"busybox:1.36","command":["sh","-c","sleep 3600"]}]}}'

kubectl run net-test-worker \
  --image=busybox:1.36 \
  --restart=Never \
  --overrides='{"spec":{"nodeName":"k8s-worker","containers":[{"name":"net-test","image":"busybox:1.36","command":["sh","-c","sleep 3600"]}]}}'

kubectl get pods -o wide
```

At the time of the successful test, the Pod IPs were:

- `net-test-master`: `10.244.235.201` on `k8s-master`
- `net-test-worker`: `10.244.254.130` on `k8s-worker`

Test both directions from the Master:

```bash
kubectl exec net-test-master -- ping -c 4 10.244.254.130
kubectl exec net-test-worker -- ping -c 4 10.244.235.201
```

Both directions returned four replies with `0% packet loss`.

Test cluster DNS:

```bash
kubectl exec net-test-master -- \
  nslookup kubernetes.default.svc.cluster.local
```

The name resolved to the Kubernetes API Service IP `10.96.0.1` through the cluster DNS service `10.96.0.10`.

Remove the temporary Pods after testing:

```bash
kubectl delete pod net-test-master net-test-worker
```

## 11. Install Argo CD

Argo CD `v3.6.3` was installed in the `argocd` namespace from the versioned upstream installation manifest.

```bash
kubectl create namespace argocd

kubectl apply --server-side --force-conflicts \
  -n argocd \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.3/manifests/install.yaml
```

Verify components:

```bash
kubectl get pods -n argocd -o wide
kubectl get svc -n argocd
```

The initial admin password can be retrieved from the bootstrap Secret. The password was changed after the first login and must not be committed to Git:

```bash
kubectl get secret argocd-initial-admin-secret \
  -n argocd \
  -o jsonpath='{.data.password}' | base64 -d
echo
```

Username: `admin`.

### 11.1 Temporary access (port-forward)

Port-forwarding is a temporary tunnel. It stops when the foreground command is interrupted or its terminal closes; it does not stop the Argo CD Pods.

```bash
kubectl port-forward svc/argocd-server \
  -n argocd 8080:443 \
  --address 192.168.56.41
```

Open `https://192.168.56.41:8080` while the command is running.

## 12. Install Helm

Helm `v4.3.0` is installed on the Master. Helm is a Kubernetes package manager. A Chart packages templates and default configuration; Helm renders those templates into Kubernetes manifests using values, and manages the resulting installation as a Release.

Useful commands:

```bash
helm version --short
helm repo list
helm list -A
helm get manifest <release-name> -n <namespace>
```

Helm is a client-side tool and does not need to be installed on every worker node.

## 13. Install MetalLB

MetalLB `0.16.2` is installed with the official Helm chart in native Layer 2 mode. FRR and FRR-K8s are disabled because BGP is not required for this single-subnet lab.

Create the namespace and apply Pod Security labels:

```bash
kubectl create namespace metallb-system

kubectl label namespace metallb-system \
  pod-security.kubernetes.io/enforce=privileged \
  pod-security.kubernetes.io/audit=privileged \
  pod-security.kubernetes.io/warn=privileged \
  --overwrite
```

Create the Helm values file:

```bash
mkdir -p /opt/metallb
cat >/opt/metallb/values.yaml <<'VALUES'
speaker:
  frr:
    enabled: false

frrk8s:
  enabled: false
VALUES
```

Add the chart repository and install:

```bash
helm repo add metallb https://metallb.github.io/metallb
helm repo update

helm upgrade --install metallb metallb/metallb \
  --version 0.16.2 \
  --namespace metallb-system \
  -f /opt/metallb/values.yaml
```

Define the address pool and Layer 2 advertisement. The pool is outside the configured VirtualBox DHCP range and is announced only through `eth1`:

```bash
cat >/opt/metallb/config.yaml <<'METALLB_CONFIG'
apiVersion: metallb.io/v1beta1
kind: IPAddressPool
metadata:
  name: hostonly-pool
  namespace: metallb-system
spec:
  addresses:
    - 192.168.56.60-192.168.56.69
---
apiVersion: metallb.io/v1beta1
kind: L2Advertisement
metadata:
  name: hostonly-advertisement
  namespace: metallb-system
spec:
  ipAddressPools:
    - hostonly-pool
  interfaces:
    - eth1
METALLB_CONFIG

kubectl apply -f /opt/metallb/config.yaml
```

Verify:

```bash
kubectl get pods -n metallb-system -o wide
kubectl get ipaddresspool,l2advertisement -n metallb-system
```

Expected components: one MetalLB controller and a speaker Pod on each Kubernetes node, all `Running`.

## 14. Install Traefik Ingress Controller

Traefik is installed from its official Helm chart. The selected chart version is `42.4.1`.

Create values:

```bash
mkdir -p /opt/traefik
cat >/opt/traefik/values.yaml <<'TRAEFIK_VALUES'
deployment:
  replicas: 1

ingressClass:
  enabled: true
  isDefaultClass: true
  name: traefik

providers:
  kubernetesIngress:
    enabled: true

service:
  enabled: true
  spec:
    type: LoadBalancer
    externalTrafficPolicy: Cluster
TRAEFIK_VALUES
```

Install:

```bash
helm repo add traefik https://traefik.github.io/charts
helm repo update

helm upgrade --install traefik traefik/traefik \
  --version 42.4.1 \
  --namespace traefik \
  --create-namespace \
  -f /opt/traefik/values.yaml
```

Verify:

```bash
kubectl get pods,svc -n traefik -o wide
kubectl get ingressclass
```

Verified result in this lab:

- Traefik Pod: `Running`.
- Service type: `LoadBalancer`.
- MetalLB assigned external IP: `192.168.56.60`.
- Service ports: `80/TCP` and `443/TCP`.
- IngressClass: `traefik` (default class).

## 15. Argo CD hostname and HTTPS Ingress

The Traefik LoadBalancer is available at `192.168.56.60`. The desired Argo CD access path is `https://argocd.lab`, with TLS terminated at Traefik and HTTP used between Traefik and the `argocd-server` ClusterIP Service.

**Implementation note:** the TLS Secret, Argo CD `server.insecure` setting, and Traefik Ingress resource were created. Argo CD UI access was previously confirmed through port-forward. The final browser/curl result for `https://argocd.lab` was not captured in the verification evidence available for this handover, so that exact hostname check is left as a small follow-up.

Create a self-signed certificate for the lab hostname and store it as a Kubernetes TLS Secret:

```bash
openssl req -x509 -nodes -days 365 \
  -newkey rsa:2048 \
  -keyout /tmp/argocd.lab.key \
  -out /tmp/argocd.lab.crt \
  -subj '/CN=argocd.lab' \
  -addext 'subjectAltName=DNS:argocd.lab'

kubectl create secret tls argocd-lab-tls \
  --cert=/tmp/argocd.lab.crt \
  --key=/tmp/argocd.lab.key \
  -n argocd

rm -f /tmp/argocd.lab.key /tmp/argocd.lab.crt
```

Configure the Argo CD server for TLS termination at the Ingress Controller:

```bash
kubectl patch configmap argocd-cmd-params-cm \
  -n argocd \
  --type merge \
  -p '{"data":{"server.insecure":"true"}}'

kubectl rollout restart deployment argocd-server -n argocd
kubectl rollout status deployment argocd-server -n argocd
```

Create the Ingress resource:

```bash
cat >/opt/traefik/argocd-ingress.yaml <<'INGRESS_YAML'
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: argocd-ingress
  namespace: argocd
  annotations:
    traefik.ingress.kubernetes.io/router.entrypoints: websecure
spec:
  ingressClassName: traefik
  tls:
    - hosts:
        - argocd.lab
      secretName: argocd-lab-tls
  rules:
    - host: argocd.lab
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: argocd-server
                port:
                  number: 80
INGRESS_YAML

kubectl apply -f /opt/traefik/argocd-ingress.yaml
kubectl get ingress -n argocd
```

On the workstation (not inside a VM), add the local name mapping:

```bash
echo '192.168.56.60 argocd.lab' | sudo tee -a /etc/hosts
```

Verify from the workstation:

```bash
getent hosts argocd.lab
curl -kI https://argocd.lab
```

The certificate is self-signed, so browsers show a certificate warning unless the lab certificate is explicitly trusted. This is acceptable for a private lab, not a production certificate strategy.

## 16. GitLab Registry access from Kubernetes and Argo CD repository access

### 16.1 Containerd HTTP Registry configuration

Both Kubernetes nodes already had the CRI registry `config_path` set to `/etc/containerd/certs.d`. The following host configuration was added on **both** `k8s-master` and `k8s-worker` at `/etc/containerd/certs.d/registry.gitlab.lab:5050/hosts.toml`:

```toml
server = "http://registry.gitlab.lab:5050"

[host."http://registry.gitlab.lab:5050"]
  capabilities = ["pull", "resolve"]
```

Because containerd was already configured with `config_path`, the per-registry host configuration was picked up without restarting containerd.

### 16.2 Registry credentials and successful Pod image pulls

A Group Deploy Token with only `read_registry` scope was created in GitLab. Its username and token were used to create the Kubernetes Secret `gitlab-registry-pull` in namespace `staging`. The credential value is intentionally not recorded here.

The application image was tested on both nodes using the immutable image tag:

```text
registry.gitlab.lab:5050/devops-gitops-challenge/source-app:4ce344f1caedd414997e9432cd5a5be66e4677ca
```

Temporary Pods `registry-pull-master` and `registry-pull-worker` both reached `1/1 Running`. The full commit SHA was found in `/usr/share/nginx/html/index.html` from each Pod. The test Pods were then deleted. This is the direct evidence that the private image could be pulled and run on both Kubernetes nodes.

### 16.3 CoreDNS records and Argo CD Git credentials

CoreDNS was updated with a `hosts` plugin entry while preserving the existing Kubernetes and forwarding blocks:

```text
hosts {
   192.168.56.40 gitlab.lab registry.gitlab.lab
   fallthrough
}
```

A temporary Pod in namespace `argocd` successfully resolved:

- `gitlab.lab` to `192.168.56.40`
- `registry.gitlab.lab` to `192.168.56.40`
- `kubernetes.default.svc.cluster.local` to `10.96.0.1`

A Project Deploy Token with `read_repository` scope was created for the `app-gitops` project. It was stored as the Argo CD repository Secret `app-gitops-repo` in namespace `argocd`, labelled `argocd.argoproj.io/secret-type: repository`. In the Argo CD UI, the repository connection status was `Successful`. Token values are not stored in this repository.

## 17. Final verification snapshot — 2026-11-30

The following results were verified during the final end-to-end run:

| Check | Verified result |
|---|---|
| Kubernetes nodes | `k8s-master` and `k8s-worker` both `Ready`, Kubernetes `v1.37.2` |
| Calico | `v3.33.1`; TigeraStatus components available; cross-node Pod networking and cluster DNS passed |
| GitLab CE Omnibus | `gitlab/gitlab-ce:19.6.2-ce.0` running at `gitlab.lab` (`192.168.56.40`) |
| GitLab Container Registry | Enabled at `registry.gitlab.lab:5050`; unauthenticated `/v2/` returns the expected `401` authentication challenge |
| GitLab Runner | `19.6.1`, Group Runner, Docker Executor, Online; Docker smoke test passed |
| Repositories | Separate `source-app` and `app-gitops` projects in `devops-gitops-challenge` |
| Source pipeline | `validate`, `build-and-push`, and `update-gitops` all succeeded in Pipeline `3` |
| Immutable image | `registry.gitlab.lab:5050/devops-gitops-challenge/source-app:5857e68489d6931810ce03170db3480d67b0eda1` |
| GitOps update | Pipeline pushed commit `66a84d0` (`chore(gitops): update image to 5857e684`) to `app-gitops/main` |
| GitOps write credential | Project Access Token with `write_repository`, stored as protected, masked, hidden CI/CD variables; token value is not committed |
| Kubernetes private Registry pull | Private image successfully pulled by test Pods scheduled on both Master and Worker using `gitlab-registry-pull` |
| Argo CD repository access | Private `app-gitops` repository connection status `Successful` |
| Argo CD Application | `nginx-staging`, `Synced` and `Healthy`; automated sync, `selfHeal`, and `prune` enabled |
| Staging Deployment | `nginx-demo`, two available replicas, observed across the two nodes; RollingUpdate uses `maxSurge: 1`, `maxUnavailable: 0` |
| Kubernetes workload requirements | Service, `app.lab` Ingress, readiness/liveness probes, CPU/memory requests and limits, ConfigMap, demo-only Secret, and PDB (`minAvailable: 1`) are present |
| Application ingress | `curl -i http://app.lab` returned `HTTP/1.1 200 OK` from NGINX `1.30.8` |

The final successful application response displayed:

```text
Application Version: 1.0.3
Commit SHA: 5857e68489d6931810ce03170db3480d67b0eda1
Pipeline ID: 3
Build Time (UTC): 2026-11-30T08:28:14Z
```

The CI pipeline uses GitLab predefined variables for Registry authentication. The `update-gitops` job uses `GITOPS_REPO_USERNAME` and `GITOPS_REPO_TOKEN`; these are protected, masked, and hidden CI/CD variables. The pipeline does not run `kubectl`, `helm upgrade`, or `argocd app sync`. It only validates, builds, pushes, and updates Git; Argo CD performs deployment reconciliation.

The pipeline rules distinguish Merge Request validation from deployment-producing jobs: validation runs for Merge Request pipelines and branch pipelines, while image build/push and GitOps update are restricted to the default branch (`main`).

Useful health checks on the Master:

```bash
kubectl get nodes -o wide
kubectl get pods -A -o wide
kubectl get tigerastatus
kubectl get applications -n argocd
kubectl get deployment,service,ingress,pdb -n staging
kubectl get ipaddresspool,l2advertisement -n metallb-system
kubectl get pods,svc -n traefik -o wide
```

### 17.1 End-to-end CI-to-GitOps hand-off

Pipeline `3` completed all three jobs successfully for source commit `5857e68489d6931810ce03170db3480d67b0eda1`. The `update-gitops` job cloned `app-gitops`, updated `apps/staging/deployment.yaml` to the full source SHA, and pushed:

```text

66a84d0 chore(gitops): update image to 5857e684
```

Argo CD detected the new Git commit, synchronized the desired state, and Kubernetes completed the RollingUpdate. The final application page showed version `1.0.3`, Pipeline ID `3`, and the same full source commit SHA.

### 17.2 Acceptance scenarios

**Self-heal:** the Deployment was manually scaled from the Git-desired replica count of `2` to `3`. Argo CD `selfHeal` restored the count to `2`. The operator confirmed success; the terminal transcript was cleared during the session and is not available as retained command output.

**Prune:** a temporary ConfigMap named `prune-test` was added to Git and appeared in namespace `staging`. Its manifest was then removed from Git and pushed. Argo CD deleted the ConfigMap; a subsequent `kubectl get configmap prune-test -n staging` returned `NotFound`, while `nginx-staging` remained `Synced` and `Healthy`.

**Invalid-image failure and recovery:** the image tag was temporarily changed to a non-existent SHA. The new Pod entered `ErrImagePull` and `ImagePullBackOff`, while the existing ready replicas remained available during the RollingUpdate. Restoring the valid SHA `5857e68489d6931810ce03170db3480d67b0eda1` in Git triggered Argo CD reconciliation; `kubectl rollout status deployment/nginx-demo -n staging --timeout=300s` completed successfully. Both replicas returned to `Running`, the Application was `Synced` / `Healthy`, and `http://app.lab` served the expected version and commit SHA.

## 18. GitHub presentation and repository layout

The assignment requires two separate source and GitOps repositories. The live implementation has those two independent projects in the self-managed GitLab Group `devops-gitops-challenge`. A GitLab.com account could not be created for the task. After discussing this constraint with the evaluator, it was agreed that the source contents of both GitLab projects could be placed in the GitHub repository for presentation.

The GitHub repository therefore includes:

- [`gitlab/source-app/`](gitlab/source-app/) — presentation copy of the GitLab `source-app` project.
- [`gitlab/app-gitops/`](gitlab/app-gitops/) — presentation copy of the GitLab `app-gitops` project.
- [`gitlab/README.md`](gitlab/README.md) — GitLab Omnibus, Runner, Registry, and CI implementation record.

These are two separate project source trees nested under the infrastructure repository for presentation. Their original GitLab histories remain on the self-managed GitLab instance; nested `.git` metadata is deliberately omitted from this GitHub copy. The self-managed GitLab UI and Registry are on the private Host-only network and are not externally reachable by the evaluation team unless a separate approved access method is arranged.

## 19. Security and operational notes

- Never commit `admin.conf`, kubeconfig files, Vagrant private keys, kubeadm join tokens, Registry credentials, Deploy Tokens, Runner authentication tokens, `/srv/gitlab-runner/config/config.toml`, GitLab root passwords, or the Argo CD admin password.
- The GitLab Registry uses HTTP on the private Host-only network. Docker on the Runner VM and containerd on both Kubernetes nodes are explicitly configured for this lab endpoint. This is not a production TLS configuration.
- Kubernetes Registry pull credentials are stored in the `gitlab-registry-pull` Secret in namespace `staging`; the Argo CD Git read credential is stored in `app-gitops-repo` in namespace `argocd`. Neither value is committed to Git.
- The GitLab Runner mounts the host Docker socket. This grants powerful control of the Runner VM and is acceptable only for this isolated, trusted lab.
- The Argo CD Ingress certificate for `argocd.lab` is self-signed.
- MetalLB is configured for Layer 2 in one Host-only subnet. The control plane is a single node; the lab is not highly available.
- The `secret.yaml` under `gitlab/app-gitops/apps/staging` contains a dummy demonstration value only. Do not replace it with a real secret or commit real credentials.
- `.vagrant/` contains generated VM metadata and private keys. It is excluded from the deliverable and must not be committed.

## 20. Cleanup

Cleanup is destructive. Run it only when intentionally removing the lab. First remove the application and Argo CD resources from the Kubernetes API:

```bash
kubectl delete application nginx-staging -n argocd --ignore-not-found
kubectl delete -f /opt/traefik/argocd-ingress.yaml --ignore-not-found
helm uninstall traefik -n traefik
helm uninstall metallb -n metallb-system
kubectl delete namespace staging argocd
```

For a full Kubernetes node reset, run on both Kubernetes nodes:

```bash
kubeadm reset -f
rm -rf /etc/cni/net.d /var/lib/cni
```

To stop GitLab and Runner containers while preserving their persistent data, use `docker compose down` from their respective directories. Do **not** add `-v` and do not delete `/srv/gitlab/config`, `/srv/gitlab/logs`, `/srv/gitlab/data`, or `/srv/gitlab-runner/config` unless you intentionally want to discard that data.

Only after deciding that all VM data can be discarded, destroy the Vagrant environment from the host:

```bash
cd vagrant
vagrant destroy -f
```

## 21. Remaining submission work

The implementation and the three required reconciliation/recovery scenarios are complete. The remaining deliverable is to record the required 10–15 minute walkthrough video and provide the agreed GitHub presentation repository link to the evaluator.

Suggested video sequence:

1. Show the two Kubernetes nodes, `staging` namespace, and running Pods.
2. Show Pipeline `3` and its `validate`, `build-and-push`, and `update-gitops` jobs.
3. Show the SHA-tagged image in GitLab Container Registry and commit `66a84d0` in `app-gitops`.
4. Show the Argo CD `nginx-staging` Application as `Synced` / `Healthy`.
5. Open `http://app.lab` and point out the version, Pipeline ID, and full Commit SHA.
6. Demonstrate at least one reconciliation/recovery scenario; preferably summarize `selfHeal`, `prune`, and invalid-image recovery, including the observed outcomes.
7. Explain the accepted implementation deviations and the security/production limitations recorded above.

The `https://argocd.lab` Ingress was configured, but the final browser/curl verification for that exact hostname was not retained in the available evidence. Argo CD access through the documented port-forward method is available for the walkthrough; the application endpoint `http://app.lab` was verified with HTTP 200.

## 22. AI and external resources

AI assistance, official documentation, and external references were used during the lab. Suggested commands and configurations were checked against the running VMs and Kubernetes resources, with successful pipeline logs, Pod readiness, `TigeraStatus`, registry pulls, Argo CD health, and the live HTTP response used as evidence. Final responsibility for configuration, security, and reproducibility remains with the project owner.
