# SPDX-FileCopyrightText: 2026 Norca contributors
# SPDX-License-Identifier: MPL-2.0

# The scrape jobs of the region links: the configuration of the collector is
# the template local/config.yaml, read here line by line. The task's
# templates are one object or a tuple, as the values make them: flatten
# reads both.

test "no region link job by default" {
  assert {
    condition = length([
      for t in flatten([resource.job["otel-collector"].group.collector.task.collector.template]) :
      t if t.destination == "local/config.yaml" && length(regexall("/stats/prometheus", t.data)) == 0
    ]) == 1
    error_message = "without region_link_metrics_services the configuration scrapes no /stats/prometheus"
  }
}

test "one job per region link metrics service" {
  values = {
    nats_metrics_enabled         = false
    forgejo_metrics_enabled      = false
    consul_metrics_enabled       = false
    region_link_metrics_services = ["region-link-metrics", "region-link-out-metrics"]
    discovery_namespaces         = ["default", "edge"]
  }

  assert {
    condition = [
      for t in flatten([resource.job["otel-collector"].group.collector.task.collector.template]) : [
        for i, l in split("\n", t.data) : join("\n", slice(split("\n", t.data), i, i + 2)) if can(regex("^        - job_name: \"region-link", l))
      ] if t.destination == "local/config.yaml"
      ] == [[
        "        - job_name: \"region-link-metrics\"\n          metrics_path: /stats/prometheus",
        "        - job_name: \"region-link-out-metrics\"\n          metrics_path: /stats/prometheus",
    ]]
    error_message = "a scrape job of /stats/prometheus for each service"
  }

  assert {
    condition = alltrue([
      for t in flatten([resource.job["otel-collector"].group.collector.task.collector.template]) : (
        length(regexall("regex: \"region-link-metrics\"\n              action: keep", t.data)) == 1 &&
        length(regexall("regex: \"region-link-out-metrics\"\n              action: keep", t.data)) == 1 &&
        length(regexall("namespace: \"edge\"", t.data)) == 2
      ) if t.destination == "local/config.yaml"
    ])
    error_message = "each job keeps its service, found through the catalog of every discovery namespace (the other discovered sources are off)"
  }
}

test "the region links alone turn the discovery on" {
  values = {
    nats_metrics_enabled         = false
    forgejo_metrics_enabled      = false
    consul_metrics_enabled       = false
    region_link_metrics_services = ["region-link-metrics"]
  }

  assert {
    condition = alltrue([
      for t in flatten([resource.job["otel-collector"].group.collector.task.collector.template]) : (
        length(regexall("job_name: \"region-link-metrics\"", t.data)) == 1 &&
        length(regexall("nomad_sd_configs:", t.data)) == 1
      ) if t.destination == "local/config.yaml"
    ])
    error_message = "with the other discovered sources off, the region links still get their job"
  }
}

test "a region link service twice is refused" {
  values = {
    region_link_metrics_services = ["region-link-metrics", "region-link-metrics"]
  }

  expect_error = "region_link_metrics_services"
}

test "a region link service named as a fixed job is refused" {
  values = {
    region_link_metrics_services = ["region-link-metrics", "norca"]
  }

  expect_error = "region_link_metrics_services names a fixed scrape job"
}

test "a region link service named otel-collector is refused" {
  values = {
    region_link_metrics_services = ["otel-collector"]
  }

  expect_error = "region_link_metrics_services names a fixed scrape job"
}

test "a region link service that is another source's service is refused" {
  values = {
    region_link_metrics_services = ["nats-metrics"]
  }

  expect_error = "region_link_metrics_services names a fixed scrape job"
}

test "a region link service equal to a configured service is refused" {
  values = {
    consul_metrics_service       = "links-metrics"
    region_link_metrics_services = ["links-metrics"]
  }

  expect_error = "or a service of another source"
}
