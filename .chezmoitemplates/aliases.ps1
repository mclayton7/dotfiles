{{- range .aliases }}
{{- if hasKey . "pwsh" }}
function {{ .name }} { {{ .pwsh }} }
{{- else if hasKey . "cmd" }}
function {{ .name }} { {{ .cmd }} @args }
{{- end }}
{{- end }}
