# GitLab Omnibus and GitLab Runner

> **Status:** GitLab Omnibus, Container Registry, Group Runner, source application Build/Push pipeline, and Kubernetes-to-Registry reachability have been deployed and verified. Kubernetes containerd authentication, GitOps automation, and Argo CD application sync remain in progress.
> **Last reviewed:** 2026-11-28
> **GitLab edition:** Community Edition (Omnibus Docker image)

This directory documents the GitLab portion of the GitOps lab: GitLab Omnibus, the integrated Container Registry, GitLab Runner, the two project repositories, and the CI-to-GitOps hand-off. It deliberately excludes Nexus; images in this phase are pulled from their upstream registries.

## 1. Scope and design

The lab uses a self-managed GitLab CE Omnibus instance in a Docker container on the GitLab VM. A separate GitLab Runner container runs on the Runner VM and uses the Docker executor. Both project repositories live in one GitLab Group but remain separate repositories:

- `source-app`: application source, Dockerfile, validation/tests, and `.gitlab-ci.yml`.
- `app-gitops`: Kubernetes desired state and the Argo CD Application definition.

The CI pipeline builds and pushes an immutable image tag, then commits the new tag to `app-gitops`. It must not deploy directly to Kubernetes. Argo CD watches `app-gitops` and reconciles the desired state.

## 2. VM inventory and local names

The following addresses are taken from the current `vagrant/Vagrantfile` and `vagrant/bootstrap.sh` in this repository:

| VM / service | Host-only address | Name |
|---|---:|---|
| GitLab Omnibus VM | `192.168.56.40` | `gitlab.lab` |
| GitLab Registry endpoint | `192.168.56.40:5050` | `registry.gitlab.lab:5050` |
| GitLab Runner VM | `192.168.56.43` | `gitlab-runner.lab` |
| Kubernetes Master | `192.168.56.41` | `k8s-master.lab` |
| Kubernetes Worker | `192.168.56.42` | `k8s-worker.lab` |

The Vagrant bootstrap script adds the GitLab, Registry, Runner, and Kubernetes host mappings to the VMs' `/etc/hosts` files. The workstation needs its own mapping for browser access if it does not already have one:

```bash
sudo sh -c 'grep -qE "(^|[[:space:]])gitlab\.lab([[:space:]]|$)" /etc/hosts || echo "192.168.56.40 gitlab.lab registry.gitlab.lab" >> /etc/hosts'
```

Check name resolution from the GitLab VM and Runner VM:

```bash
getent hosts gitlab.lab
getent hosts registry.gitlab.lab
getent hosts gitlab-runner.lab
```

> If the live Vagrant configuration has different IPs, update this table and the local host mappings before deploying. Do not silently mix this lab's `.40` / `.43` addresses with addresses from another lab.

## 3. Pinned image versions

The selected image tags for this guide are:

```bash
docker pull gitlab/gitlab-ce:19.6.2-ce.0
docker pull gitlab/gitlab-runner:alpine-v19.6.1
```

GitLab Runner's major.minor version should match the GitLab instance's major.minor version. Patch versions do not have to be identical. The pinned tags above use the `19.6` release line. Re-check upstream tags before making a deliberate version upgrade:

- GitLab CE Omnibus image tags: <https://hub.docker.com/r/gitlab/gitlab-ce/tags>
- GitLab Runner image tags: <https://hub.docker.com/r/gitlab/gitlab-runner/tags>
- Runner/GitLab compatibility guidance: <https://docs.gitlab.com/runner/#gitlab-runner-versions>

Do not use `latest` for this lab. Keep the image tags pinned in the Compose files and this document.

## 4. Pre-flight checks

Run on the GitLab VM (`192.168.56.40`) and Runner VM (`192.168.56.43`) as appropriate:

```bash
hostnamectl
ip -br address
docker version
docker compose version
```

The GitLab VM needs Docker Engine and the Compose plugin. The Runner VM also needs Docker Engine because its Docker executor starts job containers through the VM's Docker daemon.

Before creating or replacing any container, inspect what already exists. This is important if an earlier GitLab container or data volume is already present:

```bash
docker ps -a --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
docker volume ls
```

For an existing GitLab container, inspect its mounts and configured image before changing anything:

```bash
docker inspect <existing-gitlab-container> \
  --format '{{.Config.Image}}{{println}}{{json .Mounts}}'
```

Do not remove the old container, delete `/etc/gitlab`, `/var/opt/gitlab`, or `/var/log/gitlab`, or start a second Omnibus instance against the same data directories. Back up existing GitLab data and confirm the supported upgrade path before changing an existing instance's version.

## 5. Deploy GitLab CE Omnibus

All commands in this section run on the **GitLab VM** (`192.168.56.40`). The Compose deployment persists GitLab configuration, logs, and application data on the VM filesystem.

### 5.1 Create persistent directories

```bash
sudo mkdir -p /opt/gitlab
sudo mkdir -p /srv/gitlab/config /srv/gitlab/logs /srv/gitlab/data
cd /opt/gitlab
```

### 5.2 Create the Compose file

Create `/opt/gitlab/compose.yml`:

```yaml
services:
  gitlab:
    image: gitlab/gitlab-ce:19.6.2-ce.0
    container_name: gitlab
    hostname: gitlab.lab
    restart: unless-stopped
    shm_size: "256m"
    environment:
      GITLAB_OMNIBUS_CONFIG: |
        external_url 'http://gitlab.lab'
        gitlab_rails['gitlab_shell_ssh_port'] = 2222

        registry_external_url 'http://registry.gitlab.lab:5050'
        gitlab_rails['registry_enabled'] = true
        registry['enable'] = true
        registry_nginx['listen_port'] = 5050
        registry_nginx['listen_https'] = false
    ports:
      - "80:80"
      - "2222:22"
      - "5050:5050"
    volumes:
      - /srv/gitlab/config:/etc/gitlab
      - /srv/gitlab/logs:/var/log/gitlab
      - /srv/gitlab/data:/var/opt/gitlab
```

The `external_url` is the browser and HTTP clone URL. The Registry uses a separate hostname and port. SSH clone URLs use host port `2222`, which maps to port `22` inside the container. This lab configuration uses HTTP on the private Host-only network; it is not a production TLS configuration.

### 5.3 Validate and start GitLab

```bash
cd /opt/gitlab
docker compose -f compose.yml config --quiet
docker compose -f compose.yml pull
docker compose -f compose.yml up -d
```

Watch first boot:

```bash
docker logs -f gitlab
```

Initial Omnibus configuration can take several minutes. In another terminal, check:

```bash
docker exec gitlab gitlab-ctl status
docker exec gitlab gitlab-rake gitlab:check SANITIZE=true
```

Check the web endpoint:

```bash
curl -I http://gitlab.lab/users/sign_in
```

### 5.4 Initial root password

On a new installation, retrieve the one-time initial password from the container:

```bash
docker exec gitlab grep 'Password:' /etc/gitlab/initial_root_password
```

The file is temporary and may be removed after the initial period. Sign in at `http://gitlab.lab` with username `root`, change the password, and store it in the lab's password manager or another secure local location. Never put the password in this repository, a `.env` committed to Git, or a terminal transcript shared publicly.

If the initial password file is no longer available, use the documented GitLab root-password reset procedure for the exact installed version rather than recreating the instance or deleting its data.

## 6. Verify the integrated Container Registry

### 6.1 Confirm Registry is enabled

```bash
docker exec gitlab gitlab-rails runner 'puts Gitlab.config.registry.enabled'
```

Expected output:

```text
true
```

Check the unauthenticated Registry API endpoint:

```bash
curl -i http://registry.gitlab.lab:5050/v2/
```

An HTTP `401 Unauthorized` response with a Registry authentication challenge is expected when no credentials are supplied. It confirms the endpoint is reachable; it is not a failed Registry deployment.

### 6.2 Docker daemon on the Runner VM

Because this lab's Registry endpoint uses HTTP, the Docker daemon used by the Runner must explicitly treat it as an insecure Registry. On the **Runner VM**, merge this entry into `/etc/docker/daemon.json` without deleting any existing Docker settings:

```json
{
  "insecure-registries": ["registry.gitlab.lab:5050"]
}
```

If `/etc/docker/daemon.json` already exists, preserve its other keys and add the Registry hostname to the existing `insecure-registries` array. Then restart Docker:

```bash
sudo systemctl restart docker
sudo docker info | sed -n '/Insecure Registries/,+5p'
```

The Kubernetes nodes use `containerd`, not this Docker daemon. Their Registry trust and HTTP configuration must be handled separately before scheduling workloads that pull from the GitLab Registry; see the Kubernetes handover and the later application deployment phase.

## 7. Deploy GitLab Runner

All commands in this section run on the **Runner VM** (`192.168.56.43`). The Runner container configuration is persisted on the VM.

### 7.1 Create directories

```bash
sudo mkdir -p /opt/gitlab-runner
sudo mkdir -p /srv/gitlab-runner/config
cd /opt/gitlab-runner
```

### 7.2 Create the Runner Compose file

Create `/opt/gitlab-runner/compose.yml`:

```yaml
services:
  gitlab-runner:
    image: gitlab/gitlab-runner:alpine-v19.6.1
    container_name: gitlab-runner
    restart: unless-stopped
    volumes:
      - /srv/gitlab-runner/config:/etc/gitlab-runner
      - /var/run/docker.sock:/var/run/docker.sock
```

Validate, pull, and start:

```bash
cd /opt/gitlab-runner
docker compose -f compose.yml config --quiet
docker compose -f compose.yml pull
docker compose -f compose.yml up -d
```

Verify the Runner container and version:

```bash
docker ps --filter name=gitlab-runner
docker exec gitlab-runner gitlab-runner --version
```

### 7.3 Create a Group Runner in GitLab

Create a GitLab Group named `devops-gitops-challenge`, then create these two separate projects inside it:

- `source-app`
- `app-gitops`

Create a **Group Runner** for this group so the same controlled Runner can execute jobs from both repositories. In the GitLab UI, open the Group's **Build → Runners** page and create a Runner. Select the intended tags (for example `docker`) and decide explicitly whether untagged jobs are allowed.

Copy the generated Runner authentication token (`glrt-...`) from the UI. It is a secret: do not put it in this file, shell scripts, Git, screenshots, or CI logs. Use the token immediately to register the Runner.

### 7.4 Register the Runner

On the Runner VM, run the interactive registration command:

```bash
docker exec -it gitlab-runner gitlab-runner register
```

Use these values when prompted:

| Prompt | Value |
|---|---|
| GitLab instance URL | `http://gitlab.lab` |
| Authentication token | The one-time displayed Group Runner token (`glrt-...`) |
| Runner description | `gitlab-runner-docker` |
| Tags | `docker` |
| Executor | `docker` |
| Default Docker image | `docker:cli` |

The generated registration is stored in `/srv/gitlab-runner/config/config.toml` on the Runner VM. Do not commit that file; it contains the Runner authentication token.

### 7.5 Configure the Docker executor

After registration, edit `/srv/gitlab-runner/config/config.toml`. Keep the token generated by the registration command unchanged, and ensure the Docker executor section contains the socket mount and a cache volume:

```toml
[runners.docker]
  image = "docker:cli"
  privileged = false
  volumes = ["/cache", "/var/run/docker.sock:/var/run/docker.sock"]
  pull_policy = ["if-not-present"]
```

The socket bind allows CI job containers to use the Runner VM's Docker daemon for image build and push. Access to `/var/run/docker.sock` is effectively privileged access to the Runner VM. This is acceptable only for this isolated, trusted lab; do not use this configuration for untrusted projects or as a general multi-tenant production Runner. Docker-in-Docker is an alternative, but it requires a separate privileged-runner security decision.

Restart and validate:

```bash
docker restart gitlab-runner
docker logs --tail=100 gitlab-runner
docker exec gitlab-runner gitlab-runner verify
```

In the GitLab Group's **Build → Runners** page, confirm the Runner is online and available to both projects.

## 8. End-to-end connectivity checks

Run these checks before creating the CI pipeline.

### From the Runner VM

```bash
getent hosts gitlab.lab registry.gitlab.lab
curl -I http://gitlab.lab/users/sign_in
curl -i http://registry.gitlab.lab:5050/v2/
```

The Registry's unauthenticated `401` is expected. A DNS failure, connection timeout, or `Connection refused` is not expected.

### From the GitLab VM

```bash
docker exec gitlab gitlab-ctl status
docker exec gitlab gitlab-rails runner 'puts Gitlab.config.registry.enabled'
```

### From the workstation

```bash
getent hosts gitlab.lab registry.gitlab.lab
curl -I http://gitlab.lab/users/sign_in
```

Open the GitLab UI at <http://gitlab.lab>.

## 9. Repository design

Create this Group and the two independent repositories:

```text
devops-gitops-challenge/
├── source-app/
│   ├── application source
│   ├── Dockerfile
│   ├── .gitlab-ci.yml
│   └── README.md
└── app-gitops/
    ├── argocd/
    │   └── application.yaml
    ├── apps/
    │   └── staging/
    │       ├── deployment.yaml
    │       ├── service.yaml
    │       ├── ingress.yaml
    │       ├── configmap.yaml
    │       ├── secret.yaml (or an encrypted/externally managed equivalent)
    │       └── pdb.yaml
    └── README.md
```

The Source Repository contains the application and its CI pipeline. The GitOps Repository contains only the desired Kubernetes state. They are separate Git histories but connected by the pipeline's controlled Git write to `app-gitops`.

## 10. CI/CD flow and boundaries

```mermaid
flowchart LR
    DEV[Developer push / merge] -.-> SOURCE[(source-app)]
    SOURCE -.-> PIPE[GitLab CI pipeline]
    PIPE -.-> TEST[Validate / Test]
    TEST -.-> BUILD[Build container image]
    BUILD -.-> REG[(GitLab Container Registry)]
    BUILD -.-> TAG[Immutable CI_COMMIT_SHA tag]
    TAG -.-> UPDATE[Update image tag]
    UPDATE -.-> GITOPS[(app-gitops)]
    GITOPS -.-> ARGO[Argo CD repo-server]
    ARGO -.-> SYNC[Automated Sync / Self Heal / Prune]
    SYNC -.-> K8S[Kubernetes staging namespace]
    K8S -.-> INGRESS[Traefik Ingress]
    INGRESS -.-> USER[Local app hostname]
```

The pipeline may build, test, authenticate to the Registry, push an image, and commit a new image tag to the GitOps Repository. It must not run `kubectl apply`, `helm upgrade`, or `argocd app sync` to deploy the application. Argo CD is the reconciler responsible for applying the GitOps Repository's desired state.

## 11. Important network integration notes

- VM `/etc/hosts` entries do not automatically become DNS entries inside Kubernetes Pods.
- Before Argo CD accesses the private GitLab repository by hostname, make sure `gitlab.lab` resolves from the `argocd-repo-server` Pod. This can be provided by cluster DNS (for example, a controlled CoreDNS hosts entry) or another DNS service reachable by Pods. Do not assume a VM's `/etc/hosts` is inherited by Pods.
- Before a Kubernetes node pulls images from `registry.gitlab.lab:5050`, configure that node's `containerd` registry host settings for the HTTP endpoint and add Kubernetes `imagePullSecrets` for private projects as needed.
- Do not expose the private Registry or GitLab instance to the public Internet just to make the lab work. The current scope uses the Host-only lab network.

## 12. Secret handling

Never commit any of the following:

- GitLab root password or initial password file.
- Group Runner authentication token or `/srv/gitlab-runner/config/config.toml`.
- Personal access tokens, project/group access tokens, or deploy tokens.
- Registry passwords or Kubernetes `imagePullSecrets` containing raw credentials.
- `/srv/gitlab/config`, `/srv/gitlab/data`, `/srv/gitlab/logs`, or Runner configuration directories.

Use GitLab predefined CI/CD variables (`CI_REGISTRY`, `CI_REGISTRY_USER`, and `CI_REGISTRY_PASSWORD`) for the pipeline's Registry login. Use a narrowly scoped credential for writing to the GitOps Repository, stored as a masked/protected CI/CD variable. The token value must never be printed in pipeline logs.

## 13. Operational commands

### GitLab Omnibus

```bash
docker ps --filter name=gitlab
docker logs --tail=100 gitlab
docker exec gitlab gitlab-ctl status
docker exec gitlab gitlab-ctl tail
```

### GitLab Runner

```bash
docker ps --filter name=gitlab-runner
docker logs --tail=100 gitlab-runner
docker exec gitlab-runner gitlab-runner --version
docker exec gitlab-runner gitlab-runner verify
```

### Compose lifecycle

```bash
# Apply a reviewed Compose change
docker compose -f /opt/gitlab/compose.yml up -d

# Runner configuration changes
docker compose -f /opt/gitlab-runner/compose.yml up -d
```

Do not use `docker compose down -v` for GitLab or Runner. Do not delete persistent directories as a troubleshooting shortcut.

## 14. Completion checklist

Mark an item complete only after collecting its command output or UI evidence:

- [x] GitLab CE Omnibus `19.6.2-ce.0` is running on the GitLab VM.
- [x] GitLab UI is reachable at `http://gitlab.lab` and root login/password change completed.
- [x] Registry is enabled; `registry.gitlab.lab:5050/v2/` returns the expected HTTP `401 Unauthorized` authentication challenge.
- [x] Runner `19.6.1` is registered as a Group Runner and shown online.
- [x] Runner Docker executor passed a minimal CI job, including `docker version`, `docker info`, and `docker run --rm hello-world`.
- [x] Group `devops-gitops-challenge` exists.
- [x] `source-app` and `app-gitops` exist as separate repositories and were cloned successfully over SSH.
- [x] CI validates the NGINX application, builds an image, authenticates to the Registry, and pushes an image tagged with the full commit SHA.
- [ ] CI updates the GitOps Repository without deploying directly to Kubernetes.
- [ ] Argo CD can resolve and clone the GitOps Repository.
- [ ] Argo CD syncs the staging workload and the required acceptance scenarios pass.

## 15. Assignment-specific delivery note

The assignment asks for two separate repositories and a handover document. This lab implements the same logical separation using the self-managed GitLab Omnibus instance, because a GitLab.com account is unavailable. The GitLab instance is on a private Host-only network, so external evaluators cannot reach it unless a secure, temporary access method is separately arranged. Record this limitation honestly in the final handover; do not publish credentials or expose the service without an approved access plan.


## 16. Verified implementation record — 2026-11-28

This section records work that has been executed and confirmed in the lab. The checkboxes above reflect this evidence. No credentials or token values are recorded here.

### 16.1 GitLab Omnibus is running

The GitLab VM is `192.168.56.40` (`gitlab.lab`). The running image is pinned to:

```text
gitlab/gitlab-ce:19.6.2-ce.0
```

The deployment uses Docker Compose at `/opt/gitlab/compose.yml` and persistent host directories:

| Host path | Container path | Purpose |
|---|---|---|
| `/srv/gitlab/config` | `/etc/gitlab` | Omnibus configuration |
| `/srv/gitlab/logs` | `/var/log/gitlab` | GitLab logs |
| `/srv/gitlab/data` | `/var/opt/gitlab` | Repositories, database, and application data |

The configured endpoints are:

- Web UI: `http://gitlab.lab`
- SSH clone: `ssh://git@gitlab.lab:2222/<group>/<project>.git`
- Registry: `http://registry.gitlab.lab:5050`

The Container Registry is enabled. A request to `http://registry.gitlab.lab:5050/v2/` returns `401 Unauthorized` with a Bearer authentication challenge. This is the expected unauthenticated response for a private Registry and confirms endpoint reachability.

Useful checks on the GitLab VM:

```bash
docker ps --filter name=gitlab
docker exec gitlab gitlab-ctl status
docker exec gitlab gitlab-rails runner 'puts Gitlab.config.registry.enabled'
curl -i http://registry.gitlab.lab:5050/v2/
```

### 16.2 GitLab Runner is registered and online

The Runner VM is `192.168.56.43` (`gitlab-runner.lab`). The running image is:

```text
gitlab/gitlab-runner:alpine-v19.6.1
```

Docker Engine on the Runner VM is `29.10.1`. The Runner is registered as a Group Runner in `devops-gitops-challenge`, uses the `docker` executor, and is shown as Online in the GitLab UI.

Its Compose file is `/opt/gitlab-runner/compose.yml`. Persistent Runner configuration is mounted from:

```text
/srv/gitlab-runner/config -> /etc/gitlab-runner
/var/run/docker.sock -> /var/run/docker.sock
```

The generated `/srv/gitlab-runner/config/config.toml` exists on the host and has restrictive permissions. It contains the Runner authentication token and must not be committed or copied into this repository. The Docker executor uses `docker:29-cli`, `privileged = false`, and the host Docker socket. This is a trusted, single-purpose lab Runner; access to the socket grants powerful control over the Runner VM.

Verify it with:

```bash
docker compose -f /opt/gitlab-runner/compose.yml ps
docker exec gitlab-runner gitlab-runner --version
docker exec gitlab-runner gitlab-runner verify
docker inspect gitlab-runner --format '{{range .Mounts}}{{println .Source "->" .Destination}}{{end}}'
```

### 16.3 Runner smoke-test pipeline passed

A first pipeline was run from `source-app` to verify the runner/executor path. The job used `docker:29-cli` and ran:

```bash
docker version
docker info
docker run --rm hello-world
```

The job finished with `Job succeeded` and printed `Hello from Docker!`. This confirms that GitLab scheduled the job, the Runner created its Docker-executor job container, and the job could communicate with the Runner VM's Docker Engine through the socket mount.

### 16.4 Source and GitOps repositories created

Both repositories exist as separate projects inside the GitLab Group `devops-gitops-challenge`:

- `source-app`
- `app-gitops`

They were cloned successfully from the workstation:

```bash
git clone ssh://git@gitlab.lab:2222/devops-gitops-challenge/source-app.git
git clone ssh://git@gitlab.lab:2222/devops-gitops-challenge/app-gitops.git
```

SSH authentication was verified with `ssh -T git@gitlab.lab`, which returned the GitLab welcome message for the root account. Do not use the root account for CI-to-GitOps automation; create a narrowly scoped credential for that later integration.

### 16.5 NGINX application image build and Registry push passed

The `source-app` repository contains a small static web application served by the official NGINX image `nginx:1.30.8`. The page template receives four build-time values:

- `APP_VERSION`
- `COMMIT_SHA`
- `PIPELINE_ID`
- `BUILD_TIME`

The Dockerfile uses `ARG` values and `envsubst` to render these values into `/usr/share/nginx/html/index.html`. The page therefore identifies the exact build that is running.

The source repository contains:

```text
source-app/
├── .gitlab-ci.yml
├── .dockerignore
├── Dockerfile
├── README.md
└── site/
    └── index.html.template
```

The current pipeline stages are `validate` and `build`. The validation job checks the Dockerfile and required template placeholders. The build job logs in using GitLab predefined Registry variables, builds the image, checks the rendered page and NGINX configuration, pushes the immutable full-commit-SHA tag, and logs out. The build/push job runs on the default branch (`main`).

A successful pipeline was confirmed for commit:

```text
4ce344f1caedd414997e9432cd5a5be66e4677ca
```

The pushed image is:

```text
registry.gitlab.lab:5050/devops-gitops-challenge/source-app:4ce344f1caedd414997e9432cd5a5be66e4677ca
```

Registry manifest digest reported by the successful push:

```text
sha256:6c67cf1b90c20001366e2a5aa1c4927368c072266d6c37c5219fc4eabc96753d
```

The pipeline completed with `Job succeeded`. This confirms Registry authentication and image push from the Runner VM. It does not yet prove that Kubernetes can pull the private image; that is a separate containerd and Kubernetes credential configuration step.

### 16.6 Kubernetes nodes can reach the GitLab Registry endpoint

On both Kubernetes nodes (`k8s-master` and `k8s-worker`), the following checks were run:

```bash
getent hosts registry.gitlab.lab
curl -sSI http://registry.gitlab.lab:5050/v2/ | head
```

Both nodes resolved the Registry hostname to `192.168.56.40` and received:

```text
HTTP/1.1 401 Unauthorized
Docker-Distribution-Api-Version: registry/2.0
Www-Authenticate: Bearer realm="http://gitlab.lab/jwt/auth",service="container_registry"
```

This proves DNS resolution and HTTP connectivity from both Kubernetes nodes. The `401` is expected without Registry credentials. The authentication challenge also shows that the Registry token service is `http://gitlab.lab/jwt/auth`; the node operating systems must be able to resolve `gitlab.lab` as well as `registry.gitlab.lab`.

Both nodes use containerd `2.4.2`. Their active CRI registry configuration already points to:

```toml
[plugins.'io.containerd.cri.v1.images'.registry]
  config_path = "/etc/containerd/certs.d"
```

The `config_path` is present on both nodes. The per-registry `hosts.toml` for `registry.gitlab.lab:5050` and Kubernetes Registry credentials have **not** yet been created. Do not mark private image pulls as complete until an actual Pod has successfully pulled the SHA-tagged image.

### 16.7 Current implementation boundary

Completed and verified at this point:

- GitLab CE Omnibus and its Registry are running.
- A Group Runner is online and has passed a Docker smoke test.
- Both project repositories exist.
- The source application has passed validation, built successfully, and pushed an immutable SHA-tagged image.
- Both Kubernetes nodes can resolve and reach the Registry endpoint.

Still pending:

1. Configure containerd HTTP host settings for `registry.gitlab.lab:5050` on both Kubernetes nodes.
2. Create a Group Deploy Token with `read_registry` scope and store it in a Kubernetes `imagePullSecret` in the `staging` namespace.
3. Verify that a Pod scheduled on each node can pull the private image.
4. Build the Kubernetes workload manifests in `app-gitops`.
5. Configure Argo CD to clone the private GitOps repository and create its Application.
6. Extend the pipeline so it commits the new image tag to `app-gitops`, without directly deploying to Kubernetes.
7. Verify Ingress access, automated sync, self-heal, prune, and image-recovery scenarios.

