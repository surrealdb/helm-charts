{{/*
Expand the name of the chart.
*/}}
{{- define "agent-memory-operator.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "agent-memory-operator.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "agent-memory-operator.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "agent-memory-operator.labels" -}}
helm.sh/chart: {{ include "agent-memory-operator.chart" . }}
{{ include "agent-memory-operator.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels.

`control-plane` is spectron-controller-manager, not controller-manager: the DB
operator chart uses the latter, and the two charts are routinely installed into
the same namespace. Sharing the value would make each chart's Deployment
selector match the other's pods.
*/}}
{{- define "agent-memory-operator.selectorLabels" -}}
app.kubernetes.io/name: {{ include "agent-memory-operator.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
control-plane: spectron-controller-manager
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "agent-memory-operator.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (printf "%s-controller-manager" (include "agent-memory-operator.fullname" .)) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Operator image reference (repository:tag). Tag defaults to Chart.AppVersion.
*/}}
{{- define "agent-memory-operator.image" -}}
{{- $tag := .Values.image.tag | default .Chart.AppVersion -}}
{{- printf "%s:%s" .Values.image.repository $tag -}}
{{- end }}
