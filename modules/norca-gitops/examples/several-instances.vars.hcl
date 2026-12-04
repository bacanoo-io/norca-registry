# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# Three instances on different nodes, with leader election: one of them
# runs the Bindings, the others take over within the lease when it is lost.
# More than one instance turns leader election on, and the ACL policy of
# the module grants the lease, the Variable controller-lease/norca-gitops
# in lease_namespace.
#
count           = 3
lease_namespace = "norca-system"
