# Homelab Kubernetes Migration Plan

Welcome to the over-engineered, ultimate educational journey: migrating your Docker Compose homelab to a local **k3s cluster** managed with **Kustomize** and **k3s declarative Helm controllers**.

This plan outlines the steps, repository structure, and resource configuration templates to convert your environment cleanly and securely.

---

## 1. Directory Structure Blueprint

We will transition the repository to the following layout:

```text
.
├── bootstrap/                    # Cluster bootstrapping scripts and configs
│   ├── install-k3s.sh            # k3s installation script
│   └── terraform/                # Infrastructure-as-code bootstrap
│       ├── provider.tf
│       └── main.tf
│
├── kubernetes/
│   ├── clusters/                 # High-level environment entries
│   │   └── local-k3s/
│   │       ├── kustomization.yaml# Root kustomization
│   │       └── patches/          # Global patches (e.g., local domains)
│   │
│   ├── infrastructure/           # Core platform services (declarative Helm)
│   │   ├── traefik/              # Ingress Controller
│   │   ├── cert-manager/         # TLS automation (Cloudflare DNS-01/HTTP-01)
│   │   └── storage/              # Local StorageClass provisioning
│   │
│   └── apps/                     # Application payloads (Pure Kustomize)
│       ├── base/                 # Reusable service specifications
│       │   ├── glance/
│       │   ├── it-tools/
│       │   ├── stirling-pdf/
│       │   ├── jellyfin/
│       │   └── sure/             # PostgreSQL + Redis + Rails app stack
│       └── overlays/             # Environment customizations
│           └── local/            # Local developer configs
```

---

## 2. Key Migration Architecture Changes

### A. Networking & Ingress (Traefik labels ➜ K8s Ingress)
* **Docker Compose**: Uses labels on individual services (e.g., `traefik.http.routers.glance.rule=Host(...)`).
* **Kubernetes**: Standard `Ingress` resources. Traffic flows from the Traefik Ingress controller through a K8s `Service` to your application `Pods`.

### B. Storage & State (Host bind mounts ➜ PV/PVCs)
* **Docker Compose**: Uses direct host directory mappings (e.g., `./jellyfin/config:/config`).
* **Kubernetes**: 
  - For app data (e.g., SQLite DBs, app configs), use **PersistentVolumeClaims (PVCs)** bound to k3s's dynamic `local-path` storage provisioner.
  - For physical media libraries, use highly controlled **PersistentVolumes (PVs)** pointing to the mount path, mapped with `readOnly: true` configurations.

### C. Security Posture (CWE-269 / CWE-798)
* **Secrets**: Move environment files (`.env`) into Kubernetes `Secret` resources. Do **NOT** commit raw `Secret` manifests to git. Keep them encrypted using **Mozilla SOPS** or **Sealed Secrets**.
* **Privileges**: Set explicit `securityContext` objects in your YAML manifests to run containers as non-root (user `1000`) rather than root inside the cluster.

---

## 3. Phase-by-Phase Execution Guide

### Phase 1: Cluster Setup & Infrastructure
Ensure k3s is properly running.

1. **Storage Setup**: Configure the local storage class to automatically provision local directories for app storage.
2. **Ingress Control**: Deploy Traefik declaratively via k3s `HelmChart` resource.
3. **TLS Automation**: Deploy `cert-manager` and set up a `ClusterIssuer` utilizing Let's Encrypt.

#### Example: Traefik Declarative Ingress (`kubernetes/infrastructure/traefik/helmchart.yaml`)
```yaml
apiVersion: helm.cattle.io/v1
kind: HelmChart
metadata:
  name: traefik
  namespace: kube-system
spec:
  chart: traefik
  repo: https://traefik.github.io/charts
  targetNamespace: kube-system
  valuesContent: |
    ports:
      web:
        expose: true
        port: 80
      websecure:
        expose: true
        port: 443
    globalArguments:
      - "--api.insecure=true"
```

---

### Phase 2: Simple App Migrations (Kustomize Base)
Start with lightweight stateless apps like `it-tools` or `stirling-pdf`.

#### Example: `it-tools` Manifest Stack (`kubernetes/apps/base/it-tools/`)

1. **`deployment.yaml`**
```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: it-tools
spec:
  replicas: 1
  selector:
    matchLabels:
      app: it-tools
  template:
    metadata:
      labels:
        app: it-tools
    spec:
      securityContext:
        runAsNonRoot: true
        runAsUser: 1000
        fsGroup: 1000
      containers:
      - name: it-tools
        image: sharevb/it-tools:latest
        imagePullPolicy: Always
        ports:
        - containerPort: 80
          name: http
        securityContext:
          allowPrivilegeEscalation: false
          capabilities:
            drop: ["ALL"]
```

2. **`service.yaml`**
```yaml
apiVersion: v1
kind: Service
metadata:
  name: it-tools
spec:
  ports:
  - port: 80
    targetPort: http
  selector:
    app: it-tools
```

3. **`ingress.yaml`**
```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: it-tools
spec:
  rules:
  - host: tools.localhost
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: it-tools
            port:
              number: 80
```

4. **`kustomization.yaml`**
```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - deployment.yaml
  - service.yaml
  - ingress.yaml
```

---

### Phase 3: Stateful / Heavy Apps (Jellyfin)
For apps requiring media paths and configs:

1. Create a `PersistentVolume` and `PersistentVolumeClaim` for configuration data.
2. Create a manual `PersistentVolume` for media, pointing to `/media` folder (like `/mnt/e/YT_Vids/`).
3. Set Jellyfin's pod securityContext to run under `1000:1000` to prevent permissions corruption on your host drives.

---

### Phase 4: Complex Multi-tier Apps (`sure` Rails app)
The `sure` application has four moving parts: PostgreSQL, Redis, Rails Web, and Sidekiq Worker.

1. **Databases First**: Create StatefulSets or Deployments with PVCs for `sure-db` and `sure-redis`.
2. **Network Policies**: Isolate database access so only `sure-web` and `sure-worker` pods can access the DB.
3. **Secrets Management**: Generate a `Secret` resource containing:
   - `SURE_POSTGRES_PASSWORD`
   - `SURE_SECRET_KEY_BASE`
4. **App Tier**: Spin up `sure-web` (Deployment, exposing port 3000) and `sure-worker` (Deployment running `bundle exec sidekiq`).

---

## 4. Cheat Sheet: Useful Commands for Learning

* **Build Kustomize Locally**:
  ```bash
  kubectl kustomize kubernetes/apps/overlays/local
  ```
* **Apply Kustomize manifests directly to cluster**:
  ```bash
  kubectl apply -k kubernetes/clusters/local-k3s
  ```
* **Monitor Pods/Services across all namespaces**:
  ```bash
  kubectl get pods -A
  kubectl get service -A
  kubectl get ingress -A
  ```
* **Debug Logs**:
  ```bash
  kubectl logs -f deployment/it-tools
  ```
