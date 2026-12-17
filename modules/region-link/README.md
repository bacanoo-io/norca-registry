<!--
SPDX-FileCopyrightText: 2026 Norca contributors
SPDX-License-Identifier: MPL-2.0
-->

# region-link

Links services of independent Norca regions over mTLS through Envoy. A
region exports a local service to named peer regions; a peer imports it as
a local service that its mesh clients reach through their sidecars. The
peers trust each other's public CA bundles, given as values: no trust root,
token or secret is shared between the regions. One release per region.

Needs Norca 0.3.0 or later.

This module is being written: the variables, the link table, the inbound
group (the exports) and the outbound group (the imports) are in place; the
metrics and this README come next.
