# agent-memory-operator Helm chart

![Version: 1.2.0](https://img.shields.io/badge/Version-1.2.0-informational?style=for-the-badge) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=for-the-badge) ![AppVersion: 1.2.0](https://img.shields.io/badge/AppVersion-1.2.0-informational?style=for-the-badge)

Kubernetes operator for the `AgentMemory` custom resource (`agentmemories.operator.surrealdb.com`), which deploys Agent Memory's four roles: the user API, the management API, the worker and the scheduler.

Installable independently of the SurrealDB operator, which lives in its own repository and ships its own chart. It does not require the `SurrealDS` CRD, and needs no permission on `surrealds` unless you use `spec.surrealdbRef`: see [SurrealDB connection](#surrealdb-connection) below.

Each Agent Memory release publishes this chart at the release's version, and its default operator image is `ghcr.io/surrealdb/agent-memory-operator` at the same version.

## Install

```bash
helm repo add surrealdb https://helm.surrealdb.com
helm repo update
helm install agent-memory-operator surrealdb/agent-memory-operator \
  -n agent-memory-system --create-namespace
```

The chart is also published as an OCI artifact, `oci://ghcr.io/surrealdb/charts/agent-memory-operator`. Through a registry mirror, set `image.repository` to the mirror's path to `agent-memory-operator`.

CRDs are applied from `crds/` on first `helm install` only. On an upgrade that changes them, apply the new chart's `crds/` with `kubectl` before `helm upgrade`.

A release installed from this chart under its earlier name, `spectron-operator`, must keep that name on upgrade: the chart name sets resource names and the Deployment's `app.kubernetes.io/name` selector label, and a Deployment's selector cannot change in place. Set `nameOverride` to the earlier name and every resource keeps its identity:

```bash
helm upgrade <release> surrealdb/agent-memory-operator \
  -n <namespace> --reuse-values --set nameOverride=spectron-operator
```

The operator runs as one replica replaced with the `Recreate` strategy. It runs no leader election, so two replicas, even briefly during a rolling update, would reconcile the same `AgentMemory` at once; the replica count is therefore not a value. The operator pod meets the `restricted` Pod Security Standard.

## SurrealDB connection

An `AgentMemory` sets exactly one of two mutually exclusive fields:

| Field | Needs the DB CRD? | Readiness gating |
|---|---|---|
| `spec.surrealdb` | No | None. The operator does not probe the endpoint: `SurrealDBReady` reports `ExternalEndpoint`, and reachability surfaces through the roles' own Deployment readiness. |
| `spec.surrealdbRef` | Yes (`SurrealDS`) | The referenced `SurrealDS` CR's `Ready` condition gates this AgentMemory. |

`surrealdbRefSupport.enabled` (default `true`) controls whether the chart grants read and label access to `surrealds`. Set it to `false` when every `AgentMemory` uses `spec.surrealdb`: the operator then holds no permission on `surrealds` at all. The operator degrades cleanly either way: with the CRD absent it skips the CR watch entirely and reports `NotFound` on any AgentMemory that names a `surrealdbRef`.

An `AgentMemory` that connects to a SurrealDB endpoint the operator does not manage:

```yaml
apiVersion: operator.surrealdb.com/v1alpha1
kind: AgentMemory
metadata:
  name: agent-memory
spec:
  image: ghcr.io/surrealdb/agent-memory:<version>
  envFrom:
    - secretRef:
        name: surrealdb-license
  surrealdb:
    endpoint: ws://surrealdb.data.svc.cluster.local:8000
    credentials:
      secretRef:
        name: surrealdb-root
  api:
    replicas: 2
    embeddings:
      apiKey: { name: embeddings-key, key: api-key }
  managementApi:
    replicas: 1
    apiKey: { name: management-key, key: api-key }
  worker:
    replicas: 2
    embeddings:
      apiKey: { name: embeddings-key, key: api-key }
```

To use a `SurrealDS` group instead, replace `surrealdb` with `surrealdbRef: { name: <surrealds-name> }`.

## Licensing

The `ghcr.io/surrealdb/agent-memory` server image requires a SurrealDB Enterprise licence that carries the `AGENTMEMORY` entitlement. One licence covers both SurrealDB Enterprise and Agent Memory; node and core limits are enforced by the SurrealDB nodes, not by Agent Memory's roles.

Configure one of the following across every role (for example with `spec.envFrom` referencing a Secret, as in `surrealdb-license` above):

| Variable | Meaning |
|---|---|
| `SPECTRON_LICENSE_KEY` | Licence key validated online against `https://api.keygen.sh` |
| `SPECTRON_LICENSE_KEY_FILE` | Absolute path to a mounted file containing the licence key |
| `SPECTRON_LICENSE_FILE` | Absolute path to a signed offline `.lic` file carrying the `AGENTMEMORY` and `OFFLINE` entitlements (mounted with `extraVolumes` and `extraVolumeMounts`) |
| `SPECTRON_LICENSE_STATE_PATH` | Optional absolute path on a persistent writable volume where online validation caches the last signed answer across restarts (not compatible with `SPECTRON_LICENSE_FILE`) |

When `SSL_CERT_FILE` is set on the pods, it replaces the container's root store for outbound HTTPS, so include public root CAs when validating online against `api.keygen.sh`. Each HTTP service answers `GET /api/v1/ready` with `200` while licensed and `503` while a revoked licence drains; `/api/v1/health` remains liveness.

## Running in a locked-down cluster

These `AgentMemory` fields apply to every role's pods. All are optional, and leaving one unset keeps the behaviour described.

| Field | Unset means | Typical use |
|---|---|---|
| `extraPodLabels` | No extra labels | `azure.workload.identity/use: "true"` for Azure Workload Identity |
| `extraPodAnnotations` | No extra annotations | Policy or mesh annotations |
| `podSecurityContext` | None | The `restricted` profile below, a fixed UID or `fsGroup` |
| `securityContext` | None | The `restricted` profile below |
| `imagePullSecrets` | None | A private registry or pull-through cache |
| `imagePullPolicy` | The Kubernetes default for the tag | `IfNotPresent` behind a cache |
| `extraVolumes` / `extraVolumeMounts` | None | A CA bundle from a ConfigMap or Secret |
| `envFrom` | None | A Secret an External Secrets Operator keeps in sync |

The operator renders a security context exactly as you set it and none when it is unset, so an existing `AgentMemory` keeps its pods when the operator is upgraded. Extra pod labels never reach a Deployment's selector, so changing them only rolls the pods; the operator's own `app.kubernetes.io/*` labels cannot be overridden.

Each of `api`, `managementApi` and `worker` takes an optional `podDisruptionBudget` (`minAvailable` or `maxUnavailable`, one pod by default). The operator creates the budget under the role's Deployment name, restores it if it is deleted or edited, and removes it when the field is unset. Do not combine it with a budget managed elsewhere for the same pods: the eviction API refuses to evict a pod that more than one budget selects.

### Restricted Pod Security

A namespace that enforces the `restricted` Pod Security Standard admits the roles' pods only with this profile set. The Agent Memory server image runs as a non-root numeric user, so `runAsNonRoot` needs no `runAsUser`. With `readOnlyRootFilesystem: true` the operator also mounts an `emptyDir` at `/tmp` in every role, since document parsing writes temporary files there.

```yaml
spec:
  podSecurityContext:
    runAsNonRoot: true
    seccompProfile:
      type: RuntimeDefault
  securityContext:
    allowPrivilegeEscalation: false
    capabilities:
      drop: ["ALL"]
    readOnlyRootFilesystem: true
```

### Secret rotation

A container reads a Secret into its environment when it starts. With `secretRolloutSupport.enabled` (the default), the operator stamps each role's pod template with a fingerprint of the Secrets that role references, taken from their `resourceVersion`, and watches Secret metadata, so a write to one of them rolls exactly the roles that read it. The operator never requests a Secret value. Without the permission, which the operator checks once at startup, a rotated Secret takes effect at the next pod restart.

### Embeddings through an OpenAI-compatible gateway

Set `provider: openai_compatible` and `model` on both `api.embeddings` and `worker.embeddings` (they must agree, and `model` may not be `gemini-embedding-2`, since embedded rows are told apart by model id alone), and configure `providers.openaiCompatible` with the gateway's base URL, key and any private networks it resolves into. `embeddings.apiKey` is required for every provider. Under `openai_compatible` it replaces the gateway key for embeddings only, so point it at the gateway's key Secret to embed with the same key. Unset, `provider` means `gemini`.

```yaml
spec:
  providers:
    openaiCompatible:
      baseUrl: https://gateway.example.com/v1
      apiKey: { name: gateway-key, key: api-key }
      allowedPrivateNetworks: ["10.40.0.0/16"]
  api:
    embeddings:
      provider: openai_compatible
      model: text-embedding-3-large
      apiKey: { name: gateway-key, key: api-key }
  worker:
    embeddings:
      provider: openai_compatible
      model: text-embedding-3-large
      apiKey: { name: gateway-key, key: api-key }
```

### Gateway API

The operator watches HTTPRoutes only when the Gateway API's HTTPRoute CRD is installed. An `AgentMemory` that sets `spec.gateway` without it reports `GatewayAPINotInstalled` on its route conditions. If the Gateway API is installed after the operator starts, the routes are created and then resynced every minute until the operator restarts and watches them. `spec.gateway.requestTimeout` sets the routes' request timeout as a Gateway API duration, `15m` when unset.

## Values

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| affinity | object | `{}` | Affinity for the operator pod |
| fullnameOverride | string | `""` | Override the full release name |
| image | object | `{"pullPolicy":"IfNotPresent","repository":"ghcr.io/surrealdb/agent-memory-operator","tag":""}` | Operator image |
| image.pullPolicy | string | `"IfNotPresent"` | Image pull policy |
| image.repository | string | `"ghcr.io/surrealdb/agent-memory-operator"` | Operator image repository |
| image.tag | string | `""` | Overrides the image tag whose default is the chart appVersion |
| imagePullSecrets | list | `[]` | Optional image pull secrets for private registries (empty by default) |
| nameOverride | string | `""` | Override the chart name |
| nodeSelector | object | `{}` | Node selector for the operator pod |
| podAnnotations | object | `{}` | Extra pod annotations |
| podLabels | object | `{}` | Extra pod labels |
| podSecurityContext | object | `{"runAsNonRoot":true,"seccompProfile":{"type":"RuntimeDefault"}}` | Pod security context for the operator. Meets the `restricted` Pod Security Standard. |
| podSecurityContext.runAsNonRoot | bool | `true` | Require the operator to run as a non-root user |
| podSecurityContext.seccompProfile | object | `{"type":"RuntimeDefault"}` | Seccomp profile for the operator pod |
| podSecurityContext.seccompProfile.type | string | `"RuntimeDefault"` | Seccomp profile type |
| resources | object | `{"limits":{"cpu":"500m","memory":"128Mi"},"requests":{"cpu":"10m","memory":"64Mi"}}` | Manager container resources |
| resources.limits | object | `{"cpu":"500m","memory":"128Mi"}` | Resource limits |
| resources.limits.cpu | string | `"500m"` | CPU limit |
| resources.limits.memory | string | `"128Mi"` | Memory limit |
| resources.requests | object | `{"cpu":"10m","memory":"64Mi"}` | Resource requests |
| resources.requests.cpu | string | `"10m"` | CPU request |
| resources.requests.memory | string | `"64Mi"` | Memory request |
| rustLog | string | `"info"` | RUST_LOG value for the manager container, for example `info,agent_memory_operator=debug` |
| secretRolloutSupport | object | `{"enabled":true}` | Rolling pods when a referenced Secret changes |
| secretRolloutSupport.enabled | bool | `true` | Grant get/list/watch on Secrets, so the operator rolls an AgentMemory's pods when a Secret they reference is written (for example by an External Secrets Operator rotation). The operator only requests Secret metadata, never a value, but RBAC cannot grant metadata alone. Set to false to hold no Secret permission: a rotated Secret then takes effect at the next pod restart. |
| securityContext | object | `{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true}` | Container security context for the operator, which writes no files |
| securityContext.allowPrivilegeEscalation | bool | `false` | Allow privilege escalation |
| securityContext.capabilities | object | `{"drop":["ALL"]}` | Linux capabilities |
| securityContext.capabilities.drop | list | `["ALL"]` | Capabilities to drop |
| securityContext.readOnlyRootFilesystem | bool | `true` | Mount the root filesystem read-only |
| serviceAccount | object | `{"annotations":{},"automount":true,"create":true,"name":""}` | ServiceAccount for the operator |
| serviceAccount.annotations | object | `{}` | Annotations for the ServiceAccount |
| serviceAccount.automount | bool | `true` | Automount API credentials |
| serviceAccount.create | bool | `true` | Create a ServiceAccount for the operator |
| serviceAccount.name | string | `""` | Name of an existing ServiceAccount to use (when create=false) |
| surrealdbRefSupport | object | `{"enabled":true}` | Access to SurrealDS resources (`operator.surrealdb.com`) |
| surrealdbRefSupport.enabled | bool | `true` | Grant read and label access to SurrealDS resources. Required only for AgentMemory resources that use `spec.surrealdbRef`. Set to false when every AgentMemory uses `spec.surrealdb` with an explicit endpoint: the operator then needs no permission on `surrealds`, and reports NotFound on an AgentMemory that uses a surrealdbRef anyway. |
| tolerations | list | `[]` | Tolerations for the operator pod |
| watchAllNamespaces | bool | `true` | When true, set WATCH_ALL_NAMESPACES=true on the manager |

## Observability

Serves `/metrics` (OpenMetrics), `/health`, `/` (diagnostics) and `PUT /log-level` on port 8080, matching the SurrealDB operator. Metric names are prefixed `agent_memory_operator_agentmemory_reconcile_*`, distinct from the SurrealDB operator's own.
