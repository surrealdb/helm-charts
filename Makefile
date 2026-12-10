GO ?= go

# Pin tool versions here. Install into a gitignored local directory via `make tools`.
HELM_DOCS_VERSION ?= 1.14.2
TOOLS_DIR := $(CURDIR)/tools
TOOLS_BIN := $(TOOLS_DIR)/bin
HELM_DOCS := $(TOOLS_BIN)/helm-docs

UNAME_S := $(shell uname -s)
UNAME_M := $(shell uname -m)

ifeq ($(UNAME_S),Darwin)
	HELM_DOCS_OS := Darwin
else ifeq ($(UNAME_S),Linux)
	HELM_DOCS_OS := Linux
else
	$(error Unsupported OS for helm-docs install: $(UNAME_S))
endif

ifeq ($(UNAME_M),x86_64)
	HELM_DOCS_ARCH := x86_64
else ifeq ($(UNAME_M),amd64)
	HELM_DOCS_ARCH := x86_64
else ifeq ($(UNAME_M),arm64)
	HELM_DOCS_ARCH := arm64
else ifeq ($(UNAME_M),aarch64)
	HELM_DOCS_ARCH := arm64
else
	$(error Unsupported architecture for helm-docs install: $(UNAME_M))
endif

HELM_DOCS_ARCHIVE := helm-docs_$(HELM_DOCS_VERSION)_$(HELM_DOCS_OS)_$(HELM_DOCS_ARCH).tar.gz
HELM_DOCS_URL := https://github.com/norwoodj/helm-docs/releases/download/v$(HELM_DOCS_VERSION)/$(HELM_DOCS_ARCHIVE)

# Chart-local README.md.gotmpl (filename only = per chart under --chart-search-root).
HELM_DOCS_FLAGS := --chart-search-root=charts --template-files=README.md.gotmpl --badge-style=for-the-badge

.PHONY: tools
tools: $(HELM_DOCS)

# Reinstall when HELM_DOCS_VERSION changes.
$(HELM_DOCS): $(TOOLS_BIN)/.helm-docs-$(HELM_DOCS_VERSION)
	@true

$(TOOLS_BIN)/.helm-docs-$(HELM_DOCS_VERSION):
	mkdir -p $(TOOLS_BIN)
	rm -f $(TOOLS_BIN)/helm-docs $(TOOLS_BIN)/.helm-docs-*
	curl -sSL "$(HELM_DOCS_URL)" | tar -xz -C $(TOOLS_BIN) helm-docs
	chmod +x $(HELM_DOCS)
	$(HELM_DOCS) --version
	touch $@

.PHONY: docs
docs: $(HELM_DOCS)
	$(HELM_DOCS) $(HELM_DOCS_FLAGS)

# Strict undocumented-values check (-x) plus README drift check.
# helm-docs exits 0 even when -x skips a chart, so we detect the skip via log output.
.PHONY: helm-docs-check
helm-docs-check: $(HELM_DOCS)
	@echo "helm-docs strict check (-x -c charts)..."
	@tmp=$$(mktemp); \
	$(HELM_DOCS) $(HELM_DOCS_FLAGS) -x --dry-run >$$tmp 2>&1; \
	if grep -q "values without documentation" $$tmp; then \
		cat $$tmp >&2; rm -f $$tmp; \
		echo "helm-docs strict check (-x) failed: undocumented values" >&2; \
		exit 1; \
	fi; \
	if ! grep -q "Generating README Documentation" $$tmp; then \
		cat $$tmp >&2; rm -f $$tmp; \
		echo "helm-docs strict check (-x) failed: chart docs were not generated" >&2; \
		exit 1; \
	fi; \
	rm -f $$tmp
	@echo "helm-docs README drift check..."
	$(HELM_DOCS) $(HELM_DOCS_FLAGS)
	git diff --exit-code -- charts/**/README.md
	@echo "helm-docs check ok"

.PHONY: build
build: docs
	$(GO) build

.PHONY: clean
clean:
	$(GO) clean -modcache

# SurrealDB image tags for local e2e (keep in sync with e2e-test matrix in .github/workflows/ci.yaml).
E2E_SURREALDB_TAGS ?= v2.6.5 v3.2.0

# Full local parity with CI template + e2e jobs: unit/snapshot tests, then each
# SurrealDB tag as a separate `go test` invocation (avoids go test cache reusing
# results across SURREALDB_IMAGE_TAG values).
.PHONY: test
test: helm-docs-check test-unit test-e2e

.PHONY: test-unit
test-unit:
	$(GO) clean -testcache
	$(GO) test -v -cover ./tests/...

.PHONY: test-e2e
test-e2e:
	@command -v helm >/dev/null || { echo "helm is required for e2e" >&2; exit 1; }
	@command -v kubectl >/dev/null || { echo "kubectl is required for e2e" >&2; exit 1; }
	@kubectl cluster-info >/dev/null 2>&1 || { \
		echo "kubectl must reach a cluster (create one with kind, then retry)" >&2; \
		exit 1; \
	}
	@set -e; \
	for tag in $(E2E_SURREALDB_TAGS); do \
		echo "=== e2e SurrealDB $$tag ==="; \
		SURREALDB_IMAGE_TAG=$$tag $(GO) test -v -count=1 ./e2e/... -timeout 5m; \
	done

.PHONY: update-test-snapshots
update-test-snapshots: docs
	$(GO) clean -testcache
	UPDATE_SNAPSHOT="deployment.yaml/*" $(GO) test -v -cover ./tests/...

.PHONY: lint
lint:
	golangci-lint run

# Server-side validate helm-rendered manifests against a live cluster API
# (e.g. kind). Requires helm and kubectl with a working cluster context.
VALUES_DIR := tests/testdata/values

.PHONY: validate-manifests
validate-manifests:
	@command -v helm >/dev/null || { echo "helm is required" >&2; exit 1; }
	@command -v kubectl >/dev/null || { echo "kubectl is required" >&2; exit 1; }
	@kubectl cluster-info >/dev/null 2>&1 || { \
		echo "kubectl must reach a cluster (create one with kind, then retry)" >&2; \
		exit 1; \
	}
	@set -e; \
	kube_version=$$(kubectl version -o json | sed -n 's/.*"gitVersion": *"\(v[^"+-]*\).*/\1/p' | tail -n 1); \
	test -n "$$kube_version" || { echo "could not read the cluster's Kubernetes version" >&2; exit 1; }; \
	echo "Rendering for Kubernetes $$kube_version"; \
	for chart in charts/*/ ; do \
		chart_name=$$(basename "$$chart"); \
		for values in $(VALUES_DIR)/*.yaml ; do \
			values_name=$$(basename "$$values"); \
			echo "Validating $$chart_name with $$values_name..."; \
			tmp=$$(mktemp); \
			helm template "validate-$$chart_name" "$$chart" -f "$$values" --kube-version "$$kube_version" > "$$tmp"; \
			kubectl apply --dry-run=server --validate=true -f "$$tmp"; \
			rm -f "$$tmp"; \
		done; \
	done
	@echo "validate-manifests ok"
