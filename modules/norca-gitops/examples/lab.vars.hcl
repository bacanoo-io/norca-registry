# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# A lab: debug logs, every Binding looked at again every minute, the
# webhook endpoints on a fixed port of the node.
#
#   norca rigger install ./modules/norca-gitops -name norca-gitops -namespace norca-system -f modules/norca-gitops/examples/lab.vars.hcl
log_level = "debug"
resync    = "1m"
port      = 8085
