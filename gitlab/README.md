# GitLab Omnibus and GitLab Runner

> **Status:** GitLab Omnibus, Container Registry, Group Runner, the three-job Source pipeline, automatic GitOps image-tag update, Argo CD reconciliation, and all three requested acceptance scenarios are implemented and verified.
> **Last reviewed:** 2026-11-30
> **GitLab edition:** Community Edition (Omnibus Docker image)

This directory documents GitLab Omnibus, the integrated Container Registry, GitLab Runner, the two separate GitLab projects, and the CI-to-GitOps hand-off. The project source snapshots are included alongside this guide under `source-app/` and `app-gitops/` for GitHub presentation. GitLab setup and runtime remain on the self-managed GitLab CE instance in the private lab.

## 1. Scope and design

The lab uses a self-managed GitLab CE Omnibus instance in a Docker container on the GitLab VM. A separate GitLab Runner container runs on the Runner VM and uses the Docker executor. Both project repositories live in one GitLab Group but remain separate repositories:

- `source-app`: application source, Dockerfile, validation/tests, and `.gitlab-ci.yml`.
- `app-gitops`: Kubernetes desired state and the Argo CD Application definition.

The Source pipeline has three stages named `validate`, `build`, and `update-gitops`, with corresponding jobs `validate`, `build-and-push`, and `update-gitops`. It validates the NGINX application, builds and pushes an image tagged with the full source commit SHA, then uses a narrowly scoped Project Access Token to commit the new image reference to `app-gitops`. Argo CD detects that Git change and reconciles the staging manifests. The pipeline does not deploy directly to Kubernetes.

The job rules separate validation from delivery: `validate` runs for Merge Request pipelines and branch pipelines; `build-and-push` and `update-gitops` run only on the default branch (`main`). The `update-gitops` script also checks that the ref is protected before it uses the protected GitOps credentials.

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

        # Resource tuning used for this small lab VM
        puma['worker_processes'] = 0
        sidekiq['concurrency'] = 5
        alertmanager['enable'] = false
        gitlab_exporter['enable'] = false
        gitlab_kas['enable'] = false
        node_exporter['enable'] = false
        postgres_exporter['enable'] = false
        prometheus_monitoring['enable'] = false
        prometheus['enable'] = false
        puma['exporter_enabled'] = false
        redis_exporter['enable'] = false
        sidekiq['metrics_enabled'] = false

        gitlab_rails['env'] = {
          'MALLOC_CONF' => 'dirty_decay_ms:1000,muzzy_decay_ms:1000'
        }

        gitaly['configuration'] = {
          concurrency: [
            {
              'rpc' => "/gitaly.SmartHTTPService/PostReceivePack",
              'max_per_repo' => 3,
            },
            {
              'rpc' => "/gitaly.SSHService/SSHUploadPack",
              'max_per_repo' => 3,
            },
          ],
        }

        gitaly['env'] = {
          'MALLOC_CONF' => 'dirty_decay_ms:1000,muzzy_decay_ms:1000',
          'GITALY_COMMAND_SPAWN_MAX_PARALLEL' => '2'
        }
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
    extra_hosts:
      - "gitlab.lab:192.168.56.40"
      - "registry.gitlab.lab:192.168.56.40"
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

### 7.4 Prepare the Docker executor template and register

The lab stores a reusable Docker executor template at `/srv/gitlab-runner/config/runner-template.toml`. Create it on the Runner VM:

```bash
cat > /srv/gitlab-runner/config/runner-template.toml <<'EOF'
[[runners]]
  [runners.docker]
    image = "docker:29-cli"
    privileged = false
    pull_policy = "if-not-present"
    allowed_pull_policies = ["if-not-present"]
    volumes = [
      "/cache",
      "/var/run/docker.sock:/var/run/docker.sock"
    ]
    extra_hosts = [
      "gitlab.lab:192.168.56.40",
      "registry.gitlab.lab:192.168.56.40"
    ]
EOF
```

Register interactively using the Group Runner authentication token generated by GitLab:

```bash
docker compose exec gitlab-runner \
  gitlab-runner register \
  --template-config /etc/gitlab-runner/runner-template.toml
```

Use these values when prompted:

| Prompt | Value |
|---|---|
| GitLab instance URL | `http://gitlab.lab` |
| Authentication token | The Group Runner token generated by the GitLab UI (`glrt-...`) |
| Runner name (local config name) | `docker` |
| Executor | `docker` |
| Default Docker image | `docker:29-cli` |

Runner tags and the untagged-job policy are configured when creating the Group Runner in the GitLab UI. The generated `/srv/gitlab-runner/config/config.toml` contains the authentication token; never commit or publish this file.

### 7.5 Verify the Docker executor configuration

The generated `/srv/gitlab-runner/config/config.toml` should preserve the token written by registration and the Docker executor settings supplied by the template. In particular, verify that the config includes the `docker:29-cli` image, `privileged = false`, a `/cache` volume, the Docker socket bind, the `if-not-present` pull policy, and the two `extra_hosts` entries.

The socket bind lets CI job containers use the Runner VM's Docker daemon for image build and push. Access to `/var/run/docker.sock` grants powerful control over the Runner VM. This is acceptable only for this isolated, trusted lab; do not use this configuration for untrusted projects or as a general multi-tenant production Runner.

Validate:

```bash
docker compose ps
docker exec gitlab-runner gitlab-runner --version
docker exec gitlab-runner gitlab-runner verify
docker inspect gitlab-runner --format '{{range .Mounts}}{{println .Source "->" .Destination}}{{end}}'
```

In the GitLab Group's **Build → Runners** page, confirm that the Runner is Online and available to both projects.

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

The Group and its two independent repositories have been created in the live GitLab instance. The GitHub presentation copies are under `gitlab/source-app/` and `gitlab/app-gitops/` in the parent repository.

The live GitLab Group contains:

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
    │       ├── namespace.yaml
    │       ├── deployment.yaml
    │       ├── service.yaml
    │       ├── ingress.yaml
    │       ├── configmap.yaml
    │       ├── secret.yaml (dummy value only)
    │       └── pdb.yaml
    └── README.md
```

The Source Repository contains the application and its CI pipeline. The GitOps Repository contains only the desired Kubernetes state. They are separate Git histories. The `update-gitops` job in `source-app` uses a Project Access Token with `write_repository` scope to update the image tag in `app-gitops`; the token is stored as protected, masked, and hidden CI/CD variables in `source-app`.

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

The pipeline validates the source, authenticates to the Registry, builds an image, and pushes a full-commit-SHA tag. Its `update-gitops` job then commits the new image tag to the GitOps Repository. The pipeline does not run `kubectl apply`, `helm upgrade`, or `argocd app sync` to deploy the application. Argo CD is the reconciler responsible for applying the GitOps Repository's desired state.

## 11. Important network integration notes

- VM `/etc/hosts` entries do not automatically become DNS entries inside Kubernetes Pods. CoreDNS was updated with a `hosts` entry mapping `gitlab.lab` and `registry.gitlab.lab` to `192.168.56.40`; resolution from a temporary Pod in `argocd` was verified.
- Both Kubernetes nodes use `/etc/containerd/certs.d/registry.gitlab.lab:5050/hosts.toml` for the HTTP Registry endpoint. The `gitlab-registry-pull` Secret in `staging` supplies read-only Registry credentials to the workload.
- Argo CD reads the private `app-gitops` repository using the `app-gitops-repo` repository Secret in namespace `argocd`. Its connection status was verified as `Successful`.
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

- [x] GitLab CE Omnibus `19.6.2-ce.0` is running on `192.168.56.40`.
- [x] GitLab UI is reachable at `http://gitlab.lab`; root password was changed after first login.
- [x] Registry is enabled at `registry.gitlab.lab:5050`; unauthenticated `/v2/` returns the expected `401` challenge.
- [x] GitLab Runner `19.6.1` is registered as a Group Runner and shown Online.
- [x] Docker Executor smoke-test pipeline passed, including `docker run --rm hello-world`.
- [x] Group `devops-gitops-challenge` and the separate `source-app` / `app-gitops` projects exist.
- [x] Source validation and NGINX image Build/Push succeeded with a full commit-SHA tag.
- [x] Both Kubernetes nodes have the HTTP Registry host configuration and can pull the private image using `gitlab-registry-pull`.
- [x] CoreDNS resolves GitLab hostnames from Pods.
- [x] Argo CD can read the private GitOps project; repository connection status is `Successful`.
- [x] Argo CD Application `nginx-staging` is `Synced` and `Healthy`, with automated sync, `selfHeal`, and `prune` enabled.
- [x] Staging Deployment has two available replicas on the two Kubernetes nodes.
- [x] `http://app.lab` returns `HTTP 200 OK` and serves the expected NGINX build metadata.
- [x] Source pipeline commits the new image tag to `app-gitops` using the `update-gitops` job.
- [x] End-to-end automatic image update and Argo CD rollout are demonstrated.
- [x] `selfHeal` restores the Git-desired replica count after a manual scale change.
- [x] `prune` removes a temporary ConfigMap after its manifest is deleted from Git.
- [x] Invalid-image recovery is demonstrated: a missing image tag caused `ImagePullBackOff`, then restoring a valid SHA allowed the rollout to complete.
- [x] The final Argo CD Application is `Synced` and `Healthy`; `http://app.lab` returns the expected application page.

The terminal transcript for the `selfHeal` check was cleared during the lab session; its successful result was explicitly confirmed by the operator. The `prune` and invalid-image recovery results are represented in the retained command output and are summarized below.

## 15. Assignment-specific delivery and GitHub presentation

A GitLab.com account could not be created for this exercise. The actual CI/CD work was performed on the self-managed GitLab CE Omnibus instance described in this guide. Following a discussion with the evaluator, it was agreed that the source contents of both GitLab projects could be placed in GitHub for presentation and review.

The live projects remain separate in the self-managed GitLab Group `devops-gitops-challenge`. Their source snapshots are included in this GitHub repository at:

- `gitlab/source-app/`
- `gitlab/app-gitops/`

The nested Git metadata is omitted from the presentation copies; the original Git histories remain in the private GitLab instance. The GitLab UI and Registry are on the private Host-only network. This GitHub presentation copy provides the source files for review but does not provide external access to the running GitLab instance or its Registry.

## 16. Verified implementation record — 2026-11-30

This section records completed work based on successful command output, Pipeline logs, GitLab UI status, Argo CD UI/status, and the HTTP response from the staging application. No token or password values are recorded.

### 16.1 GitLab Omnibus and Registry

The GitLab VM is `192.168.56.40` (`gitlab.lab`). The running image is `gitlab/gitlab-ce:19.6.2-ce.0`. The Compose deployment at `/opt/gitlab/compose.yml` persists configuration, logs, and application data on the VM:

| Host path | Container path | Purpose |
|---|---|---|
| `/srv/gitlab/config` | `/etc/gitlab` | Omnibus configuration |
| `/srv/gitlab/logs` | `/var/log/gitlab` | GitLab logs |
| `/srv/gitlab/data` | `/var/opt/gitlab` | Repositories, database, and application data |

Endpoints:

- Web UI: `http://gitlab.lab`
- SSH clone: `ssh://git@gitlab.lab:2222/<group>/<project>.git`
- Registry: `http://registry.gitlab.lab:5050`

The Registry is enabled. An unauthenticated request to `/v2/` returns `401 Unauthorized` with the expected Bearer challenge.

### 16.2 GitLab Runner

The Runner VM is `192.168.56.43` (`gitlab-runner.lab`). It runs `gitlab/gitlab-runner:alpine-v19.6.1`. Docker Engine on the Runner VM is `29.10.1`. The Runner is a Group Runner in `devops-gitops-challenge`, uses the Docker executor, and is Online.

Persistent configuration is mounted from `/srv/gitlab-runner/config` to `/etc/gitlab-runner`. The Runner container also mounts `/var/run/docker.sock`. The generated `config.toml` remains on the VM and contains an authentication token; it must not be copied into this repository. The executor uses `docker:29-cli`, `privileged = false`, and `pull_policy = if-not-present`.

### 16.3 Runner smoke-test Pipeline

The first test Pipeline succeeded with a Docker CLI job that executed `docker version`, `docker info`, and `docker run --rm hello-world`. The Job log ended with `Job succeeded` and `Hello from Docker!`. This confirmed GitLab scheduling, Runner execution, and the Docker socket path to the Runner VM's daemon.

### 16.4 GitLab project repositories

The following separate projects exist in the GitLab Group `devops-gitops-challenge`:

- `source-app` — application source, Dockerfile, HTML template, and `.gitlab-ci.yml`.
- `app-gitops` — Kubernetes manifests and Argo CD Application manifest.

Both were cloned over SSH from the workstation using port `2222`. Their source snapshots are included under `gitlab/source-app/` and `gitlab/app-gitops/` in the GitHub presentation repository.

### 16.5 NGINX application Build and Registry Push

The application uses official NGINX image `nginx:1.30.8`. GitLab CI displays `APP_VERSION`, `COMMIT_SHA`, `PIPELINE_ID`, and `BUILD_TIME` in the HTML page. The current Source pipeline contains three jobs:

1. `validate` checks required files and the build-metadata placeholders.
2. `build-and-push` authenticates with GitLab's predefined Registry variables, builds the image, validates the NGINX configuration and rendered commit SHA, pushes the full `CI_COMMIT_SHA` tag, and logs out.
3. `update-gitops` clones `app-gitops`, replaces the image tag in `apps/staging/deployment.yaml`, and pushes a GitOps commit. It uses `GITOPS_REPO_USERNAME` and `GITOPS_REPO_TOKEN` CI/CD variables; it does not run Kubernetes deployment commands.

The first successful image build used source commit:

```text
4ce344f1caedd414997e9432cd5a5be66e4677ca
```

The end-to-end verification was then performed by Pipeline `3` for source commit:

```text
5857e68489d6931810ce03170db3480d67b0eda1
```

The corresponding image reference was:

```text
registry.gitlab.lab:5050/devops-gitops-challenge/source-app:5857e68489d6931810ce03170db3480d67b0eda1
```

Pipeline `3` completed `validate`, `build-and-push`, and `update-gitops` successfully. The `update-gitops` job created commit `66a84d0` (`chore(gitops): update image to 5857e684`) in `app-gitops/main`. The build uses `--pull=false` because the NGINX base image was already present on the Runner VM.

### 16.6 Kubernetes private Registry access

Both Kubernetes nodes resolve `registry.gitlab.lab` to `192.168.56.40` and receive `401 Unauthorized` from the unauthenticated Registry endpoint. Both nodes have the following per-registry config at `/etc/containerd/certs.d/registry.gitlab.lab:5050/hosts.toml`:

```toml
server = "http://registry.gitlab.lab:5050"

[host."http://registry.gitlab.lab:5050"]
  capabilities = ["pull", "resolve"]
```

The CRI registry `config_path` is `/etc/containerd/certs.d` on both nodes. A Group Deploy Token with `read_registry` scope was used to create Kubernetes Secret `gitlab-registry-pull` in namespace `staging`. The token itself is not stored in Git.

Temporary Pods pinned to `k8s-master` and `k8s-worker` both reached `1/1 Running` and showed the full Commit SHA inside the rendered HTML. They were removed after the test.

### 16.7 CoreDNS and Argo CD Git repository access

CoreDNS has this `hosts` plugin entry:

```text
hosts {
   192.168.56.40 gitlab.lab registry.gitlab.lab
   fallthrough
}
```

A test Pod in the `argocd` namespace resolved both GitLab names to `192.168.56.40`, while `kubernetes.default.svc.cluster.local` continued to resolve to `10.96.0.1`.

A Project Deploy Token with `read_repository` scope was stored in Kubernetes Secret `app-gitops-repo` in namespace `argocd`, with the Argo CD repository Secret label. The Argo CD UI showed the `app-gitops` repository connection as `Successful`. Credentials are deliberately omitted from this guide.

### 16.8 Argo CD staging Application and Ingress

The Argo CD Application is named `nginx-staging`, points to `app-gitops` branch `main` and path `apps/staging`, and uses the in-cluster Kubernetes API as destination. The live Application has automated sync, `selfHeal: true`, and `prune: true`. Its observed status is `Synced` and health is `Healthy`.

The staging namespace contains:

- Deployment `nginx-demo`, `2/2` available replicas; one observed Pod on each node.
- Service `nginx-demo`, type `ClusterIP`, port `80`.
- Ingress `nginx-demo`, class `traefik`, host `app.lab`, address `192.168.56.60`.
- PDB `nginx-demo-pdb`, `minAvailable: 1`.
- ConfigMap `nginx-demo-config` and demonstration Secret `nginx-demo-secret`.

The workstation maps `app.lab` to `192.168.56.60`. `curl -i http://app.lab` returned `HTTP/1.1 200 OK` and `Server: nginx/1.30.8`. The final successful end-to-end run displayed:

```text
Application Version: 1.0.3
Commit SHA: 5857e68489d6931810ce03170db3480d67b0eda1
Pipeline ID: 3
Build Time (UTC): 2026-11-30T08:28:14Z
```

The HTTP response was `200 OK` from `nginx/1.30.8`. The Deployment rollout completed successfully, with two ready replicas observed across the Master and Worker nodes. The Argo CD Application remained `Synced` and `Healthy`.

### 16.9 Automated CI-to-GitOps hand-off

The `update-gitops` job in Pipeline `3` cloned the private `app-gitops` repository, updated the image reference in `apps/staging/deployment.yaml` to the full source SHA, and pushed this commit to `main`:

```text
66a84d0 chore(gitops): update image to 5857e684
```

Argo CD detected the new Git commit, synchronized the desired state, and Kubernetes completed the rolling update. This verifies the intended boundary: GitLab CI builds/pushes the image and updates Git; Argo CD applies the desired state to Kubernetes.

### 16.10 Acceptance scenarios

#### Self-heal

The Deployment was manually scaled from the Git-desired replica count of `2` to `3`. Argo CD `selfHeal` restored the Deployment to `2` replicas. The operator confirmed the test succeeded; the terminal transcript for this particular check was cleared and was not retained in the evidence pasted into the session.

#### Prune

A temporary ConfigMap named `prune-test` was added to `apps/staging` and pushed to `app-gitops`. It appeared in namespace `staging`. The manifest was then removed from Git and pushed. Argo CD pruned the ConfigMap; a subsequent `kubectl get configmap prune-test -n staging` returned `NotFound`, while `nginx-staging` remained `Synced` and `Healthy`.

#### Invalid-image failure and recovery

The Deployment image tag was temporarily changed to a non-existent SHA. The new Pod entered `ErrImagePull` and then `ImagePullBackOff`, while the old ready replicas remained available during the failed rollout. The Deployment manifest was restored to the valid image SHA `5857e68489d6931810ce03170db3480d67b0eda1` and pushed to Git. Argo CD synchronized the correction; `kubectl rollout status deployment/nginx-demo -n staging --timeout=300s` completed successfully. The final Application state was `Synced` / `Healthy`, both replicas were `Running`, and `http://app.lab` continued to show version `1.0.3` and the valid commit SHA.
