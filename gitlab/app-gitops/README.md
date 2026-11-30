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

## Argo CD

`argocd/application.yaml` defines Application `nginx-staging`, which watches branch `main` and path `apps/staging`. Automated sync, `selfHeal`, and `prune` are enabled in the live Application. The repository read credential is stored in the cluster as Secret `app-gitops-repo` in namespace `argocd`, not committed to this repository.

## Delivery flow

The intended complete flow is: source push → GitLab validate/build → image push with immutable commit-SHA tag → CI commit updating this repository's image tag → Argo CD reconciliation → Kubernetes RollingUpdate.

The current source pipeline already validates, builds, and pushes the image. The automated image-tag update commit from CI into this repository is still pending. CI must not run `kubectl`, `helm upgrade`, or `argocd app sync` to deploy the application.

## Local application endpoint

The staging application is exposed at `http://app.lab` through Traefik and the MetalLB address `192.168.56.60`. The endpoint returned `HTTP 200 OK` in the lab verification.
