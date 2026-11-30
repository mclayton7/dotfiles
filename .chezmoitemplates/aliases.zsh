{{- range .aliases }}
{{- $body := get . "zsh" | default (get . "cmd") }}
{{- if $body }}
alias {{ .name }}={{ $body | squote }}
{{- end }}
{{- end }}
