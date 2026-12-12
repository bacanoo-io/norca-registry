# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

module {
  name        = "norca-gitops"
  version     = "0.2.0"
  description = "The GitOps operator of Norca (norca-gitops of norca-deployer) as one release: the gitops.norca.io/Binding object kind, the ACL policy bound to its job and the job, which follows the source of each Binding (a Git repository, a published stack or the configuration package of a federation) and applies it to the cluster with the tokens the Binding names."
  url         = "https://github.com/bacanoo-io/norca-deployer"

  requires {
    norca    = ">= 0.3.0"
    features = ["releases", "custom-objects"]
  }
}
