# surrealdb-operator Helm Chart

![Version: 0.16.0](https://img.shields.io/badge/Version-0.16.0-informational?style=for-the-badge) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=for-the-badge) ![AppVersion: 0.2.0](https://img.shields.io/badge/AppVersion-0.2.0-informational?style=for-the-badge)

Kubernetes operator for SurrealDB.

This chart installs the `SurrealDS` CRD and the controller that reconciles
it. The Agent Memory CRDs are not part of it; the Agent Memory operator ships its own
chart, installable independently.

## Install

```bash
helm repo add surrealdb https://helm.surrealdb.com
helm repo update
helm install surrealdb-operator surrealdb/surrealdb-operator -n surrealdb-operator-system --create-namespace
```

CRDs under `crds/` are applied on first `helm install` only. Do not use OCI install paths.
`crds/surrealds.yaml` holds the `SurrealDS` CRD, so it can also be applied on its
own with `kubectl apply --server-side -f surrealdb-operator/crds/surrealds.yaml`.

## Run SurrealDB Enterprise

[`examples/surrealds.yaml`](examples/surrealds.yaml) is a `SurrealDS` group that runs the
licensed [`surrealdb/surrealdb-enterprise`](https://hub.docker.com/r/surrealdb/surrealdb-enterprise)
image from Docker Hub, with the Secrets and TLS certificates it needs listed at the top.

- You must set `spec.image`. Use a SurrealDB Enterprise image from the 3.3 line or later, as
  3.2 doesn't support SurrealDS. The community image (`surrealdb/surrealdb`) doesn't work: it
  can't open SurrealDS storage, so the nodes won't start. This operator only manages
  `SurrealDS` groups.
- The image refuses to start without a valid licence, delivered one of two ways. A licence
  key goes through `SURREAL_LICENSE_KEY` from a Secret in `spec.env`, as the example does,
  and the node validates it against the licence service. A signed licence file (4.0.1 and
  later, for a licence with the offline entitlement) goes in a Secret named by
  `spec.licenseFile`: every node mounts it read-only and reads it through
  `SURREAL_LICENSE_FILE`, with no network access. `spec.env` may not set a licence variable
  beside `spec.licenseFile`, and never sets `SURREAL_LICENSE_FILE` or
  `SURREAL_LICENSE_KEY_FILE`: a group mounts a licence file only through `spec.licenseFile`.

  ```yaml
  spec:
    licenseFile:
      secretRef:
        name: surrealdb-licence
      # key: license.lic   # optional, license.lic by default
  ```

## Upgrade

Helm does **not** upgrade or delete CRDs on `helm upgrade` / `helm uninstall`. When a chart version includes CRD changes, apply them first. `helm install` wrote the CRD under its own field manager, so the apply takes ownership with `--force-conflicts`:

```bash
helm pull surrealdb/surrealdb-operator --untar
kubectl apply --server-side --force-conflicts -f surrealdb-operator/crds/
helm upgrade surrealdb-operator surrealdb/surrealdb-operator -n surrealdb-operator-system
```

`helm install` created the CRDs, so Helm owns their fields. `--force-conflicts` lets the server-side apply take them over; without it the apply stops with a conflict on `.spec.versions`.

Uninstalling the chart does not remove CRDs or existing custom resources.

### Upgrading from 0.2.x

This chart serves `SurrealDS` and nothing else. `SurrealDB`, `SurrealOS`,
`Backup` and `Branch` are gone, and so are the controllers that clear their
finalizers.

Helm leaves their CRDs and objects in place across the upgrade, so delete them
**while the 0.2.x operator is still running** — afterwards nothing can clear a
finalizer and a delete hangs indefinitely:

```bash
kubectl delete surrealdbs,surrealos,backups,branches --all --all-namespaces
kubectl delete crd surrealdbs.operator.surrealdb.com surrealos.operator.surrealdb.com \
  backups.operator.surrealdb.com branches.operator.surrealdb.com
```

An object that is already stuck — deleted after the upgrade, or left behind —
is released by dropping its finalizer, which leaks whatever it owned:

```bash
kubectl patch surrealdbs/<name> -n <namespace> --type=merge \
  -p '{"metadata":{"finalizers":[]}}'
kubectl delete statefulset,deployment,service,configmap,pvc \
  -n <namespace> -l app.kubernetes.io/instance=<name>
```

## Pod security

The operator pod meets the Pod Security Standard `restricted` profile as
installed: it runs as a non-root user with the `RuntimeDefault` seccomp profile,
no privilege escalation, every capability dropped and a read-only root
filesystem. The chart sets no UID or GID. The pod runs as the image's numeric
non-root user (UID and GID 65532), or as the UID a platform assigns, such as
OpenShift's `restricted-v2` SCC, which admits only UIDs from the namespace's
range. Enforce the profile on the namespace you install into:

```bash
kubectl label namespace surrealdb-operator-system \
  pod-security.kubernetes.io/enforce=restricted
```

`podSecurityContext` and `securityContext` stay overridable. Helm merges what you
set with the defaults key by key, so setting one key keeps the others.

## Sandbox API group

The operator watches one CRD API group, set by `crdGroup` / `CRD_GROUP`
(default `operator.surrealdb.com`). Labels, annotations and finalizers stay on the
production strings. A sandbox that installs the same CRDs under a rewritten
group must set `crdGroup` to that group and grant RBAC for it; this chart's
ClusterRole is not rewritten.

## Chart versioning

- `version` (Chart.yaml): SemVer of the chart. Bump whenever published chart content changes (templates, CRDs, values defaults, install/upgrade contract).
- `appVersion`: operator image tag the chart defaults to when `image.tag` is empty.

## Maintainers

| Name | Email | Url |
| ---- | ------ | --- |
| surrealdb |  | <https://github.com/surrealdb> |

## Values

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| affinity | object | `{}` | Affinity for the operator pod |
| crdGroup | string | `""` | API group the operator watches. Empty keeps the production group `operator.surrealdb.com`. Sandbox installs that install CRDs under a rewritten group must set this to that group. The chart ClusterRole stays on the production group; grant a Role or ClusterRole whose `apiGroups` match `crdGroup` in the sandbox. |
| fullnameOverride | string | `""` | Override the full release name |
| image | object | `{"pullPolicy":"IfNotPresent","repository":"ghcr.io/surrealdb/surrealdb-operator","tag":"0.2.0"}` | Operator image |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.repository | string | `"ghcr.io/surrealdb/surrealdb-operator"` | Operator image repository |
| image.tag | string | `"0.2.0"` | Overrides the image tag whose default is the chart appVersion |
| imagePullSecrets | list | `[]` | Optional image pull secrets for private registries (empty by default) |
| nameOverride | string | `""` | Override the chart name |
| nodeSelector | object | `{}` | Node selector for the operator pod |
| podAnnotations | object | `{}` | Extra pod annotations |
| podLabels | object | `{}` | Extra pod labels |
| podSecurityContext | object | `{"runAsNonRoot":true,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod security context for the operator pod. Meets the `restricted` Pod Security Standard without pinning UID/GID (runs as image UID 65532 or a platform-assigned UID). |
| podSecurityContext.runAsNonRoot | bool | `true` | Require the operator to run as a non-root user |
| podSecurityContext.seccompProfile | object | `{"type":"RuntimeDefault"}` | Seccomp profile for the operator pod |
| podSecurityContext.seccompProfile.type | string | `"RuntimeDefault"` | Seccomp profile type |
| replicaCount | int | `1` | Number of operator replicas |
| resources | object | `{"limits":{"cpu":"500m","memory":"128Mi"},"requests":{"cpu":"10m","memory":"64Mi"}}` | Resource requests and limits for the manager container |
| resources.limits | object | `{"cpu":"500m","memory":"128Mi"}` | Resource limits for the manager container |
| resources.limits.cpu | string | `"500m"` | CPU limit |
| resources.limits.memory | string | `"128Mi"` | Memory limit |
| resources.requests | object | `{"cpu":"10m","memory":"64Mi"}` | Resource requests for the manager container |
| resources.requests.cpu | string | `"10m"` | CPU request |
| resources.requests.memory | string | `"64Mi"` | Memory request |
| rustLog | string | `"info"` | RUST_LOG value for the manager container Example: info,surrealdb_operator=debug |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true}` | Container security context for the manager container, which meets `restricted` and writes no files |
| securityContext.allowPrivilegeEscalation | bool | `false` | Allow privilege escalation in the manager container |
| securityContext.capabilities | object | `{"drop":["ALL"]}` | Linux capabilities for the manager container |
| securityContext.capabilities.drop | list | `["ALL"]` | Capabilities to drop |
| securityContext.readOnlyRootFilesystem | bool | `true` | Mount the root filesystem read-only |
| serviceAccount | object | `{"annotations":{},"automount":true,"create":true,"name":""}` | ServiceAccount for the operator |
| serviceAccount.annotations | object | `{}` | Annotations for the ServiceAccount |
| serviceAccount.automount | bool | `true` | Automount API credentials |
| serviceAccount.create | bool | `true` | Create a ServiceAccount for the operator |
| serviceAccount.name | string | `""` | Name of an existing ServiceAccount to use (when create=false) |
| tolerations | list | `[]` | Tolerations for the operator pod |
| watchAllNamespaces | bool | `true` | When true, set WATCH_ALL_NAMESPACES=true on the manager |
