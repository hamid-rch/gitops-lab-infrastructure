# Application GitOps Repository

This is the desired-state repository for the staging NGINX workload. In the live lab it exists as a separate project in the GitLab Group `devops-gitops-challenge`. This directory is its source snapshot included in the GitHub presentation repository.

## Repository layout

```text
.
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

## Current staging resources

- Deployment: `nginx-demo`, two replicas.
- Service: `nginx-demo`, `ClusterIP`, port `80`.
- Ingress: `app.lab`, Traefik IngressClass.
- ConfigMap: `nginx-demo-config`.
- Secret: `nginx-demo-secret` with a dummy demonstration value only.
- PodDisruptionBudget: `nginx-demo-pdb`, `minAvailable: 1`.

The Deployment references the private GitLab Registry image and the pre-created `gitlab-registry-pull` Secret in namespace `staging`. Registry credentials are not stored here.

> **Presentation snapshot caveat:** the `deployment.yaml` included in this GitHub presentation copy still points to the earlier image SHA `4ce344f1caedd414997e9432cd5a5be66e4677ca`. In the live self-managed GitLab repository, Pipeline `3` updated the image to `5857e68489d6931810ce03170db3480d67b0eda1` and pushed commit `66a84d0`. This nested folder is not an exact copy of the final live GitLab `main` revision. The manifest itself is intentionally left unchanged in this documentation-only review.

## Argo CD

`argocd/application.yaml` defines Application `nginx-staging`, which watches branch `main` and path `apps/staging`. Automated sync, `selfHeal`, and `prune` are enabled in the live Application. The repository read credential is stored in the cluster as Secret `app-gitops-repo` in namespace `argocd`, not committed to this repository.

## Delivery flow

The verified delivery flow is: source push → GitLab `validate` → `build-and-push` with an immutable full-commit-SHA image tag → `update-gitops` commit to this repository → Argo CD automated reconciliation → Kubernetes RollingUpdate.

Pipeline `3` updated this repository with commit `66a84d0` (`chore(gitops): update image to 5857e684`). The resulting image reference in `apps/staging/deployment.yaml` uses source commit `5857e68489d6931810ce03170db3480d67b0eda1`. CI only updates Git; it does not run `kubectl`, `helm upgrade`, or `argocd app sync` to deploy the application.

## Verified Argo CD state

Application `nginx-staging` watches branch `main` and path `apps/staging`. Its automated sync policy enables `selfHeal` and `prune`. The final observed state after image update and recovery testing was `Synced` / `Healthy`, with Deployment `nginx-demo` at two ready replicas.

## Acceptance scenarios

- **Self-heal:** the Deployment was manually scaled from two replicas to three; Argo CD restored the Git-desired count of two. The operator confirmed success; the terminal transcript was cleared during the session.
- **Prune:** temporary ConfigMap `prune-test` was added to Git and appeared in `staging`; after its manifest was deleted and pushed, the ConfigMap was removed by Argo CD. A subsequent lookup returned `NotFound`, and the Application remained `Synced` / `Healthy`.
- **Invalid-image recovery:** a deliberately invalid image SHA caused the new Pod to enter `ErrImagePull` / `ImagePullBackOff`. Restoring the valid SHA `5857e68489d6931810ce03170db3480d67b0eda1` in Git restored the rollout; the final Application was `Synced` / `Healthy`.

## Local application endpoint

The staging application is exposed at `http://app.lab` through Traefik and MetalLB address `192.168.56.60`. The endpoint returned `HTTP 200 OK` from NGINX `1.30.8`. The final page showed Application Version `1.0.3`, Pipeline ID `3`, and source commit `5857e68489d6931810ce03170db3480d67b0eda1`.
