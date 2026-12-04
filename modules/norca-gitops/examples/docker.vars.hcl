# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# The operator in a container, serving the Bindings of one namespace, and
# the kind left to another release.
driver               = "docker"
image                = "registry.example.com/norca/norca-gitops:0.1.0"
namespace            = "team-a"
workbook_namespace   = "team-a"
binding_kind_enabled = false
